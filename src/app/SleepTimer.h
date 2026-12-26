#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QString>
#include <QTimer>

namespace sc {

// Stops what is being listened to after so many minutes, or at the end of
// its chapter. Its clock runs only while there is something to hear: a pause
// stops it too.
class SleepTimer : public QObject {
    Q_OBJECT

public:
    explicit SleepTimer(QObject *parent = nullptr);

    // minutes > 0; -1: at the end of the chapter; 0: off.
    void set(int minutes);
    // It plays now, or no longer.
    void setRunning(bool running);
    // "off", "minutes" or "chapter".
    QString mode() const;
    bool atChapterEnd() const { return m_minutes < 0; }
    // Of the minutes, in milliseconds.
    qint64 left() const;
    // When that is, if it plays on (ms since 1970); 0 without minutes.
    qint64 endsAt() const;

signals:
    void changed();
    // The minutes are over (it is off again).
    void over();

private:
    int m_minutes = 0;
    bool m_running = false;
    qint64 m_left = 0; // when the clock last started or stopped
    QElapsedTimer m_since;
    QTimer m_end;
};

} // namespace sc
