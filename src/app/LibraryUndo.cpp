#include "app/Library.h"

#include "app/Trackers.h"
#include "core/Database.h"

#include <QDateTime>
#include <QTimer>

namespace sc {

// Undo for changes to many things at once ("Marked 214 read"): the rows of
// the series as they were, put back exactly, half-read places included.
namespace {

// How long the trackers and sync wait for a change of mind (a little longer
// than the message with "Undo" stays), and how long its rows are held for
// someone who keeps the pointer on the message.
constexpr int kWindow = 8000;
constexpr int kHeld = 60000;

const QStringList kLibraryTables{QStringLiteral("library"), QStringLiteral("library_removed"), QStringLiteral("list_moves")};
const QStringList kProgressTables{QStringLiteral("progress"), QStringLiteral("sittings")};

struct Kept {
    QStringList ids;
    bool progress = false;
    qint64 at = 0;        // seconds, as the rows have them
    qint64 settled = 0;
    qint64 until = 0;     // ms
    QHash<QString, QVariantList> rows;   // by table
    QStringList finished; // what the trackers are still to be told of
};

QHash<int, Kept> g_kept;   // interface thread only
int g_next = 0;

void put(const QString &table, const QVariantMap &row) {
    QVariantList values;
    QStringList marks;
    for (const auto &value : row) {
        values.append(value);
        marks.append(QStringLiteral("?"));
    }
    Database::query(QStringLiteral("INSERT OR IGNORE INTO %1(%2) VALUES(%3)")
                        .arg(table, QStringList(row.keys()).join(QLatin1String(", ")), marks.join(QLatin1String(", "))), values);
}

} // namespace

int Library::keep(const QStringList &seriesIds, bool progress) {
    Kept kept;
    kept.ids = seriesIds;
    kept.ids.removeAll(QString());
    kept.progress = progress;
    kept.at = Database::now();
    kept.until = QDateTime::currentMSecsSinceEpoch() + kWindow;
    const auto tables = progress ? kLibraryTables + kProgressTables : kLibraryTables;
    for (const auto &id : std::as_const(kept.ids)) {
        for (const auto &table : tables)
            kept.rows[table] += Database::query(QStringLiteral("SELECT * FROM %1 WHERE series_id = ?").arg(table), {id});
        if (progress)
            kept.rows[QStringLiteral("history_cleared")] += Database::query(QStringLiteral("SELECT * FROM history_cleared WHERE scope = ?"), {id});
    }
    const int token = ++g_next;
    g_kept.insert(token, kept);
    // One change for whoever listens, however many series it touches.
    ++m_batch;
    QTimer::singleShot(0, this, [this, token] { settle(token); });
    return token;
}

void Library::settle(int token) {
    const auto found = g_kept.find(token);
    if (found == g_kept.end() || found->settled)
        return;
    found->settled = Database::now();
    found->until = QDateTime::currentMSecsSinceEpoch() + kWindow;
    if (--m_batch == 0 && m_batchChanged) {
        m_batchChanged = false;
        notifyChanged();
    }
    QTimer::singleShot(kWindow, this, [token] {
        const auto over = g_kept.find(token);
        if (over == g_kept.end())
            return;
        const auto finished = std::exchange(over->finished, {});
        for (const auto &id : finished)
            Trackers::unitFinished(id);
    });
    QTimer::singleShot(kHeld, this, [token] { g_kept.remove(token); });
}

void Library::putBack(int token) {
    if (!g_kept.contains(token))
        return;
    settle(token);
    const auto kept = g_kept.take(token);
    QStringList back;
    Database::transaction([&] {
        for (const auto &id : kept.ids) {
            // Opened and read since: that stays.
            if (kept.progress) {
                Database::query(QStringLiteral("DELETE FROM progress WHERE series_id = ? AND updated_at <= ?"), {id, kept.settled});
                Database::query(QStringLiteral("DELETE FROM history_cleared WHERE scope = ? AND cleared_at >= ?"), {id, kept.at});
            }
            const bool had = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM library WHERE series_id = ?"), {id}).toInt() > 0;
            Database::query(QStringLiteral("DELETE FROM library WHERE series_id = ?"), {id});
            Database::query(QStringLiteral("DELETE FROM library_removed WHERE series_id = ?"), {id});
            Database::query(QStringLiteral("DELETE FROM list_moves WHERE series_id = ? AND at >= ?"), {id, kept.at});
            if (!had)
                back.append(id);
        }
        for (auto table = kept.rows.begin(); table != kept.rows.end(); ++table)
            for (const auto &value : table.value()) {
                auto row = value.toMap();
                // Newer than what another device may have of it by now.
                if (table.key() == QLatin1String("library"))
                    row.insert(QStringLiteral("changed_at"), Database::now());
                put(table.key(), row);
            }
    });
    notifyChanged();
    for (const auto &id : std::as_const(back))
        if (isSaved(id))
            emit saved(id);
}

int Library::undoLeft() {
    const auto now = QDateTime::currentMSecsSinceEpoch();
    qint64 left = 0;
    for (const auto &kept : std::as_const(g_kept))
        left = std::max(left, kept.until - now);
    return int(left);
}

bool Library::tellLater(const QString &seriesId) {
    for (auto &kept : g_kept)
        if (!kept.settled && kept.ids.contains(seriesId)) {
            if (!kept.finished.contains(seriesId))
                kept.finished.append(seriesId);
            return true;
        }
    return false;
}

} // namespace sc
