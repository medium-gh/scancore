// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
// Roku cast helpers: SSDP, ECP device-info / media-player XML, Play on Roku
// URLs, and HLS playlist offsets (Play on Roku cannot seek).
#include "app/CastRoku.h"
#include "app/CastProxy.h"

#include <QHostAddress>
#include <QTest>
#include <QUrlQuery>

using namespace sc;

class CastTests : public QObject {
    Q_OBJECT

private slots:
    void parsesRokuSsdp() {
        const auto hit = roku::parseSsdp("HTTP/1.1 200 OK\r\n"
                                         "Cache-Control: max-age=3600\r\n"
                                         "ST: roku:ecp\r\n"
                                         "Location: http://192.168.1.20:8060/\r\n"
                                         "USN: uuid:roku:ecp:P0A070000007\r\n\r\n");
        QVERIFY(roku::isRokuHit(hit));
        QCOMPARE(hit.location, QUrl(QStringLiteral("http://192.168.1.20:8060/")));
        QCOMPARE(hit.st, QStringLiteral("roku:ecp"));
        QVERIFY(!roku::isRokuHit(roku::parseSsdp("HTTP/1.1 200 OK\r\nST: upnp:rootdevice\r\n"
                                                 "Location: http://192.168.1.5:1400/desc.xml\r\n\r\n")));
    }

    void parsesDeviceInfo() {
        const auto info = roku::parseDeviceInfo(R"(<?xml version="1.0"?>
            <device-info>
              <serial-number>YG0002400133</serial-number>
              <vendor-name>Roku</vendor-name>
              <model-name>Roku TV</model-name>
              <friendly-device-name>Living Room</friendly-device-name>
              <user-device-name>Den Roku</user-device-name>
            </device-info>)");
        QCOMPARE(info.value("name").toString(), QStringLiteral("Den Roku"));
        QCOMPARE(info.value("serial").toString(), QStringLiteral("YG0002400133"));
        QVERIFY(roku::parseDeviceInfo("<root/>").isEmpty());
    }

    void parsesMediaPlayer() {
        const auto player = roku::parseMediaPlayer(R"(
            <player error="false" state="play">
              <position>6916 ms</position>
              <duration>887999 ms</duration>
              <is_live>false</is_live>
            </player>)");
        QCOMPARE(player.value("state").toString(), QStringLiteral("play"));
        QCOMPARE(player.value("error").toBool(), false);
        QVERIFY(qAbs(player.value("position").toDouble() - 6.916) < 0.001);
        QVERIFY(qAbs(player.value("duration").toDouble() - 887.999) < 0.001);
        QVERIFY(roku::parseMediaPlayer("<html/>").isEmpty());
    }

    void buildsPlayOnRokuUrl() {
        QCOMPARE(roku::videoFormat(true, QUrl(QStringLiteral("http://x/a.m3u8"))), QStringLiteral("hls"));
        QCOMPARE(roku::videoFormat(false, QUrl(QStringLiteral("http://x/a.mp4"))), QStringLiteral("mp4"));
        const auto url = roku::playOnRokuUrl(QHostAddress(QStringLiteral("192.168.1.20")), 8060,
                                             QStringLiteral("http://192.168.1.9:8765/r/tok/index.m3u8"),
                                             QStringLiteral("Episode 1"), QStringLiteral("hls"));
        QCOMPARE(url.host(), QStringLiteral("192.168.1.20"));
        QCOMPARE(url.port(), 8060);
        QCOMPARE(url.path(), QStringLiteral("/launch/15985"));
        const QUrlQuery query(url);
        QCOMPARE(query.queryItemValue(QStringLiteral("t")), QStringLiteral("v"));
        QCOMPARE(query.queryItemValue(QStringLiteral("videoFormat")), QStringLiteral("hls"));
        QVERIFY(query.queryItemValue(QStringLiteral("u")).contains(QLatin1String("index.m3u8")));
        const auto playOnRokuWire = url.toString(QUrl::FullyEncoded).section(QLatin1Char('?'), 1);
        QVERIFY(playOnRokuWire.contains(QLatin1String("k=%28null%29")));
        QVERIFY(playOnRokuWire.contains(QLatin1String("u=http%3A%2F%2F")));
    }

    void trimsHlsPlaylistToStart() {
        const QByteArray media = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4.0,\nseg0.ts\n#EXTINF:4.0,\nseg1.ts\n"
                                 "#EXTINF:4.0,\nseg2.ts\n#EXTINF:4.0,\nseg3.ts\n#EXT-X-ENDLIST\n";
        const auto trimmed = roku::playlistFrom(media, 9);
        QVERIFY(trimmed.contains("seg2.ts"));
        QVERIFY(trimmed.contains("#EXT-X-MEDIA-SEQUENCE:2"));
        QByteArray numbered = media;
        numbered.replace("#EXTM3U", "#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:122");
        QVERIFY(roku::playlistFrom(numbered, 9).contains("#EXT-X-MEDIA-SEQUENCE:124"));
        QCOMPARE(roku::playlistFrom(media, 90), media);
        const auto live = media.left(media.indexOf("#EXT-X-ENDLIST"));
        QCOMPARE(roku::playlistFrom(live, 9), live);
        QVERIFY(trimmed.contains("seg3.ts"));
        QVERIFY(!trimmed.contains("seg0.ts"));
        QVERIFY(!trimmed.contains("seg1.ts"));
        QCOMPARE(roku::playlistFrom(media, 0), media);
        const QByteArray master = "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nmedia.m3u8\n";
        QCOMPARE(roku::playlistFrom(master, 30), master);
    }

    void detectsHlsWithoutExtension() {
        QVERIFY(roku::looksLikeHls(QUrl(QStringLiteral("https://cdn.test/play/abc123"))));
        QVERIFY(roku::looksLikeHls(QUrl(QStringLiteral("https://cdn.test/master.m3u8"))));
        QVERIFY(!roku::looksLikeHls(QUrl(QStringLiteral("https://cdn.test/episode.mp4"))));
        QCOMPARE(roku::videoFormat(false, QUrl(QStringLiteral("https://cdn.test/play/abc123"))), QStringLiteral("hls"));
        const auto input = roku::playOnRokuUrl(QHostAddress(QStringLiteral("192.168.1.20")), 8060,
                                               QStringLiteral("http://192.168.1.9:9/r/t/index.m3u8"), QStringLiteral("Ep"),
                                               QStringLiteral("hls"), false);
        QCOMPARE(input.path(), QStringLiteral("/input/15985"));
    }

    void mediaAssistantUsesLaunchAndBareInput() {
        const QHostAddress host(QStringLiteral("192.168.1.20"));
        const auto launch = roku::playOnRokuUrl(host, 8060, QStringLiteral("http://192.168.1.9:9/v.m3u8"), QStringLiteral("Episode 1"),
                                                QStringLiteral("hls"), true, roku::kMediaAssistantId,
                                                QStringLiteral("http://192.168.1.9:9/subs.srt"));
        QCOMPARE(launch.path(), QStringLiteral("/launch/782875"));
        QVERIFY(!launch.path().contains(QLatin1String("/input/")));
        const QUrlQuery launchQuery(launch);
        QCOMPARE(launchQuery.queryItemValue(QStringLiteral("t"), QUrl::FullyDecoded), QStringLiteral("v"));
        QCOMPARE(launchQuery.queryItemValue(QStringLiteral("videoFormat"), QUrl::FullyDecoded), QStringLiteral("hls"));
        QCOMPARE(launchQuery.queryItemValue(QStringLiteral("videoName"), QUrl::FullyDecoded), QStringLiteral("Episode 1"));
        QCOMPARE(launchQuery.queryItemValue(QStringLiteral("videoSubs"), QUrl::FullyDecoded), QStringLiteral("http://192.168.1.9:9/subs.srt"));
        const auto launchWire = launch.toString(QUrl::FullyEncoded);
        const auto launchQueryWire = launchWire.section(QLatin1Char('?'), 1);
        QVERIFY(launchWire.contains(QLatin1String("u=http%3A%2F%2F")));
        QVERIFY(!launchQueryWire.contains(QLatin1String("://")));
        QVERIFY(!launchQueryWire.contains(QLatin1String("k=")));
        QVERIFY(launchQueryWire.contains(QLatin1String("videoSubs=http%3A%2F%2F")));

        const auto input = roku::playOnRokuUrl(host, 8060, QStringLiteral("http://192.168.1.9:9/v.m3u8"), QStringLiteral("Episode 1"),
                                               QStringLiteral("hls"), false, roku::kMediaAssistantId);
        QCOMPARE(input.path(), QStringLiteral("/input"));
        QVERIFY(input.path() != QLatin1String("/input/782875"));
        QVERIFY(!input.toString().contains(QLatin1String("/input/782875")));

        const auto named = roku::playOnRokuUrl(host, 8060, QStringLiteral("http://192.168.1.9:9/v.mp4"), QStringLiteral("Ep"),
                                               QStringLiteral("mp4"), false, QStringLiteral("999001"));
        QCOMPARE(named.path(), QStringLiteral("/input"));

        const auto legacy = roku::playOnRokuUrl(host, 8060, QStringLiteral("http://192.168.1.9:9/v.mp4"), QStringLiteral("Ep"),
                                                QStringLiteral("mp4"), false, roku::kPlayOnRokuId);
        QCOMPARE(legacy.path(), QStringLiteral("/input/15985"));

        QCOMPARE(roku::parseActiveAppId(R"(<active-app><app id="782875">Media Assistant</app></active-app>)"),
                 QStringLiteral("782875"));
        QVERIFY(roku::subtitleUrlForRoku(QStringLiteral("http://192.168.1.9:9/en.srt")));
        QVERIFY(roku::subtitleUrlForRoku(QStringLiteral("http://192.168.1.9:9/en.ttml")));
        QVERIFY(roku::subtitleUrlForRoku(QStringLiteral("http://192.168.1.9:9/en.dfxp")));
        QVERIFY(roku::subtitleUrlForRoku(QStringLiteral("http://192.168.1.9:9/en.vtt")));
    }

    void picksLanAddressNotCellularNames() {
        QVERIFY(roku::lanInterfaceName(QStringLiteral("wlan0")));
        QVERIFY(roku::lanInterfaceName(QStringLiteral("eth0")));
        QVERIFY(!roku::lanInterfaceName(QStringLiteral("rmnet_data0")));
        QVERIFY(!roku::lanInterfaceName(QStringLiteral("tun0")));
        const auto lan = roku::lanAddressFor(QHostAddress(QStringLiteral("1.1.1.1")));
        QVERIFY(lan.isNull() || (lan.protocol() == QAbstractSocket::IPv4Protocol && !lan.isLoopback()));
        QCOMPARE(CastProxy::reachableAddress(QHostAddress::LocalHost), QHostAddress(QHostAddress::LocalHost));
    }

    void describesPlayFailures() {
        QVERIFY(roku::playFailedMessage(403).contains(QLatin1String("Enabled")));
        QVERIFY(roku::playFailedMessage(404).contains(QLatin1String("Media Assistant")));
        QVERIFY(roku::playFailedMessage(404).contains(QLatin1String("404")));
        QVERIFY(roku::playFailedMessage(500).contains(QLatin1String("500")));
    }

    void sharesHlsWithPlaylistSuffix() {
        CastProxy proxy;
        const QUrl shared(proxy.share(QUrl(QStringLiteral("https://cdn.test/play/abc123")), {}, QHostAddress::LocalHost, 0, true));
        QVERIFY(shared.isValid());
        QVERIFY(shared.path().endsWith(QLatin1String(".m3u8")));
        QVERIFY(!shared.host().isEmpty());
        QVERIFY(shared.host() != QLatin1String("0.0.0.0"));
    }

    void picksPlayReceiverFromApps() {
        const auto apps = roku::parseApps(R"(<apps>
            <app id="12">Netflix</app>
            <app version="1.0" type="appl" id="782875">Media Assistant</app>
        </apps>)");
        QCOMPARE(roku::pickReceiver(apps), QStringLiteral("782875"));
        const auto named = roku::parseApps(R"(<apps><app id="999001">Media Assistant Beta</app></apps>)");
        QVERIFY(roku::pickReceiver(named).isEmpty());
        QVERIFY(roku::pickReceiver({{QStringLiteral("dev"), QStringLiteral("Other app")}}).isEmpty());
        QCOMPARE(roku::pickReceiver({{QStringLiteral("15985"), QStringLiteral("Play on Roku")},
                                     {QStringLiteral("782875"), QStringLiteral("Media Assistant")}}),
                 QStringLiteral("15985"));
        QVERIFY(roku::pickReceiver({{QStringLiteral("12"), QStringLiteral("Netflix")}}).isEmpty());
        QVERIFY(roku::ecpSuccess(200));
        QVERIFY(roku::ecpSuccess(204));
        QVERIFY(!roku::ecpSuccess(404));
        QVERIFY(!roku::ecpSuccess(403));
        const auto media = roku::playOnRokuUrl(QHostAddress(QStringLiteral("192.168.1.20")), 8060,
                                               QStringLiteral("http://192.168.1.9:9/v.m3u8?token=a&b=c"), QStringLiteral("Ep"),
                                               QStringLiteral("hls"), true, roku::kMediaAssistantId);
        QCOMPARE(media.path(), QStringLiteral("/launch/782875"));
        const auto mediaWire = media.toString(QUrl::FullyEncoded);
        const auto mediaQueryWire = mediaWire.section(QLatin1Char('?'), 1);
        QVERIFY(mediaWire.contains(QLatin1String("u=http%3A%2F%2F")));
        QVERIFY(!mediaQueryWire.contains(QLatin1String("://")));
        QVERIFY(!mediaQueryWire.contains(QLatin1String("k=")));
        QVERIFY(mediaQueryWire.contains(QLatin1String("token%3Da%26b%3Dc")));
    }
};

QTEST_GUILESS_MAIN(CastTests)
#include "tst_cast.moc"
