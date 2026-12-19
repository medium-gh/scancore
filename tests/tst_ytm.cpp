#include "app/YtMusic.h"
#include "core/Http.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QtTest>

using namespace sc;

namespace {

QJsonObject parse(const char *json) {
    return QJsonDocument::fromJson(json).object();
}

Response answer(const QJsonObject &o) {
    Response r;
    r.status = 200;
    r.body = QJsonDocument(o).toJson(QJsonDocument::Compact);
    return r;
}

} // namespace

#ifndef Q_MOC_RUN
#include "ytm_fixtures.h"
#endif

// YouTube Music: what its answers become, and which stream plays.
class YtmTest : public QObject {
    Q_OBJECT

private slots:
    void cleanup() { Http::setTestHandler({}); }

    void songRows() {
        // A search row: "Song • Artist & Artist • Album • 3:24".
        const auto row = parse(kFixture0);
        const auto song = ytm::itemOf(row);
        QCOMPARE(song.value("kind").toString(), QStringLiteral("song"));
        QCOMPARE(song.value("id").toString(), QStringLiteral(":ytm|7wtfhZwyrcc"));
        QCOMPARE(song.value("artists").toStringList(), (QStringList{QStringLiteral("Imagine Dragons"), QStringLiteral("Lil Wayne")}));
        QCOMPARE(song.value("artistLinks").toList().first().toMap().value("id").toString(), QStringLiteral("UC0aXrjVxG5pZr99v77wZdPQ"));
        QCOMPARE(song.value("album").toString(), QStringLiteral("Evolve"));
        QCOMPARE(song.value("albumId").toString(), QStringLiteral("MPREb_q16Gzaa1WK8"));
        QCOMPARE(song.value("duration").toDouble(), 204.0);
        QCOMPARE(song.value("isVideo").toBool(), false);
        // Covers are asked for big enough to fill a tile.
        QVERIFY(song.value("cover").toString().endsWith(QStringLiteral("=w544-h544-l90-rj")));
        QCOMPARE(song.value("source").toString(), ytm::Key);
    }

    void albumTracksBorrowTheAlbum() {
        // An album's track: no artist or cover of its own.
        const auto row = parse(kFixture1);
        const QVariantMap fallback{{"cover", "https://example.test/cover.jpg"},
                                   {"artistLinks", QVariantList{QVariantMap{{"name", "Eminem"}, {"id", "UCedvOgsKFzcK3hA5taf3KoQ"}}}},
                                   {"album", "Revival"},
                                   {"albumId", "MPREb_4pL8gzRtw1p"}};
        const auto song = ytm::itemOf(row, fallback);
        QCOMPARE(song.value("title").toString(), QStringLiteral("River"));
        QCOMPARE(song.value("artists").toStringList(), QStringList{QStringLiteral("Eminem")});
        QCOMPARE(song.value("cover").toString(), QStringLiteral("https://example.test/cover.jpg"));
        QCOMPARE(song.value("duration").toDouble(), 3665.0);
        QCOMPARE(song.value("track").toInt(), 3);
    }

    void cardsAndShelves() {
        const auto shelf = ytm::shelfOf(parse(kFixture2));
        QCOMPARE(shelf.value("title").toString(), QStringLiteral("Albums"));
        QCOMPARE(shelf.value("kind").toString(), QStringLiteral("items"));
        const auto items = shelf.value("items").toList();
        // Podcasts stay out.
        QCOMPARE(items.size(), 2);
        QCOMPARE(items[0].toMap().value("kind").toString(), QStringLiteral("album"));
        QCOMPARE(items[0].toMap().value("subtitle").toString(), QStringLiteral("2017"));
        QCOMPARE(items[1].toMap().value("kind").toString(), QStringLiteral("artist"));
        QVERIFY(items[1].toMap().value("round").toBool());
        QCOMPARE(shelf.value("more").toMap().value("raw").toMap().value("browseId").toString(), QStringLiteral("MPADUC0aXrjVxG5pZr99v77wZdPQ"));
        // A mood's coloured stripe.
        const auto mood = ytm::itemOf(parse(kFixture3));
        QCOMPARE(mood.value("kind").toString(), QStringLiteral("mood"));
        QCOMPARE(mood.value("color").toString(), QStringLiteral("#ff9800"));
    }

    void cleansTitles() {
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Believer (Official Music Video)")), QStringLiteral("Believer"));
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Numb [HD] - Official Lyric Video")), QStringLiteral("Numb"));
        QCOMPARE(ytm::cleanTitle(QStringLiteral("Hymn for the Weekend (feat. Beyoncé)")), QStringLiteral("Hymn for the Weekend (feat. Beyoncé)"));
    }

    void playsAnAudioStreamThatNeedsNoSolving() {
        int players = 0, visitors = 0;
        Http::setTestHandler([&](const Request &req) -> std::optional<Response> {
            const auto path = req.url.path();
            if (path.endsWith(QLatin1String("/visitor_id"))) {
                ++visitors;
                return answer(QJsonObject{{"responseContext", QJsonObject{{"visitorData", QStringLiteral("visitor%1").arg(visitors)}}}});
            }
            if (!path.endsWith(QLatin1String("/player")))
                return std::nullopt;
            ++players;
            const auto body = QJsonDocument::fromJson(req.body).object();
            [&] { QCOMPARE(body.value("context").toObject().value("client").toObject().value("clientName").toString(), QStringLiteral("VISIONOS")); }();
            // The first answer is a bot check: a fresh visitor id fixes it.
            if (players == 1)
                return answer(parse(kFixture4));
            return answer(parse(kFixture5));
        });
        const auto s = ytm::stream(QStringLiteral("7wtfhZwyrcc"));
        QCOMPARE(players, 2);
        QCOMPARE(visitors, 2);
        // The opus one needs its "n" solved, so the AAC one plays.
        QVERIFY(s.value("url").toString().contains(QLatin1String("itag=140")));
        QVERIFY(s.value("headers").toMap().contains("User-Agent"));
        // Asked again, it comes from what was kept.
        ytm::stream(QStringLiteral("7wtfhZwyrcc"));
        QCOMPARE(players, 2);
        QVERIFY_THROWS_EXCEPTION(Error, ytm::stream(QStringLiteral("not an id")));
    }
};

QTEST_GUILESS_MAIN(YtmTest)
#include "tst_ytm.moc"
