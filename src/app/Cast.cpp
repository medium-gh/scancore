#include "Cast.h"

#include "App.h"
#include "CastProxy.h"
#include "CastRoku.h"
#include "CastSound.h"
#include "KeepAwake.h"
#include "MediaControls.h"
#include "Platform.h"
#include "TvRemote.h"
#include "core/AtvRemote.h"
#include "core/Http.h"
#include "core/StreamRelay.h"

#include <QObject>
#include <QElapsedTimer>
#include <QFile>
#include <QHostInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkDatagram>
#include <QNetworkInterface>
#include <QNetworkProxy>
#include <QNetworkReply>
#include <QSslSocket>
#include <QStringList>
#include <QTcpSocket>
#include <QTime>
#include <QUdpSocket>
#include <QUrlQuery>
#include <QXmlStreamReader>
#include <QtEndian>

#include <algorithm>
#include <functional>

namespace sc {

namespace {

const QHostAddress kSsdpGroup(QStringLiteral("239.255.255.250"));
const QHostAddress kMdnsGroup(QStringLiteral("224.0.0.251"));
constexpr int kSearchMs = 8000;
const QString kDefaultReceiver = QStringLiteral("CC1AD845");

// "H:MM:SS(.fff)" as seconds; -1 when it is not a time.
double parseTime(const QString &text) {
    const auto parts = text.trimmed().split(QLatin1Char(':'));
    if (parts.size() != 3)
        return -1;
    bool ok = true;
    double seconds = 0;
    for (const auto &part : parts) {
        seconds = seconds * 60 + part.toDouble(&ok);
        if (!ok)
            return -1;
    }
    return seconds;
}

QString formatTime(double seconds) {
    const auto s = qint64(std::max(0.0, seconds));
    return QStringLiteral("%1:%2:%3").arg(s / 3600).arg(s / 60 % 60, 2, 10, QLatin1Char('0')).arg(s % 60, 2, 10, QLatin1Char('0'));
}

QString escapeXml(const QString &text) { return text.toHtmlEscaped(); }

// ------------------------------------------------------------------ mDNS

// A DNS name at `offset`, following compression pointers.
QString dnsName(const QByteArray &packet, int &offset) {
    QStringList labels;
    int position = offset;
    bool jumped = false;
    for (int guard = 0; guard < 64 && position < packet.size(); ++guard) {
        const auto length = quint8(packet.at(position));
        if (length == 0) {
            ++position;
            break;
        }
        if ((length & 0xC0) == 0xC0) {
            if (position + 1 >= packet.size())
                break;
            const int pointer = ((length & 0x3F) << 8) | quint8(packet.at(position + 1));
            if (!jumped)
                offset = position + 2;
            jumped = true;
            position = pointer;
            continue;
        }
        labels.append(QString::fromUtf8(packet.mid(position + 1, length)));
        position += 1 + length;
    }
    if (!jumped)
        offset = position;
    return labels.join(QLatin1Char('.'));
}

QByteArray mdnsQuery(const char *service) {
    QByteArray packet(12, '\0');
    packet[5] = 1; // one question
    for (const auto *label : {service, "_tcp", "local"}) {
        packet.append(char(qstrlen(label)));
        packet.append(label);
    }
    packet.append('\0');
    packet.append("\x00\x0c", 2); // PTR
    packet.append("\x80\x01", 2); // IN, unicast reply wanted
    return packet;
}

// ------------------------------------------------------------------ DLNA

class DlnaSession : public CastSession {
public:
    DlnaSession(const Cast::Device &device, QNetworkAccessManager *network) : CastSession(device), m_network(network) {
        m_poll.setInterval(1000);
        connect(&m_poll, &QTimer::timeout, this, [this] { poll(); });
    }

    void load(const CastMedia &media) override {
        m_media = media;
        m_startAt = media.startAt;
        m_played = m_stopped = false;
        m_at = m_length = 0;
        m_misses = 0;
        m_poll.stop();
        const int turn = ++m_turn;
        Cast::instance()->sessionState(QStringLiteral("connecting"));
        const auto begin = [this, turn] {
            soap(QStringLiteral("SetAVTransportURI"),
                 QStringLiteral("<CurrentURI>") + escapeXml(m_media.url) + QStringLiteral("</CurrentURI><CurrentURIMetaData>") +
                     escapeXml(metadata(m_media)) + QStringLiteral("</CurrentURIMetaData>"),
                 [this, turn](int status, const QString &) {
                     if (turn != m_turn)
                         return;
                     if (status != 200)
                         return Cast::instance()->sessionState(QStringLiteral("error"),
                                                               m_media.music ? QStringLiteral("%1 did not take the song.").arg(m_device.name)
                                                                             : QObject::tr("The TV did not take the video."),
                                                               status == 0);
                     m_loaded = true;
                     soap(QStringLiteral("Play"), QStringLiteral("<Speed>1</Speed>"), [this, turn](int, const QString &) {
                         if (turn == m_turn)
                             m_poll.start();
                     });
                 });
        };
        // One that is playing takes the next only once it has stopped.
        if (m_loaded)
            soap(QStringLiteral("Stop"), {}, [this, turn, begin](int, const QString &) {
                if (turn == m_turn)
                    begin();
            });
        else
            begin();
        askVolume();
    }
    void pause() override { soap(QStringLiteral("Pause"), {}, {}); }
    void resume() override {
        if (m_stopped) {
            auto again = m_media;
            again.startAt = m_at;
            return load(again);
        }
        soap(QStringLiteral("Play"), QStringLiteral("<Speed>1</Speed>"), {});
    }
    void seek(double seconds) override {
        if (m_stopped) {
            m_at = seconds;
            return;
        }
        soap(QStringLiteral("Seek"), QStringLiteral("<Unit>REL_TIME</Unit><Target>%1</Target>").arg(formatTime(seconds)), {});
    }
    void stop() override {
        ++m_turn;
        m_poll.stop();
        soap(QStringLiteral("Stop"), {}, {});
    }
    void setVolume(double level) override {
        if (m_device.rendering.isEmpty())
            return;
        m_volumeSet.start();
        call(m_device.rendering, QStringLiteral("RenderingControl"), QStringLiteral("SetVolume"),
             QStringLiteral("<Channel>Master</Channel><DesiredVolume>%1</DesiredVolume>").arg(qRound(level)), {});
    }

private:
    static QString metadata(const CastMedia &media) {
        const auto tag = [](const QString &name, const QString &value) {
            return value.isEmpty() ? QString() : QLatin1Char('<') + name + QLatin1Char('>') + escapeXml(value) + QStringLiteral("</") + name + QLatin1Char('>');
        };
        const auto mime = media.type.contains(QLatin1String("mpegurl"), Qt::CaseInsensitive) ? QStringLiteral("application/vnd.apple.mpegurl") : media.type;
        auto out = QStringLiteral("<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
                                  "xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\"><item id=\"0\" parentID=\"-1\" restricted=\"1\">") +
                   tag(QStringLiteral("dc:title"), media.title);
        if (media.music)
            out += tag(QStringLiteral("dc:creator"), media.artist) + tag(QStringLiteral("upnp:artist"), media.artist) +
                   tag(QStringLiteral("upnp:album"), media.album) + tag(QStringLiteral("upnp:albumArtURI"), media.cover);
        return out + QStringLiteral("<upnp:class>object.item.") +
               (media.music ? QStringLiteral("audioItem.musicTrack") : QStringLiteral("videoItem")) +
               QStringLiteral("</upnp:class><res protocolInfo=\"http-get:*:") + mime + QStringLiteral(":*\">") + escapeXml(media.url) +
               QStringLiteral("</res></item></DIDL-Lite>");
    }

    // `done` gets the answer's status, 0 for none.
    void call(const QUrl &control, const QString &service, const QString &action, const QString &arguments,
              std::function<void(int, const QString &)> done) {
        const auto body = QStringLiteral("<?xml version=\"1.0\" encoding=\"utf-8\"?>"
                                         "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
                                         "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>"
                                         "<u:%1 xmlns:u=\"urn:schemas-upnp-org:service:%3:1\"><InstanceID>0</InstanceID>%2</u:%1>"
                                         "</s:Body></s:Envelope>")
                              .arg(action, arguments, service);
        QNetworkRequest request(control);
        request.setHeader(QNetworkRequest::ContentTypeHeader, QByteArrayLiteral("text/xml; charset=\"utf-8\""));
        request.setRawHeader("SOAPACTION", ("\"urn:schemas-upnp-org:service:" + service + ":1#" + action + "\"").toUtf8());
        request.setTransferTimeout(8000);
        auto *reply = m_network->post(request, body.toUtf8());
        connect(reply, &QNetworkReply::finished, this, [reply, done] {
            reply->deleteLater();
            if (done)
                done(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), QString::fromUtf8(reply->readAll()));
        });
    }
    void soap(const QString &action, const QString &arguments, std::function<void(int, const QString &)> done) {
        call(m_device.control, QStringLiteral("AVTransport"), action, arguments, std::move(done));
    }

    static QString field(const QString &xml, const QString &name) {
        const auto start = xml.indexOf(QLatin1Char('<') + name + QLatin1Char('>'));
        if (start < 0)
            return {};
        const auto from = start + name.size() + 2;
        return xml.mid(from, xml.indexOf(QLatin1Char('<'), from) - from);
    }

    // Also turned with its own remote: asked now and then.
    void askVolume() {
        if (m_device.rendering.isEmpty())
            return;
        call(m_device.rendering, QStringLiteral("RenderingControl"), QStringLiteral("GetVolume"), QStringLiteral("<Channel>Master</Channel>"),
             [this](int status, const QString &xml) {
                 bool ok = false;
                 const auto level = field(xml, QStringLiteral("CurrentVolume")).toDouble(&ok);
                 if (status == 200 && ok && (!m_volumeSet.isValid() || m_volumeSet.elapsed() > 2000))
                     Cast::instance()->sessionVolume(level);
             });
    }

    void poll() {
        if (++m_polls % 10 == 0)
            askVolume();
        soap(QStringLiteral("GetTransportInfo"), {}, [this, turn = m_turn](int status, const QString &xml) {
            if (turn != m_turn || !m_poll.isActive())
                return;
            if (status != 200) {
                // Switched off, or gone from the network.
                if (++m_misses >= 8) {
                    m_poll.stop();
                    m_stopped = true;
                    Cast::instance()->sessionState(QStringLiteral("error"), QStringLiteral("%1 stopped answering.").arg(m_device.name), true);
                }
                return;
            }
            m_misses = 0;
            const auto state = field(xml, QStringLiteral("CurrentTransportState"));
            if (state == QLatin1String("PLAYING")) {
                // The start position, once the TV plays (many ignore a seek before).
                if (m_startAt > 1) {
                    seek(std::exchange(m_startAt, 0.0));
                }
                m_played = true;
                Cast::instance()->sessionState(QStringLiteral("playing"));
            } else if (state == QLatin1String("PAUSED_PLAYBACK")) {
                Cast::instance()->sessionState(QStringLiteral("paused"));
            } else if (state == QLatin1String("TRANSITIONING")) {
                Cast::instance()->sessionState(QStringLiteral("buffering"));
            } else if ((state == QLatin1String("STOPPED") || state == QLatin1String("NO_MEDIA_PRESENT")) && m_played) {
                m_poll.stop();
                m_played = false;
                // Well before its end: stopped there with its own remote. It
                // waits, and goes on from the same moment.
                m_stopped = m_at > 0 && m_length > 0 && m_at < m_length - 8;
                Cast::instance()->sessionState(m_stopped ? QStringLiteral("paused") : QStringLiteral("ended"));
            }
        });
        soap(QStringLiteral("GetPositionInfo"), {}, [this, turn = m_turn](int status, const QString &xml) {
            if (status != 200 || turn != m_turn || !m_poll.isActive())
                return;
            const auto position = parseTime(field(xml, QStringLiteral("RelTime")));
            const auto duration = parseTime(field(xml, QStringLiteral("TrackDuration")));
            if (position < 0)
                return;
            m_at = position;
            if (duration > 0)
                m_length = duration;
            Cast::instance()->sessionPosition(position, std::max(0.0, duration));
        });
    }

    QNetworkAccessManager *m_network;
    QTimer m_poll;
    CastMedia m_media;
    QElapsedTimer m_volumeSet;
    double m_startAt = 0;
    double m_at = 0, m_length = 0;
    int m_turn = 0, m_misses = 0, m_polls = 0;
    bool m_loaded = false;
    bool m_played = false;
    bool m_stopped = false;
};

// ------------------------------------------------------------------ Chromecast

// The Cast protocol: length-prefixed protobuf CastMessages over TLS, with
// JSON payloads in a few namespaces.
class ChromecastSession : public CastSession {
public:
    explicit ChromecastSession(const Cast::Device &device) : CastSession(device) {
        m_socket.setPeerVerifyMode(QSslSocket::VerifyNone);
        connect(&m_socket, &QSslSocket::encrypted, this, [this] {
            launch();
        });
        connect(&m_socket, &QSslSocket::readyRead, this, [this] { read(); });
        connect(&m_socket, &QSslSocket::errorOccurred, this, [this] { left(QObject::tr("Lost the connection to the Chromecast.")); });
        m_heartbeat.setInterval(5000);
        connect(&m_heartbeat, &QTimer::timeout, this, [this] {
            // Out of the network it says nothing, not even goodbye.
            if (m_heard.isValid() && m_heard.elapsed() > 20000) {
                m_socket.abort();
                return left(QObject::tr("Lost the connection to the Chromecast."));
            }
            send(QStringLiteral("receiver-0"), kHeartbeat, {{"type", "PING"}});
            if (!m_transport.isEmpty() && m_mediaSession)
                send(m_transport, kMedia, {{"type", "GET_STATUS"}, {"requestId", ++m_request}, {"mediaSessionId", m_mediaSession}});
        });
        m_tick.setInterval(1000);
        connect(&m_tick, &QTimer::timeout, this, [this] {
            if (m_playing)
                Cast::instance()->sessionPosition(m_position += 1, m_duration);
        });
    }

    bool usable() const override { return m_socket.isEncrypted() && !m_transport.isEmpty(); }

    void load(const CastMedia &what) override {
        m_media = what;
        // A song's name, artist and album have their own places on it.
        QJsonObject metadata{{"metadataType", what.music ? 3 : 0}, {"title", what.title}};
        if (what.music) {
            metadata.insert(QStringLiteral("artist"), what.artist);
            if (!what.album.isEmpty())
                metadata.insert(QStringLiteral("albumName"), what.album);
        }
        if (!what.cover.isEmpty())
            metadata.insert(QStringLiteral("images"), QJsonArray{QJsonObject{{"url", what.cover}}});
        QJsonObject media{{"contentId", what.url}, {"contentType", what.type}, {"streamType", "BUFFERED"}, {"metadata", metadata}};
        if (!what.segments.isEmpty())
            media.insert(QStringLiteral("hlsSegmentFormat"), what.segments);
        QJsonArray tracks, active;
        for (int i = 0; i < what.subtitles.size(); ++i) {
            const auto track = what.subtitles[i].toMap();
            tracks.append(QJsonObject{{"trackId", i + 1},
                                      {"type", "TEXT"},
                                      {"subtype", "SUBTITLES"},
                                      {"trackContentId", track.value("url").toString()},
                                      {"trackContentType", "text/vtt"},
                                      {"name", track.value("lang").toString()}});
        }
        if (!tracks.isEmpty()) {
            media.insert(QStringLiteral("tracks"), tracks);
            active.append(1);
        }
        m_load = QJsonObject{{"type", "LOAD"}, {"media", media}, {"autoplay", true}, {"currentTime", what.startAt}};
        if (!active.isEmpty())
            m_load.insert(QStringLiteral("activeTrackIds"), active);
        m_position = what.startAt;
        m_duration = 0;
        m_playing = m_stopped = false;
        m_tick.stop();
        // What it still says of the one before is not about this one.
        m_before = m_mediaSession;
        Cast::instance()->sessionState(QStringLiteral("connecting"));
        if (usable())
            return sendLoad();
        m_transport.clear();
        if (m_socket.isEncrypted())
            launch();
        else if (m_socket.state() == QAbstractSocket::UnconnectedState)
            m_socket.connectToHostEncrypted(m_device.host.toString(), quint16(m_device.port));
    }
    void pause() override { media({{"type", "PAUSE"}}); }
    void resume() override {
        if (m_stopped) {
            auto again = m_media;
            again.startAt = m_position;
            return load(again);
        }
        media({{"type", "PLAY"}});
    }
    void seek(double seconds) override {
        m_position = seconds;
        media({{"type", "SEEK"}, {"currentTime", seconds}});
    }
    void setVolume(double level) override {
        send(QStringLiteral("receiver-0"), kReceiver,
             {{"type", "SET_VOLUME"}, {"volume", QJsonObject{{"level", std::clamp(level / 100, 0.0, 1.0)}}}, {"requestId", ++m_request}});
    }
    void stop() override {
        m_stopping = true;
        media({{"type", "STOP"}});
        if (!m_transport.isEmpty())
            send(m_transport, kConnection, {{"type", "CLOSE"}});
        // Its player goes too, so the TV is back to what it showed.
        if (!m_app.isEmpty())
            send(QStringLiteral("receiver-0"), kReceiver, {{"type", "STOP"}, {"sessionId", m_app}, {"requestId", ++m_request}});
        m_socket.flush();
        m_socket.disconnectFromHost();
    }

    // A CastMessage (protobuf) for `payload`, length first.
    static QByteArray frame(const QString &source, const QString &destination, const QString &ns, const QByteArray &payload) {
        QByteArray body;
        const auto varint = [&](quint64 v) {
            do {
                quint8 b = v & 0x7F;
                v >>= 7;
                body.append(char(v ? b | 0x80 : b));
            } while (v);
        };
        const auto string = [&](int field, const QByteArray &value) {
            varint(quint64(field << 3 | 2));
            varint(quint64(value.size()));
            body.append(value);
        };
        varint(1 << 3); // protocol_version = CASTV2_1_0
        varint(0);
        string(2, source.toUtf8());
        string(3, destination.toUtf8());
        string(4, ns.toUtf8());
        varint(5 << 3); // payload_type = STRING
        varint(0);
        string(6, payload);
        QByteArray out(4, '\0');
        qToBigEndian(quint32(body.size()), out.data());
        return out + body;
    }

    // A CastMessage, taken apart.
    struct Message {
        QString from, ns;
        QByteArray payload;
    };
    static Message parse(const QByteArray &body) {
        QString from, ns;
        QByteArray payload;
        int i = 0;
        const auto varint = [&]() {
            quint64 v = 0;
            for (int shift = 0; i < body.size() && shift < 64; shift += 7) {
                const auto b = quint8(body.at(i++));
                v |= quint64(b & 0x7F) << shift;
                if (!(b & 0x80))
                    break;
            }
            return v;
        };
        while (i < body.size()) {
            const auto key = varint();
            const int field = int(key >> 3), wire = int(key & 7);
            if (wire == 0) {
                varint();
            } else if (wire == 2) {
                const auto length = int(varint());
                const auto value = body.mid(i, length);
                i += length;
                if (field == 2)
                    from = QString::fromUtf8(value);
                else if (field == 4)
                    ns = QString::fromUtf8(value);
                else if (field == 6)
                    payload = value;
            } else {
                break;
            }
        }
        return {from, ns, payload};
    }

private:
    static inline const QString kConnection = QStringLiteral("urn:x-cast:com.google.cast.tp.connection");
    static inline const QString kHeartbeat = QStringLiteral("urn:x-cast:com.google.cast.tp.heartbeat");
    static inline const QString kReceiver = QStringLiteral("urn:x-cast:com.google.cast.receiver");
    static inline const QString kMedia = QStringLiteral("urn:x-cast:com.google.cast.media");

    void send(const QString &destination, const QString &ns, const QJsonObject &payload) {
        m_socket.write(frame(QStringLiteral("sender-scancore"), destination, ns, QJsonDocument(payload).toJson(QJsonDocument::Compact)));
    }

    void media(QJsonObject payload) {
        if (m_transport.isEmpty() || !m_mediaSession)
            return;
        payload.insert(QStringLiteral("requestId"), ++m_request);
        payload.insert(QStringLiteral("mediaSessionId"), m_mediaSession);
        send(m_transport, kMedia, payload);
    }

    void read() {
        m_buffer += m_socket.readAll();
        while (m_buffer.size() >= 4) {
            const auto length = qFromBigEndian<quint32>(m_buffer.constData());
            if (length > 1024 * 1024) {
                m_socket.abort();
                return;
            }
            if (m_buffer.size() < 4 + qsizetype(length))
                return;
            const auto said = parse(m_buffer.mid(4, length));
            m_buffer.remove(0, 4 + length);
            handle(said.ns, said.from, QJsonDocument::fromJson(said.payload).object());
        }
    }

    void launch() {
        m_launching = true;
        send(QStringLiteral("receiver-0"), kConnection, {{"type", "CONNECT"}});
        send(QStringLiteral("receiver-0"), kReceiver, {{"type", "LAUNCH"}, {"appId", kDefaultReceiver}, {"requestId", ++m_request}});
        m_heartbeat.start();
    }
    void sendLoad() {
        auto load = m_load;
        m_loadRequest = ++m_request;
        load.insert(QStringLiteral("requestId"), m_loadRequest);
        send(m_transport, kMedia, load);
    }

    // The connection or its player went, not by our doing.
    void left(const QString &why) {
        if (m_stopping || (m_transport.isEmpty() && m_stopped))
            return;
        m_heartbeat.stop();
        m_tick.stop();
        m_playing = false;
        m_stopped = true;
        m_transport.clear();
        m_app.clear();
        m_mediaSession = 0;
        m_heard.invalidate();
        Cast::instance()->sessionState(QStringLiteral("error"), why, true);
    }

    void handle(const QString &ns, const QString &from, const QJsonObject &message) {
        const auto type = message.value("type").toString();
        m_heard.start();
        if (ns == kHeartbeat && type == QLatin1String("PING")) {
            send(QStringLiteral("receiver-0"), kHeartbeat, {{"type", "PONG"}});
        } else if (ns == kConnection && type == QLatin1String("CLOSE") && !m_transport.isEmpty() && from == m_transport) {
            left(QObject::tr("Something else plays on %1 now.").arg(m_device.name));
        } else if (ns == kReceiver && type == QLatin1String("RECEIVER_STATUS")) {
            const auto status = message.value("status").toObject();
            const auto level = status.value("volume").toObject().value("level");
            if (level.isDouble())
                Cast::instance()->sessionVolume(level.toDouble() * 100);
            for (const auto &value : status.value("applications").toArray()) {
                const auto app = value.toObject();
                // The player we asked for, not one another phone opened.
                if (app.value("appId").toString() != kDefaultReceiver || !m_launching)
                    continue;
                m_launching = false;
                m_transport = app.value("transportId").toString();
                m_app = app.value("sessionId").toString();
                send(m_transport, kConnection, {{"type", "CONNECT"}});
                sendLoad();
            }
        } else if (ns == kReceiver && type == QLatin1String("LAUNCH_ERROR")) {
            Cast::instance()->sessionState(QStringLiteral("error"), QStringLiteral("The Chromecast could not start its player."), true);
        } else if (ns == kMedia && (type == QLatin1String("LOAD_FAILED") || type == QLatin1String("LOAD_CANCELLED"))) {
            // The one before it, put aside for this one.
            if (type == QLatin1String("LOAD_CANCELLED") && message.value("requestId").toInt() != m_loadRequest)
                return;
            refused();
        } else if (ns == kMedia && type == QLatin1String("MEDIA_STATUS")) {
            for (const auto &value : message.value("status").toArray()) {
                const auto status = value.toObject();
                const auto player = status.value("playerState").toString();
                const auto why = status.value("idleReason").toString();
                const int session = status.value("mediaSessionId").toInt(m_mediaSession);
                if ((m_before && session == m_before && message.value("requestId").toInt() != m_loadRequest) || (player == QLatin1String("IDLE") && why == QLatin1String("INTERRUPTED")))
                    continue;
                m_before = 0;
                m_mediaSession = session;
                const auto duration = status.value("media").toObject().value("duration").toDouble(-1);
                if (duration > 0)
                    m_duration = duration;
                if (status.contains("currentTime") && !(player == QLatin1String("IDLE") && why == QLatin1String("CANCELLED")))
                    m_position = status.value("currentTime").toDouble();
                m_playing = player == QLatin1String("PLAYING");
                m_playing ? m_tick.start() : m_tick.stop();
                if (player == QLatin1String("PLAYING"))
                    Cast::instance()->sessionState(QStringLiteral("playing"));
                else if (player == QLatin1String("PAUSED"))
                    Cast::instance()->sessionState(QStringLiteral("paused"));
                else if (player == QLatin1String("BUFFERING") || player == QLatin1String("LOADING"))
                    Cast::instance()->sessionState(QStringLiteral("buffering"));
                else if (player == QLatin1String("IDLE")) {
                    if (why == QLatin1String("FINISHED")) {
                        Cast::instance()->sessionState(QStringLiteral("ended"));
                    } else if (why == QLatin1String("ERROR")) {
                        refused();
                    } else if (why == QLatin1String("CANCELLED")) {
                        // Stopped by its own remote or voice: it waits there,
                        // and goes on from the same moment.
                        m_stopped = true;
                        m_mediaSession = 0;
                        Cast::instance()->sessionState(QStringLiteral("paused"));
                    }
                }
                Cast::instance()->sessionPosition(m_position, m_duration, true);
            }
        }
    }
    void refused() {
        Cast::instance()->sessionState(QStringLiteral("error"), m_media.music ? QStringLiteral("%1 could not play this song.").arg(m_device.name)
                                                                              : QObject::tr("The Chromecast could not play this video."));
    }

    CastMedia m_media;
    QSslSocket m_socket;
    QByteArray m_buffer;
    QTimer m_heartbeat;
    QTimer m_tick;
    QElapsedTimer m_heard;
    QJsonObject m_load;
    QString m_transport, m_app;
    int m_mediaSession = 0;
    int m_before = 0;
    int m_request = 0;
    int m_loadRequest = 0;
    double m_position = 0;
    double m_duration = 0;
    bool m_launching = false;
    bool m_playing = false;
    bool m_stopping = false;
    bool m_stopped = false;
};

// ------------------------------------------------------------------ Roku

// Roku TVs and sticks: SSDP roku:ecp, then Play on Roku (channel 15985)
// over ECP on port 8060. The TV fetches the cast proxy's address, so
// Referer/Cookie streams and HLS play. Pause and stop are remote keys;
// seek re-launches HLS from a playlist offset (Play on Roku cannot seek).
class RokuSession : public CastSession {
public:
    RokuSession(const Cast::Device &device, QNetworkAccessManager *network) : CastSession(device), m_network(network) {
        m_poll.setInterval(1000);
        connect(&m_poll, &QTimer::timeout, this, [this] { poll(); });
        m_tick.setInterval(1000);
        connect(&m_tick, &QTimer::timeout, this, [this] {
            if (m_playing)
                Cast::instance()->sessionPosition(m_position += 1, m_duration);
        });
    }

    void load(const CastMedia &media) override {
        m_media = media;
        const auto &url = media.url;
        m_startAt = media.startAt;
        m_position = media.startAt;
        m_duration = 0;
        m_misses = 0;
        m_poll.stop();
        m_tick.stop();
        const int turn = ++m_turn;
        m_played = false;
        m_playing = false;
        QTimer::singleShot(30000, this, [this, turn] {
            if (turn == m_turn && !m_played && !m_stopping && m_poll.isActive()) {
                m_poll.stop();
                Cast::instance()->sessionState(QStringLiteral("error"), QStringLiteral("The Roku did not start playback."));
            }
        });
        m_subs.clear();
        for (const auto &value : media.subtitles) {
            const auto track = value.toMap().value(QStringLiteral("url")).toString();
            const auto path = QUrl(track).path().toLower();
            if (path.endsWith(QLatin1String(".srt")) || path.endsWith(QLatin1String(".ttml")) || path.endsWith(QLatin1String(".dfxp"))) {
                m_subs = track;
                break;
            }
        }
        Cast::instance()->sessionState(QStringLiteral("connecting"));
        const bool hls = media.type.contains(QLatin1String("mpegurl"), Qt::CaseInsensitive) || (!media.music && roku::looksLikeHls(QUrl(url)));
        m_format = roku::videoFormat(hls, QUrl(url));
        QNetworkRequest apps(roku::ecpUrl(m_device.host, m_device.port, QStringLiteral("/query/apps")));
        apps.setTransferTimeout(5000);
        auto *reply = m_network->get(apps);
        connect(reply, &QNetworkReply::finished, this, [this, reply, turn] {
            if (m_stopping || turn != m_turn) return;
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const auto body = reply->readAll();
            m_receivers.clear();
            m_knownInstalled.clear();
            if (roku::ecpSuccess(status)) {
                const auto list = roku::parseApps(body);
                for (const auto &id : {roku::kPlayOnRokuId, roku::kMediaAssistantId}) {
                    if (std::any_of(list.begin(), list.end(), [&](const auto &app) { return app.id == id; })) {
                        m_receivers.append(id);
                        m_knownInstalled.append(id);
                    }
                }
            } else if (status != 403 && status != 0) {
                Cast::instance()->sessionState(
                    QStringLiteral("error"),
                    QStringLiteral("The Roku refused /query/apps (HTTP %1). %2")
                        .arg(status)
                        .arg(QString::fromUtf8(body.left(180)).trimmed()));
                return;
            } else if (status == 0 && reply->error() != QNetworkReply::NoError) {
                Cast::instance()->sessionState(QStringLiteral("error"),
                                               QStringLiteral("Could not read the Roku's app list: %1").arg(reply->errorString()), true);
                return;
            }
            // If the list was blocked (403) or empty, still try the known receivers.
            if (m_receivers.isEmpty()) {
                for (const auto &id : {roku::kPlayOnRokuId, roku::kMediaAssistantId})
                    m_receivers.append(id);
            }
            QNetworkRequest active(roku::ecpUrl(m_device.host, m_device.port, QStringLiteral("/query/active-app")));
            active.setTransferTimeout(5000);
            auto *activeReply = m_network->get(active);
            connect(activeReply, &QNetworkReply::finished, this, [this, activeReply, turn] {
                if (m_stopping || turn != m_turn) return;
                activeReply->deleteLater();
                const int activeStatus = activeReply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                m_activeApp = roku::ecpSuccess(activeStatus) ? roku::parseActiveAppId(activeReply->readAll()) : QString();
                launchNext();
            });
        });
    }
    // One key does both: only when it is not so already.
    void pause() override { if (m_playing || !m_played) key(QStringLiteral("Play")); }
    void resume() override { if (!m_playing) key(QStringLiteral("Play")); }
    void stepVolume(int direction) override { key(direction > 0 ? QStringLiteral("VolumeUp") : QStringLiteral("VolumeDown")); }
    void seek(double seconds) override {
        // HLS: Cast::seek re-shares with a playlist offset and calls load.
        // MP4: skip with the remote's Fwd / InstantReplay keys.
        const double delta = seconds - m_position;
        m_position = seconds;
        if (delta >= 8)
            key(QStringLiteral("Fwd"));
        else if (delta <= -8)
            key(QStringLiteral("InstantReplay"));
        Cast::instance()->sessionPosition(m_position, m_duration);
    }
    void stop() override {
        m_poll.stop();
        m_tick.stop();
        m_stopping = true;
        if (m_played)
            post(roku::ecpUrl(m_device.host, m_device.port, QStringLiteral("/input?a=sto")), {});
    }

private:
    QUrl address(bool launch, const QString &appId) const {
        if (m_media.music)
            return roku::songOnRokuUrl(m_device.host, m_device.port, {m_media.url, m_media.title, m_media.artist, m_media.cover, m_media.type}, launch, appId);
        return roku::playOnRokuUrl(m_device.host, m_device.port, m_media.url, m_media.title, m_format, launch, appId, m_subs);
    }

    void started() {
        Cast::instance()->sessionState(QStringLiteral("buffering"));
        m_poll.start();
    }

    void launchFailed(const QString &appId, const QUrl &launch, int launchStatus, const QUrl &input, int inputStatus,
                      const QByteArray &body) {
        if (!m_receivers.isEmpty()) return launchNext();
        if (m_knownInstalled.contains(appId) || appId == m_activeApp) {
            auto detail = QString::fromUtf8(body.left(180)).trimmed();
            auto message = QStringLiteral("Media Assistant is installed, but %1 failed (HTTP %2) and %3 failed (HTTP %4).")
                               .arg(launch.path())
                               .arg(launchStatus)
                               .arg(input.path())
                               .arg(inputStatus);
            if (appId != roku::kMediaAssistantId)
                message = QStringLiteral("The Roku receiver %1 failed: %2 HTTP %3, %4 HTTP %5.")
                              .arg(appId, launch.path())
                              .arg(launchStatus)
                              .arg(input.path())
                              .arg(inputStatus);
            if (!detail.isEmpty())
                message += QLatin1Char(' ') + detail;
            Cast::instance()->sessionState(QStringLiteral("error"), message);
            return;
        }
        launchNext();
    }

    void sendInput(const QString &appId, const QUrl &launch, int launchStatus, const QByteArray &launchBody) {
        if (appId != roku::kPlayOnRokuId && appId != m_activeApp)
            return launchNext();
        const auto input = address(false, appId);
        post(input, [this, appId, launch, input, launchStatus, launchBody](bool ok, int status, const QByteArray &body) {
            if (ok || roku::ecpSuccess(status))
                return started();
            if (status == 403)
                return Cast::instance()->sessionState(QStringLiteral("error"), roku::limitedControlMessage());
            if (m_knownInstalled.contains(appId) || appId == m_activeApp)
                return launchFailed(appId, launch, launchStatus, input, status, body.isEmpty() ? launchBody : body);
            if (launchStatus == 404 || status == 404 || launchStatus == 0)
                return launchNext();
            launchFailed(appId, launch, launchStatus, input, status, body.isEmpty() ? launchBody : body);
        });
    }

    void launchNext() {
        if (m_receivers.isEmpty()) {
            if (!m_knownInstalled.isEmpty()) {
                Cast::instance()->sessionState(QStringLiteral("error"),
                                               QStringLiteral("The Roku did not start the installed receiver."));
                return;
            }
            Cast::instance()->sessionState(
                QStringLiteral("error"),
                QStringLiteral("This Roku has no Play on Roku or Media Assistant. Install Media Assistant on the TV, then cast again."));
            return;
        }
        const auto appId = m_receivers.takeFirst();
        const auto launch = address(true, appId);
        // Media Assistant already running can take /input; still try /launch first
        // so a cold start works, then fall back to bare /input (never /input/<id>).
        post(launch, [this, appId, launch](bool ok, int status, const QByteArray &body) {
            if (ok || roku::ecpSuccess(status))
                return started();
            if (status == 403)
                return Cast::instance()->sessionState(QStringLiteral("error"), roku::limitedControlMessage());
            sendInput(appId, launch, status, body);
        });
    }

    void key(const QString &name) {
        post(roku::ecpUrl(m_device.host, m_device.port, QStringLiteral("/keypress/") + name), [this](bool ok, int status, const QByteArray &) {
            if (!ok && status == 403 && !m_stopping)
                Cast::instance()->sessionState(QStringLiteral("error"), roku::limitedControlMessage());
        });
    }

    void post(const QUrl &url, std::function<void(bool, int, const QByteArray &)> done) {
        QNetworkRequest request(url);
        request.setTransferTimeout(8000);
        request.setHeader(QNetworkRequest::ContentLengthHeader, 0);
        auto *reply = m_network->post(request, QByteArray());
        connect(reply, &QNetworkReply::finished, this, [this, reply, done] {
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const bool ok = roku::ecpSuccess(status);
            if (done && !m_stopping)
                done(ok, status, reply->readAll());
        });
    }

    void poll() {
        QNetworkRequest request(roku::ecpUrl(m_device.host, m_device.port, QStringLiteral("/query/media-player")));
        request.setTransferTimeout(5000);
        auto *reply = m_network->get(request);
        connect(reply, &QNetworkReply::finished, this, [this, reply] {
            if (m_stopping || !m_poll.isActive()) return;
            reply->deleteLater();
            const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if (reply->error() != QNetworkReply::NoError) {
                if (status == 403 && m_played)
                    return; // Limited mode: playback can continue; keys fail separately.
                if (!m_played && ++m_misses > 12)
                    Cast::instance()->sessionState(QStringLiteral("error"),
                                                   QStringLiteral("The Roku did not start playing. Check that Play on Roku is available."));
                return;
            }
            m_misses = 0;
            const auto player = roku::parseMediaPlayer(reply->readAll());
            if (player.isEmpty())
                return;
            if (player.value(QStringLiteral("error")).toBool()) {
                m_poll.stop();
                Cast::instance()->sessionState(QStringLiteral("error"), m_media.music ? QStringLiteral("%1 could not play this song.").arg(m_device.name)
                                                                                      : QObject::tr("The Roku could not play this video."));
                return;
            }
            const auto state = player.value(QStringLiteral("state")).toString();
            const auto position = player.value(QStringLiteral("position")).toDouble();
            const auto duration = player.value(QStringLiteral("duration")).toDouble();
            // The proxy may have trimmed the HLS playlist to `m_startAt`, so
            // the Roku's clock starts at 0; show the episode's own time.
            if (position >= 0)
                m_position = position + m_startAt;
            if (duration > 0)
                m_duration = duration + m_startAt;
            if (state == QLatin1String("play")) {
                m_played = true;
                m_playing = true;
                m_tick.start();
                Cast::instance()->sessionState(QStringLiteral("playing"));
            } else if (state == QLatin1String("pause")) {
                m_playing = false;
                m_tick.stop();
                Cast::instance()->sessionState(QStringLiteral("paused"));
            } else if (state == QLatin1String("buffer") || state == QLatin1String("startup")) {
                m_playing = false;
                Cast::instance()->sessionState(QStringLiteral("buffering"));
            } else if ((state == QLatin1String("close") || state == QLatin1String("finished") || state == QLatin1String("none")) && m_played) {
                m_poll.stop();
                m_tick.stop();
                m_playing = false;
                if (state == "finished" || (m_duration > 0 && m_position >= m_duration - 3))
                    Cast::instance()->sessionState(QStringLiteral("ended"));
                else
                    Cast::instance()->sessionState(QStringLiteral("error"), QStringLiteral("Playback stopped on the Roku."));
            }
            if (position >= 0)
                Cast::instance()->sessionPosition(m_position, m_duration);
        });
    }

    QNetworkAccessManager *m_network;
    QTimer m_poll;
    QTimer m_tick;
    CastMedia m_media;
    int m_turn = 0;
    QString m_format;
    QString m_subs;
    QString m_activeApp;
    QStringList m_receivers;
    QStringList m_knownInstalled;
    double m_startAt = 0;
    double m_position = 0;
    double m_duration = 0;
    int m_misses = 0;
    bool m_played = false;
    bool m_playing = false;
    bool m_stopping = false;
};

} // namespace

Cast::Cast(QObject *parent) : QObject(parent), m_network(appManager(this)), m_proxy(new CastProxy(this)) {
    m_network->setRedirectPolicy(QNetworkRequest::SameOriginRedirectPolicy);
    m_network->setAutoDeleteReplies(true);
    m_searchEnds.setSingleShot(true);
    m_searchEnds.setInterval(kSearchMs);
    connect(&m_searchEnds, &QTimer::timeout, this, [this] {
        m_searchPulse.stop();
        platform::holdMulticast(false);
        if (m_ssdp)
            m_ssdp->deleteLater();
        if (m_mdns)
            m_mdns->deleteLater();
        m_ssdp = nullptr;
        m_mdns = nullptr;
        emit devicesChanged();
    });
    m_searchPulse.setInterval(1500);
    connect(&m_searchPulse, &QTimer::timeout, this, &Cast::sendSsdpSearches);
    m_slow.setSingleShot(true);
    m_slow.setInterval(20000);
    connect(&m_slow, &QTimer::timeout, this, [this] {
        const bool unreached = m_state == QLatin1String("connecting");
        sessionState(QStringLiteral("error"), unreached ? QStringLiteral("%1 did not answer.").arg(deviceName())
                                                        : QStringLiteral("%1 could not play this song.").arg(deviceName()), unreached);
    });
    m_volumeSend.setSingleShot(true);
    m_volumeSend.setInterval(200);
    connect(&m_volumeSend, &QTimer::timeout, this, [this] {
        if (!m_session || std::abs(m_volumeSent - m_volume) < 0.5)
            return;
        m_session->setVolume(m_volumeSent = m_volume);
        m_volumeSend.start();
    });
    m_letGo.setSingleShot(true);
    m_letGo.setInterval(5000);
    connect(&m_letGo, &QTimer::timeout, this, [] { keepAwake::holdDevice(false); });
    connect(this, &Cast::stateChanged, this, &Cast::tellSystem);
    connect(this, &Cast::stateChanged, this, &Cast::deviceChanged);
    connect(this, &Cast::devicesChanged, this, &Cast::deviceChanged);
    // The lock screen, media keys and the phone's volume buttons.
    auto *controls = MediaControls::instance();
    const auto ours = [this] { return active() && !m_music; };
    connect(controls, &MediaControls::playRequested, this, [this, ours] { if (ours()) resume(); });
    connect(controls, &MediaControls::pauseRequested, this, [this, ours] { if (ours()) pause(); });
    connect(controls, &MediaControls::toggleRequested, this, [this, ours] {
        if (ours())
            m_state == QLatin1String("paused") ? resume() : pause();
    });
    connect(controls, &MediaControls::seekRequested, this, [this, ours](double seconds) { if (ours()) seek(seconds); });
    connect(controls, &MediaControls::volumeRequested, this, [this](double level) { if (active()) setVolume(level); });
    connect(controls, &MediaControls::volumeStepped, this, [this](int direction) { if (active()) stepVolume(direction); });
}

Cast::~Cast() = default;

Cast *Cast::instance() {
    static auto *cast = new Cast(App::instance());
    return cast;
}

QVariantList Cast::devices() const {
    QVariantList out;
    for (const auto &device : m_devices)
        if (device.screen)
            out.append(describeDevice(device));
    if (!TvRemote::offered())
        return out;
    for (const auto &remote : m_remotes)
        if (std::none_of(m_devices.begin(), m_devices.end(), [&](const Device &d) { return d.screen && d.host.isEqual(remote.host); }))
            out.append(QVariantMap{{"id", QStringLiteral("remote:") + remote.host.toString()}, {"name", remote.name}, {"kind", "remote"},
                                   {"address", remote.host.toString()}, {"remote", remote.port}, {"service", remote.service}});
    return out;
}

QVariantMap Cast::describeDevice(const Device &device) const {
    QVariantMap out{{"id", device.id}, {"name", device.name}, {"kind", device.kind}, {"screen", device.screen},
                    {"address", device.host.toString()}, {"remote", 0}};
    // (A TV that is a Chromecast is often a DLNA one too: the button is on
    // the first.)
    if (!device.screen || device.kind == QLatin1String("roku") || !TvRemote::offered() ||
        (device.kind == QLatin1String("dlna") && std::any_of(m_devices.begin(), m_devices.end(), [&](const Device &d) {
             return d.kind == QLatin1String("chromecast") && d.screen && d.host.isEqual(device.host);
         })))
        return out;
    for (const auto &remote : m_remotes)
        if (remote.host.isEqual(device.host)) {
            out.insert(QStringLiteral("remote"), remote.port);
            out.insert(QStringLiteral("service"), remote.service);
        }
    return out;
}

QVariantMap Cast::device() const { return m_session ? describeDevice(m_session->device()) : QVariantMap(); }

QString Cast::remoteAddress(const QString &service) const {
    for (const auto &remote : m_remotes)
        if (!service.isEmpty() && remote.service == service)
            return remote.host.toString();
    return {};
}

QVariantList Cast::speakers() const {
    QVariantList out;
    for (const auto &device : m_devices)
        out.append(describeDevice(device));
    return out;
}

const Cast::Device *Cast::known(const QString &id) const {
    const auto it = std::find_if(m_devices.begin(), m_devices.end(), [&](const Device &d) { return d.id == id; });
    return it == m_devices.end() ? nullptr : &*it;
}

bool Cast::active() const { return m_session != nullptr; }

QString Cast::deviceName() const { return m_session ? m_session->device().name : QString(); }

void Cast::search() {
    if (m_searchEnds.isActive())
        return;
    m_asked.clear();
    // Pictures of the app and tests leave the network alone.
    if (qgetenv("SCANCORE_CAST_SEARCH") == "0")
        return;
    platform::holdMulticast(true);
    // DLNA renderers answer an SSDP search to the address it came from.
    m_ssdp = new QUdpSocket(this);
    // Ephemeral port: replies are unicast to the M-SEARCH source. Port 1900
    // is often taken on Android, and binding it would steal those replies.
    if (m_ssdp->bind(QHostAddress::AnyIPv4, 0, QUdpSocket::ShareAddress | QUdpSocket::ReuseAddressHint)) {
        connect(m_ssdp, &QUdpSocket::readyRead, this, &Cast::readSsdp);
        for (const auto &interface : QNetworkInterface::allInterfaces()) {
            if (!(interface.flags() & QNetworkInterface::IsUp) || (interface.flags() & QNetworkInterface::IsLoopBack))
                continue;
            if (!roku::lanInterfaceName(interface.name()))
                continue;
            m_ssdp->joinMulticastGroup(kSsdpGroup, interface);
        }
        sendSsdpSearches();
        m_searchPulse.start();
    }
    // Chromecasts and remote services over mDNS: on the mDNS port where it is free to share (so
    // multicast answers arrive too), asking for unicast answers as well.
    m_mdns = new QUdpSocket(this);
    bool shared = m_mdns->bind(QHostAddress::AnyIPv4, 5353, QUdpSocket::ShareAddress | QUdpSocket::ReuseAddressHint);
    if (shared) {
        for (const auto &interface : QNetworkInterface::allInterfaces())
            if ((interface.flags() & QNetworkInterface::IsUp) && (interface.flags() & QNetworkInterface::CanMulticast) &&
                !(interface.flags() & QNetworkInterface::IsLoopBack))
                m_mdns->joinMulticastGroup(kMdnsGroup, interface);
    } else {
        m_mdns->bind(QHostAddress::AnyIPv4, 0);
    }
    connect(m_mdns, &QUdpSocket::readyRead, this, &Cast::readMdns);
    for (int i = 0; i < 2; ++i)
        for (const auto *service : {"_googlecast", "_androidtvremote2"})
            m_mdns->writeDatagram(mdnsQuery(service), kMdnsGroup, 5353);
    m_searchEnds.start();
    emit devicesChanged();
}

void Cast::sendSsdpSearches() {
    if (!m_ssdp)
        return;
    const QByteArray dlna = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
                            "ST: urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n";
    const QByteArray rokuRequest = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
                            "ST: roku:ecp\r\n\r\n";
    const auto sendTo = [&](const QHostAddress &dest) {
        m_ssdp->writeDatagram(dlna, dest, 1900);
        m_ssdp->writeDatagram(rokuRequest, dest, 1900);
    };
    sendTo(kSsdpGroup);
    // Android often sends multicast out the cellular route unless the
    // Wi-Fi interface is selected; subnet broadcast still reaches the Roku
    // when multicast is filtered.
    for (const auto &interface : QNetworkInterface::allInterfaces()) {
        if (!(interface.flags() & QNetworkInterface::IsUp) || (interface.flags() & QNetworkInterface::IsLoopBack))
            continue;
        if (!roku::lanInterfaceName(interface.name()))
            continue;
        m_ssdp->setMulticastInterface(interface);
        sendTo(kSsdpGroup);
        for (const auto &entry : interface.addressEntries()) {
            if (entry.ip().protocol() != QAbstractSocket::IPv4Protocol)
                continue;
            if (!entry.broadcast().isNull())
                sendTo(entry.broadcast());
        }
    }
}

void Cast::readSsdp() {
    auto *socket = qobject_cast<QUdpSocket *>(sender());
    while (socket && socket->hasPendingDatagrams()) {
        const auto datagram = socket->receiveDatagram();
        const auto hit = roku::parseSsdp(datagram.data());
        if (!hit.location.isValid() || hit.location.scheme() != "http" || !hit.location.userInfo().isEmpty() ||
            !QHostAddress(hit.location.host()).isEqual(datagram.senderAddress()) || datagram.senderAddress().isLoopback())
            continue;
        if (roku::isRokuHit(hit))
            describeRoku(hit.location);
        else
            describe(hit.location);
    }
}

void Cast::describeRoku(const QUrl &location, bool manual) {
    if (!location.isValid() || m_described.contains(location.toString()))
        return;
    m_described.insert(location.toString());
    QUrl info = location;
    info.setPath(QStringLiteral("/query/device-info"));
    info.setQuery(QString());
    QNetworkRequest request(info);
    request.setTransferTimeout(5000);
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, location, manual] {
        reply->deleteLater();
        m_described.remove(location.toString());
        if (reply->error() != QNetworkReply::NoError) {
            if (manual)
                describeChromecast(location.host());
            return;
        }
        const auto info = roku::parseDeviceInfo(reply->readAll());
        if (info.isEmpty()) {
            if (manual)
                describeChromecast(location.host());
            return;
        }
        if (manual) {
            m_probeError.clear();
        }
        Device device;
        const auto serial = info.value(QStringLiteral("serial")).toString();
        device.id = QStringLiteral("roku:") + (serial.isEmpty() ? location.host() : serial);
        device.name = info.value(QStringLiteral("name")).toString();
        if (device.name.isEmpty())
            device.name = location.host();
        device.kind = QStringLiteral("roku");
        device.host = QHostAddress(location.host());
        device.port = location.port(roku::kEcpPort);
        device.description = location;
        found(device);
    });
}

void Cast::describeChromecast(const QString &host) {
    QNetworkRequest request(QUrl(QStringLiteral("http://%1:8008/setup/eureka_info?params=name,device_info").arg(host)));
    request.setTransferTimeout(5000);
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, host] {
        reply->deleteLater();
        const auto info = QJsonDocument::fromJson(reply->readAll()).object();
        const auto name = info.value(QLatin1String("name")).toString();
        if (reply->error() != QNetworkReply::NoError || name.isEmpty()) {
            if (std::any_of(m_remotes.begin(), m_remotes.end(), [&](const Remote &r) { return r.host.isEqual(QHostAddress(host)); }))
                return;
            m_probeError = QObject::tr("No speaker or TV answered at %1.").arg(host);
            emit devicesChanged();
            return;
        }
        m_probeError.clear();
        const auto about = info.value(QLatin1String("device_info")).toObject();
        const auto screen = about.value(QLatin1String("capabilities")).toObject().value(QLatin1String("display_supported"));
        Device device;
        // As the network's own announcement names it.
        const auto id = about.value(QLatin1String("ssdp_udn")).toString().remove(QLatin1Char('-'));
        device.id = QStringLiteral("cast:") + (id.isEmpty() ? host : id);
        device.name = name;
        device.kind = QStringLiteral("chromecast");
        device.host = QHostAddress(host);
        device.port = 8009;
        device.screen = screen.toBool(true);
        found(device);
    });
}

void Cast::describe(const QUrl &location) {
    if (!location.isValid() || m_described.contains(location.toString()))
        return;
    m_described.insert(location.toString());
    QNetworkRequest request(location);
    request.setTransferTimeout(5000);
    auto *reply = m_network->get(request);
    connect(reply, &QNetworkReply::finished, this, [this, reply, location] {
        reply->deleteLater();
        m_described.remove(location.toString());
        if (reply->error() != QNetworkReply::NoError)
            return;
        QXmlStreamReader xml(reply->readAll());
        QString name, serviceType, control, base, udn;
        QUrl transport, rendering, connections;
        while (!xml.atEnd()) {
            xml.readNext();
            if (!xml.isStartElement())
                continue;
            const auto tag = xml.name();
            if (tag == QLatin1String("friendlyName") && name.isEmpty())
                name = xml.readElementText();
            else if (tag == QLatin1String("UDN") && udn.isEmpty())
                udn = xml.readElementText();
            else if (tag == QLatin1String("URLBase"))
                base = xml.readElementText();
            else if (tag == QLatin1String("serviceType"))
                serviceType = xml.readElementText();
            else if (tag == QLatin1String("controlURL")) {
                control = xml.readElementText();
                const auto address = QUrl(base.isEmpty() ? location : QUrl(base)).resolved(QUrl(control));
                if (serviceType.contains(QLatin1String("AVTransport")) && transport.isEmpty())
                    transport = address;
                else if (serviceType.contains(QLatin1String("RenderingControl")) && rendering.isEmpty())
                    rendering = address;
                else if (serviceType.contains(QLatin1String("ConnectionManager")) && connections.isEmpty())
                    connections = address;
            }
        }
        if (transport.isEmpty())
            return;
        Device device;
        device.id = QStringLiteral("dlna:") + (udn.isEmpty() ? location.toString() : udn);
        device.name = name.isEmpty() ? location.host() : name;
        device.kind = QStringLiteral("dlna");
        device.host = QHostAddress(location.host());
        device.description = location;
        device.control = transport;
        device.rendering = rendering;
        found(device);
        if (connections.isEmpty())
            return;
        // What it takes: one that names no video is a speaker.
        QNetworkRequest ask(connections);
        ask.setHeader(QNetworkRequest::ContentTypeHeader, QByteArrayLiteral("text/xml; charset=\"utf-8\""));
        ask.setRawHeader("SOAPACTION", "\"urn:schemas-upnp-org:service:ConnectionManager:1#GetProtocolInfo\"");
        ask.setTransferTimeout(5000);
        auto *answer = m_network->post(ask, QByteArrayLiteral(
            "<?xml version=\"1.0\" encoding=\"utf-8\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>"
            "<u:GetProtocolInfo xmlns:u=\"urn:schemas-upnp-org:service:ConnectionManager:1\"/></s:Body></s:Envelope>"));
        connect(answer, &QNetworkReply::finished, this, [this, answer, device]() mutable {
            answer->deleteLater();
            const auto takes = answer->readAll();
            if (answer->error() != QNetworkReply::NoError || !takes.contains(":audio/") || takes.contains(":video/"))
                return;
            device.screen = false;
            found(device);
        });
    });
}

void Cast::readMdns() {
    auto *socket = qobject_cast<QUdpSocket *>(sender());
    while (socket && socket->hasPendingDatagrams()) {
        const auto datagram = socket->receiveDatagram();
        const auto packet = datagram.data();
        if (packet.size() < 12 || !(quint8(packet.at(2)) & 0x80))
            continue; // not an answer
        const int questions = qFromBigEndian<quint16>(packet.constData() + 4);
        const int records = qFromBigEndian<quint16>(packet.constData() + 6) + qFromBigEndian<quint16>(packet.constData() + 8) +
                            qFromBigEndian<quint16>(packet.constData() + 10);
        int offset = 12;
        for (int q = 0; q < questions && offset < packet.size(); ++q) {
            dnsName(packet, offset);
            offset += 4;
        }
        QHash<QString, QString> ptr;               // service -> instance
        QHash<QString, QPair<QString, int>> srv;   // instance -> target, port
        QHash<QString, QHash<QString, QString>> txt;
        QHash<QString, QHostAddress> addresses;
        for (int r = 0; r < records && offset + 10 <= packet.size(); ++r) {
            const auto name = dnsName(packet, offset);
            if (offset + 10 > packet.size())
                break;
            const auto type = qFromBigEndian<quint16>(packet.constData() + offset);
            const auto length = qFromBigEndian<quint16>(packet.constData() + offset + 8);
            int data = offset + 10;
            offset = data + length;
            if (offset > packet.size())
                break;
            if (type == 12) { // PTR
                int at = data;
                ptr.insert(name, dnsName(packet, at));
            } else if (type == 33 && length > 6) { // SRV
                int at = data + 6;
                srv.insert(name, {dnsName(packet, at), qFromBigEndian<quint16>(packet.constData() + data + 4)});
            } else if (type == 16) { // TXT
                QHash<QString, QString> values;
                for (int at = data; at < data + length;) {
                    const int size = quint8(packet.at(at));
                    const auto entry = QString::fromUtf8(packet.mid(at + 1, size));
                    values.insert(entry.section(QLatin1Char('='), 0, 0), entry.section(QLatin1Char('='), 1));
                    at += 1 + size;
                }
                txt.insert(name, values);
            } else if (type == 1 && length == 4) { // A
                addresses.insert(name, QHostAddress(qFromBigEndian<quint32>(packet.constData() + data)));
            }
        }
        for (auto it = srv.begin(); it != srv.end(); ++it) {
            if (it.key().contains(QLatin1String("_androidtvremote2"))) {
                const auto name = it.key().section(QStringLiteral("._androidtvremote2"), 0, 0);
                const auto known = txt.value(it.key()).value(QStringLiteral("bt"));
                foundRemote({known.isEmpty() ? name : known, name, addresses.value(it.value().first, datagram.senderAddress()), it.value().second});
                continue;
            }
            if (!it.key().contains(QLatin1String("_googlecast")))
                continue;
            const auto values = txt.value(it.key());
            Device device;
            device.id = QStringLiteral("cast:") + values.value(QStringLiteral("id"), it.key());
            device.name = values.value(QStringLiteral("fn"), it.key().section(QLatin1Char('.'), 0, 0));
            device.kind = QStringLiteral("chromecast");
            device.host = addresses.value(it.value().first, datagram.senderAddress());
            device.port = it.value().second;
            // What it can do, as bits: the first is a picture.
            bool said = false;
            const int abilities = values.value(QStringLiteral("ca")).toInt(&said);
            device.screen = !said || (abilities & 1);
            found(device);
        }
    }
}

void Cast::foundRemote(const Remote &remote) {
    const auto same = std::find_if(m_remotes.begin(), m_remotes.end(), [&](const Remote &r) {
        return r.host.isEqual(remote.host) || (!remote.service.isEmpty() && r.service == remote.service);
    });
    if (same == m_remotes.end())
        m_remotes.append(remote);
    else if (!remote.service.isEmpty() || !same->host.isEqual(remote.host))
        *same = remote;
    if (!m_probeError.isEmpty())
        m_probeError.clear();
    emit devicesChanged();
}

void Cast::probeRemote(const QHostAddress &host, const QString &name) {
    if (!TvRemote::offered() || m_asked.contains(host) ||
        std::any_of(m_remotes.begin(), m_remotes.end(), [&](const Remote &r) { return r.host.isEqual(host); }))
        return;
    m_asked.insert(host);
    auto *socket = new QTcpSocket(this);
    socket->setProxy(QNetworkProxy::NoProxy);
    connect(socket, &QTcpSocket::connected, this, [this, socket, host, name] {
        socket->abort();
        socket->deleteLater();
        foundRemote({{}, name, host, atv::kRemotePort});
    });
    connect(socket, &QTcpSocket::errorOccurred, socket, &QObject::deleteLater);
    QTimer::singleShot(3000, socket, &QObject::deleteLater);
    socket->connectToHost(host, atv::kRemotePort);
}

void Cast::found(const Device &device) {
    // (Its own announcement comes first, where there is one.)
    if (device.screen && device.kind == QLatin1String("chromecast"))
        QTimer::singleShot(1500, this, [this, device] { probeRemote(device.host, device.name); });
    for (auto &known : m_devices)
        if (known.id == device.id) {
            known = device;
            emit devicesChanged();
            return;
        }
    m_devices.append(device);
    emit devicesChanged();
}

void Cast::addDevice(const QString &kind, const QString &name, const QString &address, int port) {
    if (kind == QLatin1String("dlna"))
        return describe(QUrl(address));
    if (kind == QLatin1String("roku")) {
        Device device;
        device.id = QStringLiteral("roku:") + address;
        device.name = name.isEmpty() ? address : name;
        device.kind = QStringLiteral("roku");
        device.host = QHostAddress(address);
        device.port = port > 0 && port != 8009 ? port : roku::kEcpPort;
        device.description = roku::ecpUrl(device.host, device.port, QStringLiteral("/"));
        return found(device);
    }
    if (kind == QLatin1String("remote"))
        return foundRemote({address, name.isEmpty() ? address : name, QHostAddress(address), port});
    Device device;
    device.id = QStringLiteral("cast:") + address;
    device.name = name;
    device.kind = QStringLiteral("chromecast");
    device.host = QHostAddress(address);
    device.port = port;
    found(device);
}

void Cast::addByAddress(const QString &address) { probeAddress(address.trimmed()); }

void Cast::probeAddress(const QString &address) {
    const QHostAddress ip(address);
    if (ip.protocol() != QAbstractSocket::IPv4Protocol || !ip.isPrivateUse() || ip.isLoopback()) {
        m_probeError = QObject::tr("Enter a local IPv4 address, for example 192.168.1.20.");
        emit devicesChanged();
        return;
    }
    const auto host = ip.toString();
    const int port = roku::kEcpPort;
    m_probeError.clear();
    emit devicesChanged();
    m_asked.remove(ip);
    probeRemote(ip, host);
    describeRoku(QUrl(QStringLiteral("http://%1:%2/").arg(host).arg(port)), true);
}

void Cast::play(const QString &deviceId, const QVariantMap &video, const QString &title, const QString &cover, double startAt) {
    const auto *it = known(deviceId);
    if (!it)
        return fail(QStringLiteral("That TV is no longer on the list. Look again, or enter its IP address."));
    ++m_turn;
    m_slow.stop();
    if (m_session && m_session->device().id != deviceId)
        m_session->stop();
    m_session.reset();
    m_proxy->clear();
    m_music = false;
    m_playId = deviceId;
    m_playVideo = video;
    m_playTitle = title;
    m_playCover = cover;
    Headers headers;
    const auto wanted = video.value(QStringLiteral("headers")).toMap();
    for (auto h = wanted.begin(); h != wanted.end(); ++h)
        headers.append({h.key().toUtf8(), h.value().toString().toUtf8()});
    const QUrl source(video.value(QStringLiteral("url")).toString());
    // A stream goes through the relay first (it undoes disguised HLS, as for
    // SCANCORE's own player); the cast proxy shares the relay's address on
    // the network, so the relay itself never listens beyond this device.
    QUrl from = source;
    Headers forProxy = headers;
    if (video::StreamRelay::wanted(source) && qgetenv("SCANCORE_STREAM_RELAY") != "0") {
        const auto relayed = video::StreamRelay::wrap(source, headers);
        if (relayed.host() == QLatin1String("127.0.0.1")) {
            from = relayed;
            forProxy.clear();
        }
    }
    // Only Roku needs a trimmed playlist: Chromecast and DLNA seek after play.
    const auto args = video.value(QStringLiteral("mpvArgs")).toMap();
    const bool hls = roku::looksLikeHls(source, args.value("demuxer-lavf-format").toString() == "hls" || args.value("demuxer").toString() == "hls");
    if (it->kind == "roku" && !hls) startAt = 0;
    m_playHls = hls;
    const auto url = m_proxy->share(from, forProxy, it->host, it->kind == QLatin1String("roku") ? startAt : 0, hls);
    m_error.clear();
    if (url.isEmpty())
        return fail(QObject::tr("SCANCORE could not share the video on this network."));
    QVariantList subtitles;
    const auto tracks = video.value(QStringLiteral("subtitles")).toList();
    const auto choice = video.value(QStringLiteral("subtitleChoice")).toString().toLower();
    int picked = -1;
    auto score = [&](const QVariantMap &track) {
        const auto lang = track.value(QStringLiteral("lang")).toString().toLower();
        if (!lang.isEmpty() && !choice.isEmpty() && choice != QLatin1String("off") && (lang.contains(choice) || choice.contains(lang)))
            return 3;
        if (lang.startsWith(QLatin1String("en")) || lang.contains(QLatin1String("english")))
            return 2;
        return 1;
    };
    int best = 0;
    for (int i = 0; i < tracks.size(); ++i) {
        const int fit = score(tracks[i].toMap());
        if (fit > best) {
            best = fit;
            picked = i;
        }
    }
    m_subtitlesSent = false;
    for (int i = 0; i < tracks.size(); ++i) {
        const auto track = tracks[i].toMap();
        const QUrl subUrl(track.value(QStringLiteral("url")).toString());
        const bool rokuDevice = it->kind == QLatin1String("roku");
        if (choice == "off" || (rokuDevice && i != picked))
            continue;
        Headers subHeaders;
        for (const auto &[name, value] : headers) {
            const auto key = name.toLower();
            if (subUrl.authority() == source.authority() && subUrl.scheme() == source.scheme())
                subHeaders.append({name, value});
            else if (key == "referer" || key == "origin" || key == "user-agent")
                subHeaders.append({name, value});
        }
        const auto shared = rokuDevice && !subUrl.path().endsWith(".ttml", Qt::CaseInsensitive) &&
                            !subUrl.path().endsWith(".dfxp", Qt::CaseInsensitive)
            ? m_proxy->shareSubtitle(subUrl, subHeaders, it->host, hls ? startAt : 0)
            : m_proxy->share(subUrl, subHeaders, it->host);
        if (!shared.isEmpty())
            subtitles.append(QVariantMap{{"url", shared}, {"lang", track.value(QStringLiteral("lang"))}});
        if (it->kind == QLatin1String("roku") && i == picked && !shared.isEmpty())
            m_subtitlesSent = true;
    }
    CastMedia media;
    media.url = url;
    media.type = hls ? QStringLiteral("application/x-mpegURL") : QStringLiteral("video/mp4");
    media.title = title;
    media.cover = cover;
    media.startAt = startAt;
    media.subtitles = subtitles;
    start(*it, media);
}

void Cast::start(const Device &device, const CastMedia &media) {
    if (!m_session) {
        if (device.kind == QLatin1String("dlna"))
            m_session = std::make_unique<DlnaSession>(device, m_network);
        else if (device.kind == QLatin1String("roku"))
            m_session = std::make_unique<RokuSession>(device, m_network);
        else
            m_session = std::make_unique<ChromecastSession>(device);
    }
    m_position = media.startAt;
    m_duration = 0;
    m_exact = false;
    m_lost = false;
    m_error.clear();
    m_state = QStringLiteral("connecting");
    if (media.music)
        m_slow.start();
    emit stateChanged();
    emit positionChanged();
    m_session->load(media);
}

void Cast::fail(const QString &error, bool lost) {
    m_slow.stop();
    m_state = QStringLiteral("error");
    m_error = error;
    m_lost = lost;
    emit stateChanged();
}

void Cast::playSong(const QString &deviceId, const CastSong &song, double startAt) {
    const auto *found = known(deviceId);
    m_music = true;
    if (!found)
        return fail(QStringLiteral("It is no longer on the list."), true);
    const auto device = *found;
    // The one that plays there already goes on with the next song.
    if (m_session && (m_session->device().id != deviceId || !m_playVideo.isEmpty()))
        endSession();
    m_playVideo.clear();
    m_playId = deviceId;
    m_playTitle = song.title;
    m_playCover = song.cover;
    m_subtitlesSent = false;
    m_state = QStringLiteral("connecting");
    m_error.clear();
    m_position = startAt;
    m_duration = 0;
    m_slow.start();
    emit stateChanged();
    emit positionChanged();

    const int turn = ++m_turn;
    const QUrl source(song.url);
    Headers headers;
    for (auto h = song.headers.begin(); h != song.headers.end(); ++h)
        headers.append({h.key().toUtf8(), h.value().toString().toUtf8()});
    // Devices go by what a file is called, and many songs' addresses do not
    // say: its first bytes do.
    const auto go = [this, turn, device, song, source, headers, startAt](const QByteArray &head, const QByteArray &said) {
        if (turn != m_turn)
            return;
        CastMedia media;
        media.music = true;
        media.type = soundType(head, said, source.path());
        const bool hls = media.type.contains(QLatin1String("mpegurl"), Qt::CaseInsensitive);
        if (hls)
            media.segments = soundSegments(head);
        m_proxy->clear();
        media.url = m_proxy->share(source, headers, device.host, 0, hls, hls ? QByteArray() : media.type.toLatin1());
        if (media.url.isEmpty())
            return fail(QObject::tr("SCANCORE could not share the song on this network."));
        media.title = song.title;
        media.artist = song.artist;
        media.album = song.album;
        const QUrl cover(song.cover);
        media.cover = cover.isLocalFile() ? m_proxy->share(cover, {}, device.host) : song.cover;
        media.startAt = startAt;
        start(device, media);
    };
    if (source.isLocalFile() || source.scheme() == QLatin1String("content")) {
        QFile file(source.isLocalFile() ? source.toLocalFile() : song.url);
        if (!file.open(QIODevice::ReadOnly))
            return fail(QStringLiteral("The song's file is gone."));
        return go(file.read(64), {});
    }
    // A link that says it itself (YouTube's) needs no asking.
    const auto mime = QUrlQuery(source).queryItemValue(QStringLiteral("mime"), QUrl::FullyDecoded);
    if (mime.startsWith(QLatin1String("audio/")))
        return go({}, mime.toLatin1());
    QNetworkRequest request(source);
    request.setHeader(QNetworkRequest::UserAgentHeader, Http::userAgent());
    for (const auto &[name, value] : headers)
        request.setRawHeader(name, value);
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    if (!source.path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive))
        request.setRawHeader("Range", "bytes=0-1023");
    request.setTransferTimeout(8000);
    auto *reply = m_network->get(request);
    auto done = std::make_shared<bool>(false);
    const auto enough = [reply, done, go](bool all) {
        const bool list = reply->peek(7) == "#EXTM3U";
        // A playlist whole (a long song's is some 50 KB), anything else by
        // its first bytes.
        if (*done || (!all && reply->bytesAvailable() < (list ? 256 * 1024 : 64)))
            return;
        *done = true;
        const auto head = reply->read(list ? 256 * 1024 : 64);
        const auto said = reply->header(QNetworkRequest::ContentTypeHeader).toByteArray();
        reply->abort();
        go(head, said);
    };
    connect(reply, &QNetworkReply::readyRead, this, [enough] { enough(false); });
    connect(reply, &QNetworkReply::finished, this, [enough] { enough(true); });
}

void Cast::setVolume(double level) {
    if (!m_session || m_volume < 0)
        return;
    level = std::clamp(level, 0.0, 100.0);
    if (qFuzzyCompare(level + 1, m_volume + 1))
        return;
    m_volume = level;
    if (!m_volumeSend.isActive()) {
        m_session->setVolume(m_volumeSent = level);
        m_volumeSend.start();
    }
    emit volumeChanged();
    MediaControls::instance()->setAway(m_volume);
}

void Cast::stepVolume(int direction) {
    if (!m_session)
        return;
    if (m_volume < 0)
        return m_session->stepVolume(direction);
    setVolume(m_volume + direction * 5);
}

void Cast::sessionVolume(double level) {
    // What it was before a slider moved it.
    if (!m_session || m_volumeSend.isActive() || std::abs(level - m_volume) < 0.5)
        return;
    m_volume = level;
    emit volumeChanged();
    MediaControls::instance()->setAway(m_volume);
}

void Cast::pause() {
    if (m_session)
        m_session->pause();
}

void Cast::resume() {
    if (m_session)
        m_session->resume();
}

void Cast::seek(double seconds) {
    if (!m_session)
        return;
    seconds = std::max(0.0, seconds);
    if (m_duration > 0) seconds = std::min(m_duration, seconds);
    // Play on Roku cannot seek. For HLS, share a playlist that starts at
    // `seconds` and launch it again; MP4 uses the Roku skip keys.
    if (m_session->device().kind == QLatin1String("roku")) {
        if (m_playHls && !m_playId.isEmpty()) {
            play(m_playId, m_playVideo, m_playTitle, m_playCover, seconds);
            return;
        }
    }
    m_session->seek(seconds);
    m_position = seconds;
    emit positionChanged();
}

void Cast::endSession() {
    m_volume = -1;
    m_slow.stop();
    if (!m_session)
        return;
    m_session->stop();
    // The session finishes its last messages, then goes.
    auto *session = m_session.release();
    QTimer::singleShot(2000, session, [session] { delete session; });
    m_proxy->clear();
}

void Cast::stop() {
    ++m_turn;
    if (!m_session && m_state.isEmpty())
        return;
    endSession();
    m_playVideo.clear();
    m_playId.clear();
    m_subtitlesSent = false;
    m_music = false;
    m_state.clear();
    m_error.clear();
    emit stateChanged();
    emit volumeChanged();
}

void Cast::sessionState(const QString &state, const QString &error, bool lost) {
    if (state == QLatin1String("playing") || state == QLatin1String("paused") || state == QLatin1String("ended") ||
        state == QLatin1String("error"))
        m_slow.stop();
    if (!m_session || (state == m_state && error == m_error))
        return;
    m_state = state;
    m_error = error;
    m_lost = lost;
    emit stateChanged();
}

void Cast::sessionPosition(double position, double duration, bool exact) {
    if (!m_session)
        return;
    const bool known = m_duration > 0;
    m_position = position;
    m_exact = exact;
    if (duration > 0)
        m_duration = duration;
    emit positionChanged();
    if (known != (m_duration > 0))
        tellSystem();
}

void Cast::tellSystem() {
    // Its phone or computer sends it what it plays: awake for as long.
    const bool busy = active() && (m_state == QLatin1String("connecting") || m_state == QLatin1String("buffering") ||
                                   m_state == QLatin1String("playing"));
    if (busy) {
        m_letGo.stop();
        keepAwake::holdDevice(true);
    } else if (!m_letGo.isActive()) {
        m_letGo.start();
    }
    auto *controls = MediaControls::instance();
    controls->setAway(active() ? std::max(-1.0, m_volume) : -2);
    // A song's own are AudioPlayer's.
    if (m_music)
        return;
    if (!active()) {
        if (controls->current().kind == QLatin1String("video"))
            controls->show(NowPlaying{});
        return;
    }
    NowPlaying now;
    now.active = true;
    now.playing = busy;
    now.kind = QStringLiteral("video");
    now.title = m_playTitle;
    now.artist = deviceName();
    now.cover = m_playCover;
    now.duration = m_duration;
    now.position = m_position;
    now.seekable = m_duration > 0;
    controls->show(now);
}

} // namespace sc
