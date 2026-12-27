#pragma once

#include <QDateTime>
#include <QRegularExpression>

// What servers answered players' requests with, when that was an error.
// FFmpeg tells its log to one mpv of the app only, the first one made, so
// every player notes here what it hears for whichever it was meant.
namespace sc::refusals {

struct Refusal {
    int status = 0;
    qint64 at = 0;
};
inline Refusal last;

// A line of FFmpeg's log ("HTTP error 403 Forbidden").
inline void hear(const char *line) {
    static const QRegularExpression answer(QStringLiteral("HTTP error (\\d{3})"));
    if (const auto match = answer.match(QString::fromUtf8(line)); match.hasMatch())
        last = {match.captured(1).toInt(), QDateTime::currentMSecsSinceEpoch()};
}

inline int since(qint64 time) { return last.at >= time ? last.status : 0; }

} // namespace sc::refusals
