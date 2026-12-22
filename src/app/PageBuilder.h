#pragma once

#include <QBasicTimer>
#include <QElapsedTimer>
#include <QObject>
#include <QQmlEngine>
#include <QString>

namespace sc {

// Builds the page someone is waiting for. While anything moves, Qt gives
// pages being made in the background a third of a frame at a time: 2 ms of
// every 8 on a 120 Hz phone, so 200 ms of work took most of a second behind
// the page's outline. While `active`, this uses the rest of the time between
// frames as well, in pieces of `slice` ms (a frame waits for one at most),
// and carries on for a moment for what the page itself makes later.
class PageBuilder : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(int slice MEMBER m_slice NOTIFY sliceChanged)
    // What is waited for, for the profiler's log.
    Q_PROPERTY(QString place MEMBER m_place NOTIFY placeChanged)

public:
    using QObject::QObject;

    bool active() const { return m_active; }
    void setActive(bool active);

signals:
    void activeChanged();
    void sliceChanged();
    void placeChanged();

protected:
    void timerEvent(QTimerEvent *event) override;

private:
    bool m_active = false;
    int m_slice = 3;
    QString m_place;
    QBasicTimer m_timer;
    QElapsedTimer m_clock;
};

} // namespace sc
