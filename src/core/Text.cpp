#include "Text.h"

#include "Database.h"

#include <algorithm>
#include <cmath>

#include <QFile>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QList>
#include <QLocale>
#include <QRegularExpression>
#include <QTextBoundaryFinder>

namespace sc {

QString normalizedTitle(const QString &text) {
    const auto decomposed = text.toLower().normalized(QString::NormalizationForm_D).toUcs4();
    QList<char32_t> out;
    out.reserve(decomposed.size());
    bool gap = false;
    for (const char32_t c : decomposed) {
        // Accents on Latin, Greek and Cyrillic letters. Other scripts' marks
        // (Japanese voicing, Indic vowel signs) change the word and stay.
        if (c >= 0x0300 && c <= 0x036F)
            continue;
        if (QChar::isLetterOrNumber(c) || QChar::isMark(c)) {
            if (gap && !out.isEmpty())
                out.append(U' ');
            gap = false;
            out.append(c);
        } else {
            gap = true;
        }
    }
    return QString::fromUcs4(out.constData(), out.size()).normalized(QString::NormalizationForm_C);
}

QString languageName(const QString &code) {
    static const QHash<QString, QString> names{
        {"en", "English"},  {"es", "Español"},   {"fr", "Français"}, {"pt", "Português"}, {"id", "Bahasa Indonesia"},
        {"it", "Italiano"}, {"de", "Deutsch"},   {"ru", "Русский"},  {"tr", "Türkçe"},    {"vi", "Tiếng Việt"},
        {"ar", "العربية"},  {"ja", "日本語"},    {"ko", "한국어"},   {"zh", "中文"},      {"th", "ไทย"},
        {"pl", "Polski"},   {"multi", "Multi"}};
    if (code.isEmpty())
        return names.value(QStringLiteral("en"));
    return names.value(code.section(QLatin1Char('-'), 0, 0).toLower(), code);
}

QString usualCode(const QString &code) {
    static const QHash<QString, QString> own{{"pob", "pt-br"}, {"pb", "pt-br"}, {"ptbr", "pt-br"}, {"br", "pt-br"}, {"pom", "pt-pt"}, {"ptpt", "pt-pt"},
                                             {"zht", "zh-hant"}, {"cht", "zh-hant"}, {"zhs", "zh-hans"}, {"chs", "zh-hans"}, {"zhe", "zh"}, {"ze", "zh"},
                                             {"zh-tw", "zh-hant"}, {"zh-hk", "zh-hant"}, {"zh-cn", "zh-hans"}, {"zh-sg", "zh-hans"},
                                             {"spl", "es-419"}, {"ea", "es-419"}, {"es-la", "es-419"}, {"es-mx", "es-419"}, {"spn", "es-es"}, {"sp", "es-es"},
                                             {"scc", "sr"}, {"scr", "hr"}, {"mol", "ro"}};
    const auto key = QString(code).replace(QLatin1Char('_'), QLatin1Char('-')).trimmed().toLower();
    return own.value(key, code);
}

QString languageNameIn(const QString &said, const QString &in) {
    const auto code = usualCode(said);
    static const QJsonObject all = [] {
        QFile file(QStringLiteral(":/languages.json"));
        return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object() : QJsonObject();
    }();
    const auto key = QString(code).replace(QLatin1Char('_'), QLatin1Char('-')).trimmed().toLower();
    const auto language = QLocale::codeToLanguage(baseLanguage(key), QLocale::AnyLanguageCode);
    if (language == QLocale::AnyLanguage || language == QLocale::C)
        return {};
    auto locale = in.isEmpty() ? QLocale().name() : in;
    if (!all.contains(locale))
        locale = locale.section(QLatin1Char('_'), 0, 0);
    const auto names = all.value(all.contains(locale) ? locale : QStringLiteral("en")).toObject();
    if (const auto whole = names.value(key).toString(); !whole.isEmpty())
        return whole;
    const auto name = names.value(QLocale::languageToCode(language, QLocale::ISO639Part1)).toString();
    return name.isEmpty() ? QLocale::languageToString(language) : name;
}

QString languageCode(const QString &name) {
    static const QHash<QString, QString> codes{
        {"english", "en"},    {"español", "es"},   {"spanish", "es"},    {"français", "fr"}, {"french", "fr"},
        {"português", "pt"},  {"portuguese", "pt"}, {"bahasa indonesia", "id"}, {"indonesian", "id"},
        {"italiano", "it"},   {"italian", "it"},   {"deutsch", "de"},    {"german", "de"},   {"русский", "ru"},
        {"russian", "ru"},    {"türkçe", "tr"},    {"turkish", "tr"},    {"tiếng việt", "vi"}, {"vietnamese", "vi"},
        {"العربية", "ar"},    {"arabic", "ar"},    {"日本語", "ja"},     {"japanese", "ja"}, {"한국어", "ko"},
        {"korean", "ko"},     {"中文", "zh"},       {"chinese", "zh"},    {"ไทย", "th"},      {"thai", "th"},
        {"polski", "pl"},     {"polish", "pl"},    {"українська", "uk"}, {"ukrainian", "uk"}, {"multi", "multi"}};
    // Marks some lists put around names (left-to-right marks, "(简体)").
    auto key = name;
    key.remove(QChar(0x200e)).remove(QChar(0x200f));
    key = key.section(QLatin1Char('('), 0, 0).trimmed().toLower();
    if (const auto code = codes.value(key); !code.isEmpty())
        return code;
    static const QRegularExpression code(QStringLiteral("^[a-z]{2,3}([-_][A-Za-z0-9]+)?$"));
    return code.match(key).hasMatch() ? key : QString();
}

QString baseLanguage(const QString &code) {
    return code.section(QLatin1Char('-'), 0, 0).section(QLatin1Char('_'), 0, 0).trimmed().toLower();
}

QString contentLanguage(const QString &sourceLanguages, const QString &interfaceLanguage, const QString &systemLocale) {
    for (const auto &candidate : {sourceLanguages.section(QLatin1Char(','), 0, 0),
                                  interfaceLanguage == QLatin1String("system") ? systemLocale : interfaceLanguage}) {
        const auto base = baseLanguage(candidate);
        // The C locale ("C", "c") stands for no language.
        if (base.size() >= 2 && base != QLatin1String("system"))
            return base;
    }
    return QStringLiteral("en");
}

QString contentLanguage() {
    return contentLanguage(Database::pref(QStringLiteral("setting.sourceLanguages")).toString(),
                           Database::pref(QStringLiteral("language"), QStringLiteral("system")).toString(),
                           QLocale::system().name());
}

QString titleKey(const QString &text) { return normalizedTitle(text).remove(QLatin1Char(' ')); }

QString chapterPart(const QString &title) {
    static const QRegularExpression cjkExtra(QString::fromUtf8("番外|特别篇|特別篇|特別編|特别编|外传|外傳|おまけ"));
    static const QRegularExpression latinExtra(QStringLiteral(R"(\b(extras?|specials?|omake|bonus)\b|\bside[ -]?stor)"),
                                               QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression cjkVolume(QString::fromUtf8("[卷巻册冊권]"));
    static const QRegularExpression cjkChapter(QString::fromUtf8("[话話章回화]"));
    static const QRegularExpression latinVolume(QStringLiteral(R"(\b(vol(ume)?|tome|tomo|band)\.?\s*\d)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression latinChapter(QStringLiteral(R"(\b(ch(apter)?|chap|ep(isode)?|cap[ií]tulo|cap|chapitre|kapitel)\.?\s*\d)"),
                                                 QRegularExpression::CaseInsensitiveOption);
    const bool numbered = latinChapter.match(title).hasMatch();
    // "Chapter 45: Special Training" is a chapter; "Extra 2" and "番外 1" are not.
    if (cjkExtra.match(title).hasMatch() || (!numbered && latinExtra.match(title).hasMatch()))
        return QStringLiteral("extra");
    const bool cjk = cjkVolume.match(title).hasMatch() && !cjkChapter.match(title).hasMatch();
    const bool latin = latinVolume.match(title).hasMatch() && !numbered;
    return cjk || latin ? QStringLiteral("volume") : QStringLiteral("chapter");
}

namespace {

QString canonicalNumber(QString text) {
    text.replace(QLatin1Char(','), QLatin1Char('.'));
    bool ok = false;
    const double value = text.toDouble(&ok);
    if (!ok || value < 0 || value > 100000 || !std::isfinite(value))
        return {};
    // 12.50 -> 12.5, 012 -> 12, 1e3 never (plain digits only reach here).
    return QString::number(value, 'f', 6).remove(QRegularExpression(QStringLiteral("\\.?0+$")));
}

} // namespace

QString chapterNumber(const QString &number, const QString &title) {
    static const QRegularExpression plain(QStringLiteral(R"(^\s*0*(\d+(?:[.,]\d+)?)\s*$)"));
    if (const auto m = plain.match(number); m.hasMatch())
        return canonicalNumber(m.captured(1));
    // A number field with words in it ("Vol.3 Ch.12") is read as a title.
    for (const auto &text : {number, title}) {
        if (text.trimmed().isEmpty())
            continue;
        static const QRegularExpression latin(
            QStringLiteral(R"((?:\b(?:ch(?:apter|ap)?|ep(?:isode)?|eps|cap(?:[ií]tulo)?|chapitre|kapitel|chuong|ch[uư]ơng|bab|episodio)\.?|#)\s*0*(\d+(?:[.,]\d+)?))"),
            QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
        static const QRegularExpression cjk(QString::fromUtf8(R"((?:第|제)?\s*0*(\d+(?:\.\d+)?)\s*[话話章回화회])"));
        if (const auto m = latin.match(text); m.hasMatch())
            return canonicalNumber(m.captured(1));
        if (const auto m = cjk.match(text); m.hasMatch())
            return canonicalNumber(m.captured(1));
        // Volumes and extras are not numbered chapters.
        if (chapterPart(text) != QLatin1String("chapter"))
            return {};
        static const QRegularExpression prologue(QStringLiteral(R"(\b(prologue|prólogo|prologo|序章|프롤로그)\b)"),
                                                 QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
        if (prologue.match(text).hasMatch())
            return QStringLiteral("0");
        // "12 - Title", "012": a leading number, a volume's taken out first.
        static const QRegularExpression volume(QStringLiteral(R"(\b(?:vol(?:ume)?|tome|tomo|band|s(?:eason)?)\.?\s*\d+)"),
                                               QRegularExpression::CaseInsensitiveOption);
        static const QRegularExpression leading(QStringLiteral(R"(^\D{0,3}0*(\d+(?:[.,]\d+)?))"));
        if (const auto m = leading.match(QString(text).remove(volume).trimmed()); m.hasMatch())
            return canonicalNumber(m.captured(1));
    }
    return {};
}

QString asSaid(const QString &text, const QList<QPair<QString, QString>> &words) {
    if (words.isEmpty())
        return text;
    // Scripts written without spaces: a name there touches other letters.
    const auto runsOn = [](QChar c) {
        switch (c.script()) {
        case QChar::Script_Han:
        case QChar::Script_Hiragana:
        case QChar::Script_Katakana:
        case QChar::Script_Hangul:
        case QChar::Script_Thai: return true;
        default: return !c.isLetterOrNumber();
        }
    };
    // All at once, the longest first, so nothing said is replaced again.
    QStringList parts;
    QHash<QString, QString> said;
    for (const auto &[word, as] : words) {
        const auto w = word.simplified();
        if (w.isEmpty() || said.contains(w.toCaseFolded()))
            continue;
        said.insert(w.toCaseFolded(), as.simplified());
        parts.append(w);
    }
    if (parts.isEmpty())
        return text;
    std::sort(parts.begin(), parts.end(), [](const QString &a, const QString &b) { return a.size() > b.size(); });
    for (auto &w : parts)
        w = (runsOn(w.front()) ? QString() : QStringLiteral("(?<![\\p{L}\\p{N}])")) + QRegularExpression::escape(w) +
            (runsOn(w.back()) ? QString() : QStringLiteral("(?![\\p{L}\\p{N}])"));
    const QRegularExpression find(parts.join(QLatin1Char('|')),
                                  QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
    QString out;
    qsizetype from = 0;
    for (auto it = find.globalMatch(text); it.hasNext();) {
        const auto m = it.next();
        out += QStringView(text).mid(from, m.capturedStart() - from);
        out += said.value(m.captured().toCaseFolded());
        from = m.capturedEnd();
    }
    return out + QStringView(text).mid(from);
}

QList<QPair<int, int>> sentenceSpans(const QString &text) {
    QList<QPair<int, int>> out;
    const auto add = [&](int from, int to) {
        while (from < to && text.at(from).isSpace())
            ++from;
        while (to > from && text.at(to - 1).isSpace())
            --to;
        for (int i = from; i < to; ++i)
            if (text.at(i).isLetterOrNumber()) {
                out.append({from, to - from});
                return;
            }
    };
    QTextBoundaryFinder finder(QTextBoundaryFinder::Sentence, text);
    int start = 0;
    while (finder.toNextBoundary() >= 0) {
        const int end = int(finder.position());
        if (end <= start)
            continue;
        add(start, end);
        start = end;
    }
    if (start < text.size())
        add(start, int(text.size()));
    return out;
}

namespace {

// A character Markdown was told to leave alone ("\\*", "\\["), kept out of
// its way in a block nothing else uses.
constexpr char16_t kLiteral = 0xE000;

// Bold, italics and struck-through words in a stretch without tags.
QString withEmphasis(QString s) {
    if (!s.contains(QLatin1Char('*')) && !s.contains(QLatin1Char('_')) && !s.contains(QLatin1Char('~')))
        return s;
    static const QRegularExpression both(QStringLiteral(R"((?<![\w*])(\*\*\*|___)(?=\S)(.*?\S)\1(?![\w*]))"), QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression bold(QStringLiteral(R"((\*\*|__)(?=\S)(.*?\S)\1)"), QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression italic(QStringLiteral(R"((?<![\w*])([*_])(?=[^\s*_])([^*_\n]*?[^\s*_])\1(?![\w*]))"));
    static const QRegularExpression struck(QStringLiteral(R"(~~(?=\S)(.*?\S)~~)"));
    s.replace(both, QStringLiteral("<b><i>\\2</i></b>"));
    s.replace(bold, QStringLiteral("<b>\\2</b>"));
    s.replace(italic, QStringLiteral("<i>\\2</i>"));
    s.replace(struck, QStringLiteral("\\1"));
    return s;
}

} // namespace

QString styledSummary(const QString &text) {
    static const QRegularExpression tag(QStringLiteral(R"(</?(?:br|p|div|i|em|b|strong|u|s|a|span|font|small|center|blockquote|ul|ol|li|hr|h[1-6]|table|tr|td|tbody|img|pre|code|sup|sub)(?:\s[^<>]*)?/?>)"),
                                        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression ends(QStringLiteral(R"(^<(?:/(?:p|div|h[1-6]|blockquote|li|tr|ul|ol)|br|hr)\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kept(QStringLiteral(R"(^<(/?)(b|strong|i|em)\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression escaped(QStringLiteral(R"(\\([!-/:-@\[-`{-~]))"));
    static const QRegularExpression loose(QStringLiteral(R"(&(?!#\d+;|#x[\da-fA-F]+;|[a-zA-Z][a-zA-Z0-9]*;))"));
    static const QRegularExpression picture(QStringLiteral(R"(!\[[^\]\n]*\]\([^()\s]*\))"));
    static const QRegularExpression link(QStringLiteral(R"(\[([^\[\]\n]+)\]\((?:[^()\s]|\([^()\s]*\))+(?:\s+"[^"\n]*")?\))"));
    static const QRegularExpression rule(QStringLiteral(R"(^[ \t]*(?:(?:-[ \t]*){3,}|(?:\*[ \t]*){3,}|(?:_[ \t]*){3,}|={3,})$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression heading(QStringLiteral(R"(^[ \t]*#{1,6}[ \t]+(.+?)[ \t]*#*$)"), QRegularExpression::MultilineOption);
    static const QRegularExpression bullet(QStringLiteral(R"(^([ \t]*)[*+-][ \t]+(?=\S))"), QRegularExpression::MultilineOption);
    static const QRegularExpression quote(QStringLiteral(R"(^[ \t]*>[ \t]?)"), QRegularExpression::MultilineOption);
    static const QRegularExpression code(QStringLiteral(R"(`+([^`\n]+)`+)"));
    static const QRegularExpression lines(QStringLiteral(R"(\n[ \t]*(?:\n[ \t]*)+)"));

    auto s = text;
    s.replace(QLatin1String("\r\n"), QLatin1String("\n")).replace(QLatin1Char('\r'), QLatin1Char('\n'));
    s.replace(QLatin1String("\\\n"), QLatin1String("\n"));
    if (s.contains(QLatin1Char('\\'))) {
        QString out;
        qsizetype from = 0;
        for (auto it = escaped.globalMatch(s); it.hasNext();) {
            const auto m = it.next();
            out += s.mid(from, m.capturedStart() - from) + QChar(kLiteral + m.capturedView(1).front().unicode());
            from = m.capturedEnd();
        }
        s = out + s.mid(from);
    }

    // Tags out first, so that what is left of < and > is only text. In HTML
    // with its own line breaks, those of the source are just spaces.
    const bool html = s.contains(tag);
    if (html) {
        if (s.contains(QLatin1String("<br"), Qt::CaseInsensitive) || s.contains(QLatin1String("<p"), Qt::CaseInsensitive))
            s.replace(QLatin1Char('\n'), QLatin1Char(' '));
        QString out;
        qsizetype from = 0;
        for (auto it = tag.globalMatch(s); it.hasNext();) {
            const auto m = it.next();
            out += s.mid(from, m.capturedStart() - from);
            from = m.capturedEnd();
            if (ends.matchView(m.capturedView()).hasMatch())
                out += QLatin1Char('\n');
            else if (const auto k = kept.matchView(m.capturedView()); k.hasMatch())
                out += QChar(kLiteral + (k.capturedView(2).front().toLower() == QLatin1Char('b') || k.capturedView(2).front().toLower() == QLatin1Char('s') ? 1 : 3)
                             + (k.capturedLength(1) ? 1 : 0));
        }
        s = out + s.mid(from);
    }
    s.replace(loose, QStringLiteral("&amp;"));
    s.replace(picture, QString());
    s.replace(link, QStringLiteral("\\1"));
    s.replace(rule, QString());
    s.replace(quote, QString());
    s.replace(heading, QStringLiteral("**\\1**"));
    s.replace(bullet, QStringLiteral("\\1• "));
    s.replace(code, QStringLiteral("\\1"));
    s.replace(QLatin1Char('<'), QLatin1String("&lt;")).replace(QLatin1Char('>'), QLatin1String("&gt;"));
    s = withEmphasis(s);
    s = s.trimmed();
    s.replace(lines, QStringLiteral("\n\n"));

    QString out;
    out.reserve(s.size() + 64);
    for (const QChar c : std::as_const(s)) {
        const auto at = c.unicode() - kLiteral;
        if (c == QLatin1Char('\n'))
            out += QLatin1String("<br>");
        else if (at == 1 || at == 2)
            out += at == 1 ? QLatin1String("<b>") : QLatin1String("</b>");
        else if (at == 3 || at == 4)
            out += at == 3 ? QLatin1String("<i>") : QLatin1String("</i>");
        else if (at > 4 && at < 0x80)
            out += QString(QChar(at)).toHtmlEscaped();
        else
            out += c;
    }
    return out;
}

QString plainSummary(const QString &text) {
    static const QRegularExpression entity(QStringLiteral(R"(&(#\d+|#x[\da-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);)"));
    static const QHash<QString, QString> named{
        {"amp", "&"}, {"lt", "<"}, {"gt", ">"}, {"quot", "\""}, {"apos", "'"}, {"nbsp", " "}, {"mdash", "—"}, {"ndash", "–"},
        {"hellip", "…"}, {"lsquo", "‘"}, {"rsquo", "’"}, {"ldquo", "“"}, {"rdquo", "”"}};
    auto s = styledSummary(text);
    s.replace(QLatin1String("<br>"), QLatin1String("\n"));
    for (const auto *mark : {"<b>", "</b>", "<i>", "</i>"})
        s.remove(QLatin1String(mark));
    if (!s.contains(QLatin1Char('&')))
        return s;
    QString out;
    qsizetype from = 0;
    for (auto it = entity.globalMatch(s); it.hasNext();) {
        const auto m = it.next();
        const auto name = m.captured(1);
        QString sign;
        if (name.startsWith(QLatin1Char('#'))) {
            const bool hex = name.startsWith(QLatin1String("#x"));
            const auto number = name.mid(hex ? 2 : 1).toUInt(nullptr, hex ? 16 : 10);
            if (number > 0 && number <= 0x10FFFF)
                sign = QString::fromUcs4(reinterpret_cast<const char32_t *>(&number), 1);
        } else
            sign = named.value(name);
        out += s.mid(from, m.capturedStart() - from) + (sign.isEmpty() ? m.captured() : sign);
        from = m.capturedEnd();
    }
    return out + s.mid(from);
}

QString sizeText(qint64 bytes) {
    double value = double(std::max<qint64>(0, bytes));
    int unit = 0;
    for (; value >= 1024 && unit < 6; ++unit)
        value /= 1024;
    // A decimal where it says something: 3.4 MB, 12.6 GB, but 28 MB and 1 GB.
    const bool whole = unit < 2 || (unit == 2 && value >= 10) || value >= 100 || qRound(value * 10) % 10 == 0;
    return QLocale().formattedDataSize(std::max<qint64>(0, bytes), whole ? 0 : 1, QLocale::DataSizeTraditionalFormat);
}

} // namespace sc
