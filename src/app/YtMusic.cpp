#include "YtMusic.h"

#include "Lyrics.h"
#include "core/Database.h"
#include "core/Http.h"

#include <QObject>
#include <QCryptographicHash>
#include <QDate>
#include <QDateTime>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QMutex>
#include <QMutexLocker>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSet>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>
#include <cmath>

namespace sc::ytm {

namespace {

// The web app's client, for everything but playback.
const QByteArray kWebAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0";
const QString kWebVersion = QStringLiteral("1.20260707.12.00");
const QString kMusic = QStringLiteral("https://music.youtube.com");
const QString kCharts = QStringLiteral("FEmusic_charts");
// A search's "Videos".
const QString kVideos = QStringLiteral("EgWKAQIQAWoMEA4QChADEAQQCRAF");
// YouTube's visionOS app, for playback: its links need no signature or "n"
// solving and play whole. It needs a visitor id, asked for once.
const QString kVisionVersion = QStringLiteral("1.02");
// The YouTube Music Android app, for timed lyrics.
const QString kAndroidMusicVersion = QStringLiteral("7.27.52");

struct Place {
    QString hl, gl;
};

QMutex sessionLock;
Session session;

Session current() {
    QMutexLocker lock(&sessionLock);
    return session;
}

Place place() {
    const QLocale l = QLocale::system();
    QString hl = QLocale::languageToCode(l.language(), QLocale::ISO639Part1);
    QString gl = QLocale::territoryToCode(l.territory());
    if (hl.isEmpty() || hl == QLatin1String("C"))
        hl = QStringLiteral("en");
    if (gl.size() != 2)
        gl = QStringLiteral("US");
    if (hl == QLatin1String("zh"))
        hl = gl == QLatin1String("TW") || gl == QLatin1String("HK") ? QStringLiteral("zh-TW") : QStringLiteral("zh-CN");
    return {hl, gl};
}

bool youtubeHost(const QUrl &url) {
    const auto host = url.host();
    return url.scheme() == QLatin1String("https")
           && (host == QLatin1String("youtube.com") || host.endsWith(QLatin1String(".youtube.com")));
}

// JSON --------------------------------------------------------------------

QJsonValue dig(QJsonValue v, QStringView path) {
    for (const auto part : path.split(u'.')) {
        bool number = false;
        const int i = part.toInt(&number);
        v = number ? v.toArray().at(i) : v.toObject().value(part);
        if (v.isUndefined())
            break;
    }
    return v;
}

// The first value under `key`, depth first.
QJsonValue find(const QJsonValue &v, const QString &key) {
    if (v.isObject()) {
        const auto o = v.toObject();
        if (o.contains(key))
            return o.value(key);
        for (auto it = o.begin(); it != o.end(); ++it)
            if (it->isObject() || it->isArray())
                if (const auto hit = find(*it, key); !hit.isUndefined())
                    return hit;
    } else if (v.isArray()) {
        for (const auto &x : v.toArray())
            if (const auto hit = find(x, key); !hit.isUndefined())
                return hit;
    }
    return QJsonValue::Undefined;
}

QString text(const QJsonValue &v) {
    const auto o = v.toObject();
    if (o.contains(QLatin1String("simpleText")))
        return o.value(QLatin1String("simpleText")).toString();
    QString out;
    for (const auto &run : o.value(QLatin1String("runs")).toArray())
        out += run.toObject().value(QLatin1String("text")).toString();
    return out;
}

// A picture as big as is useful: square covers asked for at 544 px.
QString bigger(QString url) {
    if (url.startsWith(QLatin1String("//")))
        url.prepend(QStringLiteral("https:"));
    static const QRegularExpression size(QStringLiteral("=w(\\d+)-h(\\d+)"));
    const auto m = size.match(url);
    if (m.hasMatch() && m.captured(1) == m.captured(2) && m.captured(1).toInt() < 544)
        url.replace(m.capturedStart(), m.capturedLength(), QStringLiteral("=w544-h544"));
    return url;
}

QString thumb(const QJsonValue &v) {
    const auto list = find(v, QStringLiteral("thumbnails")).toArray();
    if (list.isEmpty())
        return {};
    return bigger(list.last().toObject().value(QLatin1String("url")).toString());
}

QString hex(double argb) {
    const auto value = static_cast<quint32>(static_cast<qint64>(argb) & 0xffffffff);
    return QStringLiteral("#%1").arg(value & 0xffffff, 6, 16, QLatin1Char('0'));
}

// Where a renderer goes.
struct Nav {
    QString videoId, playlistId, browseId, params, pageType, videoType, query;
};

Nav navOf(const QJsonValue &endpoint) {
    Nav n;
    const auto o = endpoint.toObject();
    if (const auto w = o.value(QLatin1String("watchEndpoint")).toObject(); !w.isEmpty()) {
        n.videoId = w.value(QLatin1String("videoId")).toString();
        n.playlistId = w.value(QLatin1String("playlistId")).toString();
        n.params = w.value(QLatin1String("params")).toString();
        n.videoType = dig(w, u"watchEndpointMusicSupportedConfigs.watchEndpointMusicConfig.musicVideoType").toString();
    }
    if (const auto b = o.value(QLatin1String("browseEndpoint")).toObject(); !b.isEmpty()) {
        n.browseId = b.value(QLatin1String("browseId")).toString();
        n.params = b.value(QLatin1String("params")).toString();
        n.pageType = dig(b, u"browseEndpointContextSupportedConfigs.browseEndpointContextMusicConfig.pageType").toString();
    }
    if (const auto p = o.value(QLatin1String("watchPlaylistEndpoint")).toObject(); !p.isEmpty()) {
        n.playlistId = p.value(QLatin1String("playlistId")).toString();
        n.params = p.value(QLatin1String("params")).toString();
    }
    if (const auto s = o.value(QLatin1String("searchEndpoint")).toObject(); !s.isEmpty()) {
        n.query = s.value(QLatin1String("query")).toString();
        n.params = s.value(QLatin1String("params")).toString();
    }
    return n;
}

QString kindOf(const Nav &n) {
    const auto &p = n.pageType;
    const auto &id = n.browseId;
    if (p.contains(QLatin1String("ALBUM")) || id.startsWith(QLatin1String("MPRE")))
        return QStringLiteral("album");
    if (p.contains(QLatin1String("ARTIST")) || p.contains(QLatin1String("USER_CHANNEL")) || id.startsWith(QLatin1String("UC")))
        return QStringLiteral("artist");
    if (p.contains(QLatin1String("PODCAST")) || id.startsWith(QLatin1String("MPSP")))
        return QStringLiteral("podcast");
    if (p.contains(QLatin1String("PLAYLIST")) || id.startsWith(QLatin1String("VL")) || id.startsWith(QLatin1String("RD")))
        return QStringLiteral("playlist");
    if (id.startsWith(QLatin1String("FEmusic_moods_and_genres_category")))
        return QStringLiteral("mood");
    if (id.startsWith(QLatin1String("FEmusic_")) || id.startsWith(QLatin1String("MPAD")))
        return QStringLiteral("page");
    return QStringLiteral("page");
}

QVariantMap item(const QString &kind, const QString &title, const QString &subtitle, const QString &cover, const Nav &n) {
    QVariantMap raw{{"browseId", n.browseId}};
    if (!n.params.isEmpty())
        raw.insert("params", n.params);
    if (!n.playlistId.isEmpty())
        raw.insert("playlistId", n.playlistId);
    raw.insert("kind", kind);
    return {{"kind", kind},
            {"id", Key + QLatin1Char('|') + kind + QLatin1Char('|') + (n.browseId.isEmpty() ? n.playlistId : n.browseId) + n.params},
            {"title", title},
            {"subtitle", subtitle},
            {"cover", cover},
            {"wide", false},
            {"round", kind == QLatin1String("artist")},
            {"color", QString()},
            {"source", Key},
            {"sourceName", Name},
            {"raw", raw}};
}

double seconds(const QString &clock) {
    static const QRegularExpression re(QStringLiteral("^(?:(\\d+):)?(\\d+):(\\d\\d)$"));
    const auto m = re.match(clock.trimmed());
    if (!m.hasMatch())
        return 0;
    return m.captured(1).toInt() * 3600 + m.captured(2).toInt() * 60 + m.captured(3).toInt();
}

QVariantMap song(const QString &videoId, const QString &title, const QVariantList &artistLinks, const QString &album,
                 const QString &albumId, const QString &cover, double duration, bool video) {
    QStringList artists;
    for (const auto &a : artistLinks)
        artists.append(a.toMap().value("name").toString());
    return {{"kind", QStringLiteral("song")},
            {"id", Key + QLatin1Char('|') + videoId},
            {"type", QString()},
            {"label", QString()},
            {"title", title},
            {"artists", artists},
            {"artistLinks", artistLinks},
            {"album", album},
            {"albumId", albumId},
            {"cover", cover},
            {"duration", duration},
            {"isVideo", video},
            {"anime", QString()},
            {"audio", QString()},
            {"source", Key},
            {"sourceName", Name},
            {"raw", QVariantMap{{"videoId", videoId}}}};
}

bool isDot(const QString &t) {
    const auto x = t.trimmed();
    return x.size() == 1 && (x.at(0) == QChar(0x2022) || x.at(0) == QChar(0x00B7));
}

// A line under a title: "Song • Artist & Artist • Album • 3:25 • 1.2B plays".
struct Byline {
    QVariantList artists;
    QString album, albumId, label;
    double duration = 0;
    QStringList other;
};

bool isLabel(const QString &t) {
    static const QSet<QString> labels{QStringLiteral("Song"), QStringLiteral("Video"), QStringLiteral("Album"),
                                      QStringLiteral("Single"), QStringLiteral("EP"), QStringLiteral("Playlist"),
                                      QStringLiteral("Artist"), QStringLiteral("Profile"), QStringLiteral("Episode"),
                                      QStringLiteral("Podcast"), QStringLiteral("Chart"), QStringLiteral("Station"),
                                      QStringLiteral("Mix"), QStringLiteral("Audiobook")};
    return labels.contains(t.trimmed());
}

bool isStat(const QString &t) {
    static const QRegularExpression re(QStringLiteral("^\\d[\\d.,]*\\s*[KMBkmb]?\\s+\\S|^\\d{4}$"));
    return re.match(t.trimmed()).hasMatch();
}

Byline byline(const QJsonArray &runs) {
    QList<QJsonArray> tokens{QJsonArray()};
    for (const auto &value : runs) {
        const auto t = value.toObject().value(QLatin1String("text")).toString();
        if (isDot(t))
            tokens.append(QJsonArray());
        else
            tokens.last().append(value);
    }
    Byline b;
    for (int i = 0; i < tokens.size(); ++i) {
        const auto &token = tokens.at(i);
        QVariantList linked;
        QStringList plain;
        QString all;
        for (const auto &value : token) {
            const auto run = value.toObject();
            const auto t = run.value(QLatin1String("text")).toString();
            all += t;
            const auto n = navOf(run.value(QLatin1String("navigationEndpoint")));
            if (!n.browseId.isEmpty() && kindOf(n) == QLatin1String("artist"))
                linked.append(QVariantMap{{"name", t}, {"id", n.browseId}});
            else if (!n.browseId.isEmpty() && kindOf(n) == QLatin1String("album")) {
                b.album = t;
                b.albumId = n.browseId;
            } else if (!t.trimmed().isEmpty() && t != QLatin1String(", ") && t != QLatin1String(" & ") && t.trimmed() != QLatin1String("and")
                       && t.trimmed() != QLatin1String("&") && t.trimmed() != QLatin1String(","))
                plain.append(t.trimmed());
        }
        all = all.trimmed();
        if (!linked.isEmpty()) {
            // "Artist & Someone": the ones without a page keep their names.
            for (const auto &name : plain)
                if (!isStat(name))
                    linked.append(QVariantMap{{"name", name}, {"id", QString()}});
            b.artists += linked;
        } else if (all.isEmpty() || all == b.album) {
            continue;
        } else if (i == 0 && isLabel(all)) {
            b.label = all;
        } else if (const double s = seconds(all); s > 0) {
            b.duration = s;
        } else {
            b.other.append(all);
        }
    }
    // No artist pages: the first name that isn't a count or a year.
    if (b.artists.isEmpty())
        for (int i = 0; i < b.other.size(); ++i)
            if (!isStat(b.other.at(i))) {
                for (const auto &name : b.other.takeAt(i).split(QStringLiteral(", ")))
                    b.artists.append(QVariantMap{{"name", name.trimmed()}, {"id", QString()}});
                break;
            }
    return b;
}

// The text of a line, without its leading "Album • " and the like.
QString subtitleOf(const QJsonArray &runs) {
    QStringList parts;
    QString current;
    for (const auto &value : runs) {
        const auto t = value.toObject().value(QLatin1String("text")).toString();
        if (isDot(t)) {
            parts.append(current.trimmed());
            current.clear();
        } else {
            current += t;
        }
    }
    parts.append(current.trimmed());
    if (parts.size() > 1 && isLabel(parts.first()) && parts.first() != QLatin1String("Single") && parts.first() != QLatin1String("EP"))
        parts.removeFirst();
    parts.removeAll(QString());
    return parts.join(QStringLiteral(" · "));
}

bool isVideo(const QString &videoType, bool fallback) {
    if (videoType.isEmpty())
        return fallback;
    return videoType != QLatin1String("MUSIC_VIDEO_TYPE_ATV");
}

QVariantMap fromListItem(const QJsonObject &r, const QVariantMap &fallback) {
    const auto flex = r.value(QLatin1String("flexColumns")).toArray();
    auto column = [&](int i) { return dig(flex.at(i), u"musicResponsiveListItemFlexColumnRenderer.text").toObject(); };
    const auto title = text(column(0));
    if (title.isEmpty())
        return {};
    const auto nav = navOf(r.value(QLatin1String("navigationEndpoint")));
    const auto titleNav = navOf(dig(column(0), u"runs.0.navigationEndpoint"));
    const auto overlay = navOf(find(r.value(QLatin1String("overlay")), QStringLiteral("playNavigationEndpoint")));
    QString videoId = dig(r, u"playlistItemData.videoId").toString();
    if (videoId.isEmpty())
        videoId = titleNav.videoId;
    if (videoId.isEmpty())
        videoId = overlay.videoId;
    QJsonArray runs;
    for (int i = 1; i < flex.size(); ++i) {
        const auto more = column(i).value(QLatin1String("runs")).toArray();
        if (more.isEmpty())
            continue;
        if (!runs.isEmpty())
            runs.append(QJsonObject{{"text", QStringLiteral(" • ")}});
        for (const auto &run : more)
            runs.append(run);
    }
    auto cover = thumb(r.value(QLatin1String("thumbnail")));
    if (cover.isEmpty())
        cover = fallback.value("cover").toString();
    if (!videoId.isEmpty() && nav.browseId.isEmpty()) {
        const auto b = byline(runs);
        double duration = seconds(text(dig(r, u"fixedColumns.0.musicResponsiveListItemFixedColumnRenderer.text")));
        if (duration <= 0)
            duration = b.duration;
        const auto artists = b.artists.isEmpty() ? fallback.value("artistLinks").toList() : b.artists;
        const auto album = b.album.isEmpty() ? fallback.value("album").toString() : b.album;
        const auto albumId = b.albumId.isEmpty() ? fallback.value("albumId").toString() : b.albumId;
        const auto type = titleNav.videoType.isEmpty() ? overlay.videoType : titleNav.videoType;
        auto s = song(videoId, title, artists, album, albumId, cover, duration, isVideo(type, b.label == QLatin1String("Video")));
        if (type == QLatin1String("MUSIC_VIDEO_TYPE_OMV"))
            s.insert("official", true);
        const auto index = text(r.value(QLatin1String("index")));
        if (!index.isEmpty())
            s.insert("track", index.toInt());
        return s;
    }
    if (nav.browseId.isEmpty() && nav.playlistId.isEmpty())
        return {};
    auto it = item(kindOf(nav), title, subtitleOf(runs), cover, nav);
    if (dig(r, u"thumbnail.musicThumbnailRenderer.thumbnailCrop").toString().contains(QLatin1String("CIRCLE")))
        it.insert("round", true);
    return it;
}

QVariantMap fromTwoRow(const QJsonObject &r) {
    const auto title = text(r.value(QLatin1String("title")));
    if (title.isEmpty())
        return {};
    auto nav = navOf(r.value(QLatin1String("navigationEndpoint")));
    if (nav.browseId.isEmpty() && nav.videoId.isEmpty())
        nav = navOf(dig(r, u"title.runs.0.navigationEndpoint"));
    const auto runs = dig(r, u"subtitle.runs").toArray();
    const auto cover = thumb(r.value(QLatin1String("thumbnailRenderer")));
    const bool wide = r.value(QLatin1String("aspectRatio")).toString().contains(QLatin1String("16_9"));
    if (!nav.videoId.isEmpty()) {
        const auto b = byline(runs);
        auto s = song(nav.videoId, title, b.artists, b.album, b.albumId, cover, b.duration, isVideo(nav.videoType, wide));
        s.insert("wide", wide);
        return s;
    }
    if (!nav.browseId.isEmpty()) {
        auto it = item(kindOf(nav), title, subtitleOf(runs), cover, nav);
        it.insert("wide", wide);
        return it;
    }
    if (!nav.playlistId.isEmpty())
        return item(QStringLiteral("mix"), title, subtitleOf(runs), cover, nav);
    return {};
}

QVariantMap fromNavButton(const QJsonObject &r) {
    const auto title = text(r.value(QLatin1String("buttonText")));
    const auto nav = navOf(r.value(QLatin1String("clickCommand")));
    if (title.isEmpty() || nav.browseId.isEmpty())
        return {};
    auto it = item(kindOf(nav), title, QString(), QString(), nav);
    const auto stripe = dig(r, u"solid.leftStripeColor");
    if (stripe.isDouble())
        it.insert("color", hex(stripe.toDouble()));
    return it;
}

QVariantMap fromPanelVideo(QJsonObject r) {
    if (r.contains(QLatin1String("primaryRenderer")))
        r = dig(r, u"primaryRenderer.playlistPanelVideoRenderer").toObject();
    const auto videoId = r.value(QLatin1String("videoId")).toString();
    const auto title = text(r.value(QLatin1String("title")));
    if (videoId.isEmpty() || title.isEmpty())
        return {};
    const auto b = byline(dig(r, u"longBylineText.runs").toArray());
    const auto nav = navOf(r.value(QLatin1String("navigationEndpoint")));
    return song(videoId, title, b.artists, b.album, b.albumId, thumb(r.value(QLatin1String("thumbnail"))),
                seconds(text(r.value(QLatin1String("lengthText")))), isVideo(nav.videoType, false));
}

QVariantList itemsOf(const QJsonArray &list, const QVariantMap &fallback = {}) {
    QVariantList out;
    for (const auto &value : list) {
        const auto it = itemOf(value.toObject(), fallback);
        if (!it.isEmpty())
            out.append(it);
    }
    return out;
}

QString nextOf(const QJsonValue &v) {
    const auto list = v.toObject().value(QLatin1String("continuations")).toArray();
    for (const auto &c : list) {
        const auto o = c.toObject();
        for (const auto *key : {"nextContinuationData", "nextRadioContinuationData", "reloadContinuationData"})
            if (const auto token = dig(o, QString::fromLatin1(key) + QStringLiteral(".continuation")).toString(); !token.isEmpty())
                return token;
    }
    // The newer shape: a continuation item at the end of the list.
    const auto contents = v.toObject().value(QLatin1String("contents")).toArray();
    if (!contents.isEmpty())
        return dig(contents.last(), u"continuationItemRenderer.continuationEndpoint.continuationCommand.token").toString();
    return {};
}

QString shelfKind(const QVariantList &items) {
    if (items.isEmpty())
        return QStringLiteral("items");
    bool songs = true, moods = true;
    for (const auto &v : items) {
        const auto m = v.toMap();
        const auto kind = m.value("kind").toString();
        if (kind != QLatin1String("song") || m.value("wide").toBool())
            songs = false;
        if (kind != QLatin1String("mood") && kind != QLatin1String("page"))
            moods = false;
    }
    return songs ? QStringLiteral("songs") : moods ? QStringLiteral("categories") : QStringLiteral("items");
}

QVariantMap shelf(const QString &title, const QString &subtitle, const QVariantList &items, const QVariantMap &more = {}) {
    int wide = 0;
    for (const auto &v : items)
        wide += v.toMap().value("wide").toBool();
    return {{"title", title},
            {"subtitle", subtitle},
            {"kind", shelfKind(items)},
            {"items", items},
            {"wide", wide * 2 > items.size()},
            {"more", more}};
}

QVariantMap moreOf(const QJsonValue &endpoint, const QString &title) {
    const auto n = navOf(endpoint);
    if (!n.browseId.isEmpty())
        return item(kindOf(n), title, QString(), QString(), n);
    if (!n.query.isEmpty())
        return {{"kind", QStringLiteral("search")}, {"title", title}, {"raw", QVariantMap{{"query", n.query}, {"params", n.params}}}};
    return {};
}

// Requests ----------------------------------------------------------------

QMutex visitorLock;
QString webVisitor;
QString visionVisitor;
// Whether a song played for it (see playerOf).
bool visionProven = false;
QMutex visitorAsk;
const QString kPlaybackVisitor = QStringLiteral("ytm.playbackVisitor");

QJsonObject post(const QString &base, const QString &endpoint, QJsonObject body, const QJsonObject &client,
                 const Headers &headers, int timeoutMs = 20000, const QString &channel = {}) {
    QJsonObject context{{"client", client}};
    if (!channel.isEmpty())
        context.insert(QStringLiteral("user"), QJsonObject{{"onBehalfOfUser", channel}});
    body.insert(QStringLiteral("context"), context);
    Request req;
    req.ownCookies = true;
    req.url = QUrl(base + QStringLiteral("/youtubei/v1/") + endpoint + QStringLiteral("?prettyPrint=false"));
    req.method = "POST";
    req.headers = headers;
    req.headers.append(qMakePair(QByteArray("Content-Type"), QByteArray("application/json")));
    req.body = QJsonDocument(body).toJson(QJsonDocument::Compact);
    req.timeoutMs = timeoutMs;
    // (Asking changes nothing there, unlike a like or a playlist.)
    static const QSet<QString> questions{"browse", "search", "next", "player", "visitor_id", "music/get_search_suggestions", "account/account_menu"};
    req.repeatable = questions.contains(endpoint);
    req.guard = [](const QUrl &url) { return youtubeHost(url) ? QString() : QStringLiteral("Unexpected redirect."); };
    const auto response = Http::send(req);
    if (response.status == 429)
        throw Error(QObject::tr("%1 is busy. Try again in a minute.").arg(QStringLiteral("YouTube Music")), 429);
    if (!response.ok())
        throw Error(QObject::tr("YouTube Music didn't answer."), response.status);
    return response.json().object();
}

// One call as the web app. Its visitor id keeps pages and continuations
// together; the first answer gives one.
QJsonObject call(const QString &endpoint, const QJsonObject &body) {
    const auto where = place();
    const auto who = current();
    QString visitor = who.visitor;
    if (visitor.isEmpty()) {
        QMutexLocker lock(&visitorLock);
        visitor = webVisitor;
    }
    QJsonObject client{{"clientName", "WEB_REMIX"}, {"clientVersion", kWebVersion}, {"hl", where.hl}, {"gl", where.gl}};
    Headers headers{{"User-Agent", kWebAgent},
                    {"Origin", kMusic.toLatin1()},
                    {"X-Origin", kMusic.toLatin1()},
                    {"Referer", (kMusic + QLatin1Char('/')).toLatin1()},
                    {"X-YouTube-Client-Name", "67"},
                    {"X-YouTube-Client-Version", kWebVersion.toLatin1()},
                    {"Accept-Language", where.hl.toLatin1()}};
    if (!visitor.isEmpty()) {
        client.insert(QStringLiteral("visitorData"), visitor);
        headers.append(qMakePair(QByteArray("X-Goog-Visitor-Id"), visitor.toLatin1()));
    }
    if (!who.cookie.isEmpty()) {
        headers.append(qMakePair(QByteArray("Cookie"), who.cookie));
        headers.append(qMakePair(QByteArray("Authorization"), signature(who.cookie, QDateTime::currentSecsSinceEpoch())));
        headers.append(qMakePair(QByteArray("X-Goog-AuthUser"), who.user.isEmpty() ? QByteArray("0") : who.user.toLatin1()));
        if (!who.channel.isEmpty())
            headers.append(qMakePair(QByteArray("X-Goog-PageId"), who.channel.toLatin1()));
    }
    const auto answer = post(kMusic, endpoint, body, client, headers, 20000, who.channel);
    if (visitor.isEmpty()) {
        const auto fresh = QUrl::fromPercentEncoding(dig(answer, u"responseContext.visitorData").toString().toLatin1());
        QMutexLocker lock(&visitorLock);
        if (webVisitor.isEmpty())
            webVisitor = fresh;
    }
    return answer;
}

QJsonObject visionClient(const QString &visitor) {
    const auto where = place();
    QJsonObject client{{"clientName", "VISIONOS"},      {"clientVersion", kVisionVersion}, {"clientScreen", "WATCH"},
                       {"platform", "MOBILE"},          {"deviceMake", "Apple"},           {"deviceModel", "RealityDevice14,1"},
                       {"osName", "visionOS"},          {"osVersion", "25.6.0.23O471"},   {"hl", where.hl},
                       {"gl", where.gl},                {"utcOffsetMinutes", 0}};
    if (!visitor.isEmpty())
        client.insert(QStringLiteral("visitorData"), visitor);
    return client;
}

QJsonObject visionPost(const QString &endpoint, const QJsonObject &body, const QString &visitor) {
    const auto agent = QStringLiteral("com.google.visionos.youtube/%1(RealityDevice14,1; U; CPU visionOS 25_6_0 like Mac OS X; %2)")
                           .arg(kVisionVersion, place().gl);
    Headers headers{{"User-Agent", agent.toLatin1()},
                    {"X-Goog-Api-Format-Version", "2"},
                    {"X-YouTube-Client-Name", "101"},
                    {"X-YouTube-Client-Version", kVisionVersion.toLatin1()}};
    if (!visitor.isEmpty())
        headers.append(qMakePair(QByteArray("X-Goog-Visitor-Id"), visitor.toLatin1()));
    return post(QStringLiteral("https://www.youtube.com"), endpoint, body, visionClient(visitor), headers, 15000);
}

// `refused`: the one that was turned away, so not that one.
QString visitorForPlayback(const QString &refused) {
    // One at a time: the others want the same answer.
    QMutexLocker one(&visitorAsk);
    {
        QMutexLocker lock(&visitorLock);
        // The one songs played for last time.
        if (visionVisitor.isEmpty() && refused.isEmpty())
            visionVisitor = Database::pref(kPlaybackVisitor).toString();
        if (!visionVisitor.isEmpty() && visionVisitor != refused)
            return visionVisitor;
    }
    const auto answer = visionPost(QStringLiteral("visitor_id"), {}, QString());
    const auto visitor = dig(answer, u"responseContext.visitorData").toString();
    if (visitor.isEmpty())
        throw Error(QObject::tr("YouTube Music didn't answer."));
    QMutexLocker lock(&visitorLock);
    visionVisitor = visitor;
    visionProven = false;
    return visitor;
}

// The page around a song (its lyrics' and related pages' ids), kept a while.
struct Around {
    QString lyrics, related;
    qint64 at = 0;
};
QMutex aroundLock;
QHash<QString, Around> arounds;

Around around(const QString &videoId) {
    {
        QMutexLocker lock(&aroundLock);
        const auto it = arounds.constFind(videoId);
        if (it != arounds.constEnd() && QDateTime::currentSecsSinceEpoch() - it->at < 3600)
            return *it;
    }
    const auto answer = call(QStringLiteral("next"), {{"videoId", videoId}, {"isAudioOnly", true}});
    Around a;
    a.at = QDateTime::currentSecsSinceEpoch();
    const auto tabs = dig(answer, u"contents.singleColumnMusicWatchNextResultsRenderer.tabbedRenderer.watchNextTabbedResultsRenderer.tabs").toArray();
    for (const auto &tab : tabs) {
        const auto id = dig(tab, u"tabRenderer.endpoint.browseEndpoint.browseId").toString();
        if (id.startsWith(QLatin1String("MPLY")))
            a.lyrics = id;
        else if (id.startsWith(QLatin1String("MPTR")))
            a.related = id;
    }
    QMutexLocker lock(&aroundLock);
    if (arounds.size() > 300)
        arounds.clear();
    arounds.insert(videoId, a);
    return a;
}

QVariantList shelvesOf(const QJsonArray &sections) {
    QVariantList out;
    for (const auto &section : sections) {
        const auto s = shelfOf(section.toObject());
        if (!s.isEmpty())
            out.append(s);
    }
    return out;
}

QJsonObject sectionList(const QJsonObject &answer) {
    for (const auto path : {u"contents.singleColumnBrowseResultsRenderer.tabs.0.tabRenderer.content.sectionListRenderer",
                            u"contents.twoColumnBrowseResultsRenderer.secondaryContents.sectionListRenderer",
                            u"contents.sectionListRenderer"}) {
        const auto o = dig(answer, path).toObject();
        if (!o.isEmpty())
            return o;
    }
    return {};
}

} // namespace

QVariantMap itemOf(const QJsonObject &renderer, const QVariantMap &fallback) {
    if (renderer.isEmpty())
        return {};
    const auto key = renderer.begin().key();
    const auto r = renderer.begin().value().toObject();
    if (key == QLatin1String("musicResponsiveListItemRenderer"))
        return fromListItem(r, fallback);
    if (key == QLatin1String("musicTwoRowItemRenderer"))
        return fromTwoRow(r);
    if (key == QLatin1String("musicNavigationButtonRenderer"))
        return fromNavButton(r);
    if (key == QLatin1String("playlistPanelVideoRenderer") || key == QLatin1String("playlistPanelVideoWrapperRenderer"))
        return fromPanelVideo(r);
    return {};
}

QVariantMap shelfOf(const QJsonObject &section) {
    if (section.isEmpty())
        return {};
    const auto key = section.begin().key();
    const auto s = section.begin().value().toObject();
    QString title, subtitle;
    QVariantList items;
    QVariantMap more;
    if (key == QLatin1String("musicCarouselShelfRenderer")) {
        const auto h = dig(s, u"header.musicCarouselShelfBasicHeaderRenderer");
        title = text(dig(h, u"title"));
        subtitle = text(dig(h, u"strapline"));
        items = itemsOf(s.value(QLatin1String("contents")).toArray());
        more = moreOf(dig(h, u"moreContentButton.buttonRenderer.navigationEndpoint"), title);
        if (more.isEmpty())
            more = moreOf(dig(h, u"title.runs.0.navigationEndpoint"), title);
    } else if (key == QLatin1String("musicShelfRenderer") || key == QLatin1String("musicPlaylistShelfRenderer")) {
        title = text(s.value(QLatin1String("title")));
        items = itemsOf(s.value(QLatin1String("contents")).toArray());
        more = moreOf(s.value(QLatin1String("bottomEndpoint")), title);
    } else if (key == QLatin1String("gridRenderer")) {
        title = text(dig(s, u"header.gridHeaderRenderer.title"));
        items = itemsOf(s.value(QLatin1String("items")).toArray());
    } else if (key == QLatin1String("itemSectionRenderer")) {
        items = itemsOf(s.value(QLatin1String("contents")).toArray());
    } else {
        return {};
    }
    // Podcasts stay out of a music app.
    items.removeIf([](const QVariant &v) {
        const auto kind = v.toMap().value("kind").toString();
        return kind == QLatin1String("podcast");
    });
    if (items.isEmpty())
        return {};
    auto out = shelf(title, subtitle, items, more);
    const auto next = nextOf(s);
    if (!next.isEmpty())
        out.insert("next", next);
    return out;
}

QString cleanTitle(const QString &title) {
    static const QRegularExpression brackets(
        QStringLiteral("\\s*[(\\[](official|lyric|lyrics|audio|video|visualizer|music video|mv|hd|4k|explicit)[^)\\]]*[)\\]]"),
        QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression tail(QStringLiteral("\\s*-\\s*(official|lyric).*$"), QRegularExpression::CaseInsensitiveOption);
    auto out = title;
    out.remove(brackets);
    out.remove(tail);
    return out.trimmed();
}

// The account ---------------------------------------------------------------

namespace {

QByteArray cookieNamed(const QByteArray &cookie, const QByteArray &name) {
    for (const auto &part : cookie.split(';')) {
        const auto one = part.trimmed();
        if (one.size() > name.size() && one.startsWith(name) && one.at(name.size()) == '=')
            return one.mid(name.size() + 1);
    }
    return {};
}

} // namespace

bool holdsAccount(const QByteArray &cookie) {
    return !cookieNamed(cookie, "SAPISID").isEmpty() || !cookieNamed(cookie, "__Secure-3PAPISID").isEmpty();
}

QByteArray signature(const QByteArray &cookie, qint64 time) {
    const auto at = QByteArray::number(time);
    const auto one = [&](const QByteArray &scheme, const QByteArray &id) {
        const auto hash = QCryptographicHash::hash(at + ' ' + id + ' ' + kMusic.toLatin1(), QCryptographicHash::Sha1).toHex();
        return scheme + ' ' + at + '_' + hash;
    };
    const auto third = cookieNamed(cookie, "__Secure-3PAPISID"), first = cookieNamed(cookie, "__Secure-1PAPISID");
    auto plain = cookieNamed(cookie, "SAPISID");
    if (plain.isEmpty())
        plain = third;
    if (plain.isEmpty())
        return {};
    auto out = one("SAPISIDHASH", plain);
    if (!first.isEmpty())
        out += ' ' + one("SAPISID1PHASH", first);
    if (!third.isEmpty())
        out += ' ' + one("SAPISID3PHASH", third);
    return out;
}

std::optional<Session> pageSession(QString json) {
    // An engine may give the text as a JSON string of its own.
    if (json.startsWith(QLatin1Char('"')))
        json = QJsonDocument::fromJson(('[' + json + ']').toUtf8()).array().at(0).toString();
    const auto o = QJsonDocument::fromJson(json.toUtf8()).object();
    // "channel||account" for a brand channel, "account||" for one's own.
    const auto id = o.value(QLatin1String("id")).toString().split(QStringLiteral("||"));
    if (!o.value(QLatin1String("in")).toBool() || id.first().isEmpty())
        return std::nullopt;
    Session out;
    out.visitor = QUrl::fromPercentEncoding(o.value(QLatin1String("visitor")).toString().toLatin1());
    if (id.size() > 1 && !id.at(1).isEmpty())
        out.channel = id.first();
    out.user = o.value(QLatin1String("user")).toString();
    return out;
}

QByteArray cookieHeader(const QList<QNetworkCookie> &cookies) {
    const auto host = QUrl(kMusic).host();
    QByteArray out;
    for (const auto &cookie : cookies) {
        const auto domain = cookie.domain().toLower();
        const bool ours = domain.isEmpty() || domain == host || domain == QLatin1String("youtube.com")
                          || (domain.startsWith(QLatin1Char('.')) && (domain.mid(1) == host || host.endsWith(domain)));
        if (!ours || cookie.value().isEmpty() || !(cookie.path().isEmpty() || cookie.path() == QLatin1String("/")))
            continue;
        if (!out.isEmpty())
            out += "; ";
        out += cookie.name() + '=' + cookie.value();
    }
    return out;
}

void setSession(const Session &next) {
    QMutexLocker lock(&sessionLock);
    session = holdsAccount(next.cookie) ? next : Session{};
}

bool signedIn() { return !current().cookie.isEmpty(); }

QVariantMap account() {
    const auto answer = call(QStringLiteral("account/account_menu"), {});
    const auto header = dig(answer, u"actions.0.openPopupAction.popup.multiPageMenuRenderer.header.activeAccountHeaderRenderer").toObject();
    const auto name = text(header.value(QLatin1String("accountName")));
    if (name.isEmpty())
        throw Error(QObject::tr("YouTube Music didn't accept the sign-in. Try again."), 401);
    const auto pictures = dig(header, u"accountPhoto.thumbnails").toArray();
    return {{"name", name},
            {"handle", text(header.value(QLatin1String("channelHandle")))},
            {"picture", pictures.isEmpty() ? QString() : pictures.last().toObject().value(QLatin1String("url")).toString()}};
}

// Home ----------------------------------------------------------------------

QVariantMap home(const QString &params, const QString &continuation) {
    if (!continuation.isEmpty()) {
        const auto answer = call(QStringLiteral("browse"), {{"continuation", continuation}});
        const auto more = dig(answer, u"continuationContents.sectionListContinuation").toObject();
        return {{"shelves", shelvesOf(more.value(QLatin1String("contents")).toArray())}, {"next", nextOf(more)}, {"tab", params}};
    }
    QJsonObject body{{"browseId", "FEmusic_home"}};
    if (!params.isEmpty())
        body.insert(QStringLiteral("params"), params);
    const auto answer = call(QStringLiteral("browse"), body);
    const auto list = sectionList(answer);
    QVariantList tabs;
    for (const auto &chip : dig(list, u"header.chipCloudRenderer.chips").toArray()) {
        const auto c = chip.toObject().value(QLatin1String("chipCloudChipRenderer")).toObject();
        const auto n = navOf(c.value(QLatin1String("navigationEndpoint")));
        const auto title = text(c.value(QLatin1String("text")));
        if (title.isEmpty() || n.params.isEmpty())
            continue;
        tabs.append(QVariantMap{{"id", n.params}, {"title", title}});
    }
    return {{"tabs", tabs},
            {"tab", params},
            {"shelves", shelvesOf(list.value(QLatin1String("contents")).toArray())},
            {"next", nextOf(list)}};
}

QVariantMap explore() {
    const auto answer = call(QStringLiteral("browse"), {{"browseId", "FEmusic_explore"}});
    return {{"shelves", shelvesOf(sectionList(answer).value(QLatin1String("contents")).toArray())}};
}

QVariantMap charts(const QString &country) {
    const auto at = country.size() == 2 ? country.toUpper() : QStringLiteral("ZZ");
    const auto answer = call(QStringLiteral("browse"),
                             {{"browseId", kCharts}, {"params", "sgYPRkVtdXNpY19leHBsb3Jl"},
                              {"formData", QJsonObject{{"selectedValues", QJsonArray{at}}}}});
    // The countries that have charts, by name; the world's come first.
    QVariantList places;
    for (const auto &m : dig(answer, u"frameworkUpdates.entityBatchUpdate.mutations").toArray()) {
        const auto code = dig(m.toObject(), u"payload.musicFormBooleanChoice.opaqueToken").toString();
        if (code.size() != 2)
            continue;
        const auto name = code == QLatin1String("ZZ") ? QObject::tr("Global") : QLocale::territoryToString(QLocale::codeToTerritory(code));
        places.append(QVariantMap{{"value", code}, {"label", name}});
    }
    std::sort(places.begin(), places.end(), [](const QVariant &a, const QVariant &b) {
        const auto x = a.toMap(), y = b.toMap();
        const bool world = x.value("value") == QLatin1String("ZZ");
        if (world || y.value("value") == QLatin1String("ZZ"))
            return world && x != y;
        return x.value("label").toString().localeAwareCompare(y.value("label").toString()) < 0;
    });
    return {{"kind", QStringLiteral("page")},
            {"title", text(dig(answer, u"header.musicHeaderRenderer.title"))},
            {"subtitle", QString()},
            {"description", QString()},
            {"songs", QVariantList()},
            {"tabs", QVariantList()},
            {"shelves", shelvesOf(sectionList(answer).value(QLatin1String("contents")).toArray())},
            {"place", at},
            {"places", places}};
}

// Albums, artists, playlists ------------------------------------------------

namespace {

QVariantMap continued(const QJsonObject &answer) {
    const auto cc = answer.value(QLatin1String("continuationContents")).toObject();
    QVariantList songs, shelves;
    QString next;
    if (!cc.isEmpty()) {
        const auto inner = cc.begin().value().toObject();
        if (cc.begin().key() == QLatin1String("sectionListContinuation")) {
            shelves = shelvesOf(inner.value(QLatin1String("contents")).toArray());
        } else {
            const auto list = inner.contains(QLatin1String("items")) ? inner.value(QLatin1String("items")) : inner.value(QLatin1String("contents"));
            songs = itemsOf(list.toArray());
        }
        next = nextOf(inner);
    } else {
        const auto items = dig(answer, u"onResponseReceivedActions.0.appendContinuationItemsAction.continuationItems").toArray();
        songs = itemsOf(items);
        next = nextOf(QJsonObject{{"contents", items}});
    }
    return {{"songs", songs}, {"shelves", shelves}, {"next", next}};
}

QJsonObject headerOf(const QJsonObject &answer) {
    if (const auto h = answer.value(QLatin1String("header")).toObject(); !h.isEmpty())
        return h;
    const auto first = dig(answer, u"contents.twoColumnBrowseResultsRenderer.tabs.0.tabRenderer.content.sectionListRenderer.contents.0").toObject();
    if (first.contains(QLatin1String("musicEditablePlaylistDetailHeaderRenderer")))
        return dig(first, u"musicEditablePlaylistDetailHeaderRenderer.header").toObject();
    return first;
}

} // namespace

QVariantMap open(const QVariantMap &raw, const QString &continuation) {
    if (!continuation.isEmpty())
        return continued(call(QStringLiteral("browse"), {{"continuation", continuation}}));
    const auto browseId = raw.value("browseId").toString();
    if (browseId.isEmpty())
        throw Error(QStringLiteral("Nothing to open."));
    if (browseId == kCharts)
        return charts(raw.value("country").toString());
    QJsonObject body{{"browseId", browseId}};
    if (const auto p = raw.value("params").toString(); !p.isEmpty())
        body.insert(QStringLiteral("params"), p);
    const auto answer = call(QStringLiteral("browse"), body);
    Nav self;
    self.browseId = browseId;
    QString kind = raw.value("kind").toString();
    if (kind.isEmpty() || kind == QLatin1String("page") || kind == QLatin1String("single"))
        kind = kindOf(self);
    QVariantMap out{{"kind", kind}};
    const auto header = headerOf(answer);
    const auto hk = header.isEmpty() ? QString() : header.begin().key();
    const auto h = header.isEmpty() ? QJsonObject() : header.begin().value().toObject();
    out.insert("title", text(h.value(QLatin1String("title"))));
    out.insert("subtitle", subtitleOf(dig(h, u"subtitle.runs").toArray()));
    out.insert("second", text(h.value(QLatin1String("secondSubtitle"))));
    QString description = text(h.value(QLatin1String("description")));
    if (description.isEmpty())
        description = text(dig(h, u"description.musicDescriptionShelfRenderer.description"));
    out.insert("description", description);
    const auto picture = thumb(h.value(QLatin1String("thumbnail")));
    const bool banner = hk == QLatin1String("musicImmersiveHeaderRenderer") || hk == QLatin1String("musicVisualHeaderRenderer");
    out.insert("banner", banner ? picture : QString());
    out.insert("cover", banner ? thumb(h.value(QLatin1String("foregroundThumbnail"))) : picture);
    if (out.value("cover").toString().isEmpty() && banner)
        out.insert("cover", picture);
    const auto strap = byline(dig(h, u"straplineTextOne.runs").toArray());
    out.insert("artistLinks", strap.artists);
    out.insert("artistCover", thumb(h.value(QLatin1String("straplineThumbnail"))));
    QString subscribers = text(dig(h, u"subscriptionButton.subscribeButtonRenderer.longSubscriberCountText"));
    if (subscribers.isEmpty())
        subscribers = text(h.value(QLatin1String("monthlyListenerCount")));
    out.insert("subscribers", subscribers);
    // Play, shuffle and radio.
    QVariantMap radio;
    if (const auto play = navOf(find(h, QStringLiteral("playNavigationEndpoint"))); !play.playlistId.isEmpty())
        out.insert("playlistId", play.playlistId);
    if (const auto r = navOf(dig(h, u"startRadioButton.buttonRenderer.navigationEndpoint")); !r.playlistId.isEmpty())
        radio = {{"videoId", r.videoId}, {"playlistId", r.playlistId}, {"params", r.params}};
    if (const auto p = navOf(dig(h, u"playButton.buttonRenderer.navigationEndpoint")); !p.playlistId.isEmpty())
        out.insert("shuffle", QVariantMap{{"videoId", p.videoId}, {"playlistId", p.playlistId}, {"params", p.params}});
    QString listId = out.value("playlistId").toString();
    if (listId.isEmpty() && browseId.startsWith(QLatin1String("VL")))
        listId = browseId.mid(2);
    if (radio.isEmpty() && !listId.isEmpty() && kind != QLatin1String("artist"))
        radio = {{"playlistId", QStringLiteral("RDAMPL") + listId}};
    out.insert("radio", radio);
    // The songs and the shelves after them.
    const QVariantMap fallback{{"cover", kind == QLatin1String("album") ? out.value("cover") : QVariant(QString())},
                               {"artistLinks", strap.artists},
                               {"album", kind == QLatin1String("album") ? out.value("title") : QVariant(QString())},
                               {"albumId", kind == QLatin1String("album") ? browseId : QString()}};
    const auto list = sectionList(answer);
    QVariantList songs, shelves;
    QString next = nextOf(list), songsTitle;
    QVariantMap songsMore;
    QString about, aboutStats;
    bool haveSongs = false;
    for (const auto &value : list.value(QLatin1String("contents")).toArray()) {
        const auto section = value.toObject();
        const auto key = section.begin().key();
        const auto s = section.begin().value().toObject();
        if (!haveSongs && (key == QLatin1String("musicShelfRenderer") || key == QLatin1String("musicPlaylistShelfRenderer"))) {
            const auto items = itemsOf(s.value(QLatin1String("contents")).toArray(), fallback);
            if (!items.isEmpty() && items.first().toMap().value("kind") == QLatin1String("song")) {
                haveSongs = true;
                for (const auto &i : items)
                    if (i.toMap().value("kind") == QLatin1String("song"))
                        songs.append(i);
                songsTitle = text(s.value(QLatin1String("title")));
                songsMore = moreOf(s.value(QLatin1String("bottomEndpoint")), songsTitle);
                if (const auto n = nextOf(s); !n.isEmpty())
                    next = n;
                continue;
            }
        }
        if (key == QLatin1String("musicDescriptionShelfRenderer")) {
            about = text(s.value(QLatin1String("description")));
            aboutStats = text(s.value(QLatin1String("subheader")));
            continue;
        }
        const auto sh = shelfOf(section);
        if (!sh.isEmpty())
            shelves.append(sh);
    }
    if (out.value("description").toString().isEmpty())
        out.insert("description", about);
    if (out.value("title").toString().isEmpty())
        out.insert("title", raw.value("title"));
    out.insert("about", about);
    out.insert("aboutStats", aboutStats);
    out.insert("songs", songs);
    out.insert("songsTitle", songsTitle);
    out.insert("songsMore", songsMore);
    out.insert("shelves", shelves);
    out.insert("next", next);
    out.insert("tabs", QVariantList());
    out.insert("tab", QString());
    // What goes in the library when it is saved.
    out.insert("save", QVariantMap{{"kind", kind},
                                   {"id", Key + QLatin1Char('|') + kind + QLatin1Char('|') + browseId},
                                   {"title", out.value("title")},
                                   {"subtitle", kind == QLatin1String("artist") ? subscribers : out.value("subtitle").toString()},
                                   {"cover", out.value("cover").toString().isEmpty() ? out.value("banner") : out.value("cover")},
                                   {"round", kind == QLatin1String("artist")},
                                   {"source", Key},
                                   {"sourceName", Name},
                                   {"raw", QVariantMap{{"browseId", browseId}, {"kind", kind}}}});
    return out;
}

// Search --------------------------------------------------------------------

QVariantMap search(const QString &query, const QString &filter, const QString &continuation) {
    if (!continuation.isEmpty()) {
        const auto answer = call(QStringLiteral("search"), {{"continuation", continuation}});
        const auto more = dig(answer, u"continuationContents.musicShelfContinuation").toObject();
        if (!more.isEmpty())
            return {{"items", itemsOf(more.value(QLatin1String("contents")).toArray())}, {"next", nextOf(more)}};
        return continued(answer);
    }
    QJsonObject body{{"query", query}};
    if (!filter.isEmpty())
        body.insert(QStringLiteral("params"), filter);
    const auto answer = call(QStringLiteral("search"), body);
    const auto list = dig(answer, u"contents.tabbedSearchResultsRenderer.tabs.0.tabRenderer.content.sectionListRenderer").toObject();
    QVariantList filters;
    for (const auto &chip : dig(list, u"header.chipCloudRenderer.chips").toArray()) {
        const auto c = chip.toObject().value(QLatin1String("chipCloudChipRenderer")).toObject();
        const auto n = navOf(c.value(QLatin1String("navigationEndpoint")));
        const auto title = text(c.value(QLatin1String("text")));
        if (title.isEmpty() || n.params.isEmpty())
            continue;
        // Podcasts, episodes and profiles stay out ("EgWKAQJI", "…JQ", "…JY").
        if (n.params.startsWith(QLatin1String("EgWKAQJI")) || n.params.startsWith(QLatin1String("EgWKAQJQ"))
            || n.params.startsWith(QLatin1String("EgWKAQJY")))
            continue;
        filters.append(QVariantMap{{"id", n.params}, {"title", title}});
    }
    QVariant top;
    QVariantList items, shelves;
    QString next;
    for (const auto &value : list.value(QLatin1String("contents")).toArray()) {
        const auto section = value.toObject();
        const auto key = section.begin().key();
        const auto s = section.begin().value().toObject();
        if (key == QLatin1String("musicCardShelfRenderer")) {
            // The top result: what it is, and songs of it.
            const auto n = navOf(dig(s, u"title.runs.0.navigationEndpoint"));
            const auto onTap = navOf(s.value(QLatin1String("onTap")));
            const auto title = text(s.value(QLatin1String("title")));
            const auto cover = thumb(s.value(QLatin1String("thumbnail")));
            QVariantMap t;
            if (!n.videoId.isEmpty() || !onTap.videoId.isEmpty()) {
                const auto b = byline(dig(s, u"subtitle.runs").toArray());
                t = song(n.videoId.isEmpty() ? onTap.videoId : n.videoId, title, b.artists, b.album, b.albumId, cover, b.duration,
                         isVideo(n.videoType, b.label == QLatin1String("Video")));
            } else {
                const auto target = n.browseId.isEmpty() ? onTap : n;
                if (!target.browseId.isEmpty())
                    t = item(kindOf(target), title, subtitleOf(dig(s, u"subtitle.runs").toArray()), cover, target);
            }
            if (!t.isEmpty()) {
                t.insert("label", subtitleOf(dig(s, u"subtitle.runs").toArray()));
                // Its songs leave out who sings them when it is an artist.
                QVariantMap fallback;
                if (t.value("kind") == QLatin1String("artist"))
                    fallback.insert("artistLinks", QVariantList{QVariantMap{{"name", title}, {"id", t.value("raw").toMap().value("browseId")}}});
                else
                    fallback.insert("artistLinks", t.value("artistLinks"));
                t.insert("songs", itemsOf(s.value(QLatin1String("contents")).toArray(), fallback));
                top = t;
            }
            continue;
        }
        if (key == QLatin1String("itemSectionRenderer")) {
            items += itemsOf(s.value(QLatin1String("contents")).toArray());
            continue;
        }
        if (key == QLatin1String("musicShelfRenderer")) {
            const auto found = itemsOf(s.value(QLatin1String("contents")).toArray());
            if (!filter.isEmpty()) {
                items += found;
                next = nextOf(s);
            } else if (!found.isEmpty()) {
                shelves.append(shelf(text(s.value(QLatin1String("title"))), QString(), found));
            }
        }
    }
    items.removeIf([](const QVariant &v) { return v.toMap().value("kind").toString() == QLatin1String("podcast"); });
    // The flat list of the newer layout, grouped by what each is.
    if (filter.isEmpty() && !items.isEmpty()) {
        struct Group { QString key, title; QVariantList items; };
        QList<Group> groups{{"song", QStringLiteral("Songs"), {}}, {"video", QStringLiteral("Videos"), {}},
                            {"album", QStringLiteral("Albums"), {}}, {"artist", QStringLiteral("Artists"), {}},
                            {"playlist", QStringLiteral("Playlists"), {}}};
        QStringList firstSeen;
        for (const auto &v : items) {
            const auto m = v.toMap();
            QString k = m.value("kind").toString();
            if (k == QLatin1String("song") && m.value("isVideo").toBool())
                k = QStringLiteral("video");
            for (auto &g : groups)
                if (g.key == k) {
                    g.items.append(v);
                    if (!firstSeen.contains(k))
                        firstSeen.append(k);
                }
        }
        for (const auto &k : firstSeen)
            for (const auto &g : groups)
                if (g.key == k)
                    shelves.append(shelf(g.title, QString(), g.items));
    }
    return {{"top", top}, {"filters", filters}, {"filter", filter}, {"shelves", shelves}, {"items", items}, {"next", next}};
}

QVariantMap suggest(const QString &query) {
    const auto answer = call(QStringLiteral("music/get_search_suggestions"), {{"input", query}});
    QStringList queries;
    QVariantList items;
    for (const auto &section : answer.value(QLatin1String("contents")).toArray()) {
        for (const auto &value : dig(section, u"searchSuggestionsSectionRenderer.contents").toArray()) {
            const auto o = value.toObject();
            if (o.contains(QLatin1String("searchSuggestionRenderer"))) {
                const auto s = o.value(QLatin1String("searchSuggestionRenderer")).toObject();
                auto q = navOf(s.value(QLatin1String("navigationEndpoint"))).query;
                if (q.isEmpty())
                    q = text(s.value(QLatin1String("suggestion")));
                if (!q.isEmpty())
                    queries.append(q);
            } else if (const auto it = itemOf(o); !it.isEmpty() && it.value("kind") != QLatin1String("podcast")) {
                items.append(it);
            }
        }
    }
    return {{"queries", queries}, {"items", items}};
}

// Radio ---------------------------------------------------------------------

QVariantMap radio(const QVariantMap &raw, const QString &continuation) {
    QJsonObject body{{"isAudioOnly", true}};
    if (!continuation.isEmpty()) {
        body.insert(QStringLiteral("continuation"), continuation);
    } else {
        const auto videoId = raw.value("videoId").toString();
        auto playlistId = raw.value("playlistId").toString();
        if (playlistId.isEmpty() && !videoId.isEmpty())
            playlistId = QStringLiteral("RDAMVM") + videoId;
        if (playlistId.isEmpty())
            throw Error(QStringLiteral("No radio for this."));
        if (!videoId.isEmpty())
            body.insert(QStringLiteral("videoId"), videoId);
        body.insert(QStringLiteral("playlistId"), playlistId);
        const auto params = raw.value("params").toString();
        body.insert(QStringLiteral("params"), params.isEmpty() ? QStringLiteral("wAEB") : params);
    }
    const auto answer = call(QStringLiteral("next"), body);
    auto panel = dig(answer, u"continuationContents.playlistPanelContinuation").toObject();
    if (panel.isEmpty())
        panel = find(answer, QStringLiteral("playlistPanelRenderer")).toObject();
    return {{"songs", itemsOf(panel.value(QLatin1String("contents")).toArray())}, {"next", nextOf(panel)}};
}

QVariantMap related(const QString &videoId) {
    const auto id = around(videoId).related;
    if (id.isEmpty())
        return {{"shelves", QVariantList()}};
    const auto answer = call(QStringLiteral("browse"), {{"browseId", id}});
    return {{"shelves", shelvesOf(sectionList(answer).value(QLatin1String("contents")).toArray())}};
}

// The account's library ------------------------------------------------------

void like(const QString &videoId, bool on) {
    if (videoId.isEmpty() || !signedIn())
        return;
    call(on ? QStringLiteral("like/like") : QStringLiteral("like/removelike"), {{"target", QJsonObject{{"videoId", videoId}}}});
}

void keep(const QVariantMap &raw, bool on) {
    const auto id = raw.value("browseId").toString();
    if (id.isEmpty() || !signedIn())
        return;
    if (raw.value("kind") == QLatin1String("artist")) {
        call(on ? QStringLiteral("subscription/subscribe") : QStringLiteral("subscription/unsubscribe"), {{"channelIds", QJsonArray{id}}});
        return;
    }
    // An album is kept as the playlist of its songs.
    auto list = id.startsWith(QLatin1String("VL")) ? id.mid(2) : raw.value("playlistId").toString();
    if (list.isEmpty())
        list = open({{"browseId", id}, {"kind", raw.value("kind")}}, {}).value("playlistId").toString();
    if (!list.isEmpty())
        call(on ? QStringLiteral("like/like") : QStringLiteral("like/removelike"), {{"target", QJsonObject{{"playlistId", list}}}});
}

void remember(const QString &videoId) {
    if (videoId.isEmpty() || !signedIn())
        return;
    const auto answer = call(QStringLiteral("player"), {{"videoId", videoId}});
    QUrl url(dig(answer, u"playbackTracking.videostatsPlaybackUrl.baseUrl").toString());
    // The account's cookies go to YouTube's own servers, nowhere else.
    const auto theirs = [](const QUrl &u) {
        return u.scheme() == QLatin1String("https") && (u.host() == QLatin1String("youtube.com") || u.host().endsWith(QLatin1String(".youtube.com")));
    };
    if (!theirs(url))
        return;
    static const QString letters = QStringLiteral("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_");
    QString once;
    for (int i = 0; i < 16; ++i)
        once += letters.at(QRandomGenerator::global()->bounded(letters.size()));
    QUrlQuery query(url);
    for (const auto &p : {qMakePair(QStringLiteral("ver"), QStringLiteral("2")), qMakePair(QStringLiteral("c"), QStringLiteral("WEB_REMIX")), qMakePair(QStringLiteral("cpn"), once)}) {
        query.removeAllQueryItems(p.first);
        query.addQueryItem(p.first, p.second);
    }
    url.setQuery(query);
    const auto who = current();
    Request request;
    request.url = url;
    request.ownCookies = true;
    request.headers = {{"User-Agent", kWebAgent}, {"Origin", kMusic.toLatin1()}, {"Referer", (kMusic + QLatin1Char('/')).toLatin1()}, {"Cookie", who.cookie},
                       {"Authorization", signature(who.cookie, QDateTime::currentSecsSinceEpoch())}};
    request.guard = [theirs](const QUrl &u) { return theirs(u) ? QString() : QStringLiteral("elsewhere"); };
    Http::send(request);
}

QVariantMap library() {
    QVariantList songs, items;
    // Long lists come a hundred at a time; no more than a few thousand.
    auto page = open({{"browseId", "VLLM"}, {"kind", "playlist"}}, {});
    songs = page.value("songs").toList();
    for (int i = 0; i < 40 && !page.value("next").toString().isEmpty() && !CancelScope::cancelled(); ++i) {
        page = open({}, page.value("next").toString());
        const auto more = page.value("songs").toList();
        if (more.isEmpty())
            break;
        songs += more;
    }
    for (const auto *what : {"FEmusic_liked_playlists", "FEmusic_liked_albums", "FEmusic_library_corpus_artists"}) {
        const auto list = sectionList(call(QStringLiteral("browse"), {{"browseId", QLatin1String(what)}}));
        for (const auto &shelf : shelvesOf(list.value(QLatin1String("contents")).toArray())) {
            auto part = shelf.toMap();
            for (int i = 0; i < 20; ++i) {
                for (const auto &v : part.value("items").toList()) {
                    auto it = v.toMap();
                    const auto id = it.value("raw").toMap().value("browseId").toString();
                    // Its own "Liked music" and "New playlist" are not lists to keep.
                    if (id.isEmpty() || id == QLatin1String("VLLM") || id == QLatin1String("VLSE"))
                        continue;
                    items.append(it);
                }
                const auto next = part.value("next").toString();
                if (next.isEmpty() || CancelScope::cancelled())
                    break;
                const auto answer = call(QStringLiteral("browse"), {{"continuation", next}});
                const auto grid = answer.value(QLatin1String("continuationContents")).toObject();
                const auto o = grid.isEmpty() ? QJsonObject() : grid.begin().value().toObject();
                part = {{"items", itemsOf(o.value(o.contains(QLatin1String("items")) ? QLatin1String("items") : QLatin1String("contents")).toArray())},
                        {"next", nextOf(o)}};
            }
        }
    }
    return {{"songs", songs}, {"items", items}};
}

// Of the user's own ---------------------------------------------------------

QVariantMap mine(const QVariantList &songs, const QVariantList &artists, const std::function<void(const QVariantMap &)> &so) {
    QVariantList because, fresh, mixes, alike;
    QSet<QString> seen;
    const auto told = [&] {
        QVariantList shelves;
        const auto add = [&](const QString &title, const QVariantList &items, const QString &kind) {
            if (items.size() >= 2)
                shelves.append(QVariantMap{{"title", title}, {"subtitle", QString()}, {"kind", kind}, {"items", items}, {"wide", false}, {"more", QVariant()}});
        };
        add(QObject::tr("Your mixes"), mixes, QStringLiteral("items"));
        add(QObject::tr("New from your artists"), fresh, QStringLiteral("items"));
        shelves.append(because);
        add(QObject::tr("Artists like yours"), alike, QStringLiteral("items"));
        return QVariantMap{{"shelves", shelves}};
    };
    const auto step = [&](const auto &work) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        try {
            work();
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            return;
        }
        if (so)
            so(told());
    };
    const auto once = [&](const QVariantMap &item) {
        const auto id = item.value("id").toString();
        if (id.isEmpty() || seen.contains(id))
            return false;
        seen.insert(id);
        return true;
    };
    for (const auto &value : artists)
        seen.insert(Key + QStringLiteral("|artist|") + value.toMap().value("id").toString());
    for (const auto &value : artists) {
        const auto artist = value.toMap();
        step([&] {
            const auto page = open({{"browseId", artist.value("id")}, {"kind", "artist"}}, {});
            const auto name = page.value("title").toString();
            const auto cover = page.value("cover").toString().isEmpty() ? page.value("banner") : page.value("cover");
            if (const auto radio = page.value("radio").toMap(); !radio.value("playlistId").toString().isEmpty())
                mixes.append(QVariantMap{{"kind", "mix"}, {"id", Key + QStringLiteral("|mix|") + radio.value("playlistId").toString()},
                                         {"title", name}, {"subtitle", QObject::tr("Radio")}, {"cover", cover}, {"wide", false}, {"round", false},
                                         {"source", Key}, {"sourceName", Name}, {"raw", radio}});
            // An artist's albums and singles are listed the latest first.
            const auto year = QDate::currentDate().year();
            for (const auto &s : page.value("shelves").toList()) {
                int taken = 0;
                for (const auto &v : s.toMap().value("items").toList()) {
                    const auto it = v.toMap();
                    const auto kind = it.value("kind").toString(), line = it.value("subtitle").toString();
                    if (kind == QLatin1String("artist") && alike.size() < 12 && once(it))
                        alike.append(it);
                    if ((kind != QLatin1String("album") && kind != QLatin1String("single")) || taken == 2
                        || !(line.contains(QString::number(year)) || line.contains(QString::number(year - 1))) || !once(it))
                        continue;
                    ++taken;
                    auto entry = it;
                    // (One with and one without the strong words are one.)
                    const auto twin = [&](const QVariant &f) { return f.toMap().value("title") == entry.value("title"); };
                    if (std::any_of(fresh.cbegin(), fresh.cend(), twin))
                        continue;
                    entry.insert("subtitle", name + QStringLiteral(" · ") + line);
                    fresh.append(entry);
                }
            }
        });
    }
    for (const auto &value : songs) {
        const auto song = value.toMap();
        step([&] {
            for (const auto &s : related(song.value("raw").toMap().value("videoId").toString()).value("shelves").toList()) {
                auto shelf = s.toMap();
                if (shelf.value("kind") != QLatin1String("songs"))
                    continue;
                QVariantList items;
                for (const auto &v : shelf.value("items").toList())
                    if (once(v.toMap()))
                        items.append(v);
                if (items.size() < 4)
                    continue;
                shelf.insert("items", items);
                shelf.insert("title", QObject::tr("Because you played %1").arg(cleanTitle(song.value("title").toString())));
                shelf.insert("subtitle", QString());
                because.append(shelf);
                break;
            }
        });
    }
    return told();
}

// Lyrics --------------------------------------------------------------------

namespace {

// YouTube Music's own timed lyrics (its Android app's), as LRC.
QString timedLyrics(const QString &browseId) {
    const auto where = place();
    const QJsonObject client{{"clientName", "ANDROID_MUSIC"}, {"clientVersion", kAndroidMusicVersion}, {"androidSdkVersion", 30},
                             {"osName", "Android"},           {"osVersion", "11"},                  {"hl", where.hl},
                             {"gl", where.gl}};
    const Headers headers{{"User-Agent", QStringLiteral("com.google.android.apps.youtube.music/%1 (Linux; U; Android 11) gzip")
                                             .arg(kAndroidMusicVersion).toLatin1()},
                          {"X-YouTube-Client-Name", "21"},
                          {"X-YouTube-Client-Version", kAndroidMusicVersion.toLatin1()}};
    const auto answer = post(kMusic, QStringLiteral("browse"), {{"browseId", browseId}}, client, headers, 12000);
    QString out;
    for (const auto &value : find(answer, QStringLiteral("timedLyricsData")).toArray()) {
        const auto o = value.toObject();
        const auto start = dig(o, u"cueRange.startTimeMilliseconds");
        if (start.isUndefined())
            return {};  // untimed: the plain text below says it as well
        const qint64 ms = start.isString() ? start.toString().toLongLong() : static_cast<qint64>(start.toDouble());
        out += QStringLiteral("[%1:%2.%3]%4\n")
                   .arg(ms / 60000, 2, 10, QLatin1Char('0'))
                   .arg(ms / 1000 % 60, 2, 10, QLatin1Char('0'))
                   .arg(ms % 1000 / 10, 2, 10, QLatin1Char('0'))
                   .arg(o.value(QLatin1String("lyricLine")).toString().trimmed());
    }
    return out;
}

} // namespace

QVariantMap lyrics(const QVariantMap &song, double duration) {
    const auto videoId = song.value("raw").toMap().value("videoId").toString();
    const auto title = song.value("title").toString();
    const auto artists = song.value("artists").toStringList();
    const auto artist = artists.isEmpty() ? QString() : artists.first();
    if (duration <= 0)
        duration = song.value("duration").toDouble();
    QString lyricsId;
    try {
        if (!videoId.isEmpty())
            lyricsId = around(videoId).lyrics;
    } catch (const Error &) {
    }
    // 1. Word by word, where someone has timed them.
    if (const auto words = lyrics::wordByWord(title, artist, duration); !words.isEmpty())
        return {{"found", true}, {"lines", words.value("lines")}, {"source", words.value("credit")}};
    // 2. YouTube Music's timed lyrics.
    if (!lyricsId.isEmpty()) {
        try {
            const auto lrc = timedLyrics(lyricsId);
            if (!lrc.trimmed().isEmpty())
                return {{"found", true}, {"lrc", lrc}, {"source", Name}};
        } catch (const Error &) {
        }
    }
    // 3. LRCLIB, checked against the song.
    if (!title.isEmpty() && !artist.isEmpty()) {
        try {
            const auto found = lyrics::lrclib(title, artist, song.value("album").toString(), duration);
            if (!found.isEmpty())
                return found;
        } catch (const Error &) {
        }
    }
    // 4. YouTube Music's plain text.
    if (!lyricsId.isEmpty()) {
        const auto answer = call(QStringLiteral("browse"), {{"browseId", lyricsId}});
        const auto shelfValue = find(answer, QStringLiteral("musicDescriptionShelfRenderer"));
        const auto plain = text(dig(shelfValue, u"description")).trimmed();
        if (!plain.isEmpty())
            return {{"found", true}, {"plain", plain}, {"source", text(dig(shelfValue, u"footer")).remove(QStringLiteral("Source: "))}};
    }
    return {{"found", false}};
}

// Playback ------------------------------------------------------------------

namespace {
QMutex streamLock;
QHash<QString, QPair<qint64, QVariantMap>> streams;
// Whether the links in this answer are let through: to the end, since some
// give the first megabyte and no more.
bool linksWork(const QJsonObject &answer) {
    for (const auto &value : dig(answer, u"streamingData.adaptiveFormats").toArray()) {
        const auto format = value.toObject();
        const auto url = format.value(QLatin1String("url")).toString();
        const auto size = std::max<qint64>(format.value(QLatin1String("contentLength")).toString().toLongLong(), 2);
        if (url.isEmpty() || QUrlQuery(QUrl(url)).hasQueryItem(QStringLiteral("n")))
            continue;
        Request first;
        first.url = QUrl(url);
        first.ownCookies = true;
        first.headers = {{"User-Agent", kWebAgent}, {"Range", "bytes=" + QByteArray::number(size - 2) + '-' + QByteArray::number(size - 1)}};
        first.timeoutMs = 8000;
        first.repeatable = true;
        first.addressBound = true;
        try {
            return Http::send(first).status != 403;
        } catch (const Error &error) {
            return error.status() != 403;
        }
    }
    return true;
}

// What YouTube's player says of a video that plays. YouTube refuses (403)
// most of every song to some visitor ids, so one is tried before it is kept.
// `again`: a link did not play, so it is tried once more.
QJsonObject playerOf(const QString &videoId, bool again = false) {
    static const QRegularExpression idPattern(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
    if (!idPattern.match(videoId).hasMatch())
        throw Error(QObject::tr("This song can't be played."));
    const QJsonObject body{{"videoId", videoId}, {"contentCheckOk", true}, {"racyCheckOk", true}};
    QString refused;
    for (int left = 6;; --left) {
        const auto visitor = visitorForPlayback(refused);
        const auto answer = visionPost(QStringLiteral("player"), body, visitor);
        const auto status = dig(answer, u"playabilityStatus.status").toString();
        const auto reason = dig(answer, u"playabilityStatus.reason").toString();
        if (status != QLatin1String("OK")) {
            // A bot check: someone new is let through.
            if (left > 4 && reason.contains(QLatin1String("bot"), Qt::CaseInsensitive)) {
                refused = visitor;
                continue;
            }
            throw Error(reason.isEmpty() ? QObject::tr("This song can't be played.") : reason);
        }
        {
            QMutexLocker lock(&visitorLock);
            if (visionProven && visionVisitor == visitor && !again)
                return answer;
        }
        if (linksWork(answer)) {
            QMutexLocker lock(&visitorLock);
            if (visionVisitor == visitor && !visionProven) {
                visionProven = true;
                lock.unlock();
                Database::setPref(kPlaybackVisitor, visitor);
            }
            return answer;
        }
        if (left <= 1)
            return answer;
        refused = visitor;
    }
}

// A title or name as its words alone: "NUMB (feat. X)" is "numb".
QString wordsOf(const QString &t) {
    static const QRegularExpression guests(QStringLiteral("[(\\[]?\\b(feat|ft)\\b.*$"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression other(QStringLiteral("[^\\p{L}\\p{N}]+"));
    auto out = cleanTitle(t).normalized(QString::NormalizationForm_KD).toLower();
    out.removeIf([](QChar c) { return c.isMark(); });
    out.remove(guests);
    return out.replace(other, QStringLiteral(" ")).trimmed();
}

} // namespace

QString videoAmong(const QVariantList &videos, const QVariantMap &song) {
    static const QRegularExpression apart(QStringLiteral("\\b(lyrics?|live|cover|karaoke|remix|reaction|slowed|sped|nightcore|8d|instrumental)\\b"),
                                          QRegularExpression::CaseInsensitiveOption);
    const auto title = wordsOf(song.value("title").toString());
    QStringList artists;
    for (const auto &a : song.value("artists").toStringList())
        if (const auto w = wordsOf(a); !w.isEmpty())
            artists.append(w);
    if (title.isEmpty() || artists.isEmpty())
        return {};
    const bool plain = !song.value("title").toString().contains(apart);
    QString other;
    for (const auto &v : videos) {
        const auto m = v.toMap();
        const auto name = QLatin1Char(' ') + wordsOf(m.value("title").toString()) + QLatin1Char(' ');
        const auto by = QLatin1Char(' ') + wordsOf(m.value("artists").toStringList().join(QLatin1Char(' '))) + QLatin1Char(' ');
        // "Artist - Title", or the title under the artist's own name.
        const bool same = std::any_of(artists.cbegin(), artists.cend(), [&](const QString &a) {
            const auto one = QLatin1Char(' ') + a + QLatin1Char(' ');
            if (name.trimmed() == title)
                return by.contains(one);
            return name.startsWith(one) && name.trimmed().endsWith(QLatin1Char(' ') + title);
        });
        if (!same || (plain && m.value("title").toString().contains(apart)))
            continue;
        const auto id = m.value("raw").toMap().value("videoId").toString();
        if (m.value("official").toBool())
            return id;
        if (other.isEmpty())
            other = id;
    }
    return other;
}

QVariantMap video(const QVariantMap &song) {
    auto id = song.value("raw").toMap().value("videoId").toString();
    if (!song.value("isVideo").toBool()) {
        const auto asked = song.value("artists").toStringList().value(0) + QLatin1Char(' ') + song.value("title").toString();
        id = videoAmong(search(asked.simplified(), kVideos, {}).value("items").toList(), song);
        if (id.isEmpty())
            throw Error(QObject::tr("This song has no video."));
    }
    // Picture and sound in one, in every size it has.
    const auto url = dig(playerOf(id), u"streamingData.hlsManifestUrl").toString();
    if (url.isEmpty())
        throw Error(QObject::tr("This song has no video."));
    return {{"id", id}, {"url", url}};
}

QVariantMap stream(const QString &videoId, bool again) {
    const auto now = QDateTime::currentSecsSinceEpoch();
    {
        QMutexLocker lock(&streamLock);
        if (again)
            streams.remove(videoId);
        const auto it = streams.constFind(videoId);
        if (it != streams.constEnd() && it->first > now)
            return it->second;
    }
    const auto answer = playerOf(videoId, again);
    // The best audio that plays as it is (no "n" left to solve).
    QJsonObject best, plain;
    const auto better = [](const QJsonObject &f, const QJsonObject &than) {
        return than.isEmpty() || f.value(QLatin1String("bitrate")).toDouble() > than.value(QLatin1String("bitrate")).toDouble();
    };
    for (const auto &value : dig(answer, u"streamingData.adaptiveFormats").toArray()) {
        const auto f = value.toObject();
        const auto url = f.value(QLatin1String("url")).toString();
        if (!f.value(QLatin1String("mimeType")).toString().startsWith(QLatin1String("audio/")) || url.isEmpty())
            continue;
        if (QUrlQuery(QUrl(url)).hasQueryItem(QStringLiteral("n")))
            continue;
        // The original track, not a dub.
        const auto track = dig(f, u"audioTrack.audioIsDefault");
        if (track.isBool() && !track.toBool())
            continue;
        if (better(f, best))
            best = f;
        // The one more speakers and TVs know.
        if (f.value(QLatin1String("mimeType")).toString().startsWith(QLatin1String("audio/mp4")) && better(f, plain))
            plain = f;
    }
    QVariantMap out;
    if (!best.isEmpty()) {
        out = {{"url", best.value(QLatin1String("url")).toString()},
               {"headers", QVariantMap{{"User-Agent", QString::fromLatin1(kWebAgent)}}},
               {"mime", best.value(QLatin1String("mimeType")).toString()},
               {"bitrate", best.value(QLatin1String("bitrate")).toDouble()},
               {"loudness", dig(answer, u"playerConfig.audioConfig.loudnessDb").toDouble()}};
        if (!plain.isEmpty() && plain != best)
            out.insert(QStringLiteral("plain"), plain.value(QLatin1String("url")).toString());
    } else if (const auto hls = dig(answer, u"streamingData.hlsManifestUrl").toString(); !hls.isEmpty()) {
        out = {{"url", hls}, {"headers", QVariantMap{{"User-Agent", QString::fromLatin1(kWebAgent)}}}};
    } else {
        throw Error(QObject::tr("This song can't be played."));
    }
    // Links last hours; kept a little less than they say.
    qint64 expire = QUrlQuery(QUrl(out.value("url").toString())).queryItemValue(QStringLiteral("expire")).toLongLong();
    if (expire <= now)
        expire = now + 3600;
    QMutexLocker lock(&streamLock);
    if (streams.size() > 200)
        streams.clear();
    streams.insert(videoId, {expire - 600, out});
    return out;
}

} // namespace sc::ytm
