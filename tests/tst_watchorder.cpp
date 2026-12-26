// The watch order of a show, from answers AniList gave (tests/fixtures/
// watch-orders.json, December 2026). No network.
#include "core/WatchOrder.h"

#include <QFile>
#include <QJsonDocument>
#include <QSet>
#include <QtTest>

using namespace sc;
using namespace sc::watchorder;

class WatchOrderTests : public QObject {
    Q_OBJECT

    QJsonObject m_families;

    static QJsonObject made(int id, int day, const QString &format, const QList<QPair<QString, int>> &relations, const QJsonObject &more = {}) {
        QJsonArray edges;
        for (const auto &r : relations)
            edges.append(QJsonObject{{"relationType", r.first}, {"node", QJsonObject{{"id", r.second}, {"type", "ANIME"}}}});
        QJsonObject title{{"id", id}, {"type", "ANIME"}, {"format", format}, {"status", "FINISHED"}, {"episodes", 12}, {"duration", 24},
                          {"title", QJsonObject{{"romaji", QStringLiteral("Title %1").arg(id)}}}, {"popularity", 1000 - id},
                          {"startDate", QJsonObject{{"year", day / 10000}, {"month", day / 100 % 100}, {"day", day % 100}}},
                          {"relations", QJsonObject{{"edges", edges}}}};
        if (!day)
            title.insert("startDate", QJsonObject());
        for (auto it = more.begin(); it != more.end(); ++it)
            title.insert(it.key(), it.value());
        return title;
    }

    struct Found {
        Order order;
        int asked = 0;
        QSet<int> unknown; // wanted, and not among the stored answers
    };
    // As the app does it: ask for what is missing, each answer with the
    // titles next to those asked for, until nothing is.
    static Found find(int seed, const QJsonArray &all, const std::function<bool(const QJsonObject &)> &shown = {}) {
        QHash<int, QJsonObject> by;
        for (const auto &m : all)
            by.insert(m.toObject().value("id").toInt(), m.toObject());
        Found out;
        Titles titles;
        for (; out.asked < 20; ++out.asked) {
            out.order = arrange(seed, titles, shown);
            QJsonArray answer;
            for (const int id : std::as_const(out.order.missing)) {
                if (!by.contains(id)) {
                    out.unknown.insert(id);
                    // (A title AniList no longer has.)
                    titles.insert(id, {});
                    continue;
                }
                auto title = by.value(id);
                auto relations = title.value("relations").toObject();
                auto edges = relations.value("edges").toArray();
                for (int i = 0; i < edges.size(); ++i) {
                    auto edge = edges[i].toObject();
                    if (const auto near = by.value(edge.value("node").toObject().value("id").toInt()); !near.isEmpty())
                        edge.insert("node", near);
                    edges[i] = edge;
                }
                relations.insert("edges", edges);
                title.insert("relations", relations);
                answer.append(title);
            }
            if (answer.isEmpty() && out.order.missing.isEmpty())
                break;
            add(titles, answer);
        }
        return out;
    }

    static QList<int> ids(const QList<Place> &places) {
        QList<int> out;
        for (const auto &p : places)
            out.append(p.id);
        return out;
    }
    static QList<int> story(const QList<Place> &places) {
        QList<int> out;
        for (const auto &p : places)
            if (p.kind.isEmpty())
                out.append(p.id);
        return out;
    }
    static QString kind(const QList<Place> &places, int id) {
        for (const auto &p : places)
            if (p.id == id)
                return p.kind;
        return QStringLiteral("not there");
    }

    void show(const char *name, const Found &found, const QJsonArray &all) {
        if (!qEnvironmentVariableIsSet("SHOW_ORDERS"))
            return;
        QHash<int, QString> names;
        for (const auto &m : all) {
            const auto t = m.toObject().value("title").toObject();
            names.insert(m.toObject().value("id").toInt(), t.value("english").toString(t.value("romaji").toString()));
        }
        qInfo().noquote() << "=====" << name << "asked" << found.asked << "unknown" << found.unknown;
        for (const auto &list : {found.order.release, found.order.story}) {
            int n = 0;
            for (const auto &p : list)
                qInfo().noquote() << QStringLiteral("%1 %2 %3 %4").arg(++n, 3).arg(p.id, 7).arg(names.value(p.id).left(60), -60).arg(p.kind);
            qInfo() << "--";
        }
    }
    QJsonArray family(const char *name) const { return m_families.value(QLatin1String(name)).toArray(); }

private slots:
    void initTestCase() {
        QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/watch-orders.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        m_families = QJsonDocument::fromJson(file.readAll()).object();
        QCOMPARE(m_families.size(), 8);
    }

    void printed() {
        for (const auto &[name, seed] : {std::pair{"naruto", 20}, {"aot", 16498}, {"gintama", 918}, {"eva", 30}, {"monogatari", 5081}, {"fate", 356},
                                         {"frieren", 154587}, {"bebop", 1}})
            show(name, find(seed, family(name)), family(name));
    }

    // Whichever title of it is open, the story is the same.
    void families_data() {
        QTest::addColumn<QString>("family");
        QTest::addColumn<QList<int>>("seeds");
        QTest::addColumn<QList<int>>("released");
        QTest::addColumn<QList<int>>("told");
        QTest::addColumn<int>("asked");
        QTest::newRow("Naruto") << "naruto" << QList<int>{20, 1735, 97938, 16870, 2144} << QList<int>{20, 1735, 21220, 21579, 97938, 165523} << QList<int>{} << 4;
        QTest::newRow("Attack on Titan") << "aot" << QList<int>{16498, 20958, 162314, 18397, 20691}
                                         << QList<int>{16498, 20811, 20958, 99147, 104578, 110277, 131681, 146984, 162314}
                                         << QList<int>{20811, 16498, 20958, 99147, 104578, 110277, 131681, 146984, 162314} << 6;
        QTest::newRow("Gintama") << "gintama" << QList<int>{918, 114129, 9969}
                                 << QList<int>{918, 9969, 15417, 15335, 20996, 97889, 99714, 100784, 101925, 126819, 114129} << QList<int>{} << 6;
        QTest::newRow("Evangelion") << "eva" << QList<int>{30, 32, 31, 3786} << QList<int>{30, 32, 2759, 3784, 3785, 3786} << QList<int>{} << 5;
        QTest::newRow("Monogatari") << "monogatari" << QList<int>{5081, 21745, 9260}
                                    << QList<int>{5081, 11597, 15689, 17074, 20593, 20918, 21262, 9260, 21399, 21400, 21745, 100815, 173533, 195448}
                                    << QList<int>{9260, 21399, 21400, 15689, 5081, 11597, 17074, 21262, 20918, 21745, 100815, 20593, 173533, 195448} << 7;
        QTest::newRow("Fate") << "fate" << QList<int>{356, 10087, 21719}
                              << QList<int>{356, 6922, 10087, 11741, 19603, 20792, 20791, 21718, 21719}
                              << QList<int>{10087, 11741, 356, 6922, 19603, 20792, 20791, 21718, 21719} << 5;
        // (Its third season is announced, without a day.)
        QTest::newRow("Frieren") << "frieren" << QList<int>{154587, 182255, 209939} << QList<int>{154587, 182255, 209939} << QList<int>{} << 4;
        QTest::newRow("one season") << "bebop" << QList<int>{1, 5} << QList<int>{1} << QList<int>{} << 3;
    }
    void families() {
        QFETCH(QString, family);
        QFETCH(QList<int>, seeds);
        QFETCH(QList<int>, released);
        QFETCH(QList<int>, told);
        QFETCH(int, asked);
        const auto all = m_families.value(family).toArray();
        const auto first = find(seeds.first(), all);
        for (const int seed : std::as_const(seeds)) {
            const auto found = find(seed, all);
            QVERIFY2(found.unknown.isEmpty(), "asks for titles that are not of the family");
            QVERIFY2(found.asked <= asked, qPrintable(QStringLiteral("asked %1 times").arg(found.asked)));
            QCOMPARE(story(found.order.release), released);
            QCOMPARE(story(found.order.story), told);
            QCOMPARE(ids(found.order.release), ids(first.order.release));
            // Each once, and the same ones in both.
            const auto list = ids(found.order.release), other = ids(found.order.story);
            const QSet<int> each(list.cbegin(), list.cend());
            QCOMPARE(each.size(), list.size());
            QVERIFY(each.contains(seed));
            if (!other.isEmpty())
                QCOMPARE(QSet<int>(other.cbegin(), other.cend()), each);
        }
    }

    void whatCanBeSkipped() {
        const auto aot = find(16498, family("aot")).order;
        QCOMPARE(kind(aot.release, 20691), QStringLiteral("SUMMARY"));
        QCOMPARE(kind(aot.release, 18397), QStringLiteral("SIDE_STORY"));
        QCOMPARE(kind(aot.release, 21281), QStringLiteral("SPIN_OFF"));
        // The film of the first season stands before the second.
        QVERIFY(ids(aot.story).indexOf(20691) < ids(aot.story).indexOf(20958));
        QCOMPARE(kind(find(1, family("bebop")).order.release, 5), QStringLiteral("SIDE_STORY"));
        QCOMPARE(kind(find(30, family("eva")).order.release, 31), QStringLiteral("SUMMARY"));
    }

    void oneAlone() {
        const auto found = find(1, {made(1, 20200101, "TV", {})});
        QCOMPARE(ids(found.order.release), QList<int>{1});
        QVERIFY(found.order.story.isEmpty());
        QCOMPARE(found.asked, 1);
        // Nothing known at all, and one AniList does not have.
        QCOMPARE(arrange(7, {}).missing, QList<int>{7});
        QVERIFY(find(7, {}).order.release.isEmpty());
    }

    void loops() {
        // Each says it follows the other; one follows itself.
        const auto found = find(1, {made(1, 20200101, "TV", {{"SEQUEL", 2}, {"PREQUEL", 3}}), made(2, 20210101, "TV", {{"SEQUEL", 3}, {"SEQUEL", 2}}),
                                    made(3, 20220101, "TV", {{"SEQUEL", 1}, {"SIDE_STORY", 1}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 2, 3}));
        // Two that are each other's side story, and each other's parent.
        const auto sides = find(5, {made(5, 20200101, "TV", {{"SIDE_STORY", 6}, {"PARENT", 6}}), made(6, 20210101, "OVA", {{"SIDE_STORY", 5}, {"PARENT", 5}})});
        QCOMPARE(sides.order.release.size(), 2);
    }

    void huge() {
        // Five hundred in a row: it stops, and says no more are missing.
        QJsonArray all;
        for (int i = 1; i <= 500; ++i)
            all.append(made(i, 19000101 + i * 1000, "TV", {{"SEQUEL", i + 1}, {"PREQUEL", i - 1}}));
        QElapsedTimer since;
        since.start();
        Titles titles;
        add(titles, all);
        const auto order = arrange(1, titles);
        QVERIFY(order.release.size() > 50 && order.release.size() <= 160);
        QVERIFY(order.missing.isEmpty());
        QVERIFY2(since.elapsed() < 1500, qPrintable(QString::number(since.elapsed())));
    }

    void crossovers() {
        // A film two shows share is of both; the other show is not.
        const auto found = find(1, {made(1, 20200101, "TV", {{"SEQUEL", 2}, {"SIDE_STORY", 9}, {"CHARACTER", 30}}), made(2, 20210101, "TV", {{"PREQUEL", 1}}),
                                    made(9, 20220101, "MOVIE", {{"PARENT", 1}, {"PARENT", 20}}),
                                    made(20, 20190101, "TV", {{"SIDE_STORY", 9}, {"SEQUEL", 21}}), made(21, 20200601, "TV", {{"PREQUEL", 20}}),
                                    made(30, 20180101, "TV", {{"CHARACTER", 1}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 2, 9}));
        QCOMPARE(kind(found.order.release, 9), QStringLiteral("SIDE_STORY"));
    }

    void withoutADay() {
        const auto found = find(1, {made(1, 20200101, "TV", {{"SEQUEL", 2}}), made(2, 0, "TV", {{"PREQUEL", 1}, {"SEQUEL", 3}}, {{"status", "NOT_YET_RELEASED"}, {"episodes", 0}}),
                                    made(3, 0, "TV", {{"PREQUEL", 2}}, {{"status", "NOT_YET_RELEASED"}, {"episodes", 0}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 2, 3}));
        QVERIFY(found.order.story.isEmpty());
        // Only the year, and only the month.
        const auto some = find(1, {made(1, 20200000, "TV", {{"SEQUEL", 2}}), made(2, 20210500, "TV", {{"PREQUEL", 1}})});
        QCOMPARE(ids(some.order.release), (QList<int>{1, 2}));
    }

    void adult() {
        const QJsonArray all{made(1, 20200101, "TV", {{"SEQUEL", 2}}), made(2, 20210101, "OVA", {{"PREQUEL", 1}, {"SEQUEL", 3}}, {{"isAdult", true}}),
                             made(3, 20220101, "TV", {{"PREQUEL", 2}})};
        const auto clean = [](const QJsonObject &title) { return !title.value("isAdult").toBool(); };
        QCOMPARE(ids(find(1, all).order.release), (QList<int>{1, 2, 3}));
        // Left out, and what follows it is still found.
        QCOMPARE(ids(find(1, all, clean).order.release), (QList<int>{1, 3}));
        QVERIFY(likely(all[0].toObject().value("relations").toObject().value("edges").toArray()));
        const QJsonArray only{QJsonObject{{"relationType", "SEQUEL"}, {"node", QJsonObject{{"id", 2}, {"type", "ANIME"}, {"isAdult", true}}}}};
        QVERIFY(!likely(only, clean));
    }

    void kept() {
        // Without AniList: what was kept of the family says there is an order.
        const auto two = made(2, 20210101, "TV", {{"PREQUEL", 1}});
        const auto one = made(1, 20200101, "TV", {{"SEQUEL", 2}, {"SIDE_STORY", 3}});
        const auto kept = [&](int id) { return id == 2 ? two : QJsonObject(); };
        const auto edges = keptEdges(one, kept);
        // (3 was never kept: nothing is made up about it.)
        QCOMPARE(edges.size(), 1);
        const auto edge = edges[0].toObject(), node = edge.value("node").toObject();
        QCOMPARE(edge.value("relationType").toString(), QStringLiteral("SEQUEL"));
        QCOMPARE(node.value("id").toInt(), 2);
        QCOMPARE(node.value("title").toObject().value("romaji").toString(), QStringLiteral("Title 2"));
        QVERIFY(!node.contains("relations"));
        QVERIFY(likely(edges));
        QVERIFY(keptEdges({}, kept).isEmpty());
        QVERIFY(!likely(keptEdges({}, kept)));
    }

    void clips() {
        // Adverts, songs and what was never made are left out.
        const auto found = find(1, {made(1, 20200101, "TV", {{"SIDE_STORY", 2}, {"SIDE_STORY", 3}, {"SEQUEL", 4}, {"SIDE_STORY", 5}}),
                                    made(2, 20200201, "SPECIAL", {{"PARENT", 1}}, {{"episodes", 1}, {"duration", 1}}), made(3, 20200301, "MUSIC", {{"PARENT", 1}}),
                                    made(4, 20210101, "TV", {{"PREQUEL", 1}}, {{"status", "CANCELLED"}, {"episodes", 0}}),
                                    made(5, 20200401, "OVA", {{"PARENT", 1}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 5}));
    }

    void onesGone() {
        // A sequel AniList has taken away since.
        const auto found = find(1, {made(1, 20200101, "TV", {{"SEQUEL", 2}, {"SEQUEL", 3}}), made(3, 20210101, "TV", {{"PREQUEL", 1}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 3}));
        QCOMPARE(found.unknown, QSet<int>{2});
    }
};

QTEST_GUILESS_MAIN(WatchOrderTests)
#include "tst_watchorder.moc"
