#include "TrackerCommon.h"
#include "TrackerRules.h"
#include "Library.h"
#include "sources/catalogue/Catalogue.h"
#include "sources/catalogue/Tmdb.h"
#include "sources/servers/Servers.h"

#include "core/Cookies.h"
#include "core/Database.h"
#include "core/Http.h"
#include "core/NovelUpdates.h"
#include "core/Task.h"

#include <QObject>
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMap>
#include <QMutex>
#include <QNetworkCookie>
#include <QRegularExpression>
#include <QThread>
#include <QUrlQuery>

#include <memory>

#ifndef SCANCORE_SHIKIMORI_CLIENT_ID
#define SCANCORE_SHIKIMORI_CLIENT_ID ""
#endif
#ifndef SCANCORE_SHIKIMORI_CLIENT_SECRET
#define SCANCORE_SHIKIMORI_CLIENT_SECRET ""
#endif
#ifndef SCANCORE_MANGABAKA_CLIENT_ID
#define SCANCORE_MANGABAKA_CLIENT_ID ""
#endif
#ifndef SCANCORE_SIMKL_CLIENT_ID
#define SCANCORE_SIMKL_CLIENT_ID ""
#endif

namespace sc::tracking {

namespace {

// Kitsu's own client for third-party apps (published in its API docs).
const QString kKitsuClient = QStringLiteral("dd031b32d2f56c990b1425efe6c42ad847e7fe3ab46bf1299f05ecd856bdb7dd");
const QString kKitsuSecret = QStringLiteral("54d7307928f63414defd96399fc31ba847961ceaecef3a5fd93144e960c0e151");
const QString kKitsu = QStringLiteral("https://kitsu.app/api");
const QString kMangaUpdates = QStringLiteral("https://api.mangaupdates.com/v1");
const QString kShikimori = QStringLiteral("https://shikimori.io");
const QString kShikimoriId = QStringLiteral(SCANCORE_SHIKIMORI_CLIENT_ID);
const QString kShikimoriSecret = QStringLiteral(SCANCORE_SHIKIMORI_CLIENT_SECRET);
const QString kBangumi = QStringLiteral("https://api.bgm.tv");
const QString kMangaBaka = QStringLiteral("https://api.mangabaka.org");
const QString kMangaBakaAuth = QStringLiteral("https://mangabaka.org/auth/oauth2");
const QString kMangaBakaId = QStringLiteral(SCANCORE_MANGABAKA_CLIENT_ID);
const QString kSimkl = QStringLiteral("https://api.simkl.com");
const QString kSimklId = QStringLiteral(SCANCORE_SIMKL_CLIENT_ID);
const QString kNovelListSite = QStringLiteral("https://www.novellist.co");
const QString kNovelListApi = QStringLiteral("https://novellist-be-960019704910.asia-east1.run.app/api");

QMutex g_refreshMutex;

// A service that is asked about one title at a time is asked about this many
// (those read last) in one go.
constexpr qsizetype kOneByOne = 25;

QVariantMap account(const QString &key) { return Database::pref(QStringLiteral("tracker.") + key).toMap(); }
void setAccount(const QString &key, const QVariantMap &value) { Database::setPref(QStringLiteral("tracker.") + key, value); }

Error signedOut(const QString &label) {
    return Error(QStringLiteral("%1 signed SCANCORE out. Connect again in Settings → Connections.").arg(label), 401);
}

// Shikimori and Bangumi ask every app to say who it is.
QByteArray userAgent() {
    return "SCANCORE/" + QCoreApplication::applicationVersion().toUtf8() + " (https://github.com/medium-gh/scancore)";
}

QString encoded(const QString &text) { return QString::fromLatin1(QUrl::toPercentEncoding(text)); }

Response call(const QByteArray &method, const QString &url, Headers headers, const QJsonValue &body = {}) {
    Request request;
    request.method = method;
    request.url = QUrl(url);
    if (!body.isUndefined() && !body.isNull()) {
        request.body = body.isArray() ? QJsonDocument(body.toArray()).toJson(QJsonDocument::Compact)
                                      : QJsonDocument(body.toObject()).toJson(QJsonDocument::Compact);
        bool typed = false;
        for (const auto &[name, value] : headers)
            typed = typed || name.compare("Content-Type", Qt::CaseInsensitive) == 0;
        if (!typed)
            headers.append(qMakePair(QByteArray("Content-Type"), QByteArray("application/json")));
    }
    request.headers = headers;
    return Http::send(request);
}

QJsonObject json(const Response &response) { return response.json().object(); }

QStringList cleanTitles(QStringList titles) {
    titles.removeAll(QString());
    titles.removeDuplicates();
    return titles;
}

QString detailOf(const QString &kind, const QString &year) {
    QStringList parts{kind, year};
    parts.removeAll(QString());
    return parts.join(QStringLiteral(" · "));
}

// ------------------------------------------------------------------ Kitsu

QString kitsuToken() {
    QMutexLocker lock(&g_refreshMutex);
    auto a = account(QStringLiteral("kitsu"));
    if (a.isEmpty())
        return {};
    if (a.value("expires").toLongLong() > Database::now() + 3600)
        return a.value("access").toString();
    const auto response = Http::postForm(QUrl(kKitsu + QStringLiteral("/oauth/token")),
                                         {{"grant_type", "refresh_token"},
                                          {"refresh_token", a.value("refresh").toString()},
                                          {"client_id", kKitsuClient},
                                          {"client_secret", kKitsuSecret}});
    if (!response.ok())
        throw signedOut(QStringLiteral("Kitsu"));
    const auto j = json(response);
    a.insert("access", j.value("access_token").toString());
    a.insert("refresh", j.value("refresh_token").toString());
    a.insert("expires", Database::now() + j.value("expires_in").toInteger(86400));
    setAccount(QStringLiteral("kitsu"), a);
    return a.value("access").toString();
}

Response kitsuCall(const QByteArray &method, const QString &path, const QJsonObject &body = {}) {
    Headers headers{{"Accept", "application/vnd.api+json"}, {"Content-Type", "application/vnd.api+json"}};
    if (const auto token = kitsuToken(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kKitsu + QStringLiteral("/edge") + path, headers, body.isEmpty() ? QJsonValue() : QJsonValue(body));
    if (response.status == 401)
        throw signedOut(QStringLiteral("Kitsu"));
    return response;
}

QVariantList kitsuSearch(const QString &media, const QString &title) {
    const bool anime = media == QLatin1String("anime");
    const auto response = kitsuCall("GET", QStringLiteral("/%1?filter[text]=%2&page[limit]=10").arg(anime ? "anime" : "manga", encoded(title.left(80))));
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Kitsu")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : json(response).value("data").toArray()) {
        const auto item = value.toObject();
        const auto a = item.value("attributes").toObject();
        const auto subtype = a.value("subtype").toString();
        if (!anime && (media == QLatin1String("novel")) != (subtype == QLatin1String("novel")))
            continue;
        const auto t = a.value("titles").toObject();
        QStringList titles{a.value("canonicalTitle").toString(), t.value("en").toString(), t.value("en_jp").toString(),
                           t.value("en_us").toString(), t.value("ja_jp").toString(), t.value("ko_kr").toString()};
        for (const auto &s : a.value("abbreviatedTitles").toArray())
            titles.append(s.toString());
        titles = cleanTitles(titles);
        out.append(QVariantMap{{"id", item.value("id").toString().toInt()},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", detailOf(subtype.toUpper(), a.value("startDate").toString().left(4))},
                               {"cover", a.value("posterImage").toObject().value("small").toString()},
                               {"total", a.value(anime ? "episodeCount" : "chapterCount").toInt()}});
    }
    return out;
}

void kitsuPush(const QVariant &id, const QString &media, int progress, int) {
    const auto a = account(QStringLiteral("kitsu"));
    if (a.isEmpty())
        return;
    const bool anime = media == QLatin1String("anime");
    const auto kind = anime ? QStringLiteral("anime") : QStringLiteral("manga");
    const auto found = kitsuCall("GET", QStringLiteral("/library-entries?filter[userId]=%1&filter[%2Id]=%3&include=%2")
                                            .arg(a.value("userId").toString(), kind, id.toString()));
    if (!found.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Kitsu")).arg(found.status), found.status);
    const auto body = json(found);
    const auto entry = body.value("data").toArray().first().toObject();
    int total = 0;
    for (const auto &inc : body.value("included").toArray())
        total = inc.toObject().value("attributes").toObject().value(anime ? "episodeCount" : "chapterCount").toInt();
    if (!entry.isEmpty() && entry.value("attributes").toObject().value("progress").toInt() >= progress)
        return;
    // Past its end: a source that counts on from the season before.
    if (anime && total > 0 && progress > total)
        return;
    const QJsonObject attributes{{"progress", progress},
                                 {"status", total > 0 && progress >= total ? "completed" : "current"}};
    if (!entry.isEmpty()) {
        kitsuCall("PATCH", QStringLiteral("/library-entries/") + entry.value("id").toString(),
                  {{"data", QJsonObject{{"id", entry.value("id")}, {"type", "libraryEntries"}, {"attributes", attributes}}}});
        return;
    }
    kitsuCall("POST", QStringLiteral("/library-entries"),
              {{"data", QJsonObject{{"type", "libraryEntries"},
                                    {"attributes", attributes},
                                    {"relationships", QJsonObject{
                                         {"user", QJsonObject{{"data", QJsonObject{{"type", "users"}, {"id", a.value("userId").toString()}}}}},
                                         {kind, QJsonObject{{"data", QJsonObject{{"type", kind}, {"id", id.toString()}}}}}}}}}});
}

bool kitsuRate(const QVariant &id, const QString &media, int score) {
    const auto found = kitsuCall("GET", QStringLiteral("/library-entries?filter[userId]=%1&filter[%2Id]=%3")
                                            .arg(account(QStringLiteral("kitsu")).value("userId").toString(),
                                                 media == QLatin1String("anime") ? QStringLiteral("anime") : QStringLiteral("manga"), id.toString()));
    const auto entry = json(found).value("data").toArray().first().toObject().value("id");
    if (!found.ok() || entry.toString().isEmpty())
        return false;
    return kitsuCall("PATCH", QStringLiteral("/library-entries/") + entry.toString(),
                     {{"data", QJsonObject{{"id", entry}, {"type", "libraryEntries"},
                                           {"attributes", QJsonObject{{"ratingTwenty", score > 0 ? QJsonValue(score * 2) : QJsonValue()}}}}}}).ok();
}

Standings kitsuProgress(const QStringList &ids, const QString &media) {
    Standings out;
    const auto kind = media == QLatin1String("anime") ? QStringLiteral("anime") : QStringLiteral("manga");
    for (qsizetype from = 0; from < ids.size() && !CancelScope::cancelled(); from += 40) {
        const auto page = kitsuCall("GET", QStringLiteral("/library-entries?filter[userId]=%1&filter[%2Id]=%3&page[limit]=40&include=%2"
                                                          "&fields[libraryEntries]=progress,progressedAt,updatedAt,%2&fields[%2]=slug")
                                               .arg(account(QStringLiteral("kitsu")).value("userId").toString(), kind, ids.mid(from, 40).join(QLatin1Char(','))));
        if (!page.ok())
            throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Kitsu")).arg(page.status), page.status);
        kitsuStandings(json(page), kind, out);
    }
    return out;
}

QVariantMap kitsuSignIn(const QString &user, const QString &password) {
    const auto response = Http::postForm(QUrl(kKitsu + QStringLiteral("/oauth/token")),
                                         {{"grant_type", "password"},
                                          {"username", user},
                                          {"password", password},
                                          {"client_id", kKitsuClient},
                                          {"client_secret", kKitsuSecret}});
    if (response.status == 400 || response.status == 401)
        throw Error(QObject::tr("Kitsu did not accept that email and password."));
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Kitsu")).arg(response.status), response.status);
    const auto j = json(response);
    setAccount(QStringLiteral("kitsu"), {{"access", j.value("access_token").toString()},
                                         {"refresh", j.value("refresh_token").toString()},
                                         {"expires", Database::now() + j.value("expires_in").toInteger(86400)}});
    const auto me = json(kitsuCall("GET", QStringLiteral("/users?filter[self]=true"))).value("data").toArray().first().toObject();
    if (me.isEmpty())
        throw Error(QStringLiteral("Kitsu did not say who you are. Try again."));
    auto a = account(QStringLiteral("kitsu"));
    const auto attributes = me.value("attributes").toObject();
    a.insert("userId", me.value("id").toString());
    a.insert("name", attributes.value("name").toString());
    a.insert("avatar", attributes.value("avatar").toObject().value("small").toString());
    setAccount(QStringLiteral("kitsu"), a);
    return {{"name", a.value("name")}};
}

// ---------------------------------------------------------- MangaUpdates

Response muCall(const QByteArray &method, const QString &path, const QJsonValue &body = {}) {
    Headers headers{{"Accept", "application/json"}};
    if (const auto token = account(QStringLiteral("mangaupdates")).value("token").toString(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kMangaUpdates + path, headers, body);
    if (response.status == 401)
        throw signedOut(QStringLiteral("MangaUpdates"));
    return response;
}

QVariantList muSearch(const QString &media, const QString &title) {
    const auto response = muCall("POST", QStringLiteral("/series/search"), QJsonObject{{"search", title.left(100)}, {"perpage", 15}});
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaUpdates")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : json(response).value("results").toArray()) {
        const auto hit = value.toObject();
        const auto r = hit.value("record").toObject();
        const auto type = r.value("type").toString();
        const bool novel = type == QLatin1String("Novel");
        if ((media == QLatin1String("novel")) != novel || type == QLatin1String("Drama CD"))
            continue;
        // Novels are named "… (Novel)" there.
        static const QRegularExpression novelSuffix(QStringLiteral("\\s*\\((Novel|Light Novel)\\)$"));
        auto bare = r.value("title").toString();
        bare.remove(novelSuffix);
        const auto titles = cleanTitles({r.value("title").toString(), hit.value("hit_title").toString(), bare});
        out.append(QVariantMap{{"id", QString::number(r.value("series_id").toInteger())},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", detailOf(type, r.value("year").toString())},
                               {"cover", r.value("image").toObject().value("url").toObject().value("thumb").toString()},
                               {"total", 0}});
    }
    return out;
}

void muPush(const QVariant &id, const QString &, int progress, int) {
    if (account(QStringLiteral("mangaupdates")).isEmpty())
        return;
    // Series ids are larger than a double holds exactly as text, so they are
    // kept as text and sent as numbers.
    const auto series = QJsonObject{{"id", id.toString().toLongLong()}};
    const auto current = muCall("GET", QStringLiteral("/lists/series/") + id.toString());
    if (current.status == 404) {
        muCall("POST", QStringLiteral("/lists/series"),
               QJsonArray{QJsonObject{{"series", series}, {"list_id", 0}, {"status", QJsonObject{{"chapter", progress}}}}});
        return;
    }
    if (!current.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaUpdates")).arg(current.status), current.status);
    const auto entry = json(current);
    if (entry.value("status").toObject().value("chapter").toInt() >= progress)
        return;
    // Reading stays reading; a wish-listed series moves to reading.
    const int list = entry.value("list_id").toInt() == 1 ? 0 : entry.value("list_id").toInt();
    muCall("POST", QStringLiteral("/lists/series/update"),
           QJsonArray{QJsonObject{{"series", series}, {"list_id", list}, {"status", QJsonObject{{"chapter", progress}}}}});
}

bool muRate(const QVariant &id, const QString &, int score) {
    const auto path = QStringLiteral("/series/%1/rating").arg(id.toString());
    return score > 0 ? muCall("PUT", path, QJsonObject{{"rating", score}}).ok() : muCall("DELETE", path).ok();
}

// (One request for each: MangaUpdates lists no progress in bulk.)
Standings muProgress(const QStringList &ids, const QString &) {
    Standings out;
    for (const auto &id : ids.first(std::min<qsizetype>(ids.size(), kOneByOne))) {
        if (CancelScope::cancelled())
            break;
        const auto entry = muCall("GET", QStringLiteral("/lists/series/") + id);
        if (entry.ok())
            out.insert(id, {json(entry).value("status").toObject().value("chapter").toInt(), 0});
        else if (entry.status != 404)
            throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaUpdates")).arg(entry.status), entry.status);
    }
    return out;
}

QVariantMap muSignIn(const QString &user, const QString &password) {
    const auto response = call("PUT", kMangaUpdates + QStringLiteral("/account/login"), {{"Accept", "application/json"}},
                               QJsonObject{{"username", user}, {"password", password}});
    if (response.status == 400 || response.status == 401)
        throw Error(QObject::tr("MangaUpdates did not accept that user name and password."));
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaUpdates")).arg(response.status), response.status);
    const auto context = json(response).value("context").toObject();
    setAccount(QStringLiteral("mangaupdates"), {{"token", context.value("session_token").toString()}});
    const auto me = json(muCall("GET", QStringLiteral("/account/profile")));
    setAccount(QStringLiteral("mangaupdates"), {{"token", context.value("session_token").toString()},
                                                {"name", me.value("username").toString(user)},
                                                {"avatar", me.value("avatar").toObject().value("url").toString()}});
    return {{"name", me.value("username").toString(user)}};
}

// -------------------------------------------------------------- Shikimori

void saveShikimori(const QJsonObject &j) {
    auto a = account(QStringLiteral("shikimori"));
    a.insert("access", j.value("access_token").toString());
    a.insert("refresh", j.value("refresh_token").toString());
    a.insert("expires", j.value("created_at").toInteger(Database::now()) + j.value("expires_in").toInteger(86400));
    setAccount(QStringLiteral("shikimori"), a);
}

QString shikimoriToken() {
    QMutexLocker lock(&g_refreshMutex);
    const auto a = account(QStringLiteral("shikimori"));
    if (a.isEmpty())
        return {};
    if (a.value("expires").toLongLong() > Database::now() + 120)
        return a.value("access").toString();
    const auto response = Http::postForm(QUrl(kShikimori + QStringLiteral("/oauth/token")),
                                         {{"grant_type", "refresh_token"},
                                          {"client_id", kShikimoriId},
                                          {"client_secret", kShikimoriSecret},
                                          {"refresh_token", a.value("refresh").toString()}},
                                         {{"User-Agent", userAgent()}});
    if (!response.ok())
        throw signedOut(QStringLiteral("Shikimori"));
    saveShikimori(json(response));
    return account(QStringLiteral("shikimori")).value("access").toString();
}

Response shikimoriCall(const QByteArray &method, const QString &path, const QJsonObject &body = {}) {
    Headers headers{{"Accept", "application/json"}, {"User-Agent", userAgent()}};
    if (const auto token = shikimoriToken(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kShikimori + QStringLiteral("/api") + path, headers, body.isEmpty() ? QJsonValue() : QJsonValue(body));
    if (response.status == 401)
        throw signedOut(QStringLiteral("Shikimori"));
    return response;
}

QVariantList shikimoriSearch(const QString &media, const QString &title) {
    const auto kind = media == QLatin1String("anime") ? QStringLiteral("animes") : media == QLatin1String("novel") ? QStringLiteral("ranobe") : QStringLiteral("mangas");
    const auto response = shikimoriCall("GET", QStringLiteral("/%1?search=%2&limit=10").arg(kind, encoded(title.left(80))));
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Shikimori")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : response.json().array()) {
        const auto m = value.toObject();
        const auto titles = cleanTitles({m.value("name").toString(), m.value("russian").toString()});
        const auto preview = m.value("image").toObject().value("preview").toString();
        out.append(QVariantMap{{"id", m.value("id").toInt()},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", detailOf(m.value("kind").toString().toUpper().replace(QLatin1Char('_'), QLatin1Char(' ')),
                                                   m.value("aired_on").toString().left(4))},
                               {"cover", preview.startsWith(QLatin1Char('/')) ? kShikimori + preview : preview},
                               {"total", m.value(media == QLatin1String("anime") ? "episodes" : "chapters").toInt()}});
    }
    return out;
}

void shikimoriPush(const QVariant &id, const QString &media, int progress, int) {
    const auto a = account(QStringLiteral("shikimori"));
    if (a.isEmpty())
        return;
    const bool anime = media == QLatin1String("anime");
    const auto field = anime ? QStringLiteral("episodes") : QStringLiteral("chapters");
    const auto found = shikimoriCall("GET", QStringLiteral("/v2/user_rates?user_id=%1&target_id=%2&target_type=%3")
                                                .arg(a.value("userId").toString(), id.toString(), anime ? "Anime" : "Manga"));
    if (!found.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Shikimori")).arg(found.status), found.status);
    const auto entry = found.json().array().first().toObject();
    if (!entry.isEmpty() && entry.value(field).toInt() >= progress)
        return;
    const auto info = shikimoriCall("GET", QStringLiteral("/%1/%2").arg(anime ? "animes" : "mangas", id.toString()));
    const int total = info.ok() ? json(info).value(field).toInt() : 0;
    if (anime && total > 0 && progress > total)
        return;
    QJsonObject rate{{field, progress}, {"status", total > 0 && progress >= total ? "completed" : "watching"}};
    if (!entry.isEmpty()) {
        shikimoriCall("PATCH", QStringLiteral("/v2/user_rates/%1").arg(entry.value("id").toInteger()), {{"user_rate", rate}});
        return;
    }
    rate.insert("user_id", a.value("userId").toString().toLongLong());
    rate.insert("target_id", id.toString().toLongLong());
    rate.insert("target_type", anime ? "Anime" : "Manga");
    shikimoriCall("POST", QStringLiteral("/v2/user_rates"), {{"user_rate", rate}});
}

bool shikimoriRate(const QVariant &id, const QString &media, int score) {
    const auto found = shikimoriCall("GET", QStringLiteral("/v2/user_rates?user_id=%1&target_id=%2&target_type=%3")
                                                .arg(account(QStringLiteral("shikimori")).value("userId").toString(), id.toString(),
                                                     media == QLatin1String("anime") ? "Anime" : "Manga"));
    const auto entry = found.ok() ? found.json().array().first().toObject() : QJsonObject();
    return !entry.isEmpty()
           && shikimoriCall("PATCH", QStringLiteral("/v2/user_rates/%1").arg(entry.value("id").toInteger()), {{"user_rate", QJsonObject{{"score", score}}}}).ok();
}

Standings shikimoriProgress(const QStringList &, const QString &media) {
    Standings out;
    const auto rates = shikimoriCall("GET", QStringLiteral("/v2/user_rates?user_id=%1&target_type=%2")
                                                .arg(account(QStringLiteral("shikimori")).value("userId").toString(),
                                                     media == QLatin1String("anime") ? QStringLiteral("Anime") : QStringLiteral("Manga")));
    if (!rates.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Shikimori")).arg(rates.status), rates.status);
    shikimoriStandings(rates.json().array(), out);
    return out;
}

// ---------------------------------------------------------------- Bangumi

Response bangumiCall(const QByteArray &method, const QString &path, const QJsonValue &body = {}) {
    Headers headers{{"Accept", "application/json"}, {"User-Agent", userAgent()}};
    if (const auto token = account(QStringLiteral("bangumi")).value("token").toString(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kBangumi + path, headers, body);
    if (response.status == 401)
        throw signedOut(QStringLiteral("Bangumi"));
    return response;
}

QVariantList bangumiSearch(const QString &media, const QString &title) {
    const bool anime = media == QLatin1String("anime");
    // Subject types: 1 books (comics and novels by platform), 2 anime.
    const auto response = bangumiCall("POST", QStringLiteral("/v0/search/subjects?limit=15"),
                                      QJsonObject{{"keyword", title.left(80)},
                                                  {"sort", "match"},
                                                  {"filter", QJsonObject{{"type", QJsonArray{anime ? 2 : 1}}}}});
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Bangumi")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : json(response).value("data").toArray()) {
        const auto s = value.toObject();
        const auto platform = s.value("platform").toString();
        if (media == QLatin1String("novel") && platform != QStringLiteral("小说"))
            continue;
        if (media == QLatin1String("comic") && !platform.isEmpty() && platform != QStringLiteral("漫画"))
            continue;
        const auto titles = cleanTitles({s.value("name").toString(), s.value("name_cn").toString()});
        out.append(QVariantMap{{"id", s.value("id").toInt()},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", detailOf(platform, s.value("date").toString().left(4))},
                               {"cover", s.value("images").toObject().value("small").toString()},
                               {"total", s.value("eps").toInt()}});
    }
    return out;
}

void bangumiPush(const QVariant &id, const QString &media, int progress, int) {
    const auto a = account(QStringLiteral("bangumi"));
    if (a.isEmpty())
        return;
    const auto path = QStringLiteral("/v0/users/-/collections/") + id.toString();
    const auto current = bangumiCall("GET", QStringLiteral("/v0/users/%1/collections/%2").arg(encoded(a.value("user").toString()), id.toString()));
    if (!current.ok() && current.status != 404)
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Bangumi")).arg(current.status), current.status);
    const auto entry = current.ok() ? json(current) : QJsonObject();
    const int total = entry.value("subject").toObject().value("eps").toInt();
    // Collection types: 2 done, 3 doing.
    const int type = total > 0 && progress >= total ? 2 : 3;
    if (media != QLatin1String("anime")) {
        if (entry.value("ep_status").toInt() >= progress)
            return;
        bangumiCall(entry.isEmpty() ? "POST" : "PATCH", path, QJsonObject{{"type", type}, {"ep_status", progress}});
        return;
    }
    // Anime progress is per episode: mark the main episodes up to `progress`.
    if (entry.value("ep_status").toInt() >= progress)
        return;
    if (entry.isEmpty() || entry.value("type").toInt() != type)
        bangumiCall(entry.isEmpty() ? "POST" : "PATCH", path, QJsonObject{{"type", type}});
    const auto episodes = bangumiCall("GET", QStringLiteral("/v0/episodes?subject_id=%1&type=0&limit=200").arg(id.toString()));
    if (!episodes.ok())
        return;
    QJsonArray ids;
    for (const auto &value : json(episodes).value("data").toArray()) {
        const auto ep = value.toObject();
        const double number = ep.value("ep").toDouble(ep.value("sort").toDouble());
        if (number >= 1 && number <= progress)
            ids.append(ep.value("id"));
    }
    if (!ids.isEmpty())
        bangumiCall("PATCH", path + QStringLiteral("/episodes"), QJsonObject{{"episode_id", ids}, {"type", 2}});
}

bool bangumiRate(const QVariant &id, const QString &, int score) {
    const auto user = encoded(account(QStringLiteral("bangumi")).value("user").toString());
    if (!bangumiCall("GET", QStringLiteral("/v0/users/%1/collections/%2").arg(user, id.toString())).ok())
        return false;
    return bangumiCall("PATCH", QStringLiteral("/v0/users/-/collections/") + id.toString(), QJsonObject{{"rate", score}}).ok();
}

Standings bangumiProgress(const QStringList &ids, const QString &) {
    Standings out;
    for (const auto &id : ids.first(std::min<qsizetype>(ids.size(), kOneByOne))) {
        if (CancelScope::cancelled())
            break;
        const auto entry = bangumiCall("GET", QStringLiteral("/v0/users/%1/collections/%2")
                                                  .arg(encoded(account(QStringLiteral("bangumi")).value("user").toString()), id));
        if (entry.ok())
            bangumiStandings({json(entry)}, out);
        else if (entry.status != 404)
            throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Bangumi")).arg(entry.status), entry.status);
    }
    return out;
}

// -------------------------------------------------------------- MangaBaka

void saveMangaBaka(const QJsonObject &j) {
    auto a = account(QStringLiteral("mangabaka"));
    a.remove("token");
    a.insert("access", j.value("access_token").toString());
    if (j.contains("refresh_token"))
        a.insert("refresh", j.value("refresh_token").toString());
    a.insert("expires", Database::now() + j.value("expires_in").toInteger(3600));
    setAccount(QStringLiteral("mangabaka"), a);
}

// The browser sign-in's access token (a week), refreshed when it runs out.
// The refresh token changes each time and an old one signs every device
// out, so only one refresh runs at a time.
QString mangabakaToken() {
    QMutexLocker lock(&g_refreshMutex);
    const auto a = account(QStringLiteral("mangabaka"));
    if (a.value("access").toString().isEmpty())
        return {};
    if (a.value("expires").toLongLong() > Database::now() + 300)
        return a.value("access").toString();
    const auto response = Http::postForm(QUrl(kMangaBakaAuth + QStringLiteral("/token")),
                                         {{"grant_type", "refresh_token"},
                                          {"client_id", kMangaBakaId},
                                          {"refresh_token", a.value("refresh").toString()}},
                                         {{"Accept", "application/json"}, {"User-Agent", userAgent()}});
    if (!response.ok())
        throw signedOut(QStringLiteral("MangaBaka"));
    saveMangaBaka(json(response));
    return account(QStringLiteral("mangabaka")).value("access").toString();
}

// Signed in through the browser (Bearer), or with a personal access token
// from Settings → Developer on the site (x-api-key).
Response mangabakaCall(const QByteArray &method, const QString &path, const QJsonValue &body = {}) {
    Headers headers{{"Accept", "application/json"}, {"User-Agent", userAgent()}};
    if (const auto access = mangabakaToken(); !access.isEmpty())
        headers.append({"Authorization", "Bearer " + access.toUtf8()});
    else if (const auto token = account(QStringLiteral("mangabaka")).value("token").toString(); !token.isEmpty())
        headers.append({"x-api-key", token.toUtf8()});
    const auto response = call(method, kMangaBaka + path, headers, body);
    if (response.status == 401)
        throw signedOut(QStringLiteral("MangaBaka"));
    return response;
}

QVariantMap mangabakaTitle(const QJsonObject &s) {
    auto cover = s.value("cover").toObject().value("url_template").toString();
    cover = cover.isEmpty() ? s.value("cover").toObject().value("raw").toObject().value("url").toString()
                            : cover.replace(QLatin1String("{width}"), QLatin1String("320")).replace(QLatin1String("{format}"), QLatin1String("webp"));
    const auto titles = cleanTitles({s.value("title").toString(), s.value("romanized_title").toString(), s.value("native_title").toString()});
    return {{"id", s.value("id").toInt()},
            {"title", titles.value(0)},
            {"titles", titles},
            {"detail", detailOf(s.value("type").toString(), s.value("year").isNull() ? QString() : QString::number(s.value("year").toInt()))},
            {"cover", cover},
            {"total", int(s.value("total_chapters").toVariant().toDouble())}};
}

QVariantList mangabakaSearch(const QString &media, const QString &title) {
    // Novels are their own type there; everything else is a comic.
    const auto filter = media == QLatin1String("novel") ? QStringLiteral("&type=novel") : QStringLiteral("&type_not=novel");
    const auto response = mangabakaCall("GET", QStringLiteral("/v1/series/search?limit=15&q=") + encoded(title.left(80)) + filter);
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaBaka")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : json(response).value("data").toArray())
        if (value.toObject().value("state").toString() == QLatin1String("active"))
            out.append(mangabakaTitle(value.toObject()));
    return out;
}

// Straight from the AniList or MyAnimeList entry SCANCORE already linked.
QVariant mangabakaLookup(const QJsonObject &extra, const QString &) {
    const auto links = extra.value("links").toObject();
    const QList<QPair<const char *, QString>> sources{
        {"anilist", links.value("anilist").toObject().value("id").toVariant().toString()},
        {"my-anime-list", links.value("mal").toObject().value("id").toVariant().toString()},
    };
    for (const auto &[source, id] : sources) {
        if (id.isEmpty() || id == QLatin1String("0"))
            continue;
        const auto response = mangabakaCall("GET", QStringLiteral("/v1/source/%1/%2").arg(QLatin1String(source), encoded(id)));
        if (!response.ok())
            continue;
        for (const auto &value : json(response).value("data").toObject().value("series").toArray())
            if (const int found = value.toObject().value("id").toInt(); found > 0)
                return found;
    }
    return {};
}

void mangabakaPush(const QVariant &linked, const QString &, int progress, int) {
    if (account(QStringLiteral("mangabaka")).isEmpty())
        return;
    // Two entries MangaBaka found to be one: the library has the one left.
    auto id = linked.toString();
    const auto read = [](const QString &which) {
        const auto info = mangabakaCall("GET", QStringLiteral("/v1/series/") + which);
        return info.ok() ? json(info).value("data").toObject() : QJsonObject();
    };
    auto series = read(id);
    if (const int into = series.value("merged_with").toInt(); into > 0) {
        id = QString::number(into);
        series = read(id);
    }
    const auto path = QStringLiteral("/v1/my/library/") + id;
    const auto current = mangabakaCall("GET", path);
    if (!current.ok() && current.status != 404)
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaBaka")).arg(current.status), current.status);
    const auto entry = current.ok() ? json(current).value("data").toObject() : QJsonObject();
    const auto body = mangabakaChange(entry, series, progress);
    if (body.isEmpty())
        return;
    const auto response = mangabakaCall(entry.isEmpty() ? "POST" : "PATCH", path, body);
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaBaka")).arg(response.status), response.status);
}

Standings mangabakaProgress(const QStringList &, const QString &) {
    Standings out;
    for (const auto &value : mangabakaLibrary()) {
        const auto entry = value.toMap();
        out.insert(entry.value("id").toString(), {entry.value("progress").toInt(), momentOf(entry.value("updatedAt").toString())});
    }
    return out;
}

QVariantMap mangabakaSignIn(const QString &pasted) {
    const auto token = pasted.trimmed();
    if (token.isEmpty())
        throw Error(QObject::tr("Paste the token %1 showed.").arg(QStringLiteral("MangaBaka")));
    setAccount(QStringLiteral("mangabaka"), {{"token", token}});
    const auto response = mangabakaCall("GET", QStringLiteral("/v1/my/profile"));
    if (!response.ok()) {
        setAccount(QStringLiteral("mangabaka"), {});
        throw Error(QObject::tr("%1 did not accept that token.").arg(QStringLiteral("MangaBaka")));
    }
    const auto me = json(response).value("data").toObject();
    const auto name = me.value("preferred_username").toString(me.value("nickname").toString(QStringLiteral("MangaBaka")));
    setAccount(QStringLiteral("mangabaka"), {{"token", token}, {"name", name}, {"avatar", me.value("picture").toString()}});
    return {{"name", name}};
}

// ------------------------------------------------------------------ Simkl

Response simklCall(const QByteArray &method, const QString &path, const QJsonValue &body = {}) {
    Headers headers{{"Accept", "application/json"}, {"simkl-api-key", kSimklId.toUtf8()}, {"User-Agent", userAgent()}};
    if (const auto token = account(QStringLiteral("simkl")).value("token").toString(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kSimkl + path, headers, body);
    if (response.status == 401)
        throw signedOut(QStringLiteral("Simkl"));
    return response;
}

// Simkl's catalogue for a tracker media: "anime", "tv" (shows) or "movie".
QString simklType(const QString &media) {
    return media == QLatin1String("show") ? QStringLiteral("tv")
           : media == QLatin1String("movie") ? QStringLiteral("movie")
                                             : QStringLiteral("anime");
}

QVariantList simklSearch(const QString &media, const QString &title) {
    const auto response = simklCall("GET", QStringLiteral("/search/%1?q=%2&extended=full&limit=10&client_id=%3")
                                               .arg(simklType(media), encoded(title.left(80)), kSimklId));
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Simkl")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : response.json().array()) {
        const auto m = value.toObject();
        QStringList titles{m.value("title_romaji").toString(), m.value("title").toString(), m.value("title_en").toString()};
        for (const auto &s : m.value("all_titles").toArray())
            titles.append(s.toString());
        titles = cleanTitles(titles);
        const auto poster = m.value("poster").toString();
        const auto ids = m.value("ids").toObject();
        out.append(QVariantMap{{"id", ids.value("simkl_id").toInteger(ids.value("simkl").toInteger())},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", detailOf(m.value("anime_type").toString(m.value("type").toString()).toUpper(),
                                                   m.value("year").isDouble() ? QString::number(m.value("year").toInt()) : QString())},
                               {"cover", poster.isEmpty() ? QString() : QStringLiteral("https://simkl.in/posters/%1_m.webp").arg(poster)},
                               {"total", media == QLatin1String("movie") ? 1 : m.value("ep_count").toInt()}});
    }
    return out;
}

// A show or movie the TV catalogue gave ids for: Simkl's entry by its IMDb
// id, else its TMDB id.
QVariant simklLookup(const QJsonObject &extra, const QString &media) {
    const auto ids = extra.value("externalIds").toObject();
    const auto imdb = ids.value("imdb").toString();
    const int tmdb = ids.value("tmdb").toInt();
    QString query;
    // Anime: the AniList or MyAnimeList entry already linked.
    if (media == QLatin1String("anime")) {
        const auto links = extra.value("links").toObject();
        const auto anilist = links.value("anilist").toObject().value("id").toVariant().toString();
        const auto mal = links.value("mal").toObject().value("id").toVariant().toString();
        if (!mal.isEmpty() && mal != QLatin1String("0"))
            query = QStringLiteral("mal=") + encoded(mal);
        else if (!anilist.isEmpty() && anilist != QLatin1String("0"))
            query = QStringLiteral("anilist=") + encoded(anilist);
        else
            return {};
    } else if (media != QLatin1String("show") && media != QLatin1String("movie"))
        return {};
    else if (imdb.startsWith(QLatin1String("tt")))
        query = QStringLiteral("imdb=") + encoded(imdb);
    else if (tmdb > 0)
        query = QStringLiteral("tmdb=%1&type=%2").arg(tmdb).arg(media == QLatin1String("movie") ? "movie" : "show");
    else
        return {};
    const auto response = simklCall("GET", QStringLiteral("/search/id?%1&client_id=%2").arg(query, kSimklId));
    if (!response.ok())
        return {};
    for (const auto &value : response.json().array()) {
        const auto m = value.toObject();
        const auto type = m.value("type").toString();
        if (media == QLatin1String("movie") ? type != QLatin1String("movie") : type == QLatin1String("movie"))
            continue;
        const auto simkl = m.value("ids").toObject().value("simkl").toInteger();
        if (simkl > 0)
            return simkl;
    }
    return {};
}

void simklPush(const QVariant &id, const QString &media, int progress, int season) {
    if (account(QStringLiteral("simkl")).isEmpty())
        return;
    const QJsonObject ids{{"simkl", id.toLongLong()}};
    if (media == QLatin1String("movie")) {
        simklCall("POST", QStringLiteral("/sync/history"), QJsonObject{{"movies", QJsonArray{QJsonObject{{"ids", ids}}}}});
        simklCall("POST", QStringLiteral("/sync/add-to-list"), QJsonObject{{"movies", QJsonArray{QJsonObject{{"ids", ids}, {"to", "completed"}}}}});
        return;
    }
    // Simkl keeps watched episodes, not a number: send the ones up to here
    // (it ignores those it has). A show's season is its own; anime count
    // through one season.
    QJsonArray episodes;
    for (int n = 1; n <= std::min(progress, 2000); ++n)
        episodes.append(QJsonObject{{"number", n}});
    const int number = media == QLatin1String("show") ? std::clamp(season, 1, 99) : 1;
    simklCall("POST", QStringLiteral("/sync/history"),
              QJsonObject{{"shows", QJsonArray{QJsonObject{{"ids", ids}, {"seasons", QJsonArray{QJsonObject{{"number", number}, {"episodes", episodes}}}}}}}});
    simklCall("POST", QStringLiteral("/sync/add-to-list"), QJsonObject{{"shows", QJsonArray{QJsonObject{{"ids", ids}, {"to", "watching"}}}}});
}

// (Of the show as a whole: Simkl has no scores for a season.)
bool simklRate(const QVariant &id, const QString &media, int score) {
    QJsonObject entry{{"ids", QJsonObject{{"simkl", id.toLongLong()}}}};
    if (score > 0)
        entry.insert("rating", score);
    return simklCall("POST", score > 0 ? QStringLiteral("/sync/ratings") : QStringLiteral("/sync/ratings/remove"),
                     QJsonObject{{media == QLatin1String("movie") ? "movies" : "shows", QJsonArray{entry}}}).ok();
}

// -------------------------------------------------------------- NovelList

// NovelList (novellist.co), web novels (#42). Its API answers on its own
// host (the one its OpenAPI document names), not the site's. Search is
// public; a reading list takes the JWT the site's sign-in cookie carries.
Response novelListCall(const QByteArray &method, const QString &path, const QJsonValue &body = {}) {
    Headers headers{{"Accept", "application/json"}, {"User-Agent", userAgent()}};
    if (const auto token = account(QStringLiteral("novellist")).value("token").toString(); !token.isEmpty())
        headers.append({"Authorization", "Bearer " + token.toUtf8()});
    const auto response = call(method, kNovelListApi + path, headers, body);
    if (response.status == 401)
        throw signedOut(QStringLiteral("NovelList"));
    return response;
}

QVariantList novelListSearch(const QString &, const QString &title) {
    const auto response = novelListCall("POST", QStringLiteral("/novels/filter"),
                                        QJsonObject{{"title_search_query", title.left(80)},
                                                    {"page", 1},
                                                    {"sort_order", "MOST_TRENDING"},
                                                    {"language", "UNKNOWN"},
                                                    {"label_ids", QJsonArray()},
                                                    {"excluded_label_ids", QJsonArray()}});
    if (!response.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("NovelList")).arg(response.status), response.status);
    QVariantList out;
    for (const auto &value : response.json().array()) {
        const auto n = value.toObject();
        QStringList titles{n.value("english_title").toString(), n.value("raw_title").toString()};
        for (const auto &t : n.value("alternate_titles").toArray())
            titles.append(t.toString());
        titles = cleanTitles(titles);
        if (titles.isEmpty())
            titles.append(n.value("slug").toString());
        out.append(QVariantMap{{"id", n.value("id").toString()},
                               {"title", titles.value(0)},
                               {"titles", titles},
                               {"detail", n.value("status").toString()},
                               {"cover", n.value("cover_image_link").toString()},
                               {"total", n.value("chapter_count").toInt()},
                               {"slug", n.value("slug").toString()}});
    }
    return out;
}

void novelListPush(const QVariant &id, const QString &, int progress, int) {
    if (account(QStringLiteral("novellist")).isEmpty())
        return;
    const auto path = QStringLiteral("/users/current/reading-list/") + encoded(id.toString());
    const auto current = novelListCall("GET", path);
    if (!current.ok() && current.status != 404)
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("NovelList")).arg(current.status), current.status);
    const auto entry = current.ok() ? json(current) : QJsonObject();
    if (entry.value("chapter_count").toInt() >= progress)
        return;
    const auto novel = novelListCall("GET", QStringLiteral("/novels/") + encoded(id.toString()));
    const auto status = novelListStatus(entry.value("status").toString(), novel.ok() ? json(novel) : QJsonObject(), progress);
    // The chapter count goes on every write: a body without it sets the
    // progress back to 0. The rating and note are left out, so they stay.
    const auto written = novelListCall("PUT", path, QJsonObject{{"chapter_count", progress}, {"status", status}});
    if (!written.ok())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("NovelList")).arg(written.status), written.status);
}

Standings novelListProgress(const QStringList &ids, const QString &) {
    Standings out;
    for (const auto &id : ids.first(std::min<qsizetype>(ids.size(), kOneByOne))) {
        if (CancelScope::cancelled())
            break;
        const auto entry = novelListCall("GET", QStringLiteral("/users/current/reading-list/") + encoded(id));
        if (entry.ok())
            out.insert(id, {json(entry).value("chapter_count").toInt(), 0});
        else if (entry.status != 404)
            throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("NovelList")).arg(entry.status), entry.status);
    }
    return out;
}

// The JWT in the site's sign-in cookie: "novellist" (split into
// "novellist.0", "novellist.1"… once it is long) holds "base64-" and a
// URL-safe base64 session, whose access_token is the JWT. Its refresh
// token is not kept.
QString novelListTokenFromCookies() {
    QByteArray whole;
    QMap<int, QByteArray> chunks;
    for (const auto &cookie : CookieJar::shared().cookiesForUrl(QUrl(kNovelListSite + QStringLiteral("/")))) {
        const auto name = cookie.name();
        if (name == "novellist")
            whole = cookie.value();
        else if (name.startsWith("novellist.")) {
            bool valid = false;
            const auto part = name.mid(10).toInt(&valid);
            if (valid && part >= 0) chunks.insert(part, cookie.value());
        }
    }
    QByteArray joined = whole;
    if (joined.isEmpty()) {
        for (int i = 0; i < chunks.size(); ++i) {
            if (!chunks.contains(i)) return {};
            joined += chunks.value(i);
        }
    }
    joined = QByteArray::fromPercentEncoding(joined);
    const auto at = joined.indexOf("base64-");
    if (at < 0)
        return {};
    const auto session = QByteArray::fromBase64(joined.mid(at + 7), QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    return QJsonDocument::fromJson(session).object().value("access_token").toString();
}

// ----------------------------------------------------------- Novel Updates

// Novel Updates (novelupdates.com), web novels. It has no API: its reading
// list is asked the way its own pages do (core/NovelUpdates.h), with the
// cookies of a sign-in on its page inside SCANCORE.
const QString kNovelUpdates = QStringLiteral("https://www.novelupdates.com");
QMutex g_novelUpdatesMutex;

QByteArray novelUpdatesAsk(const QString &path, const novelupdates::Account::Form &form) {
    Request request;
    request.url = QUrl(kNovelUpdates + path);
    request.ownCookies = true;
    request.headers = {{"Accept", "text/html"},
                       {"User-Agent", "SCANCORE (+https://scancore.onl/)"},
                       {"Cookie", account(QStringLiteral("novelupdates")).value("cookies").toString().toUtf8()}};
    if (!form.isEmpty()) {
        QUrlQuery query;
        for (const auto &[name, value] : form)
            query.addQueryItem(name, value);
        request.method = "POST";
        request.body = query.toString(QUrl::FullyEncoded).toUtf8();
        request.headers.append(std::pair<QByteArray, QByteArray>("Content-Type", "application/x-www-form-urlencoded"));
    }
    const auto response = Http::send(request);
    if (!response.ok())
        throw Error(QObject::tr("%1 is unavailable right now (%2).").arg(QStringLiteral("Novel Updates")).arg(response.status), response.status);
    return response.body;
}

// The account signed in now, with what it was asked lately. (Under the mutex.)
novelupdates::Account &novelUpdates(bool anew = false) {
    static std::unique_ptr<novelupdates::Account> account;
    if (!account || anew)
        account = std::make_unique<novelupdates::Account>(novelUpdatesAsk);
    return *account;
}

QVariantList novelUpdatesSearch(const QString &, const QString &title) {
    QVariantList out;
    for (const auto &entry : catalogue::byKey(QStringLiteral("novelupdates"))->search(QStringLiteral("novel"), title, true, {})) {
        bool numbered = false;
        // (Its address where the page gave no number: no use here.)
        if (entry.id.toLongLong(&numbered); !numbered)
            continue;
        out.append(QVariantMap{{"id", entry.id}, {"title", entry.title}, {"titles", cleanTitles(entry.titles)}, {"cover", entry.cover}});
    }
    return out;
}

// A novel opened from its catalogue says which one it is.
QVariant novelUpdatesLookup(const QJsonObject &extra, const QString &) {
    const auto id = extra.value("catalogId").toVariant().toString();
    bool numbered = false;
    id.toLongLong(&numbered);
    return numbered && extra.value("catalog").toString() == QLatin1String("novelupdates") ? QVariant(id) : QVariant();
}

void novelUpdatesPush(const QVariant &id, const QString &, int progress, int) {
    if (account(QStringLiteral("novelupdates")).isEmpty())
        return;
    QMutexLocker lock(&g_novelUpdatesMutex);
    novelUpdates().read(id.toLongLong(), progress);
}

Standings novelUpdatesProgress(const QStringList &ids, const QString &) {
    QList<qint64> series;
    for (const auto &id : ids)
        series.append(id.toLongLong());
    QMutexLocker lock(&g_novelUpdatesMutex);
    const auto found = novelUpdates().standings(series);
    Standings out;
    for (auto it = found.cbegin(); it != found.cend(); ++it)
        out.insert(QString::number(it.key()), {it.value(), 0});
    return out;
}

// Signed in on the site inside SCANCORE: the cookies that say so are kept
// with the account and leave those every request and extension can use.
QVariantMap novelUpdatesSignIn() {
    const auto key = QStringLiteral("novelupdates");
    auto &jar = CookieJar::shared();
    QByteArrayList kept;
    QString name;
    for (const auto &cookie : jar.cookiesForUrl(QUrl(kNovelUpdates + QStringLiteral("/wp-admin/")))) {
        const bool signedIn = cookie.name().startsWith("wordpress_logged_in_");
        if (!signedIn && !cookie.name().startsWith("wordpress_sec_"))
            continue;
        if (signedIn)
            name = novelupdates::nameIn(cookie.value());
        kept.append(cookie.toRawForm(QNetworkCookie::NameAndValueOnly));
        jar.deleteCookie(cookie);
    }
    jar.save();
    if (name.isEmpty())
        throw Error(QStringLiteral("Sign in to Novel Updates on the page that opened first."));
    const auto before = account(key);
    QMutexLocker lock(&g_novelUpdatesMutex);
    setAccount(key, {{"cookies", QString::fromUtf8(kept.join("; "))}});
    try {
        novelUpdates(true).signedIn();
    } catch (const Error &e) {
        setAccount(key, before);
        if (e.status() != 401)
            throw;
        throw Error(QObject::tr("%1 did not accept that sign-in.").arg(QStringLiteral("Novel Updates")));
    }
    setAccount(key, {{"cookies", QString::fromUtf8(kept.join("; "))}, {"name", name}});
    return {{"name", name}};
}

} // namespace

const QList<Service> &services() {
    static const QList<Service> list = [] {
    QList<Service> list{
        {QStringLiteral("kitsu"), QStringLiteral("Kitsu"), {"comic", "novel", "anime"}, [] { return true; }, kitsuSearch, kitsuPush},
        {QStringLiteral("mangaupdates"), QStringLiteral("MangaUpdates"), {"comic", "novel"}, [] { return true; }, muSearch, muPush},
        {QStringLiteral("shikimori"), QStringLiteral("Shikimori"), {"comic", "novel", "anime"},
         [] { return !kShikimoriId.isEmpty() && !kShikimoriSecret.isEmpty(); }, shikimoriSearch, shikimoriPush},
        {QStringLiteral("bangumi"), QStringLiteral("Bangumi"), {"comic", "novel", "anime"}, [] { return true; }, bangumiSearch, bangumiPush},
        {QStringLiteral("simkl"), QStringLiteral("Simkl"), {"anime", "show", "movie"}, [] { return !kSimklId.isEmpty(); }, simklSearch, simklPush},
        {QStringLiteral("novellist"), QStringLiteral("NovelList"), {"novel"}, [] { return true; }, novelListSearch, novelListPush},
        {QStringLiteral("novelupdates"), QStringLiteral("Novel Updates"), {"novel"},
         [] {
#if defined(Q_OS_ANDROID) || defined(SCANCORE_HAVE_WEBENGINE) || defined(SCANCORE_HAVE_NATIVE_BROWSER)
             return true;
#else
             // Signing in takes a browser inside SCANCORE.
             return false;
#endif
         },
         novelUpdatesSearch, novelUpdatesPush},
        {QStringLiteral("mangabaka"), QStringLiteral("MangaBaka"), {"comic", "novel"}, [] { return true; }, mangabakaSearch, mangabakaPush},
    };
    for (auto &s : list) {
        if (s.key == QLatin1String("simkl"))
            s.lookup = simklLookup;
        else if (s.key == QLatin1String("mangabaka"))
            s.lookup = mangabakaLookup;
        else if (s.key == QLatin1String("novelupdates"))
            s.lookup = novelUpdatesLookup;
        s.standings = s.key == QLatin1String("kitsu")          ? kitsuProgress
                      : s.key == QLatin1String("mangaupdates") ? muProgress
                      : s.key == QLatin1String("shikimori")    ? shikimoriProgress
                      : s.key == QLatin1String("bangumi")      ? bangumiProgress
                      : s.key == QLatin1String("novellist")    ? novelListProgress
                      : s.key == QLatin1String("novelupdates") ? novelUpdatesProgress
                      : s.key == QLatin1String("mangabaka")    ? mangabakaProgress
                                                               : nullptr;
        s.rate = s.key == QLatin1String("kitsu")          ? kitsuRate
                 : s.key == QLatin1String("mangaupdates") ? muRate
                 : s.key == QLatin1String("shikimori")    ? shikimoriRate
                 : s.key == QLatin1String("bangumi")      ? bangumiRate
                 : s.key == QLatin1String("simkl")        ? simklRate
                                                          : nullptr;
    }
    return list;
    }();
    return list;
}

QList<Service> allServices() {
    auto out = services();
    for (const auto &server : servers::load()) {
        if (server.kind != QLatin1String("komga") && server.kind != QLatin1String("kavita"))
            continue;
        Service s;
        s.key = QStringLiteral("server-") + server.id;
        s.label = server.label + (server.kind == QLatin1String("komga") ? QStringLiteral(" (Komga)") : QStringLiteral(" (Kavita)"));
        s.media = {QStringLiteral("comic")};
        s.available = [] { return true; };
        s.search = [server](const QString &, const QString &title) { return servers::trackerSearch(server, title); };
        s.push = [server](const QVariant &id, const QString &, int progress, int) { servers::trackerPush(server, id, progress); };
        s.own = true;
        out.append(s);
    }
    return out;
}

std::optional<Service> service(const QString &key) {
    for (const auto &s : allServices())
        if (s.key == key)
            return s;
    return std::nullopt;
}

QVariantMap passwordSignIn(const QString &key, const QString &user, const QString &password) {
    if (user.trimmed().isEmpty() || password.isEmpty())
        throw Error(QObject::tr("Enter your user name and password."));
    if (key == QLatin1String("kitsu"))
        return kitsuSignIn(user.trimmed(), password);
    if (key == QLatin1String("mangaupdates"))
        return muSignIn(user.trimmed(), password);
    throw Error(QStringLiteral("Unknown service."));
}

QVariantMap tokenSignIn(const QString &key, const QString &pasted) {
    if (key == QLatin1String("novellist")) {
        // Signed in on the site inside SCANCORE: its cookie has the token.
        auto token = pasted.trimmed();
        if (token.startsWith(QLatin1String("Bearer "), Qt::CaseInsensitive))
            token = token.mid(7).trimmed();
        if (token.isEmpty())
            token = novelListTokenFromCookies();
        if (token.isEmpty())
            throw Error(QStringLiteral("Sign in to NovelList on the page that opened first."));
        setAccount(key, {{"token", token}});
        const auto response = novelListCall("GET", QStringLiteral("/users/current"));
        if (!response.ok()) {
            setAccount(key, {});
            throw Error(QObject::tr("%1 did not accept that sign-in.").arg(QStringLiteral("NovelList")));
        }
        const auto name = json(response).value("username").toString();
        setAccount(key, {{"token", token}, {"name", name.isEmpty() ? QStringLiteral("NovelList") : name}});
        return {{"name", name}};
    }
    if (key == QLatin1String("novelupdates"))
        return novelUpdatesSignIn();
    if (key == QLatin1String("mangabaka"))
        return mangabakaSignIn(pasted);
    const auto token = pasted.trimmed();
    if (key != QLatin1String("bangumi"))
        throw Error(QStringLiteral("Unknown service."));
    if (token.isEmpty())
        throw Error(QObject::tr("Paste the token %1 showed.").arg(QStringLiteral("Bangumi")));
    setAccount(key, {{"token", token}});
    const auto response = bangumiCall("GET", QStringLiteral("/v0/me"));
    if (!response.ok()) {
        setAccount(key, {});
        throw Error(QObject::tr("%1 did not accept that token.").arg(QStringLiteral("Bangumi")));
    }
    const auto me = json(response);
    const auto name = me.value("nickname").toString(me.value("username").toString());
    setAccount(key, {{"token", token},
                     {"user", me.value("username").toString(QString::number(me.value("id").toInt()))},
                     {"name", name},
                     {"avatar", me.value("avatar").toObject().value("medium").toString()}});
    return {{"name", name}};
}

bool mangabakaOAuth() { return !kMangaBakaId.isEmpty(); }

QString mangabakaAuthorizeUrl(const QString &redirect, const QString &state, const QString &challenge) {
    QUrl url(kMangaBakaAuth + QStringLiteral("/authorize"));
    url.setQuery(QUrlQuery{{"response_type", "code"},
                           {"client_id", kMangaBakaId},
                           {"redirect_uri", redirect},
                           {"scope", "openid profile library.read library.write offline_access"},
                           {"state", state},
                           {"code_challenge", challenge},
                           {"code_challenge_method", "S256"}});
    return url.toString(QUrl::FullyEncoded);
}

QVariantMap mangabakaCode(const QString &code, const QString &redirect, const QString &verifier) {
    const auto response = Http::postForm(QUrl(kMangaBakaAuth + QStringLiteral("/token")),
                                         {{"grant_type", "authorization_code"},
                                          {"client_id", kMangaBakaId},
                                          {"code", code},
                                          {"redirect_uri", redirect},
                                          {"code_verifier", verifier}},
                                         {{"Accept", "application/json"}, {"User-Agent", userAgent()}});
    if (!response.ok())
        throw Error(QObject::tr("%1 did not accept the sign-in (%2).").arg(QStringLiteral("MangaBaka")).arg(response.status));
    const auto token = json(response);
    if (!token.value("scope").toString().isEmpty() && !token.value("scope").toString().contains(QLatin1String("library.write")))
        throw Error(QObject::tr("SCANCORE needs permission to update your %1 library. Connect again and allow it.").arg(QStringLiteral("MangaBaka")));
    setAccount(QStringLiteral("mangabaka"), {});
    saveMangaBaka(token);
    const auto me = json(mangabakaCall("GET", QStringLiteral("/v1/my/profile"))).value("data").toObject();
    auto a = account(QStringLiteral("mangabaka"));
    a.insert("name", me.value("preferred_username").toString(me.value("nickname").toString(QStringLiteral("MangaBaka"))));
    a.insert("avatar", me.value("picture").toString());
    setAccount(QStringLiteral("mangabaka"), a);
    return {{"name", a.value("name")}};
}

QString shikimoriAuthorizeUrl(const QString &redirect, const QString &state) {
    QUrl url(kShikimori + QStringLiteral("/oauth/authorize"));
    url.setQuery(QUrlQuery{{"client_id", kShikimoriId},
                           {"redirect_uri", redirect},
                           {"response_type", "code"},
                           {"scope", "user_rates"},
                           {"state", state}});
    return url.toString(QUrl::FullyEncoded);
}

QVariantMap shikimoriCode(const QString &code, const QString &redirect) {
    const auto response = Http::postForm(QUrl(kShikimori + QStringLiteral("/oauth/token")),
                                         {{"grant_type", "authorization_code"},
                                          {"client_id", kShikimoriId},
                                          {"client_secret", kShikimoriSecret},
                                          {"code", code},
                                          {"redirect_uri", redirect}},
                                         {{"User-Agent", userAgent()}});
    if (!response.ok())
        throw Error(QObject::tr("%1 did not accept the sign-in (%2).").arg(QStringLiteral("Shikimori")).arg(response.status));
    setAccount(QStringLiteral("shikimori"), {});
    saveShikimori(json(response));
    const auto me = json(shikimoriCall("GET", QStringLiteral("/users/whoami")));
    auto a = account(QStringLiteral("shikimori"));
    a.insert("userId", QString::number(me.value("id").toInteger()));
    a.insert("name", me.value("nickname").toString());
    a.insert("avatar", me.value("avatar").toString());
    setAccount(QStringLiteral("shikimori"), a);
    return {{"name", a.value("name")}};
}

QVariantMap simklPin() {
    const auto response = simklCall("GET", QStringLiteral("/oauth/pin?client_id=%1").arg(kSimklId));
    const auto j = json(response);
    if (!response.ok() || j.value("user_code").toString().isEmpty())
        throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("Simkl")).arg(response.status), response.status);
    return {{"code", j.value("user_code").toString()},
            {"url", j.value("verification_url").toString(QStringLiteral("https://simkl.com/pin"))},
            {"seconds", j.value("expires_in").toInt(900)},
            {"interval", j.value("interval").toInt(5)}};
}

QVariantMap simklWait(const QString &userCode, int seconds, int interval) {
    const qint64 until = Database::now() + std::clamp(seconds, 60, 1800);
    interval = std::clamp(interval, 2, 30);
    while (Database::now() < until) {
        for (int i = 0; i < interval * 4; ++i) {
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            QThread::msleep(250);
        }
        const auto response = simklCall("GET", QStringLiteral("/oauth/pin/%1?client_id=%2").arg(encoded(userCode), kSimklId));
        const auto token = json(response).value("access_token").toString();
        if (token.isEmpty())
            continue;
        setAccount(QStringLiteral("simkl"), {{"token", token}});
        const auto me = json(simklCall("GET", QStringLiteral("/users/settings"))).value("user").toObject();
        setAccount(QStringLiteral("simkl"), {{"token", token}, {"name", me.value("name").toString()}, {"avatar", me.value("avatar").toString()}});
        return {{"name", me.value("name").toString()}};
    }
    throw Error(QObject::tr("The Simkl code ran out. Connect again."));
}

void update(const Service &s, const QString &seriesId, const QString &media, const QString &title, int progress) {
    if ((!s.own && account(s.key).isEmpty()) || !s.media.contains(media) || !s.available())
        return;
    // Read from that server itself: its chapters are marked read there
    // directly (servers::chapterRead).
    if (s.own && seriesId.section(QLatin1Char(':'), 1, 1) == s.key)
        return;
    // A show's season is its own entry on no tracker: the show is, with the
    // season beside the episode.
    const bool show = media == QLatin1String("show");
    const int season = show ? seasonOf(seriesId, title) : 0;
    auto id = allLinks().value(seriesId).toMap().value(s.key).toMap().value("id");
    if (!hasId(id) && s.lookup) {
        // Straight from the ids the series carries (IMDb, TMDB).
        auto known = seriesExtra(seriesId);
        known.insert("links", QJsonObject::fromVariantMap(allLinks().value(seriesId).toMap()));
        id = s.lookup(known, media);
        if (hasId(id))
            saveLink(seriesId, s.key, id, title);
    }
    if (!hasId(id)) {
        if (missedRecently(seriesId, s.key))
            return;
        auto names = lookupTitles(seriesId, title);
        if (show)
            for (auto &name : names)
                name = catalogue::tmdb::titleWithoutSeason(name);
        names.removeDuplicates();
        const auto match = matchByTitles([&](const QString &t) { return s.search(media, t); }, names);
        saveMiss(seriesId, s.key, match.isEmpty());
        if (match.isEmpty())
            return;
        id = match.value("id");
        saveLink(seriesId, s.key, id, match.value("title").toString());
    }
    s.push(id, media, progress, season);
}

namespace {

// The ids Simkl can find a series by: its link, then what the series carries.
QJsonObject simklIds(const QString &seriesId) {
    QJsonObject ids;
    const auto linked = allLinks().value(seriesId).toMap().value(QStringLiteral("simkl")).toMap().value("id");
    if (hasId(linked))
        ids.insert("simkl", linked.toLongLong());
    const auto extra = seriesExtra(seriesId);
    const auto external = extra.value("externalIds").toObject();
    if (const auto imdb = external.value("imdb").toString(); imdb.startsWith(QLatin1String("tt")))
        ids.insert("imdb", imdb);
    if (const int tmdb = external.value("tmdb").toInt(); tmdb > 0)
        ids.insert("tmdb", tmdb);
    if (const int anilist = anilistIdOf(seriesId); anilist > 0)
        ids.insert("anilist", QString::number(anilist));
    if (const int mal = extra.value("mal").toInt(); mal > 0)
        ids.insert("mal", QString::number(mal));
    return ids;
}

} // namespace

void simklScrobble(const QString &seriesId, const QString &action, double percent, int episode) {
    static const QStringList actions{QStringLiteral("start"), QStringLiteral("pause"), QStringLiteral("stop")};
    if (account(QStringLiteral("simkl")).isEmpty() || kSimklId.isEmpty() || !actions.contains(action))
        return;
    const auto row = Database::one(QStringLiteral("SELECT media, title FROM series WHERE id = ?"), {seriesId});
    const auto kind = mediaOf(seriesId, row.value("media").toString());
    const auto ids = simklIds(seriesId);
    if (ids.isEmpty() || (kind != QLatin1String("anime") && kind != QLatin1String("show") && kind != QLatin1String("movie")))
        return;
    QJsonObject body{{"progress", std::round(std::clamp(percent, 0.0, 100.0) * 100) / 100}};
    if (kind == QLatin1String("movie"))
        body.insert("movie", QJsonObject{{"ids", ids}});
    else {
        QJsonObject at{{"number", std::max(1, episode)}};
        if (kind == QLatin1String("show"))
            at.insert("season", seasonOf(seriesId, row.value("title").toString()));
        body.insert(kind == QLatin1String("show") ? QStringLiteral("show") : QStringLiteral("anime"), QJsonObject{{"ids", ids}});
        body.insert("episode", at);
    }
    try {
        const auto response = simklCall("POST", QStringLiteral("/scrobble/%1?client_id=%2").arg(action, kSimklId), body);
        if (response.status >= 400 && response.status != 409)
            qInfo("Simkl: %s answered %d", qPrintable(action), response.status);
    } catch (const Error &e) {
        qWarning().noquote() << "Simkl:" << e.message();
    }
}

QVariantList mangabakaLibrary() {
    if (account(QStringLiteral("mangabaka")).isEmpty())
        throw Error(QObject::tr("Connect MangaBaka first."));
    QVariantList out;
    for (int page = 1; page <= 200 && !CancelScope::cancelled(); ++page) {
        const auto response = mangabakaCall("GET", QStringLiteral("/v2/my/library?limit=100&page=%1").arg(page));
        if (!response.ok())
            throw Error(QObject::tr("%1 answered %2.").arg(QStringLiteral("MangaBaka")).arg(response.status), response.status);
        const auto body = json(response);
        for (const auto &value : body.value("data").toArray()) {
            const auto entry = value.toObject().value("entry").toObject();
            const auto series = value.toObject().value("series").toObject();
            auto item = mangabakaTitle(series);
            if (item.value("id").toInt() <= 0)
                continue;
            const auto source = series.value("source").toObject();
            item.insert("media", series.value("type").toString() == QLatin1String("novel") ? QStringLiteral("novel") : QStringLiteral("comic"));
            item.insert("state", entry.value("state").toString());
            item.insert("progress", int(entry.value("progress_chapter").toVariant().toDouble()));
            item.insert("anilist", source.value("anilist").toObject().value("id").toInt());
            item.insert("mal", source.value("my_anime_list").toObject().value("id").toInt());
            item.insert("updatedAt", entry.value("updated_at").toString());
            out.append(item);
        }
        if (body.value("pagination").toObject().value("next").toString().isEmpty())
            break;
    }
    return out;
}

int simklPull() {
    if (account(QStringLiteral("simkl")).isEmpty() || kSimklId.isEmpty())
        return 0;
    const auto activities = json(simklCall("GET", QStringLiteral("/sync/activities?client_id=") + kSimklId));
    const auto stamp = activities.value("all").toString();
    const auto last = Database::pref(QStringLiteral("simkl.pulledAt")).toString();
    if (stamp.isEmpty() || stamp == last)
        return 0;
    // The library's videos, by every id Simkl might give back.
    QHash<QString, QStringList> byId;
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT s.id FROM library l JOIN series s ON s.id = l.series_id WHERE s.media = 'anime'"))) {
        const auto seriesId = value.toMap().value("id").toString();
        const auto ids = simklIds(seriesId);
        for (auto it = ids.begin(); it != ids.end(); ++it)
            byId[it.key() + QLatin1Char(':') + it.value().toVariant().toString()].append(seriesId);
    }
    if (byId.isEmpty())
        return 0;
    int changed = 0;
    for (const char *type : {"shows", "anime", "movies"}) {
        auto path = QStringLiteral("/sync/all-items/%1?extended=full&client_id=%2").arg(QLatin1String(type), kSimklId);
        if (!last.isEmpty())
            path += QStringLiteral("&date_from=") + encoded(last);
        const auto page = json(simklCall("GET", path));
        for (const auto &value : page.value(QLatin1String(type)).toArray()) {
            const auto item = value.toObject();
            const auto media = item.value(item.contains("movie") ? "movie" : item.contains("anime") ? "anime" : "show").toObject();
            const auto remote = media.value("ids").toObject();
            QSet<QString> matched;
            for (auto it = remote.begin(); it != remote.end(); ++it)
                for (const auto &id : byId.value(it.key() + QLatin1Char(':') + it.value().toVariant().toString()))
                    matched.insert(id);
            for (const auto &seriesId : matched) {
                const auto title = Database::scalar(QStringLiteral("SELECT title FROM series WHERE id = ?"), {seriesId}).toString();
                const auto kind = mediaOf(seriesId, QStringLiteral("anime"));
                // Episode numbers watched there: a show's own season, or every
                // season of an anime entry.
                QSet<int> watched;
                const bool film = kind == QLatin1String("movie");
                const int season = kind == QLatin1String("show") ? seasonOf(seriesId, title) : 0;
                for (const auto &s : item.value("seasons").toArray())
                    if (season == 0 || s.toObject().value("number").toInt() == season)
                        for (const auto &e : s.toObject().value("episodes").toArray())
                            watched.insert(e.toObject().value("number").toInt());
                if (film && item.value("status").toString() != QLatin1String("completed"))
                    continue;
                QSet<QString> done;
                for (const auto &r : Database::query(QStringLiteral("SELECT unit_key FROM progress WHERE series_id = ? AND completed = 1"), {seriesId}))
                    done.insert(r.toMap().value("unit_key").toString());
                int marked = 0;
                Database::transaction([&] {
                    for (const auto &u : Library::cachedUnits(seriesId)) {
                        const auto unit = u.toMap();
                        if (unit.value("removed").toBool() || done.contains(unit.value("key").toString()))
                            continue;
                        const int number = int(unit.value("number").toString().toDouble());
                        if (!film && !watched.contains(number))
                            continue;
                        Database::query(QStringLiteral(R"(
                            INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, percent, completed, updated_at)
                            VALUES(?, ?, ?, ?, ?, 1, 1, ?)
                            ON CONFLICT(series_id, unit_key) DO UPDATE SET completed = 1, percent = 1
                        )"), {seriesId, unit.value("key").toString(), unit.value("title").toString(), unit.value("number").toString(),
                               unit.value("url").toString(), Database::now() - 1});
                        ++marked;
                        if (film)
                            break;
                    }
                });
                if (marked > 0)
                    ++changed;
            }
        }
    }
    Database::setPref(QStringLiteral("simkl.pulledAt"), stamp);
    if (changed > 0)
        QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); });
    return changed;
}

} // namespace sc::tracking
