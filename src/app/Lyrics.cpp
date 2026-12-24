#include "Lyrics.h"

#include "YtMusic.h"
#include "core/Http.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>
#include <QXmlStreamReader>

#include <algorithm>
#include <array>
#include <cmath>

#ifdef Q_OS_ANDROID
#include <QJniObject>
#elif defined(Q_OS_APPLE)
#include <CoreFoundation/CoreFoundation.h>
#else
#include <QLibrary>
#include <QMutex>
#include <QMutexLocker>
#endif

namespace sc::lyrics {

namespace {

const Headers &agent() {
    static const Headers headers{{"User-Agent", "SCANCORE (https://github.com/medium-gh/scancore)"}};
    return headers;
}

QString norm(const QString &s) {
    QString out;
    for (const auto c : s.normalized(QString::NormalizationForm_KD).toLower())
        if (c.isLetterOrNumber())
            out.append(c);
    return out;
}

// "1:02:03.4", "1:02.3", "62.3" and "62.3s" in seconds; -1 when it is none.
double secondsOf(QStringView text) {
    if (text.endsWith(QLatin1Char('s')))
        text.chop(1);
    if (text.isEmpty())
        return -1;
    double out = 0;
    for (const auto part : text.split(QLatin1Char(':'))) {
        bool ok = false;
        const double n = part.toDouble(&ok);
        if (!ok)
            return -1;
        out = out * 60 + n;
    }
    return out;
}

QVariantMap lineOf(double time, double end, const QVariantList &words, const QString &text = QString()) {
    QString all = text;
    if (!words.isEmpty()) {
        all.clear();
        for (const auto &w : words)
            all += w.toMap().value("text").toString();
    }
    QVariantMap out{{"time", time}, {"text", all.trimmed()}};
    if (end > time)
        out.insert("end", end);
    if (words.size() > 1) {
        // The line's text is trimmed: its first and last words are too.
        auto kept = words;
        auto first = kept.first().toMap(), last = kept.last().toMap();
        auto a = first.value("text").toString();
        while (!a.isEmpty() && a.front().isSpace())
            a.remove(0, 1);
        first.insert("text", a);
        kept.first() = first;
        last = kept.last().toMap();
        auto b = last.value("text").toString();
        while (!b.isEmpty() && b.back().isSpace())
            b.chop(1);
        last.insert("text", b);
        kept.last() = last;
        out.insert("words", kept);
    }
    return out;
}

bool isHan(char32_t c) {
    return (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF) || (c >= 0x20000 && c <= 0x323AF) || c == 0x3005 || c == 0x3007;
}
bool isKana(char32_t c) { return (c >= 0x3041 && c <= 0x30FF) || (c >= 0xFF66 && c <= 0xFF9F); }
bool isHangul(char32_t c) { return c >= 0xAC00 && c <= 0xD7A3; }

// A page in another script, spelled by the system. Empty when it can't.
QString systemLatin(const QString &text) {
#ifdef Q_OS_ANDROID
    static const bool can = QJniObject::getStaticField<jint>("android/os/Build$VERSION", "SDK_INT") >= 29;
    if (!can)
        return {};
    const auto way = QJniObject::callStaticObjectMethod("android/icu/text/Transliterator", "getInstance",
                                                        "(Ljava/lang/String;)Landroid/icu/text/Transliterator;",
                                                        QJniObject::fromString(QStringLiteral("Any-Latin")).object<jstring>());
    if (!way.isValid())
        return {};
    return way.callObjectMethod("transliterate", "(Ljava/lang/String;)Ljava/lang/String;", QJniObject::fromString(text).object<jstring>())
        .toString();
#elif defined(Q_OS_APPLE)
    CFMutableStringRef s = CFStringCreateMutable(nullptr, 0);
    CFStringAppendCharacters(s, reinterpret_cast<const UniChar *>(text.utf16()), text.size());
    QString out;
    if (CFStringTransform(s, nullptr, kCFStringTransformToLatin, false))
        out = QString::fromCFString(s);
    CFRelease(s);
    return out;
#else
    // ICU: Windows has its own since 2017, Linux has the one Qt runs on.
    using Open = void *(*)(const char16_t *, qint32, int, const char16_t *, qint32, void *, int *);
    using Run = void (*)(void *, char16_t *, qint32 *, qint32, qint32, qint32 *, int *);
    static Open open = nullptr;
    static Run run = nullptr;
    static void *way = nullptr;
    static QMutex lock;
    QMutexLocker locked(&lock);
    static const bool can = [] {
        const auto load = [](QLibrary &library, const char *suffix) {
            open = reinterpret_cast<Open>(library.resolve(QByteArray("utrans_openU").append(suffix)));
            run = reinterpret_cast<Run>(library.resolve(QByteArray("utrans_transUChars").append(suffix)));
            if (!open || !run)
                return false;
            int status = 0;
            way = open(u"Any-Latin", -1, 0, nullptr, 0, nullptr, &status);
            return way && status <= 0;
        };
#ifdef Q_OS_WIN
        static QLibrary icu(QStringLiteral("icu"));
        return load(icu, "");
#else
        for (int version = 80; version >= 60; --version) {
            auto *icu = new QLibrary(QStringLiteral("icui18n"), version);
            if (icu->load() && load(*icu, ("_" + QByteArray::number(version)).constData()))
                return true;
            delete icu;
        }
        return false;
#endif
    }();
    if (!can)
        return {};
    qint32 length = static_cast<qint32>(text.size()), limit = length;
    const qint32 room = length * 12 + 64;
    QString out = text;
    out.resize(room);
    int status = 0;
    run(way, reinterpret_cast<char16_t *>(out.data()), &length, room, 0, &limit, &status);
    if (status > 0)
        return {};
    out.resize(length);
    return out;
#endif
}

// Japanese with every kanji's reading known, as it is said: a space before
// each word that starts with one, and particles as they sound.
QString spellJapanese(const QList<QPair<QString, bool>> &parts) {
    // `parts`: the line cut where kanji start and end (true: a reading).
    QString kana;
    for (qsizetype i = 0; i < parts.size(); ++i) {
        const auto &[text, reading] = parts.at(i);
        if (reading && !kana.isEmpty() && !kana.back().isSpace())
            kana += QLatin1Char(' ');
        auto t = text;
        // "は" and "へ" on their own after a word are said wa and e.
        const auto space = t.indexOf(QLatin1Char(' '));
        const auto particle = space < 0 ? t : t.left(space);
        const bool ends = space >= 0 || i + 1 >= parts.size() || parts.at(i + 1).second;
        if (!reading && i > 0 && parts.at(i - 1).second && ends) {
            if (particle == QStringLiteral("は") || particle == QStringLiteral("には") || particle == QStringLiteral("では") || particle == QStringLiteral("とは"))
                t.replace(particle.size() - 1, 1, QStringLiteral("わ"));
            else if (particle == QStringLiteral("へ"))
                t.replace(0, 1, QStringLiteral("え"));
        }
        kana += t.replace(QStringLiteral("を"), QStringLiteral("お"));
    }
    return systemLatin(kana).simplified();
}

} // namespace

bool fits(const QString &title, const QString &artist, double duration, const QString &theirTitle, const QString &theirArtist,
          double theirDuration) {
    const auto a = norm(ytm::cleanTitle(title)), b = norm(ytm::cleanTitle(theirTitle));
    if (a.isEmpty() || b.isEmpty() || !(a.contains(b) || b.contains(a)))
        return false;
    const auto x = norm(artist), y = norm(theirArtist);
    if (!x.isEmpty() && !y.isEmpty() && !(x.contains(y) || y.contains(x)))
        return false;
    return duration <= 0 || theirDuration <= 0 || std::abs(duration - theirDuration) <= 4;
}

// The forms ------------------------------------------------------------------

QVariantList fromLrc(const QString &lrc) {
    static const QRegularExpression stamp(QStringLiteral(R"(\[(\d+):(\d+(?:[.:]\d+)?)\])"));
    static const QRegularExpression inside(QStringLiteral(R"(<(\d+):(\d+(?:[.:]\d+)?)>)"));
    const auto at = [](const QRegularExpressionMatch &m) {
        return m.captured(1).toInt() * 60 + m.captured(2).replace(QLatin1Char(':'), QLatin1Char('.')).toDouble();
    };
    QVariantList out;
    for (const auto &raw : lrc.split(QLatin1Char('\n'))) {
        auto it = stamp.globalMatch(raw);
        QList<double> times;
        qsizetype end = 0;
        while (it.hasNext()) {
            const auto m = it.next();
            if (m.capturedStart() != end)
                break;  // stamps only at the start of the line
            times.append(at(m));
            end = m.capturedEnd();
        }
        if (times.isEmpty())
            continue;
        const auto rest = raw.mid(end);
        // Words with their own times: each runs to the next one's.
        QVariantList words;
        double last = -1;
        if (times.size() == 1 && rest.contains(QLatin1Char('<'))) {
            auto w = inside.globalMatch(rest);
            QList<QRegularExpressionMatch> marks;
            while (w.hasNext())
                marks.append(w.next());
            for (qsizetype i = 0; i < marks.size(); ++i) {
                const auto from = marks.at(i).capturedEnd();
                const auto to = i + 1 < marks.size() ? marks.at(i + 1).capturedStart() : rest.size();
                const auto text = rest.mid(from, to - from);
                const double ends = i + 1 < marks.size() ? at(marks.at(i + 1)) : at(marks.at(i)) + 1;
                if (text.trimmed().isEmpty()) {
                    last = at(marks.at(i));
                    continue;
                }
                words.append(QVariantMap{{"at", at(marks.at(i))}, {"end", ends}, {"text", text}});
                last = ends;
            }
        }
        auto text = rest;
        text.remove(inside);
        for (const double t : times)
            out.append(lineOf(t, words.isEmpty() ? -1 : last, words, text));
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("time").toDouble() < b.toMap().value("time").toDouble();
    });
    return out;
}

QVariantList fromTtml(const QString &ttml) {
    QXmlStreamReader xml(ttml);
    struct Line {
        QString key, text;
        double from = -1, to = -1;
        QVariantList words, behind;  // `behind`: the backing voices'
    };
    QList<Line> lines;
    QHash<QString, QString> latin;
    Line line;
    bool inLine = false;
    int background = 0;
    QStringList roles;             // each open span's
    double wordFrom = -1, wordTo = -1;
    bool inLatin = false;
    QString latinKey;
    while (!xml.atEnd()) {
        const auto token = xml.readNext();
        const auto name = xml.name();
        if (token == QXmlStreamReader::StartElement) {
            const auto a = xml.attributes();
            const auto has = [&](QLatin1String attribute) {
                for (const auto &x : a)
                    if (x.name() == attribute)
                        return x.value().toString();
                return QString();
            };
            if (name == QLatin1String("transliteration"))
                inLatin = true;
            else if (name == QLatin1String("text") && inLatin)
                latinKey = has(QLatin1String("for"));
            else if (name == QLatin1String("p")) {
                line = {};
                line.key = has(QLatin1String("key"));
                line.from = secondsOf(has(QLatin1String("begin")));
                line.to = secondsOf(has(QLatin1String("end")));
                inLine = true;
            } else if (name == QLatin1String("br") && inLine)
                line.text += QLatin1Char(' ');
            else if (name == QLatin1String("span") && inLine) {
                const auto role = has(QLatin1String("role"));
                roles.append(role);
                background += role == QLatin1String("x-bg");
                wordFrom = secondsOf(has(QLatin1String("begin")));
                wordTo = secondsOf(has(QLatin1String("end")));
            }
        } else if (token == QXmlStreamReader::EndElement) {
            if (name == QLatin1String("transliteration"))
                inLatin = false;
            else if (name == QLatin1String("text"))
                latinKey.clear();
            else if (name == QLatin1String("span") && inLine && !roles.isEmpty()) {
                background -= roles.takeLast() == QLatin1String("x-bg");
                wordFrom = wordTo = -1;
            } else if (name == QLatin1String("p") && inLine) {
                inLine = false;
                roles.clear();
                background = 0;
                if (line.from >= 0)
                    lines.append(line);
            }
        } else if (token == QXmlStreamReader::Characters) {
            const auto text = xml.text().toString();
            if (!latinKey.isEmpty()) {
                latin[latinKey] += text;
            } else if (inLine) {
                // Translations and the like kept inside the line are left out.
                if (!roles.isEmpty() && !roles.last().isEmpty() && roles.last() != QLatin1String("x-bg"))
                    continue;
                auto &words = background ? line.behind : line.words;
                if (wordFrom >= 0 && !text.trimmed().isEmpty()) {
                    words.append(QVariantMap{{"at", wordFrom}, {"end", std::max(wordFrom, wordTo)}, {"text", text}});
                } else if (!words.isEmpty()) {
                    // The space between two words belongs to the first.
                    auto w = words.last().toMap();
                    if (!w.value("text").toString().endsWith(QLatin1Char(' ')))
                        w.insert("text", w.value("text").toString() + (text.trimmed().isEmpty() ? QStringLiteral(" ") : text));
                    words.last() = w;
                }
                line.text += text;
            }
        }
    }
    QVariantList out;
    for (auto &l : lines) {
        // The voices behind come after the line's own words, as they are sung.
        if (!l.behind.isEmpty() && !l.words.isEmpty()) {
            auto w = l.words.last().toMap();
            if (!w.value("text").toString().endsWith(QLatin1Char(' ')))
                w.insert("text", w.value("text").toString() + QLatin1Char(' '));
            l.words.last() = w;
        }
        l.words += l.behind;
        auto made = lineOf(l.from, l.to, l.words, l.text.simplified());
        if (made.value("text").toString().isEmpty())
            continue;
        if (const auto said = latin.value(l.key).simplified(); !said.isEmpty())
            made.insert("latin", said);
        out.append(made);
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value("time").toDouble() < b.toMap().value("time").toDouble();
    });
    return out;
}

QString unpackKrc(const QByteArray &packed) {
    static constexpr std::array<uchar, 16> mask{64, 71, 97, 119, 94, 50, 116, 71, 81, 54, 49, 45, 206, 210, 110, 105};
    if (!packed.startsWith("krc1"))
        return {};
    QByteArray body = packed.mid(4);
    for (qsizetype i = 0; i < body.size(); ++i)
        body[i] = static_cast<char>(static_cast<uchar>(body.at(i)) ^ mask[i % 16]);
    // qUncompress wants the length first; it grows past a small one.
    return QString::fromUtf8(qUncompress(QByteArray("\0\0\x40\0", 4) + body));
}

QVariantList fromKrc(const QString &krc, QString *about) {
    static const QRegularExpression head(QStringLiteral(R"(^\[(\d+),(\d+)\])"));
    static const QRegularExpression word(QStringLiteral(R"(<(\d+),(\d+),\d+>([^<]*))"));
    static const QRegularExpression credit(
        QStringLiteral(R"(^\s*([^:：]{1,24})\s*[:：])"));
    static const QRegularExpression readings(QStringLiteral(R"((\d)([^\d]+))"));
    QString title, kana;
    QVariantList out;
    bool started = false;  // past the title and who wrote it
    const auto all = krc.split(QLatin1Char('\n'));
    for (auto raw : all) {
        raw.remove(QLatin1Char('\r'));
        if (raw.startsWith(QLatin1String("[ti:")))
            title = raw.mid(4).chopped(1);
        else if (raw.startsWith(QLatin1String("[kana:")))
            kana = raw.mid(6).chopped(1);
        const auto m = head.match(raw);
        if (!m.hasMatch())
            continue;
        const double from = m.captured(1).toDouble() / 1000, length = m.captured(2).toDouble() / 1000;
        QVariantList words;
        auto it = word.globalMatch(raw, m.capturedEnd());
        while (it.hasNext()) {
            const auto w = it.next();
            const double at = from + w.captured(1).toDouble() / 1000;
            const auto text = w.captured(3);
            // A space on its own belongs to the word before it.
            if (text.trimmed().isEmpty()) {
                if (!words.isEmpty()) {
                    auto before = words.last().toMap();
                    before.insert("text", before.value("text").toString() + text);
                    words.last() = before;
                }
                continue;
            }
            words.append(QVariantMap{{"at", at}, {"end", at + w.captured(2).toDouble() / 1000}, {"text", text}});
        }
        out.append(lineOf(from, from + length, words, raw.mid(m.capturedEnd())));
    }
    if (about)
        *about = title;
    // Every kanji's reading, in the order they come in all the lines, the
    // title's too. Used only when they add up.
    if (!kana.isEmpty()) {
        QList<QPair<int, QString>> said;
        auto it = readings.globalMatch(kana);
        int covered = 0;
        while (it.hasNext()) {
            const auto m = it.next();
            said.append({m.captured(1).toInt(), m.captured(2)});
            covered += said.last().first;
        }
        int written = 0;
        for (const auto &l : std::as_const(out))
            for (const char32_t c : l.toMap().value("text").toString().toUcs4())
                written += isHan(c);
        if (written == covered) {
            qsizetype next = 0;
            int left = 0;
            for (auto &l : out) {
                auto map = l.toMap();
                QList<QPair<QString, bool>> parts;
                for (const char32_t c : map.value("text").toString().toUcs4()) {
                    if (isHan(c)) {
                        if (left == 0 && next < said.size()) {
                            // Kanji next to each other are one word.
                            if (!parts.isEmpty() && parts.last().second)
                                parts.last().first += said.at(next).second;
                            else
                                parts.append({said.at(next).second, true});
                            left = said.at(next).first;
                            ++next;
                        }
                        --left;
                    } else if (!parts.isEmpty() && !parts.last().second) {
                        parts.last().first += QString::fromUcs4(&c, 1);
                    } else {
                        parts.append({QString::fromUcs4(&c, 1), false});
                    }
                }
                if (const auto latin = spellJapanese(parts); !latin.isEmpty() && latin != map.value("text").toString())
                    map.insert("latin", latin);
                l = map;
            }
        }
    }
    // The first lines name the song and the people behind it.
    const auto name = norm(title.section(QLatin1Char('('), 0, 0));
    out.removeIf([&](const QVariant &l) {
        const auto text = l.toMap().value("text").toString();
        if (text.isEmpty())
            return true;
        if (started)
            return false;
        const bool names = !name.isEmpty() && norm(text).startsWith(name) && text.contains(QLatin1String(" - "));
        if (names || credit.match(text).hasMatch())
            return true;
        started = true;
        return false;
    });
    return out;
}

// Other scripts --------------------------------------------------------------

QString spellKorean(const QString &text) {
    static const char *const first[] = {"g", "kk", "n", "d", "tt", "r", "m", "b", "pp", "s", "ss", "", "j", "jj", "ch", "k", "t", "p", "h"};
    static const char *const middle[] = {"a", "ae", "ya", "yae", "eo", "e", "yeo", "ye", "o", "wa", "wae", "oe", "yo", "u", "wo", "we", "wi", "yu", "eu", "ui", "i"};
    // A final as it is said at the end, and as it goes on to a vowel: what
    // stays and what moves over.
    static const char *const last[] = {"", "k", "k", "k", "n", "n", "n", "t", "l", "k", "m", "l", "l", "l", "p", "l", "m", "p", "p", "t", "t", "ng", "t", "t", "k", "t", "p", "t"};
    static const char *const moves[] = {"", "g", "kk", "ks", "n", "nj", "n", "d", "r", "lg", "lm", "lb", "ls", "lt", "lp", "r", "m", "b", "ps", "s", "ss", "ng", "j", "ch", "k", "t", "p", ""};
    enum { Nieun = 2, Rieul = 5, Mieum = 6, Silent = 11, Hieut = 18 };
    QString out;
    for (qsizetype i = 0; i < text.size(); ++i) {
        const char16_t c = text.at(i).unicode();
        if (!isHangul(c)) {
            out += text.at(i);
            continue;
        }
        const int code = c - 0xAC00;
        const int lead = code / 588, vowel = code % 588 / 28, tail = code % 28;
        const char16_t before = i > 0 ? text.at(i - 1).unicode() : u' ';
        const int prior = isHangul(before) ? (before - 0xAC00) % 28 : 0;
        // How it starts, after the syllable before it.
        QString start = QString::fromLatin1(first[lead]);
        if (prior) {
            if (lead == Rieul && (prior == 8 || prior == 4 || prior == 13 || prior == 15))
                start = QStringLiteral("l");
            else if (lead == Rieul)
                start = QStringLiteral("n");
            else if (lead == Nieun && (prior == 8 || prior == 13 || prior == 15))
                start = QStringLiteral("l");
            // ㅎ before a hard start makes it a breath: 좋고 is joko.
            else if ((prior == 27 || prior == 6 || prior == 15) && (lead == 0 || lead == 3 || lead == 12))
                start = lead == 0 ? QStringLiteral("k") : lead == 3 ? QStringLiteral("t") : QStringLiteral("ch");
        }
        out += start + QString::fromLatin1(middle[vowel]);
        if (!tail)
            continue;
        const char16_t after = i + 1 < text.size() ? text.at(i + 1).unicode() : u' ';
        if (!isHangul(after)) {
            out += QString::fromLatin1(last[tail]);
            continue;
        }
        const int next = (after - 0xAC00) / 588, nextVowel = (after - 0xAC00) % 588 / 28;
        const auto end = QString::fromLatin1(last[tail]);
        if (next == Silent) {
            // 같이 is gachi, 굳이 is guji.
            if (nextVowel == 20 && (tail == 25 || tail == 7))
                out += tail == 25 ? QStringLiteral("ch") : QStringLiteral("j");
            else
                out += QString::fromLatin1(moves[tail]);
        } else if (next == Nieun || next == Mieum || (next == Rieul && end != QLatin1String("l") && end != QLatin1String("n"))) {
            out += end == QLatin1String("k") ? QStringLiteral("ng") : end == QLatin1String("t") ? QStringLiteral("n")
                 : end == QLatin1String("p") ? QStringLiteral("m") : end;
        } else if (next == Rieul && end == QLatin1String("n")) {
            out += QStringLiteral("l");
        } else if (tail == 27 && (next == 0 || next == 3 || next == 12)) {
            // The breath went to the next one.
        } else {
            out += end;
        }
    }
    return out;
}

void spell(QVariantList &lines) {
    bool kana = false;
    for (const auto &l : std::as_const(lines))
        for (const char32_t c : l.toMap().value("text").toString().toUcs4())
            kana = kana || isKana(c);
    for (auto &l : lines) {
        auto map = l.toMap();
        const auto text = map.value("text").toString();
        bool other = false, han = false, hangul = false, more = false;
        for (const char32_t c : text.toUcs4()) {
            han = han || isHan(c);
            hangul = hangul || isHangul(c);
            const auto script = QChar::script(c);
            const bool foreign = QChar::isLetter(c) && script != QChar::Script_Latin && script != QChar::Script_Common && script != QChar::Script_Inherited;
            other = other || foreign;
            more = more || (foreign && !isHangul(c));
        }
        // One that came with the lyrics stays, unless it says the same again.
        // Korean ones come in syllables, which read worse than its words.
        if (map.contains("latin") && (!other || !hangul || more)) {
            if (!other)
                map.remove("latin");
            l = map;
            continue;
        }
        // Kanji without their readings would come out as Chinese.
        if (!other || (kana && han))
            continue;
        const auto korean = hangul ? spellKorean(text) : text;
        const auto latin = (more ? systemLatin(korean) : korean).simplified();
        if (!latin.isEmpty() && latin != text)
            map.insert("latin", latin);
        l = map;
    }
}

// Where they come from ---------------------------------------------------------

QVariantMap lrclib(const QString &title, const QString &artist, const QString &album, double duration) {
    auto answerOf = [](const QJsonObject &o) -> QVariantMap {
        const auto synced = o.value(QLatin1String("syncedLyrics")).toString();
        const auto plain = o.value(QLatin1String("plainLyrics")).toString();
        if (o.value(QLatin1String("instrumental")).toBool())
            return {{"found", true}, {"instrumental", true}, {"source", QStringLiteral("LRCLIB")}};
        if (synced.trimmed().isEmpty() && plain.trimmed().isEmpty())
            return {};
        return {{"found", true}, {"lrc", synced}, {"plain", synced.trimmed().isEmpty() ? plain : QString()}, {"source", QStringLiteral("LRCLIB")}};
    };
    QUrl get(QStringLiteral("https://lrclib.net/api/get"));
    QUrlQuery q{{"track_name", ytm::cleanTitle(title)}, {"artist_name", artist}};
    if (!album.isEmpty())
        q.addQueryItem(QStringLiteral("album_name"), album);
    if (duration > 0)
        q.addQueryItem(QStringLiteral("duration"), QString::number(qRound(duration)));
    get.setQuery(q);
    const auto exact = Http::get(get, agent(), 12000, true);
    if (exact.ok()) {
        const auto o = exact.json().object();
        if (fits(title, artist, duration, o.value(QLatin1String("trackName")).toString(), o.value(QLatin1String("artistName")).toString(),
                 o.value(QLatin1String("duration")).toDouble()))
            if (const auto a = answerOf(o); !a.isEmpty())
                return a;
    }
    QUrl search(QStringLiteral("https://lrclib.net/api/search"));
    search.setQuery(QUrlQuery{{"track_name", ytm::cleanTitle(title)}, {"artist_name", artist}});
    const auto found = Http::get(search, agent(), 12000, true);
    if (!found.ok())
        return {};
    QJsonObject best;
    double gap = 1e9;
    for (const auto &value : found.json().array()) {
        const auto o = value.toObject();
        const double d = o.value(QLatin1String("duration")).toDouble();
        if (!fits(title, artist, duration, o.value(QLatin1String("trackName")).toString(), o.value(QLatin1String("artistName")).toString(), d))
            continue;
        // Synced ones first, then the closest length.
        const double score = std::abs(d - duration) + (o.value(QLatin1String("syncedLyrics")).toString().isEmpty() ? 100 : 0);
        if (score < gap) {
            gap = score;
            best = o;
        }
    }
    return best.isEmpty() ? QVariantMap() : answerOf(best);
}

namespace {

bool timed(const QVariantList &lines) {
    return std::any_of(lines.begin(), lines.end(), [](const QVariant &l) { return l.toMap().contains(QStringLiteral("words")); });
}

// The Better Lyrics service. It answers for the songs people look up most.
QVariantList betterLyrics(const QString &title, const QString &artist, double duration) {
    QUrl url(QStringLiteral("https://lyrics-api.boidu.dev/getLyrics"));
    QUrlQuery q{{"s", ytm::cleanTitle(title)}, {"a", artist}};
    if (duration > 0)
        q.addQueryItem(QStringLiteral("d"), QString::number(qRound(duration)));
    url.setQuery(q);
    const auto answer = Http::get(url, agent(), 7000, true);
    if (!answer.ok())
        return {};
    const auto ttml = answer.json().object().value(QLatin1String("ttml")).toString();
    // Another cut of the song has other times.
    static const QRegularExpression length(QStringLiteral("<body[^>]*\\bdur=\"([^\"]+)\""));
    const double theirs = secondsOf(length.match(ttml).capturedView(1));
    if (duration > 0 && theirs > 0 && std::abs(theirs - duration) > 6)
        return {};
    return fromTtml(ttml);
}

QVariantList kugou(const QString &title, const QString &artist, double duration) {
    if (duration <= 0)
        return {};
    QUrl url(QStringLiteral("https://lyrics.kugou.com/search"));
    url.setQuery(QUrlQuery{{"ver", "1"}, {"man", "yes"}, {"client", "pc"}, {"hash", ""}, {"duration", QString::number(qRound(duration * 1000))},
                           {"keyword", artist + QLatin1Char(' ') + ytm::cleanTitle(title)}});
    const auto found = Http::get(url, {}, 7000, true);
    if (!found.ok())
        return {};
    static const QRegularExpression apart(QStringLiteral("\\b(live|remix|cover|instrumental|karaoke|sped|slowed)\\b|现场|伴奏|翻唱|演唱会"),
                                          QRegularExpression::CaseInsensitiveOption);
    int tries = 0;
    for (const auto &value : found.json().object().value(QLatin1String("candidates")).toArray()) {
        const auto o = value.toObject();
        if (!fits(title, artist, 0, o.value(QLatin1String("song")).toString(), o.value(QLatin1String("singer")).toString(), 0) ||
            std::abs(o.value(QLatin1String("duration")).toDouble() / 1000 - duration) > 2.5)
            continue;
        if (++tries > 2)
            break;
        QUrl file(QStringLiteral("https://lyrics.kugou.com/download"));
        file.setQuery(QUrlQuery{{"ver", "1"}, {"client", "pc"}, {"fmt", "krc"}, {"charset", "utf8"},
                                {"id", o.value(QLatin1String("id")).toString()}, {"accesskey", o.value(QLatin1String("accesskey")).toString()}});
        const auto answer = Http::get(file, {}, 7000, true);
        if (!answer.ok())
            continue;
        QString about;
        const auto lines = fromKrc(unpackKrc(QByteArray::fromBase64(answer.json().object().value(QLatin1String("content")).toString().toLatin1())), &about);
        if (apart.match(about).hasMatch() && !apart.match(title).hasMatch())
            continue;
        if (timed(lines))
            return lines;
    }
    return {};
}

} // namespace

QVariantMap wordByWord(const QString &title, const QString &artist, double duration) {
    if (title.trimmed().isEmpty() || artist.trimmed().isEmpty())
        return {};
    const auto ask = [&](auto &&from, const QString &credit) -> QVariantMap {
        try {
            const auto lines = from(title, artist, duration);
            if (timed(lines))
                return {{"lines", lines}, {"credit", credit}};
        } catch (const Error &) {
        }
        return {};
    };
    if (const auto found = ask(betterLyrics, QStringLiteral("Better Lyrics")); !found.isEmpty())
        return found;
    return ask(kugou, QStringLiteral("KuGou"));
}

} // namespace sc::lyrics
