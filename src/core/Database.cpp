#include "Database.h"

#include "Http.h"

#include <QDateTime>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QRecursiveMutex>
#include <QRegularExpression>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QThread>
#include <QUuid>

#include <atomic>

namespace sc {

namespace {

QString g_path;
QRecursiveMutex g_writeLock;

// Schema migrations, applied in order. Never edit a shipped step; append.
const char *const kMigrations[] = {
    R"(
    CREATE TABLE series (
        id TEXT PRIMARY KEY,
        media TEXT NOT NULL,
        source TEXT NOT NULL,
        source_url TEXT NOT NULL,
        title TEXT NOT NULL,
        cover TEXT,
        description TEXT,
        author TEXT,
        status TEXT,
        genres TEXT,
        extra TEXT,
        updated_at INTEGER
    );
    CREATE TABLE units (
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        idx INTEGER NOT NULL,
        number TEXT,
        title TEXT,
        url TEXT,
        released_at TEXT,
        PRIMARY KEY (series_id, unit_key)
    );
    CREATE INDEX units_series ON units(series_id, idx);
    CREATE TABLE library (
        series_id TEXT PRIMARY KEY,
        category TEXT NOT NULL DEFAULT 'reading',
        added_at INTEGER NOT NULL,
        last_checked INTEGER,
        known_units INTEGER NOT NULL DEFAULT 0,
        new_units INTEGER NOT NULL DEFAULT 0,
        latest_title TEXT
    );
    CREATE TABLE progress (
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        unit_title TEXT,
        unit_number TEXT,
        unit_url TEXT,
        position TEXT,
        percent REAL NOT NULL DEFAULT 0,
        completed INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, unit_key)
    );
    CREATE INDEX progress_recent ON progress(updated_at DESC);
    CREATE TABLE prefs (key TEXT PRIMARY KEY, value TEXT);
    CREATE TABLE cache (key TEXT PRIMARY KEY, value BLOB, expires INTEGER NOT NULL);
    CREATE TABLE downloads (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        unit_title TEXT,
        unit_url TEXT,
        status TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        total INTEGER NOT NULL DEFAULT 0,
        error TEXT,
        path TEXT,
        created_at INTEGER NOT NULL,
        UNIQUE (series_id, unit_key)
    );
    )",
    // 2: activity per day (time and finished chapters or episodes, per
    // device so synced devices add up), and what file sync needs to merge
    // libraries: when an entry last changed, and removals.
    R"(
    CREATE TABLE activity (
        day TEXT NOT NULL,
        device TEXT NOT NULL,
        media TEXT NOT NULL,
        seconds INTEGER NOT NULL DEFAULT 0,
        units INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, device, media)
    );
    ALTER TABLE library ADD COLUMN changed_at INTEGER;
    UPDATE library SET changed_at = added_at;
    CREATE TABLE library_removed (series_id TEXT PRIMARY KEY, removed_at INTEGER NOT NULL);
    )",
    // 3: extensions (2.0). Repositories the user added, with the last index
    // read from each; installed extensions and the key that signed them;
    // extensions trusted by hand; each extension source's switch, health
    // and settings.
    R"(
    CREATE TABLE ext_repos (
        url TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        info TEXT NOT NULL,
        packages TEXT,
        etag TEXT,
        modified TEXT,
        refreshed_at INTEGER,
        error TEXT,
        added_at INTEGER NOT NULL
    );
    CREATE TABLE ext_installed (
        kind TEXT NOT NULL,
        pkg TEXT NOT NULL,
        package TEXT NOT NULL,
        repo_url TEXT,
        signers TEXT,
        path TEXT NOT NULL,
        installed_at INTEGER NOT NULL,
        PRIMARY KEY (kind, pkg)
    );
    CREATE TABLE ext_trust (
        kind TEXT NOT NULL,
        pkg TEXT NOT NULL,
        version_code INTEGER NOT NULL,
        signer TEXT NOT NULL,
        PRIMARY KEY (kind, pkg)
    );
    CREATE TABLE ext_sources (
        key TEXT PRIMARY KEY,
        enabled INTEGER NOT NULL DEFAULT 1,
        error TEXT,
        error_at INTEGER,
        ok_at INTEGER
    );
    CREATE TABLE ext_prefs (
        source_key TEXT NOT NULL,
        key TEXT NOT NULL,
        value TEXT,
        PRIMARY KEY (source_key, key)
    );
    )",
    // 4: favourites in the library (2.0), beside its categories (reading,
    // planned, paused, completed, dropped).
    R"(
    ALTER TABLE library ADD COLUMN favourite INTEGER NOT NULL DEFAULT 0;
    )",
    // 5: the notification area (2.0): new chapters, announcements, updates.
    // action is JSON ({seriesId} | {url} | {page}); key replaces an earlier
    // notification about the same thing.
    R"(
    CREATE TABLE notifications (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        kind TEXT NOT NULL,
        key TEXT UNIQUE,
        title TEXT NOT NULL,
        body TEXT,
        action TEXT,
        created_at INTEGER NOT NULL,
        read_at INTEGER
    );
    CREATE INDEX notifications_created ON notifications(created_at);
    )",
    // 6: chapter tools (2.1): who translated a chapter, bookmarked
    // chapters, and each series' own settings (chapter sort and filters,
    // reader options) as JSON.
    R"(
    ALTER TABLE units ADD COLUMN scanlator TEXT;
    CREATE TABLE bookmarks (
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, unit_key)
    );
    CREATE TABLE series_settings (series_id TEXT PRIMARY KEY, value TEXT NOT NULL);
    )",
    // 7: bookmarks and series settings in sync (2.2): when a bookmark was
    // taken off, and when a series' settings last changed, so the latest
    // change on any device wins.
    R"(
    CREATE TABLE bookmarks_removed (
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        removed_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, unit_key)
    );
    ALTER TABLE series_settings ADD COLUMN changed_at INTEGER NOT NULL DEFAULT 0;
    )",
    // 8: anime downloads (2.2): where an episode's video comes from
    // ({source, episodeUrl, animeUrl, number}).
    R"(
    ALTER TABLE downloads ADD COLUMN extra TEXT;
    )",
    // 9: source health (2.3): how each library series' last update checks
    // went, for "this source has not answered for a week" and moves.
    R"(
    CREATE TABLE series_health (
        series_id TEXT PRIMARY KEY,
        last_ok INTEGER,
        failing_since INTEGER,
        failures INTEGER NOT NULL DEFAULT 0,
        last_new INTEGER,
        problem TEXT
    );
    )",
    // 10: songs listened to (2.16), per day, for Wrapped's music slide.
    R"(
    CREATE TABLE music_plays (
        day TEXT NOT NULL,
        song TEXT NOT NULL,
        title TEXT,
        artist TEXT,
        cover TEXT,
        seconds INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, song)
    );
    )",
    // 11: history taken out (2.16.14), so sync and the website do not bring
    // it back: progress saved until cleared_at is gone. scope is a series
    // id, "<media>:*" for one kind's whole history, or "*" for all of it.
    R"(
    CREATE TABLE history_cleared (scope TEXT PRIMARY KEY, cleared_at INTEGER NOT NULL);
    )",
    // 12: time spent in each series (3.1), per device as activity is, for
    // the series page's "read for 3 h" and a chapter's usual time.
    R"(
    CREATE TABLE series_time (
        series_id TEXT NOT NULL,
        device TEXT NOT NULL,
        seconds INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (series_id, device)
    );
    )",
    // 13: chapters a source no longer lists, kept while downloaded or
    // bookmarked here.
    R"(
    ALTER TABLE units ADD COLUMN removed INTEGER NOT NULL DEFAULT 0;
    )",
    // 14: queue order is independent of the download date.
    R"(
    ALTER TABLE downloads ADD COLUMN priority INTEGER NOT NULL DEFAULT 0;
    CREATE INDEX IF NOT EXISTS downloads_queue ON downloads(status, priority DESC, created_at, id);
    )",
    // 15: what a year is told from (Wrapped). A sitting is one stretch with
    // one series, read or watched here, never marked, imported or pulled:
    // seconds leave idle time out, utc_offset is in minutes. A list move is a
    // series put on, moved between or taken off the lists by hand. Songs are
    // kept per device and counted, as they are synced now ('' until the
    // device's own id is put there). finished_at is when a chapter or episode
    // was first finished and never moves.
    R"(
    CREATE TABLE sittings (
        device TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        series_id TEXT NOT NULL,
        ended_at INTEGER NOT NULL,
        seconds INTEGER NOT NULL DEFAULT 0,
        units INTEGER NOT NULL DEFAULT 0,
        utc_offset INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (device, started_at)
    );
    CREATE INDEX sittings_series ON sittings(series_id, started_at);
    CREATE TABLE list_moves (
        series_id TEXT NOT NULL,
        at INTEGER NOT NULL,
        from_list TEXT NOT NULL,
        to_list TEXT NOT NULL,
        device TEXT NOT NULL,
        PRIMARY KEY (series_id, at)
    );
    CREATE TABLE music_plays_by_device (
        day TEXT NOT NULL,
        device TEXT NOT NULL,
        song TEXT NOT NULL,
        title TEXT,
        artist TEXT,
        cover TEXT,
        seconds INTEGER NOT NULL DEFAULT 0,
        plays INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (day, device, song)
    );
    INSERT INTO music_plays_by_device(day, device, song, title, artist, cover, seconds)
        SELECT day, '', song, title, artist, cover, seconds FROM music_plays;
    DROP TABLE music_plays;
    ALTER TABLE music_plays_by_device RENAME TO music_plays;
    ALTER TABLE progress ADD COLUMN finished_at INTEGER;
    )",
    // 16: when a chapter or episode of a library series first turned up, for
    // the Updates page. Its own table: a source's list is written afresh
    // each time it is read.
    R"(
    CREATE TABLE finds (
        series_id TEXT NOT NULL,
        unit_key TEXT NOT NULL,
        found_at INTEGER NOT NULL,
        PRIMARY KEY (series_id, unit_key)
    );
    CREATE INDEX finds_at ON finds(found_at);
    )",
    // 17: the user's own playlists (3.7), their songs as JSON in order.
    // One deleted stays, marked, so other devices delete it too.
    R"(
    CREATE TABLE playlists (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        songs TEXT NOT NULL DEFAULT '[]',
        created_at INTEGER NOT NULL,
        changed_at INTEGER NOT NULL,
        removed INTEGER NOT NULL DEFAULT 0
    );
    )",
};

// Each thread's own connection, named once per thread and closed when the
// thread ends. Named after the thread's id, a new thread given the id of
// one that had ended met that thread's connection ("requested database
// does not belong to the calling thread", then "duplicate connection
// name"), and ended threads kept theirs open.
struct ThreadConnection {
    QString name;
    QSqlDatabase db;
    ~ThreadConnection() {
        // Not the interface thread's: that one ends with the process.
        if (name.isEmpty() || QThread::isMainThread())
            return;
        db.close();
        db = QSqlDatabase();
        QSqlDatabase::removeDatabase(name);
    }
};

QSqlDatabase connection() {
    static std::atomic<quint64> made{0};
    thread_local ThreadConnection mine;
    if (mine.db.isOpen())
        return mine.db;
    if (mine.name.isEmpty())
        mine.name = QStringLiteral("sc-%1").arg(++made);
    mine.db = QSqlDatabase();
    if (QSqlDatabase::contains(mine.name))
        QSqlDatabase::removeDatabase(mine.name);
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), mine.name);
    db.setDatabaseName(g_path);
    db.setConnectOptions(QStringLiteral("QSQLITE_BUSY_TIMEOUT=5000"));
    if (!db.open())
        throw Error(QStringLiteral("Could not open the library database: %1").arg(db.lastError().text()));
    QSqlQuery pragma(db);
    pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
    pragma.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
    pragma.exec(QStringLiteral("PRAGMA foreign_keys=ON"));
    mine.db = db;
    return db;
}

QSqlQuery run(const QString &sql, const QVariantList &binds) {
    auto db = connection();
    QSqlQuery query(db);
    query.setForwardOnly(true);
    if (!query.prepare(sql))
        throw Error(QStringLiteral("Database error: %1").arg(query.lastError().text()));
    for (const auto &value : binds)
        query.addBindValue(value);
    if (!query.exec())
        throw Error(QStringLiteral("Database error: %1").arg(query.lastError().text()));
    return query;
}

bool isWrite(const QString &sql) {
    const auto head = sql.trimmed().left(8).toUpper();
    return !head.startsWith(QLatin1String("SELECT")) && !head.startsWith(QLatin1String("WITH"));
}

} // namespace

void Database::open(const QString &path) {
    g_path = path;
    auto db = connection();
    QSqlQuery query(db);
    if (!query.exec(QStringLiteral("PRAGMA user_version")) || !query.next())
        throw Error(QStringLiteral("Could not read the library schema version: %1").arg(query.lastError().text()));
    int version = query.value(0).toInt();
    query.finish();
    const int target = int(std::size(kMigrations));
    for (; version < target; ++version) {
        if (!db.transaction())
            throw Error(QStringLiteral("Could not begin the library upgrade: %1").arg(db.lastError().text()));
        for (const auto &statement : QString::fromUtf8(kMigrations[version]).split(QLatin1Char(';'))) {
            if (statement.trimmed().isEmpty())
                continue;
            QSqlQuery step(db);
            if (!step.exec(statement)) {
                // A column an earlier or interrupted build already added
                // (the schema number not raised with it): the step is done.
                // Otherwise the library could never open again.
                static const QRegularExpression addColumn(QStringLiteral(R"(^\s*ALTER\s+TABLE\s+\S+\s+ADD\s+COLUMN\s)"),
                                                          QRegularExpression::CaseInsensitiveOption);
                if (addColumn.match(statement).hasMatch()
                    && step.lastError().text().contains(QLatin1String("duplicate column name"), Qt::CaseInsensitive))
                    continue;
                db.rollback();
                throw Error(QStringLiteral("Database upgrade failed: %1").arg(step.lastError().text()));
            }
        }
        QSqlQuery stamp(db);
        if (!stamp.exec(QStringLiteral("PRAGMA user_version = %1").arg(version + 1)) || !db.commit()) {
            const auto error = stamp.lastError().isValid() ? stamp.lastError().text() : db.lastError().text();
            db.rollback();
            throw Error(QStringLiteral("Could not finish the library upgrade: %1").arg(error));
        }
    }
    // The library holds sign-ins (trackers, servers): this user's alone.
    for (const auto *suffix : {"", "-wal", "-shm"})
        if (QFile::exists(path + QLatin1String(suffix)))
            QFile::setPermissions(path + QLatin1String(suffix), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

QString Database::path() { return g_path; }

QVariantList Database::query(const QString &sql, const QVariantList &binds) {
    std::unique_ptr<QMutexLocker<QRecursiveMutex>> lock;
    if (isWrite(sql))
        lock = std::make_unique<QMutexLocker<QRecursiveMutex>>(&g_writeLock);
    auto q = run(sql, binds);
    QVariantList rows;
    if (!q.isSelect())
        return rows;
    const auto record = q.record();
    while (q.next()) {
        QVariantMap row;
        for (int i = 0; i < record.count(); ++i)
            row.insert(record.fieldName(i), q.value(i));
        rows.append(row);
    }
    return rows;
}

QVariantMap Database::one(const QString &sql, const QVariantList &binds) {
    const auto rows = query(sql, binds);
    return rows.isEmpty() ? QVariantMap() : rows.first().toMap();
}

QVariant Database::scalar(const QString &sql, const QVariantList &binds) {
    auto q = run(sql, binds);
    return q.next() ? q.value(0) : QVariant();
}

void Database::exec(const QString &sql, const QVariantList &binds) {
    QMutexLocker lock(&g_writeLock);
    run(sql, binds);
}

void Database::transaction(const std::function<void()> &work) {
    QMutexLocker lock(&g_writeLock);
    auto db = connection();
    if (!db.transaction())
        throw Error(QStringLiteral("The library transaction could not start."));
    try {
        work();
        if (!db.commit())
            throw Error(QStringLiteral("The library changes could not be saved."));
    } catch (...) {
        db.rollback();
        throw;
    }
}

std::optional<QByteArray> Database::cacheGet(const QString &key, bool allowStale) {
    auto q = run(QStringLiteral("SELECT value, expires FROM cache WHERE key = ?"), {key});
    if (!q.next())
        return std::nullopt;
    if (!allowStale && q.value(1).toLongLong() < now())
        return std::nullopt;
    return q.value(0).toByteArray();
}

void Database::cachePut(const QString &key, const QByteArray &value, qint64 ttlSeconds) {
    QMutexLocker lock(&g_writeLock);
    run(QStringLiteral("INSERT INTO cache(key, value, expires) VALUES(?, ?, ?) "
                       "ON CONFLICT(key) DO UPDATE SET value = excluded.value, expires = excluded.expires"),
        {key, value, now() + ttlSeconds});
}

void Database::cacheRemove(const QString &key) {
    QMutexLocker lock(&g_writeLock);
    run(QStringLiteral("DELETE FROM cache WHERE key = ?"), {key});
}

void Database::cachePrune() {
    // Keep expired rows for a week as stale fallbacks when a site is down.
    exec(QStringLiteral("DELETE FROM cache WHERE expires < ?"), {now() - 7 * 86400});
}

QVariant Database::pref(const QString &key, const QVariant &fallback) {
    auto q = run(QStringLiteral("SELECT value FROM prefs WHERE key = ?"), {key});
    if (!q.next())
        return fallback;
    const auto doc = QJsonDocument::fromJson(q.value(0).toByteArray());
    if (doc.isNull())
        return fallback;
    return doc.object().value(QStringLiteral("v")).toVariant();
}

QVariantMap Database::prefs(const QString &prefix) {
    QVariantMap out;
    auto q = run(QStringLiteral("SELECT key, value FROM prefs WHERE substr(key, 1, ?) = ?"), {prefix.size(), prefix});
    while (q.next()) {
        const auto key = q.value(0).toString().mid(prefix.size());
        const auto doc = QJsonDocument::fromJson(q.value(1).toByteArray());
        if (!key.isEmpty() && !doc.isNull())
            out.insert(key, doc.object().value(QStringLiteral("v")).toVariant());
    }
    return out;
}

void Database::setPref(const QString &key, const QVariant &value) {
    QJsonObject wrapper{{"v", QJsonValue::fromVariant(value)}};
    exec(QStringLiteral("INSERT INTO prefs(key, value) VALUES(?, ?) "
                        "ON CONFLICT(key) DO UPDATE SET value = excluded.value"),
         {key, QJsonDocument(wrapper).toJson(QJsonDocument::Compact)});
}

qint64 Database::now() { return QDateTime::currentSecsSinceEpoch(); }

} // namespace sc
