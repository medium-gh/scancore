#include "app/Touch.h"
#include "core/Fling.h"

#include <QElapsedTimer>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QSignalSpy>
#include <QStyleHints>
#include <QTest>
#include <qpa/qwindowsysteminterface.h>

using namespace sc;

namespace {

constexpr auto kPage = R"(
import QtQuick
ListView {
    id: page
    width: 400; height: 800
    model: ListModel { id: rows }
    function add(n) { for (let i = 0; i < n; ++i) rows.append({ n: i }) }
    Component.onCompleted: add(200)
    boundsBehavior: Flickable.StopAtBounds
    flickDeceleration: 1600
    property alias row: across
    property int shown: 0
    delegate: Rectangle { width: 400; height: 100; color: index % 2 ? "#222" : "#444" }
    header: Item { width: 1; height: 0 }
    ListView {
        id: across
        parent: page.contentItem
        y: 300; width: 400; height: 200; z: 2
        orientation: ListView.Horizontal
        model: 60
        boundsBehavior: Flickable.StopAtBounds
        delegate: Rectangle { width: 120; height: 200; color: index % 2 ? "#a22" : "#2a2" }
    }
}
)";

// Android's own numbers (OverScroller.java): its table of the curve.
double androidAt(double velocity, double seconds, double *length = nullptr) {
    constexpr double inflexion = 0.35, start = 0.5, p1 = start * inflexion, p2 = 1 - 1.0 * (1 - inflexion);
    const double power = std::log(0.78) / std::log(0.9), pull = 9.80665 * 39.37 * 160 * 0.84;
    const double l = std::log(inflexion * std::abs(velocity) / (0.015 * pull));
    const double duration = std::exp(l / (power - 1)), distance = 0.015 * pull * std::exp(power / (power - 1) * l);
    if (length)
        *length = duration;
    const double alpha = std::min(1.0, seconds / duration);
    double low = 0, high = 1, x = 0;
    for (int i = 0; i < 60; ++i) {
        x = low + (high - low) / 2;
        const double coef = 3 * x * (1 - x), tx = coef * ((1 - x) * p1 + x * p2) + x * x * x;
        (tx > alpha ? high : low) = x;
    }
    return distance * (3 * x * (1 - x) * ((1 - x) * start + x) + x * x * x);
}

} // namespace

class TouchTests : public QObject {
    Q_OBJECT

    QPointingDevice *m_finger = nullptr;
    QElapsedTimer m_clock;
    std::unique_ptr<QQuickView> m_view;
    QQuickItem *m_page = nullptr, *m_row = nullptr;

    double y() const { return m_page->property("contentY").toDouble(); }
    double x() const { return m_row->property("contentX").toDouble(); }
    bool moving(QQuickItem *list) const { return list->property("moving").toBool(); }

    // The finger, at a time of its own: a test's timers are not exact.
    void finger(QEventPoint::State state, QPoint at, qint64 ms) {
        while (m_clock.elapsed() < ms)
            QTest::qWait(1);
        QWindowSystemInterface::TouchPoint point;
        point.id = 1;
        point.state = state;
        point.area = QRectF(m_view->mapToGlobal(at) - QPoint(4, 4), QSizeF(8, 8));
        QWindowSystemInterface::handleTouchEvent(m_view.get(), ulong(ms), m_finger, {point});
        QCoreApplication::processEvents();
    }
    // A swipe of `steps` moves, 10 ms apart, lifted `held` ms later.
    void swipe(QPoint from, QPoint step, int steps = 10, int held = 5) {
        const auto start = m_clock.elapsed() + 1;
        finger(QEventPoint::Pressed, from, start);
        for (int i = 1; i <= steps; ++i)
            finger(QEventPoint::Updated, from + step * i, start + i * 10);
        finger(QEventPoint::Released, from + step * steps, start + steps * 10 + held);
    }

private slots:
    void initTestCase() {
        QQuickWindow::setGraphicsApi(QSGRendererInterface::Software);
        QGuiApplication::styleHints()->setStartDragDistance(8);
        m_finger = QTest::createTouchDevice();
        touch::install(qGuiApp);
        m_clock.start();
    }
    void init() {
        m_view = std::make_unique<QQuickView>();
        QQmlComponent page(m_view->engine());
        page.setData(kPage, QUrl());
        m_page = qobject_cast<QQuickItem *>(page.create());
        QVERIFY2(m_page, qPrintable(page.errorString()));
        m_row = m_page->property("row").value<QQuickItem *>();
        m_view->setContent(QUrl(), nullptr, m_page);
        m_view->resize(400, 800);
        m_view->show();
        QVERIFY(QTest::qWaitForWindowExposed(m_view.get()));
        touch::setFriction(fling::kFriction);
    }
    void cleanup() { m_view.reset(); }

    void androidsOwnCurve() {
        for (double v : {300.0, 1200.0, 4000.0, 8000.0}) {
            double length = 0;
            androidAt(v, 0, &length);
            const fling::Throw run(v, fling::kFriction, false), back(-v, fling::kFriction, false);
            QVERIFY(std::abs(run.seconds() - length) < 1e-6);
            for (int i = 0; i <= 20; ++i) {
                QVERIFY(std::abs(run.at(length * i / 20) - androidAt(v, length * i / 20)) < 0.01);
                QCOMPARE(back.at(length * i / 20), -run.at(length * i / 20));
            }
            // It takes over at the finger's speed.
            QVERIFY(std::abs(run.speedAt(0) - v) < v * 0.001);
        }
        QVERIFY(std::abs(fling::Throw(4000, fling::kFriction, false).distance() - 2158) < 5);
        QVERIFY(std::abs(fling::Throw(4000, fling::kFriction, false).seconds() - 1.54) < 0.01);
    }
    void applesOwnCurve() {
        const fling::Throw run(2000, fling::kFriction, true);
        // 0.998 of the speed is left after each millisecond.
        QVERIFY(std::abs(run.speedAt(0.5) - 2000 * std::pow(0.998, 500)) < 1);
        QVERIFY(std::abs(run.at(run.seconds()) - (2000 - 10) * 0.4995) < 1);
        QVERIFY(std::abs((run.at(0.301) - run.at(0.3)) * 1000 - run.speedAt(0.3)) < 2);
    }
    void fingerSpeeds() {
        const auto path = [](auto place) {
            QList<fling::Sample> out;
            for (int ms = 0; ms <= 160; ms += 8)
                out.append({double(ms), place(ms / 1000.0)});
            return out;
        };
        QVERIFY(std::abs(fling::fingerSpeed(path([](double t) { return 1500 * t; }), 165) - 1500) < 1);
        // Speeding up: as fast as it was at the end (3200), not on average.
        QVERIFY(std::abs(fling::fingerSpeed(path([](double t) { return 10000 * t * t; }), 165) - 3200) < 5);
        QCOMPARE(fling::fingerSpeed(path([](double t) { return 1500 * t; }), 210), 0.0);
        QCOMPARE(fling::fingerSpeed({}, 0), 0.0);
        QCOMPARE(fling::fingerSpeed({{0, 0}}, 1), 0.0);
        QVERIFY(std::abs(fling::fingerSpeed({{0, 0}, {10, 20}}, 12) - 2000) < 1);
        // Held still, then thrown: what came before the wait does not count.
        QVERIFY(std::abs(fling::fingerSpeed({{0, 0}, {10, 90}, {80, 90}, {88, 98}, {96, 106}, {104, 114}}, 105) - 1000) < 1);
    }
    void systemsSpeed() {
        QCOMPARE(fling::closer(2700, 3100), 3100.0);
        QCOMPARE(fling::closer(-2700, -3100), -3100.0);
        // None known, another way, or far off: another finger's.
        QCOMPARE(fling::closer(2700, 0), 2700.0);
        QCOMPARE(fling::closer(2700, -3100), 2700.0);
        QCOMPARE(fling::closer(500, 3100), 500.0);
        QCOMPARE(fling::closer(3100, 500), 3100.0);
        QCOMPARE(fling::closer(0, 3100), 0.0);
    }

    void thrown() {
        m_page->setProperty("contentY", 1000);
        QElapsedTimer clock;
        swipe({200, 700}, {0, -20});
        clock.start();
        const double let = y();
        QTRY_VERIFY(m_page->property("flicking").toBool());
        QTRY_VERIFY_WITH_TIMEOUT(!moving(m_page), 6000);
        const double seconds = clock.elapsed() / 1000.0, gone = y() - let;
        // 2000 a second. (Some of it may have gone by before `let`.)
        const double whole = fling::Throw(2000, fling::kFriction, false).distance();
        QVERIFY2(gone > whole * 0.7 && gone < whole * 1.1, qPrintable(QStringLiteral("%1 of %2").arg(gone).arg(whole)));
        QCOMPARE(y(), std::round(y()));
        double length = 0;
        androidAt(2000, 0, &length);
        QVERIFY2(std::abs(seconds - length) < 0.35, qPrintable(QStringLiteral("%1 in %2 s, Android %3 s").arg(gone).arg(seconds).arg(length)));
    }
    void slowOnesStop() {
        m_page->setProperty("contentY", 1000);
        // Held still before it lifts.
        swipe({200, 600}, {0, -12}, 10, 120);
        QTest::qWait(150);
        QVERIFY2(std::abs(y() - (1000 + 120 - 8)) <= 1, qPrintable(QString::number(y())));
        QVERIFY(!moving(m_page));
    }
    void aTouchStopsIt() {
        m_page->setProperty("contentY", 1000);
        swipe({200, 700}, {0, -30});
        QTRY_VERIFY(m_page->property("flicking").toBool());
        QTest::qWait(150);
        finger(QEventPoint::Pressed, {200, 400}, m_clock.elapsed());
        const double at = y();
        QTest::qWait(200);
        QCOMPARE(y(), at);
        finger(QEventPoint::Released, {200, 400}, m_clock.elapsed());
        QTRY_VERIFY(!moving(m_page));
        QVERIFY(std::abs(y() - at) <= 1);
    }
    void endsAtTheEnd() {
        m_page->setProperty("contentY", 500);
        swipe({200, 100}, {0, 40});
        QTRY_VERIFY_WITH_TIMEOUT(y() == 0 && !moving(m_page), 4000);
    }
    void goesOnAsTheListGrows() {
        // 200 rows end at 19200.
        m_page->setProperty("contentY", 18000);
        swipe({200, 700}, {0, -40});
        QTRY_VERIFY_WITH_TIMEOUT(y() > 18700, 2000);
        QMetaObject::invokeMethod(m_page, "add", QVariant(100));
        QTRY_VERIFY_WITH_TIMEOUT(!moving(m_page), 6000);
        QVERIFY2(y() > 19400, qPrintable(QString::number(y())));
    }
    void addsUpOrNot_data() {
        QTest::addColumn<bool>("allowed");
        QTest::newRow("a list") << true;
        QTest::newRow("a comic") << false;
    }
    void addsUpOrNot() {
        QFETCH(bool, allowed);
        QQmlComponent keep(m_view->engine());
        keep.setData("import QtQuick; ListView { width: 400; height: 800; model: 900; readonly property bool flingsAddUp: false; "
                     "delegate: Item { width: 400; height: 100 } }", QUrl());
        if (!allowed) {
            auto *strip = qobject_cast<QQuickItem *>(keep.create());
            strip->setParentItem(m_page);
            strip->setZ(5);
            strip->setParent(m_page);
            m_page = strip;
        }
        m_page->setProperty("contentY", 1000);
        const auto distance = [this] {
            const double from = y();
            QTest::qWaitFor([this] { return m_page->property("flicking").toBool(); }, 200);
            return QTest::qWaitFor([this] { return !moving(m_page); }, 8000) ? y() - from : 0;
        };
        swipe({200, 700}, {0, -20});
        const double once = distance();
        for (int i = 0; i < 2; ++i) {
            swipe({200, 700}, {0, -20});
            QTest::qWait(50);
        }
        swipe({200, 700}, {0, -20});
        const double thrice = distance();
        QVERIFY2(once > 200, qPrintable(QString::number(once)));
        QVERIFY2(allowed ? thrice > once * 1.7 : thrice < once * 1.7, qPrintable(QStringLiteral("%1 then %2").arg(once).arg(thrice)));
    }
    void rowsOfTheirOwn() {
        m_row->setProperty("maximumFlickVelocity", 1);
        swipe({350, 400}, {-20, 0});
        const double at = x();
        // Under the finger, but for the slop.
        QVERIFY2(std::abs(at - (200 - 8)) <= 1, qPrintable(QString::number(at)));
        QTest::qWait(200);
        QVERIFY(std::abs(x() - at) < 5);
    }
    void theWayTheFingerGoes_data() {
        QTest::addColumn<QPoint>("step");
        QTest::addColumn<bool>("up");
        QTest::newRow("up the page, a little sideways") << QPoint(-12, -30) << true;
        QTest::newRow("along the row, a little upwards") << QPoint(-30, -12) << false;
        QTest::newRow("straight up") << QPoint(0, -30) << true;
        QTest::newRow("straight along") << QPoint(-30, 0) << false;
    }
    void theWayTheFingerGoes() {
        QFETCH(QPoint, step);
        QFETCH(bool, up);
        swipe({380, 480}, step, 8);
        QTRY_VERIFY(!moving(m_page) && !moving(m_row));
        QVERIFY2(up ? y() > 100 && x() == 0 : x() > 100 && y() == 0, qPrintable(QStringLiteral("%1 down, %2 along").arg(y()).arg(x())));
    }
};

QTEST_MAIN(TouchTests)
#include "tst_touch.moc"
