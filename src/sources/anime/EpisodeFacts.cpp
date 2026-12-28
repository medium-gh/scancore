#include "EpisodeFacts.h"

#include "core/Text.h"

#include <QDate>
#include <QMap>
#include <QRegularExpression>

#include <algorithm>
#include <cmath>

namespace sc::anime {

namespace {

constexpr auto kAnyCase = QRegularExpression::CaseInsensitiveOption;

// What sources put around a title: its audio, its picture, how much of it
// there is.
const QSet<QString> &labels() {
    static const QSet<QString> words{
        "english", "eng", "en", "spanish", "espanol", "castellano", "latino", "latin", "french", "francais", "german", "deutsch", "ger",
        "italian", "italiano", "ita", "it", "portuguese", "portugues", "pt", "br", "hindi", "arabic", "japanese", "jp", "jap", "russian",
        "multi", "dual", "audio", "audios", "language", "dub", "dubs", "dubbed", "sub", "subs", "subbed", "subtitulado", "dublado",
        "legendado", "doblado", "doppiato", "uncensored", "uncut", "censored", "tv", "bd", "bluray", "blu", "ray", "bdrip", "web", "dl",
        "webdl", "hd", "fhd", "uhd", "sd", "4k", "2160p", "1080p", "720p", "480p", "raw", "raws", "vostfr", "vost", "vf", "vo", "complete",
        "completo", "batch", "finished", "ongoing", "and", "with", "softsub", "hardsub", "x264", "x265", "hevc", "new"};
    return words;
}
// Those that mean the same with no brackets around them.
const QSet<QString> &lastLabels() {
    static const QSet<QString> words{"dub", "dubbed", "sub", "subbed", "subtitulado", "dublado", "legendado", "doblado", "doppiato",
                                     "uncensored", "uncut", "vostfr", "vost", "vf", "2160p", "1080p", "720p", "480p", "raw"};
    return words;
}

QString withoutLabels(const QString &title, int *year) {
    static const QRegularExpression group(QStringLiteral(R"(\s*[\(\[【（]([^\)\]】）]*)[\)\]】）])"));
    static const QRegularExpression onlyYear(QStringLiteral(R"(^\s*((?:19|20)\d{2})\s*$)"));
    QString text;
    qsizetype from = 0;
    for (auto it = group.globalMatch(title); it.hasNext();) {
        const auto m = it.next();
        text += title.mid(from, m.capturedStart() - from);
        from = m.capturedEnd();
        const auto inside = m.captured(1);
        if (const auto y = onlyYear.match(inside); y.hasMatch()) {
            if (year)
                *year = y.captured(1).toInt();
            continue;
        }
        const auto words = normalizedTitle(inside).split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (std::all_of(words.begin(), words.end(), [](const QString &w) { return labels().contains(w); }))
            continue;
        text += QLatin1Char(' ') + inside;
    }
    text = (text + title.mid(from)).simplified();
    // "… English Dub", with none.
    static const QRegularExpression lastWord(QStringLiteral(R"([\s:|\-–—]+([^\s:|\-–—]+)$)"));
    bool any = false;
    for (;;) {
        const auto m = lastWord.match(text);
        if (!m.hasMatch())
            break;
        const auto word = normalizedTitle(m.captured(1));
        if (!lastLabels().contains(word) && !(any && labels().contains(word)))
            break;
        any = true;
        text = text.left(m.capturedStart()).trimmed();
    }
    return text.isEmpty() ? title.simplified() : text;
}

int romanNumber(const QString &text) {
    static const QStringList numbers{"", "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X"};
    return std::max<int>(0, numbers.indexOf(text.toUpper()));
}

// The number `pattern` finds in the title, taken out of it.
int takeNumber(QString &text, const QRegularExpression &pattern) {
    const auto m = pattern.match(text);
    if (!m.hasMatch())
        return 0;
    const auto found = m.captured(1);
    bool ok = false;
    int n = found.toInt(&ok);
    if (!ok)
        n = romanNumber(found);
    if (n > 0)
        text = (text.left(m.capturedStart()) + QLatin1Char(' ') + text.mid(m.capturedEnd())).simplified();
    return n;
}

int editDistance(const QString &a, const QString &b, int most) {
    if (std::abs(a.size() - b.size()) > most)
        return most + 1;
    QList<int> row(b.size() + 1);
    for (int j = 0; j <= b.size(); ++j)
        row[j] = j;
    for (int i = 1; i <= a.size(); ++i) {
        int corner = row[0];
        row[0] = i;
        for (int j = 1; j <= b.size(); ++j) {
            const int next = std::min({row[j] + 1, row[j - 1] + 1, corner + (a[i - 1] == b[j - 1] ? 0 : 1)});
            corner = row[j];
            row[j] = next;
        }
    }
    return row.last();
}

// How sure two titles name the same show, of 100.
int likeness(const ShowTitle &a, const ShowTitle &b) {
    if (a.name.isEmpty() || a.season != b.season || a.part != b.part || (a.year && b.year && std::abs(a.year - b.year) > 1))
        return 0;
    if (a.name == b.name)
        return 100;
    if (a.loose == b.loose)
        return 94;
    // A letter or two of a long one.
    const int most = int(std::max(a.loose.size(), b.loose.size())) / 14;
    return most > 0 && editDistance(a.loose, b.loose, most) <= most ? 80 : 0;
}

} // namespace

QString plainShowTitle(const QString &title) { return withoutLabels(title, nullptr); }

ShowTitle showTitle(const QString &title) {
    static const QList<QRegularExpression> seasons{
        QRegularExpression(QStringLiteral(R"(\b(?:season|saison|temporada|stagione|staffel)\s*(\d{1,2})\b)"), kAnyCase),
        QRegularExpression(QStringLiteral(R"(\b(\d{1,2})(?:st|nd|rd|th|e|ª|ta|da|ra)?\s+(?:season|saison|temporada|stagione|staffel)\b)"), kAnyCase),
        QRegularExpression(QStringLiteral(R"((?<=\S\s)S(\d{1,2})\b)")),
        QRegularExpression(QString::fromUtf8(R"(第?\s*(\d{1,2})\s*[期季])")),
    };
    static const QList<QRegularExpression> parts{
        QRegularExpression(QStringLiteral(R"(\b(?:part|cour)\s*(\d{1,2}|I{1,3}|IV)\b)"), kAnyCase),
        QRegularExpression(QStringLiteral(R"(\b(\d{1,2})(?:st|nd|rd|th)\s+(?:part|cour)\b)"), kAnyCase),
    };
    // "Overlord IV"; "Kaguya-sama 2" (but not "Ranma 1/2").
    static const QRegularExpression roman(QStringLiteral(R"(\s(II|III|IV|VI|VII|VIII|IX)$)"));
    static const QRegularExpression digit(QStringLiteral(R"(\s([2-9])$)"));

    ShowTitle out;
    auto text = withoutLabels(title, &out.year);
    int season = 0;
    for (const auto &pattern : seasons)
        if (!season)
            season = takeNumber(text, pattern);
    for (const auto &pattern : parts)
        if (!out.part)
            out.part = takeNumber(text, pattern);
    static const QRegularExpression after(QStringLiteral(R"([\s:|,\-–—]+$)"));
    text.remove(after);
    if (!season)
        season = takeNumber(text, roman);
    if (!season)
        season = takeNumber(text, digit);
    out.season = std::max(1, season);
    if (out.part == 1)
        out.part = 0;
    auto words = normalizedTitle(text).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    out.name = words.join(QString());
    if (out.name.isEmpty())
        out.name = titleKey(title);
    // "Shoujo" and "Shojo", "wo" and "o", "The" or none.
    static const QSet<QString> dropped{"the", "a", "an", "and"};
    QString loose;
    for (const auto &word : std::as_const(words))
        if (!dropped.contains(word))
            loose += word == QLatin1String("wo") ? QStringLiteral("o") : word;
    loose.replace(QLatin1String("ou"), QLatin1String("o"));
    for (const char letter : {'a', 'e', 'i', 'o', 'u'})
        loose.replace(QString(2, QLatin1Char(letter)), QString(QLatin1Char(letter)));
    out.loose = loose.isEmpty() ? out.name : loose;
    return out;
}

QJsonObject sameShow(const QJsonArray &found, const QStringList &titles, int last, int year) {
    QList<ShowTitle> wanted;
    for (const auto &title : titles)
        if (auto t = showTitle(title); !t.name.isEmpty()) {
            if (!t.year)
                t.year = year;
            wanted.append(t);
        }
    QJsonObject best;
    double most = 0;
    for (const auto &value : found) {
        const auto m = value.toObject();
        const auto format = m.value("format").toString();
        if (format == QLatin1String("MUSIC"))
            continue;
        const int began = m.value("seasonYear").toInt() ? m.value("seasonYear").toInt() : m.value("startDate").toObject().value("year").toInt();
        const auto next = m.value("nextAiringEpisode").toObject().value("episode").toInt();
        const bool airing = m.value("status").toString() == QLatin1String("RELEASING");
        const int count = next > 0 ? next - 1 : m.value("episodes").toInt();
        double sure = 0;
        const auto weigh = [&](const QString &name, int less) {
            auto t = showTitle(name);
            if (!t.year)
                t.year = began;
            for (const auto &w : std::as_const(wanted))
                sure = std::max<double>(sure, likeness(w, t) - less);
        };
        const auto names = m.value("title").toObject();
        for (const char *key : {"romaji", "english", "native", "userPreferred"})
            if (const auto name = names.value(QLatin1String(key)).toString(); !name.isEmpty())
                weigh(name, 0);
        for (const auto &name : m.value("synonyms").toArray())
            weigh(name.toString(), 4);
        if (sure <= 0)
            continue;
        const bool film = format == QLatin1String("MOVIE") && count <= 1;
        if (film && last > 1)
            continue;
        if (last == 1 && count > 1 && !airing)
            sure -= 6; // a film or special of that name is likelier
        if (last > 0 && count >= 30 && last * 5 < count)
            sure -= 15; // a few episodes of something long: another of that name
        const bool fits = last > 1 && count > 1 && std::abs(last - count) <= 1;
        if (sure < (fits ? 80 : 88))
            continue;
        if (fits)
            sure += 3;
        if (format == QLatin1String("TV") && last != 1)
            sure += 1;
        sure += std::min(1.0, m.value("popularity").toDouble() / 1e6);
        if (sure > most) {
            most = sure;
            best = m;
        }
    }
    return best;
}

bool listedAs(const QString &listing, const QStringList &titles, int season, int year) {
    static const QRegularExpression bracketYear(QStringLiteral(R"([\(\[]\s*((?:19|20)\d\d)\s*(?:[-–]\s*(?:(?:19|20)\d\d)?\s*)?[\)\]])"));
    static const QList<QRegularExpression> seasonMarks{
        QRegularExpression(QString::fromUtf8(R"([\(\[]?\s*\bseasons?\s*(\d{1,2})(?:\s*(?:-|–|&|to)\s*(?:season\s*)?(\d{1,2}))?\b)"), kAnyCase),
        QRegularExpression(QString::fromUtf8(R"((?<=[\s\(\[])S(\d{1,2})(?:\s*[-–]\s*S?(\d{1,2}))?(?=\s*E\d|\b))")),
    };
    static const QList<QRegularExpression> marks{
        bracketYear,
        QRegularExpression(QStringLiteral(R"(\b(?:2160p|1440p|1080p|720p|576p|540p|480p|360p|4K|UHD|WEB[ .\-]?DL|WEB[ .\-]?Rip|Blu[ .\-]?Ray|BR[ .\-]?Rip|BD[ .\-]?Rip|HD[ .\-]?Rip|DVD[ .\-]?Rip|DVD[ .\-]?Scr|HDTV|HDTC|HDTS|HD[ .\-]?CAM|CAM[ .\-]?Rip|Pre[ .\-]?DVD|HEVC|x26[45]|10bit)\b)"), kAnyCase),
        QRegularExpression(QStringLiteral(R"(\b(?:Dual|Multi)[ .\-]?Audio\b|\bESubs?\b|\b(?:(?:Hindi|English|Tamil|Telugu|Malayalam|Kannada|Bengali|Marathi|Punjabi|Urdu|Korean|Japanese|Chinese|Spanish|French|Italian|German|Portuguese|Russian|Turkish|Arabic)[\s,&+/\-]+)+(?:Dubbed|Dub|Audio|Subbed|Subs?|ORG)\b)"), kAnyCase),
        QRegularExpression(QString::fromUtf8(R"(\s[\[【|])")),
    };
    auto text = listing.trimmed();
    if (!text.contains(QLatin1Char(' ')) && text.count(QLatin1Char('.')) > 1)
        text.replace(QLatin1Char('.'), QLatin1Char(' '));
    qsizetype cut = text.size();
    for (const auto &mark : marks)
        if (const auto m = mark.match(text, 1); m.hasMatch())
            cut = std::min(cut, m.capturedStart());
    int first = 0, last = 0;
    // (A film may well be called "Open Season 2".)
    if (season > 0)
        for (const auto &mark : seasonMarks)
            if (const auto m = mark.match(text, 1); m.hasMatch()) {
                first = m.captured(1).toInt();
                last = std::max(first, m.captured(2).toInt());
                cut = std::min(cut, m.capturedStart());
                break;
            }
    if (cut == text.size() || (first > 0 && (season < first || season > last)))
        return false;
    const auto inBrackets = bracketYear.match(text, 1);
    const int listed = inBrackets.hasMatch() ? inBrackets.captured(1).toInt() : 0;
    // (A later season's year is not the show's.)
    if (first == 0 && year && listed && std::abs(year - listed) > 1)
        return false;
    QStringList names{normalizedTitle(text.left(cut))};
    // "Show 2023 1080p", which can be a name of its own ("1917").
    static const QRegularExpression bareYear(QStringLiteral(R"(^(.*\S) ((?:19|20)\d\d)$)"));
    if (const auto m = bareYear.match(names.first()); m.hasMatch() && year && std::abs(year - m.captured(2).toInt()) <= 1)
        names.append(m.captured(1));
    static const QRegularExpression ownSeason(QStringLiteral(R"( season \d{1,2}$)"));
    return std::any_of(titles.begin(), titles.end(), [&](const QString &title) {
        auto wanted = normalizedTitle(title);
        if (season > 0)
            wanted.remove(ownSeason);
        return !wanted.isEmpty() && names.contains(wanted);
    });
}

bool plainEpisodeName(const QString &name) {
    static const QRegularExpression pattern(
        QString::fromUtf8(R"(^\s*(?:(?:episode|episodio|episódio|épisode|folge|ep|e|серия|эпизод|bölüm|tập|第)\s*[.:#\-]?\s*)?\d{1,4}(?:[.,]\d+)?\s*(?:話|话|集|화|серия|\. ?bölüm)?\s*$)"),
        kAnyCase | QRegularExpression::UseUnicodePropertiesOption);
    return name.trimmed().isEmpty() || pattern.match(name).hasMatch();
}

NumberRange numbersOf(const QVariantList &units) {
    NumberRange out;
    for (const auto &value : units) {
        const double n = value.toMap().value("number").toDouble();
        if (n < 1 || n != std::floor(n))
            continue;
        out.first = out.first ? std::min(out.first, int(n)) : int(n);
        out.last = std::max(out.last, int(n));
    }
    return out;
}

QSet<int> seasonsOf(const QVariantList &units) {
    QSet<int> out;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        if (const int season = unit.value("season").toInt(); season > 0 && unit.contains("episode"))
            out.insert(season);
    }
    return out;
}

QVariantList dressed(const QVariantList &units, const QHash<QString, QVariantMap> &known) {
    if (known.isEmpty())
        return units;
    const bool seasons = std::any_of(known.keyBegin(), known.keyEnd(), [](const QString &key) { return key.contains(QLatin1Char(':')); });
    const auto spotOf = [seasons](const QVariantMap &unit) -> QString {
        const double n = unit.value(seasons ? "episode" : "number").toDouble();
        if (n < 0 || n != std::floor(n))
            return {};
        return seasons ? QStringLiteral("%1:%2").arg(unit.value("season").toInt()).arg(int(n)) : QString::number(int(n));
    };
    // Listed twice (with and without a dub, or by two groups): its own names
    // tell them apart.
    QHash<QString, QSet<QString>> names;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        names[spotOf(unit)].insert(unit.value("title").toString());
    }
    QVariantList out;
    out.reserve(units.size());
    for (const auto &value : units) {
        auto unit = value.toMap();
        const auto spot = spotOf(unit);
        const auto row = spot.isEmpty() ? QVariantMap() : known.value(spot);
        if (!row.isEmpty()) {
            if (const auto name = row.value("title").toString(); !plainEpisodeName(name) && names.value(spot).size() == 1)
                unit.insert("title", name);
            if (const auto image = row.value("image").toString(); !image.isEmpty()) {
                unit.insert("image", image);
                // (Not the source's: it is not asked for with its address.)
                unit.insert("known", true);
            }
            for (const char *field : {"overview", "airDate"})
                if (const auto said = row.value(QLatin1String(field)).toString(); !said.isEmpty())
                    unit.insert(QLatin1String(field), said);
            if (const int minutes = row.value("runtime").toInt(); minutes > 0)
                unit.insert("runtime", minutes);
            for (const char *mark : {"filler", "recap"})
                if (row.value(QLatin1String(mark)).toBool())
                    unit.insert(QLatin1String(mark), true);
            // Which title of AniList's, and which of its episodes.
            if (const int id = row.value("anilistId").toInt(); id > 0) {
                unit.insert("anilistId", id);
                unit.insert("entryNumber", row.value("number"));
            }
        }
        out.append(unit);
    }
    return out;
}

QString ranges(const QList<int> &numbers) {
    QStringList out;
    for (qsizetype i = 0; i < numbers.size();) {
        auto to = i;
        while (to + 1 < numbers.size() && numbers.at(to + 1) == numbers.at(to) + 1)
            ++to;
        if (to == i)
            out.append(QString::number(numbers.at(i)));
        else if (to == i + 1)
            out.append(QStringLiteral("%1, %2").arg(numbers.at(i)).arg(numbers.at(to)));
        else
            out.append(QStringLiteral("%1–%2").arg(numbers.at(i)).arg(numbers.at(to)));
        i = to + 1;
    }
    return out.join(QStringLiteral(", "));
}

QVariantList missingAmong(const QVariantList &units, const QHash<QString, QVariantMap> &known) {
    const bool seasons = std::any_of(known.keyBegin(), known.keyEnd(), [](const QString &key) { return key.contains(QLatin1Char(':')); });
    QHash<int, QSet<int>> here;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        const double from = unit.value(seasons ? "episode" : "number").toDouble();
        const int season = seasons ? unit.value("season").toInt() : 0;
        if (from <= 0 || (seasons && season <= 0))
            continue;
        const double to = std::max(from, unit.value("through").toDouble());
        for (int n = int(std::floor(from)); n <= to; ++n)
            here[season].insert(n);
    }
    const auto today = QDate::currentDate().toString(Qt::ISODate);
    QMap<int, QList<int>> gone;
    for (auto it = known.cbegin(); it != known.cend(); ++it) {
        const int season = seasons ? it.key().section(QLatin1Char(':'), 0, 0).toInt() : 0;
        const int number = it.key().section(QLatin1Char(':'), -1).toInt();
        if (number <= 0 || !here.contains(season) || here.value(season).contains(number))
            continue;
        if (const auto air = it.value().value("airDate").toString().left(10); air > today)
            continue;
        gone[season].append(number);
    }
    QVariantList out;
    for (auto it = gone.begin(); it != gone.end(); ++it) {
        std::sort(it.value().begin(), it.value().end());
        QVariantList numbers(it.value().cbegin(), it.value().cend());
        out.append(QVariantMap{{"season", it.key()}, {"numbers", numbers}, {"text", ranges(it.value())}});
    }
    return out;
}

QVariantList lostSeasons(const QVariantList &units, const QHash<QString, QVariantMap> &known) {
    QVariantList out;
    auto seasons = seasonsOf(units).values();
    if (seasons.size() < 2)
        return out;
    std::sort(seasons.begin(), seasons.end());
    for (const int season : std::as_const(seasons))
        if (std::none_of(known.keyBegin(), known.keyEnd(), [from = QStringLiteral("%1:").arg(season)](const QString &key) { return key.startsWith(from); }))
            out.append(season);
    return out;
}

QHash<int, int> titlesWatched(const QVariantList &units, const QSet<QString> &done) {
    QHash<int, int> out;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        const int id = unit.value("anilistId").toInt();
        if (id <= 0)
            continue;
        int &most = out[id];
        if (done.contains(unit.value("key").toString()))
            most = std::max(most, unit.value("entryNumber").toInt());
    }
    return out;
}

int withinTotal(int number, int total, int watched) {
    return total > 0 && number > total ? std::clamp(watched, 0, total) : number;
}

EpisodeMarks marksOnPage(const QByteArray &html) {
    static const QRegularExpression row(QStringLiteral(R"(<tr class="episode-list-data">(.*?)</tr>)"), QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression number(QStringLiteral(R"(class="episode-number[^"]*"[^>]*data-raw="(\d+)\")"));
    static const QRegularExpression mark(QStringLiteral(R"(icon-episode-type-bg[^>]*>\s*(Filler|Recap)\s*<)"), kAnyCase);
    EpisodeMarks out;
    const auto text = QString::fromUtf8(html);
    for (auto it = row.globalMatch(text); it.hasNext();) {
        const auto cells = it.next().capturedView(1);
        const auto n = number.matchView(cells);
        if (!n.hasMatch())
            continue;
        ++out.rows;
        if (const auto m = mark.matchView(cells); m.hasMatch())
            out.marks.insert(n.capturedView(1).toInt(), m.captured(1).toLower());
    }
    return out;
}

EpisodeMarks marksInAnswer(const QJsonObject &answer) {
    EpisodeMarks out;
    for (const auto &value : answer.value("data").toArray()) {
        const auto e = value.toObject();
        const int n = e.value("mal_id").toInt();
        if (n <= 0)
            continue;
        ++out.rows;
        if (e.value("filler").toBool())
            out.marks.insert(n, QStringLiteral("filler"));
        else if (e.value("recap").toBool())
            out.marks.insert(n, QStringLiteral("recap"));
    }
    return out;
}

} // namespace sc::anime
