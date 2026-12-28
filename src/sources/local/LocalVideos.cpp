#include "LocalVideos.h"

#include "Local.h"

#include "core/Database.h"
#include "core/Http.h"
#include "core/Text.h"
#include "extensions/Host.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QLocale>
#include <QMutex>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>

#include <algorithm>
#include <cmath>

namespace sc::local {

namespace {

const QStringList kVideoTypes{"mkv", "mp4", "m4v", "webm", "avi", "mov", "ts", "m2ts", "mpg", "mpeg", "wmv", "flv", "ogv", "3gp"};
const QStringList kSubtitleTypes{"srt", "ass", "ssa", "vtt", "sub"};
// A show, its seasons, their extras: deeper is somebody's whole disk.
constexpr int kDepth = 4;
// Looked through again after this long when a list is opened.
constexpr qint64 kFreshMs = 20000;

const auto kOption = QRegularExpression::CaseInsensitiveOption;

QString suffix(const QString &name) { return name.section(QLatin1Char('.'), -1).toLower(); }
QString stem(const QString &name) {
    const auto dot = name.lastIndexOf(QLatin1Char('.'));
    return dot > 0 ? name.left(dot) : name;
}
QString enc(const QString &s) { return QString::fromLatin1(QUrl::toPercentEncoding(s)); }
QString dec(const QString &s) { return QUrl::fromPercentEncoding(s.toUtf8()); }
QString addressOf(const QString &path) {
    return path.startsWith(QLatin1String("content:")) || path.startsWith(QLatin1String("file:")) ? path : QUrl::fromLocalFile(path).toString();
}
QCollator byName() { return naturalOrder(); }

// A name without the marks around it: the group's tag, quality, codecs, and
// dots or underscores for spaces.
QString cleaned(const QString &given, int *year = nullptr, bool *released = nullptr) {
    auto name = given;
    static const QRegularExpression squares(QStringLiteral(R"(\[[^\]]*\]|\{[^}]*\})"));
    static const QRegularExpression dated(QStringLiteral(R"(\((19\d\d|20\d\d)\))"));
    static const QRegularExpression bareYear(QStringLiteral(R"(^(.+)\s(19\d\d|20\d\d)$)"));
    static const QRegularExpression rounds(QStringLiteral(R"(\([^)]*\))"));
    static const QRegularExpression quality(
        QStringLiteral(R"(\b(2160p|1440p|1080p|1080i|720p|576p|480p|4k|uhd|blu-?ray|bd-?rip|br-?rip|web-?rip|web-?dl|hdtv|dvd-?rip|dvd|remux|x264|x265|h\s?264|h\s?265|hevc|av1|aac|flac|opus|ac3|10-?bit|hdr10?|dual[ -]audio|multi[ -]?subs?|repack|proper|uncensored)\b.*$)"),
        kOption);
    const auto whole = name.size();
    name.remove(squares);
    const bool tagged = name.size() != whole;
    name.replace(QLatin1Char('_'), QLatin1Char(' '));
    if (!name.contains(QLatin1Char(' ')))
        name.replace(QLatin1Char('.'), QLatin1Char(' '));
    int found = 0;
    if (const auto m = dated.match(name); m.hasMatch() && m.capturedStart() > 0)
        found = m.captured(1).toInt();
    name.remove(rounds);
    const auto before = name.size();
    name.remove(quality);
    const bool marked = name.size() != before;
    if (released)
        *released = tagged || marked || found > 0;
    name = name.simplified();
    // "Film.Name.2019.1080p": a year only where marks followed it.
    if (const auto m = bareYear.match(name); marked && m.hasMatch()) {
        found = m.captured(2).toInt();
        name = m.captured(1);
    }
    if (year)
        *year = found;
    return name.isEmpty() ? given.simplified() : name;
}
QString trimmedEnds(QString s) {
    static const QRegularExpression ends(QStringLiteral(R"(^[\s\-–—:·.,#]+|[\s\-–—:·,#]+$)"));
    return s.remove(ends).simplified();
}

struct Video {
    QString path;
    QString file;
    QString dir;
    qint64 size = -1;
    qint64 modified = 0;
    VideoName name;
    int season = -1;
};
struct Show {
    QString link;
    QString title;
    QString cover;
    int year = 0;
    bool film = false;
    qint64 modified = 0;
    QList<Video> videos;
};
struct Shelf {
    QList<Show> shows;
    qint64 readAt = 0;
};

QMutex g_lock;
Shelf g_shelf;

QString pictureIn(const QList<Entry> &entries, const QString &stemWanted = {}) {
    static const QStringList names{"poster", "cover", "folder", "movie", "show"};
    QString any;
    for (const auto &e : entries) {
        if (e.dir || !isImage(e.name))
            continue;
        const auto s = stem(e.name).toLower();
        if (!stemWanted.isEmpty() && (s == stemWanted.toLower() || s == stemWanted.toLower() + QLatin1String("-poster")))
            return e.path;
        if (names.contains(s))
            any = e.path;
    }
    return any;
}

// Shows found by where they are and what they are called.
class Reader {
public:
    QList<Show> shows;

    void read(const QString &root) {
        walk(root, {}, {}, -1, 0);
        // "Ocean's 11" on its own is a film, not an eleventh episode.
        for (auto &s : shows)
            if (s.link.startsWith(QLatin1String("group/")) && s.videos.size() == 1 && s.videos.first().name.guessed) {
                auto &v = s.videos.first();
                s.film = true;
                s.title = cleaned(stem(v.file), &s.year);
                s.link = QStringLiteral("film/") + enc(v.path);
                v.name.number = -1;
                v.name.episode.clear();
                v.name.title = s.title;
            }
    }

private:
    QHash<QString, int> m_at; // link -> index

    Show &show(const QString &link, const QString &title, const QString &cover) {
        auto it = m_at.find(link);
        if (it == m_at.end()) {
            it = m_at.insert(link, int(shows.size()));
            shows.append(Show{link, title, cover});
        }
        auto &s = shows[*it];
        if (s.cover.isEmpty())
            s.cover = cover;
        return s;
    }
    static void add(Show &s, const Video &v) {
        s.videos.append(v);
        s.modified = std::max(s.modified, v.modified);
    }

    // `home` and `name`: the show folder this one belongs to (none at the
    // top), `season` what a folder on the way was called.
    void walk(const QString &dir, const QString &home, const QString &name, int season, int depth) {
        const auto list = entries(dir);
        QList<Video> videos;
        for (const auto &e : list)
            if (!e.dir && isVideo(e.name) && !e.name.contains(QLatin1String("sample"), Qt::CaseInsensitive))
                videos.append({e.path, e.name, dir, e.size, e.modified, readVideoName(e.name), -1});
        place(videos, list, dir, home, name, season);
        if (depth >= kDepth)
            return;
        for (const auto &e : list) {
            if (!e.dir)
                continue;
            const int number = seasonOfFolder(e.name);
            if (number >= 0 && !home.isEmpty())
                walk(e.path, home, name, number, depth + 1);
            else
                walk(e.path, e.path, e.name, -1, depth + 1);
        }
    }

    void place(QList<Video> &videos, const QList<Entry> &list, const QString &dir, const QString &home, const QString &name, int season) {
        if (videos.isEmpty())
            return;
        const auto cover = pictureIn(list);
        QSet<QString> titles;
        bool numbered = true;
        for (const auto &v : std::as_const(videos)) {
            titles.insert(v.name.title.toLower());
            numbered = numbered && v.name.number >= 0;
        }
        // A folder of one show: every file an episode, or a single title.
        const bool together = season >= 0 || titles.size() == 1 || (numbered && titles.size() == 2);
        if (!home.isEmpty() && together) {
            int year = 0;
            const auto title = cleaned(name, &year);
            auto &s = show(QStringLiteral("show/") + enc(home), title.isEmpty() ? name : title, cover);
            s.year = year;
            for (auto &v : videos) {
                v.season = v.name.season >= 0 ? v.name.season : season;
                add(s, v);
            }
            s.film = s.videos.size() == 1 && s.videos.first().name.number < 0;
            return;
        }
        for (auto &v : videos) {
            v.season = v.name.season;
            const auto own = pictureIn(list, stem(v.file));
            if (v.name.number < 0) {
                auto &s = show(QStringLiteral("film/") + enc(v.path), v.name.title, own);
                s.film = true;
                s.year = v.name.year;
                add(s, v);
            } else {
                const auto title = v.name.title.isEmpty() ? cleaned(name.isEmpty() ? QFileInfo(dir).fileName() : name) : v.name.title;
                add(show(QStringLiteral("group/") + enc(dir) + QLatin1Char('/') + enc(title.toLower()), title, home.isEmpty() ? QString() : cover), v);
            }
        }
    }
};

void inOrder(Show &show) {
    // "Show/01.mkv" beside "Show/Season 2/01.mkv": the first season.
    const auto has = [&](auto test) { return std::any_of(show.videos.cbegin(), show.videos.cend(), test); };
    if (has([](const Video &v) { return v.season > 1; }) && !has([](const Video &v) { return v.season == 1; }))
        for (auto &v : show.videos)
            if (v.season < 0 && v.name.number >= 0)
                v.season = 1;
    const auto collator = byName();
    std::stable_sort(show.videos.begin(), show.videos.end(), [&](const Video &a, const Video &b) {
        // Specials (season 0) after the rest.
        const int sa = a.season == 0 ? 10000 : a.season, sb = b.season == 0 ? 10000 : b.season;
        if (sa != sb)
            return sa < sb;
        if (a.name.number >= 0 && b.name.number >= 0 && a.name.number != b.name.number)
            return a.name.number < b.name.number;
        return collator.compare(a.file, b.file) < 0;
    });
}

QList<Show> shelf(bool fresh) {
    QMutexLocker lock(&g_lock);
    const auto now = QDateTime::currentMSecsSinceEpoch();
    if (g_shelf.readAt && (!fresh || now - g_shelf.readAt < kFreshMs))
        return g_shelf.shows;
    Reader reader;
    for (const auto &folder : videoFolders())
        reader.read(folder);
    for (auto &show : reader.shows)
        inOrder(show);
    g_shelf = {reader.shows, now};
    return g_shelf.shows;
}

// A film opened on its own is in none of the folders.
Show alone(const QString &link) {
    const auto path = dec(link.section(QLatin1Char('/'), 1));
    auto file = path.startsWith(QLatin1String("content:")) ? dec(path).section(QLatin1Char('/'), -1).section(QLatin1Char(':'), -1) : QFileInfo(path).fileName();
    Show show{link};
    show.film = true;
    show.videos.append({path, file, {}, -1, 0, readVideoName(file), -1});
    show.title = show.videos.first().name.title;
    if (show.title.isEmpty())
        show.title = stem(file);
    show.year = show.videos.first().name.year;
    return show;
}

Show find(const QString &link) {
    for (const bool fresh : {false, true})
        for (const auto &show : shelf(fresh))
            if (show.link == link)
                return show;
    if (link.startsWith(QLatin1String("film/")))
        return alone(link);
    throw Error(QObject::tr("Its folder is not there any more."), 404);
}

QString sizeOf(qint64 bytes) { return bytes > 0 ? sizeText(bytes) : QString(); }

// "Show - 05.en.forced.srt" beside "Show - 05.mkv": English.
QString languageOf(const QString &subtitle, const QString &video) {
    auto rest = stem(subtitle);
    if (rest.startsWith(video, Qt::CaseInsensitive))
        rest = rest.mid(video.size());
    else
        rest = rest.section(QLatin1Char('.'), 1);
    rest = trimmedEnds(rest.replace(QLatin1Char('.'), QLatin1Char(' ')).replace(QLatin1Char('_'), QLatin1Char(' ')));
    const auto code = rest.section(QLatin1Char(' '), 0, 0).toLower();
    if (code.size() == 2 || code.size() == 3)
        if (const auto language = QLocale::codeToLanguage(code); language != QLocale::AnyLanguage)
            return QLocale::languageToString(language) + rest.mid(code.size());
    return rest.isEmpty() ? stem(subtitle) : rest;
}

QJsonArray subtitlesOf(const QString &dir, const QString &file) {
    QJsonArray out;
    if (dir.isEmpty())
        return out;
    const auto beside = entries(dir);
    int videos = 0;
    for (const auto &e : beside)
        videos += !e.dir && isVideo(e.name) ? 1 : 0;
    const auto own = stem(file);
    const auto take = [&](const QList<Entry> &list) {
        for (const auto &e : list)
            if (!e.dir && isSubtitle(e.name) && (videos == 1 || e.name.startsWith(own, Qt::CaseInsensitive)))
                out.append(QJsonObject{{"url", addressOf(e.path)}, {"lang", languageOf(e.name, own)}});
    };
    take(beside);
    static const QRegularExpression subs(QStringLiteral("^(subs?|subtitles?)$"), kOption);
    for (const auto &e : beside)
        if (e.dir && subs.match(e.name).hasMatch())
            take(entries(e.path));
    return out;
}

class VideoSource : public ext::AnimeSource {
public:
    explicit VideoSource(const ext::SourceEntry &entry) : AnimeSource(entry) {}
    QString imageReferer() const override { return {}; }
    bool isServer() const override { return true; }
    QString webUrl(const QString &) const override { return {}; }

protected:
    QJsonValue call(const QString &method, QJsonObject params) override {
        const auto url = params.value(QStringLiteral("url")).toString();
        if (method == QLatin1String("popular") || method == QLatin1String("latest") || method == QLatin1String("search"))
            return listing(method, params.value(QStringLiteral("query")).toString());
        if (method == QLatin1String("details"))
            return details(find(url));
        if (method == QLatin1String("episodes"))
            return episodes(find(url));
        if (method == QLatin1String("hosters"))
            return hosters(dec(url.section(QLatin1Char('/'), 1)));
        if (method == QLatin1String("setPreference"))
            return {};
        return QJsonArray();
    }

private:
    static QJsonObject item(const Show &show) {
        QJsonObject out{{"url", show.link}, {"title", show.title}, {"fetchType", "episodes"}, {"mediaKind", show.film ? "movie" : "series"}, {"single", show.film}};
        if (!show.cover.isEmpty())
            out.insert("cover", addressOf(show.cover));
        if (show.year)
            out.insert("year", show.year);
        return out;
    }

    static QJsonObject listing(const QString &method, const QString &query) {
        auto shows = shelf(true);
        const auto words = query.simplified().split(QLatin1Char(' '), Qt::SkipEmptyParts);
        const auto collator = byName();
        if (method == QLatin1String("latest"))
            std::stable_sort(shows.begin(), shows.end(), [](const Show &a, const Show &b) { return a.modified > b.modified; });
        else
            std::stable_sort(shows.begin(), shows.end(), [&](const Show &a, const Show &b) { return collator.compare(a.title, b.title) < 0; });
        QJsonArray items;
        for (const auto &show : std::as_const(shows))
            if (std::all_of(words.begin(), words.end(), [&](const QString &w) { return show.title.contains(w, Qt::CaseInsensitive); }))
                items.append(item(show));
        return {{"items", items}, {"hasNextPage", false}};
    }

    static QJsonObject details(const Show &show) {
        auto out = item(show);
        out.insert("genres", QJsonArray());
        return out;
    }

    // Newest first, as extensions list them.
    static QJsonArray episodes(const Show &show) {
        QSet<int> seasons;
        for (const auto &v : show.videos)
            seasons.insert(std::max(v.season, -1));
        const bool mixed = seasons.size() > 1;
        QJsonArray out;
        for (int i = 0; i < show.videos.size(); ++i) {
            const auto &v = show.videos.at(i);
            const auto own = v.name.episode;
            QString name = own;
            if (mixed && v.name.number >= 0)
                name = QStringLiteral("S%1 E%2").arg(std::max(0, v.season)).arg(v.name.number) + (own.isEmpty() ? QString() : QStringLiteral(" · ") + own);
            else if (name.isEmpty())
                name = show.film ? show.title : v.name.number >= 0 ? QObject::tr("Episode %1").arg(v.name.number) : v.name.title.isEmpty() ? stem(v.file) : v.name.title;
            QJsonObject episode{{"url", QStringLiteral("ep/") + enc(v.path)},
                                {"number", mixed || v.name.number < 0 ? i + 1 : v.name.number},
                                {"name", name}};
            // Counted by seasons where its name says which.
            if (v.season > 0 && v.name.number >= 0) {
                episode.insert("season", v.season);
                episode.insert("episode", v.name.number);
            }
            if (v.name.last > v.name.number)
                episode.insert("through", v.name.last);
            if (v.modified > 0)
                episode.insert("uploaded", double(v.modified) * 1000);
            out.prepend(episode);
        }
        return out;
    }

    static QJsonArray hosters(const QString &path) {
        const bool content = path.startsWith(QLatin1String("content:"));
        QString file = content ? QString() : QFileInfo(path).fileName();
        qint64 size = content ? -1 : QFileInfo(path).size();
        // A document provider's address says neither name nor folder.
        QString dir = content ? QString() : QFileInfo(path).absolutePath();
        if (content)
            for (const auto &show : shelf(false))
                for (const auto &v : show.videos)
                    if (v.path == path) {
                        file = v.file;
                        size = v.size;
                        dir = v.dir;
                    }
        if (file.isEmpty())
            file = nameOf(path);
        if (!content && !QFileInfo(path).isFile())
            throw Error(QObject::tr("This file is not there any more."), 404);
        QStringList title{file.isEmpty() ? QObject::tr("File") : suffix(file).toUpper()};
        if (const auto s = sizeOf(size); !s.isEmpty())
            title.append(s);
        return {QJsonObject{{"id", "local"},
                            {"name", QObject::tr("On this device")},
                            {"lazy", false},
                            {"videos", QJsonArray{QJsonObject{{"id", QStringLiteral("local:") + path},
                                                              {"url", addressOf(path)},
                                                              {"title", title.join(QStringLiteral(" · "))},
                                                              {"preferred", true},
                                                              {"subtitles", subtitlesOf(dir, file)}}}}}};
    }
};

} // namespace

QStringList videoFolders() {
    QStringList out;
    for (const auto &value : Database::pref(QStringLiteral("setting.videoFolders")).toList())
        if (value.toString().startsWith(QLatin1String("content://")) || QFileInfo(value.toString()).isDir())
            out.append(value.toString());
    return out;
}

QList<OwnShow> ownShows(bool fresh) {
    QList<OwnShow> out;
    for (const auto &show : shelf(fresh)) {
        OwnShow own;
        own.url = ext::wrapUrl(kVideosKey, show.link);
        own.title = show.title;
        own.year = show.year;
        own.film = show.film;
        int sure = 0, numbered = 0;
        QHash<QString, int> called;
        for (const auto &v : show.videos) {
            numbered += v.name.number >= 0;
            if (!v.name.title.isEmpty() && titleKey(v.name.title) != titleKey(show.title))
                ++called[v.name.title];
            sure += v.name.marked || (v.name.number >= 0 && !v.name.guessed);
            const int season = v.season >= 0 ? v.season : -1;
            auto part = std::find_if(own.parts.begin(), own.parts.end(), [&](const OwnShow::Part &p) { return p.season == season; });
            if (part == own.parts.end())
                part = own.parts.insert(own.parts.end(), OwnShow::Part{season, 0, {}});
            ++part->files;
            for (double n = v.name.number; n >= 0 && n <= std::max(v.name.number, v.name.last); ++n)
                part->numbers.append(n);
        }
        for (auto it = called.cbegin(); it != called.cend(); ++it)
            if (it.value() * 2 > show.videos.size())
                own.other = it.key();
        own.named = sure > 0 || (show.link.startsWith(QLatin1String("show/")) && numbered > 1);
        out.append(own);
    }
    return out;
}

QVariantList unitsOf(const OwnShow &show) {
    QVariantList out;
    for (const auto &part : show.parts) {
        for (const double n : part.numbers) {
            QVariantMap unit{{"number", show.parts.size() > 1 ? double(out.size() + 1) : n}};
            if (part.season > 0) {
                unit.insert("season", part.season);
                unit.insert("episode", n);
            }
            out.append(unit);
        }
        if (part.numbers.isEmpty() && show.film)
            out.append(QVariantMap{{"number", 1}});
    }
    return out;
}

bool isVideo(const QString &name) { return kVideoTypes.contains(suffix(name)); }
bool isSubtitle(const QString &name) { return kSubtitleTypes.contains(suffix(name)); }

std::shared_ptr<ext::AnimeSource> videoSource() {
    static const auto source = [] {
        ext::SourceEntry entry;
        entry.kind = ext::Kind::Aniyomi;
        entry.id = QStringLiteral("local");
        entry.key = kVideosKey;
        entry.name = QObject::tr("On this device");
        entry.lang = QStringLiteral("*");
        entry.pkg = QStringLiteral("local");
        return std::make_shared<VideoSource>(entry);
    }();
    return source;
}

void forgetVideos() {
    QMutexLocker lock(&g_lock);
    g_shelf = {};
}

int seasonOfFolder(const QString &name) {
    static const QRegularExpression numbered(QStringLiteral(R"(^(?:season|series|staffel|saison|temporada|s|book|volume|cour|part)\s*[._-]?\s*(\d{1,2})\b)"), kOption);
    static const QRegularExpression trailing(QStringLiteral(R"(\b(?:season\s*|s)(\d{1,2})\s*$)"), kOption);
    static const QRegularExpression extra(QStringLiteral(R"(^(specials?|extras?|ovas?|onas?|bonus)$)"), kOption);
    const auto plain = cleaned(name);
    if (extra.match(plain).hasMatch())
        return 0;
    for (const auto &re : {numbered, trailing})
        if (const auto m = re.match(plain); m.hasMatch())
            return m.captured(1).toInt();
    return -1;
}

VideoName readVideoName(const QString &fileName) {
    // In order: the surest first.
    static const QRegularExpression both(QStringLiteral(R"(\bS(\d{1,2})\s*[ ._-]*\s*E(?:P)?\s*(\d{1,4}(?:\.\d)?)(?:(?:\s*-\s*E?|\s*E)(\d{1,4}))?(?:v\d)?\b)"), kOption);
    static const QRegularExpression crossed(QStringLiteral(R"(\b(\d{1,2})x(\d{2,3})(?:v\d)?\b)"), kOption);
    static const QRegularExpression seasonDash(QStringLiteral(R"(\bS(?:eason\s*)?(\d{1,2})\s*-\s*(\d{1,4}(?:\.\d)?)(?:v\d)?\b)"), kOption);
    static const QRegularExpression worded(QStringLiteral(R"((?:\b(?:episode|ep|e)|#)\s*\.?\s*(\d{1,4}(?:\.\d)?)(?:v\d)?\b)"), kOption);
    static const QRegularExpression dashed(QStringLiteral(R"(\s[-–]\s*(\d{1,4}(?:\.\d)?)(?:v\d)?(?:\s?[-~]\s?(\d{1,4})(?:v\d)?)?(?=\s|$))"));
    static const QRegularExpression leading(QStringLiteral(R"(^(\d{1,3}(?:\.\d)?)(?:v\d)?(?:\s*[-–.]\s*|$)|^(0\d{1,2})\s+)"));
    static const QRegularExpression last(QStringLiteral(R"(\s(\d{2,3})(?:v\d)?$)"));
    static const QRegularExpression seasonIn(QStringLiteral(R"(\s(?:season\s*|s)(\d{1,2})$)"), kOption);

    VideoName out;
    const auto name = cleaned(stem(fileName), &out.year, &out.marked);
    // (`last`: the group of a second number, for a file of several episodes.)
    const auto take = [&](const QRegularExpressionMatch &m, int number, int season, int last = 0) {
        out.number = m.captured(number).toDouble();
        if (const double to = last ? m.captured(last).toDouble() : 0; to > out.number && to - out.number < 6)
            out.last = to;
        if (season)
            out.season = m.captured(season).toInt();
        out.title = trimmedEnds(name.left(m.capturedStart()));
        out.episode = trimmedEnds(name.mid(m.capturedEnd()));
    };
    if (const auto m = both.match(name); m.hasMatch())
        take(m, 2, 1, 3);
    else if (const auto m = crossed.match(name); m.hasMatch())
        take(m, 2, 1);
    else if (const auto m = seasonDash.match(name); m.hasMatch())
        take(m, 2, 1);
    else if (const auto m = worded.match(name); m.hasMatch())
        take(m, 1, 0);
    else if (const auto m = dashed.match(name); m.hasMatch() && !(m.captured(1).toInt() >= 1900 && m.captured(1).toInt() < 2100))
        take(m, 1, 0, 2);
    else if (const auto m = leading.match(name); m.hasMatch()) {
        take(m, m.captured(1).isEmpty() ? 2 : 1, 0);
        out.guessed = true;
    } else if (const auto m = last.match(name); m.hasMatch()) {
        take(m, 1, 0);
        out.guessed = true;
    } else
        out.title = trimmedEnds(name);
    if (out.season < 0)
        if (const auto m = seasonIn.match(out.title); m.hasMatch()) {
            out.season = m.captured(1).toInt();
            out.title = trimmedEnds(out.title.left(m.capturedStart()));
        }
    return out;
}

} // namespace sc::local
