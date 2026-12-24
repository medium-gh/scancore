#pragma once

#include <QJsonObject>
#include <QString>

// What a finished chapter changes on the services that list a series' total
// as the chapters there are so far.
namespace sc::tracking {

// MangaBaka: the entry there now and the series as it lists it. Empty when
// the entry already has that chapter. Caught up with a series still coming
// out is not completed.
inline QJsonObject mangabakaChange(const QJsonObject &entry, const QJsonObject &series, int progress) {
    if (!entry.isEmpty() && entry.value("progress_chapter").toDouble() >= progress)
        return {};
    const int total = int(series.value("total_chapters").toVariant().toDouble());
    const auto standing = series.value("status").toString();
    const bool ended = standing == QLatin1String("completed") || standing == QLatin1String("cancelled");
    QJsonObject body{{"progress_chapter", progress}};
    // Left as it is when the reader set it (on hold, dropped, rereading).
    const auto state = entry.value("state").toString();
    if (ended && total > 0 && progress >= total)
        body.insert("state", "completed");
    else if (entry.isEmpty() || state == QLatin1String("plan_to_read") || state == QLatin1String("considering") || state == QLatin1String("completed"))
        body.insert("state", "reading");
    return body;
}

// NovelList: the novel's status after `progress` chapters.
inline QString novelListStatus(const QString &current, const QJsonObject &novel, int progress) {
    if (current == QLatin1String("COMPLETED"))
        return current;
    const int total = novel.value("chapter_count").toInt();
    const auto standing = novel.value("status").toString();
    const bool ended = standing == QLatin1String("COMPLETED") || standing == QLatin1String("CANCELLED") || standing == QLatin1String("DROPPED");
    return ended && total > 0 && progress >= total ? QStringLiteral("COMPLETED") : QStringLiteral("IN_PROGRESS");
}

} // namespace sc::tracking
