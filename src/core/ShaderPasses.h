#pragma once

#include <QByteArray>
#include <QList>

namespace sc::shaders {

// Where each pass of an mpv user shader file begins ("//!DESC" opens one).
inline QList<qsizetype> passes(const QByteArray &file) {
    QList<qsizetype> starts;
    for (qsizetype at = file.startsWith("//!DESC") ? 0 : file.indexOf("\n//!DESC"); at >= 0; at = file.indexOf("\n//!DESC", at + 1))
        starts.append(file.at(at) == '\n' ? at + 1 : at);
    return starts;
}

// Whether every pass waits for a condition (a picture shown much larger, say).
inline bool conditional(const QByteArray &file) {
    return !passes(file).isEmpty() && file.count("\n//!WHEN") == passes(file).size();
}

// The file's first `count` passes; `now`: without what they wait for.
inline QByteArray firstPasses(const QByteArray &file, int count, bool now) {
    const auto starts = passes(file);
    QByteArray out = count < starts.size() ? file.left(starts.at(count)) : file;
    for (qsizetype at = now ? out.indexOf("\n//!WHEN") : -1; at >= 0; at = out.indexOf("\n//!WHEN", at)) {
        const auto end = out.indexOf('\n', at + 1);
        out.remove(at, end < 0 ? out.size() - at : end - at);
    }
    return out;
}

} // namespace sc::shaders
