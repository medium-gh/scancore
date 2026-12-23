#include "Translator.h"

#include "App.h"
#include "Bubbles.h"
#include "OnDevice.h"
#include "core/Database.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/Task.h"
#include "core/translation/Cloud.h"
#include "core/translation/Languages.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

namespace sc {

namespace {

using namespace translation;

constexpr qint64 kMonth = 30LL * 24 * 3600;
// Tall webtoon strips are read in slices this high, overlapping so a line
// cut at a slice's edge is whole in the next one.
constexpr int kSlice = 3000;
constexpr int kOverlap = 240;

QString setting(const char *key) { return App::instance()->settings().value(QLatin1String(key)).toString().trimmed(); }

bool onAndroid() {
#ifdef Q_OS_ANDROID
    return true;
#else
    return false;
#endif
}

#ifdef Q_OS_ANDROID
constexpr auto kMlKit = "com/mediumdev/scancore/MlKit";
#endif

// The page's lines from Android's recogniser.
QList<TextLine> mlkitLines(const QByteArray &image, const QString &language) {
#ifdef Q_OS_ANDROID
    QJniEnvironment env;
    auto bytes = env->NewByteArray(jsize(image.size()));
    env->SetByteArrayRegion(bytes, 0, jsize(image.size()), reinterpret_cast<const jbyte *>(image.constData()));
    const auto answer = QJniObject::callStaticMethod<jstring>(kMlKit, "recognize", "([BLjava/lang/String;)Ljava/lang/String;", bytes,
                                                             QJniObject::fromString(language).object<jstring>())
                            .toString();
    env->DeleteLocalRef(bytes);
    const auto json = QJsonDocument::fromJson(answer.toUtf8());
    if (json.isObject())
        throw Error(QObject::tr("Android could not read the page: %1").arg(json.object().value(QStringLiteral("error")).toString()));
    QList<TextLine> out;
    for (const auto &v : json.array()) {
        const auto o = v.toObject();
        out.append({QRectF(o.value(QStringLiteral("x")).toDouble(), o.value(QStringLiteral("y")).toDouble(),
                           o.value(QStringLiteral("w")).toDouble(), o.value(QStringLiteral("h")).toDouble()),
                    o.value(QStringLiteral("text")).toString()});
    }
    return out;
#else
    Q_UNUSED(image)
    Q_UNUSED(language)
    throw Error(QObject::tr("This device has no text recogniser."));
#endif
}

QStringList mlkitTranslate(const QStringList &texts, const QString &from, const QString &to) {
#ifdef Q_OS_ANDROID
    if (canonical(from).isEmpty())
        throw Error(QObject::tr("Android's translator needs to know the language: pick it in the reader."));
    const auto answer = QJniObject::callStaticMethod<jstring>(
                            kMlKit, "translate", "(Ljava/lang/String;Ljava/lang/String;Ljava/lang/String;)Ljava/lang/String;",
                            QJniObject::fromString(QString::fromUtf8(QJsonDocument(QJsonArray::fromStringList(texts)).toJson(QJsonDocument::Compact)))
                                .object<jstring>(),
                            QJniObject::fromString(baseOf(from)).object<jstring>(), QJniObject::fromString(baseOf(to)).object<jstring>())
                            .toString();
    const auto json = QJsonDocument::fromJson(answer.toUtf8());
    if (json.isObject())
        throw Error(QObject::tr("Android could not translate: %1").arg(json.object().value(QStringLiteral("error")).toString()));
    QStringList out;
    for (const auto &v : json.array())
        out.append(v.toString());
    return out;
#else
    Q_UNUSED(texts)
    Q_UNUSED(from)
    Q_UNUSED(to)
    throw Error(QObject::tr("This device has no translator of its own."));
#endif
}

QByteArray encoded(const QImage &image) {
    QByteArray out;
    QBuffer buffer(&out);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "JPEG", 90);
    return out;
}

// Translates in batches the services take.
QStringList translateWith(const QString &engine, const QStringList &texts, const QString &from, const QString &to) {
    QStringList out;
    const int batch = engine == QLatin1String("chat") ? 40 : 50;
    for (int i = 0; i < texts.size(); i += batch) {
        const auto part = texts.mid(i, batch);
        if (engine == QLatin1String("deepl"))
            out += deepl(part, from, to, setting("translateDeeplKey"));
        else if (engine == QLatin1String("google"))
            out += google(part, from, to, setting("translateGoogleKey"));
        else if (engine == QLatin1String("chat"))
            out += chatModel(part, from, to, setting("translateChatUrl"), setting("translateChatKey"), setting("translateChatModel"));
        else if (engine == QLatin1String("mlkit"))
            out += mlkitTranslate(part, from, to);
        else if (engine == QLatin1String("local"))
            out += OnDevice::instance()->translate(part, from, to);
        else if (engine == QLatin1String("fake"))
            for (const auto &t : part)
                out += QStringLiteral("Translated: ") + t;
        else
            throw Error(QObject::tr("Pick a way to translate in Settings → Reading → Translate."));
    }
    return out;
}

QString hashOf(const QString &text) {
    return QString::fromLatin1(QCryptographicHash::hash(text.toUtf8(), QCryptographicHash::Sha1).toHex());
}

// Kept translations are asked for under this, so those made before the
// languages were sorted out (English "translated" into English) are not
// shown again.
constexpr auto kCacheVersion = "3";

// The language's own name ("español"), for the reader.
QString nameOf(const QString &code) {
    const auto c = canonical(code);
    // Qt names "en" by its territory ("American English").
    if (c == QLatin1String("en"))
        return QStringLiteral("English");
    const QLocale locale(c == QLatin1String("zh-Hant") ? QStringLiteral("zh_TW") : QString(c).replace(QLatin1Char('-'), QLatin1Char('_')));
    const auto name = locale.language() == QLocale::C ? QString() : locale.nativeLanguageName();
    return name.isEmpty() ? c : name;
}

// What a service is told the source is: only a language that is known
// (declared and not contradicted by the text, or plain from it), else it
// finds out itself. On the computer and on the phone, the best guess.
QString fromFor(const QString &engine, const Source &source) {
    if (engine == QLatin1String("local") || engine == QLatin1String("mlkit") || engine == QLatin1String("fake"))
        return source.language;
    return source.trusted ? source.language : QString();
}

// Nothing to do when the text is already in the language asked for: say so
// rather than show the same words over them.
void checkNotSame(const Source &source, const QString &to) {
    if (source.trusted && sameLanguage(source.language, to))
        throw Error(QObject::tr("This is already in %1.").arg(nameOf(to)));
}

// A page's text, found once per reader and language and kept.
struct Recognised {
    int width = 0, height = 0;
    QList<TextBlock> blocks;
};

Recognised recognize(const QString &url, const QString &referer, const QString &reader, const QString &declared) {
    const auto from = canonical(declared);
    // On the computer, what was read depends on the readers downloaded.
    const auto readers = reader == QLatin1String("local") ? OnDevice::instance()->readersFor(from) : QString();
    const auto key = QStringLiteral("translate:ocr:") + hashOf(url + QLatin1Char('|') + reader + QLatin1Char('|') + from + QLatin1Char('|') +
                                                              readers + QLatin1Char('|') + QLatin1String(kCacheVersion));
    if (const auto cached = Database::cacheGet(key)) {
        const auto o = QJsonDocument::fromJson(*cached).object();
        Recognised r{o.value(QStringLiteral("w")).toInt(), o.value(QStringLiteral("h")).toInt(), {}};
        const auto rect = [](const QJsonValue &v) {
            const auto a = v.toArray();
            return a.size() == 4 ? QRectF(a[0].toDouble(), a[1].toDouble(), a[2].toDouble(), a[3].toDouble()) : QRectF();
        };
        for (const auto &v : o.value(QStringLiteral("b")).toArray()) {
            const auto b = v.toObject();
            TextBlock block;
            block.box = QRectF(b.value(QStringLiteral("x")).toDouble(), b.value(QStringLiteral("y")).toDouble(), b.value(QStringLiteral("w")).toDouble(),
                               b.value(QStringLiteral("h")).toDouble());
            block.text = b.value(QStringLiteral("t")).toString();
            block.vertical = b.value(QStringLiteral("v")).toBool();
            block.size = b.value(QStringLiteral("s")).toDouble();
            block.room = rect(b.value(QStringLiteral("r")));
            block.fill = b.value(QStringLiteral("f")).toString();
            block.ink = b.value(QStringLiteral("i")).toString();
            r.blocks.append(block);
        }
        return r;
    }

    const auto bytes = ImageCache::fetch(url, referer);
    QImage image;
    if (bytes.isEmpty() || !image.loadFromData(bytes))
        throw Error(QObject::tr("The page's picture could not be read."));

    // Text found in slices of a tall strip, then grouped into bubbles.
    QList<TextLine> lines;
    QList<TextBlock> blocks;
    const int height = image.height();
    for (int top = 0; top < height; top += kSlice - kOverlap) {
        const int bottom = std::min(height, top + kSlice);
        const bool whole = top == 0 && bottom == height;
        const auto part = whole || reader == QLatin1String("local") ? bytes : encoded(image.copy(0, top, image.width(), bottom - top));
        // Lines whose middle is in this slice's own share (not the
        // overlap the next slice reads again).
        const double from0 = top == 0 ? 0 : top + kOverlap / 2.0;
        const double to0 = bottom == height ? height : bottom - kOverlap / 2.0;
        if (reader == QLatin1String("fake")) {
            if (top == 0) {
                const double w = image.width(), line = w * 0.05;
                lines.append({QRectF(w * 0.12, line * 2, w * 0.4, line), QStringLiteral("¿Qué demonios")});
                lines.append({QRectF(w * 0.14, line * 3.1, w * 0.36, line), QStringLiteral("es esto?")});
                lines.append({QRectF(w * 0.55, line * 8, w * 0.3, line * 1.2), QStringLiteral("¡Corre!")});
            }
        } else if (reader == QLatin1String("vision")) {
            // A hint only for a source in another script (a Japanese
            // site's pages); sites said to be English carry raws too, and
            // a wrong hint misreads them.
            const auto hint = scriptOfLanguage(from) == QLatin1String("latin") ? QString() : from;
            for (auto b : googleVision(part, hint, setting("translateGoogleKey"))) {
                b.box.translate(0, top);
                if (b.box.center().y() >= from0 && b.box.center().y() < to0 && worthTranslating(b.text, 1))
                    blocks.append(b);
            }
        } else if (reader == QLatin1String("local")) {
            // On the computer: the slice as a picture, no re-encoding.
            for (auto l : OnDevice::instance()->read(image.copy(0, top, image.width(), bottom - top), from)) {
                l.box.translate(0, top);
                if (l.box.center().y() >= from0 && l.box.center().y() < to0)
                    lines.append(l);
            }
        } else {
            for (auto l : mlkitLines(part, baseOf(from))) {
                l.box.translate(0, top);
                if (l.box.center().y() >= from0 && l.box.center().y() < to0)
                    lines.append(l);
            }
        }
        if (bottom == height)
            break;
    }
    // Page numbers, arrows, dots and marks of the drawing read as text stay
    // as they are.
    lines.erase(std::remove_if(lines.begin(), lines.end(), [](const TextLine &l) { return !worthTranslating(l.text, l.score); }), lines.end());
    if (!lines.isEmpty()) {
        // Lines join with spaces or without, as the language they are in
        // writes.
        QStringList texts;
        for (const auto &l : std::as_const(lines))
            texts.append(l.text);
        blocks = groupLines(lines, sourceFor(from, texts).language);
    }
    // Each translation drawn as if on the page: its colours and room.
    fitToPage(image, blocks);

    QJsonArray stored;
    for (const auto &b : std::as_const(blocks))
        stored.append(QJsonObject{{"x", b.box.x()},
                                  {"y", b.box.y()},
                                  {"w", b.box.width()},
                                  {"h", b.box.height()},
                                  {"t", b.text},
                                  {"v", b.vertical},
                                  {"s", b.size},
                                  {"r", QJsonArray{b.room.x(), b.room.y(), b.room.width(), b.room.height()}},
                                  {"f", b.fill},
                                  {"i", b.ink}});
    Database::cachePut(key, QJsonDocument(QJsonObject{{"w", image.width()}, {"h", height}, {"b", stored}}).toJson(QJsonDocument::Compact), kMonth);
    return {image.width(), height, blocks};
}

QString pageKey(const QString &url, const QString &reader, const QString &translator, const QString &from, const QString &to) {
    return QStringLiteral("translate:page:") + hashOf(url + QLatin1Char('|') + reader + QLatin1Char('|') + translator + QLatin1Char('|') +
                                                       canonical(from) + QLatin1Char('|') + canonical(to) + QLatin1Char('|') +
                                                       QLatin1String(kCacheVersion));
}

// What the model is told besides a page's bubbles: the story so far and the
// names kept for this work, the pages before (translated, else only read)
// and the page after, and the page itself when the reader allows it.
ChatContext contextFor(const QVariantMap &hint, const QString &referer, const QString &reader, const QString &translator, const QString &from,
                       const QString &to) {
    ChatContext out;
    out.work = hint.value(QStringLiteral("work")).toString();
    out.chapter = hint.value(QStringLiteral("chapter")).toString();
    const auto scope = hint.value(QStringLiteral("scope")).toString();
    if (!scope.isEmpty()) {
        const auto o = QJsonDocument::fromJson(Database::cacheGet(QStringLiteral("translate:memory:") + hashOf(scope + QLatin1Char('|') + to)).value_or(QByteArray())).object();
        out.memory = o.value(QStringLiteral("summary")).toString();
        for (const auto &g : o.value(QStringLiteral("glossary")).toArray())
            out.glossary.append({g.toObject().value(QStringLiteral("term")).toString(), g.toObject().value(QStringLiteral("translation")).toString()});
    }
    // Nothing here may fail the page: the context is a help, not a need.
    for (const auto &u : hint.value(QStringLiteral("before")).toStringList()) {
        try {
            if (const auto cached = Database::cacheGet(pageKey(u, reader, translator, from, to))) {
                for (const auto &b : QJsonDocument::fromJson(*cached).object().value(QStringLiteral("blocks")).toArray())
                    out.before.append({b.toObject().value(QStringLiteral("source")).toString(), b.toObject().value(QStringLiteral("text")).toString()});
            } else {
                for (const auto &b : recognize(u, referer, reader, from).blocks)
                    out.before.append({b.text, QString()});
            }
        } catch (const Error &) {
        }
    }
    for (const auto &u : hint.value(QStringLiteral("after")).toStringList()) {
        try {
            for (const auto &b : recognize(u, referer, reader, from).blocks)
                out.after.append({b.text, QString()});
        } catch (const Error &) {
        }
    }
    constexpr int kKept = 60;
    while (out.before.size() > kKept)
        out.before.removeFirst();
    while (out.after.size() > 20)
        out.after.removeLast();
    return out;
}

// The page as the model should see it: no larger than it can use.
QByteArray pictureFor(const QString &url, const QString &referer) {
    QImage image;
    if (!image.loadFromData(ImageCache::fetch(url, referer)) || image.height() > image.width() * 3)
        return {};
    if (image.width() > 1400)
        image = image.scaledToWidth(1400, Qt::SmoothTransformation);
    QByteArray out;
    QBuffer buffer(&out);
    buffer.open(QIODevice::WriteOnly);
    image.save(&buffer, "JPEG", 80);
    return out;
}

// Texts through a model in batches, each told what came before it (earlier
// batches, translated) and what follows; the memory is kept for the work.
QStringList translateChat(const QStringList &texts, const QString &from, const QString &to, ChatContext context, const QString &scope) {
    QStringList out;
    constexpr int batch = 40;
    const auto after = context.after;
    for (int i = 0; i < texts.size(); i += batch) {
        const auto part = texts.mid(i, batch);
        context.after = after;
        if (i + batch < texts.size()) {
            context.after.clear();
            for (const auto &t : texts.mid(i + batch, 8))
                context.after.append({t, QString()});
        }
        auto answer = chatModel(part, from, to, setting("translateChatUrl"), setting("translateChatKey"), setting("translateChatModel"), context);
        out += answer.texts;
        // The next batch goes on from this one.
        for (int j = 0; j < part.size(); ++j)
            context.before.append({part[j], answer.texts[j]});
        while (context.before.size() > 60)
            context.before.removeFirst();
        if (!answer.summary.isEmpty())
            context.memory = answer.summary;
        for (const auto &g : std::as_const(answer.glossary)) {
            bool found = false;
            for (auto &known : context.glossary)
                if (known.first == g.first) {
                    known.second = g.second;
                    found = true;
                }
            if (!found)
                context.glossary.append(g);
        }
    }
    if (!scope.isEmpty()) {
        QJsonArray glossary;
        for (const auto &[term, translation] : std::as_const(context.glossary))
            glossary.append(QJsonObject{{"term", term}, {"translation", translation}});
        while (glossary.size() > 150)
            glossary.removeFirst();
        Database::cachePut(QStringLiteral("translate:memory:") + hashOf(scope + QLatin1Char('|') + to),
                           QJsonDocument(QJsonObject{{"summary", context.memory}, {"glossary", glossary}}).toJson(QJsonDocument::Compact),
                           90LL * 24 * 3600);
    }
    return out;
}

} // namespace

Translator *Translator::instance() {
    static auto *translator = [] {
        auto *created = new Translator;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return translator;
}

Translator::Translator(QObject *parent) : QObject(parent) {
    connect(App::instance(), &App::settingsChanged, this, &Translator::changed);
    connect(OnDevice::instance(), &OnDevice::changed, this, &Translator::changed);
}

QString Translator::target() const {
    const auto own = setting("translateTarget");
    if (!canonical(own).isEmpty())
        return own;
    // Not chosen: the interface's language, else the system's, as the list
    // of languages names it (zh_TW, pt_BR).
    const auto ui = Database::pref(QStringLiteral("language"), QStringLiteral("system")).toString();
    const auto language = canonical(ui.isEmpty() || ui == QLatin1String("system") ? QLocale::system().name() : ui);
    if (language.isEmpty())
        return QStringLiteral("en");
    if (language == QLatin1String("zh-Hant"))
        return QStringLiteral("zh_TW");
    if (language == QLatin1String("zh"))
        return QStringLiteral("zh_CN");
    if (language == QLatin1String("pt-PT"))
        return QStringLiteral("pt_PT");
    if (baseOf(language) == QLatin1String("pt"))
        return QStringLiteral("pt_BR");
    return language;
}

// Development hook: SCANCORE_TRANSLATE_FAKE=1 finds two bubbles on every
// page and "translates" by marking the text, to see the reader's overlay
// without keys.
bool fakeEngines() { return qEnvironmentVariableIsSet("SCANCORE_TRANSLATE_FAKE"); }

QString Translator::readerEngine() const {
    if (fakeEngines())
        return QStringLiteral("fake");
    const auto chosen = setting("translateReader");
    if (chosen == QLatin1String("vision"))
        return setting("translateGoogleKey").isEmpty() ? QString() : chosen;
    if (chosen == QLatin1String("mlkit"))
        return onAndroid() ? chosen : QString();
    if (chosen == QLatin1String("local"))
        return OnDevice::instance()->any() ? chosen : QString();
    // Automatic: languages downloaded to this device (on phones too, for
    // those without Google Play services), else the phone's own, else Vision
    // with a Google key.
    if (onAndroid())
        return OnDevice::instance()->any() ? QStringLiteral("local") : QStringLiteral("mlkit");
    if (!setting("translateGoogleKey").isEmpty())
        return QStringLiteral("vision");
    return OnDevice::instance()->any() ? QStringLiteral("local") : QString();
}

QString Translator::textEngine() const {
    if (fakeEngines())
        return QStringLiteral("fake");
    const auto chosen = setting("translateText");
    if (chosen == QLatin1String("deepl"))
        return setting("translateDeeplKey").isEmpty() ? QString() : chosen;
    if (chosen == QLatin1String("google"))
        return setting("translateGoogleKey").isEmpty() ? QString() : chosen;
    if (chosen == QLatin1String("chat"))
        return setting("translateChatUrl").isEmpty() || setting("translateChatModel").isEmpty() ? QString() : chosen;
    if (chosen == QLatin1String("mlkit"))
        return onAndroid() ? chosen : QString();
    if (chosen == QLatin1String("local"))
        return OnDevice::instance()->any() ? chosen : QString();
    // Automatic: a key the reader gave, else the phone's own, else the
    // computer's.
    if (!setting("translateDeeplKey").isEmpty())
        return QStringLiteral("deepl");
    if (!setting("translateGoogleKey").isEmpty())
        return QStringLiteral("google");
    if (!setting("translateChatUrl").isEmpty() && !setting("translateChatModel").isEmpty())
        return QStringLiteral("chat");
    if (onAndroid())
        return OnDevice::instance()->any() ? QStringLiteral("local") : QStringLiteral("mlkit");
    return OnDevice::instance()->any() ? QStringLiteral("local") : QString();
}

bool Translator::pagesReady() const { return !readerEngine().isEmpty() && !textEngine().isEmpty(); }
bool Translator::textReady() const { return !textEngine().isEmpty(); }

QString Translator::hint() const {
    if (pagesReady())
        return {};
    if (readerEngine().isEmpty())
        return OnDevice::instance()->available()
                   ? tr("To translate pages on a computer, download a language in Settings → Reading → Translate on this computer, or add a "
                        "Google Cloud key there.")
                   : tr("To translate pages on a computer, add a Google Cloud key in Settings → Reading → Translate (Vision reads the "
                        "page's text).");
    return tr("Add a DeepL or Google key, or a model's address, in Settings → Reading → Translate.");
}

QVariantList Translator::targets() const {
    // Codes as target() gives them (zh_CN, pt_BR), so a choice from either
    // matches; each language by its own name and its English one, in order
    // of the English.
    struct Language {
        const char *code, *own, *english;
    };
    static const Language languages[]{
        {"af", "Afrikaans", "Afrikaans"},
        {"sq", "Shqip", "Albanian"},
        {"am", "አማርኛ", "Amharic"},
        {"ar", "العربية", "Arabic"},
        {"hy", "Հայերեն", "Armenian"},
        {"az", "Azərbaycan", "Azerbaijani"},
        {"eu", "Euskara", "Basque"},
        {"be", "Беларуская", "Belarusian"},
        {"bn", "বাংলা", "Bengali"},
        {"bs", "Bosanski", "Bosnian"},
        {"pt_BR", "Português (Brasil)", "Brazilian Portuguese"},
        {"bg", "Български", "Bulgarian"},
        {"my", "မြန်မာ", "Burmese"},
        {"ca", "Català", "Catalan"},
        {"ceb", "Cebuano", "Cebuano"},
        {"zh_CN", "简体中文", "Chinese (Simplified)"},
        {"zh_TW", "繁體中文", "Chinese (Traditional)"},
        {"hr", "Hrvatski", "Croatian"},
        {"cs", "Čeština", "Czech"},
        {"da", "Dansk", "Danish"},
        {"nl", "Nederlands", "Dutch"},
        {"en", "English", "English"},
        {"et", "Eesti", "Estonian"},
        {"pt_PT", "Português (Portugal)", "European Portuguese"},
        {"fil", "Filipino", "Filipino"},
        {"fi", "Suomi", "Finnish"},
        {"fr", "Français", "French"},
        {"gl", "Galego", "Galician"},
        {"ka", "ქართული", "Georgian"},
        {"de", "Deutsch", "German"},
        {"el", "Ελληνικά", "Greek"},
        {"gu", "ગુજરાતી", "Gujarati"},
        {"ht", "Kreyòl ayisyen", "Haitian Creole"},
        {"ha", "Hausa", "Hausa"},
        {"he", "עברית", "Hebrew"},
        {"hi", "हिन्दी", "Hindi"},
        {"hu", "Magyar", "Hungarian"},
        {"is", "Íslenska", "Icelandic"},
        {"ig", "Igbo", "Igbo"},
        {"id", "Bahasa Indonesia", "Indonesian"},
        {"ga", "Gaeilge", "Irish"},
        {"it", "Italiano", "Italian"},
        {"ja", "日本語", "Japanese"},
        {"jv", "Basa Jawa", "Javanese"},
        {"kn", "ಕನ್ನಡ", "Kannada"},
        {"kk", "Қазақ", "Kazakh"},
        {"km", "ខ្មែរ", "Khmer"},
        {"ko", "한국어", "Korean"},
        {"ku", "Kurdî", "Kurdish"},
        {"ky", "Кыргызча", "Kyrgyz"},
        {"lo", "ລາວ", "Lao"},
        {"lv", "Latviešu", "Latvian"},
        {"lt", "Lietuvių", "Lithuanian"},
        {"mk", "Македонски", "Macedonian"},
        {"mg", "Malagasy", "Malagasy"},
        {"ms", "Bahasa Melayu", "Malay"},
        {"ml", "മലയാളം", "Malayalam"},
        {"mt", "Malti", "Maltese"},
        {"mr", "मराठी", "Marathi"},
        {"mn", "Монгол", "Mongolian"},
        {"ne", "नेपाली", "Nepali"},
        {"no", "Norsk", "Norwegian"},
        {"ps", "پښتو", "Pashto"},
        {"fa", "فارسی", "Persian"},
        {"pl", "Polski", "Polish"},
        {"pa", "ਪੰਜਾਬੀ", "Punjabi"},
        {"ro", "Română", "Romanian"},
        {"ru", "Русский", "Russian"},
        {"sr", "Српски", "Serbian"},
        {"si", "සිංහල", "Sinhala"},
        {"sk", "Slovenčina", "Slovak"},
        {"sl", "Slovenščina", "Slovenian"},
        {"so", "Soomaali", "Somali"},
        {"es", "Español", "Spanish"},
        {"su", "Basa Sunda", "Sundanese"},
        {"sw", "Kiswahili", "Swahili"},
        {"sv", "Svenska", "Swedish"},
        {"tg", "Тоҷикӣ", "Tajik"},
        {"ta", "தமிழ்", "Tamil"},
        {"te", "తెలుగు", "Telugu"},
        {"th", "ไทย", "Thai"},
        {"tr", "Türkçe", "Turkish"},
        {"uk", "Українська", "Ukrainian"},
        {"ur", "اردو", "Urdu"},
        {"uz", "Oʻzbek", "Uzbek"},
        {"vi", "Tiếng Việt", "Vietnamese"},
        {"cy", "Cymraeg", "Welsh"},
        {"xh", "isiXhosa", "Xhosa"},
        {"yo", "Yorùbá", "Yoruba"},
        {"zu", "isiZulu", "Zulu"},
    };
    static const QVariantList list = [] {
        QVariantList out;
        for (const auto &l : languages)
            out.append(QVariantMap{{"value", QString::fromUtf8(l.code)}, {"label", QString::fromUtf8(l.own)}, {"english", QString::fromUtf8(l.english)}});
        return out;
    }();
    return list;
}

QVariantList Translator::readers() const {
    QVariantList out{QVariantMap{{"value", "auto"}, {"label", tr("Automatic")}}};
    if (onAndroid())
        out.append(QVariantMap{{"value", "mlkit"}, {"label", tr("This phone")}, {"detail", tr("On the phone, with Google Play services")}});
    if (OnDevice::instance()->available())
        out.append(onAndroid() ? QVariantMap{{"value", "local"}, {"label", tr("Downloaded languages")}, {"detail", tr("Downloaded once; pages never leave the device")}}
                               : QVariantMap{{"value", "local"}, {"label", tr("This computer")}, {"detail", tr("Downloaded once; pages never leave the computer")}});
    out.append(QVariantMap{{"value", "vision"}, {"label", tr("Google Cloud Vision")}, {"detail", tr("Your Google Cloud key")}});
    return out;
}

QVariantList Translator::translators() const {
    QVariantList out{QVariantMap{{"value", "auto"}, {"label", tr("Automatic")}}};
    if (onAndroid())
        out.append(QVariantMap{{"value", "mlkit"}, {"label", tr("This phone")}, {"detail", tr("On the phone; a model per language")}});
    if (OnDevice::instance()->available())
        out.append(onAndroid() ? QVariantMap{{"value", "local"}, {"label", tr("Downloaded languages")}, {"detail", tr("Downloaded once; nothing leaves the device")}}
                               : QVariantMap{{"value", "local"}, {"label", tr("This computer")}, {"detail", tr("Downloaded once; nothing leaves the computer")}});
    out.append(QVariantMap{{"value", "deepl"}, {"label", QStringLiteral("DeepL")}, {"detail", tr("Your DeepL key")}});
    out.append(QVariantMap{{"value", "google"}, {"label", tr("Google Translate")}, {"detail", tr("Your Google Cloud key")}});
    out.append(QVariantMap{{"value", "chat"}, {"label", tr("A language model")}, {"detail", tr("Any OpenAI-compatible service, or one on your computer")}});
    return out;
}

void Translator::clearCache() { Database::query(QStringLiteral("DELETE FROM cache WHERE key LIKE 'translate:%'")); }

Task *Translator::page(const QString &url, const QString &referer, const QString &from) { return page(url, referer, from, {}); }

Task *Translator::page(const QString &url, const QString &referer, const QString &from, const QVariantMap &hint) {
    const auto reader = readerEngine();
    const auto translator = textEngine();
    const auto to = target();
    return Task::run([url, referer, from, hint, reader, translator, to]() -> QVariant {
        if (reader.isEmpty() || translator.isEmpty())
            throw Error(Translator::instance()->hint());
        const auto key = pageKey(url, reader, translator, from, to);
        if (const auto cached = Database::cacheGet(key))
            return QJsonDocument::fromJson(*cached).toVariant();

        const auto found = recognize(url, referer, reader, from);
        const auto &blocks = found.blocks;
        const int height = found.height;

        QStringList sources;
        for (const auto &b : blocks)
            sources.append(b.text);
        QStringList translated;
        QString language;
        if (!sources.isEmpty()) {
            const auto source = sourceFor(from, sources);
            checkNotSame(source, to);
            language = source.language;
            const auto said = fromFor(translator, source);
            if (translator == QLatin1String("chat")) {
                auto context = contextFor(hint, referer, reader, translator, from, to);
                if (setting("translateChatImage") == QLatin1String("true"))
                    context.image = pictureFor(url, referer);
                translated = translateChat(sources, said, to, context, hint.value(QStringLiteral("scope")).toString());
            } else {
                translated = translateWith(translator, sources, said, to);
            }
        }
        QJsonArray out;
        for (int i = 0; i < blocks.size(); ++i) {
            const auto &b = blocks[i];
            // Where the translation goes (the bubble's open inside) and
            // the page's colours there; the text's own box when not known.
            const auto room = b.room.isEmpty() ? b.box : b.room;
            QJsonObject block{{"x", b.box.x() / found.width},
                              {"y", b.box.y() / height},
                              {"w", b.box.width() / found.width},
                              {"h", b.box.height() / height},
                              {"rx", room.x() / found.width},
                              {"ry", room.y() / height},
                              {"rw", room.width() / found.width},
                              {"rh", room.height() / height},
                              {"size", b.size / height},
                              {"text", translated.value(i)},
                              {"source", b.text},
                              {"vertical", b.vertical}};
            if (!b.fill.isEmpty())
                block.insert(QStringLiteral("fill"), b.fill);
            if (!b.ink.isEmpty())
                block.insert(QStringLiteral("ink"), b.ink);
            out.append(block);
        }
        const QJsonObject result{
            {"width", found.width}, {"height", height}, {"blocks", out}, {"engine", reader + QLatin1Char('+') + translator}, {"language", language}};
        Database::cachePut(key, QJsonDocument(result).toJson(QJsonDocument::Compact), kMonth);
        return result.toVariantMap();
    });
}

Task *Translator::read(const QString &url, const QString &referer, const QString &from) {
    const auto reader = readerEngine();
    return Task::run([url, referer, from, reader]() -> QVariant {
        if (reader.isEmpty())
            throw Error(OnDevice::instance()->available()
                            ? tr("To read a page's text on a computer, download a language in Settings → Reading → Translate on this computer, "
                                 "or add a Google Cloud key there.")
                            : tr("To read a page's text on a computer, add a Google Cloud key in Settings → Reading → Translate."));
        const auto found = recognize(url, referer, reader, from);
        QVariantList blocks;
        if (found.width > 0 && found.height > 0)
            for (const auto &b : found.blocks)
                blocks.append(QVariantMap{{"x", b.box.x() / found.width},
                                          {"y", b.box.y() / found.height},
                                          {"w", b.box.width() / found.width},
                                          {"h", b.box.height() / found.height},
                                          {"text", b.text},
                                          {"vertical", b.vertical}});
        return QVariantMap{{"width", found.width}, {"height", found.height}, {"blocks", blocks}};
    });
}

Task *Translator::texts(const QStringList &texts, const QString &from) { return Translator::texts(texts, from, {}); }

Task *Translator::texts(const QStringList &texts, const QString &from, const QVariantMap &hint) {
    const auto translator = textEngine();
    const auto to = target();
    return Task::run([texts, from, hint, translator, to]() -> QVariant {
        if (translator.isEmpty())
            throw Error(Translator::instance()->hint());
        // Each text on its own in the cache, so a chapter read again (or
        // half of it) costs nothing.
        QStringList out(texts.size());
        QStringList missing;
        QList<int> where;
        QStringList written;
        for (const auto &t : texts)
            if (!t.trimmed().isEmpty())
                written.append(t);
        if (written.isEmpty())
            return out;
        // The chapter's language, as a whole: one paragraph alone can
        // look like another language.
        const auto source = sourceFor(from, written);
        checkNotSame(source, to);
        const auto said = fromFor(translator, source);
        const auto keyFor = [&](const QString &text) {
            return QStringLiteral("translate:text:") +
                   hashOf(translator + QLatin1Char('|') + said + QLatin1Char('|') + canonical(to) + QLatin1Char('|') + QLatin1String(kCacheVersion) +
                          QLatin1Char('|') + text);
        };
        for (int i = 0; i < texts.size(); ++i) {
            if (texts[i].trimmed().isEmpty())
                continue;
            if (const auto cached = Database::cacheGet(keyFor(texts[i])))
                out[i] = QString::fromUtf8(*cached);
            else {
                missing.append(texts[i]);
                where.append(i);
            }
        }
        if (!missing.isEmpty()) {
            const auto done = translator == QLatin1String("chat")
                ? translateChat(missing, said, to, contextFor(hint, {}, {}, translator, from, to), hint.value(QStringLiteral("scope")).toString())
                : translateWith(translator, missing, said, to);
            for (int j = 0; j < where.size(); ++j) {
                out[where[j]] = done.value(j);
                Database::cachePut(keyFor(missing[j]), done.value(j).toUtf8(), kMonth);
            }
        }
        return out;
    });
}

} // namespace sc
