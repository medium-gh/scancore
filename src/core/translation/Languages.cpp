#include "Languages.h"

#include <QHash>
#include <QLocale>
#include <QRegularExpression>
#include <QSet>

#include <algorithm>

namespace sc::translation {

QString canonical(const QString &code) {
    auto c = code.trimmed().toLower();
    c.replace(QLatin1Char('_'), QLatin1Char('-'));
    // What names no one language: every language, several, none, unknown.
    static const QSet<QString> none{"",    "*",   "all", "any",   "multi", "multiple", "mul",  "und",
                                    "zxx", "xx",  "c",   "posix", "other", "auto",     "none", "unknown"};
    if (none.contains(c))
        return {};
    const auto parts = c.split(QLatin1Char('-'), Qt::SkipEmptyParts);
    if (parts.isEmpty())
        return {};
    auto base = parts.first();
    // Old and other names for the same languages.
    static const QHash<QString, QString> aliases{{"in", "id"},  {"iw", "he"},  {"ji", "yi"},  {"jw", "jv"}, {"tl", "fil"},
                                                 {"nb", "no"},  {"nn", "no"},  {"cmn", "zh"}, {"yue", "zh"}, {"jp", "ja"},
                                                 {"kr", "ko"},  {"cn", "zh"},  {"eng", "en"}, {"spa", "es"}, {"jpn", "ja"},
                                                 {"kor", "ko"}, {"zho", "zh"}, {"chi", "zh"}, {"por", "pt"}, {"fra", "fr"},
                                                 {"fre", "fr"}, {"deu", "de"}, {"ger", "de"}, {"ita", "it"}, {"rus", "ru"},
                                                 {"vie", "vi"}, {"tha", "th"}, {"ind", "id"}, {"tur", "tr"}, {"pol", "pl"},
                                                 {"ara", "ar"}, {"hin", "hi"}};
    base = aliases.value(base, base);
    const auto rest = parts.mid(1);
    if (base == QLatin1String("zh")) {
        // Traditional: said so, or the places that write it.
        for (const auto &p : rest)
            if (p == QLatin1String("hant") || p == QLatin1String("tw") || p == QLatin1String("hk") || p == QLatin1String("mo"))
                return QStringLiteral("zh-Hant");
        return base;
    }
    if (base == QLatin1String("pt")) {
        for (const auto &p : rest) {
            if (p == QLatin1String("br"))
                return QStringLiteral("pt-BR");
            if (p == QLatin1String("pt"))
                return QStringLiteral("pt-PT");
        }
        return base;
    }
    // A code is two or three letters.
    if (base.size() < 2 || base.size() > 3)
        return {};
    for (const auto ch : base)
        if (ch < QLatin1Char('a') || ch > QLatin1Char('z'))
            return {};
    return base;
}

QString baseOf(const QString &code) { return canonical(code).section(QLatin1Char('-'), 0, 0); }

bool sameLanguage(const QString &a, const QString &b) {
    const auto x = canonical(a), y = canonical(b);
    if (x.isEmpty() || y.isEmpty())
        return false;
    // Simplified and Traditional Chinese are translated between.
    if (baseOf(x) == QLatin1String("zh"))
        return x == y;
    return baseOf(x) == baseOf(y);
}

QString scriptOfLanguage(const QString &code) {
    const auto base = baseOf(code);
    if (base.isEmpty())
        return {};
    static const QHash<QString, QString> scripts{
        {"ko", "hangul"},   {"ja", "kana"},     {"zh", "han"},      {"ru", "cyrillic"}, {"uk", "cyrillic"}, {"bg", "cyrillic"},
        {"be", "cyrillic"}, {"sr", "cyrillic"}, {"mk", "cyrillic"}, {"kk", "cyrillic"}, {"mn", "cyrillic"}, {"ar", "arabic"},
        {"fa", "arabic"},   {"ur", "arabic"},   {"ps", "arabic"},   {"th", "thai"},     {"hi", "devanagari"}, {"mr", "devanagari"},
        {"ne", "devanagari"}, {"el", "greek"},  {"he", "hebrew"},   {"yi", "hebrew"},   {"ka", "georgian"}, {"hy", "armenian"},
        {"bn", "bengali"},  {"ta", "tamil"},    {"te", "telugu"},   {"km", "khmer"},    {"lo", "lao"},      {"my", "myanmar"}};
    return scripts.value(base, QStringLiteral("latin"));
}

namespace {

// The commonest short words of Latin-script languages, which other
// languages here rarely use. A word in several lists counts for each.
const QHash<QString, QStringList> &commonWords() {
    static const QHash<QString, QStringList> words{
        {"en", {"the", "and", "you", "is", "are", "to", "of", "it", "that", "what", "this", "with", "was", "my", "me", "your", "be", "have",
                "not", "do", "don't", "i'm", "it's", "we", "he", "she", "they", "for", "but", "just", "can", "will", "there", "here", "where",
                "why", "how", "who", "did", "no", "yes", "all", "know", "get", "go", "going", "come", "him", "her", "our", "if", "so", "i"}},
        {"es", {"el", "la", "los", "las", "de", "que", "y", "en", "es", "un", "una", "por", "con", "para", "lo", "qué", "se", "te", "mi",
                "tu", "está", "pero", "como", "eso", "esto", "ya", "yo", "del", "al", "más", "muy", "sí", "también", "porque", "dónde",
                "cómo", "aquí", "nada", "estoy", "eres", "soy", "hay", "le"}},
        {"fr", {"le", "la", "les", "de", "des", "et", "est", "un", "une", "que", "qui", "je", "tu", "il", "elle", "nous", "vous", "pas",
                "ne", "ce", "c'est", "en", "du", "pour", "avec", "mais", "sur", "moi", "toi", "suis", "es", "j'ai", "au", "aux", "ça", "très",
                "oui", "non", "quoi", "où", "comme", "tout", "bien"}},
        {"de", {"der", "die", "das", "und", "ist", "nicht", "ich", "du", "er", "sie", "es", "ein", "eine", "zu", "mit", "den", "dem", "auf",
                "was", "wir", "ihr", "aber", "so", "wie", "mich", "mir", "dich", "dir", "bin", "bist", "sind", "hast", "habe", "auch", "noch",
                "nur", "doch", "ja", "nein", "wo", "warum", "hier", "jetzt", "kein", "keine"}},
        {"it", {"il", "lo", "la", "che", "di", "e", "è", "non", "un", "una", "per", "con", "mi", "ti", "io", "tu", "sono", "ma", "cosa",
                "questo", "quello", "gli", "le", "del", "della", "ci", "si", "sei", "anche", "perché", "dove", "come", "qui", "ho", "hai",
                "più", "molto", "niente", "sì"}},
        {"pt", {"o", "a", "os", "as", "de", "que", "e", "não", "é", "um", "uma", "em", "para", "com", "eu", "você", "ele", "ela", "isso",
                "mas", "por", "do", "da", "no", "na", "meu", "minha", "se", "está", "estou", "também", "aqui", "onde", "porque", "muito",
                "nada", "sim", "tudo", "ao", "dos", "das", "vai"}},
        {"nl", {"de", "het", "een", "en", "is", "niet", "ik", "je", "jij", "wat", "dat", "van", "op", "te", "in", "zijn", "maar", "met",
                "voor", "hij", "ze", "we", "er", "mijn", "jouw", "ook", "nog", "wel", "hier", "waar", "waarom", "geen", "naar"}},
        {"id", {"yang", "dan", "di", "ini", "itu", "aku", "kamu", "tidak", "apa", "ada", "dengan", "ke", "dari", "saya", "akan", "untuk",
                "juga", "sudah", "bisa", "dia", "kita", "kau", "tak", "kalian", "mereka", "sini", "sana", "kenapa", "bagaimana", "siapa",
                "harus", "lagi", "jadi", "begitu", "saja"}},
        {"tr", {"bir", "ve", "bu", "da", "de", "ne", "ben", "sen", "için", "değil", "mi", "çok", "ama", "gibi", "var", "yok", "şey",
                "ile", "daha", "neden", "nasıl", "burada", "şimdi", "evet", "hayır", "seni", "beni", "onu", "musun", "mısın"}},
        {"pl", {"w", "nie", "to", "się", "na", "że", "jest", "z", "co", "jak", "ale", "ja", "ty", "do", "tak", "jestem", "mnie", "czy",
                "już", "po", "o", "jesteś", "mi", "cię", "tu", "tutaj", "dlaczego", "gdzie", "tego", "jego", "jej"}},
        {"fil", {"ang", "ng", "sa", "mga", "ko", "mo", "na", "ako", "ikaw", "siya", "hindi", "ito", "at", "ka", "ba", "lang", "naman",
                 "kung", "may", "ay", "niya", "kayo", "tayo", "kami", "sila", "po", "talaga", "dito", "ano", "bakit"}},
        {"sv", {"och", "det", "att", "är", "jag", "du", "en", "inte", "som", "på", "med", "har", "för", "vad", "han", "hon", "vi", "de",
                "den", "så", "men", "mig", "dig", "här", "var", "varför", "nej", "ja"}},
        {"da", {"og", "det", "at", "er", "jeg", "du", "en", "ikke", "som", "på", "med", "har", "for", "hvad", "han", "hun", "vi", "de",
                "den", "så", "men", "mig", "dig", "her", "hvor", "hvorfor", "nej", "ja"}},
        {"fi", {"ja", "on", "ei", "se", "että", "minä", "sinä", "hän", "mitä", "mutta", "kun", "niin", "tämä", "oli", "olen", "me", "te",
                "en", "et", "mikä", "missä", "miksi", "kyllä", "nyt", "täällä"}},
        {"cs", {"a", "je", "se", "na", "to", "že", "v", "ne", "co", "jsem", "jak", "ale", "já", "ty", "tak", "by", "být", "už", "mě", "tě",
                "jsi", "tady", "proč", "kde", "ano"}},
        {"hu", {"a", "az", "és", "hogy", "nem", "egy", "ez", "is", "de", "van", "én", "te", "mi", "meg", "csak", "már", "mit", "itt",
                "miért", "hol", "igen", "vagy", "volt"}},
        {"ro", {"și", "în", "nu", "este", "de", "la", "că", "un", "o", "pe", "ce", "cu", "eu", "tu", "mai", "sunt", "ai", "să", "am",
                "ești", "aici", "unde", "da"}},
    };
    return words;
}

// Letters only one of these languages uses.
const QHash<QString, QString> &telltales() {
    static const QHash<QString, QString> marks{{"es", "ñ¿¡"}, {"pt", "ãõ"}, {"de", "ß"}, {"tr", "ğışİ"}, {"pl", "łąęśźżń"},
                                               {"cs", "ěřůčš"}, {"ro", "ăâîșțşţ"}, {"hu", "őű"}, {"fr", "œçèêëàù"}, {"it", "ò"},
                                               {"da", "øæ"}, {"sv", "å"}};
    return marks;
}

bool vietnamese(QChar c) {
    static const QString letters = QStringLiteral("ơưđạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ");
    return letters.contains(c.toLower());
}

} // namespace

Guess guessLanguage(const QString &text) {
    int hangul = 0, kana = 0, han = 0, cyrillic = 0, arabic = 0, thai = 0, devanagari = 0, greek = 0, hebrew = 0, latin = 0, viet = 0;
    int ukrainian = 0, persian = 0;
    for (const auto c : text) {
        const auto u = c.unicode();
        if ((u >= 0xAC00 && u <= 0xD7AF) || (u >= 0x1100 && u <= 0x11FF) || (u >= 0x3130 && u <= 0x318F)) ++hangul;
        else if ((u >= 0x3040 && u <= 0x30FF) || (u >= 0x31F0 && u <= 0x31FF) || (u >= 0xFF66 && u <= 0xFF9F)) ++kana;
        else if ((u >= 0x4E00 && u <= 0x9FFF) || (u >= 0x3400 && u <= 0x4DBF)) ++han;
        else if (u >= 0x0400 && u <= 0x04FF) {
            ++cyrillic;
            if (u == 0x0456 || u == 0x0457 || u == 0x0454 || u == 0x0491 || u == 0x0406 || u == 0x0407 || u == 0x0404 || u == 0x0490)
                ++ukrainian;
        } else if (u >= 0x0600 && u <= 0x06FF) {
            ++arabic;
            if (u == 0x067E || u == 0x0686 || u == 0x0698 || u == 0x06AF || u == 0x06CC)
                ++persian;
        } else if (u >= 0x0E00 && u <= 0x0E7F) ++thai;
        else if (u >= 0x0900 && u <= 0x097F) ++devanagari;
        else if (u >= 0x0370 && u <= 0x03FF) ++greek;
        else if (u >= 0x0590 && u <= 0x05FF) ++hebrew;
        else if (c.isLetter() && (u < 0x0250 || (u >= 0x1E00 && u <= 0x1EFF))) {
            ++latin;
            if (vietnamese(c))
                ++viet;
        }
    }
    const int letters = hangul + kana + han + cyrillic + arabic + thai + devanagari + greek + hebrew + latin;
    if (!letters)
        return {};
    // Han with kana is Japanese; Hangul wins over the Han a Korean page may
    // have; otherwise the script most letters are in.
    const auto most = std::max({hangul, kana + han, cyrillic, arabic, thai, devanagari, greek, hebrew, latin});
    if (hangul && hangul == most) return {QStringLiteral("ko"), QStringLiteral("hangul"), true};
    if (kana + han == most && (kana || han)) {
        if (kana && kana * 10 >= han) return {QStringLiteral("ja"), QStringLiteral("kana"), true};
        if (kana) return {QStringLiteral("ja"), QStringLiteral("kana"), false};
        return {QStringLiteral("zh"), QStringLiteral("han"), true};
    }
    if (cyrillic == most) return {ukrainian ? QStringLiteral("uk") : QStringLiteral("ru"), QStringLiteral("cyrillic"), true};
    if (arabic == most) return {persian ? QStringLiteral("fa") : QStringLiteral("ar"), QStringLiteral("arabic"), true};
    if (thai == most) return {QStringLiteral("th"), QStringLiteral("thai"), true};
    if (devanagari == most) return {QStringLiteral("hi"), QStringLiteral("devanagari"), true};
    if (greek == most) return {QStringLiteral("el"), QStringLiteral("greek"), true};
    if (hebrew == most) return {QStringLiteral("he"), QStringLiteral("hebrew"), true};

    // Latin: Vietnamese by its letters, the rest by their words.
    if (viet >= 2 || (viet && latin < 12)) return {QStringLiteral("vi"), QStringLiteral("latin"), true};
    static const QRegularExpression split(QStringLiteral("[^\\p{L}']+"));
    const auto lower = text.toLower();
    const auto words = lower.split(split, Qt::SkipEmptyParts);
    QHash<QString, double> score;
    for (auto it = commonWords().cbegin(); it != commonWords().cend(); ++it) {
        int hits = 0;
        for (const auto &w : words)
            if (it.value().contains(w))
                ++hits;
        if (hits)
            score[it.key()] += hits;
    }
    for (auto it = telltales().cbegin(); it != telltales().cend(); ++it)
        for (const auto c : it.value())
            if (lower.contains(c))
                score[it.key()] += 1.5;
    QString best, second;
    for (auto it = score.cbegin(); it != score.cend(); ++it) {
        if (best.isEmpty() || it.value() > score.value(best)) {
            second = best;
            best = it.key();
        } else if (second.isEmpty() || it.value() > score.value(second)) {
            second = it.key();
        }
    }
    if (best.isEmpty())
        return {QString(), QStringLiteral("latin"), false};
    const double top = score.value(best), next = second.isEmpty() ? 0 : score.value(second);
    const bool sure = top >= 2 && top >= next * 1.5 + 0.5;
    return {best, QStringLiteral("latin"), sure};
}

Source sourceFor(const QString &declared, const QStringList &texts) {
    const auto said = canonical(declared);
    const auto guess = guessLanguage(texts.join(QLatin1Char('\n')));
    if (said.isEmpty())
        return {canonical(guess.language), guess.sure};
    // A source's language is about the site, not always its pages: text
    // plainly in another script is in another language. Han text from a
    // Japanese source stays Japanese (kanji only).
    if (guess.sure && !guess.script.isEmpty()) {
        const auto saidScript = scriptOfLanguage(said);
        const bool compatible = saidScript == guess.script || (saidScript == QLatin1String("kana") && guess.script == QLatin1String("han"));
        if (!compatible)
            return {canonical(guess.language), true};
    }
    return {said, true};
}

QString deeplTarget(const QString &code) {
    const auto c = canonical(code);
    if (c == QLatin1String("en")) return QStringLiteral("EN-US");
    if (c == QLatin1String("pt") || c == QLatin1String("pt-BR")) return QStringLiteral("PT-BR");
    if (c == QLatin1String("pt-PT")) return QStringLiteral("PT-PT");
    if (c == QLatin1String("zh")) return QStringLiteral("ZH-HANS");
    if (c == QLatin1String("zh-Hant")) return QStringLiteral("ZH-HANT");
    if (c == QLatin1String("no")) return QStringLiteral("NB");
    return c.toUpper();
}

QString deeplSource(const QString &code) {
    const auto base = baseOf(code);
    return base == QLatin1String("no") ? QStringLiteral("NB") : base.toUpper();
}

QString googleCode(const QString &code) {
    const auto c = canonical(code);
    if (c == QLatin1String("zh")) return QStringLiteral("zh-CN");
    if (c == QLatin1String("zh-Hant")) return QStringLiteral("zh-TW");
    if (c == QLatin1String("pt-BR")) return QStringLiteral("pt");
    if (c == QLatin1String("fil")) return QStringLiteral("tl");
    if (c == QLatin1String("he")) return QStringLiteral("iw");
    return c;
}

QString nameForPrompt(const QString &code) {
    const auto c = canonical(code);
    if (c == QLatin1String("zh")) return QStringLiteral("Simplified Chinese");
    if (c == QLatin1String("zh-Hant")) return QStringLiteral("Traditional Chinese");
    if (c == QLatin1String("pt-BR")) return QStringLiteral("Brazilian Portuguese");
    if (c == QLatin1String("pt-PT")) return QStringLiteral("European Portuguese");
    if (c == QLatin1String("fil")) return QStringLiteral("Filipino");
    if (c.isEmpty())
        return code;
    const QLocale locale(c);
    const auto name = QLocale::languageToString(locale.language());
    return name.isEmpty() || locale.language() == QLocale::C ? c : name;
}

} // namespace sc::translation
