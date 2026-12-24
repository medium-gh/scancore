#pragma once

#include <QDateTime>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// What a finished chapter changes on the services that list a series' total
// as the chapters there are so far, and what a service's own list changes
// here.
namespace sc::tracking {

// How far the reader is with an entry on a service, and since when
// (seconds; 0 when it does not say).
struct Standing {
    int progress = 0;
    qint64 at = 0;
};
using Standings = QHash<QString, Standing>; // by the entry's id

inline qint64 momentOf(const QJsonValue &value) {
    return std::max<qint64>(0, QDateTime::fromString(value.toString(), Qt::ISODateWithMs).toSecsSinceEpoch());
}

// AniList: Page { media { id mediaListEntry { progress updatedAt } } }.
inline void anilistStandings(const QJsonObject &data, Standings &out) {
    for (const auto &value : data.value("Page").toObject().value("media").toArray()) {
        const auto entry = value.toObject().value("mediaListEntry").toObject();
        if (!entry.isEmpty())
            out.insert(QString::number(value.toObject().value("id").toInt()), {entry.value("progress").toInt(), entry.value("updatedAt").toInteger()});
    }
}

// MyAnimeList: a page of the account's list.
inline void malStandings(const QJsonObject &page, Standings &out) {
    for (const auto &value : page.value("data").toArray()) {
        const auto entry = value.toObject().value("list_status").toObject();
        out.insert(QString::number(value.toObject().value("node").toObject().value("id").toInt()),
                   {entry.value(entry.contains("num_episodes_watched") ? "num_episodes_watched" : "num_chapters_read").toInt(),
                    momentOf(entry.value("updated_at"))});
    }
}

// Kitsu: library entries, each naming its title (`kind`: "anime" or "manga").
inline void kitsuStandings(const QJsonObject &page, const QString &kind, Standings &out) {
    for (const auto &value : page.value("data").toArray()) {
        const auto entry = value.toObject();
        const auto id = entry.value("relationships").toObject().value(kind).toObject().value("data").toObject().value("id").toString();
        const auto a = entry.value("attributes").toObject();
        if (!id.isEmpty())
            out.insert(id, {a.value("progress").toInt(), momentOf(a.value("progressedAt").isString() ? a.value("progressedAt") : a.value("updatedAt"))});
    }
}

// Shikimori: every rate of the account for anime or manga.
inline void shikimoriStandings(const QJsonArray &rates, Standings &out) {
    for (const auto &value : rates) {
        const auto rate = value.toObject();
        out.insert(QString::number(rate.value("target_id").toInteger()),
                   {rate.value(rate.value("target_type").toString() == QLatin1String("Anime") ? "episodes" : "chapters").toInt(), momentOf(rate.value("updated_at"))});
    }
}

// Bangumi: a page of the account's collections, or one of them.
inline void bangumiStandings(const QJsonArray &collections, Standings &out) {
    for (const auto &value : collections) {
        const auto entry = value.toObject();
        out.insert(QString::number(entry.value("subject_id").toInteger()), {entry.value("ep_status").toInt(), momentOf(entry.value("updated_at"))});
    }
}

// The chapters or episodes a standing of `progress` finishes: those of the
// series numbered up to it that are not finished yet. (One without a number
// is left alone: nobody can say it was read.)
inline QVariantList unitsUpTo(const QVariantList &units, const QSet<QString> &done, int progress) {
    QVariantList out;
    for (const auto &value : units) {
        const auto unit = value.toMap();
        bool numbered = false;
        const double number = unit.value("number").toString().toDouble(&numbered);
        if (numbered && number >= 0 && number <= progress && !unit.value("removed").toBool() && !done.contains(unit.value("key").toString()))
            out.append(value);
    }
    return out;
}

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
