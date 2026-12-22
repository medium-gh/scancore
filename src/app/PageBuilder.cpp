#include "PageBuilder.h"

#include "Profiler.h"

#include <QQmlIncubationController>
#include <QTimerEvent>

namespace sc {

namespace {

// After the page shows: its rows further down.
constexpr qint64 kAfterMs = 600;

} // namespace

void PageBuilder::setActive(bool active) {
    if (active == m_active)
        return;
    m_active = active;
    if (!active && Profiler::enabled())
        qInfo("profile: %-34s shown after %lld ms", qPrintable(m_place), m_clock.elapsed());
    m_clock.start();
    if (active)
        m_timer.start(1, Qt::PreciseTimer, this);
    emit activeChanged();
}

void PageBuilder::timerEvent(QTimerEvent *event) {
    if (event->timerId() != m_timer.timerId())
        return QObject::timerEvent(event);
    if (!m_active && m_clock.elapsed() > kAfterMs)
        return m_timer.stop();
    const auto *engine = qmlEngine(this);
    auto *controller = engine ? engine->incubationController() : nullptr;
    if (controller && controller->incubatingObjectCount() > 0)
        controller->incubateFor(m_slice);
}

} // namespace sc
