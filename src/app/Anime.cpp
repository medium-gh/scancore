#include "SourceFilter.h"
#include "Anime.h"
#include "ShelfCache.h"

#include "App.h"

#include <optional>
#include "Library.h"
#include "OwnVideos.h"
#include "Platform.h"
#include "MpvPlayer.h"
#include "Resolve.h"
#include "TrackerCommon.h"
#include "Trackers.h"
#include "core/Database.h"
#include "core/Profiles.h"
#include "core/Html.h"
#include "core/ImageCache.h"
#include "core/KeptAnswers.h"
#include "core/Parallel.h"
#include "core/StreamRelay.h"
#include "core/Text.h"
#include "core/WatchOrder.h"
#include "extensions/ExtensionSource.h"
#include "extensions/Host.h"
#include "sources/Manifest.h"
#include "sources/addons/Addon.h"
#include "sources/addons/Debrid.h"
#include <QDesktopServices>
#include "sources/anime/EpisodeFacts.h"
#include "sources/anime/Kitsu.h"
#include "sources/anime/OnlineSubtitles.h"
#include "sources/anime/Playback.h"
#include "sources/anime/Registry.h"
#include "sources/catalogue/Catalogue.h"
#include "sources/catalogue/Tmdb.h"
#include "sources/local/LocalVideos.h"

#include <QObject>
#include <QCryptographicHash>
#include <QBuffer>
#include <QImageReader>
#include <atomic>
#include <QFileInfo>
#include <QDir>
#include <QProcess>
#include "StartProgram.h"
#include <QStandardPaths>
#include <QDateTime>
#include <QElapsedTimer>
#include <algorithm>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSet>
#include <QRegularExpression>
#include <QSettings>
#include <QThread>
#include <QTimeZone>
#include <QHostAddress>
#include <QUrlQuery>
#ifdef Q_OS_WIN
#include <qt_windows.h>
#include <shellapi.h>
#include <shlwapi.h>
#endif

#ifndef SCANCORE_TMDB_API_KEY
#define SCANCORE_TMDB_API_KEY ""
#endif

namespace sc {

namespace {

const QString kTmdb = QStringLiteral(SCANCORE_TMDB_API_KEY);
const QUrl kAniList(QStringLiteral("https://graphql.anilist.co/"));

const char *kCardFields = R"(
  id idMal
  title { romaji english native userPreferred }
  format status(version: 2) episodes duration season seasonYear
  startDate { year }
  genres averageScore popularity isAdult bannerImage
  coverImage { extraLarge large medium color }
  nextAiringEpisode { airingAt timeUntilAiring episode }
)";

const char *kMediaFields = R"(
  id idMal
  title { romaji english native userPreferred }
  synonyms
  description(asHtml: false)
  format status(version: 2) episodes duration
  season seasonYear startDate { year month day }
  genres averageScore meanScore popularity isAdult
  bannerImage
  coverImage { extraLarge large medium color }
  trailer { id site thumbnail }
  nextAiringEpisode { airingAt timeUntilAiring episode }
  studios(isMain: true) { nodes { id name } }
  relations { edges { relationType(version: 2) node { id type format episodes duration isAdult genres title { romaji english } coverImage { large } } } }
)";

// Until when AniList is taken as down (Unix seconds): its calls then go
// straight to what was cached or to the fallback (Kitsu) instead of waiting
// on it each time.
std::atomic<qint64> g_anilistDownUntil{0};

void anilistFailed() { g_anilistDownUntil = QDateTime::currentSecsSinceEpoch() + 120; }

// Until when AniList wants no more requests (it says so with a 429, and for
// how long). Nothing is sent before that.
std::atomic<qint64> g_anilistBusyUntil{0};

QJsonObject graphql(const QString &query, const QJsonObject &variables, const QString &cacheKey, qint64 ttl) {
    if (!cacheKey.isEmpty())
        if (auto cached = keptAnswer(cacheKey))
            return QJsonDocument::fromJson(*cached).object();
    std::optional<OneAtATime> turn;
    if (!cacheKey.isEmpty()) {
        turn.emplace(cacheKey);
        if (auto cached = Database::cacheGet(cacheKey))
            return QJsonDocument::fromJson(*cached).object();
    }
    if (QDateTime::currentSecsSinceEpoch() < g_anilistDownUntil) {
        if (!cacheKey.isEmpty())
            if (auto stale = Database::cacheGet(cacheKey, true))
                return QJsonDocument::fromJson(*stale).object();
        throw Error(QObject::tr("AniList is not answering right now. Try again later."), 503);
    }
    const auto busy = [&]() -> QJsonObject {
        if (!cacheKey.isEmpty())
            if (auto stale = Database::cacheGet(cacheKey, true))
                return QJsonDocument::fromJson(*stale).object();
        throw Error(QObject::tr("%1 is busy. Try again in a minute.").arg(QStringLiteral("AniList")), 429);
    };
    if (QDateTime::currentSecsSinceEpoch() < g_anilistBusyUntil)
        return busy();
    Http::expectPictures(QStringLiteral("s4.anilist.co"));
    Response response;
    try {
        response = Http::postJson(kAniList, QJsonDocument(QJsonObject{{"query", query}, {"variables", variables}}).toJson(),
                                  {{"Accept", "application/json"}}, true);
    } catch (const Error &e) {
        if (e.status() != 499)
            anilistFailed();
        if (!cacheKey.isEmpty())
            if (auto stale = Database::cacheGet(cacheKey, true))
                return QJsonDocument::fromJson(*stale).object();
        throw;
    }
    if (response.status == 429) {
        const auto wait = Http::retryAfterMs(response, QDateTime::currentDateTimeUtc());
        g_anilistBusyUntil = QDateTime::currentSecsSinceEpoch() + (wait < 0 ? 30 : std::min<qint64>(wait / 1000 + 1, 120));
        return busy();
    }
    const auto root = QJsonDocument::fromJson(response.body).object();
    const auto data = root.value("data").toObject();
    if (data.isEmpty()) {
        QString reason;
        for (const auto &e : root.value("errors").toArray()) {
            const auto error = e.toObject();
            if (error.value("status").toInt() == 404)
                throw Error(QStringLiteral("Anime not found."), 404);
            if (reason.isEmpty())
                reason = error.value("message").toString().trimmed();
        }
        // AniList is down or has switched its API off (it did so in October
        // 2026): what was fetched last time, however old, beats an error.
        anilistFailed();
        if (!cacheKey.isEmpty())
            if (auto stale = Database::cacheGet(cacheKey, true))
                return QJsonDocument::fromJson(*stale).object();
        throw Error(reason.isEmpty() || reason.size() > 200
                        ? QObject::tr("AniList is not answering right now. Try again later.")
                        : QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("AniList")).arg(reason),
                    response.status >= 400 ? response.status : 502);
    }
    if (!cacheKey.isEmpty())
        Database::cachePut(cacheKey, QJsonDocument(data).toJson(QJsonDocument::Compact), ttl);
    return data;
}

// AniList's answer, else (AniList down, not "not found") the fallback's;
// when that fails too, AniList's reason is the one given.
template <typename T>
T orFallback(const std::function<T()> &anilist, const std::function<T()> &fallback) {
    try {
        return anilist();
    } catch (const Error &e) {
        if (e.status() == 404 || e.status() == 499)
            throw;
        try {
            return fallback();
        } catch (const Error &f) {
            if (f.status() == 499)
                throw;
            throw e;
        }
    }
}

QString title(const QJsonObject &media) {
    const auto t = media.value("title").toObject();
    for (const char *key : {"english", "romaji", "userPreferred", "native"})
        if (auto value = t.value(QLatin1String(key)).toString(); !value.isEmpty())
            return value;
    return QStringLiteral("Untitled");
}

QString formatLabel(const QString &format) {
    static const QHash<QString, QString> labels{{"TV", "TV"},           {"TV_SHORT", "TV Short"}, {"MOVIE", "Movie"},
                                                {"SPECIAL", "Special"}, {"OVA", "OVA"},           {"ONA", "ONA"},
                                                {"MUSIC", "Music"}};
    return labels.value(format, format);
}

QString statusLabel(const QString &status) {
    static const QHash<QString, QString> labels{{"FINISHED", "Finished"},
                                                {"RELEASING", "Airing"},
                                                {"NOT_YET_RELEASED", "Upcoming"},
                                                {"CANCELLED", "Cancelled"},
                                                {"HIATUS", "Hiatus"}};
    return labels.value(status, status);
}

QString decodeEntitiesKeepLines(const QString &text) {
    QStringList lines;
    for (const auto &line : text.split(QLatin1Char('\n')))
        lines.append(decodeEntities(line));
    return lines.join(QLatin1Char('\n')).replace(QRegularExpression(QStringLiteral("\n{3,}")), QStringLiteral("\n\n"));
}

QString plainDescription(const QString &text) {
    auto out = text;
    out.replace(QRegularExpression(QStringLiteral("<br\\s*/?>"), QRegularExpression::CaseInsensitiveOption),
                QStringLiteral("\n"));
    out.remove(QRegularExpression(QStringLiteral("<[^>]+>")));
    out = decodeEntitiesKeepLines(out);
    return out.trimmed();
}


QVariantMap card(const QJsonObject &m) {
    const auto cover = m.value("coverImage").toObject();
    const auto next = m.value("nextAiringEpisode").toObject();
    QVariantMap map{{"anilistId", m.value("id").toInt()},
                    {"idMal", m.value("idMal").toInt()},
                    {"id", Library::idFor(QStringLiteral("anime"), QStringLiteral("anilist"),
                                          QString::number(m.value("id").toInt()))},
                    {"media", QStringLiteral("anime")},
                    {"title", title(m)},
                    {"romaji", m.value("title").toObject().value("romaji").toString()},
                    {"cover", cover.value("extraLarge").toString(cover.value("large").toString())},
                    {"coverSmall", cover.value("large").toString(cover.value("medium").toString())},
                    {"color", cover.value("color").toString()},
                    {"banner", m.value("bannerImage").toString()},
                    {"format", formatLabel(m.value("format").toString())},
                    {"status", statusLabel(m.value("status").toString())},
                    {"rawStatus", m.value("status").toString()},
                    {"episodes", m.value("episodes").toInt()},
                    {"duration", m.value("duration").toInt()},
                    {"score", m.value("averageScore").toInt()},
                    {"popularity", m.value("popularity").toInt()},
                    {"year", m.value("seasonYear").toInt() ? m.value("seasonYear").toInt()
                                                            : m.value("startDate").toObject().value("year").toInt()},
                    {"season", m.value("season").toString()},
                    {"genres", m.value("genres").toVariant()},
                    {"isAdult", m.value("isAdult").toBool()},
                    {"nextEpisode", next.value("episode").toInt()},
                    {"nextAiringAt", qint64(next.value("airingAt").toDouble())}};
    return map;
}

// What the profile in use may see (core/Profiles.h): a profile kept from
// adult titles never gets AniList's adult ones; a kids' profile not those
// for older viewers either.
bool shownToProfile(const QJsonObject &m) {
    const int maturity = sc::profiles::maturity();
    if (maturity == sc::profiles::All)
        return true;
    if (m.value("isAdult").toBool())
        return false;
    if (maturity < sc::profiles::Kids)
        return true;
    static const QSet<QString> older{QStringLiteral("Ecchi"), QStringLiteral("Hentai"), QStringLiteral("Horror"),
                                     QStringLiteral("Psychological"), QStringLiteral("Thriller")};
    for (const auto &g : m.value("genres").toArray())
        if (older.contains(g.toString()))
            return false;
    return true;
}

QVariantList cards(const QJsonArray &media) {
    QVariantList out;
    for (const auto &m : media)
        if (m.isObject() && shownToProfile(m.toObject()))
            out.append(card(m.toObject()));
    return out;
}

int releasedCount(const QJsonObject &media) {
    const auto next = media.value("nextAiringEpisode").toObject();
    if (!next.isEmpty())
        return std::max(0, next.value("episode").toInt() - 1);
    if (media.value("status").toString() == QLatin1String("NOT_YET_RELEASED"))
        return 0;
    return media.value("episodes").toInt();
}

// Whether it is part of a family with an order to watch it in, from its own
// relations.
bool orderLikely(const QJsonObject &media) {
    return watchorder::likely(media.value("relations").toObject().value("edges").toArray(), shownToProfile);
}

// Where a title of a watch order is kept.
QString orderKey(int id) { return QStringLiteral("anilist:order:%1").arg(id); }

// For a page: whether the title is likely to have an order. Where Kitsu,
// which stands in while AniList does not answer, names nothing related, it is
// not sure, and the page finds out by asking for the order.
void tellOrder(QVariantMap &page, const QJsonObject &media) {
    const bool likely = orderLikely(media) || watchorder::likely(media.value("kin").toArray(), shownToProfile);
    page.insert("hasOrder", likely);
    page.insert("orderUnsure", !likely && media.value("standIn").toBool());
}

QJsonObject mediaObject(int id) {
    return orFallback<QJsonObject>(
        [id] {
            const auto data = graphql(QStringLiteral("query ($id: Int) { Media(id: $id, type: ANIME) { %1 } }")
                                          .arg(QString::fromLatin1(kMediaFields)),
                                      {{"id", id}}, QStringLiteral("anilist:media:%1").arg(id), 6 * 3600);
            const auto media = data.value("Media").toObject();
            if (media.isEmpty())
                throw Error(QStringLiteral("Anime not found."), 404);
            return media;
        },
        [id] {
            auto media = anime::kitsu::media(id);
            const auto kept = [](int one) {
                const auto title = Database::cacheGet(orderKey(one), true);
                return title ? QJsonDocument::fromJson(*title).object() : QJsonObject();
            };
            media.insert("relations", QJsonObject{{"edges", watchorder::keptEdges(kept(id), kept)}});
            media.insert("standIn", true);
            return media;
        });
}

// ani.zip's page of an anime: its ids elsewhere, and its episodes' names and
// pictures. A page does not wait long for it: a long show's then comes in the
// background and is there the next time.
QJsonObject aniZip(int anilistId) {
    const auto cacheKey = QStringLiteral("anizip:%1").arg(anilistId);
    if (const auto cached = keptAnswer(cacheKey))
        return QJsonDocument::fromJson(*cached).object();
    const OneAtATime turn(cacheKey);
    if (const auto cached = Database::cacheGet(cacheKey))
        return QJsonDocument::fromJson(*cached).object();
    static QMutex lock;
    static QHash<int, qint64> slowUntil;
    const auto now = QDateTime::currentSecsSinceEpoch();
    const bool slow = [&] { QMutexLocker held(&lock); return slowUntil.value(anilistId) > now; }();
    const auto ask = [anilistId, cacheKey](int timeoutMs) -> std::optional<QJsonObject> {
        const auto response = Http::get(QUrl(QStringLiteral("https://api.ani.zip/mappings?anilist_id=%1").arg(anilistId)), {}, timeoutMs);
        if (response.status == 404)
            Database::cachePut(cacheKey, "{}", 3600);
        if (!response.ok())
            return std::nullopt;
        Database::cachePut(cacheKey, response.body, 12 * 3600);
        return QJsonDocument::fromJson(response.body).object();
    };
    if (!slow) {
        try {
            if (const auto zip = ask(6000))
                return *zip;
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            {
                QMutexLocker held(&lock);
                slowUntil.insert(anilistId, now + 90);
            }
            runInBackground([ask] {
                try {
                    ask(60000);
                } catch (const Error &) {
                }
            });
        }
    }
    if (const auto stale = Database::cacheGet(cacheKey, true))
        return QJsonDocument::fromJson(*stale).object();
    return {};
}

QPair<QString, QString> currentSeason() {
    const auto now = QDateTime::currentDateTimeUtc().date();
    const int m = now.month();
    const auto season = m <= 3 ? "WINTER" : m <= 6 ? "SPRING" : m <= 9 ? "SUMMER" : "FALL";
    return {QString::fromLatin1(season), QString::number(now.year())};
}

} // namespace

bool Anime::webPlayerAvailable() const {
#if defined(SCANCORE_HAVE_WEBENGINE) || defined(SCANCORE_HAVE_WEBVIEW)
    return true;
#else
    return false;
#endif
}

bool Anime::nativePlayerAvailable() const { return MpvPlayer::supported(); }

QString Anime::playerEngine() const {
    // Development override: SCANCORE_PLAYER=webengine|system.
    if (const auto forced = qEnvironmentVariable("SCANCORE_PLAYER"); !forced.isEmpty())
        return forced;
#if defined(SCANCORE_HAVE_WEBVIEW) && defined(Q_OS_WIN)
    // The episodes are H.264, which the Qt WebEngine in the official Qt
    // packages cannot decode; WebView2 can. It ships with Windows 11 and is
    // installed with Edge on Windows 10, but may have been removed.
    static const bool webView2 = [] {
        for (const auto *root : {"HKEY_LOCAL_MACHINE\\SOFTWARE\\WOW6432Node", "HKEY_LOCAL_MACHINE\\SOFTWARE",
                                 "HKEY_CURRENT_USER\\Software"}) {
            const QSettings key(QStringLiteral("%1\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}")
                                    .arg(QLatin1String(root)),
                                QSettings::NativeFormat);
            const auto version = key.value(QStringLiteral("pv")).toString();
            if (!version.isEmpty() && version != QLatin1String("0.0.0.0"))
                return true;
        }
        return false;
    }();
    if (webView2)
        return QStringLiteral("system");
#elif defined(SCANCORE_HAVE_WEBVIEW)
    return QStringLiteral("system");
#endif
#ifdef SCANCORE_HAVE_WEBENGINE
    return QStringLiteral("webengine");
#else
    return {};
#endif
}

QString Anime::seriesId(int anilistId) const {
    // None yet: a MyAnimeList title still being looked up, or one AniList
    // does not have. All of them would otherwise share "anime:anilist:0".
    if (anilistId <= 0)
        return {};
    return Library::idFor(QStringLiteral("anime"), QStringLiteral("anilist"), QString::number(anilistId));
}

QStringList Anime::genres() const {
    return {QStringLiteral("Action"),    QStringLiteral("Adventure"),    QStringLiteral("Comedy"),
            QStringLiteral("Drama"),     QStringLiteral("Ecchi"),        QStringLiteral("Fantasy"),
            QStringLiteral("Horror"),    QStringLiteral("Mahou Shoujo"), QStringLiteral("Mecha"),
            QStringLiteral("Music"),     QStringLiteral("Mystery"),      QStringLiteral("Psychological"),
            QStringLiteral("Romance"),   QStringLiteral("Sci-Fi"),       QStringLiteral("Slice of Life"),
            QStringLiteral("Sports"),    QStringLiteral("Supernatural"), QStringLiteral("Thriller")};
}

QVariantMap Anime::seriesFor(const QVariantMap &media) const {
    QVariantMap extra{{"anilistId", media.value("anilistId")}, {"banner", media.value("banner")},
                      {"color", media.value("color")},         {"format", media.value("format")},
                      {"episodes", media.value("episodes")},   {"score", media.value("score")},
                      {"year", media.value("year")}};
    if (media.contains("isAdult")) extra.insert("isAdult", media.value("isAdult"));
    return {{"id", seriesId(media.value("anilistId").toInt())},
            {"media", QStringLiteral("anime")},
            {"source", QStringLiteral("anilist")},
            {"sourceUrl", QStringLiteral("https://anilist.co/anime/%1").arg(media.value("anilistId").toInt())},
            {"title", media.value("title")},
            {"cover", media.value("cover")},
            {"description", media.value("description")},
            {"status", media.value("status")},
            {"genres", media.value("genres")},
            {"extra", extra}};
}

namespace {

// MyAnimeList's rankings as the home page's shelves, in the shape of
// AniList's cards.
QVariantMap malCard(const QJsonObject &n) {
    static const QHash<QString, QString> formats{{"tv", "TV"},        {"movie", "Movie"},  {"ova", "OVA"},   {"ona", "ONA"},
                                                 {"special", "Special"}, {"music", "Music"}, {"tv_special", "TV Special"}};
    static const QHash<QString, QString> statuses{{"finished_airing", "Finished"}, {"currently_airing", "Airing"},
                                                  {"not_yet_aired", "Upcoming"}};
    const auto alt = n.value("alternative_titles").toObject();
    const auto english = alt.value("en").toString();
    const auto picture = n.value("main_picture").toObject();
    QStringList genres;
    for (const auto &g : n.value("genres").toArray())
        genres.append(g.toObject().value("name").toString());
    return {{"anilistId", 0},
            {"idMal", n.value("id").toInt()},
            {"id", Library::idFor(QStringLiteral("anime"), QStringLiteral("mal"), QString::number(n.value("id").toInt()))},
            {"media", QStringLiteral("anime")},
            {"title", english.isEmpty() ? n.value("title").toString() : english},
            {"romaji", n.value("title").toString()},
            {"cover", picture.value("large").toString(picture.value("medium").toString())},
            {"coverSmall", picture.value("medium").toString()},
            {"format", formats.value(n.value("media_type").toString(), n.value("media_type").toString().toUpper())},
            {"status", statuses.value(n.value("status").toString())},
            {"episodes", n.value("num_episodes").toInt()},
            {"score", int(std::round(n.value("mean").toDouble() * 10))},
            {"year", n.value("start_season").toObject().value("year").toInt(n.value("start_date").toString().left(4).toInt())},
            {"genres", genres},
            {"catalog", QStringLiteral("mal")}};
}

QVariantList malList(const QString &path, QList<QPair<QString, QString>> params, bool refresh = false) {
    const auto id = Anime::malClientId();
    params.append({QStringLiteral("fields"), QStringLiteral("alternative_titles,media_type,num_episodes,start_season,start_date,status,mean,main_picture,genres")});
    params.append({QStringLiteral("limit"), QStringLiteral("30")});
    QUrl url(QStringLiteral("https://api.myanimelist.net/v2") + path);
    QUrlQuery query;
    for (const auto &[k, v] : params)
        query.addQueryItem(k, v);
    url.setQuery(query);
    const auto key = QStringLiteral("mal:anime:") + url.toString();
    QByteArray body;
    if (auto cached = refresh ? std::nullopt : Database::cacheGet(key))
        body = *cached;
    else {
        const auto response = Http::get(url, {{"X-MAL-CLIENT-ID", id.toUtf8()}, {"Accept", "application/json"}}, 12000);
        if (!response.ok()) {
            if (auto stale = Database::cacheGet(key, true))
                body = *stale;
            else
                throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("MyAnimeList")).arg(response.status), response.status);
        } else {
            body = response.body;
            Database::cachePut(key, body, 3600);
        }
    }
    QVariantList out;
    for (const auto &row : QJsonDocument::fromJson(body).object().value("data").toArray())
        out.append(malCard(row.toObject().value("node").toObject()));
    return out;
}

} // namespace

QString Anime::malClientId() {
#ifdef SCANCORE_MAL_CLIENT_ID
    return QStringLiteral(SCANCORE_MAL_CLIENT_ID);
#else
    return {};
#endif
}

QHash<int, QString> Anime::currentCovers(const QList<int> &ids) {
    QHash<int, QString> out;
    for (qsizetype from = 0; from < ids.size(); from += 50) {
        QJsonArray page;
        for (const int id : ids.mid(from, 50))
            page.append(id);
        QJsonArray media;
        try {
            // Not cached: the stored address is the stale one.
            media = graphql(QStringLiteral("query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: ANIME) "
                                           "{ id coverImage { extraLarge large } } } }"),
                            {{"ids", page}}, {}, 0)
                        .value("Page").toObject().value("media").toArray();
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            // AniList's API down: each as its page gets it (Kitsu's), a
            // few at a time.
            for (const int id : ids.mid(from, 12)) {
                try {
                    media.append(mediaObject(id));
                } catch (const Error &) {
                }
            }
        }
        for (const auto &value : media) {
            const auto m = value.toObject();
            const auto cover = m.value("coverImage").toObject();
            out.insert(m.value("id").toInt(), cover.value("extraLarge").toString(cover.value("large").toString()));
        }
    }
    return out;
}

QHash<int, int> Anime::airedEpisodes(const QList<int> &ids) {
    QHash<int, int> out;
    for (qsizetype from = 0; from < ids.size(); from += 50) {
        QJsonArray page;
        for (const int id : ids.mid(from, 50))
            page.append(id);
        QJsonArray media;
        try {
            media = graphql(QStringLiteral("query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: ANIME) "
                                           "{ id status episodes nextAiringEpisode { episode } } } }"),
                            {{"ids", page}}, {}, 0)
                        .value("Page").toObject().value("media").toArray();
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            continue;
        }
        for (const auto &value : media) {
            const auto m = value.toObject();
            const auto next = m.value("nextAiringEpisode").toObject();
            const QString status = m.value("status").toString();
            // Airing: the one before the next; finished: all of them; not
            // yet aired: none.
            const int aired = !next.isEmpty() ? next.value("episode").toInt() - 1
                              : status == QLatin1String("FINISHED") ? m.value("episodes").toInt()
                                                                    : 0;
            if (aired > 0 || status == QLatin1String("NOT_YET_RELEASED"))
                out.insert(m.value("id").toInt(), std::max(0, aired));
        }
    }
    return out;
}

Task *Anime::anilistIdFor(int malId) {
    return Task::run([malId]() -> QVariant {
        const int id = orFallback<int>(
            [malId] {
                const auto data = graphql(QStringLiteral("query ($id: Int) { Media(idMal: $id, type: ANIME) { id } }"),
                                          {{"id", malId}}, QStringLiteral("anilist:idmal:%1").arg(malId), 30 * 86400);
                return data.value("Media").toObject().value("id").toInt();
            },
            [malId] {
                if (const int found = anime::kitsu::anilistIdForMal(malId))
                    return found;
                throw Error(QStringLiteral("AniList has no entry for this anime yet."), 404);
            });
        if (!id)
            throw Error(QStringLiteral("AniList has no entry for this anime yet."), 404);
        return id;
    });
}

// Home only shows Trending. Opening it should not start the four other
// catalogue requests used by the Anime tab.
Task *Anime::trending(bool refresh) {
    const bool mal = App::instance()->settings().value(QStringLiteral("catalogAnime")) == QLatin1String("mal")
                     && !malClientId().isEmpty();
    return Task::run([mal, refresh]() -> QVariant {
        const auto key = mal ? QStringLiteral("home:trending:mal") : QStringLiteral("home:trending:anilist");
        if (auto hit = cachedShelf(key, refresh))
            return *hit;
        QVariantList items;
        try {
            if (mal) {
                items = malList(QStringLiteral("/anime/ranking"), {{"ranking_type", "airing"}}, refresh);
            } else {
                const auto data = graphql(QStringLiteral("query { Page(page: 1, perPage: 30) { media(type: ANIME, "
                                          "isAdult: false, sort: [TRENDING_DESC,POPULARITY_DESC]) { %1 } } }")
                                              .arg(QString::fromLatin1(kCardFields)), {}, {}, 0);
                items = cards(data.value("Page").toObject().value("media").toArray());
            }
        } catch (const Error &e) {
            if (e.status() == 499) throw;
            items = cards(anime::kitsu::list(QStringLiteral("trending")));
        }
        const QVariantMap result{{"trending", items}};
        Database::cachePut(key, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), 3600);
        return result;
    });
}

Task *Anime::home() {
    const auto catalog = App::instance()->settings().value(QStringLiteral("catalogAnime")).toString();
    if (catalog == QLatin1String("mal") && !malClientId().isEmpty())
        return Task::run([]() -> QVariant {
            const auto [season, year] = currentSeason();
            // MyAnimeList's lists, Kitsu's like them when it is down.
            const auto mal = [](const QString &path, QList<QPair<QString, QString>> params, const QString &kitsuList) {
                return [=]() -> QVariant {
                    try {
                        return malList(path, params);
                    } catch (const Error &e) {
                        if (e.status() == 499)
                            throw;
                        try {
                            return cards(anime::kitsu::list(kitsuList));
                        } catch (const Error &) {
                            throw e;
                        }
                    }
                };
            };
            QList<std::function<QVariant()>> jobs{
                mal(QStringLiteral("/anime/ranking"), {{"ranking_type", "airing"}}, QStringLiteral("trending")),
                mal(QStringLiteral("/anime/ranking"), {{"ranking_type", "bypopularity"}}, QStringLiteral("popular")),
                mal(QStringLiteral("/anime/season/%1/%2").arg(year, season.toLower()), {{"sort", "anime_num_list_users"}},
                    QStringLiteral("season")),
                mal(QStringLiteral("/anime/ranking"), {{"ranking_type", "all"}}, QStringLiteral("top")),
                mal(QStringLiteral("/anime/ranking"), {{"ranking_type", "movie"}}, QStringLiteral("movies")),
                // The spotlight wants banners, which MyAnimeList has not:
                // AniList's, else Kitsu's.
                [] {
                    return QVariant(cards(orFallback<QJsonArray>(
                        [] {
                            const auto data = graphql(QStringLiteral("query { Page(page: 1, perPage: 12) { media(type: ANIME, "
                                                                     "isAdult: false, sort: [TRENDING_DESC]) { %1 } } }")
                                                          .arg(QString::fromLatin1(kCardFields)),
                                                      {}, QStringLiteral("anilist:spotlight"), 3600);
                            return data.value("Page").toObject().value("media").toArray();
                        },
                        [] { return anime::kitsu::list(QStringLiteral("trending")); })));
                },
            };
            const auto results = parallel(jobs);
            if (std::none_of(results.begin(), results.end(), [](auto &r) { return r.ok(); }))
                throw Error(results.first().error);
            auto value = [&](int i) { return results[i].ok() ? *results[i].value : QVariant(QVariantList()); };
            return QVariantMap{{"trending", value(0)}, {"popular", value(1)}, {"season", value(2)}, {"top", value(3)},
                               {"movies", value(4)}, {"spotlight", value(5)},
                               {"seasonName", QStringLiteral("%1 %2").arg(season.left(1) + season.mid(1).toLower(), year)},
                               {"catalog", QStringLiteral("mal")}};
        });
    return Task::run([]() -> QVariant {
        const auto [season, year] = currentSeason();
        // Each list from AniList, else Kitsu's like it.
        const auto list = [](const QString &sort, const QString &extraDecl, const QString &extraArgs,
                             const QJsonObject &vars, const QString &kitsuList) {
            return [=]() -> QVariant {
                return cards(orFallback<QJsonArray>(
                    [&] {
                        QJsonObject variables = vars;
                        variables.insert("sort", QJsonArray::fromStringList(sort.split(',')));
                        variables.insert("perPage", 30);
                        const auto key = QStringLiteral("anilist:list:%1:%2")
                                             .arg(sort, QString::fromUtf8(QJsonDocument(vars).toJson(QJsonDocument::Compact)));
                        const auto data = graphql(QStringLiteral("query ($sort: [MediaSort], $perPage: Int%1) { Page(page: 1, "
                                                                 "perPage: $perPage) { media(type: ANIME, isAdult: false, sort: "
                                                                 "$sort%2) { %3 } } }")
                                                      .arg(extraDecl, extraArgs, QString::fromLatin1(kCardFields)),
                                                  variables, key, 3600);
                        return data.value("Page").toObject().value("media").toArray();
                    },
                    [&] { return anime::kitsu::list(kitsuList); }));
            };
        };
        QList<std::function<QVariant()>> jobs{
            list(QStringLiteral("TRENDING_DESC,POPULARITY_DESC"), {}, {}, {}, QStringLiteral("trending")),
            list(QStringLiteral("POPULARITY_DESC"), {}, {}, {}, QStringLiteral("popular")),
            list(QStringLiteral("POPULARITY_DESC,SCORE_DESC"),
                 QStringLiteral(", $season: MediaSeason, $seasonYear: Int"),
                 QStringLiteral(", season: $season, seasonYear: $seasonYear"),
                 {{"season", season}, {"seasonYear", year.toInt()}}, QStringLiteral("season")),
            list(QStringLiteral("SCORE_DESC"), {}, {}, {}, QStringLiteral("top")),
            list(QStringLiteral("TRENDING_DESC,POPULARITY_DESC"), QStringLiteral(", $format: MediaFormat"), QStringLiteral(", format: $format"),
                 {{"format", "MOVIE"}}, QStringLiteral("movies")),
        };
        const auto results = parallel(jobs);
        if (std::none_of(results.begin(), results.end(), [](auto &r) { return r.ok(); }))
            throw Error(results.first().error);
        auto value = [&](int i) { return results[i].ok() ? *results[i].value : QVariant(QVariantList()); };
        return QVariantMap{{"trending", value(0)}, {"popular", value(1)}, {"season", value(2)}, {"top", value(3)}, {"movies", value(4)},
                           {"seasonName", QStringLiteral("%1 %2").arg(season.left(1) + season.mid(1).toLower(), year)},
                           {"catalog", QStringLiteral("anilist")}};
    });
}

// Everything a studio made, by AniList: by its id, or its name when the
// details came from a cache older than the ids (or from Kitsu).
static QVariantMap studioMedia(const QVariantMap &filters) {
    auto sort = filters.value("sort").toString();
    if (sort.isEmpty() || sort == QLatin1String("SEARCH_MATCH"))
        sort = QStringLiteral("POPULARITY_DESC");
    QJsonObject vars{{"page", std::max(1, filters.value("page").toInt())}, {"sort", QJsonArray{sort}}};
    if (const int id = filters.value("studioId").toInt(); id > 0)
        vars.insert("id", id);
    else
        vars.insert("search", filters.value("studio").toString());
    const auto data = graphql(QStringLiteral("query ($id: Int, $search: String, $page: Int, $sort: [MediaSort]) { Studio(id: $id, "
                                             "search: $search) { id name media(page: $page, perPage: 40, sort: $sort, isMain: true) "
                                             "{ pageInfo { hasNextPage } nodes { type %1 } } } }")
                                  .arg(QString::fromLatin1(kCardFields)),
                              vars, QStringLiteral("anilist:studio:") + QJsonDocument(vars).toJson(QJsonDocument::Compact), 3600);
    const auto studio = data.value("Studio").toObject();
    const auto media = studio.value("media").toObject();
    const bool adult = filters.value("adult").toBool();
    QJsonArray anime;
    for (const auto &value : media.value("nodes").toArray())
        if (value.toObject().value("type").toString() == QLatin1String("ANIME") && (adult || !value.toObject().value("isAdult").toBool()))
            anime.append(value);
    return {{"results", cards(anime)},
            {"hasNextPage", media.value("pageInfo").toObject().value("hasNextPage").toBool()},
            {"studio", studio.value("name").toString()}};
}

Task *Anime::search(const QVariantMap &filters) {
    return Task::run([filters]() -> QVariant {
        if (filters.value("studioId").toInt() > 0 || !filters.value("studio").toString().isEmpty())
            return studioMedia(filters);
        const auto q = filters.value("q").toString().simplified();
        auto sort = filters.value("sort").toString();
        if (sort.isEmpty() || (sort == QLatin1String("SEARCH_MATCH") && q.isEmpty()))
            sort = q.isEmpty() ? QStringLiteral("POPULARITY_DESC") : QStringLiteral("SEARCH_MATCH");
        QJsonObject vars{{"page", std::max(1, filters.value("page").toInt())},
                         {"perPage", 40},
                         {"sort", QJsonArray{sort}},
                         {"isAdult", filters.value("adult").toBool()}};
        if (!q.isEmpty())
            vars.insert("search", q);
        if (const auto g = filters.value("genres").toStringList(); !g.isEmpty())
            vars.insert("genres", QJsonArray::fromStringList(g));
        if (const auto y = filters.value("yearFrom").toInt(); y > 0)
            vars.insert("yearGreater", y * 10000);
        if (const auto y = filters.value("yearTo").toInt(); y > 0)
            vars.insert("yearLesser", (y + 1) * 10000);
        if (const auto s = filters.value("status").toString(); !s.isEmpty())
            vars.insert("status", s);
        if (const auto f = filters.value("format").toString(); !f.isEmpty())
            vars.insert("format", f);
        QJsonObject data;
        try {
            data = graphql(
            QStringLiteral("query ($search: String, $page: Int, $perPage: Int, $genres: [String], $yearGreater: "
                           "FuzzyDateInt, $yearLesser: FuzzyDateInt, $status: MediaStatus, $format: MediaFormat, $sort: "
                           "[MediaSort], $isAdult: Boolean) { Page(page: $page, perPage: $perPage) { pageInfo { "
                           "hasNextPage } media(search: $search, type: ANIME, sort: $sort, genre_in: $genres, "
                           "startDate_greater: $yearGreater, startDate_lesser: $yearLesser, status: $status, format: "
                           "$format, isAdult: $isAdult) { %1 } } }")
                .arg(QString::fromLatin1(kCardFields)),
            vars, QStringLiteral("anilist:search:") + QJsonDocument(vars).toJson(QJsonDocument::Compact), 3600);
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            // AniList is down: Kitsu's search, its matches in AniList's shape.
            try {
                const auto found = anime::kitsu::search(filters);
                return QVariantMap{{"results", cards(found.value("media").toArray())},
                                   {"hasNextPage", found.value("hasNextPage").toBool()}};
            } catch (const Error &) {
                throw e;
            }
        }
        const auto page = data.value("Page").toObject();
        return QVariantMap{{"results", cards(page.value("media").toArray())},
                           {"hasNextPage", page.value("pageInfo").toObject().value("hasNextPage").toBool()}};
    });
}

Task *Anime::media(int anilistId) {
    const auto work = [anilistId]() -> QVariant {
        const auto m = mediaObject(anilistId);
        auto map = card(m);
        map.insert("description", plainDescription(m.value("description").toString()));
        // Every name it is known by, for finding it on anime sources.
        QStringList titles{map.value("title").toString()};
        const auto names = m.value("title").toObject();
        for (const char *key : {"english", "romaji", "userPreferred", "native"})
            titles.append(names.value(QLatin1String(key)).toString());
        for (const auto &synonym : m.value("synonyms").toArray())
            titles.append(synonym.toString());
        titles.removeAll(QString());
        titles.removeDuplicates();
        map.insert("titles", titles);
        QStringList studios;
        QVariantList studioIds;
        for (const auto &s : m.value("studios").toObject().value("nodes").toArray()) {
            studios.append(s.toObject().value("name").toString());
            studioIds.append(s.toObject().value("id").toInt());
        }
        map.insert("studios", studios);
        map.insert("studioIds", studioIds);
        map.insert("released", releasedCount(m));
        const auto trailer = m.value("trailer").toObject();
        if (trailer.value("site").toString() == QLatin1String("youtube"))
            map.insert("trailer", QStringLiteral("https://www.youtube.com/watch?v=%1").arg(trailer.value("id").toString()));
        QVariantList relations;
        for (const auto &e : m.value("relations").toObject().value("edges").toArray()) {
            const auto edge = e.toObject();
            const auto node = edge.value("node").toObject();
            if (node.value("type").toString() != QLatin1String("ANIME"))
                continue;
            auto relation = edge.value("relationType").toString();
            relation = relation == QLatin1String("COMPILATION") ? QStringLiteral("SUMMARY") : relation == QLatin1String("CONTAINS") ? QStringLiteral("SIDE_STORY") : relation;
            relations.append(QVariantMap{{"anilistId", node.value("id").toInt()},
                                         {"relation", relation.replace('_', ' ').toLower()},
                                         {"title", title(node)},
                                         {"format", formatLabel(node.value("format").toString())},
                                         {"cover", node.value("coverImage").toObject().value("large").toString()}});
        }
        map.insert("relations", relations);
        tellOrder(map, m);
        return map;
    };
    return Task::run([work] { return keptFirst(work); });
}

// ----------------------------------------------------- the order to watch in

namespace {

// A title of a watch order is kept by itself (families share them), with the
// day it was asked for: shown for as long as it is kept, asked for again
// after a week, sooner while it or what follows it is coming out (orderKey).
bool orderDue(const QJsonObject &title) {
    const auto age = QDateTime::currentSecsSinceEpoch() - qint64(title.value("askedAt").toDouble());
    const auto status = title.value("status").toString();
    return age < 0 || age > (status == QLatin1String("RELEASING") || status == QLatin1String("NOT_YET_RELEASED") ? 2 : 7) * 86400;
}

// Asks for these, fifty at once; `deep`: with the titles next to them, which
// is the next step of the family in the same answer.
void askOrder(const QList<int> &ids, bool deep, bool books, watchorder::Titles &titles) {
    const auto fields = QString::fromLatin1(kCardFields) + QStringLiteral(" startDate { month day } ");
    const auto ends = QStringLiteral("relations { edges { relationType(version: 2) node { id type } } } ");
    const auto query = books ? QStringLiteral("query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: MANGA) { %1 } } }").arg(watchorder::bookFields(deep))
                             : QStringLiteral("query ($ids: [Int]) { Page(perPage: 50) { media(id_in: $ids, type: ANIME) { %1 %2 } } }")
                                   .arg(fields, deep ? QStringLiteral("relations { edges { relationType(version: 2) node { id type %1 %2 } } }").arg(fields, ends) : ends);
    for (qsizetype from = 0; from < ids.size(); from += 50) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        QJsonArray some;
        for (const int id : ids.mid(from, 50))
            some.append(id);
        const auto data = graphql(query, {{"ids", some}}, {}, 0);
        watchorder::Titles fresh;
        const auto media = data.value("Page").toObject().value("media").toArray();
        watchorder::add(fresh, media);
        // (With what is next to them: whether each has an order.)
        if (books && deep)
            for (const auto &title : media)
                watchorder::note(title.toObject());
        const auto now = QDateTime::currentSecsSinceEpoch();
        // (One AniList no longer has is not asked for each time.)
        for (const auto &id : std::as_const(some))
            if (!fresh.contains(id.toInt()))
                fresh.insert(id.toInt(), {});
        for (auto it = fresh.begin(); it != fresh.end(); ++it) {
            auto kept = it.value();
            kept.insert("askedAt", double(now));
            Database::cachePut(orderKey(it.key()), QJsonDocument(kept).toJson(QJsonDocument::Compact), 365 * 86400);
            titles.insert(it.key(), it.value());
        }
    }
}

// Comics and novels: adult ones only where they are switched on.
std::function<bool(const QJsonObject &)> shownBooks() {
    const bool adult = Database::pref(QStringLiteral("setting.showNsfwSources"), false).toBool();
    return [adult](const QJsonObject &m) { return (adult || !m.value("isAdult").toBool()) && shownToProfile(m); };
}

QVariantMap bookCard(const QJsonObject &m) {
    const auto entry = catalogue::anilistEntry(m);
    const auto cover = m.value("coverImage").toObject();
    return {{"anilistId", m.value("id").toInt()},
            {"media", entry.media},
            {"title", entry.title},
            {"cover", cover.value("extraLarge").toString(entry.cover)},
            {"coverSmall", entry.cover},
            {"format", entry.type},
            {"rawStatus", m.value("status").toString()},
            {"chapters", m.value("chapters").toInt()},
            {"year", entry.year},
            {"entry", entry.toMap()}};
}

QVariantMap orderOf(int seed, bool books) {
    const std::function<bool(const QJsonObject &)> shown = books ? shownBooks() : shownToProfile;
    watchorder::Titles titles;
    watchorder::Order order;
    QList<int> due;
    // Those of them kept here; the rest are left to ask for.
    const auto absent = [&](const QList<int> &ids) {
        QList<int> out;
        for (const int id : ids) {
            const auto kept = Database::cacheGet(orderKey(id), true);
            if (!kept) {
                out.append(id);
                continue;
            }
            auto title = QJsonDocument::fromJson(*kept).object();
            if (orderDue(title))
                due.append(id);
            title.remove("askedAt");
            titles.insert(id, title);
        }
        return out;
    };
    // Until the family is whole. AniList is asked a few times at the most:
    // each answer goes two steps on.
    int asked = 0;
    const auto gather = [&]() -> bool {
        for (;;) {
            order = watchorder::arrange(seed, titles, shown);
            if (order.missing.isEmpty())
                return true;
            const auto wanted = absent(order.missing);
            if (wanted.size() < order.missing.size())
                continue;
            if (AsKept::now())
                throw Error(QStringLiteral("Not kept"), 499);
            if (++asked > 10)
                return false;
            askOrder(wanted, true, books, titles);
        }
    };
    bool whole = false;
    try {
        whole = gather();
        if (!due.isEmpty()) {
            if (AsKept::now()) {
                AsKept::dated();
            } else {
                // (All of them, so that they come due together.)
                askOrder(titles.keys(), false, books, titles);
                whole = gather();
            }
        }
    } catch (const Error &e) {
        // No network, or enough asked for now: what there is of it. Each
        // answer was kept, so the next time goes on from there.
        if (AsKept::now() || CancelScope::cancelled())
            throw;
        // Nothing of it: as Kitsu links them, until AniList answers again
        // (shows only).
        if (order.release.size() < 2) {
            if (books)
                throw;
            try {
                auto family = anime::kitsu::family(seed, shownToProfile);
                titles = std::move(family.titles);
                order = std::move(family.order);
            } catch (const Error &) {
                if (CancelScope::cancelled())
                    throw;
                throw e;
            }
        }
    }
    QVariantList rows, story;
    for (const auto &place : std::as_const(order.release)) {
        auto row = books ? bookCard(titles.value(place.id)) : card(titles.value(place.id));
        row.insert("kind", QString(place.kind).replace(QLatin1Char('_'), QLatin1Char(' ')).toLower());
        rows.append(row);
    }
    for (const auto &place : std::as_const(order.story))
        story.append(place.id);
    return {{"rows", rows}, {"story", story}, {"whole", whole}};
}

} // namespace

Task *Anime::watchOrder(int anilistId, const QString &media) {
    const bool books = media != QLatin1String("anime");
    return Task::run([anilistId, books]() -> QVariant { return keptFirst([&] { return QVariant(orderOf(anilistId, books)); }); });
}

std::optional<bool> Anime::mayHaveOrder(int anilistId) {
    if (anilistId <= 0)
        return false;
    const auto shown = shownBooks();
    watchorder::Titles titles;
    qint64 asked = 0;
    for (;;) {
        const auto order = watchorder::arrange(anilistId, titles, shown);
        const auto had = titles.size();
        for (const int id : order.missing)
            if (const auto kept = Database::cacheGet(orderKey(id), true)) {
                auto title = QJsonDocument::fromJson(*kept).object();
                const auto day = qint64(title.take("askedAt").toDouble());
                if (id == anilistId)
                    asked = day;
                titles.insert(id, title);
            }
        if (titles.size() != had)
            continue;
        if (order.release.size() > 1)
            return true;
        if (!order.missing.isEmpty())
            return watchorder::noted(anilistId);
        // All of it is known, and it stands alone: for a month.
        const auto age = QDateTime::currentSecsSinceEpoch() - asked;
        return age >= 0 && age < watchorder::kStandsAlone ? std::optional(false) : std::nullopt;
    }
}

void Anime::askWhetherOrder(int anilistId) {
    watchorder::Titles titles;
    askOrder({anilistId}, true, true, titles);
}

namespace {
QString fillersKey(const QString &seriesId) { return QStringLiteral("anime-fillers:") + seriesId; }

// The numbers of a show's fillers, by which Home knows what comes next.
void keepFillers(const QString &seriesId, const QVariantList &episodes) {
    QJsonArray fillers;
    int last = 0;
    for (const auto &value : episodes) {
        const auto episode = value.toMap();
        const int number = episode.value(QStringLiteral("number")).toInt();
        last = std::max(last, number);
        if (episode.value(QStringLiteral("filler")).toBool())
            fillers.append(number);
    }
    if (!seriesId.isEmpty() && !fillers.isEmpty())
        Database::cachePut(fillersKey(seriesId), QJsonDocument(QJsonObject{{"fillers", fillers}, {"last", last}}).toJson(QJsonDocument::Compact), 180 * 86400);
}

// Which of an anime's episodes are fillers or recaps, as MyAnimeList marks
// them: a hundred on a page, each kept (one that is full for two months).
struct Marks {
    QHash<int, QString> marks;
    QList<int> due; // pages to ask for
};

QString marksKey(int malId, int page) { return QStringLiteral("mal:marks:%1:%2").arg(malId).arg(page); }

Marks keptMarks(const QJsonObject &m) {
    Marks out;
    const int mal = m.value("idMal").toInt(), count = releasedCount(m);
    // (One season has none worth asking for.)
    if (mal <= 0 || count < 14)
        return out;
    for (int page = 0; page < std::min(30, (count + 99) / 100); ++page) {
        const auto key = marksKey(mal, page);
        auto kept = Database::cacheGet(key);
        if (!kept) {
            out.due.append(page);
            kept = Database::cacheGet(key, true);
        }
        if (!kept)
            continue;
        const auto marks = QJsonDocument::fromJson(*kept).object();
        for (auto it = marks.begin(); it != marks.end(); ++it)
            out.marks.insert(it.key().toInt(), it.value().toString());
    }
    return out;
}

// Asks for those due, one after another (asked for several at once the site
// stops answering), the one with episode `at` first: MyAnimeList itself, else
// Jikan, which reads it for others. `came` is called when the first is in,
// and after the last.
void askMarks(const QJsonObject &m, int at, const std::function<void()> &came) {
    static QMutex one;
    static std::atomic<qint64> quietUntil{0};
    QMutexLocker locker(&one);
    const int mal = m.value("idMal").toInt();
    const bool finished = m.value("status").toString() == QLatin1String("FINISHED");
    auto due = keptMarks(m).due;
    if (const auto first = due.indexOf(std::max(0, at - 1) / 100); first > 0)
        due.move(first, 0);
    const auto page = [&](int page) -> bool {
        anime::EpisodeMarks found;
        bool answered = false;
        const auto ask = [&](const QString &url, const std::function<anime::EpisodeMarks(const QByteArray &)> &read) {
            try {
                const auto response = Http::get(QUrl(url), {}, 12000);
                answered = answered || response.ok() || response.status == 404;
                if (response.ok())
                    found = read(response.body);
            } catch (const Error &e) {
                if (e.status() == 499)
                    throw;
            }
        };
        ask(QStringLiteral("https://myanimelist.net/anime/%1/_/episode?offset=%2").arg(mal).arg(page * 100), anime::marksOnPage);
        if (!found.rows)
            ask(QStringLiteral("https://api.jikan.moe/v4/anime/%1/episodes?page=%2").arg(mal).arg(page + 1),
                [](const QByteArray &body) { return anime::marksInAnswer(QJsonDocument::fromJson(body).object()); });
        if (!found.rows && !answered)
            return false;
        QJsonObject marks;
        for (auto it = found.marks.cbegin(); it != found.marks.cend(); ++it)
            marks.insert(QString::number(it.key()), it.value());
        Database::cachePut(marksKey(mal, page), QJsonDocument(marks).toJson(QJsonDocument::Compact),
                           (!found.rows ? 1 : found.rows >= 100 || finished ? 60 : 4) * 86400);
        return true;
    };
    int done = 0;
    for (const int n : std::as_const(due)) {
        if (CancelScope::cancelled() || QDateTime::currentSecsSinceEpoch() < quietUntil)
            break;
        if (!page(n)) {
            quietUntil = QDateTime::currentSecsSinceEpoch() + 1800;
            break;
        }
        if (++done == 1)
            came();
    }
    if (done > 1)
        came();
}

// AniList says how many there are; ani.zip names them and has their pictures.
// Before it has answered (`naming`) a page can list them all the same.
QVariantList episodeRows(const QJsonObject &m, const QJsonObject &zip, bool naming = false) {
    QHash<int, QVariantMap> known;
    const auto today = QDateTime::currentDateTimeUtc();
    int highest = 0;
    const auto eps = zip.value("episodes").toObject();
    static const QRegularExpression digits(QStringLiteral("^\\d+$"));
    for (auto it = eps.begin(); it != eps.end(); ++it) {
        if (!digits.match(it.key()).hasMatch())
            continue;
        const auto e = it.value().toObject();
        const auto air = e.value("airDate").toString(e.value("airdate").toString());
        if (!air.isEmpty() && QDateTime::fromString(air, Qt::ISODate) > today)
            continue;
        const int number = it.key().toInt();
        const auto titles = e.value("title").toObject();
        auto name = titles.value("en").toString();
        if (name.isEmpty())
            name = titles.value("x-jat").toString();
        // (AniDB writes an apostrophe so.)
        name.replace(QLatin1Char('`'), QChar(0x2019));
        known.insert(number, QVariantMap{{"title", name},
                                         {"image", e.value("image").toString()},
                                         {"overview", e.value("overview").toString(e.value("summary").toString())},
                                         {"airDate", air},
                                         {"absolute", e.value("absoluteEpisodeNumber").toInt()},
                                         {"tvSeason", e.value("seasonNumber").toInt()},
                                         {"inSeason", e.value("episodeNumber").toInt()},
                                         {"runtime", e.value("runtime").toInt(e.value("length").toInt())}});
        highest = std::max(highest, number);
    }
    const int count = std::min(5000, std::max(releasedCount(m), highest));
    const auto marks = keptMarks(m).marks;
    QVariantList out;
    for (int n = 1; n <= count; ++n) {
        auto row = known.value(n);
        if (row.value("title").toString().isEmpty())
            row.insert("title", QStringLiteral("Episode %1").arg(n));
        if (naming)
            row.insert("naming", true);
        if (const auto mark = marks.constFind(n); mark != marks.constEnd())
            row.insert(*mark, true);
        row.insert("number", n);
        row.insert("key", QString::number(n));
        out.append(row);
    }
    return out;
}
} // namespace

Task *Anime::episodes(int anilistId) {
    const auto work = [anilistId]() -> QVariant {
        if (AsKept::now())
            return episodeRows(mediaObject(anilistId), aniZip(anilistId));
        // Both at once.
        auto asked = QtConcurrent::run(&fanoutPool(), [anilistId, cancel = CancelScope::current()]() -> QJsonObject {
            CancelScope scope(cancel);
            try {
                return aniZip(anilistId);
            } catch (const Error &) {
                return {};
            }
        });
        const auto m = mediaObject(anilistId);
        // (With last time's names on the page they are not taken away.)
        if (!asked.isFinished() && !Database::cacheGet(QStringLiteral("anizip:%1").arg(anilistId), true))
            Task::report(episodeRows(m, {}, true));
        return episodeRows(m, asked.result());
    };
    return Task::run([work] { return keptFirst(work); },
                     [anilistId](const QVariant &rows) {
                         keepFillers(QStringLiteral("anime:anilist:%1").arg(anilistId), rows.toList());
                         const auto m = mediaObject(anilistId);
                         askMarks(m, Library::instance()->lastProgress(QStringLiteral("anime:anilist:%1").arg(anilistId)).value("unitKey").toInt(),
                                  [&] {
                                      const auto rows = episodeRows(m, aniZip(anilistId));
                                      keepFillers(QStringLiteral("anime:anilist:%1").arg(anilistId), rows);
                                      Task::amend(rows);
                                  });
                     });
}

QString Anime::stillOf(int anilistId, int episode) {
    if (anilistId <= 0 || episode <= 0)
        return {};
    return aniZip(anilistId).value("episodes").toObject().value(QString::number(episode)).toObject().value("image").toString();
}

Task *Anime::stills(const QVariantList &rows) {
    struct Wanted {
        QString id;
        int anilist;
        int episode;
    };
    QList<Wanted> wanted;
    for (const auto &value : rows) {
        const auto row = value.toMap();
        const Wanted w{row.value("id").toString(), row.value("anilistId").toInt(), row.value("episode").toInt()};
        if (!w.id.isEmpty() && w.anilist > 0 && w.episode > 0 && wanted.size() < 24)
            wanted.append(w);
    }
    return Task::run([wanted]() -> QVariant {
        const auto pictureIn = [](const QJsonObject &zip, int episode) {
            return zip.value("episodes").toObject().value(QString::number(episode)).toObject().value("image").toString();
        };
        QVariantMap out;
        QList<Wanted> rest;
        for (const auto &w : wanted) {
            const auto key = QStringLiteral("anizip:%1").arg(w.anilist);
            const auto fresh = Database::cacheGet(key);
            const auto kept = fresh ? fresh : Database::cacheGet(key, true);
            const auto picture = kept ? pictureIn(QJsonDocument::fromJson(*kept).object(), w.episode) : QString();
            // (An older answer may not have the newest episode yet.)
            if (fresh || !picture.isEmpty())
                out.insert(w.id, picture);
            else
                rest.append(w);
        }
        if (rest.isEmpty())
            return out;
        if (!out.isEmpty())
            Task::report(out);
        QList<std::function<QString()>> jobs;
        for (const auto &w : std::as_const(rest))
            jobs.append([w, pictureIn] { return pictureIn(aniZip(w.anilist), w.episode); });
        const auto found = parallel(jobs);
        for (qsizetype i = 0; i < rest.size(); ++i)
            out.insert(rest[i].id, found[i].ok() ? *found[i].value : QString());
        return out;
    });
}

Task *Anime::recommendations(int anilistId) {
    return Task::run([anilistId]() -> QVariant {
        QJsonObject data;
        try {
            data = graphql(QStringLiteral("query ($id: Int) { Media(id: $id, type: ANIME) { recommendations(sort: "
                                                 "[RATING_DESC, ID_DESC], page: 1, perPage: 20) { nodes { "
                                                 "mediaRecommendation { %1 } } } } }")
                                      .arg(QString::fromLatin1(kCardFields)),
                                  {{"id", anilistId}}, QStringLiteral("anilist:recs:%1").arg(anilistId), 86400);
        } catch (const Error &e) {
            // Only AniList has them; without it the page shows none.
            if (e.status() == 499)
                throw;
            return QVariantList();
        }
        QJsonArray media;
        for (const auto &n : data.value("Media").toObject().value("recommendations").toObject().value("nodes").toArray())
            if (const auto r = n.toObject().value("mediaRecommendation"); r.isObject())
                media.append(r);
        return cards(media);
    });
}

Task *Anime::schedule(qint64 start, qint64 end) {
    return Task::run([start, end]() -> QVariant {
        QVariantList out;
        // Episodes of one anime out at the same moment (a whole season at
        // once) are one entry: airingEpisode to airingEpisodeLast.
        QHash<QString, qsizetype> slot;
        const auto add = [&](const QJsonArray &rows) {
            for (const auto &row : rows) {
                const auto r = row.toObject();
                const auto m = r.value("media").toObject();
                if (m.isEmpty() || m.value("isAdult").toBool())
                    continue;
                const auto at = qint64(r.value("airingAt").toDouble());
                const auto episode = r.value("episode").toInt();
                const auto key = QString::number(m.value("id").toInt()) + QLatin1Char('@') + QString::number(at);
                if (const auto it = slot.constFind(key); it != slot.cend()) {
                    auto merged = out[*it].toMap();
                    merged.insert("airingEpisode", std::min(merged.value("airingEpisode").toInt(), episode));
                    merged.insert("airingEpisodeLast", std::max(merged.value("airingEpisodeLast").toInt(), episode));
                    out[*it] = merged;
                    continue;
                }
                auto c = card(m);
                c.insert("airingAt", at);
                c.insert("airingEpisode", episode);
                slot.insert(key, out.size());
                out.append(c);
            }
        };
        for (int page = 1; page <= 8; ++page) {
            QJsonObject data;
            try {
                data = graphql(QStringLiteral("query ($page: Int, $start: Int, $end: Int) { Page(page: $page, "
                                              "perPage: 50) { pageInfo { hasNextPage } airingSchedules(airingAt_greater: "
                                              "$start, airingAt_lesser: $end, sort: TIME) { id airingAt episode media "
                                              "{ %1 } } } }")
                                   .arg(QString::fromLatin1(kCardFields)),
                               {{"page", page}, {"start", double(start)}, {"end", double(end)}},
                               QStringLiteral("anilist:schedule:%1:%2:%3").arg(start).arg(end).arg(page), 3600);
            } catch (const Error &e) {
                if (page > 1 || e.status() == 499)
                    throw;
                // AniList is down: when Kitsu says airing shows come next
                // (episode numbers unknown).
                try {
                    add(anime::kitsu::airing(start, end));
                } catch (const Error &) {
                    throw e;
                }
                return out;
            }
            const auto p = data.value("Page").toObject();
            add(p.value("airingSchedules").toArray());
            if (!p.value("pageInfo").toObject().value("hasNextPage").toBool())
                break;
        }
        return out;
    });
}

Task *Anime::skipTimes(int anilistId, int episode, int duration) {
    return Task::run([anilistId, episode, duration]() -> QVariant {
        const auto m = mediaObject(anilistId);
        const int mal = m.value("idMal").toInt();
        if (!mal)
            return QVariantList();
        const int length = std::max(1, int(std::round(duration / 10.0)) * 10);
        const auto key = QStringLiteral("aniskip:%1:%2:%3").arg(mal).arg(episode).arg(length);
        QByteArray body;
        if (auto cached = Database::cacheGet(key))
            body = *cached;
        else {
            QUrl url(QStringLiteral("https://api.aniskip.com/v2/skip-times/%1/%2").arg(mal).arg(episode));
            QUrlQuery q;
            q.addQueryItem(QStringLiteral("episodeLength"), QString::number(length));
            for (const char *t : {"op", "ed", "mixed-op", "mixed-ed", "recap"})
                q.addQueryItem(QStringLiteral("types"), QString::fromLatin1(t));
            url.setQuery(q);
            const auto response = Http::get(url, {{"Accept", "application/json"}}, 8000);
            body = response.status == 404 ? QByteArray("{}") : response.body;
            Database::cachePut(key, body, 86400);
        }
        QVariantList out;
        const auto root = QJsonDocument::fromJson(body).object();
        if (!root.value("found").toBool())
            return out;
        for (const auto &r : root.value("results").toArray()) {
            const auto row = r.toObject();
            const auto interval = row.value("interval").toObject();
            out.append(QVariantMap{{"type", row.value("skipType").toString()},
                                   {"start", interval.value("startTime").toDouble()},
                                   {"end", interval.value("endTime").toDouble()}});
        }
        return out;
    });
}

Task *Anime::showSkipTimes(const QString &imdbId, int season, int episode) {
    return Task::run([imdbId, season, episode]() -> QVariant {
        QVariantList out;
        static const QRegularExpression valid(QStringLiteral("^tt\\d{7,9}$"));
        if (!valid.match(imdbId).hasMatch())
            return out;
        const bool film = season <= 0;
        const auto key = QStringLiteral("introdb:%1:%2:%3").arg(imdbId).arg(season).arg(episode);
        QByteArray body;
        if (auto cached = Database::cacheGet(key))
            body = *cached;
        else {
            QUrl url(QStringLiteral("https://api.introdb.app/segments"));
            QUrlQuery q;
            q.addQueryItem(QStringLiteral("imdb_id"), imdbId);
            if (film)
                q.addQueryItem(QStringLiteral("is_movie"), QStringLiteral("true"));
            else {
                q.addQueryItem(QStringLiteral("season"), QString::number(season));
                q.addQueryItem(QStringLiteral("episode"), QString::number(std::max(1, episode)));
            }
            url.setQuery(q);
            const auto response = Http::get(url, {{"Accept", "application/json"}}, 8000);
            if (response.status != 200 && response.status != 404)
                return out;
            body = response.status == 404 ? QByteArray("{}") : response.body;
            Database::cachePut(key, body, 86400);
        }
        const auto root = QJsonDocument::fromJson(body).object();
        // AniSkip's names, which the player already knows.
        for (const auto &[field, type] : {std::pair{"intro", "op"}, std::pair{"recap", "recap"}, std::pair{"outro", "ed"}}) {
            const auto row = root.value(QLatin1String(field)).toObject();
            const double start = row.value("start_sec").toDouble(-1), end = row.value("end_sec").toDouble(-1);
            if (start >= 0 && end > start)
                out.append(QVariantMap{{"type", QString::fromLatin1(type)}, {"start", start}, {"end", end}});
        }
        return out;
    });
}

// ---------------------------------------------------------------- extensions

namespace {

std::shared_ptr<ext::AnimeSource> requireSource(const QString &key) {
    auto source = anime::Registry::byKey(key);
    if (!source)
        throw Error(QObject::tr("That anime source is not installed."), 404);
    if (!source->enabled())
        throw Error(source->blocked().isEmpty() ? QObject::tr("That source is switched off.") : source->blocked());
    return source;
}

// Kept with the show: {anilistId, title}, {tmdbId, season, title}, {none, at}
// when it was looked for in vain, or {own} for the source's own list; `by`
// "you" when it was chosen, "link" as long as a tracker or its ids say so.
// With a wide picture of it (`banner`), for a source that has none, and for
// the reader's own videos what it is `about` ({cover, description, genres,
// year}): they have it from nowhere else.
QString matchKey(const QString &seriesId) { return QStringLiteral("show.match:") + seriesId; }

QVariantMap itemMap(const ext::AnimeSource &source, const ext::AnimeItem &item) {
    const auto id = Library::idFor(QStringLiteral("anime"), source.key(), item.url);
    auto cover = item.cover;
    if (cover.isEmpty() && source.key() == local::kVideosKey)
        cover = Database::pref(matchKey(id)).toMap().value("about").toMap().value("cover").toString();
    return {{"id", id},
            {"media", QStringLiteral("anime")},
            {"source", source.key()},
            {"sourceUrl", item.url},
            {"url", item.url},
            {"sourceLabel", source.label()},
            {"title", item.title},
            {"cover", cover},
            {"referer", source.imageReferer()},
            {"seasons", item.seasons},
            {"season", item.season},
            {"mediaKind", item.mediaKind},
            {"provider", item.provider},
            {"language", item.language},
            {"year", item.year},
            {"single", item.single}};
}

// An anime's episodes on a source, oldest first; kept half an hour so the
// next episode starts without asking again.
QJsonArray cachedEpisodes(ext::AnimeSource &source, const QString &url, const QString &title = {}) {
    const auto key = QStringLiteral("anime-episodes:") + url;
    if (auto hit = Database::cacheGet(key))
        return QJsonDocument::fromJson(*hit).array();
    const auto episodes = source.episodes(url, title);
    if (!episodes.isEmpty())
        Database::cachePut(key, QJsonDocument(episodes).toJson(QJsonDocument::Compact), 1800);
    return episodes;
}

QVariantList episodeUnits(const QJsonArray &episodes) {
    QVariantList out;
    for (const auto &value : episodes) {
        const auto e = value.toObject();
        const double number = e.value("number").toDouble(-1);
        const auto name = e.value("name").toString().trimmed();
        QVariantMap unit{{"key", e.value("url").toString()},
                         {"url", e.value("url").toString()},
                         {"number", number >= 0 ? QVariant(number) : QVariant(out.size() + 1)},
                         {"title", name.isEmpty() ? QStringLiteral("Episode %1").arg(out.size() + 1) : name},
                         {"filler", e.value("filler").toBool()},
                         {"overview", e.value("summary").toString()},
                         {"image", e.value("preview").toString()}};
        for (const auto *field : {"season", "episode", "language"})
            if (e.contains(QLatin1String(field)))
                unit.insert(QLatin1String(field), e.value(QLatin1String(field)).toVariant());
        if (const auto uploaded = qint64(e.value("uploaded").toDouble()); uploaded > 0)
            unit.insert("released", QDateTime::fromMSecsSinceEpoch(uploaded, QTimeZone::UTC).toString(Qt::ISODate));
        out.append(unit);
    }
    return out;
}

QString providerKey(int anilistId) { return QStringLiteral("anime.provider:%1").arg(anilistId); }

// ------------------------------------------- what a source's show is elsewhere

// How often one was chosen: what was looked up before that is not kept over it.
QMutex g_matching;
int g_chosen = 0;

int matchesChosen() {
    QMutexLocker locker(&g_matching);
    return g_chosen;
}

void keepMatch(const QString &seriesId, const QVariantMap &match, int chosen) {
    QMutexLocker locker(&g_matching);
    if (chosen == g_chosen && Database::pref(matchKey(seriesId)).toMap() != match)
        Database::setPref(matchKey(seriesId), match);
}

// Whether its episodes are to be known from elsewhere at all: as chosen for
// the show, else for all of them (Settings → Shows). A server knows its own.
bool wantsNames(const QString &seriesId, bool server) {
    const auto saved = Database::pref(matchKey(seriesId)).toMap();
    if (seriesId.startsWith(QStringLiteral("anime:%1:").arg(local::kVideosKey)))
        return !saved.value("own").toBool() && (OwnVideos::looksUp() || saved.contains("anilistId") || saved.contains("tmdbId") || saved.contains("seasons"));
    if (saved.value("by").toString() == QLatin1String("you"))
        return !saved.value("own").toBool();
    return !server && Database::pref(QStringLiteral("setting.sourceEpisodeNames")).toString() != QLatin1String("source");
}

int anilistOfMal(int malId) {
    if (malId <= 0)
        return 0;
    const auto data = graphql(QStringLiteral("query ($id: Int) { Media(idMal: $id, type: ANIME) { id } }"), {{"id", malId}},
                              QStringLiteral("anilist:idmal:%1").arg(malId), 30 * 86400);
    return data.value("Media").toObject().value("id").toInt();
}

// AniList's titles of that name.
QJsonArray titlesNamed(const QString &title) {
    const auto name = anime::plainShowTitle(title);
    const auto data = graphql(
        QStringLiteral("query ($q: String) { Page(perPage: 12) { media(search: $q, type: ANIME, sort: SEARCH_MATCH) { id idMal title { romaji english "
                       "native userPreferred } synonyms format status(version: 2) episodes seasonYear startDate { year } popularity "
                       "coverImage { large } nextAiringEpisode { episode } } } }"),
        {{"q", name}}, QStringLiteral("anilist:named2:") + titleKey(name), 7 * 86400);
    return data.value("Page").toObject().value("media").toArray();
}

// Which title it is: the one chosen, a tracker's, by its own ids, or by name.
QVariantMap matchFor(const QVariantMap &series, const QVariantList &units, bool byName) {
    const int chosen = matchesChosen();
    const auto seriesId = series.value("id").toString();
    const auto saved = Database::pref(matchKey(seriesId)).toMap();
    const bool linked = saved.value("by").toString() == QLatin1String("link");
    if (!linked && (saved.value("by").toString() == QLatin1String("you") || saved.value("anilistId").toInt() > 0 || saved.value("tmdbId").toInt() > 0))
        return saved;
    const auto known = [&](int id) {
        return linked && saved.value("anilistId").toInt() == id
            ? saved : QVariantMap{{"anilistId", id}, {"title", series.value("title")}, {"by", QStringLiteral("link")}};
    };
    const auto links = Database::pref(QStringLiteral("tracker.links")).toMap().value(seriesId).toMap();
    if (const int id = links.value("anilist").toMap().value("id").toInt(); id > 0)
        return known(id);
    const auto ids = series.value("externalIds").toMap();
    if (const int id = ids.value("anilist").toInt(); id > 0)
        return known(id);
    if (const int id = anilistOfMal(links.value("mal").toMap().value("id").toInt() ? links.value("mal").toMap().value("id").toInt() : ids.value("mal").toInt()); id > 0)
        return known(id);
    if (const int id = ids.value("tmdb").toInt(); id > 0 && !kTmdb.isEmpty())
        return {{"tmdbId", id}, {"season", series.value("season")}, {"title", series.value("title")}};
    if (!byName || (saved.value("none").toBool() && Database::now() - saved.value("at").toLongLong() < 3 * 86400))
        return {};
    const auto title = series.value("title").toString(), other = series.value("catalogTitle").toString();
    const QStringList names = other.isEmpty() || other == title ? QStringList{title} : QStringList{title, other};
    const bool file = series.value("source").toString() == local::kVideosKey;
    int last = std::max<int>(units.size() == 1 ? 1 : 0, anime::numbersOf(units).last);
    const int year = series.value("year").toInt();
    // (Of several seasons in one folder the first: the name is that one's.)
    if (const auto seasons = anime::seasonsOf(units); file && seasons.size() > 1) {
        const int first = *std::min_element(seasons.begin(), seasons.end());
        last = 0;
        for (const auto &value : units)
            if (const auto unit = value.toMap(); unit.value("season").toInt() == first)
                last = std::max(last, unit.value("episode").toInt());
    }
    QVariantMap found;
    for (const auto &name : names)
        if (const auto m = anime::sameShow(titlesNamed(name), names, last, year); !m.isEmpty()) {
            found = {{"anilistId", m.value("id").toInt()}, {"title", ::sc::title(m)}};
            break;
        }
    // Not an anime: a show of that name.
    if (found.isEmpty() && !kTmdb.isEmpty() && last > 1) {
        const auto wanted = anime::showTitle(title);
        const auto plain = catalogue::tmdb::titleWithoutSeason(anime::plainShowTitle(title));
        for (const auto &value : catalogue::tmdb::search(kTmdb, QStringLiteral("tv"), plain, 1).value("results").toList()) {
            const auto show = value.toMap();
            const int began = show.value("year").toInt();
            if ((year && began && began > year + 1) || (wanted.year && began && std::abs(began - wanted.year) > 1))
                continue;
            const auto same = [&](const char *key) { return anime::showTitle(show.value(QLatin1String(key)).toString()).loose == wanted.loose; };
            if (!same("title") && !same("originalTitle"))
                continue;
            found = {{"tmdbId", show.value("tmdbId")}, {"season", wanted.season}, {"title", show.value("title")},
                     {"banner", show.value("backdrop").toString().replace(QLatin1String("/w780/"), QLatin1String("/w1280/"))}};
            break;
        }
    }
    if (AsKept::now())
        return found;
    if (file && !found.isEmpty())
        found.insert("by", QStringLiteral("name"));
    keepMatch(seriesId, found.isEmpty() ? QVariantMap{{"none", true}, {"at", Database::now()}} : found, chosen);
    return found;
}

// The one after it, for a source that goes on counting in one list.
int sequelOf(const QJsonObject &m) {
    int other = 0;
    for (const auto &value : m.value("relations").toObject().value("edges").toArray()) {
        const auto edge = value.toObject(), node = edge.value("node").toObject();
        if (edge.value("relationType").toString() != QLatin1String("SEQUEL") || node.value("type").toString() != QLatin1String("ANIME"))
            continue;
        const auto format = node.value("format").toString();
        if (format == QLatin1String("TV"))
            return node.value("id").toInt();
        if (!other && (format == QLatin1String("ONA") || format == QLatin1String("TV_SHORT")))
            other = node.value("id").toInt();
    }
    return other;
}

// An anime's episodes, by the numbers the source gives them. `used`: the
// titles they are of.
QHash<QString, QVariantMap> knownOnAniList(int anilistId, const QVariantList &units, const QString &title, QList<int> *used) {
    QHash<QString, QVariantMap> known;
    const auto range = anime::numbersOf(units);
    const auto named = anime::showTitle(title);
    // Each season counted from 1, by the television's seasons.
    const auto seasons = anime::seasonsOf(units);
    const int lastSeason = seasons.isEmpty() ? 0 : *std::max_element(seasons.begin(), seasons.end());
    const bool several = seasons.size() > 1 || (lastSeason > 1 && named.season == 1);
    int id = anilistId, before = 0;
    for (int step = 0; id > 0 && step < 14; ++step) {
        QJsonObject m;
        QVariantList rows;
        try {
            m = mediaObject(id);
            rows = episodeRows(m, aniZip(id));
        } catch (const Error &) {
            if (!step)
                throw;
            break;
        }
        used->append(id);
        const int count = rows.size();
        const bool airing = m.value("status").toString() == QLatin1String("RELEASING");
        if (several) {
            int season = 0;
            for (const auto &value : std::as_const(rows)) {
                auto row = value.toMap();
                row.insert("anilistId", id);
                const int in = row.value("tvSeason").toInt(), n = row.value("inSeason").toInt();
                season = in > 0 ? in : step + 1;
                if (const auto spot = QStringLiteral("%1:%2").arg(season).arg(in > 0 && n > 0 ? n : row.value("number").toInt()); !known.contains(spot))
                    known.insert(spot, row);
            }
            if (airing || season > lastSeason)
                break;
            id = sequelOf(m);
            continue;
        }
        // Counted on from the seasons before it: this one's 13 is its first.
        const bool on = !step && count > 0 && range.first > count;
        const bool absolute = on && std::any_of(rows.cbegin(), rows.cend(), [&](const QVariant &row) { return row.toMap().value("absolute").toInt() == range.first; });
        for (const auto &value : std::as_const(rows)) {
            auto row = value.toMap();
            const int number = absolute ? row.value("absolute").toInt() : (on ? range.first - 1 : before) + row.value("number").toInt();
            row.insert("anilistId", id);
            if (number > 0)
                known.insert(QString::number(number), row);
        }
        before += count;
        if (on || airing || before >= range.last || named.season > 1 || named.part > 0)
            break;
        id = sequelOf(m);
    }
    return known;
}

// The seasons somebody said the title of: that one's episodes, whatever was
// taken for them.
void seasonsPicked(QHash<QString, QVariantMap> &known, const QVariantMap &picked, const QVariantList &units, QList<int> *used) {
    for (auto it = picked.cbegin(); it != picked.cend(); ++it) {
        const int id = it.value().toMap().value("anilistId").toInt(), season = it.key().toInt();
        if (id <= 0 || season <= 0)
            continue;
        const auto rows = episodeRows(mediaObject(id), aniZip(id));
        known.removeIf([from = it.key() + QLatin1Char(':')](const auto &row) { return row.key().startsWith(from); });
        // (Counted on from the season before.)
        int first = 0;
        for (const auto &value : units)
            if (const auto unit = value.toMap(); unit.value("season").toInt() == season && unit.value("episode").toInt() > 0)
                first = first ? std::min(first, unit.value("episode").toInt()) : unit.value("episode").toInt();
        const int before = first > rows.size() ? first - 1 : 0;
        for (const auto &value : rows) {
            auto row = value.toMap();
            row.insert("anilistId", id);
            known.insert(QStringLiteral("%1:%2").arg(season).arg(before + row.value("number").toInt()), row);
        }
        if (!used->contains(id))
            used->append(id);
    }
}

// Which title each season is, where that is not the one the show was found
// as: {"2": {anilistId, title, cover}}.
QVariantMap titlesOfSeasons(const QHash<QString, QVariantMap> &known, const QVariantList &units, int anilistId) {
    QHash<int, QHash<int, int>> counts;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        const int season = unit.value("season").toInt();
        const auto row = season > 0 ? known.constFind(QStringLiteral("%1:%2").arg(season).arg(unit.value("episode").toInt())) : known.cend();
        if (row != known.cend() && row->value("anilistId").toInt() > 0)
            ++counts[season][row->value("anilistId").toInt()];
    }
    QVariantMap out;
    for (auto it = counts.cbegin(); it != counts.cend(); ++it) {
        const auto most = std::max_element(it->cbegin(), it->cend());
        if (most.key() == anilistId)
            continue;
        const auto m = mediaObject(most.key());
        out.insert(QString::number(it.key()), QVariantMap{{"anilistId", most.key()}, {"title", ::sc::title(m)},
                                                          {"cover", m.value("coverImage").toObject().value("large").toString()}});
    }
    return out;
}

QHash<QString, QVariantMap> knownOnTmdb(int tmdbId, int season, const QVariantList &units, const QString &title) {
    QHash<QString, QVariantMap> known;
    const auto seasons = anime::seasonsOf(units);
    if (season <= 0)
        season = seasons.size() == 1 ? *seasons.begin() : anime::showTitle(title).season;
    const auto add = [&](int number, int before, bool several) {
        const auto episodes = catalogue::tmdb::season(kTmdb, tmdbId, number).value("episodes").toList();
        for (const auto &value : episodes) {
            const auto e = value.toMap();
            const int n = e.value("number").toInt();
            known.insert(several ? QStringLiteral("%1:%2").arg(number).arg(n) : QString::number(before + n),
                         {{"title", e.value("title")}, {"image", e.value("still")}, {"overview", e.value("overview")},
                          {"airDate", e.value("airDate")}, {"runtime", e.value("runtime")}, {"number", n}});
        }
        return int(episodes.size());
    };
    if (seasons.size() > 1) {
        for (const int number : seasons)
            if (seasons.size() <= 40)
                try {
                    add(number, 0, true);
                } catch (const Error &e) {
                    if (e.status() == 499)
                        throw;
                }
        return known;
    }
    int before = add(std::max(1, season), 0, false);
    // One list for all of them.
    if (season <= 1)
        for (int number = 2, last = anime::numbersOf(units).last; before < last && number < 40; ++number)
            try {
                before += add(number, before, false);
            } catch (const Error &e) {
                if (e.status() == 499)
                    throw;
                break;
            }
    return known;
}

// What the title picked for a video of the reader's own is about.
QVariantMap aboutOf(QVariantMap &match) {
    QVariantMap about;
    if (const int id = match.value("anilistId").toInt(); id > 0) {
        const auto m = mediaObject(id);
        const auto c = card(m);
        about = {{"cover", c.value("cover")}, {"genres", c.value("genres")}, {"year", c.value("year")},
                 {"description", plainDescription(m.value("description").toString())}};
    } else if (const int id = match.value("tmdbId").toInt(); id > 0) {
        const auto d = catalogue::tmdb::details(kTmdb, match.value("kind").toString() == QLatin1String("movie") ? QStringLiteral("movie") : QStringLiteral("tv"), id);
        about = {{"cover", d.value("cover")}, {"genres", d.value("genres")}, {"year", d.value("year")}, {"description", d.value("overview")}};
        if (!match.contains("banner"))
            match.insert("banner", d.value("backdrop").toString().replace(QLatin1String("/w780/"), QLatin1String("/w1280/")));
    }
    return about;
}

// Put where the folder has nothing itself.
void tellAbout(QVariantMap &series, const QVariantMap &about) {
    for (auto it = about.begin(); it != about.end(); ++it)
        if (const auto own = series.value(it.key()); own.toString().isEmpty() ? own.toList().isEmpty() : own.toString() == QLatin1String("0"))
            series.insert(it.key(), it.value());
}

// A source's page with what is known of its episodes, and of which titles
// they are (`used`). Asks for what is not kept (under AsKept nobody is
// asked). The page as it came when nothing is known.
QVariantMap knownPage(QVariantMap page, bool byName, QList<int> *used = nullptr) {
    const int chosen = matchesChosen();
    auto series = page.value("series").toMap();
    const auto units = page.value("episodes").toList();
    auto match = matchFor(series, units, byName);
    if (match.isEmpty() || match.value("own").toBool())
        return page;
    QList<int> titles;
    const auto title = series.value("title").toString();
    const int anilistId = match.value("anilistId").toInt();
    const bool file = series.value("source").toString() == local::kVideosKey;
    if (file && !match.contains("about")) {
        const auto about = aboutOf(match);
        match.insert("about", about);
        // (Saved already: its tile in the library gets the cover too.)
        if (!AsKept::now() && series.value("cover").toString().isEmpty()
            && !Database::scalar(QStringLiteral("SELECT 1 FROM series WHERE id = ?"), {series.value("id")}).isNull()) {
            Database::exec(QStringLiteral("UPDATE series SET cover = ?, description = ?, genres = ? WHERE id = ?"),
                           {about.value("cover").toString(), about.value("description").toString(),
                            about.value("genres").toStringList().join(QStringLiteral(", ")), series.value("id")});
            QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); });
        }
    }
    if (file)
        tellAbout(series, match.value("about").toMap());
    auto known = anilistId > 0 ? knownOnAniList(anilistId, units, title, &titles)
                     : match.value("kind").toString() == QLatin1String("movie") || match.value("tmdbId").toInt() <= 0
                         ? QHash<QString, QVariantMap>()
                         : knownOnTmdb(match.value("tmdbId").toInt(), match.value("season").toInt(), units, title);
    if (file) {
        // (As many as were here then: one more is looked up again.)
        match.insert("parts", int(anime::seasonsOf(units).size()));
        seasonsPicked(known, match.value("seasons").toMap(), units, &titles);
        if (const auto lost = anime::lostSeasons(units, known); lost.isEmpty())
            match.remove("lost");
        else
            match.insert("lost", lost);
        if (const auto each = titlesOfSeasons(known, units, anilistId); each.isEmpty())
            match.remove("titles");
        else
            match.insert("titles", each);
        if (const auto missing = anime::missingAmong(units, known); !missing.isEmpty())
            series.insert("missing", missing);
        else
            series.remove("missing");
    }
    if (used)
        *used = titles;
    if (anilistId > 0 && !match.contains("banner"))
        match.insert("banner", mediaObject(anilistId).value("bannerImage").toString());
    if (!AsKept::now())
        keepMatch(series.value("id").toString(), match, chosen);
    series.insert("match", match);
    if (anilistId > 0)
        tellOrder(series, mediaObject(anilistId));
    page.insert("series", series);
    page.insert("episodes", anime::dressed(units, known));
    return page;
}

} // namespace

Anime::Watched Anime::watchedIn(const QString &seriesId) {
    Watched out;
    QStringList last; // finished ones, the newest first
    for (const auto &row : Database::query(QStringLiteral("SELECT unit_key FROM progress WHERE series_id = ? AND completed = 1 ORDER BY updated_at DESC"), {seriesId}))
        last.append(row.toMap().value("unit_key").toString());
    out.episodes = int(last.size());
    const auto match = Database::pref(matchKey(seriesId)).toMap();
    out.match = match.value("anilistId").toInt();
    out.sure = out.match > 0 && !match.value("by").toString().isEmpty();
    const auto url = Database::scalar(QStringLiteral("SELECT source_url FROM series WHERE id = ?"), {seriesId}).toString();
    const auto kept = url.isEmpty() ? std::nullopt : Database::cacheGet(QStringLiteral("anime-page:") + url, true);
    if (!kept)
        return out;
    const auto units = QJsonDocument::fromJson(*kept).object().value("episodes").toArray().toVariantList();
    out.titles = anime::titlesWatched(units, QSet<QString>(last.cbegin(), last.cend()));
    QHash<QString, int> titleOf;
    for (const auto &value : units)
        if (const auto unit = value.toMap(); unit.value("anilistId").toInt() > 0)
            titleOf.insert(unit.value("key").toString(), unit.value("anilistId").toInt());
    for (const auto &key : std::as_const(last))
        if (const int id = titleOf.value(key); id > 0 && !out.latest.contains(id))
            out.latest.append(id);
    return out;
}

// An AniList anime's ids elsewhere, from ani.zip's mappings (cached as
// Anime::episodes caches them): {anilist, mal, kitsu, imdb, tmdb, tvdb,
// tvdbSeason, episodes}. Empty when ani.zip has none.
QJsonObject Anime::idsOf(int anilistId) {
    if (anilistId <= 0)
        return {};
    const auto zip = aniZip(anilistId);
    const auto m = zip.value("mappings").toObject();
    QJsonObject ids{{"anilist", anilistId}};
    const auto number = [&](const char *key) {
        const auto v = m.value(QLatin1String(key));
        return v.isString() ? v.toString().toInt() : v.toInt();
    };
    if (const int mal = number("mal_id"); mal > 0)
        ids.insert("mal", mal);
    if (const int kitsu = number("kitsu_id"); kitsu > 0)
        ids.insert("kitsu", kitsu);
    if (const int tvdb = number("thetvdb_id"); tvdb > 0)
        ids.insert("tvdb", tvdb);
    if (const auto imdb = m.value("imdb_id").toString(); imdb.startsWith(QLatin1String("tt")))
        ids.insert("imdb", imdb);
    if (const auto tmdb = m.value("themoviedb_id"); !tmdb.isNull() && !tmdb.isUndefined()) {
        // Some entries carry "123", some "tv/123".
        const auto text = tmdb.isString() ? tmdb.toString().section(QLatin1Char('/'), -1) : QString::number(tmdb.toInt());
        if (text.toInt() > 0)
            ids.insert("tmdb", text.toInt());
    }
    if (m.value("type").toString() == QLatin1String("MOVIE"))
        ids.insert("film", true);
    // The TV season this anime is on TVDB and TMDB (a later cour is often
    // season 2 there): from its first episode.
    const auto eps = zip.value("episodes").toObject();
    if (const auto first = eps.value(QStringLiteral("1")).toObject(); first.value("seasonNumber").toInt() > 0)
        ids.insert("tvdbSeason", first.value("seasonNumber").toInt());
    if (const int count = zip.value("episodeCount").toInt(); count > 0)
        ids.insert("episodes", count);
    for (const auto &picture : zip.value("images").toArray()) {
        const auto kind = picture.toObject().value("coverType").toString();
        if (kind == QLatin1String("Clearlogo"))
            ids.insert("logo", picture.toObject().value("url").toString());
        else if (kind == QLatin1String("Fanart"))
            ids.insert("fanart", picture.toObject().value("url").toString());
    }
    return ids;
}

QVariantList Anime::fetchUnits(const QString &url) {
    const auto wrapped = ext::unwrapUrl(url);
    return episodeUnits(requireSource(wrapped ? wrapped->key : QString())->episodes(url, {}));
}

QString Anime::imageReferer(const QString &source) const {
    const auto found = anime::Registry::byKey(source);
    return found ? found->imageReferer() : QString();
}

QVariantList Anime::sources() const {
    QVariantList out;
    for (const auto &source : anime::Registry::all())
        out.append(QVariantMap{{"key", source->key()},
                               {"label", source->label()},
                               {"enabled", source->enabled()},
                               {"disabledReason", source->blocked()},
                               {"nsfw", source->nsfw()},
                               {"language", source->config().language},
                               {"languageName", languageName(source->config().language)},
                               {"base", source->baseUrl()},
                               {"mediaTypes", source->mediaTypes()},
                               {"canBrowse", true},
                               {"browseLatest", true},
                               {"extension", !source->isServer()}});
    App::pinnedFirst(out);
    return out;
}

QString Anime::sourceLabel(const QString &key) const {
    const auto source = anime::Registry::byKey(key);
    return source ? source->label() : key;
}

Task *Anime::browse(const QString &key, const QString &listing, int page, const QString &query, const QVariantList &filters, bool refresh) {
    if (key == local::kVideosKey) {
        Library::instance()->followOwnFiles();
        OwnVideos::instance()->look();
    }
    return Task::run([key, listing, page, query, filters, refresh]() -> QVariant {
        auto source = requireSource(key);
        // Popular and latest pages change slowly; a search is asked afresh.
        // Files on this device are looked at as they are.
        const bool cached = listing != QLatin1String("search") && key != local::kVideosKey;
        const auto cacheKey = QStringLiteral("browse:%1:%2:%3").arg(key, listing).arg(page);
        if (cached)
            if (auto hit = cachedShelf(cacheKey, refresh))
                return *hit;
        const auto result = source->browse(listing, page, query, QJsonArray::fromVariantList(filters));
        QVariantList items;
        for (const auto &item : result.items)
            items.append(itemMap(*source, item));
        const QVariantMap out{{"items", items}, {"hasNextPage", result.hasNextPage}};
        if (cached && !items.isEmpty())
            Database::cachePut(cacheKey, QJsonDocument::fromVariant(out).toJson(QJsonDocument::Compact), 900);
        return out;
    });
}

Task *Anime::searchSources(const QString &query, const QStringList &keys) {
    return Task::run([q = query.simplified(), keys]() -> QVariant {
        if (q.isEmpty())
            return QVariantMap{{"anime", QVariantList()}, {"providers", QVariantList()}};
        const QSet<QString> only(keys.begin(), keys.end());
        QList<std::shared_ptr<ext::AnimeSource>> selected;
        const SourceFilter filter;
        for (const auto &source : anime::Registry::all())
            if (filter.allows(source->key(), source->config().language, source->nsfw()) && source->enabled() && (only.isEmpty() || only.contains(source->key())))
                selected.append(source);
        if (selected.isEmpty())
            throw Error(only.isEmpty() ? QObject::tr("No anime source is installed yet. Add one under Extensions.")
                                       : QObject::tr("None of the sources you chose is on. Choose others, or switch them on in Extensions."));
        QList<std::function<QList<QVariantMap>()>> jobs;
        for (const auto &source : selected)
            jobs.append([source, q] {
                QList<QVariantMap> items;
                for (const auto &item : source->browse(QStringLiteral("search"), 1, q, QJsonArray()).items)
                    items.append(itemMap(*source, item));
                return items;
            });
        // Exact title, then one that starts with the words, then one that
        // has them all, then the rest; each source's own order within.
        const auto wanted = normalizedTitle(q);
        const auto words = wanted.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        const auto tierOf = [&](const QString &title) {
            const auto t = normalizedTitle(title);
            if (t == wanted)
                return 0;
            if (t.startsWith(wanted))
                return 1;
            return std::all_of(words.begin(), words.end(), [&](const QString &w) { return t.contains(w); }) ? 2 : 3;
        };
        struct Ranked {
            int tier;
            int order;
            QVariantMap item;
        };
        QList<Ranked> ranked;
        QList<QVariantMap> providerAt(selected.size());
        bool anyOk = false;
        const auto snapshot = [&] {
            auto order = ranked;
            std::stable_sort(order.begin(), order.end(), [](const Ranked &a, const Ranked &b) {
                return a.tier != b.tier ? a.tier < b.tier : a.order < b.order;
            });
            QVariantList items;
            for (const auto &r : order)
                items.append(r.item);
            QVariantList providers;
            int pending = 0;
            for (int i = 0; i < selected.size(); ++i) {
                if (providerAt[i].isEmpty()) {
                    ++pending;
                    providers.append(QVariantMap{{"source", selected[i]->key()}, {"label", selected[i]->label()}, {"pending", true}});
                } else {
                    providers.append(providerAt[i]);
                }
            }
            return QVariantMap{{"anime", items}, {"providers", providers}, {"pending", pending}};
        };
        QElapsedTimer sinceReport;
        sinceReport.start();
        int answered = 0;
        parallelEach<QList<QVariantMap>>(jobs, 20000, [&](int i, const Outcome<QList<QVariantMap>> &r) {
            ++answered;
            providerAt[i] = QVariantMap{{"source", selected[i]->key()},
                                        {"label", selected[i]->label()},
                                        {"ok", r.ok()},
                                        {"count", r.ok() ? r.value->size() : 0},
                                        {"error", r.error},
                                        {"verifyUrl", r.verifyUrl}};
            if (r.ok()) {
                anyOk = true;
                int order = 0;
                for (const auto &item : *r.value)
                    ranked.append({tierOf(item.value(QStringLiteral("title")).toString()), order++, item});
            }
            if (answered < selected.size() && r.ok() && !r.value->isEmpty() && (answered == 1 || sinceReport.elapsed() > 250)) {
                Task::report(snapshot());
                sinceReport.restart();
            }
        });
        if (!anyOk && selected.size() == 1 && !providerAt[0].value(QStringLiteral("error")).toString().isEmpty())
            throw Error(providerAt[0].value(QStringLiteral("error")).toString(), 0, providerAt[0].value(QStringLiteral("verifyUrl")).toString());
        if (!anyOk)
            throw Error(QObject::tr("Anime sources are unavailable right now. Check your connection and try again."));
        return snapshot();
    });
}

Task *Anime::filters(const QString &key) {
    return Task::run([key]() -> QVariant { return requireSource(key)->filters().toVariantList(); });
}

Task *Anime::sourceRelated(const QString &url, const QVariantMap &summary) {
    return Task::run([url, summary]() -> QVariant {
        const auto wrapped = ext::unwrapUrl(url);
        auto source = requireSource(wrapped ? wrapped->key : QString());
        QVariantList items;
        // Related entries have no individual age certification.
        if (profiles::maturity() == profiles::Kids ||
            (source->nsfw() && (profiles::maturity() != profiles::All ||
                               !Database::pref(QStringLiteral("setting.showNsfwSources"), false).toBool())))
            return items;
        for (const auto &item : source->related(url, summary.value("title").toString(), summary.value("seasons").toBool()))
            items.append(itemMap(*source, item));
        return items;
    });
}

Task *Anime::sourceAnime(const QString &url, const QVariantMap &summary) {
    // The page as the source has it, for what comes after it is shown.
    struct Kept {
        QVariantMap page;
        QString key;
        bool wanted = false;
        bool byName = false;
        bool naming = false;
    };
    auto own = std::make_shared<Kept>();
    return Task::run([url, summary, own]() -> QVariant {
        const auto wrapped = ext::unwrapUrl(url);
        auto source = requireSource(wrapped ? wrapped->key : QString());
        const bool seasons = summary.value("seasons").toBool();
        const auto title = summary.value("title").toString();
        // As it was last time, while the source is asked again.
        const auto pageKey = own->key = QStringLiteral("anime-page:%1%2").arg(url, seasons ? QStringLiteral(":seasons") : QString());
        const auto seriesId = Library::idFor(QStringLiteral("anime"), source->key(), url);
        // (Files on this device only where they are named as shows are.)
        own->wanted = wantsNames(seriesId, source->isServer());
        own->byName = own->wanted && !source->nsfw() && (source->key() != local::kVideosKey || OwnVideos::mayAsk(url));
        // (For a show not looked up yet, while the source answers.)
        QFuture<void> ahead;
        if (own->byName && !seasons && Database::pref(matchKey(seriesId)).toMap().isEmpty())
            ahead = QtConcurrent::run(&fanoutPool(), [title, cancel = CancelScope::current()] {
                CancelScope scope(cancel);
                try {
                    if (const auto m = anime::sameShow(titlesNamed(title), {title}); !m.isEmpty()) {
                        const int id = m.value("id").toInt();
                        parallel(QList<std::function<QVariant()>>{[id]() -> QVariant { return mediaObject(id).value("id").toVariant(); },
                                                                  [id]() -> QVariant { return aniZip(id).size(); }});
                    }
                } catch (const Error &) {
                }
            });
        if (const auto before = Database::cacheGet(pageKey, true)) {
            auto page = QJsonDocument::fromJson(*before).toVariant().toMap();
            auto series = page.value("series").toMap();
            static const QSet<QString> itsOwn{"title", "cover", "description", "genres", "status", "extra"};
            for (auto it = summary.begin(); it != summary.end(); ++it)
                if (!itsOwn.contains(it.key()) || !series.contains(it.key()))
                    series.insert(it.key(), it.value());
            page.insert("series", series);
            Task::report(page);
        }
        // Details and episodes (or seasons) at once.
        QList<std::function<QVariant()>> jobs{
            [source, url, title, seasons]() -> QVariant { return source->details(url, title, seasons).toVariantMap(); },
            [source, url, title, seasons]() -> QVariant {
                if (!seasons) {
                    // Kept for the player, which looks episodes up again.
                    const auto episodes = source->episodes(url, title);
                    if (!episodes.isEmpty())
                        Database::cachePut(QStringLiteral("anime-episodes:") + url,
                                           QJsonDocument(episodes).toJson(QJsonDocument::Compact), 1800);
                    return episodeUnits(episodes);
                }
                QVariantList list;
                for (const auto &item : source->seasons(url, title))
                    list.append(itemMap(*source, item));
                return list;
            }};
        const auto results = parallel(jobs);
        if (!results[1].ok())
            throw Error(results[1].error, results[1].status);
        auto details = results[0].ok() ? results[0].value->toMap() : QVariantMap();
        // The source may only now say the anime has seasons.
        const bool split = seasons || details.value("fetchType").toString() == QLatin1String("seasons");
        QVariantList units = seasons ? QVariantList() : results[1].value->toList();
        QVariantList seasonList = seasons ? results[1].value->toList() : QVariantList();
        if (split && !seasons)
            for (const auto &item : source->seasons(url, title))
                seasonList.append(itemMap(*source, item));

        QVariantMap series = summary;
        series.insert("id", Library::idFor(QStringLiteral("anime"), source->key(), url));
        series.insert("media", QStringLiteral("anime"));
        series.insert("source", source->key());
        series.insert("sourceLabel", source->label());
        series.insert("sourceUrl", url);
        for (const char *key : {"title", "cover", "description"})
            if (const auto value = details.value(QLatin1String(key)).toString(); !value.isEmpty())
                series.insert(QLatin1String(key), value);
        if (const auto genres = details.value("genres").toStringList(); !genres.isEmpty())
            series.insert("genres", genres);
        if (const auto status = ext::ExtensionSource::statusName(details.value("status").toInt()); !status.isEmpty())
            series.insert("status", status);
        auto extra = series.value("extra").toMap();
        // Some extensions call everything a film in a search, and a show had
        // no episodes to choose from: its own page knows, and more than one
        // episode is none.
        if (units.size() > 1 && !details.value("single").toBool() && (summary.value("single").toBool() || extra.value("single").toBool())) {
            details.insert("single", false);
            if (details.value("mediaKind", summary.value("mediaKind")).toString() == QLatin1String("movie"))
                details.insert("mediaKind", QStringLiteral("series"));
        }
        extra.insert("background", details.value("background"));
        extra.insert("author", details.value("author"));
        extra.insert("seasons", split);
        for (const auto *field : {"mediaKind", "provider", "language", "year", "single", "externalIds", "season", "catalogTitle"}) {
            const auto value = details.value(QLatin1String(field), summary.value(QLatin1String(field)));
            if (value.isValid()) {
                extra.insert(QLatin1String(field), value);
                series.insert(QLatin1String(field), value);
            }
        }
        series.insert("extra", extra);
        // (As it was found once: it stays without a connection.)
        if (source->key() == local::kVideosKey)
            tellAbout(series, Database::pref(matchKey(seriesId)).toMap().value("about").toMap());
        own->page = {{"series", series}, {"episodes", units}, {"seasons", seasonList}};
        auto page = own->page;
        if (!units.isEmpty() && own->wanted) {
            // What is kept of it, at once; the first time it is given a
            // moment, as names that are quick to come do with the list.
            QElapsedTimer since;
            for (since.start(); ahead.isValid() && !ahead.isFinished() && since.elapsed() < 200;)
                QThread::msleep(8);
            try {
                AsKept kept;
                page = knownPage(own->page, own->byName);
            } catch (const Error &) {
                // Its names are on their way: those of the source say no
                // more than the number.
                own->naming = own->byName;
            }
        }
        if (own->naming) {
            auto rows = units;
            for (auto &value : rows) {
                auto row = value.toMap();
                if (anime::plainEpisodeName(row.value("title").toString()))
                    row.insert("naming", true);
                value = row;
            }
            page.insert("episodes", rows);
        } else if (!units.isEmpty() || !seasonList.isEmpty())
            Database::cachePut(pageKey, QJsonDocument::fromVariant(page).toJson(QJsonDocument::Compact), 14 * 86400);
        return page;
    }, [own](const QVariant &shown) {
        if (own->page.value("episodes").toList().isEmpty() || !own->wanted)
            return;
        auto page = shown.toMap();
        const auto put = [&](const QVariantMap &now) {
            if (now == page)
                return;
            page = now;
            Task::amend(page);
        };
        const auto keep = [&] {
            Database::cachePut(own->key, QJsonDocument::fromVariant(page).toJson(QJsonDocument::Compact), 14 * 86400);
            keepFillers(page.value("series").toMap().value("id").toString(), page.value("episodes").toList());
        };
        QList<int> titles;
        auto asked = QtConcurrent::run(&fanoutPool(), [own, cancel = CancelScope::current()]() -> std::optional<std::pair<QVariantMap, QList<int>>> {
            CancelScope scope(cancel);
            try {
                QList<int> titles;
                const auto page = knownPage(own->page, own->byName, &titles);
                return std::pair(page, titles);
            } catch (const Error &) {
                return {};
            }
        });
        // Names that take long are not waited for: the source's own list
        // stands until they come.
        QElapsedTimer since;
        for (since.start(); own->naming && !asked.isFinished() && since.elapsed() < 3000;)
            QThread::msleep(10);
        if (own->naming && !asked.isFinished())
            put(own->page);
        const auto answer = asked.result();
        if (CancelScope::cancelled())
            return;
        put(answer ? answer->first : own->naming ? own->page : page);
        keep();
        if (!answer)
            return;
        // Then which are fillers, from where it is being watched.
        const auto last = Library::instance()->lastProgress(page.value("series").toMap().value("id").toString()).value("unitKey").toString();
        for (const int id : answer->second) {
            int at = 0;
            for (const auto &value : page.value("episodes").toList())
                if (const auto unit = value.toMap(); unit.value("key").toString() == last && unit.value("anilistId").toInt() == id)
                    at = unit.value("entryNumber").toInt();
            askMarks(mediaObject(id), at, [&] { put(knownPage(own->page, own->byName)); });
        }
        if (!CancelScope::cancelled())
            keep();
    });
}

Task *Anime::watchedOf(const QVariantList &anilistIds) {
    return Task::run([anilistIds]() -> QVariant {
        QSet<int> wanted;
        for (const auto &id : anilistIds)
            if (id.toInt() > 0)
                wanted.insert(id.toInt());
        // Which of the library's series is which title: AniList's own, those
        // a source has, and what a tracker or an import says.
        QHash<QString, int> titleOf;
        const auto tie = [&](const QString &seriesId, int id) {
            if (id > 0 && !titleOf.contains(seriesId))
                titleOf.insert(seriesId, wanted.contains(id) ? id : 0);
        };
        const auto links = Database::pref(QStringLiteral("tracker.links")).toMap();
        for (auto it = links.cbegin(); it != links.cend(); ++it)
            tie(it.key(), it.value().toMap().value("anilist").toMap().value("id").toInt());
        const auto matches = Database::prefs(matchKey({}));
        for (auto it = matches.cbegin(); it != matches.cend(); ++it)
            tie(it.key(), it.value().toMap().value("anilistId").toInt());
        QVariantMap out;
        for (const auto &value : Database::query(QStringLiteral(R"(
                SELECT s.id, s.source, s.source_url AS sourceUrl, s.title, s.cover, l.category, l.series_id IS NOT NULL AS saved,
                       CASE WHEN json_valid(s.extra) THEN COALESCE(json_extract(s.extra, '$.anilist'), json_extract(s.extra, '$.externalIds.anilist'), 0) ELSE 0 END AS known,
                       (SELECT MAX(p.updated_at) FROM progress p WHERE p.series_id = s.id) AS at
                FROM series s LEFT JOIN library l ON l.series_id = s.id WHERE s.media = 'anime'
             )"))) {
            auto row = value.toMap();
            const auto seriesId = row.value("id").toString();
            if (seriesId.startsWith(QLatin1String("anime:anilist:")))
                titleOf.insert(seriesId, seriesId.section(QLatin1Char(':'), 2).toInt());
            tie(seriesId, row.take("known").toInt());
            const int id = titleOf.value(seriesId);
            if (!wanted.contains(id))
                continue;
            const auto key = QString::number(id);
            const auto other = out.value(key).toMap();
            const bool saved = row.value("saved").toBool();
            const auto at = row.value("at").toLongLong();
            if (!saved && at <= 0)
                continue;
            // Of two copies, the one in the library that was watched last.
            const auto rank = [](bool kept, qint64 when) { return std::pair(kept, when); };
            if (!other.isEmpty() && rank(other.value("saved").toBool(), other.value("at").toLongLong()) >= rank(saved, at))
                row = other;
            const int done = std::max(other.value("done").toInt(), at > 0 ? tracking::progressOf(seriesId) : 0);
            row.insert("done", done);
            if (other.value("category").toString() == QLatin1String("completed"))
                row.insert("category", other.value("category"));
            row.insert("at", std::max(at, other.value("at").toLongLong()));
            out.insert(key, row);
        }
        return out;
    });
}

QVariantMap Anime::lookUp(const QVariantMap &series, const QVariantList &units, bool again, bool kept) {
    const auto key = matchKey(series.value("id").toString());
    QVariantMap page{{"series", series}, {"episodes", units}};
    if (kept) {
        try {
            AsKept nobody;
            page = knownPage(page, false);
        } catch (const Error &) {
        }
    } else {
        if (again && Database::pref(key).toMap().value("none").toBool()) {
            QMutexLocker locker(&g_matching);
            Database::setPref(key, QVariant());
        }
        page = knownPage(page, true);
    }
    auto match = Database::pref(key).toMap();
    // Nothing sure: what AniList has by that name, to choose from.
    if (!kept && match.value("none").toBool() && !match.contains("maybe")) {
        const int chosen = matchesChosen();
        QVariantList maybe;
        for (const auto &value : titlesNamed(series.value("title").toString())) {
            const auto m = value.toObject();
            if (m.value("format").toString() == QLatin1String("MUSIC") || maybe.size() >= 6)
                continue;
            maybe.append(QVariantMap{{"anilistId", m.value("id").toInt()}, {"title", ::sc::title(m)}, {"format", m.value("format").toString()},
                                     {"year", m.value("seasonYear").toInt(m.value("startDate").toObject().value("year").toInt())},
                                     {"episodes", m.value("episodes").toInt()},
                                     {"cover", m.value("coverImage").toObject().value("large").toString()}});
        }
        match.insert("maybe", maybe);
        keepMatch(series.value("id").toString(), match, chosen);
    }
    return {{"match", match}, {"missing", page.value("series").toMap().value("missing")}};
}

void Anime::setSeasonMatch(const QString &seriesId, int season, const QVariantMap &match) {
    QMutexLocker locker(&g_matching);
    ++g_chosen;
    auto saved = Database::pref(matchKey(seriesId)).toMap();
    auto seasons = saved.value("seasons").toMap();
    if (match.isEmpty())
        seasons.remove(QString::number(season));
    else
        seasons.insert(QString::number(season), match);
    if (seasons.isEmpty())
        saved.remove("seasons");
    else
        saved.insert("seasons", seasons);
    if (!saved.contains("anilistId") && !saved.contains("tmdbId")) {
        saved.remove("none");
        saved.remove("maybe");
        if (!seasons.isEmpty())
            saved.insert("by", QStringLiteral("you"));
    }
    Database::setPref(matchKey(seriesId), saved.isEmpty() ? QVariant() : QVariant(saved));
}

QVariantMap Anime::matchOf(const QString &seriesId) const { return Database::pref(matchKey(seriesId)).toMap(); }

int Anime::episodeAfter(const QString &seriesId, int number) const {
    int next = number + 1;
    if (!Database::pref(QStringLiteral("setting.skipFiller")).toBool()
        && !Library::instance()->seriesSettings(seriesId).value(QStringLiteral("noFiller")).toBool())
        return next;
    const auto kept = Database::cacheGet(fillersKey(seriesId), true);
    if (!kept)
        return next;
    const auto known = QJsonDocument::fromJson(*kept).object();
    const auto fillers = known.value(QLatin1String("fillers")).toArray();
    while (fillers.contains(next))
        ++next;
    return next <= known.value(QLatin1String("last")).toInt() ? next : number + 1;
}

void Anime::setMatch(const QString &seriesId, const QVariantMap &match) { chooseMatch(seriesId, match); }

void Anime::chooseMatch(const QString &seriesId, const QVariantMap &match) {
    auto chosen = match;
    if (!chosen.isEmpty())
        chosen.insert("by", QStringLiteral("you"));
    {
        QMutexLocker locker(&g_matching);
        ++g_chosen;
        // (What an own video had from the title before goes with it.)
        if (const auto cover = Database::pref(matchKey(seriesId)).toMap().value("about").toMap().value("cover").toString(); !cover.isEmpty())
            Database::exec(QStringLiteral("UPDATE series SET cover = '', description = '', genres = '' WHERE id = ? AND cover = ?"), {seriesId, cover});
        Database::setPref(matchKey(seriesId), chosen.isEmpty() ? QVariant() : QVariant(chosen));
    }
    Trackers::corrected(seriesId, chosen.value("anilistId").toInt(), chosen.value("title").toString());
}

Task *Anime::watchFrom(const QVariantMap &media, const QStringList &only) {
    return Task::run([media, only]() -> QVariant {
        const auto language = Database::pref("setting.englishOnlySources").toBool() ? QString() : Database::pref(QStringLiteral("setting.sourceLanguages")).toString();
        QList<std::shared_ptr<ext::AnimeSource>> sources;
        QStringList keys;
        const SourceFilter filter;
        for (const auto &source : anime::Registry::all())
            if (filter.allows(source->key(), source->config().language, source->nsfw()) && source->enabled() && (only.isEmpty() ? language.isEmpty() || source->config().language == QLatin1String("*") ||
                                                           baseLanguage(source->config().language) == language
                                                     : only.contains(source->key()))) {
                sources.append(source);
                keys.append(source->key());
            }
        if (sources.isEmpty())
            return QVariantMap{{"matches", QVariantList()}, {"contentLanguage", contentLanguage()}};
        // What it is: an anime (AniList), or a TV show or film from the TV
        // catalogue ("series", "movie"), with the season looked for.
        const auto kind = media.value("kind").toString().isEmpty() ? QStringLiteral("anime") : media.value("kind").toString();
        const int season = media.value("season").toInt();
        const auto id = media.value("anilistId").toInt();
        // Its ids elsewhere: sources that know them (add-ons, Jellyfin) find
        // it straight from them, before any search by name.
        auto ids = QJsonObject::fromVariantMap(media.value("externalIds").toMap());
        const auto mapped = idsOf(id);
        for (auto it = mapped.begin(); it != mapped.end(); ++it)
            if (!ids.contains(it.key()))
                ids.insert(it.key(), it.value());
        ids.insert("title", media.value("title").toString());
        const int tmdb = ids.value("tmdb").toInt();
        const auto sourcesHash = QCryptographicHash::hash(keys.join(QLatin1Char(',')).toUtf8(), QCryptographicHash::Md5).toHex().left(12);
        const auto cacheKey = QStringLiteral("resolve:anime:v4:%1:%2:%3:%4:%5:%6:%7")
                                  .arg(QString::fromLatin1(sourcesHash), language, contentLanguage(), kind)
                                  .arg(id)
                                  .arg(tmdb)
                                  .arg(season);
        const bool cacheable = id || tmdb;
        if (cacheable)
            if (auto cached = Database::cacheGet(cacheKey))
                return QJsonDocument::fromJson(*cached).toVariant();
        auto names = media.value("titles").toStringList();
        names.prepend(media.value("title").toString());
        names.append(media.value("romaji").toString());
        QSet<QString> byId;
        const auto snapshot = [lang = contentLanguage(), &byId](QVariantList matches) {
            for (auto &match : matches) {
                auto map = match.toMap();
                if (const auto source = anime::Registry::byKey(map.value("source").toString()))
                    map.insert(QStringLiteral("referer"), source->imageReferer());
                map.insert(QStringLiteral("byId"), byId.contains(map.value("source").toString()));
                match = map;
            }
            // Found by id first: exact, never the wrong season or film.
            std::stable_sort(matches.begin(), matches.end(), [](const QVariant &a, const QVariant &b) {
                return a.toMap().value("byId").toBool() > b.toMap().value("byId").toBool();
            });
            return QVariantMap{{"matches", matches}, {"contentLanguage", lang}};
        };
        const auto known = [&](const std::shared_ptr<ext::AnimeSource> &source) -> QString {
            try {
                const auto url = source->byIds(ids, kind, season);
                if (!url.isEmpty())
                    byId.insert(source->key());
                return url;
            } catch (const Error &e) {
                qWarning().noquote() << source->label() + QLatin1Char(':') << e.message();
                return {};
            }
        };
        const QStringList kinds = kind == QLatin1String("movie")    ? QStringList{"movie", "anime"}
                                  : kind == QLatin1String("series") ? QStringList{"series", "tv", "anime"}
                                                                    : QStringList{"anime"};
        const auto kindOf = [](const std::shared_ptr<ext::AnimeSource> &source, const QString &url, const QString &title) -> QString {
            try {
                const auto page = source->details(url, title, false);
                const auto said = page.value("mediaKind").toString();
                return !said.isEmpty() || !page.contains("single") ? said : page.value("single").toBool() ? QStringLiteral("movie") : QStringLiteral("series");
            } catch (const Error &) {
                return {};
            }
        };
        int wantedSeason = kind == QLatin1String("movie") ? 0 : std::max(1, season);
        if (kind == QLatin1String("anime"))
            for (const auto &name : std::as_const(names))
                wantedSeason = std::max(wantedSeason, anime::showTitle(name).season);
        const auto alike = [names, wantedSeason, year = media.value("year").toInt()](const QString &listing) {
            return anime::listedAs(listing, names, wantedSeason, year);
        };
        const auto matches = resolveAcross<std::shared_ptr<ext::AnimeSource>>(
            sources, names, {}, known, [&](const QVariantList &partial) { Task::report(snapshot(partial)); }, kinds, kindOf, alike);
        const auto result = snapshot(matches);
        if (cacheable && !matches.isEmpty())
            Database::cachePut(cacheKey, QJsonDocument::fromVariant(result).toJson(QJsonDocument::Compact), 86400);
        return result;
    });
}

QVariantMap Anime::downloadsFrom(const QString &source, int anilistId) {
    if (anilistId > 0) {
        const auto chosen = Database::pref(providerKey(anilistId)).toMap();
        const auto key = chosen.value("source").toString();
        return !key.isEmpty() && anime::Registry::byKey(key) ? QVariantMap{{"source", key}, {"animeUrl", chosen.value("url")}} : QVariantMap();
    }
    return !source.isEmpty() && source != local::kVideosKey && anime::Registry::byKey(source) ? QVariantMap{{"source", source}} : QVariantMap();
}

QVariantMap Anime::provider(int anilistId) const {
    auto chosen = Database::pref(providerKey(anilistId)).toMap();
    // A source since uninstalled: asked again.
    if (chosen.value("builtIn").toBool() || anime::Registry::byKey(chosen.value("source").toString()))
        return chosen;
    return {};
}

void Anime::setProvider(int anilistId, const QVariantMap &match) {
    if (match.value("source").toString().isEmpty()) {
        Database::setPref(providerKey(anilistId), QVariantMap{{"builtIn", true}});
        return;
    }
    QVariantMap kept;
    for (const auto *key : {"source", "url", "title", "sourceLabel", "dub"})
        if (const auto value = match.value(QLatin1String(key)); value.isValid())
            kept.insert(QLatin1String(key), value);
    Database::setPref(providerKey(anilistId), kept);
}

void Anime::playerEvent(const QString &source, const QString &episodeUrl, const QString &action, double seconds, double duration) {
    if (!source.startsWith(QLatin1String("aniyomi:server-")))
        return;
    runInBackground([=] { addons::playerEvent(source, episodeUrl, action, seconds, duration); });
}

void Anime::playbackTold(const QString &source, const QString &error) const {
    if (!source.isEmpty() && source != QLatin1String("aniyomi:local"))
        ext::Manager::recordSourceResult(source, error, QStringLiteral("played"));
}

int Anime::audioFit(const QString &text, const QString &audio, const QString &from) const { return anime::audioFit(text, audio, from); }

namespace {

// One source's page of the show with `audio` in episode `number`, by what it
// says itself: the listing's name ("Show (Hindi Dub)"), the episode, or its
// servers and videos. Blocking; empty when it has none.
QVariantMap dubOn(const std::shared_ptr<ext::AnimeSource> &source, const QVariantMap &media, const QStringList &names, const QString &audio,
                  double number) {
    const auto from = baseLanguage(source->config().language);
    const auto answer = [&](const QString &url, const QString &title) {
        return QVariantMap{{"source", source->key()}, {"sourceLabel", source->label()}, {"url", url}, {"title", title}, {"dub", audio}};
    };
    struct Page {
        QString url, title;
    };
    QList<Page> sure, maybe;
    const auto now = media.value("now").toMap();
    const bool here = now.value("source").toString() == source->key();
    if (here && !now.value("url").toString().isEmpty())
        maybe.append({now.value("url").toString(), now.value("title").toString()});
    const auto kind = media.value("kind").toString().isEmpty() ? QStringLiteral("anime") : media.value("kind").toString();
    const int season = media.value("season").toInt();
    auto ids = QJsonObject::fromVariantMap(media.value("externalIds").toMap());
    const auto mapped = Anime::idsOf(media.value("anilistId").toInt());
    for (auto it = mapped.begin(); it != mapped.end(); ++it)
        if (!ids.contains(it.key()))
            ids.insert(it.key(), it.value());
    ids.insert("title", names.value(0));
    if (!here)
        if (const auto url = source->byIds(ids, kind, season); !url.isEmpty())
            maybe.append({url, names.value(0)});
    if (maybe.isEmpty() || here) {
        QSet<QString> wanted;
        int wantedSeason = kind == QLatin1String("movie") ? 0 : std::max(1, season);
        for (const auto &name : names) {
            wanted.insert(normalizedTitle(name));
            if (kind == QLatin1String("anime"))
                wantedSeason = std::max(wantedSeason, anime::showTitle(name).season);
        }
        for (const auto &name : names.mid(0, 2)) {
            bool any = false;
            for (const auto &item : source->search(name)) {
                if (item.seasons || !(wanted.contains(normalizedTitle(item.title)) || wanted.contains(normalizedTitle(anime::plainShowTitle(item.title)))
                                      || anime::listedAs(item.title, names, wantedSeason, media.value("year").toInt())))
                    continue;
                any = true;
                const int fit = anime::audioFit(item.title + QLatin1Char(' ') + item.language, audio, from);
                if (fit > 0)
                    sure.append({item.url, item.title});
                else if (fit == 0 && item.url != now.value("url").toString())
                    maybe.append({item.url, item.title});
            }
            if (any)
                break;
        }
    }
    for (const auto &page : sure.mid(0, 2))
        if (!anime::episodeNumbered(cachedEpisodes(*source, page.url), number, audio).isEmpty())
            return answer(page.url, page.title);
    const auto kindWanted = audio == QLatin1String("ja") ? QLatin1String("Subbed") : QLatin1String("Dubbed");
    for (const auto &page : maybe.mid(0, 2)) {
        const auto episodes = cachedEpisodes(*source, page.url);
        const auto url = anime::episodeNumbered(episodes, number, audio);
        if (url.isEmpty())
            continue;
        const auto usual = from.isEmpty() || from == QLatin1String("*") || from == QLatin1String("all") || from == QLatin1String("multi") ? QStringLiteral("en") : from;
        if (audio == QLatin1String("ja") || audio == usual)
            for (const auto &e : episodes)
                if (e.toObject().value("url").toString() == url && e.toObject().value("language").toString() == kindWanted)
                    return answer(page.url, page.title);
        bool against = false;
        int asked = 0;
        const auto hosters = source->hosters(url);
        for (const auto &value : hosters) {
            const auto h = value.toObject();
            const auto name = h.value("name").toString();
            const int fit = anime::audioFit(name, audio, from);
            if (fit > 0)
                return answer(page.url, page.title);
            against = against || fit < 0;
            QJsonArray videos = h.value("videos").toArray();
            if (!h.contains("videos") && fit == 0 && asked < 3) {
                ++asked;
                try {
                    videos = source->hosterVideos(h.value("id").toString());
                } catch (const Error &e) {
                    if (e.status() == 499)
                        throw;
                }
            }
            for (const auto &v : videos) {
                const auto video = v.toObject();
                const int one = anime::audioFit(name + QLatin1Char(' ') + video.value("title").toString() + QLatin1Char(' ') + video.value("filename").toString(), audio, from);
                if (one > 0)
                    return answer(page.url, page.title);
                against = against || one < 0;
                for (const auto &track : video.value("audio").toArray())
                    if (const auto lang = track.toObject().value("lang").toString(); baseLanguage(lang) == audio || languageCode(lang) == audio)
                        return answer(page.url, page.title);
            }
        }
        // A source all in that language, which says nothing else of it.
        if (!hosters.isEmpty() && from == audio && !against && !here)
            return answer(page.url, page.title);
    }
    return {};
}

} // namespace

Task *Anime::dubFrom(const QVariantMap &media, const QString &audio, double number) {
    return Task::run([media, audio, number]() -> QVariant {
        const auto now = media.value("now").toMap().value("source").toString();
        const SourceFilter filter;
        QStringList names;
        for (const auto &name : QStringList{media.value("title").toString(), media.value("romaji").toString()} + media.value("titles").toStringList())
            if (!name.isEmpty() && !names.contains(name))
                names.append(name);
        // The original comes with subtitles the viewer reads.
        const auto wanted = audio == QLatin1String("ja") ? contentLanguage() : audio;
        QList<std::shared_ptr<ext::AnimeSource>> first, rest;
        for (const auto &source : anime::Registry::all()) {
            if (source->key() == local::kVideosKey || !source->enabled() || !filter.allows(source->key(), source->config().language, source->nsfw()))
                continue;
            const auto from = baseLanguage(source->config().language);
            const bool any = from.isEmpty() || from == QLatin1String("*") || from == QLatin1String("all") || from == QLatin1String("multi") || from == QLatin1String("en");
            if (source->key() == now)
                first.prepend(source);
            else if (from == wanted)
                first.append(source);
            else if (any && audio != QLatin1String("ja"))
                rest.append(source);
        }
        for (const auto &group : {first.mid(0, 10), rest.mid(0, 10)}) {
            QList<std::function<QVariantMap()>> jobs;
            for (const auto &source : group)
                jobs.append([=] {
                    const QuietSite quiet(siteOf(source));
                    return dubOn(source, media, names, audio, number);
                });
            QVariantMap found;
            parallelEach<QVariantMap>(jobs, 40000, [&](int i, const Outcome<QVariantMap> &result) {
                if (result.ok() && !result.value->isEmpty() && found.isEmpty())
                    found = *result.value;
                else if (!result.ok() && result.status != 499)
                    qInfo().noquote() << "Dub:" << group[i]->label() << result.error;
            }, [&] { return !found.isEmpty(); });
            if (!found.isEmpty())
                return found;
        }
        return QVariantMap();
    });
}

bool Anime::hasTorBox() const { return debrid::connected(); }
bool Anime::disconnectTorBox() { return debrid::disconnect(); }

Task *Anime::pairTorBox() {
    return Task::run([]() -> QVariant {
        debrid::pairAccount([](const QVariantMap &challenge) { Task::report(challenge); });
        return true;
    });
}

Task *Anime::connectTorBox(const QString &key) {
    return Task::run([key]() -> QVariant {
        debrid::connectAccount(key);
        return true;
    });
}

Task *Anime::torBoxVideo(const QVariantMap &torrent) {
    return Task::run([torrent]() -> QVariant { return debrid::resolve(torrent); });
}

bool Anime::openMagnet(const QString &hash) const {
    const auto uri = debrid::magnet(hash);
    return profiles::maturity() == profiles::All && !uri.isEmpty() && QDesktopServices::openUrl(QUrl(uri));
}

Task *Anime::videos(const QString &key, const QString &episodeUrl, const QString &animeUrl, double number, const QString &audio) {
    return Task::run([key, episodeUrl, animeUrl, number, audio]() -> QVariant {
        auto source = requireSource(key);
        auto url = episodeUrl;
        if (url.isEmpty()) {
            url = anime::episodeNumbered(cachedEpisodes(*source, animeUrl), number, audio);
            if (url.isEmpty())
                return QVariantMap{{"hosters", QVariantList()},
                                   {"best", QVariant()},
                                   {"message", QObject::tr("Episode %1 is not on %2 yet.").arg(number).arg(source->label())}};
        }
        QVariantList hosters;
        QList<int> waiting;
        QList<std::function<QJsonArray()>> jobs;
        for (const auto &value : source->hosters(url)) {
            const auto h = value.toObject();
            QVariantMap hoster{{"id", h.value("id").toString()}, {"name", h.value("name").toString()}, {"lazy", h.value("lazy").toBool()}};
            if (h.contains("torrents") && profiles::maturity() == profiles::All)
                hoster.insert("torrents", h.value("torrents").toArray().toVariantList());
            if (h.contains("videos")) {
                hoster.insert("state", QStringLiteral("ready"));
                hoster.insert("videos", anime::videoList(h.value("videos").toArray()));
            } else if (h.value("lazy").toBool()) {
                hoster.insert("state", QStringLiteral("idle"));
            } else {
                hoster.insert("state", QStringLiteral("loading"));
                waiting.append(int(hosters.size()));
                jobs.append([source, id = h.value("id").toString()] { return source->hosterVideos(id); });
            }
            hosters.append(hoster);
        }
        QVariantMap out{{"episodeUrl", url}, {"hosters", hosters}, {"best", anime::bestVideo(hosters)}};
        Task::report(out);
        // Every hoster at once; each shows up as it answers.
        parallelEach<QJsonArray>(jobs, 25000, [&](int i, const Outcome<QJsonArray> &result) {
            auto hoster = hosters[waiting[i]].toMap();
            if (result.ok()) {
                hoster.insert("state", QStringLiteral("ready"));
                hoster.insert("videos", anime::videoList(*result.value));
            } else {
                hoster.insert("state", QStringLiteral("failed"));
                hoster.insert("error", result.error);
            }
            hosters[waiting[i]] = hoster;
            out.insert("hosters", hosters);
            out.insert("best", anime::bestVideo(hosters));
            Task::report(out);
        });
        if (out.value("best").isNull() && std::none_of(hosters.cbegin(), hosters.cend(), [](const QVariant &h) {
                return !h.toMap().value("torrents").toList().isEmpty();
            }))
            out.insert("message", hosters.isEmpty() ? QStringLiteral("%1 has no videos for this episode.").arg(source->label())
                                                    : QObject::tr("None of the servers had a video that plays here."));
        return out;
    });
}

namespace {

struct Player {
    QString id;
    QString name;
    QString program;
};

// Desktop players found once: on the PATH, or where their installers put them.
QList<Player> desktopPlayers() {
    static const QList<Player> found = [] {
        QList<Player> out;
        const auto first = [](const QStringList &names, const QStringList &paths) {
            for (const auto &name : names)
                if (const auto path = QStandardPaths::findExecutable(name); !path.isEmpty())
                    return path;
            for (const auto &path : paths)
                if (QFileInfo(path).isExecutable())
                    return path;
            return QString();
        };
        const auto programFiles = qEnvironmentVariable("ProgramFiles", QStringLiteral("C:/Program Files"));
        if (const auto mpv = first({QStringLiteral("mpv")}, {QStringLiteral("/opt/homebrew/bin/mpv"), QStringLiteral("/usr/local/bin/mpv"),
                                                            QStringLiteral("/Applications/mpv.app/Contents/MacOS/mpv")});
            !mpv.isEmpty())
            out.append({QStringLiteral("mpv"), QStringLiteral("mpv"), mpv});
        if (const auto iina = first({}, {QStringLiteral("/Applications/IINA.app/Contents/MacOS/iina-cli")}); !iina.isEmpty())
            out.append({QStringLiteral("iina"), QStringLiteral("IINA"), iina});
        if (const auto vlc = first({QStringLiteral("vlc")}, {programFiles + QStringLiteral("/VideoLAN/VLC/vlc.exe"),
                                                            QStringLiteral("C:/Program Files (x86)/VideoLAN/VLC/vlc.exe"),
                                                            QStringLiteral("/Applications/VLC.app/Contents/MacOS/VLC")});
            !vlc.isEmpty())
            out.append({QStringLiteral("vlc"), QStringLiteral("VLC"), vlc});
        return out;
    }();
    return found;
}

} // namespace

bool Anime::relayedExternally(const QVariantMap &video) const {
#ifdef Q_OS_ANDROID
    // Other apps fetch the remote URL themselves. SCANCORE's relay listens
    // on 127.0.0.1 and stops when Android backgrounds the app.
    Q_UNUSED(video)
    return false;
#else
    return video::StreamRelay::wanted(QUrl(video.value(QStringLiteral("url")).toString())) && qgetenv("SCANCORE_STREAM_RELAY") != "0";
#endif
}

QVariantList Anime::externalPlayers() const {
    QVariantList out;
#ifdef Q_OS_ANDROID
    if (platform::androidPackageInstalled(QStringLiteral("com.instantbits.cast.webvideo")))
        out.append(QVariantMap{{"id", "webvideo"}, {"name", tr("Web Video Caster")}});
    out.append(QVariantMap{{"id", "android"}, {"name", tr("Another app")}});
#elif defined(Q_OS_WIN)
    out.append(QVariantMap{{"id", "preferred"}, {"name", tr("Preferred video player")}});
#else
    for (const auto &player : desktopPlayers())
        out.append(QVariantMap{{"id", player.id}, {"name", player.name}});
#endif
    return out;
}

bool Anime::openExternally(const QString &id, const QVariantMap &video, const QString &title, double startAt) const {
    auto url = video.value(QStringLiteral("url")).toString();
    if (url.isEmpty())
        return false;
    // Streams go through SCANCORE's relay as in its own player, so other
    // players get them undressed (disguised HLS) and with their headers;
    // the relay lives as long as SCANCORE does (relayedExternally).
    if (relayedExternally(video)) {
        Headers relayHeaders;
        const auto wanted = video.value(QStringLiteral("headers")).toMap();
        for (auto h = wanted.begin(); h != wanted.end(); ++h)
            relayHeaders.append({h.key().toUtf8(), h.value().toString().toUtf8()});
        const auto relayed = video::StreamRelay::wrap(QUrl(url), relayHeaders);
        if (relayed.host() == QLatin1String("127.0.0.1"))
            url = relayed.toString(QUrl::FullyEncoded);
    }
    QString agent = QString::fromUtf8(Http::userAgent());
    QString referer;
    QStringList others;
    const auto headers = video.value(QStringLiteral("headers")).toMap();
    for (auto it = headers.begin(); it != headers.end(); ++it) {
        if (it.key().compare(QLatin1String("user-agent"), Qt::CaseInsensitive) == 0)
            agent = it.value().toString();
        else if (it.key().compare(QLatin1String("referer"), Qt::CaseInsensitive) == 0)
            referer = it.value().toString();
        else
            others.append(it.key() + QStringLiteral(": ") + it.value().toString());
    }
    const auto tracks = [&](const char *kind) {
        QStringList out;
        for (const auto &value : video.value(QLatin1String(kind)).toList())
            if (const auto track = value.toMap().value(QStringLiteral("url")).toString(); !track.isEmpty())
                out.append(track);
        return out;
    };
#ifdef Q_OS_ANDROID
    const QUrl remote(url);
    if (!remote.isValid() || remote.host().isEmpty() || !remote.userInfo().isEmpty() ||
        (remote.scheme() != "http" && remote.scheme() != "https") || remote.host() == "localhost" ||
        QHostAddress(remote.host()).isLoopback())
        return false;
    QStringList flat{QStringLiteral("User-Agent"), agent};
    if (!referer.isEmpty())
        flat << QStringLiteral("Referer") << referer;
    for (const auto &header : std::as_const(others)) {
        const auto key = header.section(QStringLiteral(": "), 0, 0);
        if (key.compare("Origin", Qt::CaseInsensitive) == 0 || key.compare("Accept", Qt::CaseInsensitive) == 0 ||
            key.compare("Accept-Language", Qt::CaseInsensitive) == 0)
            flat << key << header.section(QStringLiteral(": "), 1);
    }
    QStringList subs, names;
    for (const auto &value : video.value(QStringLiteral("subtitles")).toList()) {
        const auto track = value.toMap();
        const QUrl sub(track.value("url").toString());
        if (!sub.isValid() || (sub.scheme() != "https" && sub.scheme() != "http") || sub.host().isEmpty() ||
            QHostAddress(sub.host()).isLoopback() || sub.host() == "localhost" || !sub.userInfo().isEmpty())
            continue;
        subs.append(sub.toString(QUrl::FullyEncoded));
        names.append(track.value("lang").toString());
    }
    const QString package = id == QLatin1String("webvideo") ? QStringLiteral("com.instantbits.cast.webvideo") : QString();
    return platform::openExternalPlayer(url, title, flat, int(startAt * 1000), subs, names, package);
#else
#ifdef Q_OS_WIN
    if (id == QLatin1String("preferred")) {
        const auto settings = App::instance()->settings();
        const auto executable = settings.value(QStringLiteral("externalPlayerExe")).toString();
        const QUrl address(url);
        const auto media = address.isLocalFile() ? QDir::toNativeSeparators(address.toLocalFile()) : url;
        if (!executable.isEmpty()) {
            const QFileInfo program(executable);
            if (!program.isAbsolute() || !program.isFile() || program.suffix().compare("exe", Qt::CaseInsensitive))
                return false;
            auto args = QProcess::splitCommand(settings.value(QStringLiteral("externalPlayerArgs")).toString());
            args.append(media);
            return QProcess::startDetached(program.absoluteFilePath(), args);
        }
        // Resolve the Windows video association even when the stream itself
        // is an HTTPS URL. Opening that URL directly selects the browser.
        wchar_t association[1024]{};
        DWORD length = DWORD(std::size(association));
        if (FAILED(AssocQueryStringW(ASSOCF_NONE, ASSOCSTR_PROGID, L".mp4", nullptr, association, &length)))
            return false;
        SHELLEXECUTEINFOW launch{};
        launch.cbSize = sizeof(launch);
        launch.fMask = SEE_MASK_CLASSNAME | SEE_MASK_FLAG_NO_UI;
        launch.lpClass = association;
        launch.lpFile = reinterpret_cast<LPCWSTR>(media.utf16());
        launch.nShow = SW_SHOWNORMAL;
        return ShellExecuteExW(&launch);
    }
#endif
    const auto players = desktopPlayers();
    const auto it = std::find_if(players.begin(), players.end(), [&](const Player &p) { return p.id == id; });
    if (it == players.end())
        return false;
    QStringList args;
    if (it->id == QLatin1String("vlc")) {
        // VLC takes the address's user agent and referrer, nothing more.
        args << url << QStringLiteral(":http-user-agent=") + agent;
        if (!referer.isEmpty())
            args << QStringLiteral(":http-referrer=") + referer;
        args << QStringLiteral("--meta-title=") + title;
        if (startAt > 1)
            args << QStringLiteral("--start-time=%1").arg(int(startAt));
    } else {
        // mpv, and IINA (mpv underneath) with its options prefixed.
        const QString prefix = it->id == QLatin1String("iina") ? QStringLiteral("--mpv-") : QStringLiteral("--");
        args << url << prefix + QStringLiteral("force-media-title=") + title << prefix + QStringLiteral("user-agent=") + agent;
        if (!referer.isEmpty())
            args << prefix + QStringLiteral("referrer=") + referer;
        for (const auto &header : std::as_const(others))
            args << prefix + QStringLiteral("http-header-fields-append=") + header;
        if (startAt > 1)
            args << prefix + QStringLiteral("start=%1").arg(int(startAt));
        for (const auto &track : tracks("subtitles"))
            args << prefix + QStringLiteral("sub-files-append=") + track;
        for (const auto &track : tracks("audio"))
            args << prefix + QStringLiteral("audio-files-append=") + track;
        // How to read it (a downloaded HLS episode), as SCANCORE's player does.
        const auto options = video.value(QStringLiteral("mpvArgs")).toMap();
        for (const auto *name : {"demuxer", "demuxer-lavf-format", "demuxer-lavf-o", "stream-lavf-o"})
            if (options.contains(QLatin1String(name)))
                args << prefix + QLatin1String(name) + QLatin1Char('=') + options.value(QLatin1String(name)).toString();
    }
#if QT_CONFIG(process)
    // The player was found installed; it starts off the interface's thread.
    startProgram(it->program, args, [program = it->program](bool started) {
        if (!started)
            qWarning().noquote() << "Could not start" << program;
    });
    return true;
#else
    // No other programs to start (iOS).
    return false;
#endif
#endif
}

QVariantMap Anime::videoForDownload(const QString &key, const QString &episodeUrl, const QString &animeUrl, double number, const QString &audio) {
    auto source = requireSource(key);
    auto url = episodeUrl;
    if (url.isEmpty())
        url = anime::episodeNumbered(cachedEpisodes(*source, animeUrl), number, audio);
    if (url.isEmpty())
        throw Error(QObject::tr("Episode %1 is not on %2 any more.").arg(number).arg(source->label()));
    QVariantList hosters;
    QList<int> waiting;
    QList<std::function<QJsonArray()>> jobs;
    for (const auto &value : source->hosters(url)) {
        const auto h = value.toObject();
        QVariantMap hoster{{"id", h.value("id").toString()}, {"name", h.value("name").toString()}};
        if (h.contains("videos")) {
            hoster.insert("state", QStringLiteral("ready"));
            hoster.insert("videos", anime::videoList(h.value("videos").toArray()));
        } else if (!h.value("lazy").toBool()) {
            waiting.append(int(hosters.size()));
            jobs.append([source, id = h.value("id").toString()] { return source->hosterVideos(id); });
        }
        hosters.append(hoster);
    }
    const auto answers = parallel<QJsonArray>(jobs);
    for (int i = 0; i < answers.size(); ++i) {
        if (!answers[i].ok())
            continue;
        auto hoster = hosters[waiting[i]].toMap();
        hoster.insert("state", QStringLiteral("ready"));
        hoster.insert("videos", anime::videoList(*answers[i].value));
        hosters[waiting[i]] = hoster;
    }
    // Only the voices asked for, where the names tell them apart.
    if (!audio.isEmpty()) {
        int best = -1;
        const auto fitOf = [&](const QVariantMap &hoster, const QVariantMap &v) {
            return anime::audioFit(hoster.value("name").toString() + QLatin1Char(' ') + v.value("title").toString(), audio, source->config().language);
        };
        for (const auto &hoster : std::as_const(hosters))
            for (const auto &v : hoster.toMap().value("videos").toList())
                if (!v.toMap().value("localServer").toBool())
                    best = std::max(best, fitOf(hoster.toMap(), v.toMap()));
        for (auto &value : hosters) {
            auto hoster = value.toMap();
            auto videos = hoster.value("videos").toList();
            videos.removeIf([&](const QVariant &v) { return fitOf(hoster, v.toMap()) < best; });
            hoster.insert("videos", videos);
            value = hoster;
        }
    }
    // In the quality downloads are to have (Settings → Library).
    hosters = anime::withinHeight(hosters, Database::pref(QStringLiteral("setting.downloadHeight")).toInt());
    // The server picked last time in the player, else the source's best.
    QVariantMap video;
    const auto wanted = App::instance()->settings().value(QStringLiteral("animeHoster")).toString();
    for (const auto &value : std::as_const(hosters)) {
        const auto hoster = value.toMap();
        if (wanted.isEmpty() || hoster.value("name").toString() != wanted)
            continue;
        for (const auto &v : hoster.value("videos").toList()) {
            const auto m = v.toMap();
            if (m.value("localServer").toBool())
                continue;
            if (video.isEmpty() || m.value("preferred").toBool())
                video = m;
            if (m.value("preferred").toBool())
                break;
        }
    }
    if (video.isEmpty()) {
        const auto best = anime::bestVideo(hosters).toMap();
        if (best.isEmpty())
            throw Error(hosters.isEmpty() ? QStringLiteral("%1 has no videos for this episode.").arg(source->label())
                                          : QObject::tr("None of the servers had a video that can be downloaded."));
        video = hosters[best.value("hoster").toInt()].toMap().value("videos").toList()[best.value("video").toInt()].toMap();
    }
    if (!video.value("initialized", true).toBool() || video.value("url").toString().isEmpty())
        video = anime::videoMap(source->resolveVideo(video.value("id").toString()));
    if (video.value("url").toString().isEmpty())
        throw Error(QStringLiteral("The server gave no address for this episode's video."));
    return addons::withSubtitles(key, url, video);
}

Task *Anime::addonSubtitles(const QString &key, const QString &episodeUrl, const QVariantMap &video) {
    return Task::run([key, episodeUrl, video]() -> QVariant {
        return addons::subtitlesFor(key, episodeUrl, video, [](const QJsonArray &some) { Task::report(some.toVariantList()); }).toVariantList();
    });
}

Task *Anime::showSubtitles(const QVariantMap &show, const QVariantMap &video) {
    return Task::run([show, video]() -> QVariant {
        const auto added = servers::load();
        if (std::none_of(added.begin(), added.end(), [](const servers::Server &s) { return s.kind == QLatin1String("addon"); }))
            return QVariantList();
        const int season = show.value("season").toInt();
        auto id = show.value("imdb").toString();
        if (!id.startsWith(QLatin1String("tt")))
            id = show.value("tmdb").toInt() ? catalogue::tmdb::details(kTmdb, season > 0 ? QStringLiteral("tv") : QStringLiteral("movie"), show.value("tmdb").toInt()).value("imdbId").toString()
                                            : QString();
        if (id.isEmpty())
            return QVariantList();
        if (season > 0)
            id += QStringLiteral(":%1:%2").arg(season).arg(show.value("episode").toInt());
        return addons::subtitles(season > 0 ? QStringLiteral("series") : QStringLiteral("movie"), id,
                                 {video.value("filename").toString(), video.value("size").toDouble(), video.value("videoHash").toString()},
                                 [](const QJsonArray &some) { Task::report(some.toVariantList()); })
            .toVariantList();
    });
}

namespace {

// What one extension's videos of a film (`season` 0) or episode bring for
// subtitles: [{url, lang, from, headers}]. Blocking.
QJsonArray subtitlesOn(const std::shared_ptr<ext::AnimeSource> &source, const QStringList &names, int season, double episode, int year) {
    QSet<QString> wanted;
    for (const auto &name : names)
        wanted.insert(normalizedTitle(name));
    QString page, unsure;
    for (const auto &name : names.mid(0, 2)) {
        for (const auto &item : source->search(name)) {
            if (item.seasons || !(wanted.contains(normalizedTitle(item.title)) || wanted.contains(normalizedTitle(anime::plainShowTitle(item.title)))
                                  || anime::listedAs(item.title, names, season, year)))
                continue;
            if (item.mediaKind.isEmpty() || (item.mediaKind == QLatin1String("movie")) == (season == 0)) {
                page = item.url;
                break;
            }
            // (Some extensions call every series a film in a search.)
            if (season > 0 && unsure.isEmpty())
                unsure = item.url;
        }
        if (!page.isEmpty())
            break;
    }
    if (page.isEmpty())
        page = unsure;
    const auto address = page.isEmpty() ? QString() : anime::episodeAt(cachedEpisodes(*source, page), season, episode);
    if (address.isEmpty())
        return {};
    QJsonArray out;
    QSet<QString> seen;
    int asked = 0;
    for (const auto &value : source->hosters(address)) {
        const auto h = value.toObject();
        auto videos = h.value("videos").toArray();
        if (!h.contains("videos")) {
            if (h.value("lazy").toBool() || ++asked > 4)
                continue;
            try {
                videos = source->hosterVideos(h.value("id").toString());
            } catch (const Error &) {
                continue;
            }
        }
        for (const auto &v : std::as_const(videos))
            for (const auto &s : v.toObject().value("subtitles").toArray()) {
                const auto url = s.toObject().value("url").toString();
                // (A playlist of pieces is no file to take along.)
                if (url.isEmpty() || seen.contains(url) || QUrl(url).path().endsWith(QLatin1String(".m3u8")))
                    continue;
                seen.insert(url);
                out.append(QJsonObject{{"url", url}, {"lang", s.toObject().value("lang").toString()}, {"from", source->label()},
                                       {"headers", v.toObject().value("headers")}});
            }
    }
    return out;
}

} // namespace

Task *Anime::findSubtitles(const QVariantMap &what) {
    return Task::run([what]() -> QVariant {
        // (What plays, unless something else was typed.)
        const auto query = what.value("query").toString();
        const auto typed = query == what.value("own").toString() ? anime::Wanted() : anime::wantedOf(query);
        QStringList names;
        const auto named = [&](const QString &name) {
            if (!name.isEmpty() && !names.contains(name))
                names.append(name);
        };
        const auto title = what.value("title").toString();
        const bool same = typed.title.isEmpty() || normalizedTitle(typed.title) == normalizedTitle(title);
        // Its number there and, for an anime, the season it counts in.
        int season = what.value("film").toBool() ? 0 : std::max(1, what.value("season").toInt());
        double episode = std::max(1.0, what.value("episode").toDouble());
        int year = typed.year ? typed.year : same ? what.value("year").toInt() : 0;
        QJsonObject ids;
        const int anilistId = same ? what.value("anilistId").toInt() : 0;
        if (same) {
            named(title);
            for (const auto &name : what.value("titles").toStringList())
                named(name);
            ids = QJsonObject::fromVariantMap(what.value("externalIds").toMap());
            if (const int tmdb = what.value("tmdb").toInt(); tmdb > 0)
                ids.insert("tmdb", tmdb);
            const auto mapped = idsOf(anilistId);
            for (auto it = mapped.begin(); it != mapped.end(); ++it)
                if (!ids.contains(it.key()))
                    ids.insert(it.key(), it.value());
        } else {
            named(typed.title);
        }
        const bool numbered = typed.season >= 0 || typed.episode >= 0;
        if (typed.episode >= 0)
            episode = typed.episode;
        if (typed.season >= 0)
            season = typed.season;
        else if (numbered && season == 0)
            season = 1;
        // How films and shows are numbered elsewhere: AniList's 13 can be the
        // first of a second season there.
        int part = season;
        double unit = episode;
        if (anilistId && typed.season < 0 && season > 0) {
            for (const auto &name : std::as_const(names))
                season = std::max(season, anime::showTitle(name).season);
            const auto there = aniZip(anilistId).value("episodes").toObject().value(QString::number(int(episode))).toObject();
            part = there.value("seasonNumber").toInt(season);
            unit = there.value("episodeNumber").toInt(int(episode));
        }
        auto imdb = ids.value("imdb").toString();
        if (!imdb.startsWith(QLatin1String("tt")) && !kTmdb.isEmpty()) {
            try {
                int id = ids.value("tmdb").toInt();
                auto kind = season > 0 ? QStringLiteral("tv") : QStringLiteral("movie");
                if (!id) {
                    const auto results = catalogue::tmdb::search(kTmdb, same || numbered ? kind : QStringLiteral("all"), names.value(0), 1).value("results").toList();
                    const auto wanted = normalizedTitle(names.value(0));
                    QVariantMap best;
                    int most = -1;
                    for (const auto &value : results) {
                        const auto t = value.toMap();
                        const bool called = normalizedTitle(t.value("title").toString()) == wanted || normalizedTitle(t.value("originalTitle").toString()) == wanted;
                        const int fit = (called ? 2 : 0) + (year && t.value("year").toInt() == year ? 1 : 0);
                        // (What plays has to be of that very name.)
                        if (fit > most && (called || !same)) {
                            best = t;
                            most = fit;
                        }
                    }
                    id = best.value("tmdbId").toInt();
                    if (id) {
                        kind = best.value("kind").toString();
                        named(best.value("title").toString());
                        named(best.value("originalTitle").toString());
                        if (kind == QLatin1String("movie"))
                            season = part = 0;
                        else if (season == 0)
                            season = part = 1;
                    }
                }
                if (id)
                    imdb = catalogue::tmdb::details(kTmdb, kind, id).value("imdbId").toString();
            } catch (const Error &e) {
                if (e.status() == 499)
                    throw;
                qInfo().noquote() << "Subtitles:" << e.message();
            }
        }
        QList<std::function<QJsonArray()>> jobs;
        // As the player picks them: the viewer's last, the system's, English.
        QStringList mine;
        for (const QString &code : {anime::subtitleCode(Database::pref(QStringLiteral("setting.subtitleChoice")).toString()), baseLanguage(QLocale::system().name()),
                                 contentLanguage(), QStringLiteral("en")})
            if (!code.isEmpty() && code != QLatin1String("c") && !mine.contains(code))
                mine.append(code);
        const auto video = what.value("video").toMap();
        const addons::Release release = same ? addons::Release{video.value("filename").toString(), video.value("size").toDouble(), video.value("videoHash").toString()}
                                             : addons::Release{};
        if (imdb.startsWith(QLatin1String("tt")))
            jobs.append([=] {
                return season == 0 || ids.value("film").toBool() ? addons::subtitles(QStringLiteral("movie"), imdb, release)
                                   : addons::subtitles(QStringLiteral("series"), QStringLiteral("%1:%2:%3").arg(imdb).arg(part).arg(int(unit)), release);
            });
        if (const auto key = Database::pref(QStringLiteral("setting.openSubtitlesKey")).toString(); !key.isEmpty()) {
            const bool film = season == 0 || ids.value("film").toBool();
            const opensubs::Wanted wanted{imdb, ids.value("tmdb").toInt(), names.value(0), year, film ? 0 : part, film ? 0 : int(unit), mine,
                                          same ? video.value("videoHash").toString() : QString()};
            jobs.append([=] { return opensubs::search(key, wanted); });
        }
        if (const int kitsu = ids.value("kitsu").toInt(); kitsu > 0)
            jobs.append([=] { return addons::subtitles(QStringLiteral("series"), QStringLiteral("kitsu:%1:%2").arg(kitsu).arg(int(episode)), release); });
        // The extensions in the reader's language first, a dozen at most.
        const SourceFilter filter;
        QList<std::shared_ptr<ext::AnimeSource>> first, rest;
        for (const auto &source : anime::Registry::all())
            if (source->key() != local::kVideosKey && !source->isServer() && source->enabled() && !(same && source->key() == what.value("now").toString())
                && filter.allows(source->key(), source->config().language, source->nsfw()))
                (baseLanguage(source->config().language) == contentLanguage() ? first : rest).append(source);
        for (const auto &source : (first + rest).mid(0, 12))
            jobs.append([=] {
                const QuietSite quiet(siteOf(source));
                return subtitlesOn(source, names, season, episode, year);
            });
        QList<QJsonArray> lists(jobs.size() + 1);
        if (same && !numbered)
            lists.last() = QJsonArray::fromVariantList(what.value("beside").toList());
        // What is known of each beside its language, and how well it fits.
        const auto playing = same ? video.value("filename").toString() : QString();
        static const QRegularExpression heard(QStringLiteral(R"(\b(?:sdh|cc|hi|hearing[ -]impaired)\b)"), QRegularExpression::CaseInsensitiveOption),
            partly(QStringLiteral(R"(\b(?:forced|signs?(?: (?:&|and) songs?)?|foreign parts)\b)"), QRegularExpression::CaseInsensitiveOption);
        const auto describe = [&](QVariantMap &track) {
            const auto said = track.value("lang").toString() + QLatin1Char(' ') + track.value("name").toString();
            const bool hi = track.value("hi").toBool() || (said.size() > 3 && heard.match(said).hasMatch());
            const bool forced = track.value("forced").toBool() || partly.match(said).hasMatch();
            track.insert("hi", hi);
            track.insert("forced", forced);
            const int fit = track.value("same").toBool() ? 100 : opensubs::fits(playing, track.value("name").toString());
            track.insert("fits", fit >= 70);
            track.insert("rank", fit - (forced ? 1000 : 0) - (track.value("machine").toBool() ? 200 : 0) - (hi ? 1 : 0));
        };
        const auto together = [&] {
            QVariantList out;
            QSet<QString> seen;
            for (qsizetype i = 0; i < lists.size(); ++i)
                for (const auto &value : std::as_const(lists[(i + lists.size() - 1) % lists.size()])) {
                    auto track = value.toObject().toVariantMap();
                    const auto url = track.value("url").toString();
                    if (seen.contains(url))
                        continue;
                    seen.insert(url);
                    const auto code = anime::subtitleCode(track.value("lang").toString());
                    track.insert("code", code);
                    track.insert("place", mine.contains(code) ? mine.indexOf(code) : 99);
                    describe(track);
                    out.append(track);
                }
            return out;
        };
        if (!lists.last().isEmpty())
            Task::report(together());
        parallelEach<QJsonArray>(jobs, 30000, [&](int i, const Outcome<QJsonArray> &result) {
            if (!result.ok() && result.status != 499)
                qInfo().noquote() << "Subtitles:" << result.error;
            if (!result.ok() || result.value->isEmpty())
                return;
            lists[i] = *result.value;
            Task::report(together());
        });
        return together();
    });
}

Task *Anime::keepSubtitle(const QVariantMap &subtitle, const QString &name) {
    return Task::run([subtitle, name]() -> QVariant {
        Request request;
        const auto address = subtitle.value("url").toString();
        request.url = opensubs::isOne(address) ? opensubs::fileAddress(Database::pref(QStringLiteral("setting.openSubtitlesKey")).toString(), address) : QUrl(address);
        request.maxBytes = 20 * 1024 * 1024;
        const auto headers = subtitle.value("headers").toMap();
        for (auto it = headers.begin(); it != headers.end(); ++it)
            request.headers.append({it.key().toUtf8(), it.value().toString().toUtf8()});
        const auto response = Http::send(request);
        if (!response.ok())
            throw Error(QObject::tr("These subtitles could not be loaded."), response.status);
        const auto kind = anime::subtitleKind(response.body);
        if (kind.isEmpty())
            throw Error(QObject::tr("That is not a subtitle file."));
        const auto folder = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/subtitles/")
            + QString::fromLatin1(QCryptographicHash::hash(address.toUtf8(), QCryptographicHash::Md5).toHex().left(12));
        QDir().mkpath(folder);
        auto called = name;
        called.remove(QRegularExpression(QStringLiteral(R"([/\\:*?"<>|\x00-\x1f])")));
        QFile file(folder + QLatin1Char('/') + (called.trimmed().isEmpty() ? QStringLiteral("subtitles") : called.trimmed().left(80)) + QLatin1Char('.') + kind);
        if (!file.open(QIODevice::WriteOnly) || file.write(response.body) != response.body.size())
            throw Error(QObject::tr("These subtitles could not be loaded."));
        return file.fileName();
    });
}

Task *Anime::checkSubtitleKey(const QString &key) {
    return Task::run([key]() -> QVariant {
        opensubs::search(key, {QStringLiteral("tt0111161"), 0, {}, 0, 0, 0, {QStringLiteral("en")}, {}});
        return true;
    });
}

Task *Anime::hosterVideos(const QString &key, const QString &hosterId) {
    return Task::run([key, hosterId]() -> QVariant { return anime::videoList(requireSource(key)->hosterVideos(hosterId)); });
}

Task *Anime::videoThumbnails(const QString &key, const QString &videoId) {
    return Task::run([key, videoId]() -> QVariant {
        return requireSource(key)->videoThumbnails(videoId).toVariantList();
    });
}

Task *Anime::previewTile(const QString &key, const QVariantMap &tile) {
    return Task::run([key, tile]() -> QVariant {
        const QUrl url(tile.value("url").toString());
        if (!url.isValid() || url.host().isEmpty() || (url.scheme() != "https" && url.scheme() != "http"))
            return {};
        const int x = tile.value("x").toInt(), y = tile.value("y").toInt();
        const int w = tile.value("w").toInt(), h = tile.value("h").toInt();
        if (x < 0 || x > 16384 || y < 0 || y > 16384 || w < 1 || w > 1024 || h < 1 || h > 1024)
            return {};
        QBuffer data;
        data.setData(ImageCache::fetch(url.toString(QUrl::FullyEncoded), requireSource(key)->imageReferer()));
        if (data.size() > 8 * 1024 * 1024 || !data.open(QIODevice::ReadOnly))
            return {};
        QImageReader reader(&data);
        const auto size = reader.size();
        const QRect crop(x, y, w, h);
        if (!size.isValid() || qint64(size.width()) * size.height() > 8388608 || !QRect(QPoint(), size).contains(crop))
            return {};
        reader.setClipRect(crop);
        const auto image = reader.read();
        QBuffer png;
        if (image.isNull() || !png.open(QIODevice::WriteOnly) ||
            !(w > 320 || h > 180 ? image.scaled(320, 180, Qt::KeepAspectRatio, Qt::SmoothTransformation) : image).save(&png, "PNG"))
            return {};
        return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(png.data().toBase64());
    });
}

Task *Anime::resolveVideo(const QString &key, const QString &videoId) {
    return Task::run([key, videoId]() -> QVariant {
        auto video = anime::videoMap(requireSource(key)->resolveVideo(videoId));
        if (video.value("url").toString().isEmpty())
            throw Error(QObject::tr("This video is not available."), 404);
        return video;
    });
}

} // namespace sc
