#include "Rescue.h"

#include "Database.h"
#include "Http.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlQuery>
#include <QThread>

#include <limits>
#include <tuple>

namespace sc::rescue {

namespace {

QString marker(const QString &db) { return db + QStringLiteral(".suspect"); }
QString keptOf(const QString &db) { return db + QStringLiteral(".damaged"); }

Error noRoom() { return Error(QObject::tr("The library file is damaged and a new one could not be made. Check free space.")); }

// A connection of its own, gone with it.
class Side {
public:
    explicit Side(const QString &path, bool readOnly = false) : m_name(QStringLiteral("rescue-") + path) {
        db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), m_name);
        db.setDatabaseName(path);
        if (readOnly)
            db.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY"));
        ok = db.open();
    }
    ~Side() {
        db.close();
        db = QSqlDatabase();
        QSqlDatabase::removeDatabase(m_name);
    }
    Q_DISABLE_COPY_MOVE(Side)
    QSqlDatabase db;
    bool ok = false;

private:
    QString m_name;
};

QStringList columns(const QSqlDatabase &db, const QString &table) {
    QStringList out;
    QSqlQuery q(db);
    if (q.exec(QStringLiteral("PRAGMA table_info(%1)").arg(table)))
        while (q.next())
            out.append(q.value(1).toString());
    return out;
}

// The rows of one table that `from` still gives. A broken page ends a
// reading there: it goes on behind it.
void copyRows(const QSqlDatabase &from, QSqlDatabase &to, const QString &table) {
    QStringList both;
    const auto there = columns(from, table);
    for (const auto &column : columns(to, table))
        if (there.contains(column))
            both.append(QLatin1Char('"') + column + QLatin1Char('"'));
    if (both.isEmpty())
        return;
    const auto names = both.join(QLatin1Char(','));
    QSqlQuery put(to);
    if (!put.prepare(QStringLiteral("INSERT OR IGNORE INTO %1 (%2) VALUES (%3)")
                         .arg(table, names, QStringList(both.size(), QStringLiteral("?")).join(QLatin1Char(',')))))
        return;
    // From `low` up to `high` or the other way: whether all of it came, and
    // the last row that did.
    qint64 low = std::numeric_limits<qint64>::min(), high = std::numeric_limits<qint64>::max();
    const auto rows = QStringLiteral("SELECT rowid, %1 FROM %2 WHERE rowid >= ? AND rowid <= ? ORDER BY rowid %3").arg(names, table);
    const auto read = [&](bool forward) {
        QSqlQuery q(from);
        q.setForwardOnly(true);
        qint64 last = forward ? low : high;
        q.prepare(rows.arg(forward ? QStringLiteral("ASC") : QStringLiteral("DESC")));
        q.addBindValue(low);
        q.addBindValue(high);
        if (!q.exec())
            return std::pair(false, last);
        while (q.next()) {
            last = q.value(0).toLongLong();
            for (qsizetype i = 0; i < both.size(); ++i)
                put.bindValue(int(i), q.value(int(i) + 1));
            // SQLite's "disk I/O error" and "disk full". (A row it does not
            // take for another reason is left out.)
            if (!put.exec())
                if (const int code = put.lastError().nativeErrorCode().toInt() & 0xff; code == 10 || code == 13)
                    throw noRoom();
        }
        return std::pair(!q.lastError().isValid(), last);
    };
    auto [whole, last] = read(true);
    if (whole)
        return;
    low = std::max<qint64>(0, last);
    std::tie(whole, last) = read(false);
    if (whole)
        return;
    high = last;
    // What lies between two broken places: from where the first one is over.
    QSqlQuery look(from);
    look.setForwardOnly(true);
    if (!look.prepare(rows.arg(QStringLiteral("ASC LIMIT 1"))))
        return;
    while (low < high) {
        qint64 far = 1;
        const auto fine = [&](qint64 at) {
            look.bindValue(0, at);
            look.bindValue(1, high);
            const bool good = look.exec() && (look.next() || !look.lastError().isValid());
            look.finish();
            return good;
        };
        // (One by one over what a page can hold, then in longer steps.)
        while (far < high - low && !fine(low + far))
            far = far < 512 ? far + 1 : far > (high - low) / 2 ? high - low : far * 2;
        if (far >= high - low)
            return;
        low += far;
        std::tie(whole, last) = read(true);
        if (whole)
            return;
        low = std::max(low, last);
    }
}

int titles(const QSqlDatabase &db) {
    QSqlQuery q(db);
    return q.exec(QStringLiteral("SELECT COUNT(*) FROM library l JOIN series s ON s.id = l.series_id")) && q.next() ? q.value(0).toInt() : 0;
}

bool sound(const QSqlDatabase &db) {
    QSqlQuery q(db);
    return q.exec(QStringLiteral("PRAGMA quick_check(1)")) && q.next() && q.value(0).toString() == QLatin1String("ok");
}

// The copies there may be, the newest first: the daily ones (App::saveRecovery),
// where `now` still says they are kept, and those made before an upgrade or a
// restore.
QStringList copiesOf(const QString &db, const QSqlDatabase &now) {
    auto files = QDir(QFileInfo(db).absolutePath() + QStringLiteral("/recovery"))
                     .entryInfoList({QStringLiteral("*.scancore")}, QDir::Files | QDir::NoSymLinks);
    QSqlQuery q(now);
    if (q.exec(QStringLiteral("SELECT key, value FROM prefs WHERE key LIKE 'recovery.%.folder'")))
        while (q.next()) {
            const auto folder = QJsonDocument::fromJson(q.value(1).toByteArray()).object().value(QStringLiteral("v")).toString();
            if (!folder.isEmpty())
                files += QDir(folder).entryInfoList({q.value(0).toString().chopped(7) + QStringLiteral("-*.scancore")}, QDir::Files | QDir::NoSymLinks);
        }
    for (const auto *end : {".before-update", ".previous"})
        if (const QFileInfo file(db + QLatin1String(end)); file.exists())
            files.append(file);
    std::sort(files.begin(), files.end(), [](const QFileInfo &a, const QFileInfo &b) { return a.lastModified() > b.lastModified(); });
    QStringList out;
    for (const auto &file : std::as_const(files))
        out.append(file.absoluteFilePath());
    return out;
}

// Windows gives a file up only once nobody has it open any more (a virus
// scanner, a connection that was still being made).
bool rename(const QString &from, const QString &to) {
    for (int tried = 0; tried < 20; ++tried) {
        if (QFile::rename(from, to))
            return true;
        QThread::msleep(150);
    }
    return false;
}

} // namespace

void suspect(const QString &db) {
    QFile file(marker(db));
    if (!file.exists() && file.open(QIODevice::WriteOnly))
        qWarning("The library file looks damaged; it is looked through at the next start");
}

bool suspected(const QString &db) { return QFile::exists(marker(db)); }

bool unfinished(const QString &db) {
    QFile file(marker(db));
    return QFile::exists(keptOf(db)) && file.open(QIODevice::ReadOnly) && file.readAll() == "moved";
}

bool damaged(const QString &db) {
    if (!QFileInfo(db).size())
        return false;
    const Side side(db);
    if (!side.ok)
        return false;
    QSqlQuery q(side.db);
    if (!q.exec(QStringLiteral("PRAGMA quick_check(1)")) || !q.next()) {
        // (Busy or not allowed is something else.)
        const int code = q.lastError().nativeErrorCode().toInt() & 0xff;
        return code == 11 || code == 26;
    }
    return q.value(0).toString() != QLatin1String("ok");
}

Result repair(const QString &db) {
    Result out;
    out.kept = keptOf(db);
    Database::close();
    static const QStringList parts{QString(), QStringLiteral("-wal"), QStringLiteral("-shm")};
    const bool again = unfinished(db);
    if (again) {
        // What was begun in its place goes; what had not moved yet, moves.
        const bool begun = QFile::exists(db);
        for (const auto &part : parts)
            if (!begun && !QFile::exists(out.kept + part))
                rename(db + part, out.kept + part);
            else
                QFile::remove(db + part);
    } else {
        for (const auto &part : parts)
            QFile::remove(out.kept + part);
        // (Said first: from the moment the file has moved, it is under way.)
        QFile note(marker(db));
        if (!note.open(QIODevice::WriteOnly) || note.write("moved") != 5)
            throw noRoom();
        note.close();
        for (const auto &part : parts)
            if (QFile::exists(db + part) && !rename(db + part, out.kept + part)) {
                // Put back what moved already: it is looked at again next time.
                for (const auto &moved : parts)
                    if (!QFile::exists(db + moved))
                        QFile::rename(out.kept + moved, db + moved);
                throw Error(QObject::tr("The library file is damaged and could not be moved. Restart the device and try again."));
            }
    }

    Database::open(db);
    Database::close();
    {
        Side now(db);
        if (!now.ok)
            throw noRoom();
        QSqlQuery q(now.db);
        q.exec(QStringLiteral("PRAGMA foreign_keys=OFF"));
        QStringList tables;
        if (q.exec(QStringLiteral("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name <> 'cache'")))
            while (q.next())
                tables.append(q.value(0).toString());
        const auto take = [&](const QString &path) {
            Side from(path);
            if (!from.ok)
                return;
            now.db.transaction();
            for (const auto &table : tables)
                copyRows(from.db, now.db, table);
            if (!now.db.commit())
                throw noRoom();
        };
        take(out.kept);
        const int own = titles(now.db);
        // What could not be read any more, from the newest copy that has it.
        // (One of the same library: a row that is here stays as it is.)
        for (const auto &copy : copiesOf(db, now.db)) {
            if (!QFileInfo(copy).size())
                continue;
            bool usable = false;
            {
                const Side side(copy, true);
                usable = side.ok && sound(side.db) && titles(side.db) > 0;
            }
            if (!usable)
                continue;
            take(copy);
            break;
        }
        // Rows of a title nothing is known of any more.
        for (const auto &table : std::as_const(tables))
            if (table != QLatin1String("series") && columns(now.db, table).contains(QStringLiteral("series_id"))) {
                QSqlQuery keys(now.db);
                if (keys.exec(QStringLiteral("PRAGMA foreign_key_list(%1)").arg(table)) && keys.next()) {
                    keys.finish();
                    keys.exec(QStringLiteral("DELETE FROM %1 WHERE series_id NOT IN (SELECT id FROM series)").arg(table));
                }
            }
        out.titles = titles(now.db);
        out.copied = std::max(0, out.titles - own);
    }
    QFile::remove(marker(db));
    Database::open(db);
    return out;
}

} // namespace sc::rescue
