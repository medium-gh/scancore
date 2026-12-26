#include "Activity.h"

#include "App.h"
#include "Library.h"

#include "core/Database.h"
#include "core/Task.h"

#include <QCoreApplication>
#include <QDate>
#include <QDateTime>
#include <QEvent>
#include <QFile>
#include <QGuiApplication>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSysInfo>
#include <QUuid>

#include <algorithm>
#include <limits>

namespace sc {

namespace {

// An unset string is stored as NULL, which is not "none" to a query.
QString kept(const QString &text) { return text.isNull() ? QStringLiteral("") : text; }

constexpr qint64 kTickMs = 10000;
// Without input for this long the time stops counting: someone reading
// pauses longer between scrolls than someone browsing.
constexpr qint64 kIdleBrowsingMs = 2 * 60000;
constexpr qint64 kIdleReadingMs = 5 * 60000;
constexpr qint64 kPlayingMs = 30000;
// Away from a series this long, coming back to it is another sitting.
constexpr qint64 kSittingGap = 30 * 60;
constexpr int kPlaySeconds = 30;
// A sync carries this many of the year's songs, those heard longest.
constexpr int kSongsSynced = 1000;
// Chapters finished before activity was kept, worked out once from the
// reading history. Every device arrives at the same rows, so sync keeps the
// larger count rather than adding them up.
const QString kHistoryDevice = QStringLiteral("history");
const QStringList kMedia{QStringLiteral("comic"), QStringLiteral("novel"), QStringLiteral("anime")};

QString today() { return QDate::currentDate().toString(Qt::ISODate); }

// What a sync carries starts here: this year, and last year's until Wrapped
// has been looked at.
QDate yearShared() { return QDate(QDate::currentDate().addDays(-45).year(), 1, 1); }

bool ofDeviceOnly(const QString &seriesId) { return seriesId.contains(QLatin1String(":local:")); }

struct Day {
    qint64 seconds[4] = {0, 0, 0, 0}; // comic, novel, anime, app
    qint64 units[3] = {0, 0, 0};
    qint64 mediaSeconds() const { return seconds[0] + seconds[1] + seconds[2]; }
    qint64 allSeconds() const { return mediaSeconds() + seconds[3]; }
    qint64 allUnits() const { return units[0] + units[1] + units[2]; }
    // A day on the streak: something finished, or a minute of reading or watching.
    bool active() const { return allUnits() > 0 || mediaSeconds() >= 60; }
};

int mediaIndex(const QString &media) {
    const int i = kMedia.indexOf(media);
    return i >= 0 ? i : 3;
}

QMap<QString, Day> loadDays(const QString &like = QStringLiteral("%")) {
    QMap<QString, Day> days;
    for (const auto &value : Database::query(QStringLiteral("SELECT day, media, SUM(seconds) AS s, SUM(units) AS u FROM activity "
                                                            "WHERE day LIKE ? GROUP BY day, media"),
                                             {like})) {
        const auto row = value.toMap();
        auto &day = days[row.value("day").toString()];
        const int i = mediaIndex(row.value("media").toString());
        day.seconds[i] += row.value("s").toLongLong();
        if (i < 3)
            day.units[i] += row.value("u").toLongLong();
    }
    return days;
}

// {seconds, comic, novel, anime, units, byMedia: {comic: seconds, …}}
QVariantMap totals(const QMap<QString, Day> &days, const QString &from, const QString &to) {
    Day sum;
    for (auto it = days.lowerBound(from); it != days.end() && it.key() <= to; ++it) {
        for (int i = 0; i < 4; ++i)
            sum.seconds[i] += it->seconds[i];
        for (int i = 0; i < 3; ++i)
            sum.units[i] += it->units[i];
    }
    return {{"seconds", sum.allSeconds()},
            {"mediaSeconds", sum.mediaSeconds()},
            {"units", sum.allUnits()},
            {"comic", sum.units[0]},
            {"novel", sum.units[1]},
            {"anime", sum.units[2]},
            {"byMedia", QVariantMap{{"comic", sum.seconds[0]}, {"novel", sum.seconds[1]}, {"anime", sum.seconds[2]}, {"app", sum.seconds[3]}}}};
}

// Longest run of active days, and the run that reaches today (or yesterday,
// so a streak is not lost before today's reading).
QPair<int, int> streaks(const QMap<QString, Day> &days, const QDate &end) {
    int longest = 0;
    int run = 0;
    QDate previous;
    for (auto it = days.begin(); it != days.end(); ++it) {
        if (!it->active())
            continue;
        const auto date = QDate::fromString(it.key(), Qt::ISODate);
        run = previous.isValid() && previous.addDays(1) == date ? run + 1 : 1;
        previous = date;
        longest = std::max(longest, run);
    }
    int current = 0;
    QDate day = end;
    if (!days.value(day.toString(Qt::ISODate)).active())
        day = day.addDays(-1);
    while (days.value(day.toString(Qt::ISODate)).active()) {
        ++current;
        day = day.addDays(-1);
    }
    return {current, longest};
}

QVariantMap dayMap(const Day &day) {
    QVariantMap out;
    for (int i = 0; i < 3; ++i)
        out.insert(kMedia[i], QVariantMap{{"seconds", day.seconds[i]}, {"units", day.units[i]}});
    out.insert(QStringLiteral("app"), QVariantMap{{"seconds", day.seconds[3]}});
    return out;
}

} // namespace

Activity::Activity(QObject *parent) : QObject(parent) {
    m_lastInput = QDateTime::currentMSecsSinceEpoch();
    if (auto *app = QCoreApplication::instance()) {
        app->installEventFilter(this);
        connect(app, &QCoreApplication::aboutToQuit, this, [this] {
            tick();
            flush();
        });
    }
    if (auto *gui = qobject_cast<QGuiApplication *>(QCoreApplication::instance()))
        connect(gui, &QGuiApplication::applicationStateChanged, this, [this](Qt::ApplicationState state) {
            // Count up to the moment the app goes to the background.
            if (state != Qt::ApplicationActive) {
                tick();
                flush();
            } else {
                m_lastInput = QDateTime::currentMSecsSinceEpoch();
            }
        });
    connect(&m_timer, &QTimer::timeout, this, &Activity::tick);
    m_timer.start(kTickMs);
    m_lastTick = QDateTime::currentMSecsSinceEpoch();
    QTimer::singleShot(3000, this, &Activity::backfill);
}

Activity *Activity::instance() {
    static auto *activity = [] {
        auto *created = new Activity;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return activity;
}

QString Activity::deviceId() {
    auto id = Database::pref(QStringLiteral("device.id")).toString();
    if (id.isEmpty()) {
        id = QUuid::createUuid().toString(QUuid::WithoutBraces);
        Database::setPref(QStringLiteral("device.id"), id);
    }
    return id;
}

QString Activity::deviceName() {
    const auto host = QSysInfo::machineHostName();
    if (!host.isEmpty() && host != QLatin1String("localhost"))
        return host;
    return QSysInfo::prettyProductName();
}

bool Activity::eventFilter(QObject *watched, QEvent *event) {
    switch (event->type()) {
    case QEvent::KeyPress:
    case QEvent::MouseButtonPress:
    case QEvent::MouseMove:
    case QEvent::Wheel:
    case QEvent::TouchBegin:
    case QEvent::TouchUpdate:
        m_lastInput = QDateTime::currentMSecsSinceEpoch();
        break;
    default:
        break;
    }
    return QObject::eventFilter(watched, event);
}

void Activity::setMedia(const QString &media, const QString &seriesId) {
    if (media == m_media && seriesId == m_series)
        return;
    tick(); // the time so far belongs to what was open
    // Incognito reading and watching is not counted.
    m_media = kMedia.contains(media) && !App::instance()->incognito() ? media : QString();
    m_series = m_media.isEmpty() ? QString() : seriesId;
    m_lastInput = QDateTime::currentMSecsSinceEpoch();
}

void Activity::playing() { m_lastPlaying = QDateTime::currentMSecsSinceEpoch(); }

void Activity::listened(const QVariantMap &song, int seconds, double position) {
    if (seconds <= 0 || seconds > 600 || App::instance()->incognito())
        return;
    const auto title = song.value(QStringLiteral("title")).toString().trimmed();
    if (title.isEmpty())
        return;
    const auto artist = song.value(QStringLiteral("artists")).toStringList().join(QStringLiteral(", "));
    auto key = song.value(QStringLiteral("id")).toString();
    if (key.isEmpty())
        key = title.toLower() + QLatin1Char('|') + artist.toLower();
    const auto cover = song.value(QStringLiteral("cover")).toString();
    const auto day = today();
    const auto device = deviceId();
    // Another song, or this one from the start again.
    if (key != m_song || (position >= 0 && m_songCounted && position < seconds)) {
        m_song = key;
        m_songSeconds = 0;
        m_songCounted = false;
    }
    m_songSeconds += seconds;
    const int plays = !m_songCounted && m_songSeconds >= kPlaySeconds ? 1 : 0;
    if (plays)
        m_songCounted = true;
    // Off the interface's thread: a write every few seconds while music plays.
    runInBackground([day, device, key, title, artist, cover, seconds, plays] {
        try {
            Database::exec(QStringLiteral("INSERT INTO music_plays(day, device, song, title, artist, cover, seconds, plays) "
                                          "VALUES(?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(day, device, song) DO UPDATE SET "
                                          "seconds = seconds + excluded.seconds, plays = plays + excluded.plays, "
                                          "title = excluded.title, artist = excluded.artist, cover = excluded.cover"),
                           {day, device, key, kept(title), kept(artist), kept(cover), seconds, plays});
        } catch (const Error &) {
        }
    });
}

void Activity::tick() {
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    // A machine that slept leaves a long gap; count one tick of it at most.
    const qint64 elapsed = std::clamp<qint64>(now - m_lastTick, 0, kTickMs + 5000);
    m_lastTick = now;
    if (elapsed <= 0 || App::instance()->incognito())
        return;
    const bool active = QGuiApplication::applicationState() == Qt::ApplicationActive;
    bool counts;
    if (m_media == QLatin1String("anime") && now - m_lastPlaying < kPlayingMs)
        counts = true; // watching, perhaps on another screen
    else if (!active)
        counts = false;
    else if (m_media == QLatin1String("comic") || m_media == QLatin1String("novel"))
        counts = now - m_lastInput < kIdleReadingMs;
    else
        counts = now - m_lastInput < kIdleBrowsingMs;
    if (counts) {
        m_pending[m_media.isEmpty() ? QStringLiteral("app") : m_media] += elapsed;
        if (!m_series.isEmpty()) {
            m_seriesPending[m_series] += elapsed;
            sit(m_series, elapsed, 0);
        }
    }
    if (++m_ticks % 6 == 0)
        flush();
}

void Activity::sit(const QString &seriesId, qint64 ms, int units) {
    const auto when = QDateTime::currentDateTime();
    const qint64 now = when.toSecsSinceEpoch();
    if (seriesId != m_sitting.series || now - m_sitting.lastAt > kSittingGap) {
        saveSitting();
        m_sitting = {};
        m_sitting.series = seriesId;
        m_sitting.startedAt = now - ms / 1000;
        m_sitting.offset = when.offsetFromUtc() / 60;
        try {
            // Closed in the middle and opened again: the same one goes on.
            const auto last = Database::one(QStringLiteral("SELECT series_id, started_at, ended_at, seconds, units, utc_offset FROM sittings "
                                                           "WHERE device = ? ORDER BY started_at DESC LIMIT 1"),
                                            {deviceId()});
            if (last.value(QStringLiteral("series_id")).toString() == seriesId
                && now - last.value(QStringLiteral("ended_at")).toLongLong() <= kSittingGap) {
                m_sitting.startedAt = last.value(QStringLiteral("started_at")).toLongLong();
                m_sitting.ms = last.value(QStringLiteral("seconds")).toLongLong() * 1000;
                m_sitting.units = last.value(QStringLiteral("units")).toInt();
                m_sitting.offset = last.value(QStringLiteral("utc_offset")).toInt();
            } else if (last.value(QStringLiteral("started_at")).toLongLong() >= m_sitting.startedAt) {
                m_sitting.startedAt = last.value(QStringLiteral("started_at")).toLongLong() + 1;
            }
        } catch (const Error &) {
        }
    }
    m_sitting.lastAt = now;
    m_sitting.ms += ms;
    m_sitting.units += units;
    m_sitting.changed = true;
}

void Activity::saveSitting() {
    // A page opened and left again is no sitting.
    if (!m_sitting.changed || (m_sitting.units == 0 && m_sitting.ms < kTickMs))
        return;
    try {
        Database::exec(QStringLiteral("INSERT INTO sittings(device, started_at, series_id, ended_at, seconds, units, utc_offset) "
                                      "VALUES(?, ?, ?, ?, ?, ?, ?) ON CONFLICT(device, started_at) DO UPDATE SET "
                                      "ended_at = excluded.ended_at, seconds = excluded.seconds, units = excluded.units"),
                       {deviceId(), m_sitting.startedAt, m_sitting.series, m_sitting.lastAt, m_sitting.ms / 1000, m_sitting.units,
                        m_sitting.offset});
        m_sitting.changed = false;
    } catch (const Error &) {
    }
}

void Activity::flush() {
    saveSitting();
    const auto device = deviceId();
    const auto day = today();
    bool wrote = false;
    for (auto it = m_pending.begin(); it != m_pending.end(); ++it) {
        const qint64 seconds = it.value() / 1000;
        if (seconds <= 0)
            continue;
        it.value() -= seconds * 1000;
        try {
            Database::exec(QStringLiteral("INSERT INTO activity(day, device, media, seconds) VALUES(?, ?, ?, ?) "
                                          "ON CONFLICT(day, device, media) DO UPDATE SET seconds = seconds + excluded.seconds"),
                           {day, device, it.key(), seconds});
            wrote = true;
        } catch (const Error &) {
        }
    }
    for (auto it = m_seriesPending.begin(); it != m_seriesPending.end();) {
        const qint64 seconds = it.value() / 1000;
        if (seconds > 0) {
            try {
                Database::exec(QStringLiteral("INSERT INTO series_time(series_id, device, seconds) VALUES(?, ?, ?) "
                                              "ON CONFLICT(series_id, device) DO UPDATE SET seconds = seconds + excluded.seconds"),
                               {it.key(), device, seconds});
                it.value() -= seconds * 1000;
            } catch (const Error &) {
            }
        }
        // A series no longer open: what is left of it is under a second.
        if (it.key() != m_series)
            it = m_seriesPending.erase(it);
        else
            ++it;
    }
    if (wrote)
        notify();
}

Task *Activity::seriesTime(const QString &seriesId) {
    flush();
    return Task::run([seriesId]() -> QVariant {
        const qint64 seconds = Database::scalar(QStringLiteral("SELECT COALESCE(SUM(seconds), 0) FROM series_time WHERE series_id = ?"),
                                                {seriesId}).toLongLong();
        const qint64 finished = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ? AND completed = 1"),
                                                 {seriesId}).toLongLong();
        // Time is counted only since 3.1: chapters finished before then
        // would make each look quick, so only those finished since count,
        // and only once there are a few.
        const qint64 since = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE series_id = ? AND completed = 1 AND updated_at >= ?"),
                                              {seriesId, Database::pref(QStringLiteral("seriesTime.since")).toLongLong()}).toLongLong();
        const qint64 perUnit = since >= 3 && seconds >= 120 ? seconds / since : 0;
        return QVariantMap{{"seconds", seconds}, {"finished", finished}, {"perUnit", perUnit}};
    });
}

QJsonObject Activity::seriesForSync() {
    QJsonObject out;
    for (const auto &value : Database::query(QStringLiteral("SELECT series_id, seconds FROM series_time WHERE device = ?"), {deviceId()})) {
        const auto row = value.toMap();
        out.insert(row.value("series_id").toString(), row.value("seconds").toLongLong());
    }
    return out;
}

void Activity::mergeSeries(const QString &device, const QJsonObject &seconds) {
    if (device.isEmpty() || device == deviceId() || seconds.isEmpty())
        return;
    Database::transaction([&] {
        for (auto it = seconds.begin(); it != seconds.end(); ++it)
            if (it.value().toInteger() > 0)
                Database::query(QStringLiteral("INSERT OR REPLACE INTO series_time(series_id, device, seconds) VALUES(?, ?, ?)"),
                                {it.key(), device, it.value().toInteger()});
    });
}

void Activity::notify() {
    ++m_revision;
    emit changed();
}

void Activity::listMoved(const QString &seriesId, const QString &from, const QString &to) {
    if (seriesId.isEmpty() || from == to)
        return;
    Database::exec(QStringLiteral("INSERT INTO list_moves(series_id, at, from_list, to_list, device) VALUES(?, ?, ?, ?, ?) "
                                  "ON CONFLICT(series_id, at) DO UPDATE SET to_list = excluded.to_list"),
                   {seriesId, Database::now(), kept(from), kept(to), deviceId()});
}

void Activity::clear(const QString &scope, qint64 at) {
    const bool all = scope == QLatin1String("*");
    const bool kind = !all && scope.endsWith(QLatin1String(":*"));
    const auto where = all ? QStringLiteral("1") : kind ? QStringLiteral("series_id LIKE ? || ':%'") : QStringLiteral("series_id = ?");
    QVariantList args;
    if (!all)
        args.append(kind ? scope.chopped(2) : scope);
    args.append(at);
    Database::query(QStringLiteral("DELETE FROM sittings WHERE %1 AND started_at <= ?").arg(where), args);
    Database::query(QStringLiteral("DELETE FROM list_moves WHERE %1 AND at <= ?").arg(where), args);
    if (all)
        Database::query(QStringLiteral("DELETE FROM music_plays WHERE day <= ?"),
                        {QDateTime::fromSecsSinceEpoch(at).date().toString(Qt::ISODate)});
    // The one going on would write itself back.
    QMetaObject::invokeMethod(instance(), [scope, all, kind, at] {
        auto &sitting = instance()->m_sitting;
        if (sitting.startedAt <= at && (all || (kind ? sitting.series.startsWith(scope.chopped(1)) : sitting.series == scope)))
            sitting = {};
    });
}

void Activity::unitFinished(const QString &seriesId) {
    const auto media = seriesId.section(QLatin1Char(':'), 0, 0);
    if (!kMedia.contains(media))
        return;
    Database::exec(QStringLiteral("INSERT INTO activity(day, device, media, units) VALUES(?, ?, ?, 1) "
                                  "ON CONFLICT(day, device, media) DO UPDATE SET units = units + 1"),
                   {today(), deviceId(), media});
    QMetaObject::invokeMethod(instance(), [seriesId] {
        instance()->sit(seriesId, 0, 1);
        instance()->saveSitting();
        instance()->notify();
    });
}

void Activity::backfill() {
    // When time began to be counted per series (seriesTime).
    if (!Database::pref(QStringLiteral("seriesTime.since")).isValid())
        Database::setPref(QStringLiteral("seriesTime.since"), Database::now());
    // Songs from before they were kept per device are this one's.
    try {
        Database::exec(QStringLiteral("UPDATE OR IGNORE music_plays SET device = ? WHERE device = ''"), {deviceId()});
    } catch (const Error &) {
    }
    if (Database::pref(QStringLiteral("activity.backfilled")).toBool())
        return;
    runInBackground([] {
        try {
            Database::exec(QStringLiteral(R"(
                INSERT INTO activity(day, device, media, units)
                SELECT date(updated_at, 'unixepoch', 'localtime'), ?, substr(series_id, 1, instr(series_id, ':') - 1), COUNT(*)
                FROM progress WHERE completed = 1 AND instr(series_id, ':') > 0
                GROUP BY 1, 3
                ON CONFLICT(day, device, media) DO UPDATE SET units = MAX(units, excluded.units)
            )"),
                           {kHistoryDevice});
            Database::setPref(QStringLiteral("activity.backfilled"), true);
            QMetaObject::invokeMethod(instance(), [] { instance()->notify(); });
        } catch (const Error &e) {
            qWarning().noquote() << "Activity history:" << e.message();
        }
    });
}

QJsonArray Activity::rowsForSync() {
    QJsonArray rows;
    for (const auto &value : Database::query(QStringLiteral("SELECT day, device, media, seconds, units FROM activity "
                                                            "WHERE device = ? OR device = ?"),
                                             {deviceId(), kHistoryDevice})) {
        const auto row = value.toMap();
        rows.append(QJsonArray{row.value("day").toString(), row.value("device").toString() == kHistoryDevice,
                               row.value("media").toString(), row.value("seconds").toLongLong(),
                               row.value("units").toLongLong()});
    }
    return rows;
}

QJsonObject Activity::yearForSync() {
    const auto device = deviceId();
    const auto from = yearShared();
    const qint64 since = QDateTime(from, QTime(0, 0)).toSecsSinceEpoch();
    QJsonArray sittings;
    for (const auto &value : Database::query(QStringLiteral("SELECT series_id, started_at, ended_at, seconds, units, utc_offset FROM sittings "
                                                            "WHERE device = ? AND started_at >= ? ORDER BY started_at"),
                                             {device, since})) {
        const auto row = value.toMap();
        const auto id = row.value("series_id").toString();
        if (!ofDeviceOnly(id))
            sittings.append(QJsonArray{id, row.value("started_at").toLongLong(), row.value("ended_at").toLongLong(),
                                       row.value("seconds").toLongLong(), row.value("units").toInt(), row.value("utc_offset").toInt()});
    }
    QJsonArray moves;
    for (const auto &value : Database::query(QStringLiteral("SELECT series_id, at, from_list, to_list FROM list_moves "
                                                            "WHERE device = ? AND at >= ? ORDER BY at"),
                                             {device, since})) {
        const auto row = value.toMap();
        const auto id = row.value("series_id").toString();
        if (!ofDeviceOnly(id))
            moves.append(QJsonArray{id, row.value("at").toLongLong(), row.value("from_list").toString(), row.value("to_list").toString()});
    }
    // Each song once, its days by its place in the list.
    const auto day = from.toString(Qt::ISODate);
    QJsonArray songs;
    QHash<QString, int> places;
    for (const auto &value : Database::query(QStringLiteral("SELECT song, MAX(title) AS title, MAX(artist) AS artist, MAX(cover) AS cover FROM music_plays "
                                                            "WHERE device = ? AND day >= ? GROUP BY song ORDER BY SUM(seconds) DESC LIMIT ?"),
                                             {device, day, kSongsSynced})) {
        const auto row = value.toMap();
        places.insert(row.value("song").toString(), int(songs.size()));
        songs.append(QJsonArray{row.value("song").toString(), row.value("title").toString(), row.value("artist").toString(), row.value("cover").toString()});
    }
    QJsonArray plays;
    for (const auto &value : Database::query(QStringLiteral("SELECT day, song, seconds, plays FROM music_plays WHERE device = ? AND day >= ? ORDER BY day, song"),
                                             {device, day})) {
        const auto row = value.toMap();
        if (const int place = places.value(row.value("song").toString(), -1); place >= 0)
            plays.append(QJsonArray{row.value("day").toString(), place, row.value("seconds").toLongLong(), row.value("plays").toInt()});
    }
    return {{"sittings", sittings}, {"lists", moves}, {"songs", songs}, {"plays", plays}};
}

void Activity::mergeYear(const QString &device, const QJsonObject &year) {
    if (device.isEmpty() || year.isEmpty())
        return;
    // Not what was cleared here since.
    const auto cleared = Library::historyCleared();
    // This device's own, back after signing out: what it has now stands.
    const auto insert = device == deviceId() ? QStringLiteral("INSERT OR IGNORE INTO ") : QStringLiteral("INSERT OR REPLACE INTO ");
    Database::transaction([&] {
        for (const auto &value : year.value("sittings").toArray()) {
            const auto row = value.toArray();
            const auto id = row.at(0).toString();
            const qint64 from = row.at(1).toInteger();
            const qint64 to = row.at(2).toInteger();
            if (!kMedia.contains(id.section(QLatin1Char(':'), 0, 0)) || from <= 0 || to < from || from <= Library::clearedAt(id, cleared))
                continue;
            Database::query(insert + QStringLiteral("sittings(device, started_at, series_id, ended_at, seconds, units, utc_offset) VALUES(?, ?, ?, ?, ?, ?, ?)"),
                            {device, from, id, to, std::max<qint64>(0, row.at(3).toInteger()), std::max(0, row.at(4).toInt()), row.at(5).toInt()});
        }
        for (const auto &value : year.value("lists").toArray()) {
            const auto row = value.toArray();
            const auto id = row.at(0).toString();
            const qint64 at = row.at(1).toInteger();
            if (id.isEmpty() || at <= 0 || at <= Library::clearedAt(id, cleared))
                continue;
            Database::query(insert + QStringLiteral("list_moves(series_id, at, from_list, to_list, device) VALUES(?, ?, ?, ?, ?)"),
                            {id, at, kept(row.at(2).toString()), kept(row.at(3).toString()), device});
        }
        const auto songs = year.value("songs").toArray();
        const qint64 all = cleared.value(QStringLiteral("*"), -1);
        const auto gone = all > 0 ? QDateTime::fromSecsSinceEpoch(all).date().toString(Qt::ISODate) : QString();
        for (const auto &value : year.value("plays").toArray()) {
            const auto row = value.toArray();
            const auto day = row.at(0).toString();
            const auto song = songs.at(row.at(1).toInt(-1)).toArray();
            if (day.size() != 10 || song.at(0).toString().isEmpty() || day <= gone)
                continue;
            Database::query(insert + QStringLiteral("music_plays(day, device, song, title, artist, cover, seconds, plays) VALUES(?, ?, ?, ?, ?, ?, ?, ?)"),
                            {day, device, song.at(0).toString(), kept(song.at(1).toString()), kept(song.at(2).toString()), kept(song.at(3).toString()),
                             std::max<qint64>(0, row.at(2).toInteger()), std::max(0, row.at(3).toInt())});
        }
    });
}

void Activity::mergeRows(const QString &device, const QJsonArray &rows, bool own) {
    if (device.isEmpty() || (device == deviceId() && !own) || device == kHistoryDevice)
        return;
    Database::transaction([&] {
        for (const auto &value : rows) {
            const auto row = value.toArray();
            const auto day = row.at(0).toString();
            const auto media = row.at(2).toString();
            if (day.size() != 10 || (media != QLatin1String("app") && !kMedia.contains(media)))
                continue;
            if (row.at(1).toBool())
                Database::query(QStringLiteral("INSERT INTO activity(day, device, media, units) VALUES(?, ?, ?, ?) "
                                               "ON CONFLICT(day, device, media) DO UPDATE SET units = MAX(units, excluded.units)"),
                                {day, kHistoryDevice, media, row.at(4).toInteger()});
            else if (own)
                // Back after signing out, which took it off this device.
                Database::query(QStringLiteral("INSERT INTO activity(day, device, media, seconds, units) VALUES(?, ?, ?, ?, ?) "
                                               "ON CONFLICT(day, device, media) DO UPDATE SET seconds = MAX(seconds, excluded.seconds), "
                                               "units = MAX(units, excluded.units)"),
                                {day, device, media, row.at(3).toInteger(), row.at(4).toInteger()});
            else
                Database::query(QStringLiteral("INSERT OR REPLACE INTO activity(day, device, media, seconds, units) "
                                               "VALUES(?, ?, ?, ?, ?)"),
                                {day, device, media, row.at(3).toInteger(), row.at(4).toInteger()});
        }
    });
    QMetaObject::invokeMethod(instance(), [] { instance()->notify(); });
}

bool Activity::saveImage(const QImage &image, const QUrl &file) const {
    // A content:// address on Android, a path elsewhere.
    QFile out(file.isLocalFile() ? file.toLocalFile() : file.toString());
    return !image.isNull() && out.open(QIODevice::WriteOnly) && image.save(&out, "PNG");
}

Task *Activity::look(const QString &span, const QString &day) {
    flush();
    return Task::run([span, day]() -> QVariant {
        const auto iso = [](const QDate &d) { return d.toString(Qt::ISODate); };
        const auto now = QDate::currentDate();
        auto at = QDate::fromString(day, Qt::ISODate);
        if (!at.isValid() || at > now)
            at = now;
        QDate start = at, end = at, earlier = at.addDays(-1);
        if (span == QLatin1String("week")) {
            start = at.addDays(1 - at.dayOfWeek());
            end = start.addDays(6);
            earlier = start.addDays(-7);
        } else if (span == QLatin1String("month")) {
            start = QDate(at.year(), at.month(), 1);
            end = start.addMonths(1).addDays(-1);
            earlier = start.addMonths(-1);
        } else if (span == QLatin1String("year")) {
            start = QDate(at.year(), 1, 1);
            end = QDate(at.year(), 12, 31);
            earlier = start.addYears(-1);
        }
        const auto days = loadDays();
        // Songs, by day: they are kept apart from what is read and watched.
        QMap<QString, QPair<qint64, qint64>> music;
        for (const auto &value : Database::query(QStringLiteral("SELECT day, SUM(seconds) AS s, SUM(plays) AS n FROM music_plays GROUP BY day"))) {
            const auto row = value.toMap();
            music.insert(row.value("day").toString(), {row.value("s").toLongLong(), row.value("n").toLongLong()});
        }
        const auto withMusic = [&](QVariantMap out, qint64 seconds, qint64 plays) {
            out.insert(QStringLiteral("music"), QVariantMap{{"seconds", seconds}, {"units", plays}});
            return out;
        };
        const auto sum = [&](const QDate &from, const QDate &to) {
            Day all;
            qint64 heard = 0, plays = 0;
            int active = 0;
            const auto last = iso(to);
            for (auto it = days.lowerBound(iso(from)); it != days.end() && it.key() <= last; ++it) {
                for (int i = 0; i < 4; ++i)
                    all.seconds[i] += it->seconds[i];
                for (int i = 0; i < 3; ++i)
                    all.units[i] += it->units[i];
                active += it->active() || music.value(it.key()).first >= 60;
            }
            for (auto it = music.lowerBound(iso(from)); it != music.end() && it.key() <= last; ++it) {
                heard += it->first;
                plays += it->second;
                active += !days.contains(it.key()) && it->first >= 60;
            }
            auto out = withMusic(dayMap(all), heard, plays);
            out.insert(QStringLiteral("days"), active);
            return out;
        };
        const auto from = iso(start), to = iso(end);
        const bool isNow = now >= start && now <= end;
        const auto first = [&] {
            const auto read = days.isEmpty() ? QString() : days.firstKey(), heard = music.isEmpty() ? QString() : music.firstKey();
            return read.isEmpty() || (!heard.isEmpty() && heard < read) ? heard : read;
        }();
        QVariantMap out{{"span", span}, {"start", from}, {"end", to}, {"now", isNow},
                        {"earlier", !first.isEmpty() && first < from}, {"total", sum(start, end)}};
        if (span != QLatin1String("day")) {
            QVariantList each;
            for (auto d = start; d <= end; d = d.addDays(1)) {
                const auto heard = music.value(iso(d));
                auto one = withMusic(dayMap(days.value(iso(d))), heard.first, heard.second);
                one.insert(QStringLiteral("key"), iso(d));
                each.append(one);
            }
            out.insert(QStringLiteral("days"), each);
            // As far into the last one as this one is.
            const auto until = isNow ? std::min(earlier.addDays(start.daysTo(now)), start.addDays(-1)) : start.addDays(-1);
            out.insert(QStringLiteral("before"), sum(earlier, until));
        }
        // What the time went to: every sitting, by the clock where it was
        // read, and what was finished, which goes back further.
        const qint64 opens = QDateTime(start, QTime(0, 0)).toSecsSinceEpoch(), closes = QDateTime(end.addDays(1), QTime(0, 0)).toSecsSinceEpoch();
        QHash<QString, QPair<qint64, qint64>> spent;
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id AS id, SUM(seconds) AS s, SUM(units) AS u FROM sittings "
                                                                "WHERE started_at >= ? AND started_at < ? "
                                                                "AND date(started_at + utc_offset * 60, 'unixepoch') BETWEEN ? AND ? GROUP BY series_id"),
                                                 {opens - 26 * 3600, closes + 26 * 3600, from, to})) {
            const auto row = value.toMap();
            spent.insert(row.value("id").toString(), {row.value("s").toLongLong(), row.value("u").toLongLong()});
        }
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id AS id, COUNT(*) AS u FROM progress "
                                                                "WHERE completed = 1 AND updated_at >= ? AND updated_at < ? GROUP BY series_id"),
                                                 {opens, closes})) {
            const auto row = value.toMap();
            auto &one = spent[row.value("id").toString()];
            one.second = std::max(one.second, row.value("u").toLongLong());
        }
        // The top of each kind, by time and by what was finished (the page
        // orders them by the one it shows).
        QStringList ids;
        for (const auto &media : kMedia) {
            QStringList of;
            for (auto it = spent.constBegin(); it != spent.constEnd(); ++it)
                if (it.key().startsWith(media + QLatin1Char(':')) && (it->first >= 60 || it->second > 0))
                    of.append(it.key());
            constexpr int kMost = 18;
            for (const bool byTime : {true, false}) {
                std::sort(of.begin(), of.end(), [&](const QString &a, const QString &b) {
                    const auto x = spent.value(a), y = spent.value(b);
                    const auto l = byTime ? x : std::pair(x.second, x.first), r = byTime ? y : std::pair(y.second, y.first);
                    return l != r ? l > r : a < b;
                });
                for (const auto &id : of.mid(0, kMost))
                    if (!ids.contains(id))
                        ids.append(id);
            }
        }
        QVariantList titles;
        for (const auto &id : ids) {
            auto row = Database::one(QStringLiteral("SELECT id, title, cover, media, source_url AS sourceUrl, extra FROM series WHERE id = ?"), {id});
            if (row.isEmpty())
                continue;
            row.insert(QStringLiteral("extra"), QJsonDocument::fromJson(row.value("extra").toByteArray()).toVariant());
            row.insert(QStringLiteral("seconds"), spent.value(id).first);
            row.insert(QStringLiteral("units"), spent.value(id).second);
            titles.append(row);
        }
        out.insert(QStringLiteral("titles"), titles);
        out.insert(QStringLiteral("songs"),
                   Database::query(QStringLiteral("SELECT song, MAX(title) AS title, MAX(artist) AS artist, MAX(cover) AS cover, SUM(seconds) AS seconds, "
                                                  "SUM(plays) AS plays FROM music_plays WHERE day BETWEEN ? AND ? "
                                                  "GROUP BY song HAVING SUM(seconds) >= 30 ORDER BY SUM(seconds) DESC LIMIT 18"),
                                   {from, to}));
        const auto [current, longest] = streaks(days, now);
        const auto ever = totals(days, QStringLiteral("0000"), iso(now));
        qint64 heard = 0;
        for (const auto &one : std::as_const(music))
            heard += one.first;
        out.insert(QStringLiteral("ever"), QVariantMap{{"streak", current}, {"longest", longest}, {"since", first},
                                                       {"seconds", ever.value("mediaSeconds").toLongLong() + heard}, {"units", ever.value("units")}});
        return out;
    });
}

Task *Activity::year(int year) {
    flush();
    return Task::run([year]() -> QVariant {
        const auto days = loadDays(QStringLiteral("%1-%").arg(year));
        const auto from = QDate(year, 1, 1);
        const auto to = QDate(year, 12, 31);
        QVariantList months;
        for (int m = 1; m <= 12; ++m) {
            const auto start = QDate(year, m, 1);
            months.append(totals(days, start.toString(Qt::ISODate), start.addMonths(1).addDays(-1).toString(Qt::ISODate)));
        }
        QVariantList weekdays;
        qint64 byWeekday[7] = {0, 0, 0, 0, 0, 0, 0};
        int activeDays = 0;
        QString bestDay;
        qint64 bestDaySeconds = -1;
        for (auto it = days.begin(); it != days.end(); ++it) {
            const auto date = QDate::fromString(it.key(), Qt::ISODate);
            byWeekday[date.dayOfWeek() - 1] += it->allSeconds();
            activeDays += it->active() ? 1 : 0;
            if (it->mediaSeconds() > bestDaySeconds) {
                bestDaySeconds = it->mediaSeconds();
                bestDay = it.key();
            }
        }
        for (const auto seconds : byWeekday)
            weekdays.append(seconds);
        const qint64 start = QDateTime(from, QTime(0, 0)).toSecsSinceEpoch();
        const qint64 end = QDateTime(to.addDays(1), QTime(0, 0)).toSecsSinceEpoch();
        // Every series something was finished in this year, in one pass:
        // the tops (overall and per media), genres and authors weighted by
        // what was finished, and how many series each media had.
        const auto rows = Database::query(QStringLiteral(R"(
            SELECT s.id, s.title, s.cover, s.media, s.source_url AS sourceUrl, s.extra, s.genres, s.author,
                   COUNT(*) AS units, MIN(p.updated_at) AS firstAt
            FROM progress p JOIN series s ON s.id = p.series_id
            WHERE p.completed = 1 AND p.updated_at >= ? AND p.updated_at < ?
            GROUP BY s.id ORDER BY units DESC, firstAt
        )"),
                                          {start, end});
        QVariantList series;
        QVariantMap topByMedia{{"comic", QVariantList()}, {"novel", QVariantList()}, {"anime", QVariantList()}};
        QVariantMap seriesCount{{"comic", 0}, {"novel", 0}, {"anime", 0}};
        QHash<QString, QPair<QString, qint64>> genres; // lower case -> {as written, units}
        QHash<QString, QPair<QString, qint64>> authors;
        QVariantMap first;
        QVariantList covers;
        qint64 firstAt = std::numeric_limits<qint64>::max();
        const auto weigh = [](QHash<QString, QPair<QString, qint64>> &into, const QString &name, qint64 units) {
            const auto key = name.trimmed().toLower();
            if (key.isEmpty() || key == QLatin1String("unknown"))
                return;
            auto &entry = into[key];
            if (entry.first.isEmpty())
                entry.first = name.trimmed();
            entry.second += units;
        };
        const auto ranked = [](const QHash<QString, QPair<QString, qint64>> &from, int count) {
            QList<QPair<QString, qint64>> list(from.begin(), from.end());
            std::sort(list.begin(), list.end(), [](const auto &a, const auto &b) { return a.second != b.second ? a.second > b.second : a.first < b.first; });
            QVariantList out;
            for (int i = 0; i < std::min<int>(count, int(list.size())); ++i)
                out.append(QVariantMap{{"name", list[i].first}, {"units", list[i].second}});
            return out;
        };
        // Units from series that know their genres or author: many library
        // entries never had their details fetched, so the genre and author
        // slides only count when most of the year is covered.
        qint64 allUnits = 0, genreUnits = 0, bookUnits = 0, authorUnits = 0;
        for (const auto &value : rows) {
            auto row = value.toMap();
            const auto media = row.value("media").toString();
            const auto units = row.value("units").toLongLong();
            const auto genreList = row.take("genres").toString().split(QStringLiteral(", "), Qt::SkipEmptyParts);
            for (const auto &genre : genreList)
                weigh(genres, genre, units);
            allUnits += units;
            if (!genreList.isEmpty())
                genreUnits += units;
            if (media != QLatin1String("anime")) {
                bookUnits += units;
                const auto author = row.value("author").toString().trimmed();
                weigh(authors, author, units);
                if (!author.isEmpty() && author.compare(QLatin1String("unknown"), Qt::CaseInsensitive) != 0)
                    authorUnits += units;
            }
            row.insert(QStringLiteral("extra"), QJsonDocument::fromJson(row.value("extra").toByteArray()).toVariant());
            if (series.size() < 6)
                series.append(row);
            if (const auto cover = row.value(QStringLiteral("cover")).toString(); !cover.isEmpty() && covers.size() < 18)
                covers.append(cover);
            if (seriesCount.contains(media)) {
                seriesCount[media] = seriesCount[media].toInt() + 1;
                auto list = topByMedia[media].toList();
                if (list.size() < 5) {
                    list.append(row);
                    topByMedia[media] = list;
                }
            }
            if (row.value("firstAt").toLongLong() < firstAt) {
                firstAt = row.value("firstAt").toLongLong();
                first = row;
            }
        }
        // Music: time listened, the songs and the artist played most.
        const auto songs = Database::query(QStringLiteral(R"(
            SELECT song, MAX(title) AS title, MAX(artist) AS artist, MAX(cover) AS cover, SUM(seconds) AS seconds,
                   COUNT(DISTINCT day) AS days
            FROM music_plays WHERE day LIKE ? GROUP BY song ORDER BY seconds DESC
        )"),
                                           {QStringLiteral("%1-%").arg(year)});
        qint64 musicSeconds = 0;
        QVariantList topSongs;
        QHash<QString, QPair<QString, qint64>> artists;
        for (const auto &value : songs) {
            const auto row = value.toMap();
            const auto s = row.value("seconds").toLongLong();
            musicSeconds += s;
            if (topSongs.size() < 5)
                topSongs.append(row);
            // Each artist of a song gets its time.
            for (const auto &name : row.value("artist").toString().split(QStringLiteral(", "), Qt::SkipEmptyParts))
                weigh(artists, name, s);
        }
        const QVariantMap music{{"seconds", musicSeconds}, {"songs", int(songs.size())}, {"top", topSongs},
                                {"artist", ranked(artists, 1).value(0)}};

        return QVariantMap{{"year", year},
                           {"music", music},
                           {"total", totals(days, from.toString(Qt::ISODate), to.toString(Qt::ISODate))},
                           {"months", months},
                           {"weekdays", weekdays},
                           {"activeDays", activeDays},
                           {"longestStreak", streaks(days, to).second},
                           {"bestDay", bestDay},
                           {"bestDaySeconds", std::max<qint64>(0, bestDaySeconds)},
                           {"top", series},
                           {"covers", covers},
                           {"topByMedia", topByMedia},
                           {"seriesCount", seriesCount},
                           {"series", int(rows.size())},
                           {"genres", genreUnits * 2 >= allUnits ? ranked(genres, 5) : QVariantList()},
                           {"author", authorUnits * 2 >= bookUnits ? ranked(authors, 1).value(0) : QVariant()},
                           {"first", first}};
    });
}

} // namespace sc
