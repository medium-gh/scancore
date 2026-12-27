#include "Touch.h"

#include "core/Fling.h"

#include <QElapsedTimer>
#include <QGuiApplication>
#include <QHash>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QStyleHints>
#include <QTouchEvent>

#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif

#ifdef SCANCORE_QUICK_PRIVATE
#include <private/qquickflickable_p.h>
#include <private/qquickflickable_p_p.h>
#endif

#include <algorithm>
#include <cmath>

namespace sc::touch {

namespace {

double g_friction = fling::kFriction;

Fingers g_fingers;
QList<std::pair<QPointer<QObject>, std::function<void()>>> g_told;

bool isList(const QQuickItem *item) { return item && item->inherits("QQuickFlickable"); }

// Whether a list (Flickable, ListView, GridView…) scrolls that way.
bool scrolls(const QQuickItem *list, bool vertical) {
    if (!list->property("interactive").toBool())
        return false;
    // Flickable.AutoFlickDirection 0, HorizontalFlick 1, VerticalFlick 2,
    // HorizontalAndVerticalFlick 3.
    const int direction = list->property("flickableDirection").toInt();
    return vertical ? (direction == 2 || direction == 3 || (direction == 0 && list->property("contentHeight").toReal() > list->height()))
                    : (direction == 1 || direction == 3 || (direction == 0 && list->property("contentWidth").toReal() > list->width()));
}

QQuickItem *scrollerFor(const QQuickItem *item, bool vertical) {
    for (auto *p = item ? item->parentItem() : nullptr; p; p = p->parentItem())
        if (isList(p) && scrolls(p, vertical))
            return p;
    return nullptr;
}

// A button there, that can be pressed.
bool buttonAt(const QQuickItem *item, QPointF scene) {
    if (!item->isVisible() || !item->isEnabled() || item->opacity() < 0.01)
        return false;
    const bool on = item->contains(item->mapFromScene(scene));
    if (on && item->inherits("QQuickAbstractButton"))
        return true;
    if (!on && item->clip())
        return false;
    const auto children = item->childItems();
    return std::any_of(children.begin(), children.end(), [scene](const QQuickItem *child) { return buttonAt(child, scene); });
}
// One that lies over a list (a bar, not the list's own rows).
bool buttonAbove(const QQuickItem *list, QPointF scene) {
    for (const auto *below = list; const auto *parent = below->parentItem(); below = parent) {
        bool after = false;
        for (const auto *item : parent->childItems()) {
            if (item == below)
                after = true;
            else if ((item->z() > below->z() || (item->z() == below->z() && after)) && buttonAt(item, scene))
                return true;
        }
    }
    return false;
}

#ifdef SCANCORE_QUICK_PRIVATE
// How far a list goes: protected in Flickable.
struct Ends : QQuickFlickable {
    static qreal top(const QQuickFlickable *list) { return (list->*(&Ends::minYExtent))(); }
    static qreal bottom(const QQuickFlickable *list) { return (list->*(&Ends::maxYExtent))(); }
    static qreal left(const QQuickFlickable *list) { return (list->*(&Ends::minXExtent))(); }
    static qreal right(const QQuickFlickable *list) { return (list->*(&Ends::maxXExtent))(); }
};

// One list gliding. Qt starts it and ends it (a touch stops it, `flicking`
// and `moving` say so); where the list is in between comes from here, by the
// clock. Qt's own fling brakes evenly, so it stops short instead of running
// out, and it stands still for a frame when the finger lifts.
class Glide : public QObject {
public:
    // `speed`: contentX and contentY a second; `since`: seconds since the
    // finger was where the list is.
    static void start(QQuickFlickable *list, QPointF speed, double since) {
        delete running().value(list);
        auto *glide = new Glide(list, since);
        // (Qt's speeds point the other way.)
        list->flick(-speed.x(), -speed.y());
        const bool across = glide->take(glide->m_x, speed.x());
        const bool down = glide->take(glide->m_y, speed.y());
        if (!across && !down) {
            delete glide;
            return;
        }
        connect(&glide->d->timeline, &QQuickTimeLine::updated, glide, [glide] { glide->move(); });
        connect(list, &QQuickFlickable::flickEnded, glide, [glide] { glide->stopped(); });
        glide->move();
    }
    static QPointF speedOf(QQuickFlickable *list) {
        const auto *glide = running().value(list);
        return glide ? QPointF(glide->m_x.speed(glide->time()), glide->m_y.speed(glide->time())) : QPointF();
    }
    ~Glide() override { forget(); }

private:
    struct Axis {
        fling::Throw run;
        double from = 0, last = 0, stretch = 1;
        bool on = false, vertical = false;
        double speed(double t) const { return on ? run.speedAt(t) : 0; }
    };

    Glide(QQuickFlickable *list, double since) : QObject(list), m_list(list), d(QQuickFlickablePrivate::get(list)), m_since(since) {
        m_y.vertical = true;
        m_clock.start();
        running().insert(list, this);
    }
    static QHash<QQuickFlickable *, Glide *> &running() {
        static QHash<QQuickFlickable *, Glide *> all;
        return all;
    }
    void forget() {
        if (running().value(m_list) == this)
            running().remove(m_list);
    }
    double time() const { return m_since + m_clock.nsecsElapsed() / 1e9; }
    QQuickFlickablePrivate::AxisData &data(const Axis &axis) const { return axis.vertical ? d->vData : d->hData; }

    bool take(Axis &axis, double speed) {
        auto &data = this->data(axis);
        if (speed == 0 || !data.flicking)
            return false;
        axis.run = fling::Throw(speed, g_friction,
#ifdef Q_OS_IOS
                                true
#else
                                false
#endif
        );
        axis.from = axis.last = data.move.value();
        axis.on = true;
        // To a whole pixel, where Qt would put it in the end.
        const double end = axis.from - axis.run.at(axis.run.seconds());
        if (const double whole = std::round(end); whole != axis.from && end != axis.from)
            axis.stretch = (whole - axis.from) / (end - axis.from);
        // Should Qt have to go on by itself, about as far.
        m_list->setFlickDeceleration(std::max(1.0, speed * speed / (2 * axis.run.distance())));
        d->resetTimeline(data);
        d->timeline.pause(data.move, int(axis.run.seconds() * 1000) + 2000);
        return true;
    }

    void move() {
        const QPointer<Glide> self(this);
        const double t = time();
        for (auto *axis : {&m_x, &m_y}) {
            if (!axis->on)
                continue;
            auto &data = this->data(*axis);
            // Moved by something else (or a finger is back on it).
            if (d->pressed || data.move.value() != axis->last) {
                axis->on = false;
                continue;
            }
            const double first = axis->vertical ? Ends::top(m_list) : Ends::left(m_list);
            const double end = std::min(first, axis->vertical ? Ends::bottom(m_list) : Ends::right(m_list));
            const double gone = axis->run.at(t) * axis->stretch;
            const double to = std::clamp(axis->from - gone, end, first);
            const bool done = t >= axis->run.seconds() || (gone > 0 ? to <= end : to >= first);
            // Where Qt thinks it is going: it starts a fling of its own when
            // the list has grown since.
            data.flickTarget = gone > 0 ? end : first;
            axis->last = to;
            data.move.setValue(to);
            if (!self)
                return;
            if (done && axis->on) {
                axis->on = false;
                d->resetTimeline(data);
                axis->vertical ? d->fixupY() : d->fixupX();
                if (!self)
                    return;
            }
        }
        if (!m_x.on && !m_y.on)
            finish();
    }
    void stopped() {
        // Stopped to be set going again further on (a novel's next chapter):
        // it brakes over what was left.
        const auto &axis = m_y.on ? m_y : m_x;
        const double t = time(), speed = axis.speed(t), left = std::abs(axis.run.at(axis.run.seconds()) - axis.run.at(t));
        if (axis.on && speed != 0 && left > 1)
            m_list->setFlickDeceleration(std::max(1.0, speed * speed / (2 * left)));
        finish();
    }
    void finish() {
        m_x.on = m_y.on = false;
        forget();
        disconnect(&d->timeline, nullptr, this, nullptr);
        disconnect(m_list, nullptr, this, nullptr);
        deleteLater();
    }

    QQuickFlickable *m_list;
    QQuickFlickablePrivate *d;
    Axis m_x, m_y;
    QElapsedTimer m_clock;
    double m_since;
};
#endif

class Touches : public QObject {
public:
    using QObject::QObject;

protected:
    bool eventFilter(QObject *watched, QEvent *event) override {
        const auto type = event->type();
        // A mouse, after fingers.
        if (type == QEvent::MouseButtonPress && m_tips.isEmpty() && static_cast<QMouseEvent *>(event)->source() == Qt::MouseEventNotSynthesized)
            tell({});
        if ((type != QEvent::TouchBegin && type != QEvent::TouchUpdate && type != QEvent::TouchEnd && type != QEvent::TouchCancel) ||
            !qobject_cast<QQuickWindow *>(watched))
            return false;
        auto *touch = static_cast<QTouchEvent *>(event);
        const int slop = QGuiApplication::styleHints()->startDragDistance();
        count(touch, slop);
        if (type == QEvent::TouchCancel || touch->pointCount() != 1) {
            m_path.clear();
            return false;
        }
        const auto &point = touch->point(0);
        if (type == QEvent::TouchBegin || point.id() != m_point)
            begin(point, double(touch->timestamp()));
        const auto moved = point.globalPosition() - point.globalPressPosition();
        if (type != QEvent::TouchBegin)
            follow(touch, slop);
        if (type == QEvent::TouchEnd)
            letGo(touch, moved, slop);
        else
            m_path.append({double(touch->timestamp()), point.scenePosition()});
        if (type == QEvent::TouchBegin || (std::abs(moved.x()) <= slop && std::abs(moved.y()) <= slop))
            return false;
        // The list that scrolls the way the finger went takes the touch:
        // from a control or row under it, which lets go without acting (not
        // from a slider being dragged or anything else that keeps it), and
        // from a list that only scrolls the other way.
        auto *holder = qobject_cast<QQuickItem *>(touch->exclusiveGrabber(point));
        const bool vertical = std::abs(moved.y()) >= std::abs(moved.x());
        m_scrolled = true;
        if (isList(holder))
            m_list = holder;
        if (!holder || holder->keepTouchGrab() || holder->keepMouseGrab() || (isList(holder) && scrolls(holder, vertical)))
            return false;
        if (auto *list = scrollerFor(holder, vertical)) {
            touch->setExclusiveGrabber(point, list);
            m_list = list;
        }
        return false;
    }

private:
    struct Place {
        double ms;
        QPointF at;
    };

    struct Tip {
        int id;
        QPointF at;
    };

    // How many fingers there are, and whether the others mean anything. A
    // thumb resting on a page it has scrolled is not alone on the glass: the
    // hand around the phone touches it too, and the screen loses the thumb
    // for a moment or takes it for two. Qt took each of these for a tap or,
    // as the thumb is far from where it came down, for a pinch (#73).
    void count(QTouchEvent *touch, int slop) {
        const auto type = touch->type();
        const double now = double(touch->timestamp());
        if (type == QEvent::TouchCancel) {
            m_tips.clear();
            m_scrolled = false;
            m_list = nullptr;
            tell({});
            return;
        }
        Fingers next = g_fingers;
        bool changed = false;
        if (type == QEvent::TouchBegin) {
            // The same finger again, sooner than one can tap.
            const auto from = touch->point(0).globalPosition() - m_upAt;
            const bool again = m_scrolled && now - m_up < 130 && std::hypot(from.x(), from.y()) < 4 * slop;
            if (!again) {
                m_scrolled = false;
                m_list = nullptr;
            }
            m_tips.clear();
            next = {again, false};
        }
        for (const auto &point : touch->points()) {
            if (point.state() == QEventPoint::Pressed) {
                m_tips.append(Tip{point.id(), {}});
                changed = true;
                // The list's own: no row or page under it takes it for a tap.
                // (A button over the list can be pressed all the same.)
                if (const auto at = point.scenePosition(); m_scrolled && m_list && m_list->isVisible()
                    && m_list->contains(m_list->mapFromScene(at)) && !buttonAbove(m_list, at))
                    touch->setExclusiveGrabber(point, m_list);
            } else if (point.state() == QEventPoint::Released) {
                m_tips.removeIf([&](const Tip &tip) { return tip.id == point.id(); });
                changed = true;
                m_up = now;
                m_upAt = point.globalPosition();
            }
        }
        const auto place = [touch](const Tip &tip) {
            const auto *point = touch->pointById(tip.id);
            return point ? point->globalPosition() : tip.at;
        };
        if (changed) {
            for (auto &tip : m_tips)
                tip.at = place(tip);
            // With one left it stays as it was: Qt hands on what the two
            // moved only with the next picture, after the lift.
            if (m_tips.size() > 1)
                next = {true, m_scrolled};
        } else if (next.idle && m_tips.size() > 1) {
            // One that came later moves by itself, and away from the first
            // or towards it, not right beside it (Android asks for 27 mm
            // between the two; this is 16).
            const auto apart = [](QPointF a, QPointF b) { return std::hypot(a.x() - b.x(), a.y() - b.y()); };
            const auto first = place(m_tips.first());
            for (int i = 1; i < m_tips.size(); ++i) {
                const auto to = place(m_tips[i]);
                const double span = apart(first, to);
                if (apart(to, m_tips[i].at) > 3 * slop && std::abs(span - apart(m_tips.first().at, m_tips[i].at)) > 3 * slop && span > 100)
                    next.idle = false;
            }
        }
        tell(next);
        if (type == QEvent::TouchUpdate && !next.idle && m_tips.size() > 1)
            leaveToZoom(touch);
    }
    // Since Qt 6.11 a list that scrolls keeps two fingers as well, and a zoom
    // in it (FingerZoom) never sees them: the list lets go, as it used to.
    static void leaveToZoom(QTouchEvent *touch) {
#ifdef SCANCORE_QUICK_PRIVATE
        const auto points = touch->points();
        for (const auto &point : points) {
            auto *list = qobject_cast<QQuickFlickable *>(qobject_cast<QQuickItem *>(touch->exclusiveGrabber(point)));
            if (!list || !zoomed(list))
                continue;
            touch->setExclusiveGrabber(point, nullptr);
            // Nor by what it sees of them on their way to the zoom.
            auto *d = QQuickFlickablePrivate::get(list);
            d->cancelInteraction();
            d->lastPosTime = -1;
        }
#else
        Q_UNUSED(touch)
#endif
    }
    static bool zoomed(const QQuickItem *list) {
        for (const auto *item = list->property("contentItem").value<QQuickItem *>(); item; item = item->parentItem())
            for (const auto *child : item->children())
                if (child->inherits("QQuickPinchHandler") && child->property("enabled").toBool())
                    return true;
        return false;
    }
    static void tell(Fingers next) {
        if (next.several == g_fingers.several && next.idle == g_fingers.idle)
            return;
        g_fingers = next;
        const auto told = g_told;
        for (const auto &[owner, then] : told)
            if (owner)
                then();
    }

    void begin(const QEventPoint &point, double now) {
        m_point = point.id();
        m_path.clear();
        m_pressed = now;
        m_carried = {};
#ifdef SCANCORE_QUICK_PRIVATE
        if (m_last)
            m_carried = Glide::speedOf(m_last);
#endif
    }

    // Qt's lists stay behind the finger by all it had moved when they took it:
    // a good part of a quick swipe. Android's, by the slop.
    static void follow(QTouchEvent *touch, int slop) {
#ifdef SCANCORE_QUICK_PRIVATE
        auto *list = qobject_cast<QQuickFlickable *>(qobject_cast<QQuickItem *>(touch->exclusiveGrabber(touch->point(0))));
        if (!list || !list->isDragging())
            return;
        auto *d = QQuickFlickablePrivate::get(list);
        for (auto *data : {&d->hData, &d->vData})
            data->dragStartOffset = std::clamp<qreal>(data->dragStartOffset, -slop, slop);
#else
        Q_UNUSED(touch)
        Q_UNUSED(slop)
#endif
    }

#ifdef SCANCORE_QUICK_PRIVATE
    // The finger's speed as the system has it, the way the list scrolls. On
    // Android Qt says where a finger was but not when: the times are those
    // of the events coming in, and hard flicks came out up to a fifth off.
    static QPointF systemSpeed(QQuickFlickable *list) {
#ifdef Q_OS_ANDROID
        const auto answer = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Main", "fingerSpeed", "()[F");
        jfloat pixels[2] = {0, 0};
        QJniEnvironment env;
        if (!answer.isValid() || !list->window())
            return {};
        env->GetFloatArrayRegion(answer.object<jfloatArray>(), 0, 2, pixels);
        if (env.checkAndClearExceptions())
            return {};
        const QPointF speed = QPointF(pixels[0], pixels[1]) / list->window()->devicePixelRatio();
        return list->mapFromScene(QPointF()) - list->mapFromScene(speed);
#else
        Q_UNUSED(list)
        return {};
#endif
    }
#endif

    void letGo(QTouchEvent *touch, QPointF moved, int slop) {
#ifdef SCANCORE_QUICK_PRIVATE
        const auto path = std::exchange(m_path, {});
        auto *list = qobject_cast<QQuickFlickable *>(qobject_cast<QQuickItem *>(touch->exclusiveGrabber(touch->point(0))));
        // Rows with a glide of their own (SnapRow) let Qt throw at 1.
        if (g_friction <= 0 || !list || path.isEmpty() || !list->isInteractive() || list->maximumFlickVelocity() <= 1 ||
            list->property("snapMode").toInt() != 0 || list->property("highlightRangeMode").toInt() == 2)
            return;
        bool down = list->isDraggingVertically(), across = list->isDraggingHorizontally();
        // A flick so short that the list had not begun to move.
        if (!down && !across) {
            const bool vertical = std::abs(moved.y()) >= std::abs(moved.x());
            if (std::max(std::abs(moved.x()), std::abs(moved.y())) <= slop || !scrolls(list, vertical))
                return;
            (vertical ? down : across) = true;
        }
        const double now = double(touch->timestamp());
        QList<fling::Sample> xs, ys;
        for (const auto &place : path) {
            const auto p = list->mapFromScene(place.at);
            xs.append({place.ms, -p.x()});
            ys.append({place.ms, -p.y()});
        }
        const bool addsUp = now - m_pressed < 250 && list == m_last && list->property("flingsAddUp") != false;
        const auto system = systemSpeed(list);
        const auto speed = [&](const QList<fling::Sample> &samples, double exact, double carried) {
            double v = std::clamp(fling::closer(fling::fingerSpeed(samples, now), exact), -fling::kFastest, fling::kFastest);
            // One quick flick after another through a long list: faster and
            // faster, as in Chrome.
            if (addsUp && v * carried > 0 && std::min(std::abs(v), std::abs(carried)) > 1000)
                v = std::clamp(v + carried, -2 * fling::kFastest, 2 * fling::kFastest);
            return std::abs(v) < fling::kSlowest ? 0 : v;
        };
        const QPointF thrown(across ? speed(xs, system.x(), m_carried.x()) : 0, down ? speed(ys, system.y(), m_carried.y()) : 0);
        const double since = std::clamp(now - path.last().ms, 0.0, 40.0) / 1000;
        QElapsedTimer waited;
        waited.start();
        // Once Qt has let go of it too.
        QMetaObject::invokeMethod(
            this,
            [this, list = QPointer<QQuickFlickable>(list), thrown, since, waited] {
                if (!list || list->isDragging() || !list->isInteractive())
                    return;
                if (thrown.isNull()) {
                    if (list->isFlicking())
                        list->cancelFlick();
                    return;
                }
                // Pulled past its end: Qt brings it back.
                const auto *d = QQuickFlickablePrivate::get(list);
                if (d->vData.move.value() > Ends::top(list) + 0.5 || d->hData.move.value() > Ends::left(list) + 0.5)
                    return;
                m_last = list;
                Glide::start(list, thrown, since + waited.nsecsElapsed() / 1e9);
            },
            Qt::QueuedConnection);
#else
        Q_UNUSED(touch)
        Q_UNUSED(moved)
        Q_UNUSED(slop)
        m_path.clear();
#endif
    }

    // The fingers down, the first to come first, and where each was when
    // their number last changed.
    QList<Tip> m_tips;
    // The first of them went past the slop, and the list it scrolled.
    bool m_scrolled = false;
    QPointer<QQuickItem> m_list;
    // Where and when the last one left.
    double m_up = 0;
    QPointF m_upAt;

    QList<Place> m_path;
    int m_point = -1;
    double m_pressed = 0;
    // What was left of the last glide when this finger came down.
    QPointF m_carried;
#ifdef SCANCORE_QUICK_PRIVATE
    QPointer<QQuickFlickable> m_last;
#endif
};

} // namespace

void install(QGuiApplication *app) { app->installEventFilter(new Touches(app)); }

void setFriction(double friction) { g_friction = friction; }

Fingers fingers() { return g_fingers; }

void whenFingersChange(QObject *owner, std::function<void()> then) { g_told.append({owner, std::move(then)}); }

} // namespace sc::touch
