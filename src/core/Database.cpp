#include "Database.h"

#include "Http.h"
#include "Rescue.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDeadlineTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QRecursiveMutex>
#include <QRegularExpression>
#include <QScopeGuard>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QSqlRecord>
#include <QThread>
#include <QThreadPool>
#include <QUuid>
#include <QWaitCondition>

#include <atomic>
#include <memory>
#include <mutex>
#include <utility>
#include <vector>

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
    // 18: the user's own lists a series is on besides library.category
    // (3.7), as ",c-1,c-2,".
    R"(
    ALTER TABLE library ADD COLUMN lists TEXT NOT NULL DEFAULT '';
    )",
};

// One open connection. Its object belongs to no thread while it is idle, and
// to the one that borrowed it meanwhile.
struct Link {
    QString name;
    QSqlDatabase db;
    int round = 0;

    ~Link() {
        db.close();
        db = QSqlDatabase();
        QSqlDatabase::removeDatabase(name);
    }
};

using LinkPtr = std::unique_ptr<Link>;

// Opening the library reads its files and the layout of every table, and on
// Windows the virus scanner looks through a file that changed before it lets
// anyone open it: with a connection of its own for each thread, a comic's
// pages waited ten seconds and more for a new thread to get in. So a few
// connections stay open and go from hand to hand, and further ones are opened
// by a thread nobody waits for.
class Links {
public:
    static Links &all() {
        // Never destroyed: work may still run while the process ends.
        static auto *links = new Links;
        return *links;
    }

    LinkPtr take() {
        // The interface's own thread, whose frames wait with it.
        const bool screen = QThread::isMainThread();
        const QDeadlineTimer until(kPatience);
        QMutexLocker lock(&m_mutex);
        while (m_made > 0 || m_opening) {
            // One is always left for the interface, once there are two.
            if (!m_idle.empty() && (screen || m_idle.size() > 1 || (m_made == 1 && !m_screenWaits))) {
                auto link = std::move(m_idle.back());
                m_idle.pop_back();
                lock.unlock();
                link->db.moveToThread(QThread::currentThread());
                return link;
            }
            more();
            m_screenWaits += screen;
            const bool woken = (screen ? m_forScreen : m_forWork).wait(&m_mutex, until);
            m_screenWaits -= screen;
            if (!woken)
                break;
        }
        // The first of all, or every one has been busy for very long.
        const int round = m_round;
        const auto path = m_path;
        ++m_made;
        lock.unlock();
        try {
            return connect(path, round);
        } catch (...) {
            lock.relock();
            m_made -= round == m_round;
            throw;
        }
    }

    void give(LinkPtr link) {
        link->db.moveToThread(nullptr);
        QMutexLocker lock(&m_mutex);
        if (link->round == m_round && m_made <= kMost) {
            m_idle.push_back(std::move(link));
        } else if (link->round == m_round) {
            --m_made;
        }
        wake();
        lock.unlock();
        // (One too many, or of a library no longer in use: closed here.)
    }

    // Another library from here on.
    void startOver(const QString &path) {
        std::vector<LinkPtr> old;
        QMutexLocker lock(&m_mutex);
        m_path = path;
        ++m_round;
        m_made = 0;
        m_opening = false;
        old.swap(m_idle);
        lock.unlock();
    }

    // The next one, before anybody has to wait for it.
    void getReady() {
        QMutexLocker lock(&m_mutex);
        if (m_made < 2)
            more();
    }

    // Whether none is on its way any more.
    bool opened(int msecs) { return opener().waitForDone(msecs); }

    bool finish(int msecs) {
        {
            QMutexLocker lock(&m_mutex);
            m_finished = true;
        }
        return opened(msecs);
    }

    void trim() {
        for (size_t i = 0; i < size_t(kMost); ++i) {
            QMutexLocker lock(&m_mutex);
            if (i >= m_idle.size() || (m_made > 1 && m_idle.size() < 2))
                return;
            // From the front, given back at the end: each one once.
            auto link = std::move(m_idle.front());
            m_idle.erase(m_idle.begin());
            lock.unlock();
            link->db.moveToThread(QThread::currentThread());
            QSqlQuery(link->db).exec(QStringLiteral("PRAGMA shrink_memory"));
            give(std::move(link));
        }
    }

    std::function<void()> beforeOpening;

private:
#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
    static constexpr int kMost = 5;
#else
    static constexpr int kMost = 7;
#endif
    // Longer than any ordinary statement: then a thread opens one itself.
    static constexpr int kPatience = 2000;

    static QThreadPool &opener() {
        static QThreadPool *pool = [] {
            auto *p = new QThreadPool;
            p->setMaxThreadCount(1);
            p->setExpiryTimeout(2000);
            return p;
        }();
        return *pool;
    }

    static LinkPtr connect(const QString &path, int round) {
        static std::atomic<quint64> made{0};
        auto link = std::make_unique<Link>();
        link->round = round;
        link->name = QStringLiteral("sc-%1").arg(++made);
        link->db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), link->name);
        link->db.setDatabaseName(path);
        link->db.setConnectOptions(QStringLiteral("QSQLITE_BUSY_TIMEOUT=5000"));
        if (!link->db.open())
            throw Error(QStringLiteral("Could not open the library database: %1").arg(link->db.lastError().text()));
        QSqlQuery pragma(link->db);
        pragma.exec(QStringLiteral("PRAGMA journal_mode=WAL"));
        pragma.exec(QStringLiteral("PRAGMA synchronous=NORMAL"));
        pragma.exec(QStringLiteral("PRAGMA foreign_keys=ON"));
        return link;
    }

    // Under the lock: one more, unless there are enough or one is on its way.
    void more() {
        if (m_opening || m_finished || m_made >= kMost)
            return;
        m_opening = true;
        opener().start([this, path = m_path, round = m_round] {
            LinkPtr link;
            try {
                if (beforeOpening)
                    beforeOpening();
                link = connect(path, round);
                link->db.moveToThread(nullptr);
            } catch (const std::exception &) {
                qWarning("A further connection to the library could not be opened");
            }
            QMutexLocker lock(&m_mutex);
            if (round != m_round)
                return;
            m_opening = false;
            if (link) {
                ++m_made;
                m_idle.push_back(std::move(link));
                m_forScreen.wakeOne();
                m_forWork.wakeAll();
            }
        });
    }

    void wake() {
        if (m_screenWaits)
            m_forScreen.wakeOne();
        else
            m_forWork.wakeOne();
    }

    QMutex m_mutex;
    QWaitCondition m_forScreen, m_forWork;
    QString m_path;
    std::vector<LinkPtr> m_idle;
    int m_made = 0, m_round = 0, m_screenWaits = 0;
    bool m_opening = false, m_finished = false;
};

// The connection this thread has borrowed, and how many hold on to it: what
// runs inside a transaction runs on the transaction's own.
thread_local Link *t_link = nullptr;
thread_local int t_holds = 0;

class Lease {
public:
    Lease() {
        if (!t_link)
            t_link = Links::all().take().release();
        ++t_holds;
    }
    ~Lease() {
        if (--t_holds == 0)
            Links::all().give(LinkPtr(std::exchange(t_link, nullptr)));
    }
    Q_DISABLE_COPY_MOVE(Lease)

    QSqlDatabase &db() const { return t_link->db; }
};

// (The lease outlives the query read from it.)
QSqlQuery run(const Lease &lease, const QString &sql, const QVariantList &binds) {
    QSqlQuery query(lease.db());
    query.setForwardOnly(true);
    const auto failed = [&] {
        // SQLite's "malformed" and "not a database", whatever comes with them.
        const int code = query.lastError().nativeErrorCode().toInt() & 0xff;
        if (code == 11 || code == 26)
            rescue::suspect(g_path);
        return Error(QStringLiteral("Database error: %1").arg(query.lastError().text()));
    };
    if (!query.prepare(sql))
        throw failed();
    for (const auto &value : binds)
        query.addBindValue(value);
    if (!query.exec())
        throw failed();
    return query;
}

// The library as it is before a new version changes it: one copy, for
// Settings → Storage. Going on without it is better than not starting.
void copyBefore(QSqlDatabase &db, const QString &path) {
    const auto copy = path + QStringLiteral(".before-update"), part = copy + QStringLiteral(".part");
    QFile::remove(part);
    auto escaped = part;
    escaped.replace(QLatin1Char('\''), QStringLiteral("''"));
    QSqlQuery query(db);
    if (!query.exec(QStringLiteral("VACUUM INTO '%1'").arg(escaped))) {
        qWarning().noquote() << "No copy of the library before its upgrade:" << query.lastError().text();
        QFile::remove(part);
        return;
    }
    QFile::remove(copy);
    QFile::rename(part, copy);
    QFile::setPermissions(copy, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
}

bool isWrite(const QString &sql) {
    const auto head = sql.trimmed().left(8).toUpper();
    return !head.startsWith(QLatin1String("SELECT")) && !head.startsWith(QLatin1String("WITH"));
}

// Through every step since the version it is.
void stepUp(QSqlDatabase &db, int version) {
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
}

} // namespace

void rescue::upgrade(const QString &file) {
    const auto name = QStringLiteral("up-to-date-") + file;
    const auto cleanup = qScopeGuard([&] { QSqlDatabase::removeDatabase(name); });
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
    db.setDatabaseName(file);
    QSqlQuery query(db);
    if (!db.open() || !(query = QSqlQuery(db)).exec(QStringLiteral("PRAGMA user_version")) || !query.next())
        throw Error(QStringLiteral("Could not read the library schema version: %1").arg(db.lastError().text()));
    const int version = query.value(0).toInt();
    query.finish();
    // (It may come from anywhere.)
    query.exec(QStringLiteral("PRAGMA trusted_schema=OFF"));
    stepUp(db, version);
    query.clear();
    db.close();
}

void Database::open(const QString &path) {
    // A further connection may still be on its way as the process ends: Qt's
    // database drivers must not be asked for once the application is gone.
    static std::once_flag atEnd;
    std::call_once(atEnd, [] { qAddPostRoutine([] { Links::all().finish(5000); }); });
    if (g_path != path) {
        Links::all().startOver(path);
        g_path = path;
    }
    const Lease lease;
    auto &db = lease.db();
    QSqlQuery query(db);
    if (!query.exec(QStringLiteral("PRAGMA user_version")) || !query.next())
        throw Error(QStringLiteral("Could not read the library schema version: %1").arg(query.lastError().text()));
    int version = query.value(0).toInt();
    query.finish();
    const int target = int(std::size(kMigrations));
    if (version > 0 && version < target)
        copyBefore(db, path);
    stepUp(db, version);
    // The library holds sign-ins (trackers, servers): this user's alone.
    for (const auto *suffix : {"", "-wal", "-shm"})
        if (QFile::exists(path + QLatin1String(suffix)))
            QFile::setPermissions(path + QLatin1String(suffix), QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    Links::all().getReady();
}

QString Database::path() { return g_path; }

void Database::close() {
    Links::all().startOver(g_path);
    // One still being opened would make a new file where this one was, or take
    // the journal of the next one there away with it as it closes.
    if (!Links::all().opened(20000))
        qWarning("A further connection to the library is still being opened");
}

bool Database::finish(int msecs) { return Links::all().finish(msecs); }

void Database::trim() { Links::all().trim(); }

void Database::beforeOpening(std::function<void()> wait) { Links::all().beforeOpening = std::move(wait); }

Database::Session::Session() {
    g_writeLock.lock();
    try {
        if (!t_link)
            t_link = Links::all().take().release();
    } catch (...) {
        g_writeLock.unlock();
        throw;
    }
    ++t_holds;
}

Database::Session::~Session() {
    if (--t_holds == 0)
        Links::all().give(LinkPtr(std::exchange(t_link, nullptr)));
    g_writeLock.unlock();
}

QVariantList Database::query(const QString &sql, const QVariantList &binds) {
    std::unique_ptr<QMutexLocker<QRecursiveMutex>> lock;
    if (isWrite(sql))
        lock = std::make_unique<QMutexLocker<QRecursiveMutex>>(&g_writeLock);
    const Lease lease;
    auto q = run(lease, sql, binds);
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
    const Lease lease;
    auto q = run(lease, sql, binds);
    return q.next() ? q.value(0) : QVariant();
}

void Database::exec(const QString &sql, const QVariantList &binds) {
    QMutexLocker lock(&g_writeLock);
    run(Lease(), sql, binds);
}

void Database::transaction(const std::function<void()> &work) {
    QMutexLocker lock(&g_writeLock);
    const Lease lease;
    auto &db = lease.db();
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
    const Lease lease;
    auto q = run(lease, QStringLiteral("SELECT value, expires FROM cache WHERE key = ?"), {key});
    if (!q.next())
        return std::nullopt;
    if (!allowStale && q.value(1).toLongLong() < now())
        return std::nullopt;
    return q.value(0).toByteArray();
}

void Database::cachePut(const QString &key, const QByteArray &value, qint64 ttlSeconds) {
    QMutexLocker lock(&g_writeLock);
    run(Lease(), QStringLiteral("INSERT INTO cache(key, value, expires) VALUES(?, ?, ?) "
                                "ON CONFLICT(key) DO UPDATE SET value = excluded.value, expires = excluded.expires"),
        {key, value, now() + ttlSeconds});
}

void Database::cacheRemove(const QString &key) {
    QMutexLocker lock(&g_writeLock);
    run(Lease(), QStringLiteral("DELETE FROM cache WHERE key = ?"), {key});
}

void Database::cachePrune() {
    // Keep expired rows for a week as stale fallbacks when a site is down.
    exec(QStringLiteral("DELETE FROM cache WHERE expires < ?"), {now() - 7 * 86400});
}

QVariant Database::pref(const QString &key, const QVariant &fallback) {
    const Lease lease;
    auto q = run(lease, QStringLiteral("SELECT value FROM prefs WHERE key = ?"), {key});
    if (!q.next())
        return fallback;
    const auto doc = QJsonDocument::fromJson(q.value(0).toByteArray());
    if (doc.isNull())
        return fallback;
    return doc.object().value(QStringLiteral("v")).toVariant();
}

QVariantMap Database::prefs(const QString &prefix) {
    QVariantMap out;
    const Lease lease;
    auto q = run(lease, QStringLiteral("SELECT key, value FROM prefs WHERE substr(key, 1, ?) = ?"), {prefix.size(), prefix});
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
