#pragma once

#include "core/Http.h"
#include <QJsonArray>
#include <QJsonObject>
#include <QRegularExpression>
#include <QVariantMap>
#include <QMutex>
#include <QMutexLocker>

namespace sc::soundcloud {

// Authorized development sessions only. Never put a client secret in a build.
inline QMutex sessionLock;
inline QByteArray session;
inline QByteArray token() {
    QMutexLocker lock(&sessionLock);
    return session.isEmpty() ? qgetenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN").trimmed() : session;
}
inline void setToken(const QByteArray &value) {
    QMutexLocker lock(&sessionLock);
    session = value;
}
inline QUrl broker() {
#ifdef SCANCORE_SOUNDCLOUD_ORIGIN
    const QUrl url(QStringLiteral(SCANCORE_SOUNDCLOUD_ORIGIN));
#else
    const QUrl url(qEnvironmentVariable("SCANCORE_SOUNDCLOUD_ORIGIN"));
#endif
    if (url.scheme() != "https" || url.host().isEmpty() || !url.userInfo().isEmpty()
        || url.hasQuery() || url.hasFragment() || (!url.path().isEmpty() && url.path() != "/"))
        return {};
    return url;
}

inline bool trusted(const QUrl &url, const QString &domain) {
    return url.isValid() && url.scheme() == "https" && url.port() == -1 && url.userInfo().isEmpty()
        && (url.host() == domain || url.host().endsWith("." + domain));
}

inline QJsonDocument fetch(const QUrl &url, const QByteArray &auth = token()) {
    if (auth.isEmpty() || auth.contains('\r') || auth.contains('\n'))
        throw Error(QStringLiteral("SoundCloud access is unavailable."));
    Request req;
    req.url = url;
    req.headers = {{"Accept", "application/json"}, {"Authorization", "OAuth " + auth}};
    req.guard = [url](const QUrl &dest) {
        return dest == url ? QString() : QStringLiteral("Unexpected redirect from SoundCloud.");
    };
    const auto response = Http::send(req);
    if (response.status == 429) throw Error(QStringLiteral("SoundCloud request limit reached. Try again later."));
    if (response.status == 401) throw Error(QStringLiteral("SoundCloud access expired."));
    if (!response.ok()) throw Error(QStringLiteral("SoundCloud could not provide this content."));
    return response.json();
}

inline bool validUrn(const QString &urn) {
    static const QRegularExpression pattern(QStringLiteral("^soundcloud:tracks:[1-9][0-9]{0,19}$"));
    return pattern.match(urn).hasMatch();
}

inline QVariantList tracksOf(const QJsonDocument &doc) {
    const auto tracks = doc.isArray() ? doc.array() : doc.object().value("collection").toArray();
    QVariantList out;
    for (const auto &v : tracks) {
        const auto track = v.toObject();
        const auto urn = track.value("urn").toString();
        const auto artist = track.value("user").toObject().value("username").toString();
        const auto title = track.value("title").toString();
        const QUrl link(track.value("permalink_url").toString());
        if (!validUrn(urn) || artist.isEmpty() || title.isEmpty() || !trusted(link, "soundcloud.com")
            || track.value("access").toString() != "playable" || track.value("sharing").toString() != "public"
            || !track.value("streamable").toBool())
            continue;
        const QUrl image(track.value("artwork_url").toString());
        out.append(QVariantMap{{"source", ":soundcloud"}, {"sourceName", "SoundCloud"}, {"label", "SoundCloud"},
                              {"id", urn}, {"title", title}, {"artists", QStringList{artist}},
                              {"artistId", track.value("user").toObject().value("urn").toString()},
                              {"genre", track.value("genre").toString()}, {"published", track.value("created_at").toString()},
                              {"description", track.value("description").toString().left(2000)},
                              {"duration", track.value("duration").toDouble() / 1000.0},
                              {"cover", trusted(image, "sndcdn.com") ? image.toString() : QString()},
                              {"permalink", link.toString()}});
    }
    return out;
}

inline QVariantList search(const QString &query) {
    if (query.isEmpty()) return {};
    return tracksOf(fetch(withQuery(QUrl("https://api.soundcloud.com/tracks"),
                                    {{"q", query}, {"access", "playable"}, {"limit", "50"}})));
}

// Only fixed API routes receive credentials. A public permalink is never an API target.
inline QVariantList browse(const QString &section, const QString &value, bool signedIn) {
    QString path;
    bool artists = false, sets = false, searchTerm = false;
    static const QRegularExpression userId("^soundcloud:users:[1-9][0-9]{0,19}$");
    static const QRegularExpression setId("^soundcloud:playlists:[1-9][0-9]{0,19}$");
    if (section == "artists" || section == "sets") {
        if (value.isEmpty()) return {};
        artists = section == "artists";
        sets = !artists;
        searchTerm = true;
        path = artists ? "/users" : "/playlists";
    } else if ((section == "artist" || section == "releases") && userId.match(value).hasMatch()) {
        sets = section == "releases";
        path = "/users/" + value + (sets ? "/playlists" : "/tracks");
    } else if (section == "set" && setId.match(value).hasMatch()) {
        path = "/playlists/" + value + "/tracks";
    } else if (section == "radio" && validUrn(value)) {
        path = "/tracks/" + value + "/related";
    } else if (signedIn && section == "recent") {
        path = "/me/recently-played/tracks";
    } else if (signedIn && section == "following") {
        path = "/me/followings";
        artists = true;
    } else if (signedIn && section == "feed") {
        path = "/me/followings/tracks";
    } else if (signedIn && (section == "mine" || section == "savedSets")) {
        path = section == "mine" ? "/me/playlists" : "/me/likes/playlists";
        sets = true;
    } else {
        throw Error(QStringLiteral("This SoundCloud collection is unavailable."));
    }
    QUrl url("https://api.soundcloud.com" + path);
    if (searchTerm) url = withQuery(url, {{"q", value}, {"limit", "50"}});
    else if (section != "recent") url = withQuery(url, {{"limit", "50"}});
    const auto doc = fetch(url);
    if (!artists && !sets) return tracksOf(doc);
    const auto rows = doc.isArray() ? doc.array() : doc.object().value("collection").toArray();
    QVariantList result;
    for (const auto &v : rows) {
        const auto row = v.toObject();
        const auto id = row.value("urn").toString();
        const auto name = row.value(artists ? "username" : "title").toString();
        if (name.isEmpty() || !(artists ? userId : setId).match(id).hasMatch()) continue;
        if (sets && row.value("sharing").toString() != "public") continue;
        const QUrl art(row.value(artists ? "avatar_url" : "artwork_url").toString());
        const QUrl link(row.value("permalink_url").toString());
        result.append(QVariantMap{{"kind", artists ? "artist" : "set"}, {"id", id}, {"title", name},
            {"artist", row.value("user").toObject().value("username").toString()},
            {"album", row.value("playlist_type").toString() == "album" || row.value("is_album").toBool()},
            {"cover", trusted(art, "sndcdn.com") ? art.toString() : QString()},
            {"permalink", trusted(link, "soundcloud.com") ? link.toString() : QString()},
            {"description", row.value("description").toString().left(2000)},
            {"count", row.value("track_count").toInt()}, {"followers", row.value("followers_count").toInt()}});
    }
    return result;
}

inline QVariantMap stream(const QString &urn) {
    if (!validUrn(urn)) throw Error(QStringLiteral("Invalid SoundCloud track."));
    const auto data = fetch(QUrl("https://api.soundcloud.com/tracks/" + urn + "/streams")).object();
    for (const auto *key : {"hls_aac_160_url", "hls_aac_96_url"}) {
        const QUrl url(data.value(key).toString());
        if (trusted(url, "soundcloud.cloud") || trusted(url, "sndcdn.com"))
            return {{"url", url.toString(QUrl::FullyEncoded)}, {"headers", QVariantMap{}}};
    }
    throw Error(QStringLiteral("SoundCloud has no playable AAC stream for this track."));
}

} // namespace sc::soundcloud
