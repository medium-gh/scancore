#include "CastProxy.h"

#include "CastRoku.h"
#include "core/Http.h"
#include "core/SubtitleConvert.h"

#include <QUdpSocket>

#include <QByteArrayList>
#include <QDeadlineTimer>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QNetworkAccessManager>
#include <QNetworkInterface>
#include <QNetworkReply>
#include <QPointer>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QTcpSocket>
#include <QTimer>

namespace sc {

namespace {

// Kept in memory per connection before reading from the source pauses.
constexpr qint64 kHighWater = 4 * 1024 * 1024;
constexpr qint64 kChunk = 256 * 1024;

const QByteArray kCors = "Access-Control-Allow-Origin: *\r\n"
                         "Access-Control-Allow-Headers: Range, Content-Type\r\n"
                         "Access-Control-Expose-Headers: Content-Length, Content-Range, Accept-Ranges\r\n";

QByteArray reason(int status) {
    switch (status) {
    case 200: return "OK";
    case 204: return "No Content";
    case 206: return "Partial Content";
    case 400: return "Bad Request";
    case 403: return "Forbidden";
    case 404: return "Not Found";
    case 416: return "Range Not Satisfiable";
    default: return status >= 500 ? "Bad Gateway" : "Error";
    }
}

void respond(QTcpSocket *socket, int status, const QByteArray &type = {}, const QByteArray &body = {}, const QByteArray &extra = {}, bool headOnly = false) {
    QByteArray head = "HTTP/1.1 " + QByteArray::number(status) + ' ' + reason(status) + "\r\n" + kCors + "Connection: close\r\n";
    if (!type.isEmpty())
        head += "Content-Type: " + type + "\r\n";
    head += "Content-Length: " + QByteArray::number(body.size()) + "\r\n" + extra + "\r\n";
    socket->write(headOnly ? head : head + body);
    socket->disconnectFromHost();
}

QByteArray typeFor(const QString &path) {
    const auto suffix = QFileInfo(path).suffix().toLower();
    if (suffix == QLatin1String("m3u8"))
        return "application/vnd.apple.mpegurl";
    if (suffix == QLatin1String("ts"))
        return "video/mp2t";
    if (suffix == QLatin1String("m4s") || suffix == QLatin1String("mp4") || suffix == QLatin1String("m4v"))
        return "video/mp4";
    if (suffix == QLatin1String("mkv"))
        return "video/x-matroska";
    if (suffix == QLatin1String("webm"))
        return "video/webm";
    if (suffix == QLatin1String("vtt"))
        return "text/vtt; charset=utf-8";
    if (suffix == QLatin1String("aac"))
        return "audio/aac";
    if (suffix == QLatin1String("m4a"))
        return "audio/mp4";
    if (suffix == QLatin1String("mp3"))
        return "audio/mpeg";
    if (suffix == QLatin1String("jpg") || suffix == QLatin1String("jpeg"))
        return "image/jpeg";
    if (suffix == QLatin1String("png"))
        return "image/png";
    if (suffix == QLatin1String("webp"))
        return "image/webp";
    return "application/octet-stream";
}

// SubRip to WebVTT (Chromecast reads only WebVTT): a header, and dots for
// the commas in the times.
QByteArray srtToVtt(const QByteArray &srt) {
    static const QRegularExpression times(QStringLiteral(R"((\d\d:\d\d:\d\d),(\d\d\d))"));
    auto text = QString::fromUtf8(srt);
    text.remove(QChar(0xFEFF));
    text.replace(times, QStringLiteral("\\1.\\2"));
    return "WEBVTT\n\n" + text.toUtf8();
}

// bytes=a-b of a Range header, against a size; false when it does not fit.
bool parseRange(const QByteArray &range, qint64 size, qint64 &from, qint64 &to) {
    from = 0;
    to = size - 1;
    if (range.isEmpty())
        return true;
    const auto spec = range.mid(range.indexOf('=') + 1).split(',').first().trimmed();
    const auto dash = spec.indexOf('-');
    if (dash < 0)
        return false;
    const auto left = spec.left(dash), right = spec.mid(dash + 1);
    if (left.isEmpty()) {
        from = std::max<qint64>(0, size - right.toLongLong());
    } else {
        from = left.toLongLong();
        if (!right.isEmpty())
            to = std::min(size - 1, right.toLongLong());
    }
    return from <= to && from < size;
}

} // namespace

bool CastProxy::Share::allows(const QUrl &url) const {
    const auto key = url.toEncoded();
    return allowed.contains(key) || older.contains(key);
}

void CastProxy::Share::allow(const QUrl &url) {
    if (allowed.size() >= 20000) {
        older = std::move(allowed);
        allowed = {};
    }
    allowed.insert(url.toEncoded());
}

CastProxy::CastProxy(QObject *parent) : QObject(parent), m_network(appManager(this)) {
    m_network->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
    connect(&m_server, &QTcpServer::newConnection, this, [this] {
        while (auto *socket = m_server.nextPendingConnection()) {
            // A few receivers fetch at once; more is someone else.
            if (m_server.findChildren<QTcpSocket *>().size() > 64) {
                socket->abort();
                socket->deleteLater();
                continue;
            }
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            connect(socket, &QTcpSocket::readyRead, this, [this, socket] { serve(socket); });
            // The request's head comes within a few seconds, or the
            // connection goes.
            QTimer::singleShot(15000, socket, [socket] {
                if (!socket->property("served").toBool())
                    socket->abort();
            });
        }
    });
}

bool CastProxy::ensureListening() {
    return m_server.isListening() || m_server.listen(QHostAddress::AnyIPv4, 0);
}

QHostAddress CastProxy::reachableAddress(const QHostAddress &device) {
    if (device.isLoopback())
        return QHostAddress::LocalHost;
    return roku::lanAddressFor(device);
}

QString CastProxy::base(const QHostAddress &device) const {
    const auto chosen = reachableAddress(device);
    return chosen.isNull() ? QString() : QStringLiteral("http://%1:%2").arg(chosen.toString()).arg(m_server.serverPort());
}

QString CastProxy::wrap(const QString &token, const QUrl &target) const {
    // The last part of the address stays at the end, so receivers that go
    // by the name (.m3u8, .vtt) see it.
    auto name = QFileInfo(target.path()).fileName();
    if (name.isEmpty())
        name = QStringLiteral("media");
    // Roku decides HLS vs MP4 from videoFormat and from the path suffix.
    if (m_shares.value(token).asSrt)
        name = QStringLiteral("subs.srt");
    else if (m_shares.value(token).playlist && m_shares.value(token).root == target && !name.contains(QLatin1Char('.')))
        name += QLatin1String(".m3u8");
    return QStringLiteral("%1/r/%2/%3/%4")
        .arg(m_host, token, QString::fromLatin1(target.toEncoded().toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals)),
             QString::fromLatin1(QUrl::toPercentEncoding(name)));
}

QString CastProxy::shareSubtitle(const QUrl &url, const Headers &headers, const QHostAddress &device, double startAt) {
    if (!url.isValid() || (url.scheme() != "http" && url.scheme() != "https"))
        return {};
    const auto shared = share(url, headers, device, startAt);
    if (shared.isEmpty())
        return {};
    const auto token = QUrl(shared).path().split(QLatin1Char('/'), Qt::SkipEmptyParts).value(1);
    if (auto share = m_shares.find(token); share != m_shares.end())
        share->asSrt = true;
    return wrap(token, url);
}

QString CastProxy::share(const QUrl &url, const Headers &headers, const QHostAddress &device, double startAt, bool playlist,
                         const QByteArray &type) {
    if (!ensureListening())
        return {};
    m_host = base(device);
    if (m_host.isEmpty())
        return {};
    // 128 random bits from the system's generator: tokens are seen on the
    // network, never guessed.
    quint64 bits[2];
    QRandomGenerator::system()->fillRange(bits);
    const auto token = QString::number(bits[0], 36) + QString::number(bits[1], 36);
    if (url.scheme() == QLatin1String("content")) {
        Share share;
        share.content = url.toString(QUrl::FullyEncoded);
        share.type = type;
        m_shares.insert(token, share);
        return QStringLiteral("%1/c/%2/song").arg(m_host, token);
    }
    if (url.isLocalFile()) {
        const QFileInfo file(url.toLocalFile());
        Share share;
        share.headers = headers;
        share.type = type;
        share.folder = file.absolutePath();
        share.file = file.fileName();
        share.startAt = startAt;
        share.playlist = playlist || file.fileName().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive);
        m_shares.insert(token, share);
        return QStringLiteral("%1/f/%2/%3").arg(m_host, token, QString::fromLatin1(QUrl::toPercentEncoding(file.fileName())));
    }
    Share share;
    share.headers = headers;
    share.type = type;
    share.root = url;
    share.allow(url);
    share.startAt = startAt;
    share.playlist = playlist || url.path().contains(QLatin1String(".m3u8"), Qt::CaseInsensitive) ||
                     url.toString().contains(QLatin1String("m3u8"), Qt::CaseInsensitive);
    m_shares.insert(token, share);
    return wrap(token, url);
}

void CastProxy::clear() { m_shares.clear(); }

QByteArray CastProxy::rewritePlaylist(const QByteArray &playlist, const QUrl &base, const std::function<QString(const QUrl &)> &wrap) {
    static const QRegularExpression uri(QStringLiteral(R"re(URI="([^"]*)")re"));
    QStringList out;
    for (auto line : QString::fromUtf8(playlist).split(QLatin1Char('\n'))) {
        line = line.trimmed();
        if (line.startsWith(QLatin1Char('#'))) {
            if (const auto m = uri.match(line); m.hasMatch())
                line.replace(m.capturedStart(1), m.capturedLength(1), wrap(base.resolved(QUrl(m.captured(1)))));
        } else if (!line.isEmpty()) {
            line = wrap(base.resolved(QUrl(line)));
        }
        out.append(line);
    }
    return out.join(QLatin1Char('\n')).toUtf8();
}

void CastProxy::serve(QTcpSocket *socket) {
    // One request per connection; its head only (receivers send no body).
    auto buffer = socket->property("head").toByteArray() + socket->readAll();
    const auto end = buffer.indexOf("\r\n\r\n");
    if (end < 0) {
        if (buffer.size() > 16384)
            socket->abort();
        else
            socket->setProperty("head", buffer);
        return;
    }
    disconnect(socket, &QTcpSocket::readyRead, this, nullptr);
    socket->setProperty("served", true);
    const auto lines = buffer.left(end).split('\n');
    const auto request = lines.value(0).trimmed().split(' ');
    const auto method = request.value(0);
    QByteArray range;
    for (int i = 1; i < lines.size(); ++i)
        if (lines[i].toLower().startsWith("range:"))
            range = lines[i].mid(6).trimmed();
    if (method == "OPTIONS")
        return respond(socket, 204);
    if (method != "GET" && method != "HEAD")
        return respond(socket, 400);
    const bool head = method == "HEAD";
    const auto parts = QString::fromLatin1(request.value(1)).split(QLatin1Char('/'), Qt::SkipEmptyParts);
    if (parts.size() < 3 || !m_shares.contains(parts[1]))
        return respond(socket, 404);
    const auto &share = m_shares[parts[1]];
    if (parts[0] == QLatin1String("c") && !share.content.isEmpty())
        return sendFile(socket, share.content, range, head, share.type);
    if (parts[0] == QLatin1String("f") && !share.folder.isEmpty()) {
        // Within the download's folder only.
        const auto relative = QDir::cleanPath(QUrl::fromPercentEncoding(parts.mid(2).join(QLatin1Char('/')).toLatin1()));
        if (relative.startsWith(QLatin1String("..")) || QDir::isAbsolutePath(relative))
            return respond(socket, 403);
        // The shared file only; a downloaded playlist also its parts beside
        // it (media, keys and subtitles; no other files of the folder).
        const bool playlist = share.file.endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive);
        const bool part = typeFor(relative) != "application/octet-stream" ||
                          QFileInfo(relative).suffix().compare(QLatin1String("key"), Qt::CaseInsensitive) == 0;
        if (relative != share.file && (!playlist || !part))
            return respond(socket, 403);
        const auto path = share.folder + QLatin1Char('/') + relative;
        if (relative.endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive) && share.startAt > 0.5) {
            QFile playlist(path);
            if (!playlist.open(QIODevice::ReadOnly))
                return respond(socket, 404);
            auto body = playlist.readAll();
            body = rewritePlaylist(body, QUrl::fromLocalFile(path), [&](const QUrl &u) {
                const auto name = QFileInfo(u.toLocalFile().isEmpty() ? u.path() : u.toLocalFile()).fileName();
                return QStringLiteral("%1/f/%2/%3").arg(m_host, parts[1], QString::fromLatin1(QUrl::toPercentEncoding(name)));
            });
            body = roku::playlistFrom(body, share.startAt);
            return respond(socket, 200, "application/vnd.apple.mpegurl", body, {}, head);
        }
        return sendFile(socket, path, range, head, relative == share.file ? share.type : QByteArray());
    }
    if (parts[0] == QLatin1String("r") && share.folder.isEmpty()) {
        const QUrl target = QUrl::fromEncoded(QByteArray::fromBase64(parts[2].toLatin1(), QByteArray::Base64UrlEncoding));
        if (!target.isValid() || (target.scheme() != QLatin1String("https") && target.scheme() != QLatin1String("http")))
            return respond(socket, 400);
        if (!share.allows(target))
            return respond(socket, 403);
        return relay(socket, parts[1], target, range, head);
    }
    respond(socket, 404);
}

void CastProxy::sendFile(QTcpSocket *socket, const QString &path, const QByteArray &range, bool head, const QByteArray &type) {
    auto *file = new QFile(path, socket);
    if (!file->open(QIODevice::ReadOnly))
        return respond(socket, 404);
    const qint64 size = file->size();
    qint64 from, to;
    if (!parseRange(range, size, from, to))
        return respond(socket, 416, {}, {}, "Content-Range: bytes */" + QByteArray::number(size) + "\r\n");
    const bool partial = !range.isEmpty();
    QByteArray headers = "HTTP/1.1 " + QByteArray(partial ? "206 Partial Content" : "200 OK") + "\r\n" + kCors +
                         "Connection: close\r\nAccept-Ranges: bytes\r\nContent-Type: " + (type.isEmpty() ? typeFor(path) : type) +
                         "\r\nContent-Length: " + QByteArray::number(to - from + 1) + "\r\n";
    if (partial)
        headers += "Content-Range: bytes " + QByteArray::number(from) + '-' + QByteArray::number(to) + '/' + QByteArray::number(size) + "\r\n";
    socket->write(headers + "\r\n");
    if (head) {
        socket->disconnectFromHost();
        return;
    }
    file->seek(from);
    auto left = std::make_shared<qint64>(to - from + 1);
    const auto pump = [socket, file, left] {
        while (*left > 0 && socket->bytesToWrite() < kHighWater) {
            const auto data = file->read(std::min(kChunk, *left));
            if (data.isEmpty())
                break;
            *left -= data.size();
            socket->write(data);
        }
        if (*left <= 0 || file->atEnd())
            socket->disconnectFromHost();
    };
    connect(socket, &QTcpSocket::bytesWritten, file, pump);
    pump();
}

// Up to four requests in flight. Store each part at its original index so
// the receiver always gets cues in playlist order. Abort on the first error.
struct CastProxy::SubtitleBatch {
    QList<QUrl> parts;
    QByteArrayList bodies;
    QDeadlineTimer deadline{30000};
    int next = 0;
    int completed = 0;
    qsizetype bytes = 0;
    bool done = false;
    bool head = false;
};

void CastProxy::subtitlePart(QTcpSocket *socket, const QString &token, const std::shared_ptr<SubtitleBatch> &batch) {
    if (batch->done)
        return;
    if (!m_shares.contains(token) || batch->deadline.hasExpired()) {
        batch->done = true;
        return respond(socket, 502);
    }
    if (batch->next >= batch->parts.size())
        return;
    const int index = batch->next++;
    QNetworkRequest request(batch->parts.at(index));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::SameOriginRedirectPolicy);
    request.setTransferTimeout(int(batch->deadline.remainingTime()) + 1);
    request.setHeader(QNetworkRequest::UserAgentHeader, Http::userAgent());
    for (const auto &[name, value] : m_shares.value(token).headers)
        request.setRawHeader(name, value);
    auto *reply = m_network->get(request);
    reply->setParent(socket);
    reply->setReadBufferSize(kHighWater + 1);
    connect(reply, &QNetworkReply::readyRead, reply, [reply] {
        if (reply->bytesAvailable() > kHighWater)
            reply->abort();
    });
    connect(reply, &QNetworkReply::finished, this, [this, socket, token, batch, reply, index] {
        reply->deleteLater();
        if (batch->done)
            return;
        batch->bytes += reply->bytesAvailable();
        if (reply->error() != QNetworkReply::NoError || batch->bytes > kHighWater || !m_shares.contains(token)) {
            batch->done = true;
            return respond(socket, 502);
        }
        batch->bodies[index] = reply->readAll();
        if (++batch->completed < batch->parts.size())
            return subtitlePart(socket, token, batch);
        batch->done = true;
        const auto body = subs::toSrt(batch->bodies.join("\n\n"), m_shares.value(token).startAt);
        respond(socket, body.isEmpty() ? 502 : 200, "application/x-subrip; charset=utf-8", body, {}, batch->head);
    });
}

void CastProxy::relay(QTcpSocket *socket, const QString &token, const QUrl &target, const QByteArray &range, bool head) {
    QNetworkRequest request(target);
    request.setHeader(QNetworkRequest::UserAgentHeader, Http::userAgent());
    for (const auto &[name, value] : m_shares.value(token).headers)
        request.setRawHeader(name, value);
    if (!range.isEmpty() && !m_shares.value(token).asSrt)
        request.setRawHeader("Range", range);
    request.setTransferTimeout(60000);
    const auto path = target.path().toLower();
    // Playlists are rewritten as a whole. A HEAD would come back empty, so
    // fetch the body even when the TV only asked for headers (Roku does).
    const bool playlist = path.endsWith(QLatin1String(".m3u8")) || path.endsWith(QLatin1String(".m3u")) ||
                          (m_shares.value(token).playlist && target == m_shares.value(token).root);
    const bool asSrt = m_shares.value(token).asSrt;
    auto *reply = (head && !playlist && !asSrt && !path.endsWith(QLatin1String(".srt"))) ? m_network->head(request) : m_network->get(request);
    // Goes with the connection.
    reply->setParent(socket);
    reply->setReadBufferSize(kHighWater + 1);
    QPointer<QTcpSocket> client(socket);
    // Playlists are rewritten and SubRip turned into WebVTT, so they come
    // whole; everything else streams.
    auto whole = std::make_shared<bool>(playlist || asSrt || path.endsWith(QLatin1String(".srt")));
    auto started = std::make_shared<bool>(false);
    const auto start = [=, this] {
        if (*started || !client)
            return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const auto type = reply->header(QNetworkRequest::ContentTypeHeader).toByteArray();
        if (type.toLower().contains("mpegurl"))
            *whole = true;
        else if (playlist && !asSrt && type.toLower().startsWith("video/") && !path.endsWith(".m3u8") && !path.endsWith(".m3u"))
            *whole = false; // An extensionless direct video can look like HLS until the headers arrive.
        if (*whole)
            return;
        *started = true;
        QByteArray headers = "HTTP/1.1 " + QByteArray::number(status ? status : 502) + ' ' + reason(status) + "\r\n" + kCors +
                             "Connection: close\r\nAccept-Ranges: bytes\r\n";
        // Media parts by their name (servers often label them wrongly, or
        // as images to disguise them), anything else as the server says.
        const auto share = m_shares.value(token);
        const auto known = !share.type.isEmpty() && target == share.root ? share.type : typeFor(path);
        headers += "Content-Type: " + (known != "application/octet-stream" || type.isEmpty() ? known : type) + "\r\n";
        for (const auto *name : {"Content-Length", "Content-Range"})
            if (reply->hasRawHeader(name))
                headers += QByteArray(name) + ": " + reply->rawHeader(name) + "\r\n";
        client->write(headers + "\r\n");
        if (head)
            client->disconnectFromHost();
    };
    const auto pump = [=] {
        if (head || !client || !*started)
            return;
        while (reply->bytesAvailable() > 0 && client->bytesToWrite() < kHighWater)
            client->write(reply->read(kChunk));
    };
    connect(reply, &QNetworkReply::metaDataChanged, socket, start);
    connect(reply, &QNetworkReply::readyRead, socket, [=] {
        start();
        if (*whole && reply->bytesAvailable() > kHighWater)
            return reply->abort();
        pump();
    });
    connect(socket, &QTcpSocket::bytesWritten, reply, pump);
    connect(socket, &QTcpSocket::disconnected, reply, [reply] { reply->abort(); });
    connect(reply, &QNetworkReply::finished, this, [=, this] {
        if (!client || client->state() != QAbstractSocket::ConnectedState)
            return;
        if (*whole) {
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (reply->error() != QNetworkReply::NoError || !m_shares.contains(token))
                return respond(client, 502);
            auto body = reply->readAll();
            QByteArray type = "application/vnd.apple.mpegurl";
            if (asSrt) {
                if (body.startsWith("#EXTM3U")) {
                    QList<QUrl> parts;
                    const auto base = reply->url();
                    for (auto line : QString::fromUtf8(body).split(QLatin1Char('\n'))) {
                        line = line.trimmed();
                        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
                            continue;
                        const auto part = base.resolved(QUrl(line));
                        if (parts.size() >= 512 || !part.isValid() || part.scheme() != base.scheme() ||
                            part.authority() != base.authority())
                            return respond(client, 502);
                        parts.append(part);
                    }
                    if (parts.isEmpty())
                        return respond(client, 502);
                    const auto batch = std::make_shared<SubtitleBatch>();
                    batch->parts = parts;
                    batch->bodies.resize(parts.size());
                    batch->head = head;
                    for (int i = 0; i < 4; ++i)
                        subtitlePart(client, token, batch);
                    return;
                }
                body = subs::toSrt(body, m_shares.value(token).startAt);
                if (body.isEmpty())
                    return respond(client, 502);
                type = "application/x-subrip; charset=utf-8";
            } else if (path.endsWith(QLatin1String(".srt"))) {
                body = srtToVtt(body);
                type = "text/vtt; charset=utf-8";
            } else if (body.startsWith("#EXTM3U")) {
                const auto final = reply->url();
                body = rewritePlaylist(body, final, [&](const QUrl &u) {
                    if (const auto share = m_shares.find(token); share != m_shares.end())
                        share->allow(u);
                    return wrap(token, u);
                });
                body = roku::playlistFrom(body, m_shares.value(token).startAt);
            }
            return respond(client, status ? status : 502, type, body, {}, head);
        }
        start();
        // What is left goes out as the socket drains.
        const auto drain = [=] {
            if (!client)
                return;
            while (reply->bytesAvailable() > 0 && client->bytesToWrite() < kHighWater)
                client->write(reply->read(kChunk));
            if (reply->bytesAvailable() == 0)
                client->disconnectFromHost();
        };
        connect(client, &QTcpSocket::bytesWritten, reply, drain);
        drain();
    });
}

} // namespace sc
