// Saving anime episodes for offline playback: HLS variants, separate audio,
// keys, init sections and byte ranges, against a fixture server; and the
// relay the player streams through (core/StreamRelay.h).
#include "core/Database.h"
#include "core/Http.h"
#include "core/ImageCache.h"
#include "core/StreamRelay.h"
#include "app/CastProxy.h"
#include "core/Swarm.h"
#include "core/VideoSave.h"

#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QProcess>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSignalSpy>
#include <QStandardPaths>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QTest>
#include <QThreadPool>
#include <QTimer>
#include <QtConcurrent>
#include <QtEndian>

#include <atomic>
#include <memory>
#include <tuple>

using namespace sc;

// A small HTTP/1.1 server: files by path (query left off), ranges, kept
// alive; it remembers the last request.
class Fixture : public QTcpServer {
public:
    struct File {
        QByteArray type, body;
    };
    QHash<QByteArray, File> files;
    // How many of each are left hanging before one is answered: with nothing
    // at all, or partway through (and the ones cut off there).
    QHash<QByteArray, int> hangs, halts, cuts;
    QByteArray lastPath;
    QHash<QByteArray, QByteArray> lastHeaders;
    int connections = 0;

    Fixture() {
        listen(QHostAddress::LocalHost, 0);
        connect(this, &QTcpServer::newConnection, this, [this] {
            while (auto *socket = nextPendingConnection()) {
                ++connections;
                auto input = std::make_shared<QByteArray>();
                connect(socket, &QTcpSocket::readyRead, socket, [this, socket, input] {
                    *input += socket->readAll();
                    qsizetype end;
                    while ((end = input->indexOf("\r\n\r\n")) >= 0) {
                        const auto lines = input->left(end).split('\n');
                        input->remove(0, end + 4);
                        answer(socket, lines);
                    }
                });
                connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
            }
        });
    }
    quint16 port() const { return serverPort(); }

private:
    void answer(QTcpSocket *socket, const QList<QByteArray> &lines) {
        lastPath = lines.value(0).split(' ').value(1);
        // (Never answered.)
        if (lastPath == "/silent")
            return;
        lastHeaders.clear();
        for (const auto &line : lines.mid(1))
            lastHeaders.insert(line.left(line.indexOf(':')).trimmed().toLower(), line.mid(line.indexOf(':') + 1).trimmed());
        const auto it = files.constFind(lastPath.split('?').value(0));
        if (it == files.cend()) {
            socket->write("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n");
            return;
        }
        if (hangs.value(it.key()) > 0) {
            --hangs[it.key()];
            return;
        }
        auto body = it->body;
        const bool halt = halts.value(it.key()) > 0, cut = cuts.value(it.key()) > 0;
        if (halt || cut) {
            --(halt ? halts : cuts)[it.key()];
            socket->write("HTTP/1.1 200 OK\r\nContent-Type: " + it->type + "\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" +
                          body.left(body.size() / 3));
            if (cut)
                socket->disconnectFromHost();
            return;
        }
        QByteArray status = "200 OK", extra = "Accept-Ranges: bytes\r\n";
        if (const auto range = lastHeaders.value("range"); range.startsWith("bytes=")) {
            const auto span = range.mid(6).split('-');
            const qint64 from = span.value(0).toLongLong();
            const qint64 to = span.value(1).isEmpty() ? body.size() - 1 : span.value(1).toLongLong();
            if (from >= body.size()) {
                socket->write("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" + QByteArray::number(body.size()) + "\r\nContent-Length: 0\r\n\r\n");
                return;
            }
            extra += "Content-Range: bytes " + QByteArray::number(from) + '-' + QByteArray::number(to) + '/' + QByteArray::number(body.size()) + "\r\n";
            body = body.mid(from, to - from + 1);
            status = "206 Partial Content";
        }
        socket->write("HTTP/1.1 " + status + "\r\nContent-Type: " + it->type + "\r\nContent-Length: " + QByteArray::number(body.size()) +
                      "\r\n" + extra + "\r\n" + body);
    }
};

class Video : public QObject {
    Q_OBJECT
    QTemporaryDir m_dir;
    QHash<QString, int> m_hits;
    QMutex m_counting; // parts are asked for on several threads

    // A 1x1 PNG with padding after it, as anime CDNs wrap parts in.
    static QByteArray box(const char *name, const QByteArray &body) {
        QByteArray out(4, '\0');
        qToBigEndian(quint32(body.size() + 8), out.data());
        return out + name + body;
    }
    // The start of an MP4 in parts: its track is 7, its time counted in
    // 44100ths (the fields of tkhd's and mdhd's version 0).
    static QByteArray songStart() {
        const QByteArray times(12, '\0'), rest(8, '\0');
        const auto number = [](quint32 n) {
            QByteArray out(4, '\0');
            qToBigEndian(n, out.data());
            return out;
        };
        return box("ftyp", "iso6") + box("moov", box("mvhd", times + rest) + box("trak", box("tkhd", times + number(7) + rest)
                                                                                       + box("mdia", box("mdhd", times + number(44100) + rest))));
    }
    static QByteArray png() {
        return QByteArray("\x89PNG\r\n\x1a\n\0\0\0\rIHDR", 16) + QByteArray(54, 'p') + QByteArray(182, '\0');
    }
    // `n` transport stream packets.
    static QByteArray ts(int n) {
        QByteArray out;
        for (int i = 0; i < n; ++i)
            out += char(0x47) + QByteArray(187, char('a' + i % 26));
        return out;
    }

    static QString read(const QString &path) {
        QFile file(path);
        file.open(QIODevice::ReadOnly);
        return QString::fromUtf8(file.readAll());
    }

private slots:
    void insufficientSpaceKeepsPartialFile() {
        Fixture server;
        server.files.insert("/movie", {"video/mp4", QByteArray(300000, 'm')});
        const QUrl url(QStringLiteral("http://127.0.0.1:%1/movie").arg(server.port()));
        const auto path = m_dir.filePath("storage.mp4");
        QFile part(path + ".part");
        QVERIFY(part.open(QIODevice::WriteOnly));
        QCOMPARE(part.write(QByteArray(1000, 'm')), 1000);
        part.close();
        qint64 seen = 0;
        try {
            video::streamToFile(url, {}, path, [](qint64, qint64) {}, [&](qint64 have, qint64 total) {
                seen = total - have;
                throw Error(QStringLiteral("Insufficient space"), 507);
            });
            QFAIL("Storage error ignored");
        } catch (const Error &error) {
            QCOMPARE(error.status(), 507);
        }
        QCOMPARE(seen, 299000);
        QVERIFY(!QFile::exists(path));
        QVERIFY(QFile::exists(path + ".got"));
        video::streamToFile(url, {}, path, [](qint64, qint64) {});
        QCOMPARE(QFileInfo(path).size(), 300000);
    }

    // The file at the address became another one: begun again, not joined.
    void anotherFile() {
        Fixture server;
        const QUrl url(QStringLiteral("http://127.0.0.1:%1/movie").arg(server.port()));
        const auto path = m_dir.filePath("another.mp4");
        const auto whole = [&](const QByteArray &body) {
            server.files.insert("/movie", {"video/mp4", body});
            video::streamToFile(url, {}, path, [](qint64, qint64) {});
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadOnly));
            QVERIFY(file.readAll() == body);
            QVERIFY(!QFile::exists(path + ".part") && !QFile::exists(path + ".part.size") && !QFile::exists(path + ".got") && !QFile::exists(path + ".got.map"));
        };
        const auto half = [&](const QByteArray &data, const QByteArray &size) {
            QFile part(path + ".part"), note(path + ".part.size");
            QVERIFY(part.open(QIODevice::WriteOnly) && part.write(data) == data.size());
            if (!size.isEmpty())
                QVERIFY(note.open(QIODevice::WriteOnly) && note.write(size) == size.size());
        };
        const QByteArray first(300000, 'm'), second(250000, 'n'), third(1000, 'o');
        // Its size is kept while only half is there.
        server.files.insert("/movie", {"video/mp4", first});
        half(first.left(1000), {});
        QVERIFY_THROWS_EXCEPTION(Error, video::streamToFile(url, {}, path, [](qint64, qint64) {}, [](qint64, qint64) { throw Error(QStringLiteral("No room"), 507); }));
        // (With what came in the moment before.)
        QVERIFY2(read(path + ".got.map").startsWith(QStringLiteral("300000 0-")), qPrintable(read(path + ".got.map")));
        whole(first);
        half(first.left(1000), "300000");
        whole(second);
        // Shorter than what is here already.
        half(first.left(5000), "300000");
        whole(third);
        // Everything was here but its name.
        half(second, "250000");
        whole(second);
    }

    // Large files: over several connections, whatever the server makes of it.
    // `rate`: what one connection brings a second.
    void swarms_data() {
        QTest::addColumn<int>("most");      // connections it takes, more are refused
        QTest::addColumn<int>("refusal");   // with this; 0: hung up on, -1: left without an answer
        QTest::addColumn<bool>("ranges");
        QTest::addColumn<int>("cutAfter");  // hangs up after so many bytes
        QTest::addColumn<int>("silentOne"); // this request gets no further than its start
        QTest::addColumn<bool>("once");     // the address answers one request only
        // (One connection alone takes 12 seconds; a busy computer longer.)
        QTest::addColumn<int>("atMostMs");
        QTest::newRow("free") << 99 << 0 << true << 0 << 0 << false << 7000;
        QTest::newRow("four at once") << 4 << 503 << true << 0 << 0 << false << 8000;
        QTest::newRow("four, then hangs up") << 4 << 0 << true << 0 << 0 << false << 8000;
        QTest::newRow("too many: 429") << 2 << 429 << true << 0 << 0 << false << 11000;
        QTest::newRow("two, else forbidden") << 2 << 403 << true << 0 << 0 << false << 11000;
        QTest::newRow("no pieces") << 99 << 0 << false << 0 << 0 << false << 20000;
        QTest::newRow("cut again and again") << 99 << 0 << true << 700000 << 0 << false << 11000;
        QTest::newRow("no pieces, cut") << 99 << 0 << false << 1500000 << 0 << false << 28000;
        QTest::newRow("one goes silent") << 99 << 0 << true << 0 << 3 << false << 20000;
        QTest::newRow("three, no answer to a fourth") << 3 << -1 << true << 0 << 0 << false << 20000;
        QTest::newRow("one request, else 429") << 99 << 429 << true << 0 << 0 << true << 22000;
        QTest::newRow("works once") << 99 << 403 << true << 0 << 0 << true << 22000;
    }
    void swarms() {
        QFETCH(int, most);
        QFETCH(int, refusal);
        QFETCH(bool, ranges);
        QFETCH(int, cutAfter);
        QFETCH(int, silentOne);
        QFETCH(bool, once);
        QFETCH(int, atMostMs);
        QByteArray body(12 * 1024 * 1024, Qt::Uninitialized);
        QRandomGenerator dice(7);
        dice.fillRange(reinterpret_cast<quint32 *>(body.data()), body.size() / 4);
        constexpr int kEach = 1024 * 1024 / 50; // a 50th of a second's
        QThread serving;
        auto *server = new QTcpServer;
        server->moveToThread(&serving);
        std::atomic_int port = 0, open = 0, asked = 0, highest = 0;
        connect(&serving, &QThread::started, server, [&, server] {
            server->listen(QHostAddress::AnyIPv4);
            connect(server, &QTcpServer::newConnection, server, [&, server] {
                while (auto *socket = server->nextPendingConnection()) {
                    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
                    const auto input = std::make_shared<QByteArray>();
                    connect(socket, &QTcpSocket::readyRead, socket, [&, socket, input] {
                        *input += socket->readAll();
                        if (!input->contains("\r\n\r\n"))
                            return;
                        const auto text = QString::fromLatin1(std::exchange(*input, {}));
                        const int number = ++asked;
                        if (open >= most || (once && number > 1)) {
                            if (refusal < 0)
                                return;
                            if (refusal == 0)
                                return socket->disconnectFromHost();
                            // (With a page that says so, which is no part of the file.)
                            socket->write("HTTP/1.1 " + QByteArray::number(refusal) + " No\r\nContent-Type: text/html\r\nContent-Length: 5000\r\n\r\n");
                            socket->flush();
                            socket->write(QByteArray(5000, '!'));
                            return;
                        }
                        ++open;
                        highest = std::max(highest.load(), open.load());
                        qint64 from = 0, to = body.size() - 1;
                        const auto range = QRegularExpression(QStringLiteral("(?i)range: bytes=(\\d+)-(\\d*)")).match(text);
                        if (ranges && range.hasMatch()) {
                            from = range.captured(1).toLongLong();
                            if (!range.captured(2).isEmpty())
                                to = range.captured(2).toLongLong();
                            socket->write("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes " + QByteArray::number(from) + '-' + QByteArray::number(to) + '/' +
                                          QByteArray::number(body.size()) + "\r\n");
                        } else {
                            socket->write("HTTP/1.1 200 OK\r\n");
                        }
                        socket->write("Content-Type: video/mp4\r\nContent-Length: " + QByteArray::number(to - from + 1) + "\r\n\r\n");
                        auto *send = new QTimer(socket);
                        const auto at = std::make_shared<qint64>(from);
                        const auto gone = std::make_shared<bool>(false);
                        const auto leave = [&, gone] { if (!std::exchange(*gone, true)) --open; };
                        connect(socket, &QTcpSocket::disconnected, send, leave);
                        connect(send, &QTimer::timeout, socket, [&, socket, send, at, from, to, number, leave] {
                            if (silentOne == number && *at > from)
                                return;
                            if (cutAfter && (ranges || number < 3) && *at - from >= cutAfter * number / (ranges ? number : 1)) {
                                socket->disconnectFromHost();
                                return send->stop();
                            }
                            const auto n = std::min<qint64>(kEach, to - *at + 1);
                            socket->write(body.constData() + *at, n);
                            *at += n;
                            if (*at > to) {
                                send->stop();
                                leave();
                            }
                        });
                        send->start(20);
                    });
                }
            });
            port = server->serverPort();
        });
        serving.start();
        QTRY_VERIFY(port > 0);
        const auto path = m_dir.filePath(QStringLiteral("swarm-%1.mp4").arg(QString::fromLatin1(QTest::currentDataTag()).remove(QRegularExpression(QStringLiteral("\\W")))));
        // (Each port is a site of its own: what one takes is remembered.)
        QElapsedTimer took;
        took.start();
        qint64 last = -1;
        bool back = false;
        QString problem;
        try {
            video::streamToFile(QUrl(QStringLiteral("http://127.0.0.1:%1/film.mp4").arg(port.load())), {}, path, [&](qint64 done, qint64) {
                back |= done < last;
                last = done;
            });
        } catch (const Error &e) {
            problem = e.message();
        }
        const auto ms = took.elapsed();
        qInfo("%lld ms, %d requests, %d at once", ms, asked.load(), highest.load());
        QMetaObject::invokeMethod(server, &QObject::deleteLater);
        serving.quit();
        serving.wait();
        QCOMPARE(problem, QString());
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(file.readAll() == body);
        QVERIFY(!back);
        QCOMPARE(last, body.size());
        QVERIFY2(ms < atMostMs, qPrintable(QString::number(ms)));
    }

    // Stopped in the middle, it goes on with what is missing.
    void swarmGoesOn() {
        Fixture server;
        QByteArray body(5 * 1024 * 1024, Qt::Uninitialized);
        QRandomGenerator(3).fillRange(reinterpret_cast<quint32 *>(body.data()), body.size() / 4);
        server.files.insert("/film", {"video/mp4", body});
        const auto path = m_dir.filePath("goeson.mp4");
        QFile got(path + ".got"), map(path + ".got.map");
        // (Wrong bytes where it says nothing is.)
        auto half = body;
        half.replace(1000000, 2000000, QByteArray(2000000, 'x'));
        QVERIFY(got.open(QIODevice::WriteOnly) && got.write(half) == half.size());
        QVERIFY(map.open(QIODevice::WriteOnly));
        map.write(QByteArray::number(body.size()) + " 0-999999 3000000-" + QByteArray::number(body.size() - 1));
        got.close();
        map.close();
        qint64 first = -1;
        video::streamToFile(QUrl(QStringLiteral("http://127.0.0.1:%1/film").arg(server.port())), {}, path, [&](qint64 done, qint64) { if (first < 0) first = done; });
        QFile file(path);
        QVERIFY(file.open(QIODevice::ReadOnly));
        QVERIFY(file.readAll() == body);
        QVERIFY(first >= body.size() - 2000000);
    }

    // How many at once: more while they bring more, fewer once refused.
    void pace() {
        const auto run = [](swarm::Pace &pace, qint64 from, qint64 to, const std::function<double(int)> &rate, int refuse = 0) {
            for (qint64 at = from; at < to; at += 200) {
                if (refuse && pace.target() > refuse)
                    pace.pushedBack(at, pace.target());
                pace.moved(qint64(rate(pace.target()) / 5));
                pace.look(at, pace.target(), true);
            }
        };
        // Each connection held to a speed: as many as may be.
        swarm::Pace held(16, 4);
        run(held, 0, 20000, [](int n) { return n * 1e6; });
        QCOMPARE(held.target(), 16);
        // The line itself is full: no more than what fills it, but for a
        // short try now and then.
        swarm::Pace full(16, 4);
        QList<int> seen;
        run(full, 0, 5000, [](int n) { return std::min(n, 4) * 1e6; });
        for (int i = 0; i < 100; ++i) {
            run(full, 5000 + i * 200, 5200 + i * 200, [](int n) { return std::min(n, 4) * 1e6; });
            seen.append(full.target());
        }
        QVERIFY(seen.count(4) > 70);
        // Refused past three.
        swarm::Pace refused(16, 6);
        run(refused, 0, 30000, [](int n) { return n * 1e6; }, 3);
        QVERIFY(refused.target() <= 3 && refused.target() >= 2);
    }

    void peakStorage() {
        constexpr qint64 mb = 1024 * 1024;
        QCOMPARE(video::requiredBytes(0, 100 * mb, false), 108 * mb);
        QCOMPARE(video::requiredBytes(50 * mb, 100 * mb, true), 160 * mb);
        QCOMPARE(video::requiredBytes(100 * mb, 100 * mb, true), 110 * mb);
        QCOMPARE(video::requiredBytes(0, -1, false), 8 * mb);
    }

    void episodeNames() {
        QCOMPARE(video::episodeName("Title:One/Two", "15.5"), QString("Title_One_Two - Episode 15.5"));
        QCOMPARE(video::episodeName("Show", "Special?"), QString("Show - Special_"));
    }

    void mergedEpisode() {
        const auto tool = video::ffmpeg();
        if (tool.isEmpty()) QSKIP("FFmpeg unavailable");
        QTemporaryDir root;
        QTemporaryDir parts(root.filePath("work XXXXXX"));
        QVERIFY(parts.isValid());
        QProcess fixture;
        fixture.setWorkingDirectory(parts.path());
        fixture.start(tool, {"-nostdin", "-f", "lavfi", "-i", "color=size=128x96:rate=24",
                             "-f", "lavfi", "-i", "sine", "-t", "3", "-c:v", "mpeg2video", "-c:a", "aac",
                             "-f", "hls", "-hls_time", "1", "video.m3u8"});
        QVERIFY(fixture.waitForFinished());
        QVERIFY2(fixture.exitCode() == 0, fixture.readAllStandardError().constData());
        QFile captions(parts.filePath("sub-1.vtt"));
        QVERIFY(captions.open(QIODevice::WriteOnly));
        captions.write("WEBVTT\n\n00:00:00.000 --> 00:00:01.000\nHello\n");
        captions.close();
        QFile existing(root.filePath("Show - Episode 1.mkv"));
        QVERIFY(existing.open(QIODevice::WriteOnly));
        existing.write("original");
        existing.close();
        const QJsonObject index{{"file", "video.m3u8"},
            {"subtitles", QJsonArray{QJsonObject{{"file", "sub-1.vtt"}, {"lang", "English"}}}}};
        const auto result = video::mergeEpisode(tool, parts.path(), "Show - Episode 1", index);
        QCOMPARE(result, root.filePath("Show - Episode 1 (2).mkv"));
        QCOMPARE(existing.size(), 8);
        QVERIFY(parts.remove());
        fixture.setWorkingDirectory(root.path());
        fixture.start(tool, {"-nostdin", "-v", "error", "-i", result, "-map", "0:v", "-map", "0:a",
                             "-f", "null", "-", "-map", "0:s", "-f", "srt", "pipe:1"});
        QVERIFY(fixture.waitForFinished());
        QVERIFY2(fixture.exitCode() == 0, fixture.readAllStandardError().constData());
        QVERIFY(fixture.readAllStandardOutput().contains("Hello"));
    }

    void initTestCase() {
        Database::open(m_dir.filePath(QStringLiteral("video.db")));
        Http::setTestHandler([this](const Request &request) -> std::optional<Response> {
            if (request.url.host() != QLatin1String("video.test"))
                return std::nullopt;
            const auto path = request.url.path();
            {
                QMutexLocker lock(&m_counting);
                ++m_hits[path];
            }
            Response r;
            r.status = 200;
            r.finalUrl = request.url;
            // The master redirects to a CDN folder; parts are relative to it.
            if (path == QLatin1String("/watch/master.m3u8")) {
                r.finalUrl = QUrl(QStringLiteral("https://video.test/cdn/master.m3u8"));
                r.body = "#EXTM3U\n"
                         "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"Japanese\",DEFAULT=YES,URI=\"audio/ja.m3u8\"\n"
                         "#EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=854x480,AUDIO=\"aud\"\nlow/index.m3u8\n"
                         "#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,AUDIO=\"aud\"\nhigh/index.m3u8\n"
                         "#EXT-X-STREAM-INF:BANDWIDTH=9000000,RESOLUTION=3840x2160,AUDIO=\"aud\"\nuhd/index.m3u8\n";
            } else if (path == QLatin1String("/cdn/high/index.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n"
                         "#EXT-X-KEY:METHOD=AES-128,URI=\"https://video.test/keys/k1\",IV=0x01\n"
                         "#EXTINF:4,\nseg1.jpg\n#EXTINF:4,\nseg2.jpg\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/wrapped.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nhttps://video.test/p/1.image?sig=1\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/p/1.image")) {
                r.body = png() + ts(3);
            } else if (path == QLatin1String("/song/master.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=64000\nlow.m3u8\n#EXT-X-STREAM-INF:BANDWIDTH=160000\nsong.m3u8\n";
            } else if (path == QLatin1String("/song/song.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:9.984,\n1.m4s\n#EXTINF:4.5,\n2.m4s\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/song/init.mp4")) {
                r.body = songStart();
            } else if (path == QLatin1String("/song/1.m4s") || path == QLatin1String("/song/2.m4s")) {
                // What is only about the part comes first.
                r.body = box("styp", "iso6") + box("sidx", "of this part") + box("moof", path.toUtf8()) + box("mdat", "sound");
            } else if (path == QLatin1String("/song/mp3.m3u8")) {
                r.body = "#EXTM3U\n#EXTINF:5,\na.mp3\n#EXTINF:5,\nb.mp3\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/song/a.mp3") || path == QLatin1String("/song/b.mp3")) {
                r.body = QByteArray("ID3\4\0\0\0\0\0\4time", 14) + "\xFF\xFB" + path.right(5).left(1).toUtf8();
            } else if (path == QLatin1String("/song/locked.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-KEY:METHOD=SAMPLE-AES,URI=\"skd://key\"\n#EXTINF:5,\na.mp3\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/song/station.m3u8")) {
                r.body = "#EXTM3U\n#EXTINF:5,\na.mp3\n";
            } else if (path == QLatin1String("/cdn/audio/ja.m3u8")) {
                r.body = "#EXTM3U\n#EXT-X-MAP:URI=\"init.mp4\"\n#EXTINF:4,\n#EXT-X-BYTERANGE:100@0\nall.m4s\n"
                         "#EXTINF:4,\n#EXT-X-BYTERANGE:50\nall.m4s\n#EXT-X-ENDLIST\n";
            } else if (path == QLatin1String("/keys/k1")) {
                r.body = QByteArray(16, 'k');
            } else if (path.endsWith(QLatin1String(".jpg"))) {
                // Transport stream parts under another name.
                r.body = QByteArray(1, char(0x47)) + path.toUtf8();
            } else if (path == QLatin1String("/cdn/audio/init.mp4")) {
                r.body = QByteArray("\0\0\0\x18" "ftypiso6", 12);
            } else if (path == QLatin1String("/cdn/audio/all.m4s")) {
                QByteArray range;
                for (const auto &[name, value] : request.headers)
                    if (name == "Range")
                        range = value;
                r.status = 206;
                r.body = QByteArray("\0\0\0\x10" "moof", 8) + range;
                if (range.endsWith("100-149")) {
                    // Some send all of the file whatever they are asked for.
                    r.status = 200;
                    r.body = QByteArray(100, 'x') + r.body.leftJustified(50 - 7, ' ', true) + "100-149" + QByteArray(300, 'y');
                }
            } else {
                r.status = 404;
            }
            return r;
        });
    }

    void picksVariantAtMost1080() {
        const auto v = video::pickVariant(QStringLiteral("#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1x2160\nuhd.m3u8\n"
                                                         "#EXT-X-STREAM-INF:BANDWIDTH=2,RESOLUTION=1x720,AUDIO=\"a\"\nhd.m3u8\n"));
        QCOMPARE(v.uri, QStringLiteral("hd.m3u8"));
        QCOMPARE(v.audioGroup, QStringLiteral("a"));
        // Only taller ones: the tallest.
        QCOMPARE(video::pickVariant(QStringLiteral("#EXT-X-STREAM-INF:RESOLUTION=1x2160\nuhd.m3u8\n")).uri, QStringLiteral("uhd.m3u8"));
    }

    void savesHlsWithAudioKeysAndRanges() {
        const auto folder = m_dir.filePath(QStringLiteral("ep1"));
        qint64 lastDone = 0, lastTotal = 0;
        const auto saved = video::save(QUrl(QStringLiteral("https://video.test/watch/master.m3u8")), {}, folder,
                                       [&](qint64 done, qint64 total) { lastDone = done, lastTotal = total; });
        QVERIFY(saved.hls);
        QCOMPARE(saved.file, QStringLiteral("video.m3u8"));
        QCOMPARE(lastDone, 4);
        QCOMPARE(lastTotal, 4);
        const auto master = read(folder + QStringLiteral("/video.m3u8"));
        QVERIFY(master.contains(QStringLiteral("URI=\"a.m3u8\"")));
        QVERIFY(master.contains(QStringLiteral("\nv.m3u8\n")));
        const auto video = read(folder + QStringLiteral("/v.m3u8"));
        QVERIFY(video.contains(QStringLiteral("URI=\"v-key.1.key\",IV=0x01")));
        QVERIFY(video.contains(QStringLiteral("\nv-00001.ts\n")));
        QVERIFY(video.contains(QStringLiteral("\nv-00002.ts\n")));
        QCOMPARE(read(folder + QStringLiteral("/v-00002.ts")).mid(1), QStringLiteral("/cdn/high/seg2.jpg"));
        QCOMPARE(m_hits.value(QStringLiteral("/cdn/uhd/index.m3u8")), 0);
        const auto audio = read(folder + QStringLiteral("/a.m3u8"));
        QVERIFY(audio.contains(QStringLiteral("#EXT-X-MAP:URI=\"a-init.1.mp4\"")));
        QVERIFY(!audio.contains(QStringLiteral("BYTERANGE")));
        QVERIFY(audio.contains(QStringLiteral("\na-00001.m4s\n")));
        QVERIFY(read(folder + QStringLiteral("/a-00001.m4s")).endsWith(QStringLiteral("0-99")));
        QVERIFY(read(folder + QStringLiteral("/a-00002.m4s")).endsWith(QStringLiteral("100-149")));

        // Again: what is there is kept, only the playlists are asked again.
        m_hits.clear();
        video::save(QUrl(QStringLiteral("https://video.test/watch/master.m3u8")), {}, folder, [](qint64, qint64) {});
        QCOMPARE(m_hits.value(QStringLiteral("/cdn/high/seg1.jpg")), 0);
        QCOMPARE(m_hits.value(QStringLiteral("/keys/k1")), 0);
        QCOMPARE(m_hits.value(QStringLiteral("/cdn/high/index.m3u8")), 1);
    }

    // A song in parts is one file: an MP4 with an index of its parts, which
    // gives it its length and lets it be sought in; MP3 parts without the
    // time in front of each. Not a locked one, nor a station.
    void savesSongsInPartsAsOneFile() {
        const auto path = m_dir.filePath(QStringLiteral("song"));
        const auto save = [&](const char *name) {
            return video::saveSong(QUrl(QStringLiteral("https://video.test/song/") + QLatin1String(name)), {}, path, 1024 * 1024);
        };
        const auto bytes = [&] {
            QFile file(path);
            return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
        };
        const auto saved = save("master.m3u8");
        QCOMPARE(saved.ending, QStringLiteral("m4a"));
        const auto part = [](const char *name) { return box("moof", name) + box("mdat", "sound"); };
        const auto one = part("/song/1.m4s"), two = part("/song/2.m4s");
        const auto number = [](quint32 n) {
            QByteArray out(4, '\0');
            qToBigEndian(n, out.data());
            return out;
        };
        // Track 7, 44100 a second: 9.984 s and 4.5 s.
        const auto index = box("sidx", number(0) + number(7) + number(44100) + number(0) + number(0) + number(2) + number(quint32(one.size()))
                                           + number(440294) + number(0x90000000) + number(quint32(two.size())) + number(198450) + number(0x90000000));
        QCOMPARE(bytes(), songStart() + index + one + two);
        QCOMPARE(saved.bytes, bytes().size());
        QCOMPARE(m_hits.value(QStringLiteral("/song/low.m3u8")), 0);

        QCOMPARE(save("mp3.m3u8").ending, QStringLiteral("mp3"));
        QCOMPARE(bytes(), QByteArray("\xFF\xFB" "a\xFF\xFB" "b"));
        QVERIFY_THROWS_EXCEPTION(Error, save("locked.m3u8"));
        QVERIFY_THROWS_EXCEPTION(Error, save("station.m3u8"));
    }

    void savesWrappedPartsUnwrapped() {
        const auto folder = m_dir.filePath(QStringLiteral("wrapped"));
        video::save(QUrl(QStringLiteral("https://video.test/wrapped.m3u8")), {}, folder, [](qint64, qint64) {});
        QFile part(folder + QStringLiteral("/v-00001.ts"));
        QVERIFY(part.open(QIODevice::ReadOnly));
        QCOMPARE(part.readAll(), ts(3));
    }

    // Images read from the cache count as used, so trimming drops the ones
    // nobody looked at first.
    // One connection for a site, whichever worker asks.
    void workersShareConnections() {
        Fixture server;
        server.files.insert("/a", {"text/plain", "hello"});
        const QUrl base(QStringLiteral("http://127.0.0.1:%1/").arg(server.port()));
        const auto ask = [&](const char *path, int timeoutMs = 5000, CancelFlag cancel = {}) {
            QThreadPool workers;
            auto future = QtConcurrent::run(&workers, [=] {
                CancelScope scope(cancel);
                try {
                    return Http::get(base.resolved(QUrl(QString::fromLatin1(path))), {}, timeoutMs).body;
                } catch (const Error &e) {
                    return QByteArray::number(e.status());
                }
            });
            while (!future.isFinished())
                QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
            return future.result();
        };
        for (int i = 0; i < 6; ++i)
            QCOMPARE(ask("a"), QByteArray("hello"));
        QCOMPARE(server.connections, 1);
        // Leaving, or no answer, does not hold up the next.
        const auto cancel = std::make_shared<std::atomic_bool>(false);
        QTimer::singleShot(100, this, [cancel] { cancel->store(true); });
        QElapsedTimer clock;
        clock.start();
        QCOMPARE(ask("silent", 5000, cancel), QByteArray("499"));
        QVERIFY(clock.elapsed() < 1500);
        QCOMPARE(ask("silent", 300), QByteArray("504"));
        QCOMPARE(ask("a"), QByteArray("hello"));
        // Many at once.
        QThreadPool workers;
        workers.setMaxThreadCount(12);
        QList<QFuture<QByteArray>> all;
        for (int i = 0; i < 40; ++i)
            all.append(QtConcurrent::run(&workers, [=] { return Http::get(base.resolved(QUrl("a"))).body; }));
        for (auto &one : all) {
            while (!one.isFinished())
                QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
            QCOMPARE(one.result(), QByteArray("hello"));
        }
    }

    // A picture whose connection stands still is asked for again over
    // another, and what came of a part of one is never taken for it.
    void stuckPicturesAreAskedAgain() {
        // (Whether a picture is on SCANCORE's own site is a setting.)
        Database::open(m_dir.filePath(QStringLiteral("pictures.db")));
        Fixture server;
        const QByteArray whole(200000, 'p');
        for (const auto *path : {"/fine", "/hangs", "/halts", "/cut", "/never"})
            server.files.insert(path, {"image/png", whole});
        server.hangs.insert("/hangs", 1);
        server.halts.insert("/halts", 1);
        server.cuts.insert("/cut", 1);
        server.halts.insert("/never", 100);
        const QUrl base(QStringLiteral("http://127.0.0.1:%1/").arg(server.port()));
        const auto ask = [&](const char *path, int timeoutMs = 20000) {
            QThreadPool workers;
            auto future = QtConcurrent::run(&workers, [=] {
                Request request;
                request.url = base.resolved(QUrl(QString::fromLatin1(path)));
                request.lane = Lane::Images;
                request.timeoutMs = timeoutMs;
                try {
                    return Http::send(request).body;
                } catch (const Error &e) {
                    return QByteArray::number(e.status());
                }
            });
            while (!future.isFinished())
                QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
            return future.result();
        };
        QCOMPARE(ask("fine"), whole);
        QElapsedTimer clock;
        clock.start();
        QCOMPARE(ask("hangs"), whole);
        QVERIFY2(clock.elapsed() < 2500, qPrintable(QString::number(clock.elapsed())));
        clock.start();
        QCOMPARE(ask("halts"), whole);
        QVERIFY2(clock.elapsed() < 2500, qPrintable(QString::number(clock.elapsed())));
        QCOMPARE(ask("cut"), whole);
        QCOMPARE(ask("never", 1500), QByteArray("504"));
        QCOMPARE(ask("fine"), whole);
    }

    void imageCacheKeepsWhatWasRead() {
        ImageCache::init(m_dir.filePath(QStringLiteral("images")), 1024 * 1024 * 1024);
        const auto read = QStringLiteral("https://video.test/p/1.image?read");
        const auto unread = QStringLiteral("https://video.test/p/1.image?unread");
        const int before = m_hits.value(QStringLiteral("/p/1.image"));
        ImageCache::fetch(read, {});
        ImageCache::fetch(unread, {});
        const auto old = QDateTime::currentDateTime().addDays(-3);
        QStringList files;
        QDirIterator it(m_dir.filePath(QStringLiteral("images")), QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext())
            files.append(it.next());
        QCOMPARE(files.size(), 2);
        for (const auto &path : files) {
            QFile file(path);
            QVERIFY(file.open(QIODevice::ReadWrite));
            QVERIFY(file.setFileTime(old, QFileDevice::FileModificationTime));
        }
        ImageCache::fetch(read, {});
        ImageCache::setBudget(ImageCache::sizeOnDisk() - 1);
        ImageCache::trim();
        QCOMPARE(m_hits.value(QStringLiteral("/p/1.image")), before + 2);
        // The one read is still there: no new download for it.
        ImageCache::fetch(read, {});
        QCOMPARE(m_hits.value(QStringLiteral("/p/1.image")), before + 2);
        ImageCache::fetch(unread, {});
        QCOMPARE(m_hits.value(QStringLiteral("/p/1.image")), before + 3);
    }

    void findsWhereMediaStarts() {
        QCOMPARE(video::mediaStart(ts(6), false), 0);
        QCOMPARE(video::mediaStart(png() + ts(6), false), png().size());
        // Dressed, too short to tell yet; then the whole of a short part.
        QCOMPARE(video::mediaStart(png() + ts(2), false), -1);
        QCOMPARE(video::mediaStart(png() + ts(2), true), png().size());
        // A GIF starts with 0x47 too.
        QCOMPARE(video::mediaStart("GIF89a" + QByteArray(40, 'g') + ts(6), false), 46);
        const QByteArray moof("\0\0\0\x10moof\0\0\0\0\0\0\0\0", 16);
        QCOMPARE(video::mediaStart(moof, false), 0);
        QCOMPARE(video::mediaStart("\xFF\xD8\xFF\xE0" + QByteArray(100, 'j') + moof, false), 104);
        QCOMPARE(video::mediaStart("WEBVTT\n\n00:00.000 --> 00:01.000\nhi\n", false), 0);
        QCOMPARE(video::mediaStart(QByteArray("\xFF\xF1\x50\x80", 4), false), 0);
        // Something unknown, all of it: left as it is.
        QCOMPARE(video::mediaStart(QByteArray(5000, 'x'), true), 0);
        QCOMPARE(video::mediaStart(QByteArray(10, 'x'), false), -1);
    }

    void rewritesPlaylists() {
        QList<std::tuple<QString, video::Part, QString, bool>> seen;
        const auto address = [&](const QUrl &url, video::Part kind, const QString &suffix, bool subs) {
            seen.append({url.toString(), kind, suffix, subs});
            return "R" + QByteArray::number(seen.size()) + '.' + suffix.toLatin1();
        };
        const auto master = video::rewritePlaylist("#EXTM3U\n"
                                                   "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"s\",NAME=\"en\",URI=\"subs/en.txt\"\n"
                                                   "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"ja\",URI=\"audio.m3u8\"\r\n"
                                                   "#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO=\"a\",SUBTITLES=\"s\"\n"
                                                   "hd/list.php?id=4\n",
                                                   QUrl(QStringLiteral("https://cdn.test/v/master")), false, address);
        QCOMPARE(master, QByteArray("#EXTM3U\n#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"s\",NAME=\"en\",URI=\"R1.m3u8\"\n"
                                    "#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"ja\",URI=\"R2.m3u8\"\n"
                                    "#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO=\"a\",SUBTITLES=\"s\"\nR3.m3u8\n"));
        QCOMPARE(seen[0], std::make_tuple(QStringLiteral("https://cdn.test/v/subs/en.txt"), video::Part::Playlist, QStringLiteral("m3u8"), true));
        QCOMPARE(seen[2], std::make_tuple(QStringLiteral("https://cdn.test/v/hd/list.php?id=4"), video::Part::Playlist, QStringLiteral("m3u8"), false));

        seen.clear();
        const auto media = video::rewritePlaylist("#EXTM3U\n#EXT-X-TARGETDURATION:6\n"
                                                  "#EXTINF:6,\nhttps://img.test/a.image?x=1\n"
                                                  "#EXT-X-KEY:METHOD=AES-128,URI=\"k.bin\",IV=0x1\n#EXTINF:6,\nb.jpg\n"
                                                  "#EXT-X-KEY:METHOD=NONE\n#EXT-X-BYTERANGE:10@0\n#EXTINF:6,\nc.ts\n"
                                                  "#EXTINF:6,\nskd://not-http\n#EXT-X-ENDLIST\n",
                                                  QUrl(QStringLiteral("https://cdn.test/v/hd/list.php?id=4")), false, address);
        QVERIFY(media.contains("\nR1.ts\n"));
        QVERIFY(media.contains("URI=\"R2.key\",IV=0x1"));
        QVERIFY(media.contains("\nskd://not-http\n"));
        QCOMPARE(std::get<1>(seen[0]), video::Part::Media);
        QCOMPARE(std::get<1>(seen[1]), video::Part::Raw); // the key
        QCOMPARE(std::get<1>(seen[2]), video::Part::Raw); // encrypted
        QCOMPARE(std::get<1>(seen[3]), video::Part::Raw); // a byte range
        QCOMPARE(std::get<0>(seen[2]), QStringLiteral("https://cdn.test/v/hd/b.jpg"));

        seen.clear();
        video::rewritePlaylist("#EXTM3U\n#EXT-X-MAP:URI=\"init.png\"\n#EXTINF:4,\n1.css\n", QUrl(QStringLiteral("https://cdn.test/")), false, address);
        QCOMPARE(std::get<2>(seen[0]), QStringLiteral("mp4"));
        QCOMPARE(std::get<2>(seen[1]), QStringLiteral("m4s"));
        seen.clear();
        video::rewritePlaylist("#EXTM3U\n#EXTINF:4,\n1.txt\n", QUrl(QStringLiteral("https://cdn.test/")), true, address);
        QCOMPARE(std::get<2>(seen[0]), QStringLiteral("vtt"));
    }

    // YouTube's list of sizes: one that fills the player, and its sound.
    void leavesOneSizeOfASongsVideo() {
        const auto size = [](const char *codec, const char *resolution, int rate, const char *sound) {
            return QByteArray("#EXT-X-STREAM-INF:BANDWIDTH=") + QByteArray::number(rate) + ",CODECS=\"" + codec + ",mp4a.40.2\",RESOLUTION=" + resolution
                + ",AUDIO=\"" + sound + "\"\nhttps://manifest.googlevideo.com/" + codec + resolution + QByteArray::number(rate) + "\n";
        };
        const QByteArray text = "#EXTM3U\n#EXT-X-MEDIA:URI=\"low\",TYPE=AUDIO,GROUP-ID=\"233\",NAME=\"Default\"\n"
                                "#EXT-X-MEDIA:URI=\"high\",TYPE=AUDIO,GROUP-ID=\"234\",NAME=\"Default\"\n"
                                "#EXT-X-MEDIA:URI=\"words\",TYPE=SUBTITLES,GROUP-ID=\"vtt\",NAME=\"English\"\n"
            + size("avc1", "426x240", 1, "233") + size("avc1", "640x360", 2, "234") + size("avc1", "1080x1920", 3, "234") + size("avc1", "1920x1080", 4, "234")
            + size("vp09", "1920x1080", 5, "234") + size("vp09", "3840x2160", 6, "234");
        const auto as = [](const QUrl &url, video::Part, const QString &, bool) { return url.fileName().toLatin1(); };
        const auto out = video::rewritePlaylist(text, QUrl(QStringLiteral("https://manifest.googlevideo.com/api/manifest/hls_variant/master")), false, as);
        QCOMPARE(out.count("#EXT-X-STREAM-INF"), 1);
        QVERIFY(out.contains("\navc1640x3602\n"));
        QVERIFY(out.contains("GROUP-ID=\"234\"") && !out.contains("GROUP-ID=\"233\"") && !out.contains("SUBTITLES"));
        // Every other site's stays as it is.
        QCOMPARE(video::rewritePlaylist(text, QUrl(QStringLiteral("https://cdn.test/master")), false, as).count("#EXT-X-STREAM-INF"), 6);
    }

    // A song's file and nothing else of theirs.
    void knowsASongsFile() {
        QVERIFY(video::StreamRelay::song(QUrl(QStringLiteral("https://rr1---sn-abc.googlevideo.com/videoplayback?expire=1&clen=9"))));
        QVERIFY(!video::StreamRelay::song(QUrl(QStringLiteral("https://rr1---sn-abc.googlevideo.com/videoplayback/id/1/seg.ts"))));
        QVERIFY(!video::StreamRelay::song(QUrl(QStringLiteral("https://cdn.test/videoplayback?expire=1"))));
    }

    // In parts, whole for the player, wherever it starts.
    void passesASongOnInParts() {
        QByteArray file(3'400'000, '\0');
        for (qsizetype i = 0; i < file.size(); ++i)
            file[i] = char(i * 31 >> 3);
        std::atomic<int> asked = 0;
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            for (const auto &[name, value] : request.headers)
                if (name == "Range") {
                    ++asked;
                    const auto span = value.mid(6).split('-');
                    const auto from = span[0].toLongLong(), to = std::min<qint64>(span[1].toLongLong(), file.size() - 1);
                    Response part{206, file.mid(from, to - from + 1), "audio/webm", request.url, {}};
                    part.headers.append({"Content-Range", "bytes " + QByteArray::number(from) + '-' + QByteArray::number(to) + '/' + QByteArray::number(file.size())});
                    return part;
                }
            return Response{400, {}, {}, request.url, {}};
        });
        const auto clear = qScopeGuard([] { Http::setTestHandler({}); });
        const auto url = video::StreamRelay::wrap(QUrl(QStringLiteral("https://rr1.googlevideo.com/videoplayback?expire=1")), {});
        QNetworkAccessManager client;
        for (const qint64 from : {0, 0, 1'000'000}) {
            QNetworkRequest request(url);
            if (from > 0)
                request.setRawHeader("Range", "bytes=" + QByteArray::number(from) + '-');
            std::unique_ptr<QNetworkReply> reply(client.get(request));
            QSignalSpy done(reply.get(), &QNetworkReply::finished);
            QVERIFY(done.wait(10000));
            QCOMPARE(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), from > 0 ? 206 : 200);
            QCOMPARE(reply->header(QNetworkRequest::ContentLengthHeader).toLongLong(), file.size() - from);
            QVERIFY(reply->readAll() == file.mid(from));
        }
        QVERIFY(asked > 9);
    }

    // The relay end to end, between a fixture server and a client.
    void relaysWrappedStreams() {
        Fixture server;
        const auto base = QStringLiteral("http://127.0.0.1:%1").arg(server.port());
        server.files.insert("/master", {"text/plain", "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmedia?q=1\n"});
        server.files.insert("/media", {"text/plain", "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nseg.image\n"
                                                     "#EXTINF:4,\nplain.jpg\n#EXT-X-ENDLIST\n"});
        server.files.insert("/seg.image", {"image/png", png() + ts(40)});
        server.files.insert("/plain.jpg", {"image/jpeg", ts(8)});
        server.files.insert("/movie", {"video/mp4", QByteArray(300000, 'm')});
        const Headers headers{{"Referer", "https://site.test/"}};
        QNetworkAccessManager client;
        const auto get = [&](const QUrl &url, const QByteArray &range = {}) {
            QNetworkRequest request(url);
            if (!range.isEmpty())
                request.setRawHeader("Range", range);
            auto *reply = client.get(request);
            QSignalSpy done(reply, &QNetworkReply::finished);
            done.wait(10000);
            // The relay's own request ends a moment after its last byte.
            QTest::qWait(50);
            reply->deleteLater();
            return reply;
        };

        const QString direct = base + QStringLiteral("/embedded.mp4");
        const auto urls = video::StreamRelay::playbackUrls({base + QStringLiteral("/master"), direct, base + QStringLiteral("/media?q=1")}, headers);
        QCOMPARE(urls.size(), 3);
        QCOMPARE(urls[1], direct);
        const QUrl top(urls[0]), audio(urls[2]);
        QCOMPARE(top.path().section('/', 1, 1), audio.path().section('/', 1, 1));
        const auto audioParts = get(audio)->readAll().split('\n');
        QCOMPARE(get(QUrl(QString::fromUtf8(audioParts.value(3))))->readAll(), ts(40));
        QCOMPARE(top.host(), QStringLiteral("127.0.0.1"));
        auto *reply = get(top);
        QCOMPARE(reply->rawHeader("Content-Type"), QByteArray("application/vnd.apple.mpegurl"));
        QCOMPARE(server.lastHeaders.value("referer"), QByteArray("https://site.test/"));
        const auto variant = QUrl(QString::fromUtf8(reply->readAll().split('\n').value(2)));
        QVERIFY(variant.path().endsWith(QLatin1String(".m3u8")));
        const auto parts = get(variant)->readAll().split('\n');
        const auto wrapped = QUrl(QString::fromUtf8(parts.value(3)));
        const auto plain = QUrl(QString::fromUtf8(parts.value(5)));
        QVERIFY(wrapped.path().endsWith(QLatin1String(".ts")));
        QCOMPARE(server.lastPath, QByteArray("/media?q=1"));

        // The picture taken off, the length less it; then further in.
        reply = get(wrapped);
        QCOMPARE(reply->header(QNetworkRequest::ContentLengthHeader).toLongLong(), ts(40).size());
        QCOMPARE(reply->readAll(), ts(40));
        reply = get(wrapped, "bytes=376-");
        QCOMPARE(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), 206);
        QCOMPARE(reply->readAll(), ts(40).mid(376));
        QCOMPARE(reply->rawHeader("Content-Range"), "bytes 376-" + QByteArray::number(ts(40).size() - 1) + '/' + QByteArray::number(ts(40).size()));
        QCOMPARE(get(plain)->readAll(), ts(8));
        // Seven requests go over the connections there are, usually one; on
        // a busy computer the next may come before the last one is free.
        QVERIFY2(server.connections <= 4, qPrintable(QString::number(server.connections)));

        // Not a playlist after all: passed on as it is, ranges included.
        reply = get(video::StreamRelay::wrap(QUrl(base + QStringLiteral("/movie")), {}), "bytes=1000-1999");
        QCOMPARE(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), 206);
        QCOMPARE(reply->readAll().size(), 1000);
        reply = get(video::StreamRelay::wrap(QUrl(base + QStringLiteral("/movie")), {}));
        QCOMPARE(reply->readAll().size(), 300000);

        // A server's refusal goes through; unknown addresses are refused.
        QCOMPARE(get(video::StreamRelay::wrap(QUrl(base + QStringLiteral("/gone")), {}))->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(),
                 404);
        auto unknown = wrapped;
        unknown.setPath(QStringLiteral("/nope/1.ts"));
        QCOMPARE(get(unknown)->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), 404);

        QVERIFY(!video::StreamRelay::wanted(QUrl(QStringLiteral("https://x.test/a.mp4"))));
        QVERIFY(video::StreamRelay::wanted(QUrl(QStringLiteral("https://x.test/a.m3u8"))));
        QVERIFY(video::StreamRelay::wanted(QUrl(QStringLiteral("https://x.test/play?id=1"))));
        QVERIFY(!video::StreamRelay::wanted(QUrl::fromLocalFile(QStringLiteral("/tmp/video.m3u8"))));
    }

    // Against a real server: SCANCORE_VIDEO_URL (HLS or a file) is saved
    // into SCANCORE_VIDEO_DIR; skipped without them.
    // Casting: the TV is given the cast proxy's address for the relay's, so
    // it gets disguised streams undressed (the relay stays on this device).
    void liveCastSubtitles() {
        const auto url = qEnvironmentVariable("SCANCORE_TEST_CAST_SUBTITLES");
        if (url.isEmpty())
            QSKIP("Set SCANCORE_TEST_CAST_SUBTITLES to an HLS WebVTT playlist");
        CastProxy proxy;
        const QUrl shared(proxy.shareSubtitle(QUrl(url), {}, QHostAddress::LocalHost));
        QNetworkAccessManager client;
        auto *reply = client.get(QNetworkRequest(shared));
        QSignalSpy done(reply, &QNetworkReply::finished);
        QVERIFY(done.wait(40000));
        QCOMPARE(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), 200);
        const auto data = reply->readAll();
        qInfo() << "Converted cues" << data.count(" --> ");
        QVERIFY(data.contains(" --> "));
        QVERIFY(!data.contains("WEBVTT"));
    }

    void castsSubtitleSegmentsAndLargeVideo() {
        Fixture server;
        const auto base = QStringLiteral("http://127.0.0.1:%1").arg(server.port());
        server.files.insert("/subs.m3u8", {"application/vnd.apple.mpegurl", "#EXTM3U\na.vtt\nb.vtt\n"});
        server.files.insert("/a.vtt", {"text/vtt", "WEBVTT\n\n00:00.000 --> 00:01.000\nOne\n"});
        server.files.insert("/b.vtt", {"text/vtt", "WEBVTT\n\n00:01.000 --> 00:02.000\nTwo\n"});
        server.files.insert("/video.m3u8", {"application/vnd.apple.mpegurl", "#EXTM3U\n#EXTINF:4,\nchunk.ts\n"});
        const QByteArray large(5 * 1024 * 1024, 'x');
        server.files.insert("/chunk.ts", {"video/mp2t", large});
        CastProxy proxy;
        const QHostAddress tv(QHostAddress::LocalHost);
        QNetworkAccessManager client;
        auto get = [&](const QString &url) {
            auto *reply = client.get(QNetworkRequest(QUrl(url)));
            QSignalSpy done(reply, &QNetworkReply::finished);
            done.wait(8000);
            reply->deleteLater();
            return reply->readAll();
        };
        const auto sub = proxy.shareSubtitle(QUrl(base + "/subs.m3u8"), {}, tv);
        QVERIFY(sub.endsWith("/subs.srt"));
        const auto body = get(sub);
        QVERIFY(body.contains("00:00:00,000 --> 00:00:01,000\nOne"));
        QVERIFY(body.contains("00:00:01,000 --> 00:00:02,000\nTwo"));
        const auto shared = proxy.share(QUrl(base + "/video.m3u8"), {}, tv, 0, true);
        const auto part = QString::fromUtf8(get(shared).split('\n').value(2));
        QCOMPARE(get(part).size(), large.size());
        server.files.insert("/direct", {"video/mp4", large});
        QCOMPARE(get(proxy.share(QUrl(base + "/direct"), {}, tv, 0, true)), large);
        proxy.clear();
        QVERIFY(get(sub).isEmpty());
    }

    void castsThroughTheRelay() {
        Fixture server;
        const auto base = QStringLiteral("http://127.0.0.1:%1").arg(server.port());
        server.files.insert("/master", {"text/plain", "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmedia\n"});
        server.files.insert("/media", {"text/plain", "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\nseg.image\n#EXT-X-ENDLIST\n"});
        server.files.insert("/seg.image", {"image/png", png() + ts(40)});
        QNetworkAccessManager client;
        const auto get = [&](const QUrl &url) {
            auto *reply = client.get(QNetworkRequest(url));
            QSignalSpy done(reply, &QNetworkReply::finished);
            done.wait(10000);
            reply->deleteLater();
            return reply->readAll();
        };
        const auto relayed = video::StreamRelay::wrap(QUrl(base + QStringLiteral("/master")), {{"Referer", "https://site.test/"}});
        CastProxy proxy;
        const QUrl shared(proxy.share(relayed, {}, QHostAddress(QHostAddress::LocalHost)));
        QVERIFY(shared.isValid());
        QVERIFY(shared.port() != relayed.port());
        const auto variant = QUrl(QString::fromUtf8(get(shared).split('\n').value(2)));
        QCOMPARE(variant.port(), shared.port());
        const auto part = QUrl(QString::fromUtf8(get(variant).split('\n').value(3)));
        QCOMPARE(part.port(), shared.port());
        QCOMPARE(get(part), ts(40));
        QCOMPARE(server.lastHeaders.value("referer"), QByteArray("https://site.test/"));

        // A share relays its own addresses (and its playlists' parts) only:
        // its token is no way to any other address, on this device or not.
        const auto status = [&](const QUrl &url) {
            auto *reply = client.get(QNetworkRequest(url));
            QSignalSpy done(reply, &QNetworkReply::finished);
            done.wait(10000);
            reply->deleteLater();
            return reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        };
        const auto token = part.path().split(QLatin1Char('/')).value(2);
        auto forged = part;
        forged.setPath(QStringLiteral("/r/%1/%2/media").arg(
            token, QString::fromLatin1(QUrl(base + QStringLiteral("/media")).toEncoded().toBase64(
                       QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals))));
        QCOMPARE(status(forged), 403);

        // A shared file is served, not the rest of its folder.
        QTemporaryDir folder;
        QFile movie(folder.filePath(QStringLiteral("movie.mp4")));
        QVERIFY(movie.open(QIODevice::WriteOnly));
        movie.write("not really a movie");
        movie.close();
        QFile other(folder.filePath(QStringLiteral("notes.mp4")));
        QVERIFY(other.open(QIODevice::WriteOnly));
        other.write("private");
        other.close();
        const QUrl file(proxy.share(QUrl::fromLocalFile(movie.fileName()), {}, QHostAddress(QHostAddress::LocalHost)));
        QCOMPARE(get(file), QByteArray("not really a movie"));
        auto sibling = file;
        sibling.setPath(file.path().section(QLatin1Char('/'), 0, -2) + QStringLiteral("/notes.mp4"));
        QCOMPARE(status(sibling), 403);
    }

    void savesFromNetwork() {
        const auto url = qEnvironmentVariable("SCANCORE_VIDEO_URL");
        if (url.isEmpty())
            QSKIP("SCANCORE_VIDEO_URL is not set");
        const auto saved = video::save(QUrl(url), {}, qEnvironmentVariable("SCANCORE_VIDEO_DIR"), [](qint64, qint64) {});
        qInfo("saved %s (hls %d)", qPrintable(saved.file), saved.hls);
    }

    // Against a real server: SCANCORE_RELAY_URL plays through the relay in
    // mpv for a few seconds, with SCANCORE_RELAY_HEADERS ({"name": "value"})
    // and mpv's own SCANCORE_RELAY_MPV_ARGS (space separated); skipped
    // without them or mpv.
    void relaysFromNetwork() {
        const auto url = qEnvironmentVariable("SCANCORE_RELAY_URL");
        const auto mpv = QStandardPaths::findExecutable(QStringLiteral("mpv"));
        if (url.isEmpty() || mpv.isEmpty())
            QSKIP("SCANCORE_RELAY_URL is not set or mpv is missing");
        Headers headers;
        const auto json = QJsonDocument::fromJson(qgetenv("SCANCORE_RELAY_HEADERS")).object();
        for (auto it = json.begin(); it != json.end(); ++it)
            headers.append({it.key().toUtf8(), it.value().toString().toUtf8()});
        const auto relayed = video::StreamRelay::wrap(QUrl(url), headers);
        QVERIFY(relayed.host() == QLatin1String("127.0.0.1"));
        QProcess player;
        QStringList args{QStringLiteral("--no-config"), QStringLiteral("--vo=null"), QStringLiteral("--ao=null"),
                         QStringLiteral("--frames=240"), QStringLiteral("--msg-level=all=warn")};
        args += qEnvironmentVariable("SCANCORE_RELAY_MPV_ARGS").split(QLatin1Char(' '), Qt::SkipEmptyParts);
        player.setProcessChannelMode(QProcess::MergedChannels);
        player.start(mpv, args << relayed.toString());
        QVERIFY(player.waitForStarted());
        QTRY_VERIFY_WITH_TIMEOUT(player.state() == QProcess::NotRunning, 90000);
        qInfo("%s", player.readAll().constData());
        QCOMPARE(player.exitCode(), 0);
    }

    void failsOnMissingPart() {
        bool failed = false;
        try {
            video::save(QUrl(QStringLiteral("https://video.test/missing.m3u8")), {}, m_dir.filePath(QStringLiteral("x")), [](qint64, qint64) {});
        } catch (const Error &) {
            failed = true;
        }
        QVERIFY(failed);
    }
};

QTEST_MAIN(Video)
#include "tst_video.moc"
