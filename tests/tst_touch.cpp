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

// The comic reader's strip in small: a tap shows its controls, two fingers
// zoom it.
constexpr auto kStrip = R"(
import QtQuick
import QtQuick.Templates as T
ListView {
    id: strip
    width: 400; height: 800
    z: 5
    model: 60
    boundsBehavior: Flickable.StopAtBounds
    property int taps: 0
    property int pinches: 0
    property bool idle: false
    property int buttons: 0
    delegate: Rectangle { width: 400; height: 300; color: index % 2 ? "#222" : "#444" }
    TapHandler { onSingleTapped: strip.taps++; onDoubleTapped: strip.taps++; onLongPressed: strip.taps++ }
    PinchHandler {
        target: null
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        dragThreshold: strip.idle ? 30000 : Application.styleHints.startDragDistance
        onActiveChanged: if (active) strip.pinches++
    }
    // A bar over it, with a button.
    Item {
        parent: strip.parent
        y: 740; width: 400; height: 60; z: 9
        T.AbstractButton { width: 400; height: 60; onClicked: strip.buttons++ }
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
    // Two of them: where each is, and what it does.
    struct Tip {
        int id;
        QEventPoint::State state;
        QPoint at;
    };
    void fingers(const QList<Tip> &tips, qint64 ms) {
        while (m_clock.elapsed() < ms)
            QTest::qWait(1);
        send(tips, ms);
        QCoreApplication::processEvents();
    }
    void send(const QList<Tip> &tips, qint64 ms) {
        QList<QWindowSystemInterface::TouchPoint> points;
        for (const auto &tip : tips) {
            QWindowSystemInterface::TouchPoint point;
            point.id = tip.id;
            point.state = tip.state;
            point.area = QRectF(m_view->mapToGlobal(tip.at) - QPoint(4, 4), QSizeF(8, 8));
            points.append(point);
        }
        QWindowSystemInterface::handleTouchEvent(m_view.get(), ulong(ms), m_finger, points);
    }
    // A strip on the page, scrolled by a finger that then rests at (200, 400).
    QQuickItem *restingOnStrip() {
        QQmlComponent component(m_view->engine());
        component.setData(kStrip, QUrl());
        auto *strip = qobject_cast<QQuickItem *>(component.create());
        if (!strip)
            return nullptr;
        strip->setParentItem(m_page);
        strip->setParent(m_page);
        strip->setProperty("contentY", 3000);
        touch::whenFingersChange(strip, [strip] { strip->setProperty("idle", touch::fingers().idle); });
        const auto start = m_clock.elapsed() + 1;
        finger(QEventPoint::Pressed, {200, 600}, start);
        for (int i = 1; i <= 10; ++i)
            finger(QEventPoint::Updated, {200, 600 - i * 20}, start + i * 10);
        // The last moves arrive with the next frame, which a busy computer
        // draws late: at rest once they are all in (200, less the 8 that
        // make it a drag).
        const auto there = [strip] { return strip->property("contentY").toDouble() >= 3190; };
        if (!QTest::qWaitFor(there, 3000))
            qWarning("the strip stayed at %f", strip->property("contentY").toDouble());
        QTest::qWait(60);
        return strip;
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
    // #73: the hand around the phone touches the glass too. Beside a finger
    // that scrolled and rests, that is neither a tap nor a pinch.
    void theHandAroundIt_data() {
        QTest::addColumn<QPoint>("at");
        QTest::newRow("the thumb's own side") << QPoint(380, 500);
        QTest::newRow("low") << QPoint(385, 700);
        QTest::newRow("high") << QPoint(385, 120);
        QTest::newRow("the fingertips' side") << QPoint(12, 300);
        QTest::newRow("beside it") << QPoint(250, 430);
    }
    void theHandAroundIt() {
        QFETCH(QPoint, at);
        const QPoint hand = at;
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        const auto count = [strip] { return QStringLiteral("%1 taps, %2 pinches").arg(strip->property("taps").toInt()).arg(strip->property("pinches").toInt()); };
        const double from = strip->property("contentY").toDouble();
        QVERIFY(from > 3100);
        using P = QEventPoint;
        for (int i = 0; i < 3; ++i) {
            const auto now = m_clock.elapsed() + 1;
            fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, hand}}, now);
            // (Still at first, then pressed on a little.)
            const QPoint by(-4 * i, 5 * i);
            if (i > 0) {
                fingers({{1, P::Stationary, {200, 400}}, {2, P::Updated, hand + by / 2}}, now + 30);
                fingers({{1, P::Updated, {200, 401}}, {2, P::Updated, hand + by}}, now + 60);
            }
            fingers({{1, P::Stationary, {200, 401}}, {2, P::Released, hand + by}}, now + 80);
            fingers({{1, P::Updated, {200, 400}}}, now + 100);
        }
        QTest::qWait(500);
        QCOMPARE(count(), QStringLiteral("0 taps, 0 pinches"));
        // The finger still scrolls it.
        const auto now = m_clock.elapsed() + 1;
        for (int i = 1; i <= 5; ++i)
            fingers({{1, P::Updated, {200, 400 - i * 20}}}, now + i * 10);
        QTRY_VERIFY2(std::abs(strip->property("contentY").toDouble() - from - 100) < 3, qPrintable(QString::number(strip->property("contentY").toDouble() - from)));
        finger(P::Released, {200, 300}, now + 200);
        QTest::qWait(500);
        QCOMPARE(strip->property("taps").toInt(), 0);
        // And a tap is one again.
        finger(P::Pressed, {200, 300}, m_clock.elapsed() + 1);
        finger(P::Released, {200, 300}, m_clock.elapsed() + 40);
        QTRY_COMPARE(strip->property("taps").toInt(), 1);
    }
    // The hand is gone again before the next picture is drawn: Qt keeps what
    // moved until then, and hands it on with the lift.
    void theHandGoneAtOnce() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        for (int i = 0; i < 3; ++i) {
            const auto now = m_clock.elapsed() + 1;
            fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, {385, 700}}}, now);
            send({{1, P::Updated, {200, 401}}, {2, P::Updated, {381, 705}}}, now + 20);
            send({{1, P::Stationary, {200, 401}}, {2, P::Released, {381, 705}}}, now + 20);
            fingers({{1, P::Updated, {200, 400}}}, now + 40);
        }
        QTest::qWait(100);
        QCOMPARE(strip->property("pinches").toInt(), 0);
        QCOMPARE(strip->property("taps").toInt(), 0);
        finger(P::Released, {200, 400}, m_clock.elapsed() + 1);
    }
    // A thumb that rests is lost by the screen for a moment and found again,
    // or taken for two: no taps either.
    void theThumbLostAndFound() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        auto now = m_clock.elapsed() + 1;
        for (int i = 0; i < 4; ++i) {
            finger(P::Released, {200, 400 + i}, now);
            finger(P::Pressed, {201, 401 + i}, now + 40);
            now += 200;
        }
        QTest::qWait(100);
        QCOMPARE(strip->property("taps").toInt(), 0);
        // (Taken for two, one after the other.)
        now = m_clock.elapsed() + 1;
        fingers({{1, P::Stationary, {201, 404}}, {2, P::Pressed, {206, 412}}}, now);
        fingers({{1, P::Released, {201, 404}}, {2, P::Stationary, {206, 412}}}, now + 30);
        fingers({{1, P::Pressed, {200, 402}}, {2, P::Stationary, {206, 412}}}, now + 200);
        fingers({{1, P::Released, {200, 402}}, {2, P::Stationary, {206, 412}}}, now + 260);
        fingers({{2, P::Released, {206, 412}}}, now + 300);
        QTest::qWait(500);
        QCOMPARE(strip->property("taps").toInt(), 0);
        QCOMPARE(strip->property("pinches").toInt(), 0);
        // Up for good, then a tap at the same place.
        now = m_clock.elapsed() + 1;
        finger(P::Pressed, {206, 412}, now);
        finger(P::Released, {206, 412}, now + 50);
        QTRY_COMPARE(strip->property("taps").toInt(), 1);
    }
    // Two fingers that do move apart zoom, though one scrolled before.
    void aPinchAfterAScroll() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        const auto now = m_clock.elapsed() + 1;
        fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, {260, 500}}}, now);
        for (int i = 1; i <= 8; ++i)
            fingers({{1, P::Updated, {200, 400 - i * 8}}, {2, P::Updated, {260, 500 + i * 10}}}, now + i * 10);
        QCOMPARE(strip->property("pinches").toInt(), 1);
        fingers({{1, P::Released, {200, 336}}, {2, P::Released, {260, 580}}}, now + 120);
        QTest::qWait(400);
        QCOMPARE(strip->property("taps").toInt(), 0);
    }
    // Two that come down together do at once.
    void aPinch() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        finger(P::Released, {200, 400}, m_clock.elapsed() + 1);
        QTest::qWait(200);
        const auto now = m_clock.elapsed() + 1;
        finger(P::Pressed, {200, 400}, now);
        fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, {220, 480}}}, now + 10);
        QVERIFY(!touch::fingers().idle);
        for (int i = 1; i <= 4; ++i)
            fingers({{1, P::Updated, {200, 400 - i * 8}}, {2, P::Updated, {220, 480 + i * 8}}}, now + 10 + i * 10);
        QCOMPARE(strip->property("pinches").toInt(), 1);
        fingers({{1, P::Released, {200, 368}}, {2, P::Released, {220, 512}}}, now + 120);
        QTest::qWait(400);
        QCOMPARE(strip->property("taps").toInt(), 0);
    }
    // One finger rests, the other goes slowly up the page, as a list scrolls.
    void aPinchByOneFinger() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        finger(P::Released, {200, 400}, m_clock.elapsed() + 1);
        QTest::qWait(300);
        const auto now = m_clock.elapsed() + 1;
        finger(P::Pressed, {200, 400}, now);
        fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, {240, 560}}}, now + 10);
        for (int i = 1; i <= 20; ++i)
            fingers({{1, P::Updated, {200, 400 - i * 4}}, {2, P::Stationary, {240, 560}}}, now + 10 + i * 10);
        QCOMPARE(strip->property("pinches").toInt(), 1);
        fingers({{1, P::Released, {200, 320}}, {2, P::Released, {240, 560}}}, now + 230);
        QTest::qWait(400);
        QCOMPARE(strip->property("taps").toInt(), 0);
        // And one finger scrolls again.
        const double from = strip->property("contentY").toDouble();
        swipe({200, 600}, {0, -20});
        QTRY_VERIFY(strip->property("contentY").toDouble() > from + 150);
    }
    // A button elsewhere can be pressed meanwhile.
    void aButtonMeanwhile() {
        auto *strip = restingOnStrip();
        QVERIFY(strip);
        using P = QEventPoint;
        const auto now = m_clock.elapsed() + 1;
        fingers({{1, P::Stationary, {200, 400}}, {2, P::Pressed, {300, 770}}}, now);
        fingers({{1, P::Stationary, {200, 400}}, {2, P::Released, {300, 770}}}, now + 60);
        QCOMPARE(strip->property("buttons").toInt(), 1);
        QCOMPARE(strip->property("taps").toInt(), 0);
        QVERIFY(touch::fingers().several);
        finger(P::Released, {200, 400}, now + 100);
        finger(P::Pressed, {200, 200}, now + 200);
        QVERIFY(!touch::fingers().several);
        finger(P::Released, {200, 200}, now + 240);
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
