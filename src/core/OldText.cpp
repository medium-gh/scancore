#include "OldText.h"

#include "Text.h"

#include <QHash>
#include <QLocale>
#include <QRegularExpression>
#include <QStringDecoder>

#include <algorithm>
#include <array>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#elif defined(Q_OS_ANDROID)
#include <QJniEnvironment>
#include <QJniObject>
#elif defined(Q_OS_DARWIN)
#include <CoreFoundation/CoreFoundation.h>
#else
#include <iconv.h>
#endif

namespace sc {

QString fromCodepage(const QByteArray &bytes, int codepage) {
    if (bytes.isEmpty())
        return {};
#ifdef Q_OS_WIN
    const int size = MultiByteToWideChar(UINT(codepage), 0, bytes.constData(), int(bytes.size()), nullptr, 0);
    if (size > 0) {
        QString out(size, Qt::Uninitialized);
        MultiByteToWideChar(UINT(codepage), 0, bytes.constData(), int(bytes.size()), reinterpret_cast<wchar_t *>(out.data()), size);
        return out;
    }
#elif defined(Q_OS_ANDROID)
    static const QHash<int, const char *> names{{874, "windows-874"}, {932, "windows-31j"}, {936, "GB18030"}, {949, "x-windows-949"}, {950, "Big5"}};
    const auto name = names.contains(codepage) ? QString::fromLatin1(names.value(codepage)) : QStringLiteral("windows-%1").arg(codepage);
    QJniEnvironment env;
    const auto data = env->NewByteArray(jsize(bytes.size()));
    env->SetByteArrayRegion(data, 0, jsize(bytes.size()), reinterpret_cast<const jbyte *>(bytes.constData()));
    const QJniObject text("java/lang/String", "([BLjava/lang/String;)V", data, QJniObject::fromString(name).object<jstring>());
    env->DeleteLocalRef(data);
    // (A name this Android does not know.)
    if (!env.checkAndClearExceptions() && text.isValid())
        return text.toString();
#elif defined(Q_OS_DARWIN)
    const auto encoding = CFStringConvertWindowsCodepageToEncoding(UInt32(codepage));
    if (encoding != kCFStringEncodingInvalidId) {
        if (const auto text = CFStringCreateWithBytes(nullptr, reinterpret_cast<const UInt8 *>(bytes.constData()), bytes.size(), encoding, false)) {
            const auto out = QString::fromCFString(text);
            CFRelease(text);
            return out;
        }
    }
#else
    const auto name = codepage == 936 ? QByteArray("GB18030") : codepage == 950 ? QByteArray("BIG5-HKSCS") : "CP" + QByteArray::number(codepage);
    const auto convert = iconv_open("UTF-16LE", name.constData());
    if (convert != iconv_t(-1)) {
        QString out(bytes.size() * 2 + 8, Qt::Uninitialized);
        auto *in = const_cast<char *>(bytes.constData());
        auto *to = reinterpret_cast<char *>(out.data());
        size_t left = size_t(bytes.size()), room = size_t(out.size()) * 2;
        while (left > 0 && room >= 2) {
            if (iconv(convert, &in, &left, &to, &room) != size_t(-1) || left == 0)
                break;
            // One it does not know.
            ++in;
            --left;
            *to++ = char(0xfd);
            *to++ = char(0xff);
            room -= 2;
        }
        iconv_close(convert);
        out.truncate((to - reinterpret_cast<char *>(out.data())) / 2);
        return out;
    }
#endif
    return QString::fromLatin1(bytes);
}

int codepageOf(const QString &label) {
    static const QHash<QString, int> known{
        {"gbk", 936}, {"gb2312", 936}, {"gb18030", 936}, {"xgbk", 936}, {"big5", 950}, {"big5hkscs", 950}, {"shiftjis", 932}, {"sjis", 932},
        {"xsjis", 932}, {"windows31j", 932}, {"euckr", 949}, {"ksc56011987", 949}, {"tis620", 874}, {"iso88591", 1252}, {"latin1", 1252},
        {"iso88592", 1250}, {"iso88599", 1254}};
    auto key = label.trimmed().toLower();
    static const QRegularExpression page(QStringLiteral("^(?:x-)?(?:windows|cp)-?(\\d{3,4})$"));
    if (const auto m = page.match(key); m.hasMatch())
        return m.captured(1).toInt();
    return known.value(key.remove(QLatin1Char('-')).remove(QLatin1Char('_')).remove(QLatin1Char(':')));
}

bool isUtf8(const QByteArray &bytes) {
    QStringDecoder utf8(QStringDecoder::Utf8, QStringDecoder::Flag::Stateless);
    [[maybe_unused]] const QString text = utf8(bytes);
    return !utf8.hasError();
}

namespace {

// The most used letters of a script in its code page, and how much of a text
// they make up there.
struct Script {
    int codepage;
    std::array<uchar, 6> letters;
};
constexpr Script kScripts[] = {
    {1251, {0xEE, 0xE5, 0xE0, 0xE8, 0xED, 0xF2}}, // о е а и н т
    {1253, {0xE1, 0xEF, 0xE9, 0xF4, 0xE5, 0xED}}, // α ο ι τ ε ν
    {1255, {0xE9, 0xE4, 0xE5, 0xEC, 0xE0, 0xF8}}, // י ה ו ל א ר
    {1256, {0xC7, 0xE1, 0xED, 0xE3, 0xE6, 0xE4}}, // ا ل ي م و ن
    {874, {0xD2, 0xB9, 0xC3, 0xCD, 0xA1, 0xE0}},  // า น ร อ ก เ
};
// …and the most used characters of those written in two bytes.
struct Wide {
    int codepage;
    std::array<quint16, 8> signs;
};
constexpr Wide kWide[] = {
    {936, {0xB5C4, 0xCED2, 0xC4E3, 0xCAC7, 0xC1CB, 0xB2BB, 0xD4DA, 0xC8CB}}, // 的 我 你 是 了 不 在 人
    {950, {0xAABA, 0xA7DA, 0xA741, 0xAC4F, 0xA446, 0xA4A3, 0xA662, 0xA448}}, // the same, in Taiwan's
    {949, {0xC0CC, 0xB4D9, 0xB4C2, 0xBFA1, 0xB0A1, 0xC0BB, 0xC1F6, 0xB0ED}}, // 이 다 는 에 가 을 지 고
};

int ofLanguage(const QString &language) {
    static const QHash<QString, int> pages{
        {"ru", 1251}, {"uk", 1251}, {"bg", 1251}, {"sr", 1251}, {"mk", 1251}, {"be", 1251}, {"el", 1253}, {"tr", 1254}, {"az", 1254}, {"he", 1255},
        {"ar", 1256}, {"fa", 1256}, {"ur", 1256}, {"lt", 1257}, {"lv", 1257}, {"et", 1257}, {"vi", 1258}, {"th", 874}, {"ja", 932}, {"zh", 936},
        {"ko", 949}, {"pl", 1250}, {"cs", 1250}, {"sk", 1250}, {"hu", 1250}, {"sl", 1250}, {"hr", 1250}, {"bs", 1250}, {"ro", 1250}, {"sq", 1250}};
    // ("Russian", "rus" and "ru-RU" are the same.)
    const auto code = baseLanguage(usualCode(languageCode(language)));
    return pages.value(pages.contains(code) ? code : QLocale::languageToCode(QLocale::codeToLanguage(code), QLocale::ISO639Part1));
}

} // namespace

int guessCodepage(const QByteArray &all, const QString &language) {
    const auto bytes = all.left(200 * 1024);
    const auto at = [&](qsizetype i) { return i < bytes.size() ? uchar(bytes[i]) : uchar(0); };
    std::array<int, 256> count{};
    int high = 0, runs = 0;
    for (qsizetype i = 0; i < bytes.size(); ++i) {
        ++count[at(i)];
        if (at(i) < 0x80)
            continue;
        ++high;
        runs += i == 0 || at(i - 1) < 0x80;
    }
    const int said = ofLanguage(language);
    if (!high)
        return said ? said : 1252;
    // Two bytes each: read as pairs from where a run begins.
    int pairs = 0, kana = 0;
    std::array<int, 3> common{};
    for (qsizetype i = 0; i < bytes.size(); ++i) {
        if (at(i) < 0x81)
            continue;
        const quint16 sign = quint16(at(i) << 8 | at(i + 1));
        ++pairs;
        kana += at(i) == 0x82 && at(i + 1) >= 0x9F && at(i + 1) <= 0xF1;
        kana += at(i) == 0x83 && at(i + 1) >= 0x40 && at(i + 1) <= 0x96;
        for (size_t w = 0; w < std::size(kWide); ++w)
            common[w] += std::find(kWide[w].signs.begin(), kWide[w].signs.end(), sign) != kWide[w].signs.end();
        ++i;
    }
    if (kana * 4 > pairs)
        return 932;
    const auto best = std::max_element(common.begin(), common.end());
    if (*best >= 2 && *best * 25 > pairs)
        return kWide[best - common.begin()].codepage;
    // A letter now and then among Latin ones, or whole words of them?
    if (high < runs * 2) {
        if (said >= 1250 && said != 1251 && said != 1253 && said != 1255 && said != 1256)
            return said;
        const int turkish = count[0xFD] + count[0xFE] + count[0xF0] + count[0xDD];
        const int polish = count[0xB3] + count[0xB9] + count[0x9F] + count[0xBF];
        const int czech = count[0x9E] + count[0x9A] + count[0xEC] + count[0xF8] + count[0xE8];
        if (turkish * 3 > high)
            return 1254;
        if (polish * 4 > high || (count[0x9E] > 0 && czech * 3 > high))
            return 1250;
        return 1252;
    }
    int page = 0, most = 0;
    for (const auto &script : kScripts) {
        int hits = 0;
        for (const auto letter : script.letters)
            hits += count[letter];
        if (hits > most) {
            most = hits;
            page = script.codepage;
        }
    }
    // (Too little of it to tell by: its language knows better.)
    if (said && (high < 40 || most * 3 < high))
        return said;
    return page ? page : said ? said : 1252;
}

QString readableText(const QByteArray &bytes, const QString &language) {
    if (const auto wide = QStringConverter::encodingForData(bytes)) {
        QString text = QStringDecoder(*wide)(bytes);
        if (text.startsWith(QChar(0xFEFF)))
            text.remove(0, 1);
        return text;
    }
    return isUtf8(bytes) ? QString::fromUtf8(bytes) : fromCodepage(bytes, guessCodepage(bytes, language));
}

} // namespace sc
