#pragma once

#include <QList>
#include <QString>
#include <QStringList>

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
    int ms = 0;         // how long an answer takes, on average, or 0
    // What it could not give the last time it was asked for it ("pages",
    // "videos"…), though it may answer everything else.
    QStringList broken;

    State state() const;
    // Fails, or did not give a chapter or an episode lately: others first.
    bool weak() const;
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

// `error` empty: it answered, in `ms` when that was measured. From any
// thread.
void record(const QString &key, const QString &error, const QString &method, qint64 ms = 0);
// Those to ask or list after the others (Health::weak).
QStringList weak();
// Those asked for something so far, the failing ones first.
QList<Health> all();
// Writes what is not written yet: records are written at most once a minute,
// and when a source starts or stops failing.
void flush();
void forget(const QString &key);
// Told after each change, from the thread it happened on.
void onChange(std::function<void()> told);

} // namespace sc::ext::health
