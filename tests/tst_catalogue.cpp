// Offline tests for the tracker catalogues (Comick, AniList, MyAnimeList),
// the content language, "Read from" matching and the
// anime pages' fallback when AniList is down (Kitsu, ani.zip).

#include "app/Resolve.h"
#include "app/SourceFeed.h"
#include "core/Database.h"
#include "core/Http.h"
#include "core/Text.h"
#include "sources/anime/EpisodeFacts.h"
#include "sources/anime/Kitsu.h"
#include "sources/catalogue/Catalogue.h"
#include "sources/catalogue/Tmdb.h"
#include "sources/comics/ComicSource.h"

#include <QElapsedTimer>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QTemporaryDir>
#include <QUrlQuery>
#include <QThread>
#include <QtTest>
#include <QScopeGuard>

using namespace sc;

static QByteArray fixture(const char *name) {
    QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/") + QLatin1String(name));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

namespace {

// A comic source that answers every search with the same titles after a
// pause, like a site on the network.
class FakeSource : public comics::Source {
public:
    FakeSource(const QString &key, const QString &language, QStringList titles, bool readable = true, int delayMs = 0)
        : Source(config(key, language)), m_titles(std::move(titles)), m_readable(readable), m_delay(delayMs) {}

    QList<comics::Summary> search(const QString &) override {
        if (m_delay)
            QThread::msleep(m_delay);
        QList<comics::Summary> out;
        for (const auto &title : m_titles)
            out.append({title, QStringLiteral("https://%1.test/series/%2").arg(key(), titleKey(title)), {}, {}, {}, {}, {}, key()});
        return out;
    }
    QList<comics::Chapter> chapters(const QString &) override { return {}; }
    QList<comics::Panel> panels(const QString &) override { return {}; }
    bool readable(const QString &) override { return m_readable; }

private:
    static comics::SourceConfig config(const QString &key, const QString &language) {
        comics::SourceConfig c;
        c.key = key;
        c.label = key.toUpper();
        c.base = QStringLiteral("https://%1.test").arg(key);
        c.language = language;
        return c;
    }
    QStringList m_titles;
    bool m_readable;
    int m_delay;
};

using SourcePtr = std::shared_ptr<comics::Source>;

QVariantList resolve(const QList<SourcePtr> &sources, const QStringList &names) {
    return resolveAcross<SourcePtr>(sources, names, [](const SourcePtr &s, const QString &url) { return s->readable(url); });
}

} // namespace

class CatalogueTests : public QObject {
    Q_OBJECT

    QTemporaryDir m_dir;

private slots:
    void initTestCase() {
        QVERIFY(m_dir.isValid());
        Database::open(m_dir.filePath(QStringLiteral("test.db")));
    }

    // Comick's page of a title: its writers without their names in Korean,
    // the trackers it links to, and its genres without the formats.
    void comickPageShapes() {
        QStringList genres;
        const auto e = catalogue::comickPage(QJsonDocument::fromJson(R"j({"comic":{"hid":"abc","slug":"quiet-harbour","title":"The Quiet Harbour","desc":"A port town.",
            "links":{"al":"105398","mal":"121496","mu":"x"},"md_comic_md_genres":[{"md_genres":{"name":"Drama","group":"Genre"}},
            {"md_genres":{"name":"Full Color","group":"Format"}},{"md_genres":{"name":"Drama","group":"Genre"}}]},
            "authors":[{"name":"Mina Seo (서미나)"},{"name":"Mina Seo"},{"name":"Jun"}]})j").object(), genres);
        QCOMPARE(e.title, QStringLiteral("The Quiet Harbour"));
        QCOMPARE(e.author, QStringLiteral("Mina Seo, Jun"));
        QCOMPARE(e.ids.value(QStringLiteral("anilist")).toInt(), 105398);
        QCOMPARE(e.ids.value(QStringLiteral("mal")).toInt(), 121496);
        QCOMPARE(genres, QStringList{QStringLiteral("Drama")});
    }

    // TMDB's answers in SCANCORE's shape: people and other kinds left out,
    // the IMDb id from external_ids, regular seasons before specials.
    void tmdbShapes() {
        const auto page = QJsonDocument::fromJson(R"({"page":1,"total_pages":3,"results":[
            {"id":1396,"media_type":"tv","name":"Breaking Bad","original_name":"Breaking Bad","first_air_date":"2008-01-20","vote_average":8.9,"poster_path":"/p.jpg"},
            {"id":7,"media_type":"person","name":"Someone"},
            {"id":603,"media_type":"movie","title":"The Matrix"}]})").object();
        const auto found = catalogue::tmdb::searchOf(page, QStringLiteral("tv"));
        QCOMPARE(found.value("results").toList().size(), 1);
        QVERIFY(found.value("hasNextPage").toBool());
        const auto show = found.value("results").toList().first().toMap();
        QCOMPARE(show.value("tmdbId").toInt(), 1396);
        QCOMPARE(show.value("title").toString(), QStringLiteral("Breaking Bad"));
        QCOMPARE(show.value("year").toInt(), 2008);
        QCOMPARE(show.value("score").toInt(), 89);
        QVERIFY(show.value("cover").toString().endsWith(QLatin1String("/w342/p.jpg")));

        // Mixed: TV and movies, each with its kind; people still left out.
        const auto mixed = catalogue::tmdb::searchOf(page, QStringLiteral("all")).value("results").toList();
        QCOMPARE(mixed.size(), 2);
        QCOMPARE(mixed.at(0).toMap().value("kind").toString(), QStringLiteral("tv"));
        QCOMPARE(mixed.at(1).toMap().value("kind").toString(), QStringLiteral("movie"));
        QCOMPARE(mixed.at(1).toMap().value("title").toString(), QStringLiteral("The Matrix"));

        const auto details = catalogue::tmdb::detailsOf(QJsonDocument::fromJson(R"({"id":1396,"name":"Breaking Bad",
            "genres":[{"name":"Drama"}],"episode_run_time":[47],"external_ids":{"imdb_id":"tt0903747"},
            "seasons":[{"season_number":0,"name":"Specials","episode_count":9},
                       {"season_number":1,"name":"Season 1","episode_count":7,"air_date":"2008-01-20"}],
            "last_episode_to_air":{"season_number":1,"episode_number":7,"name":"A No-Rough-Stuff-Type Deal","air_date":"2008-03-09"},
            "next_episode_to_air":null,
            "networks":[{"name":"AMC"}],
            "aggregate_credits":{"cast":[{"id":17419,"name":"Bryan Cranston","profile_path":"/b.jpg","roles":[{"character":"Walter White"}]}]},
            "recommendations":{"results":[{"id":60059,"name":"Better Call Saul","first_air_date":"2015-02-08"}]},
            "content_ratings":{"results":[{"iso_3166_1":"US","rating":"TV-MA"}]},
            "videos":{"results":[{"site":"YouTube","key":"teaser1","type":"Teaser"},{"site":"YouTube","key":"abc","type":"Trailer","official":true}]}})").object(),
            QStringLiteral("tv"));
        QCOMPARE(details.value("imdbId").toString(), QStringLiteral("tt0903747"));
        QCOMPARE(details.value("runtime").toInt(), 47);
        QCOMPARE(details.value("genres").toStringList(), QStringList{QStringLiteral("Drama")});
        const auto seasons = details.value("seasons").toList();
        QCOMPARE(seasons.size(), 2);
        QCOMPARE(seasons.first().toMap().value("number").toInt(), 1);
        const auto last = details.value("lastEpisode").toMap();
        QCOMPARE(last.value("season").toInt(), 1);
        QCOMPARE(last.value("number").toInt(), 7);
        QCOMPARE(last.value("airDate").toString(), QStringLiteral("2008-03-09"));
        QVERIFY(!details.contains("nextEpisode"));
        QCOMPARE(details.value("makers").toStringList(), QStringList{QStringLiteral("AMC")});
        const auto cast = details.value("cast").toList();
        QCOMPARE(cast.size(), 1);
        QCOMPARE(cast.first().toMap().value("role").toString(), QStringLiteral("Walter White"));
        QCOMPARE(details.value("recommendations").toList().first().toMap().value("tmdbId").toInt(), 60059);
        QCOMPARE(details.value("trailer").toString(), QStringLiteral("https://www.youtube.com/watch?v=abc"));
        QVERIFY(!details.value("rating").toString().isEmpty());

        const auto season = catalogue::tmdb::seasonOf(QJsonDocument::fromJson(R"({"season_number":1,"name":"Season 1",
            "episodes":[{"episode_number":1,"name":"Pilot","air_date":"2008-01-20","runtime":58,"still_path":"/s.jpg"}]})").object());
        const auto first = season.value("episodes").toList().first().toMap();
        QCOMPARE(first.value("title").toString(), QStringLiteral("Pilot"));
        QCOMPARE(first.value("runtime").toInt(), 58);
        QVERIFY(first.value("still").toString().endsWith(QLatin1String("/w300/s.jpg")));
    }

    // The season a title names, and the title without it, for finding the show.
    void tmdbLogos() {
        const auto o = QJsonDocument::fromJson(R"({"name":"Attack on Titan","images":{"logos":[
            {"iso_639_1":"ja","file_path":"/ja.png","vote_average":9,"width":900},
            {"iso_639_1":"en","file_path":"/low.png","vote_average":2,"width":900},
            {"iso_639_1":"en","file_path":"/best.svg","vote_average":6,"width":900},
            {"iso_639_1":"es","file_path":"/es.png","vote_average":1,"width":2400}]}})").object();
        const auto en = catalogue::tmdb::logosOf(o, QStringLiteral("en"));
        QCOMPARE(en.value("name").toString(), QStringLiteral("Attack on Titan"));
        QCOMPARE(en.value("logos").toStringList(), QStringList({QStringLiteral("https://image.tmdb.org/t/p/w500/best.png"),
                                                                QStringLiteral("https://image.tmdb.org/t/p/original/low.png")}));
        // The reader's language before English.
        QCOMPARE(catalogue::tmdb::logosOf(o, QStringLiteral("es")).value("logos").toStringList().first(),
                 QStringLiteral("https://image.tmdb.org/t/p/w500/es.png"));

        using catalogue::tmdb::titleRest;
        QCOMPARE(titleRest("Attack on Titan Final Season", "Attack on Titan"), QStringLiteral("Final Season"));
        QCOMPARE(titleRest("Naruto: Shippuden", "Naruto Shippūden"), QString());
        QCOMPARE(titleRest("Demon Slayer: Kimetsu no Yaiba - Hashira Training Arc", "Demon Slayer: Kimetsu no Yaiba"), QStringLiteral("Hashira Training Arc"));
        QCOMPARE(titleRest("Fatekeeper", "Fate"), QString());
        QCOMPARE(titleRest("Boruto", "Naruto"), QString());
        QCOMPARE(titleRest("Hunter", "Hunter x Hunter"), QString());
    }

    void tmdbSeasons() {
        using namespace catalogue::tmdb;
        QCOMPARE(seasonInTitle(QStringLiteral("Frieren Season 2")), 2);
        QCOMPARE(seasonInTitle(QStringLiteral("Mushoku Tensei 2nd Season")), 2);
        QCOMPARE(seasonInTitle(QStringLiteral("The Bear S03")), 3);
        QCOMPARE(seasonInTitle(QStringLiteral("Attack on Titan Part 2")), 0);
        QCOMPARE(seasonInTitle(QStringLiteral("Dune")), 0);
        QCOMPARE(titleWithoutSeason(QStringLiteral("Frieren Season 2")), QStringLiteral("Frieren"));
        QCOMPARE(titleWithoutSeason(QStringLiteral("Mushoku Tensei: 2nd Season")), QStringLiteral("Mushoku Tensei"));
        QCOMPARE(titleWithoutSeason(QStringLiteral("The Bear (S03)")), QStringLiteral("The Bear"));
        QCOMPARE(titleWithoutSeason(QStringLiteral("Season 2")), QStringLiteral("Season 2"));
        QCOMPARE(titleWithoutSeason(QStringLiteral("Dune")), QStringLiteral("Dune"));
    }

    // Kitsu's anime in AniList's shape: AniList's ids from the mappings,
    // AniList's names for formats, statuses and genres.
    void kitsuInAniListShape() {
        const auto doc = QJsonDocument::fromJson(fixture("kitsu-anime.json")).object();
        const auto m = anime::kitsu::toAniList(doc.value("data").toObject(), doc.value("included").toArray());
        QCOMPARE(m.value("id").toInt(), 21);
        QCOMPARE(m.value("idMal").toInt(), 21);
        QCOMPARE(m.value("title").toObject().value("english").toString(), QStringLiteral("One Piece"));
        QCOMPARE(m.value("format").toString(), QStringLiteral("TV"));
        QCOMPARE(m.value("status").toString(), QStringLiteral("RELEASING"));
        QCOMPARE(m.value("startDate").toObject().value("year").toInt(), 1999);
        QCOMPARE(m.value("season").toString(), QStringLiteral("FALL"));
        QVERIFY(m.value("bannerImage").toString().startsWith(QStringLiteral("https://")));
        QVERIFY(m.value("coverImage").toObject().value("extraLarge").toString().startsWith(QStringLiteral("https://")));
        QCOMPARE(m.value("trailer").toObject().value("site").toString(), QStringLiteral("youtube"));
        QCOMPARE(m.value("studios").toObject().value("nodes").toArray().first().toObject().value("name").toString(),
                 QStringLiteral("Toei Animation"));
        // Only AniList's genres, in AniList's words.
        static const QStringList anilist{"Action", "Adventure", "Comedy", "Drama", "Ecchi", "Fantasy", "Horror", "Mahou Shoujo", "Mecha",
                                         "Music", "Mystery", "Psychological", "Romance", "Sci-Fi", "Slice of Life", "Sports",
                                         "Supernatural", "Thriller"};
        const auto genres = m.value("genres").toArray();
        QVERIFY(!genres.isEmpty());
        for (const auto &g : genres)
            QVERIFY2(anilist.contains(g.toString()), qPrintable(g.toString()));
        // The next episode's time; which one it is Kitsu does not say.
        const auto next = m.value("nextAiringEpisode").toObject();
        QVERIFY(next.value("airingAt").toDouble() > 1.7e9);
        QCOMPARE(next.value("episode").toInt(), 0);

        // Without an AniList id it is left out.
        auto bare = doc.value("data").toObject();
        auto relationships = bare.value("relationships").toObject();
        relationships.remove("mappings");
        bare.insert("relationships", relationships);
        QVERIFY(anime::kitsu::toAniList(bare, doc.value("included").toArray()).isEmpty());
    }

    // The fallback's requests, answered from fixtures: lists, search,
    // details, the schedule and MyAnimeList ids.
    void kitsuFallback() {
        QMutex mutex;
        QList<QUrl> asked;
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            const auto host = request.url.host();
            if (host != QLatin1String("kitsu.io") && host != QLatin1String("api.ani.zip"))
                return std::nullopt;
            {
                QMutexLocker lock(&mutex);
                asked.append(request.url);
            }
            Response r;
            r.status = 200;
            r.finalUrl = request.url;
            const auto path = request.url.path();
            const QUrlQuery query(request.url);
            if (host == QLatin1String("api.ani.zip")) {
                r.body = query.hasQueryItem("mal_id") ? QByteArray(R"({"mappings":{"anilist_id":154587}})") : fixture("anizip-airing.json");
            } else if (path == QLatin1String("/api/edge/anime")) {
                // Two pages of three: the second one empty.
                r.body = query.queryItemValue("page[offset]") == QLatin1String("0")
                             ? fixture("kitsu-list.json")
                             : QByteArray(R"({"data":[],"included":[]})");
            } else if (path == QLatin1String("/api/edge/mappings")) {
                r.body = R"({"data":[{"id":"1","type":"mappings","relationships":{"item":{"data":{"type":"anime","id":"12"}}}}]})";
            } else if (path == QLatin1String("/api/edge/anime/12")) {
                r.body = fixture("kitsu-anime.json");
            } else {
                r.status = 404;
            }
            return r;
        });
        const auto value = [&](const QString &name) {
            QMutexLocker lock(&mutex);
            for (const auto &url : asked)
                if (const auto v = QUrlQuery(url).queryItemValue(name, QUrl::FullyDecoded); !v.isEmpty())
                    return v;
            return QString();
        };

        const auto popular = anime::kitsu::list(QStringLiteral("popular"));
        QCOMPARE(popular.size(), 3);
        QCOMPARE(popular.first().toObject().value("id").toInt(), 21);
        QCOMPARE(value(QStringLiteral("sort")), QStringLiteral("-userCount"));
        QVERIFY(value(QStringLiteral("include")).contains(QStringLiteral("mappings")));

        asked.clear();
        auto found = anime::kitsu::search({{"genres", QStringList{"Sci-Fi", "Slice of Life"}},
                                           {"yearFrom", 2020},
                                           {"status", "RELEASING"},
                                           {"format", "MOVIE"},
                                           {"sort", "SCORE_DESC"}});
        QCOMPARE(value(QStringLiteral("filter[categories]")), QStringLiteral("science-fiction,slice-of-life"));
        QCOMPARE(value(QStringLiteral("filter[seasonYear]")), QStringLiteral("2020..2100"));
        QCOMPARE(value(QStringLiteral("filter[status]")), QStringLiteral("current"));
        QCOMPARE(value(QStringLiteral("filter[subtype]")), QStringLiteral("movie"));
        QCOMPARE(value(QStringLiteral("sort")), QStringLiteral("ratingRank"));
        QVERIFY(found.value("hasNextPage").toBool());
        asked.clear();
        found = anime::kitsu::search({{"q", "one piece"}, {"page", 2}});
        QCOMPARE(value(QStringLiteral("filter[text]")), QStringLiteral("one piece"));
        QCOMPARE(value(QStringLiteral("page[offset]")), QStringLiteral("20"));
        // Text matches come by relevance: no order asked for.
        QVERIFY(value(QStringLiteral("sort")).isEmpty());

        const auto media = anime::kitsu::media(21);
        QCOMPARE(media.value("id").toInt(), 21);
        QVERIFY(!media.value("description").toString().isEmpty());

        // The schedule: ani.zip's air times and numbers within the range.
        const auto from = QDateTime::fromString(QStringLiteral("2026-10-19T00:00:00Z"), Qt::ISODate).toSecsSinceEpoch();
        const auto rows = anime::kitsu::airing(from, from + 7 * 86400);
        QVERIFY(!rows.isEmpty());
        for (const auto &row : rows) {
            const auto r = row.toObject();
            QVERIFY(r.value("airingAt").toDouble() >= from && r.value("airingAt").toDouble() < from + 7 * 86400);
            QCOMPARE(r.value("episode").toInt(), 6);
        }

        QCOMPARE(anime::kitsu::anilistIdForMal(52991), 154587);
        Http::setTestHandler({});
    }

    void contentLanguageOrder() {
        // The source-language setting wins, then the interface language.
        QCOMPARE(contentLanguage(QStringLiteral("es"), QStringLiteral("fr"), QStringLiteral("de_DE")), QStringLiteral("es"));
        QCOMPARE(contentLanguage(QString(), QStringLiteral("pt_BR"), QStringLiteral("de_DE")), QStringLiteral("pt"));
        // "system" is the system locale.
        QCOMPARE(contentLanguage(QString(), QStringLiteral("system"), QStringLiteral("id_ID")), QStringLiteral("id"));
        // Otherwise English.
        QCOMPARE(contentLanguage(QString(), QStringLiteral("system"), QStringLiteral("C")), QStringLiteral("en"));
        QCOMPARE(baseLanguage(QStringLiteral("es-la")), QStringLiteral("es"));
        QCOMPARE(baseLanguage(QStringLiteral("es_419")), QStringLiteral("es"));
    }

    void comickContentRatings() {
        const QStringList blocked{"erotica", "pornographic"};
        const auto q = catalogue::comickQuery("Pokemon sun", {}, false);
        QCOMPARE(q.queryItemValue("q"), QString("Pokemon sun"));
        QCOMPARE(q.allQueryItemValues("excluded_content_rating"), blocked);
        QCOMPARE(catalogue::comickListQuery("ongoing", 1, 30, false).allQueryItemValues("excluded_content_rating"), blocked);

        // A saved filter must not override the current setting.
        const QVariantMap filters{{"content", QVariantMap{{"safe", 1}, {"erotica", 2}, {"pornographic", 1}}}};
        const auto filtered = catalogue::comickQuery({}, filters, false);
        QCOMPARE(filtered.allQueryItemValues("content_rating"), QStringList{"safe"});
        QCOMPARE(filtered.allQueryItemValues("excluded_content_rating"), blocked);
        const auto optedIn = catalogue::comickQuery({}, filters, true);
        QVERIFY(optedIn.allQueryItemValues("content_rating").contains("pornographic"));
        QCOMPARE(optedIn.allQueryItemValues("excluded_content_rating"), QStringList{"erotica"});

        const QJsonArray response{
            QJsonObject{{"hid", "one"}, {"content_rating", "safe"}},
            QJsonObject{{"hid", "two"}, {"content_rating", "pornographic"}},
            QJsonObject{{"hid", "three"}, {"content_rating", "suggestive"}},
            QJsonObject{{"hid", "four"}, {"content_rating", " Erotica "}},
            QJsonObject{{"hid", "five"}},
            QJsonObject{{"hid", "six"}, {"content_rating", "unknown"}},
            QJsonObject{{"hid", "seven"}, {"media_type", "anime"}, {"content_rating", "safe"}}};
        const auto visible = catalogue::comickEntries(response, false);
        QCOMPARE(visible.size(), 2);
        QCOMPARE(visible[0].id, QString("one"));
        QCOMPARE(visible[1].id, QString("three"));
        QCOMPARE(catalogue::comickTopLists({{"news", response}}, false).value("newest").size(), 2);
        const auto all = catalogue::comickEntries(response, true);
        QCOMPARE(all.size(), 6);
        QVERIFY(all[1].adult);
        QVERIFY(all[3].adult);
    }

    void comickShelves() {
        const auto top = QJsonDocument::fromJson(fixture("catalogue-comick-top.json")).object();
        const auto lists = catalogue::comickTopLists(top, false);
        // The week's feed, without erotica.
        QCOMPARE(lists.value("trending").size(), 1);
        QCOMPARE(lists.value("trending|7").size(), 1);
        QVERIFY(lists.value("trending|30").isEmpty());
        const auto first = lists.value("trending").constFirst();
        QCOMPARE(first.catalog, QStringLiteral("comick"));
        QCOMPARE(first.id, QStringLiteral("aa11"));
        QCOMPARE(first.type, QStringLiteral("Manhwa"));
        QCOMPARE(first.status, QStringLiteral("Ongoing"));
        QCOMPARE(first.lastChapter, QStringLiteral("120"));
        QCOMPARE(first.titles, (QStringList{QStringLiteral("First Title"), QString::fromUtf8("Primer Título")}));
        QCOMPARE(first.cover, QStringLiteral("https://meo.comick.pictures/cover-one-m.jpg"));
        QCOMPARE(first.ids.value("comick").toString(), QStringLiteral("aa11"));
        QCOMPARE(catalogue::comickTopLists(top, true).value("trending").size(), 2);
        // Only a month's list: the shelf is that one.
        QCOMPARE(lists.value("newfollow").size(), 1);
        QCOMPARE(lists.value("newfollow")[0].id, QStringLiteral("ff66"));
        // This season's anime adaptations come inside {year, season, data}.
        QCOMPARE(lists.value("season").size(), 1);
        QCOMPARE(lists.value("season")[0].lastChapter, QStringLiteral("88"));
        QCOMPARE(lists.value("completed")[0].status, QStringLiteral("Completed"));
        QVERIFY(lists.value("newest").isEmpty());
        const auto ranked = catalogue::comickEntry(top.value("rank").toArray()[0].toObject());
        QCOMPARE(ranked.lastChapter, QStringLiteral("12.5"));
        QCOMPARE(ranked.status, QStringLiteral("Hiatus"));

        // The shelves in their order, searched ones among /top's; empty
        // ones are left out, and each has its whole list.
        const QHash<QString, QList<catalogue::Entry>> searched{{QStringLiteral("ongoing"), {ranked, first}},
                                                              {QStringLiteral("manga"), {ranked}}};
        const auto shelves = catalogue::comickShelves(lists, searched, 1);
        QStringList keys;
        for (const auto &s : shelves)
            keys.append(s.key);
        QCOMPARE(keys, (QStringList{"trending", "ongoing", "newfollow", "manga", "season", "completed"}));
        QCOMPARE(shelves[1].entries.size(), 1);
        QVERIFY(shelves[0].more && shelves[0].periods);
        QVERIFY(shelves[1].more && !shelves[1].periods);
        // One that did not answer keeps its place, for its last copy.
        const auto some = catalogue::comickShelves({}, searched, 24, {QString(), QStringLiteral("popular")});
        keys.clear();
        QStringList missed;
        for (const auto &s : some)
            (s.missed ? missed : keys).append(s.key);
        QCOMPARE(keys, (QStringList{"ongoing", "manga"}));
        QCOMPARE(missed, (QStringList{"trending", "newfollow", "popular", "newest", "season", "completed"}));
        QCOMPARE(some[0].key, QStringLiteral("trending"));

        // Searched shelves page on and on; /top's are not searches.
        QCOMPARE(catalogue::comickSearchedKeys().first(), QStringLiteral("ongoing"));
        QVERIFY(!catalogue::comickSearchedKeys().contains("trending"));
        const auto q = catalogue::comickListQuery(QStringLiteral("ongoing"), 3, 30, false);
        QCOMPARE(q.queryItemValue("sort"), QStringLiteral("follow"));
        QCOMPARE(q.queryItemValue("status"), QStringLiteral("1"));
        QCOMPARE(q.queryItemValue("page"), QStringLiteral("3"));
        QCOMPARE(q.queryItemValue("limit"), QStringLiteral("30"));
        QCOMPARE(q.queryItemValue("excluded_content_rating"), QStringLiteral("erotica"));
        QVERIFY(!catalogue::comickListQuery(QStringLiteral("ongoing"), 1, 30, true).hasQueryItem("excluded_content_rating"));
        QCOMPARE(catalogue::comickListQuery(QStringLiteral("manhwa"), 1, 30, false).queryItemValue("country"), QStringLiteral("kr"));
        QVERIFY(catalogue::comickListQuery(QStringLiteral("trending"), 1, 30, false).isEmpty());
    }

    void sourceListings() {
        const QStringList sites{"first", "offline", "last", "local", "first"};
        const auto browse = [](const QString &site, int page) {
            if (site == "offline") throw Error(QStringLiteral("Unavailable"));
            const QVariantMap a{{"id", site + QString::number(page)}};
            const QVariantMap b{{"id", site + "b"}};
            return QVariantMap{{"items", QVariantList{a, a, b}}, {"hasNextPage", page == 1}};
        };
        int reports = 0;
        const auto all = sourceFeed(sites, "all", 36, browse, [&](const QVariant &) { ++reports; });
        QCOMPARE(reports, 2);
        QCOMPARE(all.value("failed").toInt(), 1);
        QCOMPARE(all.value("sources").toInt(), 3);
        QVERIFY(all.value("more").toBool());
        QStringList ids;
        for (const auto &item : all.value("items").toList()) ids.append(item.toMap().value("id").toString());
        QCOMPARE(ids, QStringList({"first1", "last1", "firstb", "lastb"}));
        const auto picked = sourceFeed(sites, "pick:last,missing", 72, browse);
        QCOMPARE(picked.value("sources").toInt(), 1);
        QCOMPARE(picked.value("items").toList().size(), 3);
        QVERIFY(!picked.value("more").toBool());
        QVERIFY(sourceFeed(sites, "", 36, browse).value("items").toList().isEmpty());
        QCOMPARE(sourceFeed(sites, "last", 1, browse).value("items").toList().size(), 1);
        QVERIFY_EXCEPTION_THROWN(sourceFeed(sites, "offline", 36, browse), Error);
    }

    void novelUpdates() {
        const auto nu = catalogue::byKey("novelupdates");
        QVERIFY(nu && nu->supports("novel") && !nu->supports("comic"));
        QCOMPARE(catalogue::chosen("novel"), QStringLiteral("anilist"));
        const auto clear = qScopeGuard([] { Http::setTestHandler({}); });
        QUrl url;
        QByteArray html = "<div class=\"search_main_box_nu\">"
            "<div class=\"search_img_nu\"><img src=\"//cdn.novelupdates.com/cover.jpg\"><div class=\"search_ratings\">JP (4.2)</div></div>"
            "<div class=\"search_title\"><span id=\"sid567\"></span><a href=\"/series/night/\">Night &amp; Day</a></div>"
            "<div class=\"search_genre\"><a>Fantasy</a></div>"
            "</div>"
            "<div class=\"search_main_box_nu\"><div class=\"search_title\"><a href=\"/series/two/\">Two</a></div>"
            "<div class=\"search_genre\"><a>Adult</a></div></div>"
            "<div class=\"search_main_box_nu\"><div class=\"search_title\"><a href=\"/series/unknown/\">Unknown</a></div></div>"
            "<div class=\"search_main_box_nu\"><div class=\"search_title\"><a href=\"https://other.test/series/x\">X</a></div></div>"
            "<a rel=\"next\" class=\"next_page\" href=\"?pg=3\">Next</a>";
        Http::setTestHandler([&](const Request &request) -> std::optional<Response> {
            url = request.url;
            Response r;
            r.status = 200;
            r.body = html;
            return r;
        });
        const auto result = nu->list("novel", "trending", 2, false, {});
        QVERIFY(result.hasNext);
        QCOMPARE(QUrlQuery(url).queryItemValue("pg"), QStringLiteral("2"));
        QCOMPARE(result.entries.size(), 1);
        const auto e = result.entries.first();
        QCOMPARE(e.id, QStringLiteral("567"));
        QCOMPARE(e.title, QStringLiteral("Night & Day"));
        QCOMPARE(e.cover, QStringLiteral("https://cdn.novelupdates.com/cover.jpg"));
        QCOMPARE(e.rating, QStringLiteral("4.2"));
        QCOMPARE(nu->search("novel", "Night & Day", true, {}).size(), 3);
        QCOMPARE(QUrlQuery(url).queryItemValue("sh", QUrl::FullyDecoded), QStringLiteral("Night & Day"));
        html = "<html>Site check</html>";
        QVERIFY_EXCEPTION_THROWN(nu->search("novel", "Night", false, {}), Error);
    }

    void liveNovelCatalogues() {
        if (!qEnvironmentVariableIsSet("SCANCORE_TEST_NOVEL_CATALOGUES"))
            QSKIP("Live novel catalogue checks disabled");
        for (const auto &key : {"anilist", "novelupdates"}) {
            auto provider = catalogue::byKey(key);
            try {
                const auto shelves = provider->shelves("novel", false);
                QVERIFY(!shelves.isEmpty());
                for (const auto &s : shelves)
                    qInfo() << key << s.key << s.entries.size();
                const auto search = provider->search("novel", "Overlord", false, {});
                QVERIFY(!search.isEmpty());
                for (const auto &e : search)
                    QVERIFY(!e.adult && !e.title.isEmpty() && !e.id.isEmpty() && e.media == "novel");
                const auto more = provider->list("novel", "popular", 2, false, {});
                QVERIFY(!more.entries.isEmpty());
                qInfo() << key << "search" << search.size() << "page 2" << more.entries.size();
            } catch (const Error &e) {
                QFAIL(e.what());
            }
        }
    }

    void anilistEntries() {
        const auto media = QJsonDocument::fromJson(fixture("catalogue-anilist.json")).object().value("media").toArray();
        const auto comic = catalogue::anilistEntry(media[0].toObject());
        QCOMPARE(comic.media, QStringLiteral("comic"));
        QCOMPARE(comic.title, QStringLiteral("Test English"));
        QCOMPARE(comic.titles.size(), 4);
        QCOMPARE(comic.type, QStringLiteral("Manhwa"));
        QCOMPARE(comic.rating, QStringLiteral("7.9"));
        QCOMPARE(comic.ids.value("anilist").toInt(), 1001);
        QCOMPARE(comic.ids.value("mal").toInt(), 2001);
        const auto novel = catalogue::anilistEntry(media[1].toObject());
        QCOMPARE(novel.media, QStringLiteral("novel"));
        QCOMPARE(novel.type, QStringLiteral("Novel"));
        QCOMPARE(novel.title, QStringLiteral("Shousetsu"));
        QCOMPARE(novel.lastChapter, QStringLiteral("300"));
        QVERIFY(novel.adult);
        QVERIFY(!novel.ids.contains("mal"));
        QVERIFY(novel.rating.isEmpty());
    }

    void malEntries() {
        const auto rows = QJsonDocument::fromJson(fixture("catalogue-mal.json")).object().value("data").toArray();
        const auto comic = catalogue::malEntry(rows[0].toObject().value("node").toObject());
        QCOMPARE(comic.media, QStringLiteral("comic"));
        QCOMPARE(comic.type, QStringLiteral("Manhwa"));
        QCOMPARE(comic.cover, QStringLiteral("https://img.test/m/3001l.jpg"));
        QCOMPARE(comic.year, 2021);
        QCOMPARE(comic.rating, QStringLiteral("9.1"));
        QCOMPARE(comic.titles.size(), 4);
        QVERIFY(!comic.adult);
        const auto novel = catalogue::malEntry(rows[1].toObject().value("node").toObject());
        QCOMPARE(novel.media, QStringLiteral("novel"));
        QCOMPARE(novel.type, QStringLiteral("Light novel"));
        QCOMPARE(novel.status, QStringLiteral("Ongoing"));
        QVERIFY(novel.lastChapter.isEmpty());
        QVERIFY(novel.adult);
    }

    void entryRoundTrip() {
        const auto media = QJsonDocument::fromJson(fixture("catalogue-anilist.json")).object().value("media").toArray();
        const auto entry = catalogue::anilistEntry(media[0].toObject());
        const auto back = catalogue::Entry::fromMap(entry.toMap());
        QCOMPARE(back.catalog, entry.catalog);
        QCOMPARE(back.id, entry.id);
        QCOMPARE(back.titles, entry.titles);
        QCOMPARE(back.ids, entry.ids);
        // Comick entries saved before 2.0 carry only "hid".
        const auto old = catalogue::Entry::fromMap({{"catalog", "comick"}, {"hid", "xy"}, {"title", "T"}});
        QCOMPARE(old.id, QStringLiteral("xy"));
        QCOMPARE(old.titles, QStringList{QStringLiteral("T")});
    }

    void catalogueChoice() {
        catalogue::setMalClientId(QString());
        QVERIFY(!catalogue::forMedia(QStringLiteral("none"), QStringLiteral("comic")));
        QCOMPARE(catalogue::forMedia(QStringLiteral("comick"), QStringLiteral("comic"))->key(), QStringLiteral("comick"));
        // Comick has no novels: AniList's catalogue stands in.
        QCOMPARE(catalogue::forMedia(QStringLiteral("comick"), QStringLiteral("novel"))->key(), QStringLiteral("anilist"));
        // MyAnimeList needs the client id.
        QVERIFY(!catalogue::byKey(QStringLiteral("mal")));
        catalogue::setMalClientId(QStringLiteral("test-id"));
        QCOMPARE(catalogue::forMedia(QStringLiteral("mal"), QStringLiteral("novel"))->key(), QStringLiteral("mal"));
        catalogue::setMalClientId(QString());
        // Before 2.0 the catalogue was switched by comickCatalog.
        QCOMPARE(catalogue::chosen(QStringLiteral("comic")), QStringLiteral("comick"));
        Database::setPref(QStringLiteral("setting.comickCatalog"), false);
        QCOMPARE(catalogue::chosen(QStringLiteral("comic")), QStringLiteral("none"));
        // Each media has its own choice.
        Database::setPref(QStringLiteral("setting.catalogComic"), QStringLiteral("mal"));
        QCOMPARE(catalogue::chosen(QStringLiteral("comic")), QStringLiteral("mal"));
        QCOMPARE(catalogue::chosen(QStringLiteral("novel")), QStringLiteral("anilist"));
        Database::setPref(QStringLiteral("setting.catalogNovel"), QStringLiteral("none"));
        QCOMPARE(catalogue::chosen(QStringLiteral("novel")), QStringLiteral("none"));
    }

    void matchProgressArrivesBeforeFinalOrdering() {
        const QStringList names{QStringLiteral("Star")};
        const QList<SourcePtr> sources{
            std::make_shared<FakeSource>("slow", "en", names, true, 80),
            std::make_shared<FakeSource>("fast", "en", names)};
        QList<QVariantList> snapshots;
        const auto matches = resolveAcross<SourcePtr>(sources, names, {}, {}, [&](const QVariantList &partial) {
            snapshots.append(partial);
        });
        QCOMPARE(snapshots.size(), 2);
        QCOMPARE(snapshots.first().size(), 1);
        QCOMPARE(snapshots.last(), matches);
        QCOMPARE(matches.first().toMap().value("source").toString(), QStringLiteral("slow"));
    }

    void readFromPrefersContentLanguage() {
        Database::setPref(QStringLiteral("setting.sourceLanguages"), QStringLiteral("es"));
        const QList<SourcePtr> sources{
            std::make_shared<FakeSource>(QStringLiteral("one"), QStringLiteral("en"), QStringList{QStringLiteral("The Title")}),
            std::make_shared<FakeSource>(QStringLiteral("two"), QStringLiteral("es"), QStringList{QString::fromUtf8("El Título")}),
            std::make_shared<FakeSource>(QStringLiteral("three"), QStringLiteral("es-la"), QStringList{QStringLiteral("Other")}),
            // Listed but taken down: left out.
            std::make_shared<FakeSource>(QStringLiteral("four"), QStringLiteral("es"), QStringList{QStringLiteral("The Title")}, false)};
        const auto matches = resolve(sources, {QStringLiteral("The Title"), QStringLiteral("El Titulo")});
        QCOMPARE(matches.size(), 2);
        // Spanish first, though its source comes second; found by the
        // accent-free second name.
        QCOMPARE(matches[0].toMap().value("source").toString(), QStringLiteral("two"));
        QVERIFY(matches[0].toMap().value("preferred").toBool());
        QCOMPARE(matches[1].toMap().value("source").toString(), QStringLiteral("one"));
        QVERIFY(!matches[1].toMap().value("preferred").toBool());
        Database::setPref(QStringLiteral("setting.sourceLanguages"), QString());
    }

    // Sources are asked at the same time, so twenty slow sources take about
    // as long as one.
    void readFromFansOut() {
        QList<SourcePtr> sources;
        for (int i = 0; i < 20; ++i)
            sources.append(std::make_shared<FakeSource>(QStringLiteral("s%1").arg(i), QStringLiteral("en"),
                                                        QStringList{QStringLiteral("Slow")}, true, 150));
        QElapsedTimer timer;
        timer.start();
        const auto matches = resolve(sources, {QStringLiteral("Slow")});
        QCOMPARE(matches.size(), 20);
        QVERIFY2(timer.elapsed() < 1200, qPrintable(QStringLiteral("took %1 ms").arg(timer.elapsed())));
    }

    // One show however a source writes it, and its seasons told apart.
    void showTitlesAreRead() {
        const auto same = [](const char *a, const char *b) {
            const auto x = anime::showTitle(QString::fromUtf8(a)), y = anime::showTitle(QString::fromUtf8(b));
            return x.loose == y.loose && x.season == y.season && x.part == y.part;
        };
        for (const char *second : {"Show Season 2", "Show 2nd Season", "Show 2nd Season (Dub)", "Show S2", "Show II", "Show 2", "Show: Season 2 [1080p]", "Show (Season 2)"})
            QVERIFY2(same("Show Season 2", second), second);
        QVERIFY(!same("Show", "Show Season 2"));
        QVERIFY(!same("Show Season 2", "Show Season 2 Part 2"));
        QVERIFY(same("Naruto Shippuden (Dub)", "Naruto: Shippuuden"));
        QVERIFY(same("Shingeki no Kyojin", "Shingeki no Kyojin (English Dub)"));
        QVERIFY(same("The Promised Neverland", "Promised Neverland"));
        QCOMPARE(anime::showTitle(QStringLiteral("Overlord IV")).season, 4);
        QCOMPARE(anime::showTitle(QStringLiteral("Ranma 1/2")).season, 1);
        QCOMPARE(anime::showTitle(QStringLiteral("Mob Psycho 100")).season, 1);
        QCOMPARE(anime::showTitle(QStringLiteral("Hunter x Hunter (2011)")).year, 2011);
        QCOMPARE(anime::plainShowTitle(QStringLiteral("One Piece [1080p] (English Dub)")), QStringLiteral("One Piece"));
        QCOMPARE(anime::plainShowTitle(QStringLiteral("Fate/Zero (Uncensored)")), QStringLiteral("Fate/Zero"));
        // What is in brackets can be part of the name.
        QCOMPARE(anime::plainShowTitle(QStringLiteral("Show (The Movie)")), QStringLiteral("Show The Movie"));
        QCOMPARE(anime::plainShowTitle(QStringLiteral("(Dub)")), QStringLiteral("(Dub)"));
    }

    // Which of AniList's titles a source's show is; none rather than a
    // wrong one.
    void sourceShowsAreFound() {
        const auto found = QJsonDocument::fromJson(R"([
            {"id":1,"format":"TV","status":"FINISHED","episodes":24,"seasonYear":2019,"title":{"romaji":"Kono Show","english":"The Show"},"synonyms":["Show"]},
            {"id":2,"format":"TV","status":"FINISHED","episodes":12,"seasonYear":2021,"title":{"romaji":"Kono Show 2nd Season","english":"The Show Season 2"},"synonyms":[]},
            {"id":3,"format":"MOVIE","status":"FINISHED","episodes":1,"seasonYear":2020,"title":{"romaji":"Kono Show","english":"The Show"},"synonyms":[]},
            {"id":4,"format":"MUSIC","status":"FINISHED","episodes":1,"seasonYear":2019,"title":{"romaji":"Kono Show","english":"The Show"},"synonyms":[]},
            {"id":5,"format":"TV","status":"RELEASING","episodes":null,"nextAiringEpisode":{"episode":1101},"seasonYear":1999,"title":{"romaji":"Long","english":"Long"},"synonyms":[]},
            {"id":6,"format":"TV","status":"FINISHED","episodes":13,"seasonYear":2023,"title":{"romaji":"Long","english":"Long"},"synonyms":[]}])").array();
        const auto id = [&](const QStringList &titles, int last = 0, int year = 0) { return anime::sameShow(found, titles, last, year).value("id").toInt(); };
        QCOMPARE(id({QStringLiteral("The Show (Dub)")}, 24), 1);
        QCOMPARE(id({QStringLiteral("Kono Show II")}, 12), 2);
        QCOMPARE(id({QStringLiteral("The Show")}, 1), 3);
        QCOMPARE(id({QStringLiteral("The Show")}, 24, 2019), 1);
        QCOMPARE(id({QStringLiteral("Another Show")}, 24), 0);
        QCOMPARE(id({QStringLiteral("The Show Season 3")}, 12), 0);
        QCOMPARE(id({QStringLiteral("Long")}, 1100), 5);
        QCOMPARE(id({QStringLiteral("Long")}, 13), 6);
        // Another of that name, from years later.
        QCOMPARE(id({QStringLiteral("The Show")}, 24, 2005), 0);
        QCOMPARE(id({}, 24), 0);
        QCOMPARE(id({QString()}, 24), 0);
        // By its second name.
        QCOMPARE(id({QStringLiteral("La Serie"), QStringLiteral("The Show")}, 24), 1);
    }

    void plainNamesOfEpisodes() {
        for (const char *name : {"Episode 12", "EP 12", "Ep. 12", "12", "", " 7 ", "Episode 12.5", "第12話", "Folge 3", "E04"})
            QVERIFY2(anime::plainEpisodeName(QString::fromUtf8(name)), name);
        for (const char *name : {"Homecoming", "Episode 12: Homecoming", "12 Angry Men", "The Episode", "1984 and after"})
            QVERIFY2(!anime::plainEpisodeName(QString::fromUtf8(name)), name);
    }

    // A source's episodes with what is known of them: its keys, addresses
    // and numbers stay, and what is not known is left alone.
    void episodesAreDressed() {
        const auto unit = [](const QVariant &number, const char *title, const char *key) {
            return QVariantMap{{"number", number}, {"title", QString::fromUtf8(title)}, {"key", QString::fromUtf8(key)}, {"url", QStringLiteral("https://s.test/%1").arg(QLatin1String(key))}};
        };
        const QHash<QString, QVariantMap> known{
            {QStringLiteral("1"), {{"title", QStringLiteral("Homecoming")}, {"image", QStringLiteral("https://i.test/1.jpg")}, {"overview", QStringLiteral("He is back.")}, {"runtime", 23}, {"anilistId", 9}, {"number", 1}}},
            {QStringLiteral("2"), {{"title", QStringLiteral("Episode 2")}, {"filler", true}, {"anilistId", 9}, {"number", 2}}}};
        QVariantList units{unit(1, "Episode 1", "a"), unit(2, "Its own name", "b"), unit(3, "Episode 3", "c"), unit(1.5, "Between", "d")};
        auto rows = anime::dressed(units, known);
        QCOMPARE(rows.size(), 4);
        const auto one = rows[0].toMap(), two = rows[1].toMap();
        QCOMPARE(one.value("title").toString(), QStringLiteral("Homecoming"));
        QCOMPARE(one.value("key").toString(), QStringLiteral("a"));
        QCOMPARE(one.value("url").toString(), QStringLiteral("https://s.test/a"));
        QCOMPARE(one.value("image").toString(), QStringLiteral("https://i.test/1.jpg"));
        QVERIFY(one.value("known").toBool());
        QCOMPARE(one.value("runtime").toInt(), 23);
        QCOMPARE(one.value("anilistId").toInt(), 9);
        QCOMPARE(one.value("entryNumber").toInt(), 1);
        // "Episode 2" says no more than the source does.
        QCOMPARE(two.value("title").toString(), QStringLiteral("Its own name"));
        QVERIFY(two.value("filler").toBool());
        QCOMPARE(rows[2].toMap(), units[2].toMap());
        QCOMPARE(rows[3].toMap(), units[3].toMap());
        QCOMPARE(anime::dressed(units, {}), units);

        // Two of one number keep the names that tell them apart.
        units = {unit(1, "Episode 1 Sub", "a"), unit(1, "Episode 1 Dub", "b")};
        rows = anime::dressed(units, known);
        QCOMPARE(rows[0].toMap().value("title").toString(), QStringLiteral("Episode 1 Sub"));
        QCOMPARE(rows[1].toMap().value("title").toString(), QStringLiteral("Episode 1 Dub"));
        QCOMPARE(rows[1].toMap().value("image").toString(), QStringLiteral("https://i.test/1.jpg"));

        // Seasons counted from 1 in one list.
        const auto inSeason = [&](int season, int episode, int number) {
            auto u = unit(number, "Episode", qPrintable(QStringLiteral("%1-%2").arg(season).arg(episode)));
            u.insert("season", season);
            u.insert("episode", episode);
            return u;
        };
        units = {inSeason(1, 1, 1), inSeason(1, 2, 2), inSeason(2, 1, 3), inSeason(0, 1, 4)};
        QCOMPARE(anime::seasonsOf(units), (QSet<int>{1, 2}));
        QCOMPARE(anime::numbersOf(units).last, 4);
        rows = anime::dressed(units, {{QStringLiteral("2:1"), {{"title", QStringLiteral("Back again")}}}});
        QCOMPARE(rows[2].toMap().value("title").toString(), QStringLiteral("Back again"));
        QCOMPARE(rows[2].toMap().value("number").toInt(), 3);
        QCOMPARE(rows[0].toMap(), units[0].toMap());
        QCOMPARE(rows[3].toMap(), units[3].toMap());
    }

    void fillersAreRead() {
        const auto marks = anime::marksOnPage(R"(<table><tr class="episode-list-data">
          <td class="episode-number nowrap" data-raw="1">1</td>
          <td class="episode-title fs12"><a href="/anime/20/Naruto/episode/1" class="fl-l fw-b ">Filler, or Recap?</a></td></tr>
        <tr class="episode-list-data">
          <td class="episode-number nowrap" data-raw="26">26</td>
          <td class="episode-title fs12"><span class="fl-r di-ib pr4 icon-episode-type-bg">Recap</span><a href="/anime/20/Naruto/episode/26" class="fl-l fw-b ">Live from the Forest</a></td></tr>
        <tr class="episode-list-data">
          <td class="episode-number nowrap" data-raw="97">97</td>
          <td class="episode-title fs12"><span class="fl-r di-ib pr4 icon-episode-type-bg">Filler</span><a href="/anime/20/Naruto/episode/97" class="fl-l fw-b ">Kidnapped!</a></td></tr></table>)");
        QCOMPARE(marks.rows, 3);
        QCOMPARE(marks.marks, (QHash<int, QString>{{26, QStringLiteral("recap")}, {97, QStringLiteral("filler")}}));
        QCOMPARE(anime::marksOnPage("<html>Too many requests</html>").rows, 0);

        const auto answer = anime::marksInAnswer(QJsonDocument::fromJson(
            R"({"data":[{"mal_id":1,"filler":false,"recap":false},{"mal_id":2,"filler":true,"recap":false},{"mal_id":3,"filler":false,"recap":true},{"title":"none"}]})").object());
        QCOMPARE(answer.rows, 3);
        QCOMPARE(answer.marks, (QHash<int, QString>{{2, QStringLiteral("filler")}, {3, QStringLiteral("recap")}}));
        QCOMPARE(anime::marksInAnswer({}).rows, 0);
    }

};

QTEST_GUILESS_MAIN(CatalogueTests)
#include "tst_catalogue.moc"
