#pragma once

#include <QCoreApplication>
#include <QMetaObject>
#include <QProcess>
#include <QString>
#include <QStringList>

#include <functional>
#include <thread>
#include <utility>

namespace sc {

// Starts a program on its own (it outlives SCANCORE) without holding up the
// interface: Windows' CreateProcess can take seconds, an antivirus reading
// the file first (an update's installer just downloaded), and the window
// stopped answering meanwhile (#41). `done(started)` runs on the GUI thread.
inline void startProgram(const QString &program, const QStringList &arguments, std::function<void(bool started)> done = {}) {
#if QT_CONFIG(process)
    std::thread([program, arguments, done = std::move(done)] {
        const bool started = QProcess::startDetached(program, arguments);
        if (done)
            QMetaObject::invokeMethod(QCoreApplication::instance(), [done, started] { done(started); }, Qt::QueuedConnection);
    }).detach();
#else
    Q_UNUSED(program)
    Q_UNUSED(arguments)
    if (done)
        done(false);
#endif
}

} // namespace sc
