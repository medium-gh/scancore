#include "Downloads.h"

#include "Library.h"
#include "core/Database.h"
#include "sources/local/ComicExport.h"
#include "sources/local/Local.h"

#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QRegularExpression>
#include <algorithm>

namespace sc {
namespace {

// These are links to the reader's files. Never give them an app-owned
// export record or let the automatic Mihon scan take ownership of them.
const QString archivePrefix = QStringLiteral("reindex:cbz:");
const QString imagesPrefix = QStringLiteral("reindex:dir:");

bool usable(const local::Entry &entry) {
    return entry.path.startsWith("content:") || !QFileInfo(entry.path).isSymLink();
}

QString child(const QString &parent, const QString &name) {
    if (!parent.isEmpty())
        for (const auto &item : local::entries(parent))
            if (item.dir && item.name == name && usable(item))
                return item.path;
    return {};
}

QList<local::Entry> sortedEntries(const QString &folder) {
    auto items = local::entries(folder);
    const auto order = local::naturalOrder();
    std::sort(items.begin(), items.end(), [&](const auto &a, const auto &b) {
        return order.compare(a.name, b.name) < 0;
    });
    return items;
}

QStringList pictures(const QString &folder) {
    QStringList result;
    // Android document URIs may contain only an opaque ID. Sort display names.
    for (const auto &item : sortedEntries(folder))
        if (!item.dir && item.size != 0 && local::isImage(item.name) && usable(item))
            result.append(item.path);
    return result;
}

bool hasPages(const local::Entry &file) {
    if (file.dir) return !pictures(file.path).isEmpty();
    if (!file.size) return false;
    const auto names = local::zipEntries(file.path);
    return std::any_of(names.cbegin(), names.cend(), [](const QString &name) {
        return !name.startsWith("__MACOSX/") && local::isImage(name);
    });
}

// Only whole, recognizable chapter labels are numbers. "Special 2",
// "Vol 1 Ch 2" and a duplicate "(2)" must never become chapter 2.
QString matchName(const QString &name) {
    static const QRegularExpression numeric(
        QStringLiteral(R"(^(?:ch(?:apter)?\.?\s*)?#?0*(\d+)(?:\.(\d+))?$)"),
        QRegularExpression::CaseInsensitiveOption);
    const auto trimmed = name.simplified();
    const auto match = numeric.match(trimmed);
    if (!match.hasMatch()) return "title:" + trimmed.toCaseFolded();
    auto fraction = match.captured(2);
    while (fraction.endsWith('0')) fraction.chop(1);
    return "number:" + match.captured(1) + "." + fraction;
}

QVariantMap scan(const QString &id, QString folder, const QVariantList &choices, bool apply) {
    const auto title = Database::scalar("SELECT title FROM series WHERE media='comic' AND id=?", {id}).toString();
    if (title.isEmpty()) throw Error(QObject::tr("Open the comic and refresh its chapter list first."));
    if (folder.isEmpty()) {
        const auto root = Database::pref("setting.comicDownloadFolder").toString();
        folder = child(child(root, "SCANCORE"), local::comicFolderName(title));
    }
    if (folder.isEmpty()) {
        if (apply) throw Error(QObject::tr("Choose the series folder again."));
        return {{"rows", QVariantList()}, {"units", QVariantList()}};
    }
    if (!folder.startsWith("content:") && (!QDir(folder).isAbsolute() || QFileInfo(folder).isSymLink()))
        throw Error(QObject::tr("Choose the series folder directly."));

    QSet<QString> busy, linked;
    for (const auto &v : Database::query("SELECT unit_key, path FROM downloads WHERE series_id=? AND status != 'failed'", {id})) {
        const auto row = v.toMap();
        busy.insert(row.value("unit_key").toString());
        linked.insert(row.value("path").toString());
    }
    QVariantList units;
    QHash<QString, QVariantMap> available;
    QHash<QString, QSet<QString>> byName;
    for (const auto &v : Library::cachedUnits(id)) {
        const auto unit = v.toMap();
        const auto key = unit.value("key").toString();
        if (unit.value("removed").toBool() || key.isEmpty()) continue;
        const auto number = unit.value("number").toString();
        const auto label = unit.value("title").toString();
        if (!label.isEmpty()) byName[matchName(local::comicFolderName(label))].insert(key);
        if (!number.isEmpty()) byName[matchName(number)].insert(key);
        if (busy.contains(key)) continue;
        units.append(unit);
        available.insert(key, unit);
    }
    QHash<QString, QString> requested;
    QSet<QString> chosen;
    for (const auto &v : choices) {
        const auto item = v.toMap();
        const auto path = item.value("path").toString();
        const auto key = item.value("key").toString();
        if (!available.contains(key) || chosen.contains(key) || requested.contains(path))
            throw Error(QObject::tr("The chapter list changed. Scan again."));
        requested.insert(path, key);
        chosen.insert(key);
    }

    QVariantList rows;
    QHash<QString, int> claims;
    int skipped = 0;
    for (const auto &file : sortedEntries(folder)) {
        if (!usable(file) || (!file.dir && !file.name.endsWith(".cbz", Qt::CaseInsensitive))) continue;
        const auto path = (file.dir ? imagesPrefix : archivePrefix) + file.path;
        if (apply && !requested.contains(path)) continue;
        if (linked.contains(path) || !hasPages(file)) {
            ++skipped;
            continue;
        }
        const auto name = file.dir ? file.name : file.name.chopped(4);
        const auto candidates = byName.value(matchName(name));
        QString key;
        if (candidates.size() == 1 && available.contains(*candidates.begin())) key = *candidates.begin();
        if (!key.isEmpty()) ++claims[key];
        rows.append(QVariantMap{{"path", path}, {"name", file.name}, {"key", key},
                                {"conflict", !candidates.isEmpty() && key.isEmpty()}});
    }
    if (!apply) {
        for (auto &v : rows) {
            auto row = v.toMap();
            if (claims.value(row.value("key").toString()) > 1) {
                row.insert("key", QString());
                row.insert("conflict", true);
                v = row;
            }
        }
        return {{"folder", folder}, {"rows", rows}, {"units", units}, {"skipped", skipped}};
    }

    // Re-enumerate on Apply and only use paths returned by the filesystem.
    // Either all selected links still fit or none of the changes survive.
    if (rows.size() != requested.size() || rows.isEmpty())
        throw Error(QObject::tr("Files changed or are unreadable. Scan again."));
    Database::transaction([&] {
        for (const auto &v : rows) {
            const auto path = v.toMap().value("path").toString();
            const auto key = requested.value(path);
            Database::exec(QStringLiteral(R"(
                INSERT INTO downloads(series_id, unit_key, unit_title, unit_url, status, done, total, path, created_at)
                SELECT series_id, unit_key, title, url, 'done', 1, 1, ?, ? FROM units
                WHERE series_id=? AND unit_key=? AND COALESCE(removed, 0)=0
                AND NOT EXISTS (SELECT 1 FROM downloads WHERE series_id=? AND path=?)
                ON CONFLICT(series_id, unit_key) DO UPDATE SET
                    unit_title=excluded.unit_title, unit_url=excluded.unit_url, status='done',
                    path=excluded.path, error=NULL, done=1, total=1, created_at=excluded.created_at
                WHERE downloads.status='failed'
            )"), {path, Database::now(), id, key, id, path});
            if (Database::scalar("SELECT changes()").toInt() != 1)
                throw Error(QObject::tr("Downloads changed. Scan again."));
        }
    });
    return {{"linked", int(rows.size())}};
}
} // namespace

Task *Downloads::reindexComics(const QString &seriesId, const QString &folder, const QVariantList &choices, bool apply) {
    auto *task = Task::run([seriesId, folder, choices, apply]() -> QVariant {
        return scan(seriesId, folder, choices, apply);
    });
    if (apply) task->then(this, [this](const QVariant &) { notify(); });
    return task;
}

QVariantList Downloads::reindexedPanels(const QString &path) {
    QJsonObject record;
    if (path.startsWith(archivePrefix))
        record.insert("cbz", path.mid(archivePrefix.size()));
    else if (path.startsWith(imagesPrefix))
        record.insert("images", QJsonArray::fromStringList(pictures(path.mid(imagesPrefix.size()))));
    QVariantList result;
    try {
        for (const auto &url : local::comicPages(record))
            result.append(QVariantMap{{"url", url}, {"width", 0}, {"height", 0}});
    } catch (const Error &) {
        // Original moved or removed. The reader can still use the source.
    }
    return result;
}
} // namespace sc
