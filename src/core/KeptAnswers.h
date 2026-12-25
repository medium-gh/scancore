#pragma once

#include "Database.h"
#include "Http.h"
#include "Task.h"

#include <QMutex>
#include <QSet>
#include <QWaitCondition>

#include <optional>
#include <utility>

namespace sc {

// While one of these lives, this thread's answers are the ones kept, however
// old, and nobody is asked: what a page shows while it asks again.
class AsKept {
public:
    AsKept() : m_previous(std::exchange(s_now, this)) {}
    ~AsKept() { s_now = m_previous; }
    AsKept(const AsKept &) = delete;
    AsKept &operator=(const AsKept &) = delete;
    static bool now() { return s_now; }
    // Some of it is due to be asked for again.
    bool old() const { return m_old; }
    // Said by work that keeps the age of what it has by itself.
    static void dated() {
        if (s_now)
            s_now->m_old = true;
    }

private:
    friend std::optional<QByteArray> keptAnswer(const QString &key);
    static inline thread_local AsKept *s_now = nullptr;
    AsKept *m_previous;
    bool m_old = false;
};

// The answer kept under `key` while it is fresh; nothing when it has to be
// asked for. Under AsKept one of any age, and an error when there is none.
inline std::optional<QByteArray> keptAnswer(const QString &key) {
    if (auto hit = Database::cacheGet(key))
        return hit;
    if (!AsKept::now())
        return std::nullopt;
    auto old = Database::cacheGet(key, true);
    if (!old)
        throw Error(QStringLiteral("Not kept"), 499);
    AsKept::s_now->m_old = true;
    return old;
}

// For a task's work: hands the page last time's answer (Task::partial), then
// asks. Only the answer when what is kept is still fresh.
template <typename Work>
QVariant keptFirst(const Work &work) {
    try {
        AsKept kept;
        const QVariant value = work();
        if (!kept.old())
            return value;
        Task::report(value);
    } catch (const Error &) {
    }
    return work();
}

// The same thing asked for twice at once (a page wants a show's details, its
// episodes and its title art): the second waits, and finds the first's
// answer kept.
class OneAtATime {
public:
    explicit OneAtATime(const QString &key) : m_key(key) {
        QMutexLocker lock(&s_lock);
        while (s_asking.contains(m_key)) {
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            s_answered.wait(&s_lock, 100);
        }
        s_asking.insert(m_key);
    }
    ~OneAtATime() {
        QMutexLocker lock(&s_lock);
        s_asking.remove(m_key);
        s_answered.wakeAll();
    }
    OneAtATime(const OneAtATime &) = delete;
    OneAtATime &operator=(const OneAtATime &) = delete;

private:
    static inline QMutex s_lock;
    static inline QWaitCondition s_answered;
    static inline QSet<QString> s_asking;
    QString m_key;
};

} // namespace sc
