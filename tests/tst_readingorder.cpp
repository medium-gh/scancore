// The order to read a comic or a novel in, from answers AniList gave
// (tests/fixtures/reading-orders.json, December 2026). No network.
#include "core/Database.h"
#include "core/WatchOrder.h"

#include <QFile>
#include <QJsonDocument>
#include <QSet>
#include <QTemporaryDir>
#include <QtTest>

using namespace sc;
using namespace sc::watchorder;

class ReadingOrderTests : public QObject {
    Q_OBJECT

    QJsonObject m_families;
    using Shown = std::function<bool(const QJsonObject &)>;

    struct Found {
        Order order;
        int asked = 0;
        QSet<int> unknown; // wanted, and not among the stored answers
        Titles titles;
    };
    // As AniList answers: a title with those next to it, and theirs.
    static QJsonObject answered(const QHash<int, QJsonObject> &by, int id) {
        auto title = by.value(id);
        auto edges = title.value("relations").toObject().value("edges").toArray();
        for (int i = 0; i < edges.size(); ++i) {
            auto edge = edges[i].toObject();
            if (const auto near = by.value(edge.value("node").toObject().value("id").toInt()); !near.isEmpty())
                edge.insert("node", near);
            edges[i] = edge;
        }
        title.insert("relations", QJsonObject{{"edges", edges}});
        return title;
    }
    static QHash<int, QJsonObject> byId(const QJsonArray &all) {
        QHash<int, QJsonObject> by;
        for (const auto &m : all)
            by.insert(m.toObject().value("id").toInt(), m.toObject());
        return by;
    }
    // As the app does it: ask for what is missing until nothing is.
    static Found find(int seed, const QJsonArray &all, const Shown &shown = {}) {
        const auto by = byId(all);
        Found out;
        for (; out.asked < 20; ++out.asked) {
            out.order = arrange(seed, out.titles, shown);
            if (out.order.missing.isEmpty())
                break;
            QJsonArray answer;
            for (const int id : std::as_const(out.order.missing)) {
                if (by.contains(id)) {
                    answer.append(answered(by, id));
                } else {
                    out.unknown.insert(id);
                    out.titles.insert(id, {});
                }
            }
            add(out.titles, answer);
        }
        return out;
    }
    static QJsonObject made(int id, int day, const QString &format, const QList<QPair<QString, int>> &relations, const QJsonObject &more = {}, const QString &near = QStringLiteral("MANGA")) {
        QJsonArray edges;
        for (const auto &r : relations)
            edges.append(QJsonObject{{"relationType", r.first}, {"node", QJsonObject{{"id", r.second}, {"type", "MANGA"}, {"format", near}}}});
        QJsonObject title{{"id", id}, {"type", "MANGA"}, {"format", format}, {"status", "FINISHED"}, {"popularity", 1000},
                          {"startDate", day ? QJsonObject{{"year", day / 10000}, {"month", day / 100 % 100}, {"day", day % 100}} : QJsonObject()},
                          {"relations", QJsonObject{{"edges", edges}}}};
        for (auto it = more.begin(); it != more.end(); ++it)
            title.insert(it.key(), it.value());
        return title;
    }
    static QList<int> ids(const QList<Place> &places) {
        QList<int> out;
        for (const auto &p : places)
            out.append(p.id);
        return out;
    }
    static QString kind(const QList<Place> &places, int id) {
        for (const auto &p : places)
            if (p.id == id)
                return p.kind;
        return QStringLiteral("not there");
    }
    QJsonArray family(const QString &name) const { return m_families.value(name).toArray(); }

private slots:
    void initTestCase() {
        QFile file(QStringLiteral(SCANCORE_SOURCE_DIR "/tests/fixtures/reading-orders.json"));
        QVERIFY(file.open(QIODevice::ReadOnly));
        m_families = QJsonDocument::fromJson(file.readAll()).object();
        QCOMPARE(m_families.size(), 16);
    }

    // SHOW_ORDERS=1: every family from every title in it.
    void printed() {
        if (!qEnvironmentVariableIsSet("SHOW_ORDERS"))
            return;
        for (auto it = m_families.constBegin(); it != m_families.constEnd(); ++it) {
            const auto all = it.value().toArray();
            const auto by = byId(all);
            QSet<QString> said;
            for (const auto &m : all) {
                const int seed = m.toObject().value("id").toInt();
                const auto found = find(seed, all);
                QString text;
                for (const auto &list : {found.order.release, found.order.story}) {
                    for (const auto &p : list)
                        text += QStringLiteral("   %1 %2 %3 %4\n").arg(p.id, 7).arg(by.value(p.id).value("startDate").toObject().value("year").toInt())
                                    .arg(by.value(p.id).value("title").toObject().value("romaji").toString().left(70), p.kind);
                    text += QStringLiteral("   --\n");
                }
                if (found.order.release.size() < 2 || said.contains(text))
                    continue;
                said.insert(text);
                qInfo().noquote() << "=====" << it.key() << "from" << seed << "asked" << found.asked << "unknown" << found.unknown << "\n" + text;
            }
        }
    }

    void families_data() {
        QTest::addColumn<QString>("name");
        QTest::addColumn<int>("seed");
        QTest::addColumn<QList<int>>("release");
        QTest::addColumn<QList<int>>("story"); // (empty: the same)
        QTest::addColumn<int>("asked");
        const QList<int> naruto{30011, 86171, 87178, 168468, 218145};
        QTest::newRow("Naruto") << "naruto" << 30011 << naruto << QList<int>() << 2;
        QTest::newRow("from Boruto") << "naruto" << 87178 << naruto << QList<int>() << 2;
        QTest::newRow("JoJo") << "jojo" << 31517 << QList<int>{31517, 31630, 30872, 33006, 33008, 33009, 31706, 55515, 103029, 138070, 138072}
                              << QList<int>{31517, 31630, 30872, 138070, 33006, 33008, 33009, 31706, 55515, 138072, 103029} << 5;
        QTest::newRow("Tokyo Ghoul") << "tokyo ghoul" << 85611 << QList<int>{63327, 85522, 85611} << QList<int>() << 2;
        QTest::newRow("Attack on Titan") << "aot" << 53390 << QList<int>{53390, 85199} << QList<int>() << 2;
        QTest::newRow("Solo Leveling") << "solo leveling" << 179445 << QList<int>{105398, 179445} << QList<int>() << 1;
        QTest::newRow("Tower of God") << "tower of god" << 85143 << QList<int>{85143, 191727} << QList<int>() << 1;
        QTest::newRow("Overlord, comics") << "overlord" << 85934 << QList<int>{85934, 101951, 177534} << QList<int>() << 2;
        QTest::newRow("Re:Zero, comics") << "re:zero" << 85736 << QList<int>{85736, 85814, 87259, 110174, 112218, 118370, 175172}
                                         << QList<int>{118370, 85736, 85814, 87259, 110174, 112218, 175172} << 3;
        QTest::newRow("Re:Zero, novels") << "re:zero" << 85737 << QList<int>{85737, 97369, 87262} << QList<int>() << 1;
        QTest::newRow("Sword Art Online, comics") << "sao" << 53718 << QList<int>{53718, 74733, 85440, 99189, 92130, 97362, 118707, 141165, 164247}
                                                  << QList<int>{53718, 141165, 74733, 85440, 99189, 92130, 97362, 164247, 118707} << 4;
        QTest::newRow("Sword Art Online, novels") << "sao" << 51479 << QList<int>{51479, 71027, 73921, 100858, 122608} << QList<int>() << 1;
        QTest::newRow("Index, novels") << "index" << 42854 << QList<int>{42854, 61651, 54875, 61649, 113891, 120631, 159459} << QList<int>() << 2;
        QTest::newRow("Railgun, comics") << "index" << 37776 << QList<int>{37776, 116278, 98817, 137145} << QList<int>() << 2;
        // A family of its own, not beside what hardly anyone knows (its
        // "parent", says AniList).
        QTest::newRow("Tsukihime") << "fate" << 30705 << QList<int>{30705, 30707, 55629, 75949, 109431, 159094} << QList<int>() << 2;
    }
    void families() {
        QFETCH(QString, name);
        QFETCH(int, seed);
        QFETCH(QList<int>, release);
        QFETCH(QList<int>, story);
        QFETCH(int, asked);
        const auto found = find(seed, family(name));
        QCOMPARE(ids(found.order.release), release);
        QCOMPARE(ids(found.order.story), story);
        QVERIFY2(found.unknown.isEmpty(), "the stored answers lack some of it");
        QVERIFY2(found.asked <= asked, qPrintable(QString::number(found.asked)));
    }

    // One long line, and one with nothing but other tellings of itself.
    void monogatari() {
        const auto found = find(44893, family("monogatari"));
        QCOMPARE(found.order.release.size(), 26);
        QCOMPARE(found.order.release.first().id, 44893);
        QVERIFY(found.order.story.isEmpty());
        // From the middle it takes half as many questions.
        QVERIFY(find(74227, family("monogatari")).asked < found.asked);
    }
    void oneAlone() {
        for (const int id : {30025, 34658}) // Fullmetal Alchemist: the comic, the novel
            QCOMPARE(ids(find(id, family("fma")).order.release), QList<int>{id});
        QCOMPARE(ids(find(101563, family("mdzs")).order.release), QList<int>{101563});
    }

    // A comic's order has comics, a novel's has novels, whichever is open.
    void ownKind() {
        for (const auto *name : {"naruto", "sao", "re:zero", "overlord", "index", "fate"}) {
            const auto by = byId(family(name));
            for (const auto &title : by) {
                const bool novel = title.value("format").toString() == QLatin1String("NOVEL");
                for (const auto &place : find(title.value("id").toInt(), family(name)).order.release)
                    QCOMPARE(by.value(place.id).value("format").toString() == QLatin1String("NOVEL"), novel);
            }
        }
        // A show the comic was made from is not followed, nor asked for.
        const QJsonObject show{{"relationType", "SEQUEL"}, {"node", QJsonObject{{"id", 9}, {"type", "ANIME"}, {"format", "TV"}}}};
        auto comic = made(1, 20100101, "MANGA", {{"SEQUEL", 2}});
        auto edges = comic.value("relations").toObject().value("edges").toArray();
        edges.append(show);
        comic.insert("relations", QJsonObject{{"edges", edges}});
        const auto found = find(1, {comic, made(2, 20120101, "MANGA", {{"PREQUEL", 1}})});
        QCOMPARE(ids(found.order.release), (QList<int>{1, 2}));
        QVERIFY(found.unknown.isEmpty());
    }

    // One-shots: not listed, except on their own page, and not in the way.
    void oneShots() {
        const auto by = byId(family("naruto"));
        for (const auto &place : find(30011, family("naruto")).order.release)
            QVERIFY(by.value(place.id).value("format").toString() != QLatin1String("ONE_SHOT"));
        const auto own = find(70549, family("naruto")).order.release;
        QCOMPARE(own.size(), 6);
        QCOMPARE(kind(own, 70549), "SIDE_STORY");
        const QJsonArray joined{made(1, 20100101, "MANGA", {{"SEQUEL", 2}}, {}, "ONE_SHOT"), made(2, 20110101, "ONE_SHOT", {{"PREQUEL", 1}, {"SEQUEL", 3}}),
                                made(3, 20120101, "MANGA", {{"PREQUEL", 2}}, {}, "ONE_SHOT")};
        QCOMPARE(ids(find(1, joined).order.release), (QList<int>{1, 3}));
        QCOMPARE(ids(find(2, joined).order.release), (QList<int>{1, 2, 3}));
    }

    // What many drew together, what few know and what belongs to two stories
    // at once: only on its own page.
    void besideTheStory() {
        QCOMPARE(kind(find(85934, family("overlord")).order.release, 105987), "not there"); // an anthology
        QCOMPARE(kind(find(105987, family("overlord")).order.release, 105987), "SPIN_OFF");
        QCOMPARE(kind(find(30598, family("fairy tail")).order.release, 85257), "not there"); // with Seven Deadly Sins
        const auto side = [](int readers) {
            return find(1, {made(1, 20100101, "MANGA", {{"SEQUEL", 2}, {"SIDE_STORY", 3}}, {{"popularity", 50000}}), made(2, 20120101, "MANGA", {{"PREQUEL", 1}}, {{"popularity", 10}}),
                            made(3, 20110101, "MANGA", {{"PARENT", 1}}, {{"popularity", readers}})}).order.release;
        };
        QCOMPARE(ids(side(1000)), (QList<int>{1, 3, 2}));
        // (A part of the story stays, however few have read it.)
        QCOMPARE(ids(side(999)), (QList<int>{1, 2}));
        // One that ended early was read all the same; one never begun was not.
        const auto ended = [](int day) {
            return find(1, {made(1, 20100101, "MANGA", {{"SEQUEL", 2}}), made(2, day, "MANGA", {{"PREQUEL", 1}}, {{"status", "CANCELLED"}})}).order.release.size();
        };
        QCOMPARE(ended(20120101), 2);
        QCOMPARE(ended(0), 1);
    }

    // The same story told again is no order by itself.
    void toldAgain() {
        const auto again = made(2, 20150101, "MANGA", {{"ALTERNATIVE", 1}});
        QCOMPARE(ids(find(1, {made(1, 20100101, "MANGA", {{"ALTERNATIVE", 2}}), again}).order.release), QList<int>{1});
        const auto more = find(1, {made(1, 20100101, "MANGA", {{"ALTERNATIVE", 2}, {"SEQUEL", 3}}), again, made(3, 20120101, "MANGA", {{"PREQUEL", 1}})}).order.release;
        QCOMPARE(ids(more), (QList<int>{1, 3, 2}));
        QCOMPARE(kind(more, 2), "ALTERNATIVE");
    }

    void adult() {
        const QJsonArray all{made(1, 20100101, "MANGA", {{"SEQUEL", 2}}), made(2, 20120101, "MANGA", {{"PREQUEL", 1}, {"SEQUEL", 3}}, {{"isAdult", true}}),
                             made(3, 20140101, "MANGA", {{"PREQUEL", 2}})};
        const Shown clean = [](const QJsonObject &m) { return !m.value("isAdult").toBool(); };
        QCOMPARE(ids(find(1, all, clean).order.release), (QList<int>{1, 3}));
        QCOMPARE(ids(find(1, all).order.release), (QList<int>{1, 2, 3}));
    }

    // What a page goes by before its order is asked for.
    void likelyByItsRelations() {
        const auto of = [this](const char *name, int id) { return likely(answered(byId(family(name)), id)); };
        for (const int id : {30011, 87178, 168468})
            QVERIFY(of("naruto", id));
        QVERIFY(of("jojo", 31706));
        QVERIFY(of("solo leveling", 105398));
        QVERIFY(of("sao", 51479));
        QVERIFY(!of("fma", 30025));
        QVERIFY(!of("mdzs", 101563));
        QVERIFY(!likely(made(1, 20100101, "MANGA", {{"SEQUEL", 2}}, {}, "NOVEL")));
        QVERIFY(!likely(made(1, 20100101, "MANGA", {{"SEQUEL", 2}}, {}, "ONE_SHOT")));
        QVERIFY(likely(made(1, 20100101, "NOVEL", {{"SEQUEL", 2}}, {}, "NOVEL")));
    }
    void kept() {
        QTemporaryDir dir;
        Database::open(dir.filePath(QStringLiteral("test.db")));
        QVERIFY(!noted(1).has_value());
        note(made(1, 20100101, "MANGA", {{"SEQUEL", 2}}));
        note(made(2, 20100101, "MANGA", {}));
        QVERIFY(noted(1) == true);
        QVERIFY(noted(2) == false);
        // Nothing of what came without its relations.
        auto bare = made(1, 20100101, "MANGA", {});
        bare.remove("relations");
        note(bare);
        QVERIFY(noted(1) == true);
        // One that stood alone is asked about again after a month: a part may
        // have come. An order does not go away.
        Database::exec(QStringLiteral("UPDATE cache SET expires = 1"));
        QVERIFY(noted(1) == true);
        QVERIFY(!noted(2).has_value());
        note(made(2, 20100101, "MANGA", {{"SEQUEL", 3}}));
        QVERIFY(noted(2) == true);
    }
};

QTEST_GUILESS_MAIN(ReadingOrderTests)
#include "tst_readingorder.moc"
