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
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QStandardPaths>
#include <QScopeGuard>
#include <QTimer>
#include <QtTest>

#include <atomic>

#ifdef SCANCORE_QUICK_PRIVATE
#include <qpa/qwindowsysteminterface.h>
#endif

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

    // A device short of memory throws the scene away while the window is
    // hidden, and mpv's part of it: the picture comes back with the window
    // (the sound went on under a black screen; a video without sound was
    // given up).
    void pictureComesBackWithTheWindow_data() {
        QTest::addColumn<bool>("sound");
        QTest::addColumn<bool>("paused");
        for (const bool sound : {false, true})
            for (const bool paused : {true, false})
                QTest::addRow("%s, %s", sound ? "with sound" : "silent", paused ? "paused" : "playing") << sound << paused;
    }
    void pictureComesBackWithTheWindow() {
        QFETCH(bool, sound);
        QFETCH(bool, paused);
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        QQuickWindow window;
        window.setPersistentSceneGraph(false);
        window.setPersistentGraphics(false);
        window.setColor(QColor(0x12, 0x34, 0x56));
        window.resize(320, 180);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        QTemporaryDir media;
        QFile wave(media.filePath("tone.wav"));
        QVERIFY(wave.open(QIODevice::WriteOnly));
        QDataStream out(&wave);
        out.setByteOrder(QDataStream::LittleEndian);
        constexpr quint32 bytes = 8000 * 2 * 20;
        out.writeRawData("RIFF", 4);
        out << quint32(36 + bytes);
        out.writeRawData("WAVEfmt ", 8);
        out << quint32(16) << quint16(1) << quint16(1) << quint32(8000) << quint32(16000) << quint16(2) << quint16(16);
        out.writeRawData("data", 4);
        out << bytes;
        wave.write(QByteArray(bytes, 0));
        wave.close();
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        // (Slow, so its few seconds last.)
        player->setSpeed(0.25);
        if (sound)
            player->setAudio({QVariantMap{{"url", QUrl::fromLocalFile(wave.fileName()).toString()}, {"lang", "eng"}}});
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString());
        const auto heard = [player] {
            for (const auto &item : player->tracks())
                if (const auto track = item.toMap(); track.value("type") == QLatin1String("audio") && track.value("selected").toBool())
                    return true;
            return false;
        };
        QTRY_VERIFY2_WITH_TIMEOUT(player->position() > 0.3 && heard() == sound, qPrintable(player->error()), 10000);
        const auto blue = [&window] {
            const auto shot = window.grabWindow().convertToFormat(QImage::Format_RGB32);
            if (shot.isNull())
                return false;
            const QColor bar(shot.pixel(shot.width() * 7 / 16, shot.height() / 4));
            return bar.blue() > 200 && bar.red() < 60 && bar.green() < 60;
        };
        QTRY_VERIFY_WITH_TIMEOUT(blue(), 5000);
        player->setPaused(paused);
        QTRY_COMPARE(player->paused(), paused);
        const double before = player->position();
        QSignalSpy finished(player, &MpvPlayer::finished);
        QSignalSpy lost(&window, &QQuickWindow::sceneGraphInvalidated);
        window.hide();
        QTRY_COMPARE_WITH_TIMEOUT(lost.size(), 1, 5000);
        QTest::qWait(300);
        window.show();
        QVERIFY(QTest::qWaitForWindowExposed(&window));
        QTRY_VERIFY_WITH_TIMEOUT(blue(), 5000);
        QVERIFY2(player->error().isEmpty(), qPrintable(player->error()));
        QCOMPARE(finished.size(), 0);
        QCOMPARE(player->paused(), paused);
        QTRY_VERIFY2_WITH_TIMEOUT(player->position() >= before - 0.2, qPrintable(QString::number(player->position())), 3000);
        QVERIFY(player->position() < before + 1.5);
        delete player;
    }

    // SCANCORE left on a phone or TV: the video waits, also one that had
    // not started yet, which then starts once SCANCORE is back.
    void nothingPlaysWhileAway() {
#ifndef SCANCORE_QUICK_PRIVATE
        QSKIP("built without Qt's private headers");
#else
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!MpvPlayer::supported() || !QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        qputenv("SCANCORE_LEAVES", "1");
        const auto state = [](Qt::ApplicationState to) {
            QWindowSystemInterface::handleApplicationStateChanged(to, true);
            QWindowSystemInterface::sendWindowSystemEvents(QEventLoop::AllEvents);
        };
        const auto restore = qScopeGuard([state] {
            qunsetenv("SCANCORE_LEAVES");
            state(Qt::ApplicationActive);
        });
        state(Qt::ApplicationActive);
        const auto a = QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString();
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        player->setSource(a);
        QTRY_VERIFY2_WITH_TIMEOUT(player->position() > 0.3, qPrintable(player->error()), 10000);
        // Left while it plays: it waits, whatever asks for more, and also
        // after coming back.
        state(Qt::ApplicationSuspended);
        QTRY_VERIFY(player->paused());
        player->setPaused(false);
        player->togglePause();
        QTest::qWait(300);
        QVERIFY(player->paused());
        state(Qt::ApplicationActive);
        QTest::qWait(300);
        QVERIFY(player->paused());
        player->setPaused(false);
        QTRY_VERIFY(!player->paused());
        // Left before the next one is there: it begins once SCANCORE is back.
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/b.mp4")).toString());
        QTRY_VERIFY(!player->loaded());
        state(Qt::ApplicationSuspended);
        QTRY_VERIFY_WITH_TIMEOUT(player->loaded(), 10000);
        QTest::qWait(500);
        QVERIFY(player->position() < 0.3);
        state(Qt::ApplicationActive);
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 5000);
        // The player opened by a page that was left meanwhile.
        delete player;
        state(Qt::ApplicationSuspended);
        player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        player->setSource(a);
        QTRY_VERIFY_WITH_TIMEOUT(player->loaded(), 10000);
        QTest::qWait(500);
        QVERIFY(player->position() < 0.3);
        state(Qt::ApplicationActive);
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 5000);
        delete player;
#endif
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

    // Subtitles in another language: read ahead, translated, on time after a
    // seek too, drawn in the viewer's colour, and as they are once there is
    // nobody to translate them.
    void subtitlesTranslated() {
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        QQuickWindow window;
        window.resize(480, 270);
        window.show();
        if (!QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        QTemporaryDir media;
        QVERIFY(media.isValid());
        QFile wave(media.filePath("quiet.wav"));
        QVERIFY(wave.open(QIODevice::WriteOnly));
        QDataStream out(&wave);
        out.setByteOrder(QDataStream::LittleEndian);
        constexpr quint32 rate = 8000, bytes = 2 * 60 * rate;
        out.writeRawData("RIFF", 4);
        out << quint32(36 + bytes);
        out.writeRawData("WAVEfmt ", 8);
        out << quint32(16) << quint16(1) << quint16(1) << rate << quint32(2 * rate) << quint16(2) << quint16(16);
        out.writeRawData("data", 4);
        out << bytes;
        wave.write(QByteArray(bytes, 0));
        wave.close();
        const auto file = [&](const QString &name, const QByteArray &text) {
            QFile f(media.filePath(name));
            return f.open(QIODevice::WriteOnly) && f.write(text) == text.size() ? QUrl::fromLocalFile(f.fileName()).toString() : QString();
        };
        const auto lines = file("lines.srt", "1\n00:00:01,000 --> 00:00:04,000\nGood morning.\n\n2\n00:00:05,000 --> 00:00:07,000\nWhere to?\n\n"
                                             "3\n00:00:40,000 --> 00:00:50,000\nIt is (raining)\nagain.\n\n");
        const auto still = file("still.srt", "1\n00:00:00,000 --> 00:00:03,000\nHHHHHH\n");
        QStringList asked, languages;
        bool broken = false;
        const auto before = MpvPlayer::interpreter;
        const auto undo = qScopeGuard([&] { MpvPlayer::interpreter = before; });
        MpvPlayer::interpreter = {[](const QString &language) { return language != QLatin1String("ta"); },
                                  [&](const QStringList &some, const QString &language) {
                                      asked += some;
                                      languages.append(language);
                                      return Task::run([some, no = broken]() -> QVariant {
                                          if (no)
                                              throw Error(QStringLiteral("No key."));
                                          QStringList said;
                                          for (const auto &line : some)
                                              said.append(line.toUpper());
                                          return said;
                                      });
                                  }};
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(480, 270));
        player->setMuted(true);
        player->setTranslateSubtitles(true);
        player->setSubtitles({QVariantMap{{"url", lines}, {"lang", "English [CC]"}}});
        player->setSource(QUrl::fromLocalFile(wave.fileName()).toString());
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QStringLiteral("GOOD MORNING."), 8000);
        QCOMPARE(languages.first(), QStringLiteral("en"));
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QStringLiteral("WHERE TO?"), 8000);
        player->seek(41);
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QStringLiteral("IT IS (RAINING)\nAGAIN."), 5000);
        // Shifted, the same lines a little later; nothing is asked twice.
        const auto many = asked.size();
        player->setPaused(true);
        player->adjustSubtitleDelay(5000);
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QString(), 3000);
        player->adjustSubtitleDelay(0);
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QStringLiteral("IT IS (RAINING)\nAGAIN."), 3000);
        QCOMPARE(asked.size(), many);
        player->setTranslateSubtitles(false);
        QCOMPARE(player->lineShown(), QString());

        // On the picture.
        const auto ink = [&window] {
            const auto shot = window.grabWindow().convertToFormat(QImage::Format_RGB32);
            int count = 0;
            for (int y = shot.height() * 3 / 4; y < shot.height(); ++y)
                for (int x = 0; x < shot.width(); ++x) {
                    const QColor c(shot.pixel(x, y));
                    count += c.red() > 235 && c.green() > 100 && c.green() < 160 && c.blue() < 40;
                }
            return count;
        };
        player->setTranslateSubtitles(true);
        player->setLook({{"subtitleColor", "#ff8000"}, {"boost", 2.0}, {"smooth", true}});
        player->setSubtitles({QVariantMap{{"url", still}, {"lang", "en"}}});
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/a.mp4")).toString());
        player->setPaused(false);
        QTRY_COMPARE_WITH_TIMEOUT(player->lineShown(), QStringLiteral("HHHHHH"), 8000);
        player->setPaused(true);
        QTRY_VERIFY_WITH_TIMEOUT(ink() > 60, 5000);

        // In the viewer's language already: mpv's own.
        player->setSubtitles({QVariantMap{{"url", still}, {"lang", "Tamil"}}});
        asked.clear();
        player->setSource(QUrl::fromLocalFile(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/video/b.mp4")).toString());
        QTRY_VERIFY_WITH_TIMEOUT(player->position() > 0.3, 8000);
        QCOMPARE(player->lineShown(), QString());
        QVERIFY(asked.isEmpty());

        // Nobody can: it says why, and they show as they are.
        broken = true;
        player->setSubtitles({QVariantMap{{"url", lines}, {"lang", "en"}}});
        player->setSource(QUrl::fromLocalFile(wave.fileName()).toString());
        QTRY_COMPARE_WITH_TIMEOUT(player->translateProblem(), QStringLiteral("No key."), 8000);
        QCOMPARE(player->lineShown(), QString());
    }

    // A TV starts with frames straight into the scene, a phone copies them;
    // after a start that ended without a picture, one step further.
    void firstDecoder() {
        using D = MpvPlayer::Decoding;
        const QByteArray direct = "mediacodec,mediacodec-copy.", copy = "mediacodec-copy.", old = ".";
        const auto first = [](const char *choice, bool tv, const QByteArray &interrupted = {}) { return MpvPlayer::firstDecoding(QLatin1String(choice), tv, interrupted); };
        QCOMPARE(first("", false), D::Copy);
        QCOMPARE(first("auto", false), D::Copy);
        QCOMPARE(first("direct", false), D::Direct);
        QCOMPARE(first("off", false), D::Software);
        QCOMPARE(first("", true), D::Direct);
        QCOMPARE(first("auto", true), D::Direct);
        QCOMPARE(first("copy", true), D::Copy);
        QCOMPARE(first("off", true), D::Software);
        QCOMPARE(first("auto", true, direct), D::Copy);
        QCOMPARE(first("auto", true, copy), D::Software);
        QCOMPARE(first("copy", true, direct), D::Copy);
        QCOMPARE(first("off", true, direct), D::Software);
        // (Left by a version that did not say how.)
        QCOMPARE(first("auto", true, old), D::Software);
        QCOMPARE(first("auto", false, copy), D::Copy);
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

    // Why a video was given up, and whose fault that is.
    void whoseFault() {
        const auto of = [](int error, int status, const QString &video = {}, bool local = false) { return MpvPlayer::reasonOf(error, status, video, local); };
        if (!MpvPlayer::supported())
            QSKIP("built without libmpv");
        constexpr int loading = -13, sound = -14, picture = -15, nothing = -16, format = -17;
        QCOMPARE(of(loading, 0).second, QStringLiteral("source"));
        QVERIFY(of(loading, 403).first.contains("403"));
        QCOMPARE(of(loading, 502).first, of(loading, 0).first);
        QVERIFY(of(format, 404).first.contains("404"));
        QCOMPARE(of(format, 0).second, QStringLiteral("source"));
        QCOMPARE(of(picture, 0).second, QStringLiteral("device"));
        QCOMPARE(of(sound, 0).second, QStringLiteral("device"));
        QCOMPARE(of(nothing, 0, "HEVC 2160p").second, QStringLiteral("device"));
        QVERIFY(of(nothing, 0, "HEVC 2160p").first.contains("HEVC 2160p"));
        QVERIFY(of(nothing, 0).second != QStringLiteral("device"));
        QVERIFY(of(loading, 0, {}, true).second.isEmpty());
    }

    // One that refuses the video from the start is quoted.
    void serverRefuses() {
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!MpvPlayer::supported() || !QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [socket] {
                socket->readAll();
                socket->write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                socket->disconnectFromHost();
            });
        });
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setSource(QStringLiteral("http://127.0.0.1:%1/a.mp4").arg(server.serverPort()));
        QTRY_VERIFY_WITH_TIMEOUT(!player->error().isEmpty(), 15000);
        QVERIFY2(player->error().contains("403"), qPrintable(player->error()));
        QCOMPARE(player->fault(), "source");
    }

    // A server that goes away, or stops sending, in the middle of a video:
    // it is asked again and the video goes on from there. One that is gone
    // for good is an error, never the end of the episode.
    void serverLost_data() {
        QTest::addColumn<QString>("how");
        for (const char *how : {"hangs up", "stops sending", "is gone", "is refused"})
            QTest::newRow(how) << QString::fromLatin1(how);
    }
    void serverLost() {
        QFETCH(QString, how);
        QQuickWindow window;
        window.resize(320, 180);
        window.show();
        if (!MpvPlayer::supported() || !QTest::qWaitForWindowExposed(&window) || !drawsHere(window))
            QSKIP("no scene to draw in here");
        // Two minutes of silence, of which the first answers bring 36 s.
        constexpr quint32 bytes = 8000 * 2 * 120;
        QByteArray wave;
        {
            QDataStream out(&wave, QIODevice::WriteOnly);
            out.setByteOrder(QDataStream::LittleEndian);
            out.writeRawData("RIFF", 4);
            out << quint32(36 + bytes);
            out.writeRawData("WAVEfmt ", 8);
            out << quint32(16) << quint16(1) << quint16(1) << quint32(8000) << quint32(16000) << quint16(2) << quint16(16);
            out.writeRawData("data", 4);
            out << bytes;
        }
        wave += QByteArray(bytes, 0);
        const qsizetype cut = 44 + 16000 * 36;
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        bool lost = false; // the video was cut once
        int after = 0;     // requests since
        connect(&server, &QTcpServer::newConnection, &server, [&] {
            auto *socket = server.nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [&, socket] {
                const auto request = socket->readAll();
                qsizetype from = 0;
                if (const auto at = request.toLower().indexOf("range: bytes="); at >= 0)
                    from = request.mid(at + 13, request.indexOf('-', at + 13) - at - 13).toLongLong();
                if (lost)
                    ++after;
                if (lost && how == "is gone")
                    return socket->abort();
                if (lost && how == "is refused") {
                    socket->write("HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                    return socket->disconnectFromHost();
                }
                socket->write("HTTP/1.1 206 Partial Content\r\nContent-Type: audio/wav\r\nAccept-Ranges: bytes\r\nContent-Length: " +
                              QByteArray::number(wave.size() - from) + "\r\nContent-Range: bytes " + QByteArray::number(from) + "-" +
                              QByteArray::number(wave.size() - 1) + "/" + QByteArray::number(wave.size()) + "\r\nConnection: close\r\n\r\n");
                const bool whole = lost || from >= cut;
                socket->write(wave.mid(from, whole ? -1 : cut - from));
                if (whole)
                    return socket->disconnectFromHost();
                // (The file's start is read before the place it resumes at.)
                if (from > 1000)
                    lost = true;
                if (how != "stops sending")
                    socket->disconnectFromHost();
            });
        });
        const int patience = std::exchange(MpvPlayer::lostAfter, 3);
        const auto restore = qScopeGuard([patience] { MpvPlayer::lostAfter = patience; });
        auto *player = new MpvPlayer(window.contentItem());
        player->setSize(QSizeF(320, 180));
        player->setMuted(true);
        player->setStartAt(33);
        player->setSpeed(2);
        QSignalSpy finished(player, &MpvPlayer::finished);
        QStringList waited;
        connect(player, &MpvPlayer::waitingChanged, this, [&] { waited.append(player->waiting()); });
        player->setSource(QStringLiteral("http://127.0.0.1:%1/a.wav").arg(server.serverPort()));
        QTRY_VERIFY2_WITH_TIMEOUT(player->position() > 33.2, qPrintable(player->error()), 15000);
        QVERIFY(waited.contains("connecting"));
        const bool back = how == "hangs up" || how == "stops sending";
        if (back) {
            QTRY_VERIFY2_WITH_TIMEOUT(player->position() > 38, qPrintable(player->error() + waited.join(' ') + QString::number(player->position())), 25000);
            QVERIFY(player->position() < 60);
            QVERIFY(player->error().isEmpty());
        } else {
            QTRY_VERIFY2_WITH_TIMEOUT(!player->error().isEmpty(), qPrintable(waited.join(' ') + QString::number(player->position())), 40000);
            QCOMPARE(player->fault(), QStringLiteral("source"));
            QCOMPARE(player->error().contains("403"), how == "is refused");
        }
        qInfo() << how << waited << after << player->position() << player->error();
        QCOMPARE(finished.size(), 0);
        delete player;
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
