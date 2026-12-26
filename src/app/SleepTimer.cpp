#include "SleepTimer.h"

#include <QDateTime>

#include <algorithm>
#include <chrono>

namespace sc {

SleepTimer::SleepTimer(QObject *parent) : QObject(parent) {
    m_end.setSingleShot(true);
    connect(&m_end, &QTimer::timeout, this, [this] {
        set(0);
        emit over();
    });
}

void SleepTimer::set(int minutes) {
    m_minutes = minutes;
    m_left = minutes > 0 ? qint64(minutes) * 60000 : 0;
    m_since.start();
    if (m_running && m_left > 0)
        m_end.start(std::chrono::milliseconds(m_left));
    else
        m_end.stop();
    emit changed();
}

void SleepTimer::setRunning(bool running) {
    if (running == m_running)
        return;
    m_left = left();
    m_running = running;
    m_since.start();
    if (m_minutes <= 0)
        return;
    if (running)
        m_end.start(std::chrono::milliseconds(m_left));
    else
        m_end.stop();
    emit changed();
}

QString SleepTimer::mode() const {
    return m_minutes > 0 ? QStringLiteral("minutes") : m_minutes < 0 ? QStringLiteral("chapter") : QStringLiteral("off");
}

qint64 SleepTimer::left() const {
    return m_minutes <= 0 ? 0 : std::max<qint64>(0, m_left - (m_running ? m_since.elapsed() : 0));
}

qint64 SleepTimer::endsAt() const { return m_minutes > 0 ? QDateTime::currentMSecsSinceEpoch() + left() : 0; }

} // namespace sc
