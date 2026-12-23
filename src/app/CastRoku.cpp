// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
#include "CastRoku.h"
#include <limits>

#include "core/StreamRelay.h"

#include <QFileInfo>
#include <QNetworkInterface>
#include <QRegularExpression>
#include <QUdpSocket>
#include <QXmlStreamReader>

namespace sc::roku {

namespace {

QString xmlText(const QByteArray &xml, const QString &tag) {
    QXmlStreamReader reader(xml);
    while (!reader.atEnd()) {
        reader.readNext();
        if (reader.isStartElement() && reader.name() == tag)
            return reader.readElementText().trimmed();
    }
    return {};
}

double millisField(const QString &text) {
    // "6916 ms" or "6916".
    const auto number = text.trimmed().split(QLatin1Char(' ')).value(0);
    bool ok = false;
    const auto ms = number.toDouble(&ok);
    return ok ? ms / 1000.0 : -1;
}

} // namespace

SsdpHit parseSsdp(const QByteArray &datagram) {
    SsdpHit hit;
    for (auto line : datagram.split('\n')) {
        line = line.trimmed();
        const auto colon = line.indexOf(':');
        if (colon <= 0)
            continue;
        const auto name = line.left(colon).trimmed().toLower();
        const auto value = QString::fromUtf8(line.mid(colon + 1).trimmed());
        if (name == QLatin1String("st") || (name == QLatin1String("nt") && hit.st.isEmpty()))
            hit.st = value;
        else if (name == QLatin1String("location"))
            hit.location = QUrl(value);
        else if (name == QLatin1String("usn"))
            hit.usn = value;
    }
    return hit;
}

bool isRokuHit(const SsdpHit &hit) {
    if (hit.st.contains(QLatin1String("roku:ecp"), Qt::CaseInsensitive))
        return true;
    if (hit.usn.contains(QLatin1String("roku:ecp"), Qt::CaseInsensitive))
        return true;
    return hit.location.port() == kEcpPort;
}

QVariantMap parseDeviceInfo(const QByteArray &xml) {
    if (!xml.contains("<device-info") && !xml.contains("<device-info>"))
        return {};
    const auto vendor = xmlText(xml, QStringLiteral("vendor-name"));
    const auto serial = xmlText(xml, QStringLiteral("serial-number"));
    if (vendor.isEmpty() && serial.isEmpty() && xmlText(xml, QStringLiteral("model-name")).isEmpty())
        return {};
    QString name = xmlText(xml, QStringLiteral("user-device-name"));
    if (name.isEmpty())
        name = xmlText(xml, QStringLiteral("friendly-device-name"));
    if (name.isEmpty())
        name = xmlText(xml, QStringLiteral("default-device-name"));
    if (name.isEmpty())
        name = xmlText(xml, QStringLiteral("friendly-model-name"));
    if (name.isEmpty())
        name = xmlText(xml, QStringLiteral("model-name"));
    return {{QStringLiteral("name"), name},
            {QStringLiteral("model"), xmlText(xml, QStringLiteral("friendly-model-name"))},
            {QStringLiteral("serial"), serial},
            {QStringLiteral("vendor"), vendor}};
}

QVariantMap parseMediaPlayer(const QByteArray &xml) {
    if (!xml.contains("<player"))
        return {};
    QXmlStreamReader reader(xml);
    QString state;
    bool error = false;
    double position = -1, duration = -1;
    while (!reader.atEnd()) {
        reader.readNext();
        if (!reader.isStartElement())
            continue;
        if (reader.name() == QLatin1String("player")) {
            const auto attrs = reader.attributes();
            state = attrs.value(QLatin1String("state")).toString();
            error = attrs.value(QLatin1String("error")) == QLatin1String("true");
        } else if (reader.name() == QLatin1String("position")) {
            position = millisField(reader.readElementText());
        } else if (reader.name() == QLatin1String("duration") || reader.name() == QLatin1String("runtime")) {
            const auto value = millisField(reader.readElementText());
            if (value > duration)
                duration = value;
        }
    }
    if (state.isEmpty() && position < 0)
        return {};
    return {{QStringLiteral("state"), state},
            {QStringLiteral("error"), error},
            {QStringLiteral("position"), position},
            {QStringLiteral("duration"), duration}};
}

QString videoFormat(bool hls, const QUrl &url) {
    if (hls || looksLikeHls(url))
        return QStringLiteral("hls");
    const auto suffix = QFileInfo(url.path()).suffix().toLower();
    if (suffix == QLatin1String("mkv"))
        return QStringLiteral("mkv");
    if (suffix == QLatin1String("mpd"))
        return QStringLiteral("dash");
    return QStringLiteral("mp4");
}

bool looksLikeHls(const QUrl &url, bool demuxerHint) {
    if (demuxerHint)
        return true;
    const auto path = url.path().toLower();
    if (path.endsWith(QLatin1String(".m3u8")) || path.endsWith(QLatin1String(".m3u")))
        return true;
    if (url.toString().contains(QLatin1String("m3u8"), Qt::CaseInsensitive))
        return true;
    const auto suffix = QFileInfo(url.path()).suffix().toLower();
    if (suffix == QLatin1String("mpd") || suffix == QLatin1String("mp4") || suffix == QLatin1String("mkv") ||
        suffix == QLatin1String("webm") || suffix == QLatin1String("m4v"))
        return false;
    // Anime CDNs often serve HLS from extension-less addresses; SCANCORE's
    // relay already treats those as streams that need undoing.
    return video::StreamRelay::wanted(url);
}

QUrl ecpUrl(const QHostAddress &host, int port, const QString &pathAndQuery) {
    QUrl url;
    url.setScheme(QStringLiteral("http"));
    url.setHost(host.toString());
    url.setPort(port > 0 ? port : kEcpPort);
    const auto q = pathAndQuery.indexOf(QLatin1Char('?'));
    if (q < 0) {
        url.setPath(pathAndQuery.startsWith(QLatin1Char('/')) ? pathAndQuery : QLatin1Char('/') + pathAndQuery);
    } else {
        url.setPath(pathAndQuery.left(q));
        url.setQuery(pathAndQuery.mid(q + 1));
    }
    return url;
}

QList<AppInfo> parseApps(const QByteArray &xml) {
    QList<AppInfo> apps;
    QXmlStreamReader reader(xml);
    while (!reader.atEnd()) {
        reader.readNext();
        if (!reader.isStartElement() || reader.name() != QLatin1String("app"))
            continue;
        AppInfo app;
        app.id = reader.attributes().value(QLatin1String("id")).toString().trimmed();
        app.name = reader.readElementText(QXmlStreamReader::SkipChildElements).trimmed();
        if (!app.id.isEmpty())
            apps.append(app);
    }
    return apps;
}

QString pickReceiver(const QList<AppInfo> &apps) {
    for (const auto &app : apps)
        if (app.id == kPlayOnRokuId)
            return app.id;
    for (const auto &app : apps)
        if (app.id == kMediaAssistantId)
            return app.id;
    return {};
}

bool ecpSuccess(int status) { return status == 200 || status == 204 || (status >= 200 && status < 300); }

QString parseActiveAppId(const QByteArray &xml) {
    QXmlStreamReader reader(xml);
    while (!reader.atEnd()) {
        reader.readNext();
        if (reader.isStartElement() && reader.name() == QLatin1String("app"))
            return reader.attributes().value(QLatin1String("id")).toString().trimmed();
    }
    return {};
}

bool subtitleUrlForRoku(const QString &url) {
    const auto path = QUrl(url).path().toLower();
    return path.endsWith(QLatin1String(".srt")) || path.endsWith(QLatin1String(".ttml")) || path.endsWith(QLatin1String(".dfxp"))
        || path.endsWith(QLatin1String(".vtt")) || path.endsWith(QLatin1String(".ass")) || path.endsWith(QLatin1String(".ssa"));
}

QUrl playOnRokuUrl(const QHostAddress &host, int port, const QString &mediaUrl, const QString &title, const QString &format, bool launch,
                   const QString &appId, const QString &subsUrl) {
    // /input/<id> is only valid for the built-in Play on Roku channel 15985.
    // Third-party receivers such as Media Assistant take /input with no id.
    const QString path = launch ? QStringLiteral("/launch/") + appId
                         : appId == kPlayOnRokuId ? QStringLiteral("/input/") + appId
                                                  : QStringLiteral("/input");
    QUrl url = ecpUrl(host, port, path);
    // QUrlQuery::FullyEncoded leaves ':', '/', '(' and ')' raw. Roku ECP and
    // Media Assistant require every value percent-encoded, including those.
    const auto encoded = [](const QString &value) { return QString::fromLatin1(QUrl::toPercentEncoding(value)); };
    QStringList query;
    const auto add = [&](const QString &key, const QString &value) {
        query.append(key + QLatin1Char('=') + encoded(value));
    };
    add(QStringLiteral("u"), mediaUrl);
    add(QStringLiteral("t"), QStringLiteral("v"));
    if (appId == kPlayOnRokuId)
        add(QStringLiteral("k"), QStringLiteral("(null)"));
    if (!format.isEmpty())
        add(QStringLiteral("videoFormat"), format);
    if (!title.isEmpty())
        add(QStringLiteral("videoName"), title);
    if (subtitleUrlForRoku(subsUrl))
        add(QStringLiteral("videoSubs"), subsUrl);
    url.setQuery(query.join(QLatin1Char('&')), QUrl::StrictMode);
    return url;
}

QUrl songOnRokuUrl(const QHostAddress &host, int port, const Song &song, bool launch, const QString &appId) {
    const QString path = launch ? QStringLiteral("/launch/") + appId
                         : appId == kPlayOnRokuId ? QStringLiteral("/input/") + appId
                                                  : QStringLiteral("/input");
    QUrl url = ecpUrl(host, port, path);
    QStringList query;
    const auto add = [&](const QString &key, const QString &value) {
        if (!value.isEmpty())
            query.append(key + QLatin1Char('=') + QString::fromLatin1(QUrl::toPercentEncoding(value)));
    };
    const auto format = song.type.contains(QLatin1String("mpegurl"), Qt::CaseInsensitive) ? QStringLiteral("hls")
                        : song.type == QLatin1String("audio/mpeg")                         ? QStringLiteral("mp3")
                        : song.type == QLatin1String("audio/mp4")                          ? QStringLiteral("m4a")
                                                                                           : song.type.section(QLatin1Char('/'), 1);
    add(QStringLiteral("u"), song.url);
    add(QStringLiteral("t"), QStringLiteral("a"));
    if (appId == kPlayOnRokuId)
        add(QStringLiteral("k"), QStringLiteral("(null)"));
    add(QStringLiteral("songFormat"), format);
    add(QStringLiteral("songName"), song.title);
    add(QStringLiteral("artistName"), song.artist);
    if (song.cover.startsWith(QLatin1String("http")))
        add(QStringLiteral("albumArtUrl"), song.cover);
    url.setQuery(query.join(QLatin1Char('&')), QUrl::StrictMode);
    return url;
}

QByteArray playlistFrom(const QByteArray &playlist, double startAt) {
    if (startAt <= 0.5 || !playlist.startsWith("#EXTM3U"))
        return playlist;
    // Never drop the start of a live window or implicit byte range.
    if (playlist.contains("#EXT-X-STREAM-INF") || !playlist.contains("#EXT-X-ENDLIST") ||
        playlist.contains("#EXT-X-BYTERANGE"))
        return playlist;

    const auto lines = QString::fromUtf8(playlist).split(QLatin1Char('\n'));
    QStringList header, kept;
    qint64 sequence = 0, skipped = 0;
    QString pending;
    double at = 0;
    bool skipping = true;
    static const QRegularExpression extinf(QStringLiteral(R"(#EXTINF:([0-9.]+))"));

    auto flushHeader = [&](const QString &line) {
        if (skipping)
            header.append(line);
        else
            kept.append(line);
    };

    for (auto line : lines) {
        const auto trimmed = line.trimmed();
        if (trimmed.startsWith(QLatin1String("#EXT-X-MEDIA-SEQUENCE:"))) {
            sequence = trimmed.section(QLatin1Char(':'), 1).toLongLong();
            continue;
        }
        if (trimmed.startsWith(QLatin1String("#EXTINF:"))) {
            pending = trimmed;
            continue;
        }
        if (trimmed.isEmpty())
            continue;
        if (trimmed.startsWith(QLatin1Char('#'))) {
            // Tags that belong with the next segment stay with it; the rest
            // are playlist headers (target duration, map, version).
            if (trimmed.startsWith(QLatin1String("#EXT-X-DISCONTINUITY")) || trimmed.startsWith(QLatin1String("#EXT-X-KEY")) ||
                trimmed.startsWith(QLatin1String("#EXT-X-MAP")) || trimmed.startsWith(QLatin1String("#EXT-X-BYTERANGE")) ||
                trimmed.startsWith(QLatin1String("#EXT-X-PROGRAM-DATE-TIME"))) {
                if (!skipping)
                    kept.append(trimmed);
                else if (trimmed.startsWith(QLatin1String("#EXT-X-MAP")) || trimmed.startsWith(QLatin1String("#EXT-X-KEY")))
                    header.append(trimmed);
            } else {
                flushHeader(trimmed);
            }
            continue;
        }
        const auto match = extinf.match(pending);
        const double length = match.hasMatch() ? match.captured(1).toDouble() : 0;
        if (skipping && at + length <= startAt) {
            at += length;
            ++skipped;
            pending.clear();
            continue;
        }
        skipping = false;
        if (!pending.isEmpty())
            kept.append(pending);
        kept.append(trimmed);
        pending.clear();
        at += length;
    }

    if (skipping || skipped == 0 || sequence < 0 || sequence > std::numeric_limits<qint64>::max() - skipped)
        return playlist;
    header.insert(1, QStringLiteral("#EXT-X-MEDIA-SEQUENCE:%1").arg(sequence + skipped));
    return (header + kept).join(QLatin1Char('\n')).toUtf8() + '\n';
}

bool lanInterfaceName(const QString &name) {
    const auto n = name.toLower();
    if (n.startsWith(QLatin1String("rmnet")) || n.startsWith(QLatin1String("ccmni")) || n.startsWith(QLatin1String("tun")) ||
        n.startsWith(QLatin1String("tap")) || n.startsWith(QLatin1String("ppp")) || n.startsWith(QLatin1String("wwan")) ||
        n.startsWith(QLatin1String("dummy")) || n.contains(QLatin1String("vpn")))
        return false;
    return true;
}

QHostAddress lanAddressFor(const QHostAddress &device) {
    if (device.protocol() == QAbstractSocket::IPv4Protocol && !device.isLoopback()) {
        QUdpSocket probe;
        probe.connectToHost(device, 9);
        if (probe.waitForConnected(300)) {
            const auto local = probe.localAddress();
            if (local.protocol() == QAbstractSocket::IPv4Protocol && !local.isLoopback() && !local.isLinkLocal())
                return local;
        }
    }
    QHostAddress chosen;
    for (const auto &interface : QNetworkInterface::allInterfaces()) {
        if (!(interface.flags() & QNetworkInterface::IsUp) || (interface.flags() & QNetworkInterface::IsLoopBack))
            continue;
        if (!lanInterfaceName(interface.name()) && !lanInterfaceName(interface.humanReadableName()))
            continue;
        for (const auto &entry : interface.addressEntries()) {
            if (entry.ip().protocol() != QAbstractSocket::IPv4Protocol || entry.ip().isLoopback() || entry.ip().isLinkLocal())
                continue;
            if (!device.isNull() && device.isInSubnet(entry.ip(), entry.prefixLength()))
                return entry.ip();
            if (chosen.isNull())
                chosen = entry.ip();
        }
    }
    return chosen;
}

QString limitedControlMessage() {
    return QStringLiteral("On the Roku, set Settings → System → Advanced system settings → Control by mobile apps to Enabled, then try again.");
}

QString playFailedMessage(int status) {
    if (status == 403)
        return limitedControlMessage();
    if (status == 404)
        return QStringLiteral("This Roku has no Play on Roku (HTTP 404). Install Media Assistant from the Roku Channel Store, then cast again.");
    if (status > 0)
        return QStringLiteral("The Roku refused playback (HTTP %1).").arg(status);
    return QStringLiteral("The Roku did not start playback.");
}

} // namespace sc::roku
