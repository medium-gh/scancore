#pragma once

#include <QList>
#include <QString>

#include <functional>

// How well each source has worked lately: what came of its last requests for
// content, when one last worked, and where it fails. Shown in Diagnostics.
namespace sc::ext::health {

enum class State { Good, Unsteady, Failing };

struct Health {
    QString key;
    // The last requests, oldest first: '+' answered, '-' failed. At most
    // `Kept`; the same outcome of the same step within a minute is one.
    QString recent;
    qint64 okAt = 0;    // seconds, or 0
    qint64 errorAt = 0; // seconds, or 0
    QString error;      // the last failure
    QString step;       // what was asked then, as in sources/SourceTest.h

    State state() const;
    int worked() const { return int(recent.count(QLatin1Char('+'))); }
};

inline constexpr int Kept = 20;

// The step a method of any kind of source belongs to ("popular", "search",
// "details", "chapters", "episodes", "pages", "text" or "videos"); "" for
// what asks the site for nothing (filters, preferences).
QString stepOf(const QString &method);

// Without a network nothing is a source's fault.
void setOffline(bool offline);
bool offline();

// `error` empty: it answered. From any thread.
void record(const QString &key, const QString &error, const QString &method);
// Those asked for something so far, the failing ones first.
QList<Health> all();
// Writes what is not written yet: records are written at most once a minute,
// and when a source starts or stops failing.
void flush();
void forget(const QString &key);
// Told after each change, from the thread it happened on.
void onChange(std::function<void()> told);

} // namespace sc::ext::health
