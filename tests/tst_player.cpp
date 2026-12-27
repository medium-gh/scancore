// SCANCORE's player (MpvPlayer) in a real scene: going to the next episode
// over and over, while the picture is drawn, at any moment (before the
// last one has loaded, or as the picture's fit changes). Each new video
// must play and be drawn, and the interface must never wait on mpv (2.12.x:
// after Next the picture froze with the app while the sound played on).
// Needs libmpv and an OpenGL scene; skipped without them. Run again with
// SCANCORE_PLAYER_SCENE=direct3d (Windows): the same without OpenGL.
#include "app/MpvPlayer.h"

#include <QElapsedTimer>
#include <QDataStream>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QSGRendererInterface>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QScopeGuard>
#include <QTimer>
#include <QtTest>

#include <atomic>

using namespace sc;

namespace {
bool withoutOpenGL() { return qEnvironmentVariable("SCANCORE_PLAYER_SCENE") == QLatin1String("direct3d"); }

bool drawsHere(QQuickWindow &window) {
    return window.rendererInterface()->graphicsApi() ==
           (withoutOpenGL() ? QSGRendererInterface::Direct3D11 : QSGRendererInterface::OpenGL);
}
} // namespace

class PlayerTests : public QObject {
    Q_OBJECT

private slots:
    // The video itself reaches the window, in its colours, and again at
    // another size while paused.
    void pictureReachesWindow() {
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        // No colour of the video.
        constexpr QRgb kBehind = 0xff123456;
        QQuickWindow window;
        window.setColor(QColor(kBehind));
        window.resize(320, 180);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString());
        QTRY_VERIFY2_WITH_TIMEOUT(player->position() > 0.3, qPrintable(player->error()), 10000);
        // The test card fills the whole window, its blue bar blue.
        const auto shown = [&window] {
            const auto shot = window.grabWindow().convertToFormat(QImage::Format_RGB32);
            if (qAbs(shot.width() - window.width() * window.effectiveDevicePixelRatio()) > 1)
                return false;
            for (int y = 1; y < 18; ++y)
                for (int x = 1; x < 32; ++x)
                    if (shot.pixel(x * shot.width() / 32, y * shot.height() / 18) == kBehind)
                        return false;
            const QColor bar(shot.pixel(shot.width() * 7 / 16, shot.height() / 4));
            return bar.blue() > 200 && bar.red() < 60 && bar.green() < 60;
        };
        QTRY_VERIFY_WITH_TIMEOUT(shown(), 5000);
        player->setPaused(true);
        QTest::qWait(200);
        window.resize(480, 270);
        player->setSize(QSizeF(480, 270));
        QTRY_VERIFY_WITH_TIMEOUT(shown(), 5000);
        if (qEnvironmentVariableIsSet("SCANCORE_PLAYER_SHOT"))
            window.grabWindow().save(qEnvironmentVariable("SCANCORE_PLAYER_SHOT"));
        delete player;
    }

    void generatedHlsAndEmbeddedAudio() {
        const auto fixture = qEnvironmentVariable("SCANCORE_PLAYER_HLS_FIXTURE");
        if (fixture.isEmpty())
            QSKIP("generated HLS and AAC fixture not configured");
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");

        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        const auto track = [player](const QString &type, bool selected) {
            for (const auto &item : player->tracks()) {
                const auto info = item.toMap();
                if (info.value("type").toString() == type && info.value("selected").toBool() == selected)
                    return info;
            }
            return QVariantMap();
        };
        const auto file = [&fixture](const QString &name) { return QUrl::fromLocalFile(QDir(fixture).filePath(name)).toString(); };
        player->setSource(file(QStringLiteral("master.m3u8")));
        QTRY_VERIFY_WITH_TIMEOUT(!track("audio", true).isEmpty() && !track("video", false).isEmpty(), 5000);
        const int alternate = track("video", false).value("id").toInt();
        player->setTrack("video", alternate);
        QTRY_COMPARE_WITH_TIMEOUT(track("video", true).value("id").toInt(), alternate, 5000);
        QVERIFY(!track("audio", true).isEmpty());
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 5000);

        player->setAudio({QVariantMap{{"url", file(QStringLiteral("audio0.ts"))}, {"lang", "eng"}}});
        player->setSource(file(QStringLiteral("embedded.mp4")));
        QTRY_VERIFY_WITH_TIMEOUT(track("audio", false).value("external").toBool(), 5000);
        QVERIFY(!track("audio", true).isEmpty());
        QVERIFY(!track("audio", true).value("external").toBool());
    }

    void externalAudioAfterVideoLoads() {
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");

        QTemporaryDir media;
        QVERIFY(media.isValid());
        QFile wave(media.filePath("tone.wav"));
        QVERIFY(wave.open(QIODevice::WriteOnly));
        QDataStream out(&wave);
        out.setByteOrder(QDataStream::LittleEndian);
        constexpr quint32 rate = 48000;
        constexpr quint32 frames = 3 * rate;
        out.writeRawData("RIFF", 4);
        out << quint32(36 + 4 * frames);
        out.writeRawData("WAVEfmt ", 8);
        out << quint32(16) << quint16(1) << quint16(2) << rate << quint32(4 * rate) << quint16(4) << quint16(16);
        out.writeRawData("data", 4);
        out << quint32(4 * frames);
        for (quint32 i = 0; i < frames; ++i) {
            const qint16 sample = i % 100 < 50 ? 1000 : -1000;
            out << sample << sample;
        }
        QCOMPARE(out.status(), QDataStream::Ok);
        wave.close();
        QFile second(media.filePath("second.wav"));
        QVERIFY(wave.copy(second.fileName()));

        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setAudioLanguages(QStringLiteral("jpn,eng"));
        player->setAudio(QVariantList{
            QVariantMap{{"url", QUrl::fromLocalFile(media.filePath("missing.wav")).toString()}, {"lang", "jpn"}},
            QVariantMap{{"url", QUrl::fromLocalFile(wave.fileName()).toString()}, {"lang", "eng"}},
            QVariantMap{{"url", QUrl::fromLocalFile(second.fileName()).toString()}, {"lang", "jpn"}},
        });
        const auto selectedAudio = [player] {
            for (const auto &track : player->tracks()) {
                const auto t = track.toMap();
                if (t.value("type") == QStringLiteral("audio") && t.value("selected").toBool())
                    return t.value("lang").toString();
            }
            return QString();
        };
        const auto video = [](const QString &name) {
            return QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/") + name).toString();
        };
        player->setSource(video(QStringLiteral("a.mp4")));
        QTRY_COMPARE_WITH_TIMEOUT(selectedAudio(), QStringLiteral("jpn"), 5000);
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 5000);

        player->setOptions({{"aid", "no"}});
        player->setSource(video(QStringLiteral("b.mp4")));
        QTRY_VERIFY_WITH_TIMEOUT(player->loaded() && player->position() > 0.3, 5000);
        QTRY_COMPARE_WITH_TIMEOUT(selectedAudio(), QString(), 5000);

        player->setOptions({});
        player->setAudio({QVariantMap{{"url", QUrl::fromLocalFile(wave.fileName()).toString()}, {"lang", "eng"}}});
        player->setSource(video(QStringLiteral("a.mp4")));
        QTRY_COMPARE_WITH_TIMEOUT(selectedAudio(), QStringLiteral("eng"), 5000);
        player->setTrack(QStringLiteral("audio"), 0);
        QTRY_COMPARE_WITH_TIMEOUT(selectedAudio(), QString(), 5000);
    }

    void tvPictureRecovery() {
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!MpvPlayer::supported() || !QTest::qWaitForWindowExposed(&window)
            || !drawsHere(window))
            QSKIP("no scene to draw in here");
        const auto old = qgetenv("SCANCORE_TV");
        qputenv("SCANCORE_TV", "1");
        const auto restore = qScopeGuard([old] {
            if (old.isNull())
                qunsetenv("SCANCORE_TV");
            else
                qputenv("SCANCORE_TV", old);
        });
        QTemporaryDir media;
        QFile wave(media.filePath("audio.wav"));
        QVERIFY(wave.open(QIODevice::WriteOnly));
        QDataStream out(&wave);
        out.setByteOrder(QDataStream::LittleEndian);
        constexpr quint32 bytes = 8000 * 2 * 10;
        out.writeRawData("RIFF", 4);
        out << quint32(36 + bytes);
        out.writeRawData("WAVEfmt ", 8);
        out << quint32(16) << quint16(1) << quint16(1) << quint32(8000) << quint32(16000) << quint16(2) << quint16(16);
        out.writeRawData("data", 4);
        out << bytes;
        wave.write(QByteArray(bytes, 0));
        wave.close();
        const auto marker = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + "/tv-video-starting";
        const bool interrupted = qEnvironmentVariableIsSet("SCANCORE_TEST_TV_INTERRUPTED");
        if (interrupted) {
            QDir().mkpath(QFileInfo(marker).absolutePath());
            QFile pending(marker);
            QVERIFY(pending.open(QIODevice::WriteOnly));
        } else {
            QFile::remove(marker);
        }
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        int loaded = 0;
        connect(player, &MpvPlayer::loadedChanged, this, [&] { if (player->loaded()) ++loaded; });
        QSignalSpy finished(player, &MpvPlayer::finished);
        player->setSource(QUrl::fromLocalFile(wave.fileName()).toString());
        QVERIFY(QFile::exists(marker));
        player->setSpeed(2);
        QTRY_VERIFY_WITH_TIMEOUT(!player->error().isEmpty(), 18000);
        QCOMPARE(loaded, interrupted ? 1 : 2);
        QCOMPARE(finished.size(), 0);
        QCOMPARE(player->position(), 0.0);
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString());
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 5000);
        QVERIFY(player->error().isEmpty());
        player->stop();
        QVERIFY(!QFile::exists(marker));
    }

    void nextEpisodeKeepsDrawing() {
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");

        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        player->setVolume(0);

        // Frames the scene's thread finished, and the longest the
        // interface's thread went without coming back to its event loop.
        std::atomic<int> frames{0};
        connect(&window, &QQuickWindow::afterRendering, &window, [&frames] { ++frames; }, Qt::DirectConnection);
        QElapsedTimer sinceTick;
        sinceTick.start();
        qint64 longestGap = 0;
        QTimer tick;
        tick.setInterval(5);
        connect(&tick, &QTimer::timeout, this, [&] {
            longestGap = std::max(longestGap, sinceTick.restart());
        });
        tick.start();

        const QString videos[] = {QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString(),
                                  QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/b.mp4")).toString()};
        const QString fits[] = {QStringLiteral("fit"), QStringLiteral("stretch"), QStringLiteral("crop")};
        auto *random = QRandomGenerator::global();
        for (int episode = 0; episode < 12; ++episode) {
            player->setSource(videos[episode % 2]);
            if (episode % 3 == 2) {
                // Next again before this one has loaded.
                QTest::qWait(int(random->bounded(10, 80)));
                player->setSource(videos[(episode + 1) % 2]);
            }
            if (episode % 4 == 1)
                player->setLook({{QStringLiteral("fit"), fits[episode % 3]}});
            QTRY_VERIFY2_WITH_TIMEOUT(player->loaded() && player->position() > 0.3, qPrintable(QStringLiteral("episode %1 did not play: %2").arg(episode).arg(player->error())), 10000);
            // Drawn after it started, too.
            const int before = frames;
            QTRY_VERIFY_WITH_TIMEOUT(frames > before + 3, 5000);
            QTest::qWait(int(random->bounded(0, 400)));
        }
        player->setSource({});
        QTest::qWait(200);
        tick.stop();
        // A slow frame now and then is fine; waiting on mpv is not.
        QVERIFY2(longestGap < 1500, qPrintable(QStringLiteral("the interface waited %1 ms").arg(longestGap)));
        delete player;
        // The renderer goes on the scene's thread; the window must still draw.
        const int before = frames;
        window.update();
        QTRY_VERIFY_WITH_TIMEOUT(frames > before, 5000);
    }
};

int main(int argc, char **argv) {
    if (!qEnvironmentVariableIsSet("SCANCORE_MPV_OPTIONS"))
        qputenv("SCANCORE_MPV_OPTIONS", "ao=null");
    QQuickWindow::setGraphicsApi(withoutOpenGL() ? QSGRendererInterface::Direct3D11 : QSGRendererInterface::OpenGL);
    MpvPlayer::setSceneOpenGL(!withoutOpenGL());
    QGuiApplication app(argc, argv);
    QStandardPaths::setTestModeEnabled(true);
    PlayerTests tests;
    return QTest::qExec(&tests, argc, argv);
}

#include "tst_player.moc"
