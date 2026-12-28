#include "Library.h"
#include "sources/servers/Servers.h"
#include "sources/addons/Addon.h"

#include "Activity.h"
#include "Anime.h"
#include "App.h"
#include "Comics.h"
#include "Downloads.h"
#include "Notifications.h"
#include "Novels.h"
#include "Platform.h"
#include "Trackers.h"
#include "Upkeep.h"
#include "core/Database.h"
#include "core/ListOrder.h"
#include "core/Migration.h"
#include "core/Profiles.h"
#include "core/Parallel.h"
#include "core/Text.h"
#include "core/UpdateRules.h"
#include "sources/comics/Registry.h"
#include "sources/novels/Registry.h"
#include "sources/anime/Registry.h"
#include "sources/local/LocalVideos.h"
#include "sources/local/Moved.h"

#include <QObject>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QJsonDocument>
#include <algorithm>
#include <atomic>
#include <memory>
#include <QMutex>
#include <QCollator>
#include <QUuid>
#include <QTimer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QJsonObject>
#include <QLocale>
#include <QNetworkInformation>
#include <QBuffer>
#include <QCryptographicHash>
#include <QDateTime>
#include <QImageReader>
#include <QUrl>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>

namespace sc {

namespace {

QString json(const QVariant &value) {
    if (!value.isValid() || value.isNull())
        return {};
    return QString::fromUtf8(QJsonDocument::fromVariant(value).toJson(QJsonDocument::Compact));
}

QVariant parse(const QVariant &text) {
    const auto doc = QJsonDocument::fromJson(text.toByteArray());
    return doc.isNull() ? QVariant() : doc.toVariant();
}

QVariantMap shapeEntry(QVariantMap row) {
    row.insert(QStringLiteral("position"), parse(row.value(QStringLiteral("position"))));
    row.insert(QStringLiteral("extra"), parse(row.value(QStringLiteral("extra"))));
    row.insert(QStringLiteral("genres"),
               row.value(QStringLiteral("genres")).toString().split(QStringLiteral(", "), Qt::SkipEmptyParts));
    return row;
}

// What the user can change about a series (Edit details).
const char *const kEditable[] = {"title", "description", "author", "status", "genres", "cover"};

// Where the source's own value stays once the user's is shown: "title" →
// "originalTitle".
QString originalKey(const QString &key) { return QStringLiteral("original") + key.front().toUpper() + key.mid(1); }

// Each profile its own.
QString coversDir() { return profiles::ownDir() + QStringLiteral("/covers"); }

// A series' own cover files are "<hash>-<time>.<suffix>": a new one gets a
// new name, so a picture already drawn is not shown from the image cache.
QString coverStem(const QString &seriesId) {
    return QString::fromLatin1(QCryptographicHash::hash(seriesId.toUtf8(), QCryptographicHash::Sha1).toHex().left(24));
}

bool isEmptyValue(const QVariant &value) {
    if (value.typeId() == QMetaType::QVariantList || value.typeId() == QMetaType::QStringList)
        return value.toList().isEmpty();
    return value.toString().trimmed().isEmpty();
}

// The user's changes over a row; file is the series' own cover, if any.
QVariantMap applyEdits(QVariantMap row, const QVariantMap &edits, const QString &file) {
    if (edits.isEmpty() && file.isEmpty())
        return row;
    for (const auto *field : kEditable) {
        const auto key = QString::fromLatin1(field);
        auto value = edits.value(key);
        if (key == QLatin1String("cover") && !file.isEmpty())
            value = QUrl::fromLocalFile(file).toString();
        if (isEmptyValue(value))
            continue;
        if (const auto original = originalKey(key); !row.contains(original))
            row.insert(original, row.value(key));
        if (key == QLatin1String("genres") && value.typeId() == QMetaType::QString)
            value = value.toString().split(QLatin1Char(','), Qt::SkipEmptyParts);
        row.insert(key, value);
    }
    row.insert(QStringLiteral("edited"), true);
    return row;
}

// Every series with details the user changed: {seriesId: edits}. Few rows,
// read once for a whole list.
QHash<QString, QVariantMap> allEdits() {
    QHash<QString, QVariantMap> out;
    for (const auto &value : Database::query(QStringLiteral("SELECT series_id, value FROM series_settings WHERE value LIKE '%\"edited\"%'"))) {
        const auto row = value.toMap();
        const auto edits = parse(row.value(QStringLiteral("value"))).toMap().value(QStringLiteral("edited")).toMap();
        if (!edits.isEmpty())
            out.insert(row.value(QStringLiteral("series_id")).toString(), edits);
    }
    return out;
}

// Rows of a list with the user's changes applied (and their own covers).
QVariantList withAllEdits(const QVariantList &rows) {
    const auto edits = allEdits();
    // The series' own covers, listed once: {stem: newest file}.
    QHash<QString, QString> covers;
    const QDir dir(coversDir());
    for (const auto &name : dir.entryList(QDir::Files, QDir::Name))
        covers.insert(name.section(QLatin1Char('-'), 0, 0), dir.absoluteFilePath(name));
    const auto level = profiles::maturity();
    if (level == profiles::All && edits.isEmpty() && covers.isEmpty())
        return rows;
    QVariantList out;
    out.reserve(rows.size());
    for (const auto &value : rows) {
        const auto row = value.toMap();
        const auto id = row.value(QStringLiteral("id")).toString();
        if (!profiles::allowsSeries(row, level)) continue;
        const auto file = covers.isEmpty() ? QString() : covers.value(coverStem(id));
        out.append(edits.contains(id) || !file.isEmpty() ? applyEdits(row, edits.value(id), file) : row);
    }
    return out;
}

const QString kEntrySelect = QStringLiteral(R"(
    SELECT s.id, s.media, s.source, s.source_url AS sourceUrl, s.title, s.cover, s.description,
           s.author, s.status, s.genres, s.extra,
           l.category, l.lists, l.favourite, l.added_at AS addedAt, l.new_units AS newUnits, l.known_units AS knownUnits,
           l.latest_title AS latestTitle,
           p.unit_key AS unitKey, p.unit_title AS unitTitle, p.unit_number AS unitNumber, p.unit_url AS unitUrl,
           p.position, p.percent, p.completed, p.updated_at AS progressAt
)");

} // namespace

Library::Library(QObject *parent) : QObject(parent) {
    // An own title read or saved for the first time: its file is looked at
    // now, so that it is known again even if it is renamed before the next look.
    const auto note = [this, seen = std::make_shared<QSet<QString>>()](const QString &id) {
        if (id.section(QLatin1Char(':'), 1, 1) != QLatin1String("local") && !id.startsWith(QStringLiteral("anime:%1:").arg(local::kVideosKey)))
            return;
        if (seen->contains(id))
            return;
        seen->insert(id);
        QTimer::singleShot(1500, this, [this] { followOwnFiles(true); });
    };
    connect(this, &Library::saved, this, note);
    connect(this, &Library::progressRecorded, this, note);
}

Library *Library::instance() {
    static auto *library = [] {
        auto *created = new Library;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return library;
}

void Library::refreshCover(const QString &seriesId) {
    static QSet<QString> tried;
    if (tried.contains(seriesId))
        return;
    // An AniList anime: the covers that failed together (a screen of the
    // library) are asked for in one go.
    static const QRegularExpression anilist(QStringLiteral("^anime:anilist:(\\d+)$"));
    if (const auto match = anilist.match(seriesId); match.hasMatch()) {
        tried.insert(seriesId);
        static QList<int> pending;
        pending.append(match.captured(1).toInt());
        if (pending.size() == 1)
            QTimer::singleShot(400, this, [this] {
                runInBackground([this, ids = std::exchange(pending, {})] {
                    try {
                        bool changed = false;
                        const auto covers = Anime::currentCovers(ids);
                        for (auto it = covers.begin(); it != covers.end(); ++it) {
                            if (it.value().isEmpty())
                                continue;
                            const auto id = QStringLiteral("anime:anilist:%1").arg(it.key());
                            if (Database::scalar(QStringLiteral("SELECT cover FROM series WHERE id = ?"), {id}).toString() == it.value())
                                continue;
                            Database::exec(QStringLiteral("UPDATE series SET cover = ? WHERE id = ?"), {it.value(), id});
                            changed = true;
                        }
                        if (changed)
                            QMetaObject::invokeMethod(this, [this] { notifyChanged(); }, Qt::QueuedConnection);
                    } catch (const Error &) {
                    }
                });
            });
        return;
    }
    if (!seriesId.startsWith(QLatin1String("comic:")))
        return;
    tried.insert(seriesId);
    const auto row = seriesRow(seriesId);
    const auto url = row.value(QStringLiteral("sourceUrl")).toString();
    const auto old = row.value(QStringLiteral("cover")).toString();
    if (url.isEmpty())
        return;
    runInBackground([this, seriesId, url, old] {
        try {
            const auto source = comics::Registry::forUrl(url);
            const auto details = source ? source->details(url) : std::nullopt;
            if (!details || details->cover.isEmpty() || details->cover == old)
                return;
            Database::exec(QStringLiteral("UPDATE series SET cover = ? WHERE id = ?"), {details->cover, seriesId});
            Database::exec(QStringLiteral("DELETE FROM cache WHERE key = ?"), {QStringLiteral("comic-details:") + url});
            QMetaObject::invokeMethod(this, [this] { notifyChanged(); }, Qt::QueuedConnection);
        } catch (const Error &) {
        }
    });
}

void Library::notifyChanged() {
    if (m_batch > 0) {
        m_batchChanged = true;
        return;
    }
    ++m_revision;
    emit changed();
}

QString Library::idFor(const QString &media, const QString &source, const QString &key) {
    // Extension links already start with their source key
    // ("mihon:<id>:<link>"); the id is "comic:mihon:<id>:<link>".
    if (!source.isEmpty() && key.startsWith(source) && key.size() > source.size() && key.at(source.size()) == QLatin1Char(':'))
        return QStringLiteral("%1:%2").arg(media, key);
    return QStringLiteral("%1:%2:%3").arg(media, source, key);
}

int Library::unreadUpdates() const {
    return Database::scalar(QStringLiteral("SELECT COALESCE(SUM(new_units), 0) FROM library")).toInt();
}

bool Library::isSaved(const QString &seriesId) const {
    return Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ?"), {seriesId}).isValid();
}

QString Library::category(const QString &seriesId) const {
    return Database::scalar(QStringLiteral("SELECT category FROM library WHERE series_id = ?"), {seriesId}).toString();
}

void Library::upsertSeries(const QVariantMap &shownSeries) {
    // A series as shown (the user's own title or cover over the source's)
    // stores the source's: the changes stay in its settings.
    auto s = shownSeries;
    for (const auto *field : kEditable) {
        const auto key = QString::fromLatin1(field);
        if (const auto original = originalKey(key); s.contains(original))
            s.insert(key, s.value(original));
    }
    auto extra = s.value("extra").toMap();
    for (const auto *flag : {"adult", "isAdult", "nsfw"})
        if (s.contains(flag)) extra.insert(flag, s.value(flag));
    const auto id = s.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        return;
    // Ids are "<media>:<source>:<link>", for summaries without those.
    auto media = s.value(QStringLiteral("media")).toString();
    if (media.isEmpty())
        media = id.section(QLatin1Char(':'), 0, 0);
    auto source = s.value(QStringLiteral("source")).toString();
    if (source.isEmpty())
        source = id.section(QLatin1Char(':'), 1, 1);
    // Keep the source's own restriction when a title is synced to another device.
    if (media == "anime") {
        if (const auto src = anime::Registry::byKey(source); src && src->nsfw())
            extra.insert("nsfw", true);
    } else if (media == "comic") {
        if (const auto src = comics::Registry::byKey(source); src && src->config().nsfw)
            extra.insert("nsfw", true);
    }
    if (!extra.isEmpty()) s.insert("extra", extra);
    // A summary without a link or title (a download or a mark from a page
    // that only had the id) keeps the id's own link: those columns may not
    // be NULL, and a null QString is bound as NULL.
    auto sourceUrl = s.value(QStringLiteral("sourceUrl")).toString();
    if (const auto prefix = media + QLatin1Char(':') + source + QLatin1Char(':'); sourceUrl.isEmpty())
        sourceUrl = id.startsWith(prefix) ? id.mid(prefix.size()) : id.section(QLatin1Char(':'), 2);
    const auto text = [](const QString &value) { return value.isNull() ? QStringLiteral("") : value; };
    auto genres = s.value(QStringLiteral("genres"));
    const auto genreText = genres.typeId() == QMetaType::QStringList || genres.typeId() == QMetaType::QVariantList
                               ? genres.toStringList().join(QStringLiteral(", "))
                               : genres.toString();
    // COALESCE keeps richer details already stored when a sparse summary
    // (for example from a search result) is saved again.
    Database::exec(QStringLiteral(R"(
        INSERT INTO series(id, media, source, source_url, title, cover, description, author, status, genres, extra, updated_at)
        VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            title = COALESCE(NULLIF(excluded.title, ''), series.title),
            cover = COALESCE(NULLIF(excluded.cover, ''), series.cover),
            description = COALESCE(NULLIF(excluded.description, ''), series.description),
            author = COALESCE(NULLIF(excluded.author, ''), series.author),
            status = COALESCE(NULLIF(excluded.status, ''), series.status),
            genres = COALESCE(NULLIF(excluded.genres, ''), series.genres),
            extra = COALESCE(NULLIF(excluded.extra, ''), series.extra),
            updated_at = excluded.updated_at
    )"),
                   {id, text(media), text(source), text(sourceUrl), text(s.value(QStringLiteral("title")).toString()),
                    s.value(QStringLiteral("cover")).toString(), s.value(QStringLiteral("description")).toString(),
                    s.value(QStringLiteral("author")).toString(), s.value(QStringLiteral("status")).toString(),
                    genreText, json(s.value(QStringLiteral("extra"))), Database::now()});
}

// What a library series lists now and did not before (nothing the first time
// its list is read).
static void noteFinds(const QString &seriesId, const QVariantList &units) {
    // An anime's first check only learns its episodes: before it the list
    // counts those watched, not those aired.
    if (Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ? AND (last_checked IS NOT NULL OR series_id NOT LIKE 'anime:%')"),
                         {seriesId}).isNull())
        return;
    QSet<QString> known;
    for (const auto &value : Database::query(QStringLiteral("SELECT unit_key FROM units WHERE series_id = ? AND removed = 0"), {seriesId}))
        known.insert(value.toMap().value(QStringLiteral("unit_key")).toString());
    if (known.isEmpty())
        return;
    QStringList fresh;
    for (const auto &value : units)
        if (const auto key = value.toMap().value(QStringLiteral("key")).toString(); !known.contains(key))
            fresh.append(key);
    // Never more than the list grew by: a source that changed its links
    // would otherwise make every chapter new.
    const int grew = std::max(0, int(units.size() - known.size()));
    if (fresh.size() > grew)
        fresh = fresh.mid(fresh.size() - grew);
    const qint64 now = Database::now();
    for (const auto &key : std::as_const(fresh))
        Database::query(QStringLiteral("INSERT OR IGNORE INTO finds(series_id, unit_key, found_at) VALUES(?, ?, ?)"), {seriesId, key, now});
    if (!fresh.isEmpty())
        Database::query(QStringLiteral("DELETE FROM finds WHERE found_at < ?"), {now - 60 * 86400});
}

QVariantList Library::storeUnits(const QString &seriesId, const QVariantList &units) {
    if (units.isEmpty())
        return units;
    QVariantList merged;
    Database::transaction([&] {
        merged = withKeptUnits(seriesId, units);
        noteFinds(seriesId, units);
        migration::followLinks(seriesId, merged);
        Database::query(QStringLiteral("DELETE FROM units WHERE series_id = ?"), {seriesId});
        int index = 0;
        for (const auto &value : std::as_const(merged)) {
            const auto u = value.toMap();
            Database::query(QStringLiteral("INSERT OR REPLACE INTO units(series_id, unit_key, idx, number, title, url, "
                                           "released_at, scanlator, removed) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)"),
                            {seriesId, u.value(QStringLiteral("key")).toString(), index++,
                             u.value(QStringLiteral("number")).toString(), u.value(QStringLiteral("title")).toString(),
                             u.value(QStringLiteral("url")).toString(), u.value(QStringLiteral("released")).toString(),
                             u.value(QStringLiteral("scanlator")).toString(),
                             u.value(QStringLiteral("removed")).toBool() ? 1 : 0});
        }
    });
    return merged;
}

// The source's new list, with the chapters it no longer lists that are
// downloaded or bookmarked here put back where they were (after the
// chapter they followed), marked removed: a source taking a chapter down
// does not take away the copy on this device.
QVariantList Library::withKeptUnits(const QString &seriesId, const QVariantList &units) {
    // Files on this device: one deleted was meant to go.
    if (seriesId.section(QLatin1Char(':'), 1, 1) == QLatin1String("local"))
        return units;
    QSet<QString> listed;
    for (const auto &value : units)
        listed.insert(value.toMap().value(QStringLiteral("key")).toString());
    QSet<QString> keep;
    for (const auto &value : Database::query(QStringLiteral("SELECT unit_key FROM downloads WHERE series_id = ? AND status = 'done' "
                                                            "UNION SELECT unit_key FROM bookmarks WHERE series_id = ?"),
                                             {seriesId, seriesId}))
        keep.insert(value.toMap().value(QStringLiteral("unit_key")).toString());
    keep.subtract(listed);
    if (keep.isEmpty())
        return units;
    // Each kept chapter goes after the last chapter before it that is
    // still listed ("" for the top).
    QHash<QString, QVariantList> after;
    QString anchor;
    for (const auto &value : cachedUnits(seriesId)) {
        auto u = value.toMap();
        const auto key = u.value(QStringLiteral("key")).toString();
        if (listed.contains(key)) {
            anchor = key;
        } else if (keep.contains(key)) {
            u.insert(QStringLiteral("removed"), true);
            after[anchor].append(u);
        }
    }
    QVariantList merged = after.value(QString());
    for (const auto &value : units) {
        merged.append(value);
        const auto key = value.toMap().value(QStringLiteral("key")).toString();
        if (const auto it = after.constFind(key); it != after.constEnd())
            merged.append(*it);
    }
    return merged;
}

QVariantList Library::cachedUnits(const QString &seriesId) {
    auto rows = Database::query(QStringLiteral("SELECT unit_key AS key, number, title, url, released_at AS released, scanlator, removed "
                                               "FROM units WHERE series_id = ? ORDER BY idx"),
                                {seriesId});
    // Only the kept ones carry the mark.
    for (auto &value : rows) {
        auto u = value.toMap();
        if (u.value(QStringLiteral("removed")).toInt())
            u.insert(QStringLiteral("removed"), true);
        else
            u.remove(QStringLiteral("removed"));
        value = u;
    }
    return rows;
}

namespace {

lists::Placed placedOf(const QVariantMap &row) {
    return lists::placed(row.value(QStringLiteral("category")).toString(), row.value(QStringLiteral("lists")).toString());
}

void writeLists(const QString &seriesId, const lists::Placed &at) {
    Database::query(QStringLiteral("UPDATE library SET category = ?, lists = ?, changed_at = ? WHERE series_id = ?"),
                    {at.main, lists::packed(at.more), Database::now(), seriesId});
}

} // namespace

void Library::save(const QVariantMap &series) {
    const auto id = series.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        return;
    // Called from QML: a series it cannot store (no source) is refused,
    // not thrown through the interface (which ends the app).
    bool added = false;
    try {
        upsertSeries(series);
        const auto known = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM units WHERE series_id = ?"), {id}).toInt();
        // The list new series go to (Settings → Library), if it is still there.
        auto list = QStringLiteral("reading");
        const auto chosen = App::instance()->settings().value(QStringLiteral("newSeriesList")).toString();
        const auto custom = storedCategories();
        if (builtinCategories().contains(chosen) ||
            std::any_of(custom.begin(), custom.end(), [&](const QVariant &c) { return c.toMap().value(QStringLiteral("id")).toString() == chosen; }))
            list = chosen;
        added = !isSaved(id);
        Database::transaction([&] {
            if (added)
                Activity::listMoved(id, QString(), list);
            Database::query(QStringLiteral("INSERT INTO library(series_id, category, added_at, known_units, changed_at) "
                                           "VALUES(?, ?, ?, ?, ?) ON CONFLICT(series_id) DO UPDATE SET changed_at = excluded.changed_at"),
                            {id, list, Database::now(), known, Database::now()});
            Database::query(QStringLiteral("DELETE FROM library_removed WHERE series_id = ?"), {id});
        });
    } catch (const Error &e) {
        qWarning("Library: %s could not be saved: %s", qPrintable(id), e.what());
        return;
    }
    // An add-on the reader lets hear it (addons::libraryEvent).
    if (added)
        if (const auto source = series.value(QStringLiteral("source")).toString(); source.startsWith(QLatin1String("aniyomi:server-")))
            runInBackground([source, url = series.value(QStringLiteral("sourceUrl")).toString()] {
                addons::libraryEvent(source, url, QStringLiteral("libraryAdd"));
            });
    notifyChanged();
    emit saved(id);
}

void Library::remove(const QString &seriesId) {
    if (const auto row = Database::one(QStringLiteral("SELECT source, source_url FROM series WHERE id = ?"), {seriesId});
        row.value(QStringLiteral("source")).toString().startsWith(QLatin1String("aniyomi:server-")))
        runInBackground([source = row.value(QStringLiteral("source")).toString(), url = row.value(QStringLiteral("source_url")).toString()] {
            addons::libraryEvent(source, url, QStringLiteral("libraryRemove"));
        });
    // The removal is kept so file sync can remove it on other devices too.
    Database::transaction([&] {
        Activity::listMoved(seriesId, Database::scalar(QStringLiteral("SELECT category FROM library WHERE series_id = ?"), {seriesId}).toString(), QString());
        Database::query(QStringLiteral("DELETE FROM library WHERE series_id = ?"), {seriesId});
        Database::query(QStringLiteral("INSERT OR REPLACE INTO library_removed(series_id, removed_at) VALUES(?, ?)"),
                        {seriesId, Database::now()});
    });
    notifyChanged();
    emit removed(seriesId);
}

QStringList Library::lists(const QString &seriesId) const {
    const auto row = Database::one(QStringLiteral("SELECT category, lists FROM library WHERE series_id = ?"), {seriesId});
    return row.isEmpty() ? QStringList() : placedOf(row).all();
}

QVariantMap Library::listCounts(const QStringList &seriesIds) const {
    QVariantMap out;
    for (const auto &seriesId : seriesIds)
        for (const auto &list : lists(seriesId))
            out.insert(list, out.value(list).toInt() + 1);
    return out;
}

void Library::setOnList(const QStringList &seriesIds, const QString &list, bool on) {
    bool changed = false;
    Database::transaction([&] {
        for (const auto &id : seriesIds) {
            const auto row = Database::one(QStringLiteral("SELECT category, lists FROM library WHERE series_id = ?"), {id});
            if (row.isEmpty())
                continue;
            const auto before = placedOf(row), after = lists::put(before, list, on);
            if (before == after)
                continue;
            Activity::listMoved(id, before.main, after.main);
            writeLists(id, after);
            changed = true;
        }
    });
    if (changed)
        notifyChanged();
}

namespace {

QMutex g_categoriesMutex;
const QString kCategoriesKey = QStringLiteral("libraryCategories");

// A new list is checked for new chapters like the built-in reading lists.
void checkListForUpdates(const QString &id) {
    QMetaObject::invokeMethod(
        App::instance(),
        [id] {
            // Unless it is gone again by now.
            const auto own = Library::storedCategories();
            if (std::none_of(own.begin(), own.end(), [&](const QVariant &c) { return c.toMap().value(QStringLiteral("id")) == id; }))
                return;
            auto lists = App::instance()->settings().value(QStringLiteral("updateLists")).toList();
            if (!lists.contains(id)) {
                lists.append(id);
                App::instance()->setSetting(QStringLiteral("updateLists"), lists);
            }
        },
        Qt::QueuedConnection);
}

} // namespace

QVariantList Library::storedCategories() {
    return Database::pref(kCategoriesKey).toMap().value(QStringLiteral("list")).toList();
}

qint64 Library::categoriesChangedAt() {
    return Database::pref(kCategoriesKey).toMap().value(QStringLiteral("changed")).toLongLong();
}

QVariantMap Library::storedListLayout() {
    return Database::pref(kCategoriesKey).toMap().value(QStringLiteral("layout")).toMap();
}

const QStringList &Library::builtinCategories() {
    return lists::builtin();
}

void Library::storeCategories(const QVariantList &categories, qint64 changedAt) {
    storeCategories(categories, changedAt, storedListLayout());
}

void Library::storeCategories(const QVariantList &categories, qint64 changedAt, const QVariantMap &layout) {
    QVariantMap value{{QStringLiteral("list"), categories}, {QStringLiteral("changed"), changedAt}};
    if (!layout.isEmpty())
        value.insert(QStringLiteral("layout"), layout);
    Database::setPref(kCategoriesKey, value);
    QMetaObject::invokeMethod(
        instance(),
        [] {
            ++instance()->m_listsRevision;
            emit instance()->listsChanged();
            instance()->notifyChanged();
        },
        Qt::QueuedConnection);
}

namespace {

QString listId(const QVariant &c) { return c.toMap().value(QStringLiteral("id")).toString(); }

QStringList orderedLists(const QVariantList &custom, const QVariantMap &layout) {
    QStringList all = Library::builtinCategories();
    for (const auto &c : custom)
        all.append(listId(c));
    return lists::ordered(all, layout.value(QStringLiteral("order")).toStringList());
}

// Own lists stored in the shown order too, for older versions and exports.
QVariantList inOrder(QVariantList custom, const QStringList &order) {
    std::stable_sort(custom.begin(), custom.end(),
                     [&](const QVariant &a, const QVariant &b) { return order.indexOf(listId(a)) < order.indexOf(listId(b)); });
    return custom;
}

} // namespace

QVariantMap Library::listLayout() const {
    const auto custom = storedCategories();
    auto layout = storedListLayout();
    layout.insert(QStringLiteral("order"), orderedLists(custom, layout));
    return layout;
}

QString Library::categoryNamed(const QString &name, const QString &media) {
    const auto wanted = name.trimmed();
    if (wanted.isEmpty())
        return QStringLiteral("reading");
    QMutexLocker lock(&g_categoriesMutex);
    // A built-in list under the name it was given here (a backup made
    // after renaming it).
    const auto names = storedListLayout().value(QStringLiteral("names")).toMap();
    for (auto it = names.begin(); it != names.end(); ++it)
        if (it.value().toString().compare(wanted, Qt::CaseInsensitive) == 0)
            return it.key();
    auto list = storedCategories();
    // The same name in another part of the library is another list.
    for (const auto &c : std::as_const(list)) {
        const auto m = c.toMap();
        const auto own = m.value(QStringLiteral("media")).toString();
        if (m.value(QStringLiteral("name")).toString().compare(wanted, Qt::CaseInsensitive) == 0
            && (own.isEmpty() || media.isEmpty() || own == media))
            return listId(c);
    }
    const auto id = QStringLiteral("c-") + QUuid::createUuid().toString(QUuid::Id128).left(10);
    QVariantMap made{{QStringLiteral("id"), id}, {QStringLiteral("name"), wanted.left(60)}};
    if (!media.isEmpty())
        made.insert(QStringLiteral("media"), media);
    list.append(made);
    storeCategories(list, Database::now());
    checkListForUpdates(id);
    return id;
}

QString Library::addCategory(const QString &name, const QString &media) {
    const auto wanted = name.trimmed();
    if (wanted.isEmpty())
        return {};
    return categoryNamed(wanted, media);
}

QVariantMap Library::listMedia() const {
    QVariantMap out;
    for (const auto &row : Database::query(QStringLiteral(
             "SELECT DISTINCT l.category, l.lists, s.media FROM library l JOIN series s ON s.id = l.series_id"))) {
        const auto r = row.toMap();
        const auto kind = r.value(QStringLiteral("media")).toString();
        for (const auto &id : placedOf(r).all())
            if (auto media = out.value(id).toStringList(); !media.contains(kind))
                out.insert(id, media << kind);
    }
    return out;
}

void Library::renameCategory(const QString &id, const QString &name) {
    const auto wanted = name.trimmed().left(60);
    QMutexLocker lock(&g_categoriesMutex);
    auto list = storedCategories();
    if (builtinCategories().contains(id)) {
        auto layout = storedListLayout();
        auto names = layout.value(QStringLiteral("names")).toMap();
        if (wanted.isEmpty())
            names.remove(id);
        else
            names.insert(id, wanted);
        layout.insert(QStringLiteral("names"), names);
        storeCategories(list, Database::now(), layout);
        return;
    }
    if (wanted.isEmpty())
        return;
    for (auto &c : list)
        if (listId(c) == id) {
            auto m = c.toMap();
            m.insert(QStringLiteral("name"), wanted);
            c = m;
        }
    storeCategories(list, Database::now());
}

void Library::removeCategory(const QString &id) {
    if (builtinCategories().contains(id))
        return;
    QMutexLocker lock(&g_categoriesMutex);
    auto list = storedCategories();
    list.removeIf([&](const QVariant &c) { return listId(c) == id; });
    auto layout = storedListLayout();
    for (const auto *key : {"order", "hidden"}) {
        auto ids = layout.value(QLatin1String(key)).toStringList();
        if (ids.removeAll(id) > 0)
            layout.insert(QLatin1String(key), ids);
    }
    storeCategories(list, Database::now(), layout);
    Database::transaction([&] {
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id, category, lists FROM library WHERE category = ? OR lists LIKE ?"),
                                                 {id, QStringLiteral("%,") + id + QStringLiteral(",%")}))
            writeLists(value.toMap().value(QStringLiteral("series_id")).toString(), lists::put(placedOf(value.toMap()), id, false));
    });
    for (const auto *key : {"updateLists", "autoDownloadLists", "autoDownloadEpisodeLists"}) {
        auto lists = App::instance()->settings().value(QLatin1String(key)).toList();
        if (lists.removeAll(id) > 0)
            App::instance()->setSetting(QLatin1String(key), lists);
    }
    if (App::instance()->settings().value(QStringLiteral("libraryCategory")) == id)
        App::instance()->setSetting(QStringLiteral("libraryCategory"), QStringLiteral("all"));
    if (App::instance()->settings().value(QStringLiteral("newSeriesList")) == id)
        App::instance()->setSetting(QStringLiteral("newSeriesList"), QStringLiteral("reading"));
}

void Library::moveCategory(const QString &id, int by, bool skipHidden) {
    QMutexLocker lock(&g_categoriesMutex);
    const auto list = storedCategories();
    auto layout = storedListLayout();
    auto order = orderedLists(list, layout);
    const auto before = order;
    order = lists::moved(order, layout.value(QStringLiteral("hidden")).toStringList(), id, by, skipHidden);
    if (order == before)
        return;
    layout.insert(QStringLiteral("order"), order);
    storeCategories(inOrder(list, order), Database::now(), layout);
}

void Library::setCategoryHidden(const QString &id, bool hidden) {
    {
        QMutexLocker lock(&g_categoriesMutex);
        const auto list = storedCategories();
        auto layout = storedListLayout();
        auto ids = layout.value(QStringLiteral("hidden")).toStringList();
        if (ids.contains(id) == hidden)
            return;
        if (hidden)
            ids.append(id);
        else
            ids.removeAll(id);
        layout.insert(QStringLiteral("hidden"), ids);
        storeCategories(list, Database::now(), layout);
    }
    if (hidden && App::instance()->settings().value(QStringLiteral("libraryCategory")) == id)
        App::instance()->setSetting(QStringLiteral("libraryCategory"), QStringLiteral("all"));
}

bool Library::isFavourite(const QString &seriesId) const {
    return Database::scalar(QStringLiteral("SELECT favourite FROM library WHERE series_id = ?"), {seriesId}).toBool();
}

void Library::setFavourite(const QString &seriesId, bool favourite) {
    Database::exec(QStringLiteral("UPDATE library SET favourite = ?, changed_at = ? WHERE series_id = ?"),
                   {favourite ? 1 : 0, Database::now(), seriesId});
    notifyChanged();
}

void Library::markSeen(const QString &seriesId) {
    // Every series page opening calls this: nothing to see, no change (the
    // pages listening reload on one).
    if (Database::scalar(QStringLiteral("SELECT new_units FROM library WHERE series_id = ?"), {seriesId}).toInt() <= 0)
        return;
    Database::exec(QStringLiteral("UPDATE library SET new_units = 0, known_units = "
                                  "(SELECT COUNT(*) FROM units WHERE series_id = ?) WHERE series_id = ? AND new_units > 0"),
                   {seriesId, seriesId});
    notifyChanged();
}

void Library::markAllSeen() {
    if (unreadUpdates() <= 0)
        return;
    Database::exec(QStringLiteral("UPDATE library SET new_units = 0, known_units = "
                                  "(SELECT COUNT(*) FROM units WHERE units.series_id = library.series_id) WHERE new_units > 0"));
    notifyChanged();
}

// The library page's fields only: a few hundred full rows (descriptions,
// genres, extra) take long to hand to QML, on its thread.
const QString kBriefSelect = QStringLiteral(R"(
    SELECT s.id, s.media, s.source, s.source_url AS sourceUrl, s.title, s.cover,
           l.category, l.lists, l.favourite, l.added_at AS addedAt, l.new_units AS newUnits,
           p.unit_key AS unitKey, p.unit_title AS unitTitle, p.unit_number AS unitNumber,
           p.percent, p.completed, p.updated_at AS progressAt,
           (SELECT COUNT(*) FROM units u WHERE u.series_id = s.id AND u.removed = 0
                AND NOT EXISTS (SELECT 1 FROM progress q WHERE q.series_id = u.series_id AND q.unit_key = u.unit_key AND q.completed)) AS unread,
           CASE WHEN s.media = 'anime' AND json_valid(s.extra) THEN json_extract(s.extra, '$.episodes') END AS episodes,
           CASE WHEN s.media = 'anime' AND json_valid(s.extra)
                THEN json_extract(s.extra, '$.mediaKind') = 'movie' OR json_extract(s.extra, '$.single') END AS film
)");

const QString kLibraryCounts = QStringLiteral(R"(
         , (SELECT COUNT(*) FROM units u WHERE u.series_id = s.id AND u.removed = 0) AS availableUnits,
           (SELECT MAX(CAST(u.number AS REAL)) FROM units u WHERE u.series_id = s.id AND u.removed = 0) AS lastUnit,
           (SELECT COUNT(*) FROM downloads d WHERE d.series_id = s.id AND d.status = 'done'
             AND (s.media <> 'comic' OR EXISTS (SELECT 1 FROM units u WHERE u.series_id = d.series_id
                  AND u.unit_key = d.unit_key AND u.removed = 0))) AS downloaded,
           (SELECT json_extract(v.value, '$.set.id') FROM series_settings v WHERE v.series_id = s.id AND json_valid(v.value)) AS setId,
           (SELECT json_extract(v.value, '$.set.at') FROM series_settings v WHERE v.series_id = s.id AND json_valid(v.value)) AS setAt,
           (SELECT json_extract(v.value, '$.set.name') FROM series_settings v WHERE v.series_id = s.id AND json_valid(v.value)) AS setName,
           (SELECT json_extract(v.value, '$.score') FROM series_settings v WHERE v.series_id = s.id AND json_valid(v.value)) AS ownScore
)");

Task *Library::animeCardStatus() {
    // One background query across saved titles and watch history. Use
    // lastProgress's tie break when several episodes were marked together.
    return Task::run([]() -> QVariant {
        const auto rows = Database::query(QStringLiteral(R"(
            SELECT s.id, l.category, p.unit_number AS episode, p.percent, p.completed,
                   CAST(CASE WHEN json_valid(s.extra) THEN COALESCE(json_extract(s.extra, '$.episodes'), 0) ELSE 0 END AS INTEGER) AS episodes,
                   (SELECT COUNT(*) FROM units u WHERE u.series_id = s.id) AS known,
                   (SELECT COUNT(*) FROM units u WHERE u.series_id = s.id AND NOT EXISTS (SELECT 1 FROM progress q
                        WHERE q.series_id = u.series_id AND q.unit_key = u.unit_key AND q.completed)) AS unwatched
            FROM series s LEFT JOIN library l ON l.series_id = s.id
            LEFT JOIN progress p ON p.rowid = (
                SELECT rowid FROM progress WHERE series_id = s.id
                ORDER BY updated_at DESC, CAST(unit_number AS REAL) DESC, completed DESC, rowid DESC LIMIT 1)
            WHERE s.media = 'anime' AND (p.rowid IS NOT NULL OR l.category IN ('completed','paused','dropped'))
        )"));
        QVariantMap out;
        for (const auto &value : rows) {
            auto row = value.toMap();
            const auto id = row.take(QStringLiteral("id")).toString();
            out.insert(id, row);
        }
        return out;
    });
}

Task *Library::entries(const QString &media, bool brief) {
    return Task::run([media, brief]() -> QVariant {
        const bool compact = brief && profiles::maturity() == profiles::All;
        const auto rows = Database::query((compact ? kBriefSelect : kEntrySelect) + kLibraryCounts + QStringLiteral(R"(
            FROM library l JOIN series s ON s.id = l.series_id
            LEFT JOIN progress p ON p.rowid = (
                -- (As lastProgress: the furthest of those marked together.)
                SELECT rowid FROM progress WHERE series_id = s.id
                ORDER BY updated_at DESC, CAST(unit_number AS REAL) DESC, completed DESC, rowid DESC LIMIT 1)
            WHERE (? = '' OR s.media = ?)
            ORDER BY l.new_units > 0 DESC, COALESCE(p.updated_at, l.added_at) DESC
        )"),
                                          {media.isNull() ? QStringLiteral("") : media, media.isNull() ? QStringLiteral("") : media});
        if (compact)
            return withAllEdits(rows);
        QVariantList out;
        for (const auto &row : rows)
            out.append(shapeEntry(row.toMap()));
        return withAllEdits(out);
    });
}

// A site's word for how a series stands, as one of a few.
static QString standing(const QString &status) {
    const auto s = status.trimmed().toLower();
    if (s.isEmpty())
        return QStringLiteral("unknown");
    if (updates::finishedStatus(s))
        return QStringLiteral("finished");
    if (s.contains(QLatin1String("hiatus")) || s.contains(QLatin1String("hold")) || s.contains(QLatin1String("paus")))
        return QStringLiteral("hiatus");
    if (s.contains(QLatin1String("cancel")) || s.contains(QLatin1String("drop")) || s.contains(QLatin1String("discontin")))
        return QStringLiteral("cancelled");
    if (s.contains(QLatin1String("unknown")))
        return QStringLiteral("unknown");
    return QStringLiteral("ongoing");
}

Task *Library::sift(const QString &media, const QVariantMap &input, const QString &text) {
    const auto rules = App::plain(input).toMap();
    return Task::run([media, rules, text]() -> QVariant {
        const auto rows = withAllEdits(Database::query(QStringLiteral(
            "SELECT s.id, s.source, s.author, s.status, s.genres, EXISTS (SELECT 1 FROM progress p WHERE p.series_id = s.id) AS started "
            "FROM library l JOIN series s ON s.id = l.series_id WHERE s.media = ?"), {media}));
        const auto linked = Trackers::linkedSeries();
        const auto set = [&](const char *key) {
            const auto list = rules.value(QString::fromLatin1(key)).toStringList();
            return QSet<QString>(list.begin(), list.end());
        };
        const auto folded = [](const QSet<QString> &in) {
            QSet<QString> out;
            for (const auto &v : in) out.insert(v.toCaseFolded());
            return out;
        };
        const auto statuses = set("status"), sources = set("sources"), notSources = set("notSources"), from = set("from");
        const auto genres = folded(set("genres")), notGenres = folded(set("notGenres"));
        const bool byLanguage = rules.contains(QStringLiteral("from"));
        const auto tracked = rules.value(QStringLiteral("tracked")).toString(), started = rules.value(QStringLiteral("started")).toString();
        const auto wanted = text.trimmed();
        // Names as first written ("Sci-fi" and "Sci-Fi" are one).
        QHash<QString, QPair<QString, int>> genreCounts;
        QHash<QString, int> statusCounts, sourceCounts;
        QVariantMap ids, named;
        for (const auto &value : rows) {
            const auto row = value.toMap();
            const auto id = row.value(QStringLiteral("id")).toString();
            const auto status = standing(row.value(QStringLiteral("status")).toString());
            const auto source = row.value(QStringLiteral("source")).toString();
            const auto stored = row.value(QStringLiteral("genres"));
            const auto list = stored.typeId() == QMetaType::QString ? stored.toString().split(QStringLiteral(", "), Qt::SkipEmptyParts)
                                                                    : stored.toStringList();
            QSet<QString> has;
            for (const auto &g : list) {
                const auto name = g.trimmed();
                const auto key = name.toCaseFolded();
                if (name.isEmpty() || has.contains(key)) continue;
                has.insert(key);
                auto &count = genreCounts[key];
                if (count.first.isEmpty()) count.first = name;
                ++count.second;
            }
            ++statusCounts[status];
            ++sourceCounts[source];
            if (!wanted.isEmpty() && (row.value(QStringLiteral("author")).toString().contains(wanted, Qt::CaseInsensitive) ||
                                      std::any_of(has.begin(), has.end(), [&](const QString &g) { return g.contains(wanted, Qt::CaseInsensitive); })))
                named.insert(id, true);
            // Every genre asked for, none left out; any one of the statuses
            // and sources.
            const auto is = [](const QString &rule, bool on) { return rule.isEmpty() || on == (rule == QLatin1String("only")); };
            if ((statuses.isEmpty() || statuses.contains(status)) && (sources.isEmpty() || sources.contains(source)) &&
                !notSources.contains(source) && (!byLanguage || from.contains(source)) && has.contains(genres) && !has.intersects(notGenres) &&
                is(tracked, linked.contains(id)) && is(started, row.value(QStringLiteral("started")).toInt() > 0))
                ids.insert(id, true);
        }
        const auto counted = [](const QHash<QString, int> &counts) {
            QVariantList out;
            for (auto it = counts.begin(); it != counts.end(); ++it)
                out.append(QVariantMap{{"value", it.key()}, {"count", it.value()}});
            std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
                return a.toMap().value(QStringLiteral("count")).toInt() > b.toMap().value(QStringLiteral("count")).toInt(); });
            return out;
        };
        QVariantList genreList;
        for (const auto &[name, count] : std::as_const(genreCounts))
            genreList.append(QVariantMap{{"value", name}, {"count", count}});
        std::sort(genreList.begin(), genreList.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value(QStringLiteral("value")).toString().localeAwareCompare(b.toMap().value(QStringLiteral("value")).toString()) < 0; });
        return QVariantMap{{"media", media}, {"text", wanted}, {"ids", ids}, {"named", named},
                           {"statuses", counted(statusCounts)}, {"genres", genreList}, {"sources", counted(sourceCounts)}};
    });
}

namespace {

// Only project the resume target into Continue Reading. Leave History and
// saved progress alone. With no cached anchor (e.g. after a sync), we don't
// know the reader is caught up, so keep the card until a source refresh.
bool advanceComic(QVariantMap &entry) {
    const auto id = entry.value("id").toString();
    const auto last = entry.value("unitKey").toString();
    const auto rows = Database::query(QStringLiteral(R"(
        SELECT u.unit_key, u.number, u.title, u.url, u.scanlator, p.position, p.percent
        FROM units a JOIN units u ON u.series_id = a.series_id AND u.idx >= a.idx
        LEFT JOIN progress p ON p.series_id = u.series_id AND p.unit_key = u.unit_key
        WHERE a.series_id = ? AND a.unit_key = ?
          AND (u.idx = a.idx OR (u.removed = 0 AND COALESCE(p.completed, 0) = 0))
        ORDER BY u.idx
    )"), {id, last});
    if (rows.isEmpty()) return true;
    if (rows.size() == 1) return false;
    const auto settings = Library::instance()->seriesSettings(id);
    const auto hidden = settings.value("hiddenScanlators").toStringList();
    const auto selected = settings.value("scanlator").toString();
    const auto anchor = rows.first().toMap();
    bool numbered = false;
    const auto number = anchor.value("number").toString().toDouble(&numbered);
    for (qsizetype i = 1; i < rows.size(); ++i) {
        const auto row = rows.at(i).toMap();
        const auto group = row.value("scanlator").toString();
        if ((!selected.isEmpty() && selected != group) || hidden.contains(group)) continue;
        bool numeric = false;
        const auto candidate = row.value("number").toString().toDouble(&numeric);
        if (numbered && numeric && number == candidate && group != anchor.value("scanlator").toString()) continue;
        entry.insert("unitKey", row.value("unit_key"));
        entry.insert("unitTitle", row.value("title"));
        entry.insert("unitNumber", row.value("number"));
        entry.insert("unitUrl", row.value("url"));
        entry.insert("position", parse(row.value("position")));
        entry.insert("percent", row.value("percent").toDouble());
        entry.insert("completed", false);
        entry.insert("resumeUnit", row.value("unit_key"));
        return true;
    }
    return false;
}

// Each series once, at its latest progress. Imports, syncs and "mark as
// read" save many chapters or episodes at the same moment: then the furthest
// one counts, not whichever the database happens to list first.
QVariantList historyRows(const QString &media, int limit, int offset = 0) {
    const auto rows = Database::query(QStringLiteral(R"(
        WITH latest AS (
            SELECT *, ROW_NUMBER() OVER (PARTITION BY series_id
                ORDER BY updated_at DESC, CAST(unit_number AS REAL) DESC, completed DESC, rowid DESC) AS rank
            FROM progress WHERE (? = '' OR series_id LIKE ? || ':%')
        )
    )") + kEntrySelect + QStringLiteral(R"(
        FROM latest p JOIN series s ON s.id = p.series_id
        LEFT JOIN library l ON l.series_id = s.id
        WHERE p.rank = 1
        ORDER BY p.updated_at DESC LIMIT ? OFFSET ?
    )"),
                                      // A null QString binds as NULL, which no
                                      // "? = ''" matches: "" for every media.
                                      {media.isNull() ? QStringLiteral("") : media, media.isNull() ? QStringLiteral("") : media, limit, offset});
    QVariantList out;
    for (const auto &row : rows)
        out.append(shapeEntry(row.toMap()));
    return withAllEdits(out);
}

} // namespace

Task *Library::history(const QString &media, int limit) {
    return Task::run([media, limit]() -> QVariant { return historyRows(media, limit); });
}

namespace {

// Lower case without accents: "Pokemon" finds "Pokémon".
QString plainTitle(const QString &title) {
    QString out;
    const auto parts = title.normalized(QString::NormalizationForm_KD);
    out.reserve(parts.size());
    for (const auto c : parts)
        if (!c.isMark())
            out.append(c.toCaseFolded());
    return out.simplified();
}

// How well a title answers the words: 0 it starts with them, 1 a word of it
// does, 2 they are in it, -1 they are not.
int titleRank(const QString &title, const QString &wanted, const QStringList &words) {
    const auto plain = plainTitle(title);
    if (plain.startsWith(wanted))
        return 0;
    for (const auto &word : words)
        if (!plain.contains(word))
            return -1;
    return plain.contains(QLatin1Char(' ') + words.first()) || plain.startsWith(words.first()) ? 1 : 2;
}

} // namespace

Task *Library::find(const QString &text, int limit) {
    return Task::run([text, limit]() -> QVariant {
        const auto wanted = plainTitle(text);
        const auto words = wanted.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        if (words.isEmpty())
            return QVariantList();
        const auto edits = allEdits();
        struct Hit { int rank; bool saved; qint64 at; QString id; };
        QList<Hit> hits;
        for (const auto &value : Database::query(QStringLiteral(R"(
                SELECT s.id, s.title, CASE WHEN s.extra LIKE '%"titles"%' THEN s.extra END AS extra, l.series_id IS NOT NULL AS saved,
                       (SELECT MAX(updated_at) FROM progress WHERE series_id = s.id) AS at
                FROM series s LEFT JOIN library l ON l.series_id = s.id
                WHERE l.series_id IS NOT NULL OR EXISTS(SELECT 1 FROM progress WHERE series_id = s.id))"))) {
            const auto row = value.toMap();
            const auto id = row.value(QStringLiteral("id")).toString();
            QStringList titles{row.value(QStringLiteral("title")).toString()};
            if (edits.contains(id))
                titles.append(edits.value(id).value(QStringLiteral("title")).toString());
            if (const auto extra = row.value(QStringLiteral("extra")); !extra.isNull())
                titles += parse(extra).toMap().value(QStringLiteral("titles")).toStringList();
            int best = -1;
            for (const auto &title : std::as_const(titles))
                if (const int rank = titleRank(title, wanted, words); rank >= 0 && (best < 0 || rank < best))
                    best = rank;
            if (best >= 0)
                hits.append({best, row.value(QStringLiteral("saved")).toBool(), row.value(QStringLiteral("at")).toLongLong(), id});
        }
        std::stable_sort(hits.begin(), hits.end(), [](const Hit &a, const Hit &b) {
            return std::tuple(a.rank, !a.saved, -a.at) < std::tuple(b.rank, !b.saved, -b.at);
        });
        QVariantList out;
        QSet<QString> seen;
        for (const auto &hit : std::as_const(hits)) {
            const auto row = Database::one(kEntrySelect + QStringLiteral(R"(
                FROM series s LEFT JOIN library l ON l.series_id = s.id
                LEFT JOIN progress p ON p.series_id = s.id AND p.updated_at = (SELECT MAX(updated_at) FROM progress WHERE series_id = s.id)
                WHERE s.id = ? ORDER BY CAST(p.unit_number AS REAL) DESC LIMIT 1)"), {hit.id});
            if (row.isEmpty())
                continue;
            // The same series from another source, saved or read later: once.
            const auto key = row.value(QStringLiteral("media")).toString() + QLatin1Char(':') + titleKey(row.value(QStringLiteral("title")).toString());
            if (seen.contains(key))
                continue;
            const auto entry = withAllEdits({shapeEntry(row)});
            if (entry.isEmpty())
                continue;   // not for this profile's age
            seen.insert(key);
            out += entry;
            if (out.size() >= limit)
                break;
        }
        return out;
    });
}

Task *Library::continueItems(const QString &media, int limit) {
    return Task::run([media, limit]() -> QVariant {
        // One entry per title: a series read on several sources, or under a
        // source's changed address, shows only where it was read last.
        // Read page by page until the list is full: an import, a sync or
        // "mark as read" can put many finished or planned series ahead of
        // the ones still going, and a single page left those out (Home's
        // row stopped at a few, and changed with every sync).
        QVariantList out;
        QSet<QString> seen;
        // A few more than asked, so an anime with an episode waiting, watched
        // a while ago, still comes ahead of ones caught up (see below).
        const int wanted = limit + std::max(4, limit / 2);
        const int page = std::max(limit * 4, 50);
        for (int offset = 0; out.size() < wanted && offset < page * 20; offset += page) {
            const auto rows = historyRows(media, page, offset);
            for (const auto &value : rows) {
                auto entry = value.toMap();
                const auto key = entry.value(QStringLiteral("media")).toString() + QLatin1Char(':') +
                                 titleKey(entry.value(QStringLiteral("title")).toString());
                if (seen.contains(key))
                    continue;
                seen.insert(key);
                // Not something being read or watched: planned, on hold,
                // dropped or finished lists (#60), and anime watched to their
                // last episode.
                const auto category = entry.value(QStringLiteral("category")).toString();
                if (category == QLatin1String("planned") || category == QLatin1String("paused") ||
                    category == QLatin1String("dropped") || category == QLatin1String("completed"))
                    continue;
                if (entry.value("media") == "comic" && entry.value("completed").toBool() && !advanceComic(entry))
                    continue;
                const auto extra = entry.value(QStringLiteral("extra")).toMap();
                const bool film = extra.value(QStringLiteral("mediaKind")).toString() == QLatin1String("movie") ||
                                  extra.value(QStringLiteral("single")).toBool();
                const auto position = entry.value(QStringLiteral("position")).toMap();
                const bool barely = position.value(QStringLiteral("type")).toString() == QLatin1String("video") &&
                                    position.value(QStringLiteral("seconds")).toDouble() < 120;
                // A film or a first episode tried for under two minutes: a
                // look, not something being watched. Where it stopped is kept.
                if (entry.value(QStringLiteral("media")).toString() == QLatin1String("anime") && !entry.value(QStringLiteral("completed")).toBool() &&
                    barely && (film || entry.value(QStringLiteral("unitNumber")).toString().toDouble() <= 1))
                    continue;
                // A film (or a single video) seen to its end, unless it is
                // being watched again.
                if (entry.value(QStringLiteral("media")).toString() == QLatin1String("anime") && entry.value(QStringLiteral("completed")).toBool() &&
                    film && (barely || entry.value(QStringLiteral("percent")).toDouble() >= 0.9))
                    continue;
                if (entry.value(QStringLiteral("media")).toString() == QLatin1String("anime") && entry.value(QStringLiteral("completed")).toBool()) {
                    const int episodes = entry.value(QStringLiteral("extra")).toMap().value(QStringLiteral("episodes")).toInt();
                    if (episodes > 0 && entry.value(QStringLiteral("unitNumber")).toString().toDouble() >= episodes)
                        continue;
                }
                out.append(entry);
                if (out.size() >= wanted)
                    break;
            }
            if (rows.size() < page)
                break;
        }
        // Anime, by what there is to watch, the latest watched first in each:
        // an episode half watched or several out already, then a new one of a
        // show you were caught up on, then those waiting for their next
        // episode (following a show sent it to the back with every episode).
        const auto tier = [](const QVariant &value) {
            const auto e = value.toMap();
            if (e.value(QStringLiteral("media")).toString() != QLatin1String("anime"))
                return 0;
            const double number = e.value(QStringLiteral("unitNumber")).toString().toDouble();
            const int known = e.value(QStringLiteral("knownUnits")).toInt();
            if (!e.value(QStringLiteral("completed")).toBool() || known <= 0 || number <= 0)
                return 0;
            if (known <= number)
                return 2;
            const int fresh = e.value(QStringLiteral("newUnits")).toInt();
            return fresh > 0 && known - number <= fresh ? 1 : 0;
        };
        std::stable_sort(out.begin(), out.end(), [&](const QVariant &a, const QVariant &b) { return tier(a) < tier(b); });
        return out.mid(0, limit);
    });
}

namespace {

// The progress rows a clearing covers: "*", "<media>:*" or one series.
QString clearedWhere(const QString &scope) {
    if (scope == QLatin1String("*"))
        return QStringLiteral("1");
    if (scope.endsWith(QLatin1String(":*")))
        return QStringLiteral("series_id LIKE ? || ':%'");
    return QStringLiteral("series_id = ?");
}
QVariantList clearedArgs(const QString &scope) {
    if (scope == QLatin1String("*"))
        return {};
    if (scope.endsWith(QLatin1String(":*")))
        return {scope.chopped(2)};
    return {scope};
}

// Takes out the history a scope covers, saved until `at`, and keeps the
// clearing (with sync, the other devices take it out too). A wider clearing
// makes the narrower ones it covers redundant. How many rows went.
int clearScope(const QString &scope, qint64 at) {
    const Database::Session session;
    auto args = clearedArgs(scope);
    args.append(at);
    Database::query(QStringLiteral("DELETE FROM progress WHERE %1 AND updated_at <= ?").arg(clearedWhere(scope)), args);
    const int removed = Database::scalar(QStringLiteral("SELECT changes()")).toInt();
    auto choices = Database::pref("sync.positionChoices").toList();
    if (choices.removeIf([&](const QVariant &item) {
        const auto id = item.toMap().value("id").toString();
        return scope == "*" || scope == id || (scope.endsWith(":*") && id.startsWith(scope.chopped(1)));
    })) Database::setPref("sync.positionChoices", choices);
    Activity::clear(scope, at);
    Database::query(QStringLiteral("INSERT INTO history_cleared(scope, cleared_at) VALUES(?, ?) "
                                   "ON CONFLICT(scope) DO UPDATE SET cleared_at = MAX(cleared_at, excluded.cleared_at)"),
                    {scope, at});
    if (scope == QLatin1String("*"))
        Database::query(QStringLiteral("DELETE FROM history_cleared WHERE scope != '*' AND cleared_at <= ?"), {at});
    else if (scope.endsWith(QLatin1String(":*")))
        Database::query(QStringLiteral("DELETE FROM history_cleared WHERE scope LIKE ? || ':%' AND scope != ? AND cleared_at <= ?"),
                        {scope.chopped(2), scope, at});
    return removed;
}

} // namespace

void Library::forget(const QString &seriesId) {
    if (seriesId.isEmpty())
        return;
    Database::transaction([&] { clearScope(seriesId, Database::now()); });
    notifyChanged();
}

void Library::clearHistory(const QString &media) {
    Database::transaction([&] { clearScope(media.isEmpty() ? QStringLiteral("*") : media + QStringLiteral(":*"), Database::now()); });
    notifyChanged();
}

QHash<QString, qint64> Library::historyCleared() {
    QHash<QString, qint64> out;
    for (const auto &value : Database::query(QStringLiteral("SELECT scope, cleared_at FROM history_cleared"))) {
        const auto row = value.toMap();
        out.insert(row.value(QStringLiteral("scope")).toString(), row.value(QStringLiteral("cleared_at")).toLongLong());
    }
    return out;
}

qint64 Library::clearedAt(const QString &seriesId, const QHash<QString, qint64> &cleared) {
    if (cleared.isEmpty())
        return -1;
    return std::max({cleared.value(seriesId, -1), cleared.value(seriesId.section(QLatin1Char(':'), 0, 0) + QStringLiteral(":*"), -1),
                     cleared.value(QStringLiteral("*"), -1)});
}

int Library::applyHistoryCleared(const QVariantMap &remote) {
    if (remote.isEmpty())
        return 0;
    const auto local = historyCleared();
    int removed = 0;
    // "*" first, then whole kinds, then series: a wider one may make the
    // rest redundant.
    QStringList scopes = remote.keys();
    std::stable_sort(scopes.begin(), scopes.end(), [](const QString &a, const QString &b) {
        const auto rank = [](const QString &s) { return s == QLatin1String("*") ? 0 : s.endsWith(QLatin1String(":*")) ? 1 : 2; };
        return rank(a) < rank(b);
    });
    for (const auto &scope : std::as_const(scopes)) {
        const qint64 at = remote.value(scope).toLongLong();
        // Not newer than what is cleared here already, this or a wider one.
        if (scope.isEmpty() || at <= 0 || at <= clearedAt(scope, local) || scope.contains(QLatin1String(":local:")))
            continue;
        removed += clearScope(scope, at);
    }
    return removed;
}

void Library::recordProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position,
                             double percent, bool completed) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    const auto key = unit.value(QStringLiteral("key")).toString();
    if (seriesId.isEmpty() || key.isEmpty())
        return;
    // Incognito: nothing is kept, so no history, activity or tracker update.
    if (App::instance()->incognito())
        return;
    // Called while reading and watching: a storage failure must not end
    // the app.
    try {
        // (What was kept on the way goes first.)
        writePlaces();
        saveProgress(series, unit, position, percent, completed);
        emit progressRecorded(seriesId, key);
    } catch (const Error &e) {
        qWarning() << "Progress not saved:" << e.message();
    }
}

static void readNew(const QString &seriesId, const QStringList &keys);

void Library::keepPlace(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    const auto key = unit.value(QStringLiteral("key")).toString();
    if (seriesId.isEmpty() || key.isEmpty() || App::instance()->incognito())
        return;
    {
        QMutexLocker lock(&m_placesLock);
        m_places.insert(seriesId + QLatin1Char('\n') + key, {series, unit, position, percent});
        if (std::exchange(m_placesDue, true))
            return;
    }
    runInBackground([this] { writePlaces(); });
}

void Library::writePlaces() {
    QMutexLocker writing(&m_placesWriting);
    QHash<QString, Place> places;
    {
        QMutexLocker lock(&m_placesLock);
        places.swap(m_places);
        m_placesDue = false;
    }
    QList<std::pair<QString, QString>> written;
    for (const auto &place : std::as_const(places)) {
        try {
            storeProgress(place.series, place.unit, place.position, place.percent, false);
            written.append({place.series.value(QStringLiteral("id")).toString(), place.unit.value(QStringLiteral("key")).toString()});
        } catch (const Error &e) {
            qWarning() << "Progress not saved:" << e.message();
        }
    }
    writing.unlock();
    if (written.isEmpty())
        return;
    QMetaObject::invokeMethod(this, [this, written] {
        notifyChanged();
        for (const auto &[seriesId, key] : written)
            emit progressRecorded(seriesId, key);
    });
}

bool Library::storeProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent,
                            bool completed) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    const auto key = unit.value(QStringLiteral("key")).toString();
    upsertSeries(series);
    const bool wasCompleted =
        Database::scalar(QStringLiteral("SELECT completed FROM progress WHERE series_id = ? AND unit_key = ?"), {seriesId, key})
            .toBool();
    if (completed && !wasCompleted)
        readNew(seriesId, {key});
    Database::exec(QStringLiteral(R"(
        INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, position, percent, completed, updated_at, finished_at)
        VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(series_id, unit_key) DO UPDATE SET
            finished_at = CASE WHEN progress.completed THEN progress.finished_at ELSE excluded.finished_at END,
            unit_title = excluded.unit_title, unit_number = excluded.unit_number, unit_url = excluded.unit_url,
            position = excluded.position, percent = MAX(excluded.percent, CASE WHEN excluded.completed THEN 1 ELSE 0 END),
            completed = MAX(progress.completed, excluded.completed), updated_at = excluded.updated_at
    )"),
                   {seriesId, key, unit.value(QStringLiteral("title")).toString(),
                    unit.value(QStringLiteral("number")).toString(), unit.value(QStringLiteral("url")).toString(),
                    json(position), std::clamp(percent, 0.0, 1.0), completed ? 1 : 0, Database::now(),
                    completed ? QVariant(Database::now()) : QVariant()});
    // An episode from the reader's Jellyfin: the server keeps the position
    // too, so its other apps resume there.
    if (const auto source = series.value(QStringLiteral("source")).toString();
        source.startsWith(QLatin1String("aniyomi:server-")) && position.value(QStringLiteral("type")).toString() == QLatin1String("video"))
        runInBackground([source, key, seconds = position.value(QStringLiteral("seconds")).toDouble(), completed] {
            servers::videoWatched(source, key, seconds, completed);
        });
    // Started: a series planned in the library is being read or watched now.
    if (Database::scalar(QStringLiteral("SELECT 1 FROM library WHERE series_id = ? AND category = 'planned'"), {seriesId}).isValid()) {
        Database::exec(QStringLiteral("UPDATE library SET category = 'reading', changed_at = ? WHERE series_id = ? AND category = 'planned'"),
                       {Database::now(), seriesId});
        Activity::listMoved(seriesId, QStringLiteral("planned"), QStringLiteral("reading"));
    }
    return wasCompleted;
}

void Library::saveProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent,
                           bool completed) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    const auto key = unit.value(QStringLiteral("key")).toString();
    if (seriesId.isEmpty())
        return;
    const bool wasCompleted = storeProgress(series, unit, position, percent, completed);
    // Finished just now, by reading or watching (not marked by hand).
    if (completed && !wasCompleted) {
        markCopiesRead(seriesId, {key});
        Activity::unitFinished(seriesId);
        Trackers::unitFinished(seriesId);
        if (const auto source = series.value(QStringLiteral("source")).toString(); source.startsWith(QLatin1String("aniyomi:server-")))
            runInBackground([source, url = series.value(QStringLiteral("sourceUrl")).toString(), key] {
                addons::libraryEvent(source, url, QStringLiteral("watched"), key);
            });
        // The reader's own server is told too.
        if (series.value(QStringLiteral("source")).toString().startsWith(QLatin1String("server-")))
            runInBackground([source = series.value(QStringLiteral("source")).toString(), seriesUrl = series.value(QStringLiteral("sourceUrl")).toString(),
                             chapterUrl = unit.value(QStringLiteral("url")).toString().isEmpty() ? key : unit.value(QStringLiteral("url")).toString(),
                             number = unit.value(QStringLiteral("number")).toString()] { servers::chapterRead(source, seriesUrl, chapterUrl, number); });
        // "Delete once finished": the downloads finished before this one go
        // (this one may still be open), all but the last few. So do, always,
        // those SCANCORE fetched ahead by itself. Mihon's files stay.
        const auto &settings = App::instance()->settings();
        const bool all = settings.value(QStringLiteral("deleteAfterRead")).toBool();
        const int stay = std::max(1, all ? settings.value(QStringLiteral("keepFinished"), 1).toInt() : 1);
        int finished = 1;
        for (const auto &value : Database::query(QStringLiteral("SELECT d.unit_key, d.path, d.extra FROM downloads d JOIN progress p ON p.series_id = d.series_id "
                                                                "AND p.unit_key = d.unit_key WHERE d.series_id = ? AND d.status = 'done' "
                                                                "AND p.completed = 1 AND d.unit_key != ? ORDER BY p.updated_at DESC, d.id DESC"),
                                                 {seriesId, key})) {
            const auto row = value.toMap();
            if (Downloads::isExternal(row.value(QStringLiteral("path")).toString()) || ++finished <= stay)
                continue;
            if (all || row.value(QStringLiteral("extra")).toString() == QLatin1String("ahead"))
                Downloads::instance()->removeUnit(seriesId, row.value(QStringLiteral("unit_key")).toString());
        }
        // A show whose next episodes stay downloaded: one goes, one comes.
        if (seriesId.startsWith(QLatin1String("anime:")))
            Downloads::instance()->tend(seriesId, key);
    }
    notifyChanged();
}

// New chapters a check found that are read now, before their series was ever
// opened (from Updates, a notification, or straight in the reader): no
// longer counted as new.
static void readNew(const QString &seriesId, const QStringList &keys) {
    const int counted = Database::scalar(QStringLiteral("SELECT new_units FROM library WHERE series_id = ?"), {seriesId}).toInt();
    if (counted <= 0)
        return;
    int read = 0;
    for (const auto &key : keys) {
        read += Database::scalar(QStringLiteral("SELECT COUNT(*) FROM finds f WHERE f.series_id = ? AND f.unit_key = ? AND NOT EXISTS "
                                                "(SELECT 1 FROM progress p WHERE p.series_id = f.series_id AND p.unit_key = f.unit_key AND p.completed = 1)"),
                                 {seriesId, key}).toInt();
        if (read >= counted)
            break;
    }
    if (read > 0)
        Database::query(QStringLiteral("UPDATE library SET new_units = MAX(0, new_units - ?) WHERE series_id = ?"), {read, seriesId});
}

void Library::markUnits(const QVariantMap &series, const QVariantList &units, bool completed) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    upsertSeries(series);
    Database::transaction([&] {
        if (completed) {
            QStringList keys;
            for (const auto &value : units)
                keys.append(value.toMap().value(QStringLiteral("key")).toString());
            readNew(seriesId, keys);
        }
        for (const auto &value : units) {
            const auto u = value.toMap();
            if (completed)
                Database::query(QStringLiteral(R"(
                    INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, percent, completed, updated_at)
                    VALUES(?, ?, ?, ?, ?, 1, 1, ?)
                    ON CONFLICT(series_id, unit_key) DO UPDATE SET completed = 1, percent = 1
                )"),
                                {seriesId, u.value(QStringLiteral("key")).toString(),
                                 u.value(QStringLiteral("title")).toString(), u.value(QStringLiteral("number")).toString(),
                                 u.value(QStringLiteral("url")).toString(), Database::now() - 1});
            else
                Database::query(QStringLiteral("DELETE FROM progress WHERE series_id = ? AND unit_key = ?"),
                                {seriesId, u.value(QStringLiteral("key")).toString()});
        }
    });
    // Marked as read by hand: lists on AniList and MyAnimeList follow.
    if (completed) {
        QStringList keys;
        for (const auto &value : units)
            keys.append(value.toMap().value(QStringLiteral("key")).toString());
        markCopiesRead(seriesId, keys);
        if (!tellLater(seriesId))
            Trackers::unitFinished(seriesId);
        if (seriesId.startsWith(QLatin1String("anime:")))
            Downloads::instance()->tend(seriesId);
    }
    notifyChanged();
}

void Library::finishedElsewhere(const QString &seriesId, const QVariantList &units, qint64 when) {
    const auto now = Database::now() - 1;
    const auto at = when > 0 ? std::min<qint64>(when, now) : now;
    Database::transaction([&] {
        QStringList keys;
        for (const auto &value : units)
            keys.append(value.toMap().value(QStringLiteral("key")).toString());
        readNew(seriesId, keys);
        for (const auto &value : units) {
            const auto u = value.toMap();
            Database::query(QStringLiteral(R"(
                INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, percent, completed, updated_at)
                VALUES(?, ?, ?, ?, ?, 1, 1, ?)
                ON CONFLICT(series_id, unit_key) DO UPDATE SET completed = 1, percent = 1, updated_at = MAX(updated_at, excluded.updated_at)
            )"),
                            {seriesId, u.value(QStringLiteral("key")).toString(), u.value(QStringLiteral("title")).toString(),
                             u.value(QStringLiteral("number")).toString(), u.value(QStringLiteral("url")).toString(), at});
        }
    });
}

// Completion across groups is opt-in for this series. Never infer a match
// for unlabelled copies or repeated numbering within the same group.
void Library::markCopiesRead(const QString &seriesId, const QStringList &keys) {
    if (seriesId.isEmpty() || keys.isEmpty() || !instance()->seriesSettings(seriesId).value("completeOtherGroups").toBool())
        return;
    const auto units = Database::query(QStringLiteral("SELECT unit_key, number, title, url, scanlator FROM units "
                                                     "WHERE series_id = ? AND removed=0 AND trim(scanlator) <> ''"),
                                       {seriesId});
    if (units.size() < 2)
        return;
    const QSet<QString> done(keys.begin(), keys.end());
    QHash<double, QSet<QString>> groups;
    QSet<double> ambiguous;
    QList<std::pair<double, QString>> read;   // number, group
    for (const auto &value : units) {
        const auto u = value.toMap();
        bool ok = false;
        const double number = u.value(QStringLiteral("number")).toString().toDouble(&ok);
        if (!ok || !(number > 0 && number < 100000)) continue;
        const auto group = u.value("scanlator").toString();
        if (groups[number].contains(group)) ambiguous.insert(number);
        groups[number].insert(group);
        if (done.contains(u.value(QStringLiteral("unit_key")).toString()))
            read.append({number, group});
    }
    if (read.isEmpty())
        return;
    Database::transaction([&] {
        for (const auto &value : units) {
            const auto u = value.toMap();
            const auto key = u.value(QStringLiteral("unit_key")).toString();
            bool ok = false;
            const double number = u.value(QStringLiteral("number")).toString().toDouble(&ok);
            if (!ok || ambiguous.contains(number) || done.contains(key))
                continue;
            const auto group = u.value(QStringLiteral("scanlator")).toString();
            if (!std::any_of(read.begin(), read.end(), [&](const auto &r) { return r.first == number && r.second != group; }))
                continue;
            Database::query(QStringLiteral(R"(
                INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, percent, completed, updated_at)
                VALUES(?, ?, ?, ?, ?, 1, 1, ?)
                ON CONFLICT(series_id, unit_key) DO UPDATE SET completed = 1, percent = 1
            )"),
                            {seriesId, key, u.value(QStringLiteral("title")).toString(), u.value(QStringLiteral("number")).toString(),
                             u.value(QStringLiteral("url")).toString(), Database::now() - 1});
        }
    });
}

QVariantMap Library::progressMap(const QString &seriesId) const {
    QVariantMap out;
    for (const auto &value : Database::query(
             QStringLiteral("SELECT unit_key, percent, completed, position FROM progress WHERE series_id = ?"), {seriesId})) {
        const auto row = value.toMap();
        out.insert(row.value(QStringLiteral("unit_key")).toString(),
                   QVariantMap{{"percent", row.value(QStringLiteral("percent"))},
                               {"completed", row.value(QStringLiteral("completed")).toBool()},
                               {"position", parse(row.value(QStringLiteral("position")))}});
    }
    return out;
}

QVariantMap Library::lastProgress(const QString &seriesId) const {
    auto row = Database::one(QStringLiteral("SELECT unit_key AS unitKey, unit_title AS unitTitle, unit_number AS unitNumber, "
                                            "unit_url AS unitUrl, position, percent, completed, updated_at AS updatedAt "
                                            "FROM progress WHERE series_id = ? "
                                            // Episodes marked together (an import, a tracker, "mark
                                            // as watched") share a time: the furthest of them.
                                            "ORDER BY updated_at DESC, CAST(unit_number AS REAL) DESC, completed DESC, rowid DESC LIMIT 1"),
                             {seriesId});
    if (!row.isEmpty())
        row.insert(QStringLiteral("position"), parse(row.value(QStringLiteral("position"))));
    return row;
}

QVariantMap Library::seriesRow(const QString &seriesId) const {
    auto row = Database::one(QStringLiteral("SELECT id, media, source, source_url AS sourceUrl, title, cover, description, "
                                            "author, status, genres, extra FROM series WHERE id = ?"),
                             {seriesId});
    if (!row.isEmpty())
        row = withEdits(shapeEntry(row), edits(seriesId));
    return row;
}

QVariantMap Library::bookmarks(const QString &seriesId) const {
    QVariantMap out;
    for (const auto &value : Database::query(QStringLiteral("SELECT unit_key FROM bookmarks WHERE series_id = ?"), {seriesId}))
        out.insert(value.toMap().value(QStringLiteral("unit_key")).toString(), true);
    return out;
}

void Library::setBookmarked(const QString &seriesId, const QStringList &unitKeys, bool bookmarked) {
    Database::transaction([&] {
        for (const auto &key : unitKeys)
            // Taking one off is kept too, so sync takes it off elsewhere.
            if (bookmarked) {
                Database::query(QStringLiteral("INSERT OR IGNORE INTO bookmarks(series_id, unit_key, created_at) VALUES(?, ?, ?)"),
                                {seriesId, key, Database::now()});
                Database::query(QStringLiteral("DELETE FROM bookmarks_removed WHERE series_id = ? AND unit_key = ?"), {seriesId, key});
            } else {
                Database::query(QStringLiteral("DELETE FROM bookmarks WHERE series_id = ? AND unit_key = ?"), {seriesId, key});
                Database::query(QStringLiteral("INSERT OR REPLACE INTO bookmarks_removed(series_id, unit_key, removed_at) VALUES(?, ?, ?)"),
                                {seriesId, key, Database::now()});
            }
    });
    notifyChanged();
}

namespace {

QVariantMap setOf(const QString &seriesId) {
    return parse(Database::scalar(QStringLiteral("SELECT value FROM series_settings WHERE series_id = ?"), {seriesId})).toMap().value(QStringLiteral("set")).toMap();
}

QStringList inSet(const QString &set) {
    QStringList out;
    if (!set.isEmpty())
        for (const auto &row : Database::query(QStringLiteral("SELECT series_id FROM series_settings WHERE json_valid(value) AND json_extract(value, '$.set.id') = ? "
                                                              "ORDER BY json_extract(value, '$.set.at')"), {set}))
            out.append(row.toMap().value(QStringLiteral("series_id")).toString());
    return out;
}

// These, in this order, as the set; "" for none.
void writeSet(const QStringList &ids, const QString &set, const QString &name) {
    int at = 0;
    for (const auto &id : ids) {
        auto settings = parse(Database::scalar(QStringLiteral("SELECT value FROM series_settings WHERE series_id = ?"), {id})).toMap();
        if (set.isEmpty())
            settings.remove(QStringLiteral("set"));
        else
            settings.insert(QStringLiteral("set"), QVariantMap{{"id", set}, {"at", at++}, {"name", name}});
        Database::exec(QStringLiteral("INSERT OR REPLACE INTO series_settings(series_id, value, changed_at) VALUES(?, ?, ?)"), {id, json(settings), Database::now()});
    }
}

} // namespace

void Library::combine(const QStringList &seriesIds) {
    Database::transaction([&] {
        QStringList all;
        QString set, name;
        for (const auto &id : seriesIds) {
            const auto had = setOf(id);
            if (set.isEmpty() && !had.isEmpty()) {
                set = had.value(QStringLiteral("id")).toString();
                name = had.value(QStringLiteral("name")).toString();
            }
            for (const auto &one : QStringList{id} + inSet(had.value(QStringLiteral("id")).toString()))
                if (!one.isEmpty() && !all.contains(one))
                    all.append(one);
        }
        if (all.size() < 2)
            return;
        // By year where each has one, else by name ("Part 2" before "Part 10").
        QHash<QString, QPair<int, QString>> known;
        bool dated = true;
        for (const auto &id : std::as_const(all)) {
            const auto row = Database::one(QStringLiteral("SELECT title, CASE WHEN json_valid(extra) THEN json_extract(extra, '$.year') END AS year FROM series WHERE id = ?"), {id});
            known.insert(id, {row.value(QStringLiteral("year")).toInt(), row.value(QStringLiteral("title")).toString()});
            dated = dated && row.value(QStringLiteral("year")).toInt() > 0;
        }
        QCollator byName;
        byName.setNumericMode(true);
        byName.setCaseSensitivity(Qt::CaseInsensitive);
        std::stable_sort(all.begin(), all.end(), [&](const QString &a, const QString &b) {
            const auto &x = known[a], &y = known[b];
            return dated && x.first != y.first ? x.first < y.first : byName.compare(x.second, y.second) < 0;
        });
        // The one put first stays first.
        if (const auto had = inSet(set); !had.isEmpty()) {
            all.removeAll(had.first());
            all.prepend(had.first());
        }
        writeSet(all, set.isEmpty() ? QUuid::createUuid().toString(QUuid::Id128) : set, name);
    });
    notifyChanged();
}

void Library::separate(const QStringList &seriesIds) {
    Database::transaction([&] {
        for (const auto &id : seriesIds) {
            const auto had = setOf(id);
            const auto set = had.value(QStringLiteral("id")).toString();
            if (set.isEmpty())
                continue;
            writeSet({id}, {}, {});
            const auto left = inSet(set);
            writeSet(left, left.size() > 1 ? set : QString(), had.value(QStringLiteral("name")).toString());
        }
    });
    notifyChanged();
}

void Library::nameSet(const QString &set, const QString &name) {
    Database::transaction([&] { writeSet(inSet(set), set, name.trimmed()); });
    notifyChanged();
}

void Library::firstInSet(const QString &seriesId) {
    Database::transaction([&] {
        const auto had = setOf(seriesId);
        const auto set = had.value(QStringLiteral("id")).toString();
        auto all = inSet(set);
        if (!all.removeAll(seriesId))
            return;
        all.prepend(seriesId);
        writeSet(all, set, had.value(QStringLiteral("name")).toString());
    });
    notifyChanged();
}

QVariantMap Library::seriesSettings(const QString &seriesId) const {
    return parse(Database::scalar(QStringLiteral("SELECT value FROM series_settings WHERE series_id = ?"), {seriesId})).toMap();
}

void Library::setSeriesSetting(const QString &seriesId, const QString &key, const QVariant &input) {
    if (seriesId.isEmpty())
        return;
    const auto value = App::plain(input);
    auto settings = seriesSettings(seriesId);
    if (value.isNull() || !value.isValid())
        settings.remove(key);
    else
        settings.insert(key, value);
    // Kept even when empty, with when it changed, for sync.
    Database::exec(QStringLiteral("INSERT OR REPLACE INTO series_settings(series_id, value, changed_at) VALUES(?, ?, ?)"),
                   {seriesId, json(settings), Database::now()});
    notifyChanged();
}

namespace {

void removeCoverFiles(const QString &seriesId) {
    QDir dir(coversDir());
    for (const auto &name : dir.entryList({coverStem(seriesId) + QStringLiteral("-*")}, QDir::Files))
        dir.remove(name);
}

} // namespace

QString Library::coverFile(const QString &seriesId) {
    const QDir dir(coversDir());
    if (seriesId.isEmpty() || !dir.exists())
        return {};
    const auto found = dir.entryList({coverStem(seriesId) + QStringLiteral("-*")}, QDir::Files, QDir::Name | QDir::Reversed);
    return found.isEmpty() ? QString() : dir.absoluteFilePath(found.first());
}

QVariantMap Library::withEdits(QVariantMap row, const QVariantMap &edits) {
    const auto file = coverFile(row.value(QStringLiteral("id")).toString());
    return applyEdits(std::move(row), edits, file);
}

QVariantMap Library::edits(const QString &seriesId) const {
    return seriesSettings(seriesId).value(QStringLiteral("edited")).toMap();
}

void Library::setEdits(const QString &seriesId, const QVariantMap &input) {
    QVariantMap kept;
    for (const auto *field : kEditable) {
        const auto key = QString::fromLatin1(field);
        auto value = App::plain(input.value(key));
        if (key == QLatin1String("genres") && value.typeId() == QMetaType::QString) {
            QStringList genres;
            for (const auto &g : value.toString().split(QLatin1Char(','), Qt::SkipEmptyParts))
                if (!g.trimmed().isEmpty())
                    genres.append(g.trimmed());
            value = genres;
        } else if (value.typeId() == QMetaType::QString) {
            value = value.toString().trimmed();
        }
        if (!isEmptyValue(value))
            kept.insert(key, value);
    }
    setSeriesSetting(seriesId, QStringLiteral("edited"), kept.isEmpty() ? QVariant() : QVariant(kept));
}

bool Library::setCoverFile(const QString &seriesId, const QString &url) {
    if (seriesId.isEmpty() || url.isEmpty())
        return false;
    const QUrl parsed(url);
    const auto path = parsed.isLocalFile() ? parsed.toLocalFile() : url;
    QFile in(path);
    if (!in.open(QIODevice::ReadOnly))
        return false;
    const auto data = in.read(30 * 1024 * 1024);
    // Something an image reader takes, not any file picked by mistake.
    QBuffer buffer;
    buffer.setData(data);
    QImageReader reader(&buffer);
    const auto format = reader.format();
    if (format.isEmpty() || !reader.canRead())
        return false;
    QDir().mkpath(coversDir());
    // The cover it has now goes only once the new one is safely written.
    const auto before = QDir(coversDir()).entryList({coverStem(seriesId) + QStringLiteral("-*")}, QDir::Files);
    const auto name = QStringLiteral("%1-%2.%3").arg(coverStem(seriesId)).arg(QDateTime::currentMSecsSinceEpoch()).arg(QString::fromLatin1(format));
    QSaveFile out(coversDir() + QLatin1Char('/') + name);
    if (!out.open(QIODevice::WriteOnly) || out.write(data) != data.size() || !out.commit())
        return false;
    for (const auto &old : before)
        if (old != name)
            QDir(coversDir()).remove(old);
    notifyChanged();
    return true;
}

void Library::clearCoverFile(const QString &seriesId) {
    removeCoverFiles(seriesId);
    notifyChanged();
}

QVariantMap Library::shown(const QVariantMap &series) const {
    auto row = App::plain(series).toMap();
    auto id = row.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        return row;
    // A row that has them already (from the library) starts from the
    // source's own, so taking a change back shows the source's again.
    for (auto it = row.begin(); it != row.end();) {
        if (it.key().startsWith(QLatin1String("original")) && it.key().size() > 8) {
            const auto key = it.key().mid(8, 1).toLower() + it.key().mid(9);
            row.insert(key, it.value());
            it = row.erase(it);
        } else {
            ++it;
        }
    }
    row.remove(QStringLiteral("edited"));
    return withEdits(row, edits(id));
}

// Local links keep stable edition IDs. No unit, bookmark or progress is rewritten.
QStringList Library::linkedEditions(const QString &id) const {
    return Database::pref("reading.links").toMap().value(id).toStringList();
}

void Library::linkEdition(const QString &id, const QString &other, bool link) {
    if (id.isEmpty() || other.isEmpty() || id == other) return;
    if (link) {
        const auto media = seriesRow(id).value("media").toString();
        if ((media != "comic" && media != "novel") || media != seriesRow(other).value("media").toString()) return;
    }
    auto links = Database::pref("reading.links").toMap();
    for (const auto &from : {id, other}) {
        const auto &to = from == id ? other : id;
        auto list = links.value(from).toStringList();
        list.removeAll(to);
        if (link) list.prepend(to);
        if (list.isEmpty()) links.remove(from);
        else links.insert(from, list);
    }
    Database::setPref("reading.links", links);
    notifyChanged();
}

Task *Library::readingIndex(bool notes, const QString &media) {
    return Task::run([notes, media]() -> QVariant {
        QVariantList out;
        const auto rows = Database::query(QStringLiteral(
            "SELECT s.id, s.media, s.title, s.source, p.value FROM series s "
            "LEFT JOIN series_settings p ON p.series_id=s.id "
            "WHERE s.media IN ('novel','comic') AND (?=1 OR s.media=?) "
            "AND ((?=0 AND EXISTS (SELECT 1 FROM library l WHERE l.series_id=s.id)) OR (?=1 AND p.value IS NOT NULL)) ORDER BY s.title COLLATE NOCASE"), {int(notes), media, int(notes), int(notes)});
        for (auto value : rows) {
            auto row = value.toMap();
            const auto prefs = row.take("value");
            if (!notes) {
                out.append(row);
                continue;
            }
            const auto settings = parse(prefs).toMap();
            const auto note = settings.value("note").toString();
            if (!note.isEmpty()) {
                auto entry = row;
                entry.insert("note", note);
                out.append(entry);
            }
            for (const auto &mark : settings.value("pageMarks").toList()) {
                auto entry = row;
                entry.insert("mark", mark);
                entry.insert("note", mark.toMap().value("note"));
                out.append(entry);
            }
        }
        return out;
    });
}

Task *Library::notesText() {
    return Task::run([]() -> QVariant {
        QString out;
        const auto line = [](const QString &text) { return QString(text).simplified(); };
        const auto quoted = [](const QString &text) { return QStringLiteral("> ") + text.trimmed().replace(QLatin1Char('\n'), QLatin1String("\n> ")); };
        for (const auto &value : Database::query(QStringLiteral(
                 "SELECT s.id, s.title, p.value FROM series s JOIN series_settings p ON p.series_id = s.id "
                 "WHERE s.media IN ('novel','comic') ORDER BY s.title COLLATE NOCASE"))) {
            const auto row = value.toMap();
            const auto settings = parse(row.value("value")).toMap();
            const auto note = settings.value("note").toString().trimmed();
            const auto marks = settings.value("pageMarks").toList(), passages = settings.value("highlights").toList();
            if (note.isEmpty() && marks.isEmpty() && passages.isEmpty())
                continue;
            QHash<QString, QString> chapters;
            if (!passages.isEmpty())
                for (const auto &unit : Database::query(QStringLiteral("SELECT unit_key, title, number FROM units WHERE series_id = ?"), {row.value("id")})) {
                    const auto u = unit.toMap();
                    const auto title = line(u.value("title").toString());
                    chapters.insert(u.value("unit_key").toString(), title.isEmpty() ? tr("Chapter %1").arg(u.value("number").toString()) : title);
                }
            out += QStringLiteral("# ") + line(row.value("title").toString()) + QStringLiteral("\n\n");
            if (!note.isEmpty())
                out += note + QStringLiteral("\n\n");
            for (const auto &m : marks) {
                const auto mark = m.toMap();
                auto where = line(mark.value("unitTitle").toString());
                if (where.isEmpty())
                    where = tr("Chapter %1").arg(mark.value("unitNumber").toString());
                out += QStringLiteral("**%1 · %2**\n\n").arg(where).arg(mark.value("page").toInt() + 1);
                if (const auto excerpt = mark.value("excerpt").toString(); !excerpt.isEmpty())
                    out += quoted(excerpt) + QStringLiteral("\n\n");
                if (const auto own = mark.value("note").toString().trimmed(); !own.isEmpty())
                    out += own + QStringLiteral("\n\n");
            }
            for (const auto &p : passages) {
                const auto passage = p.toMap();
                if (const auto where = chapters.value(passage.value("key").toString()); !where.isEmpty())
                    out += QStringLiteral("**%1**\n\n").arg(where);
                out += quoted(passage.value("quote").toString()) + QStringLiteral("\n\n");
            }
        }
        return out.trimmed();
    });
}

QString Library::note(const QString &seriesId) const {
    return seriesSettings(seriesId).value(QStringLiteral("note")).toString();
}

void Library::setNote(const QString &seriesId, const QString &note) {
    const auto text = note.trimmed();
    setSeriesSetting(seriesId, QStringLiteral("note"), text.isEmpty() ? QVariant() : QVariant(text));
}

QVariantList Library::pageMarks(const QString &seriesId) const {
    return seriesSettings(seriesId).value(QStringLiteral("pageMarks")).toList();
}

bool Library::hasPageMark(const QString &seriesId, const QString &unitKey, int page) const {
    for (const auto &value : pageMarks(seriesId)) {
        const auto m = value.toMap();
        if (m.value(QStringLiteral("unitKey")).toString() == unitKey && m.value(QStringLiteral("page"), -1).toInt() == page)
            return true;
    }
    return false;
}

void Library::addPageMark(const QString &seriesId, const QVariantMap &input) {
    auto mark = App::plain(input).toMap();
    const auto unitKey = mark.value(QStringLiteral("unitKey")).toString();
    const int page = mark.value(QStringLiteral("page"), -1).toInt();
    if (seriesId.isEmpty() || unitKey.isEmpty())
        return;
    mark.insert(QStringLiteral("page"), page);
    mark.insert(QStringLiteral("at"), Database::now());
    QVariantList marks{mark};
    for (const auto &value : pageMarks(seriesId)) {
        const auto m = value.toMap();
        if (m.value(QStringLiteral("unitKey")).toString() == unitKey && m.value(QStringLiteral("page"), -1).toInt() == page)
            continue;
        marks.append(m);
    }
    // Enough for any reader; the settings travel whole with every sync.
    while (marks.size() > 200)
        marks.removeLast();
    setSeriesSetting(seriesId, QStringLiteral("pageMarks"), marks);
}

void Library::removePageMark(const QString &seriesId, const QString &unitKey, int page) {
    QVariantList marks;
    for (const auto &value : pageMarks(seriesId)) {
        const auto m = value.toMap();
        if (m.value(QStringLiteral("unitKey")).toString() == unitKey && m.value(QStringLiteral("page"), -1).toInt() == page)
            continue;
        marks.append(m);
    }
    setSeriesSetting(seriesId, QStringLiteral("pageMarks"), marks.isEmpty() ? QVariant() : QVariant(marks));
}

void Library::setPageMarkNote(const QString &seriesId, const QString &unitKey, int page, const QString &note) {
    auto marks = pageMarks(seriesId);
    for (auto &value : marks) {
        auto m = value.toMap();
        if (m.value(QStringLiteral("unitKey")).toString() == unitKey && m.value(QStringLiteral("page"), -1).toInt() == page) {
            if (note.trimmed().isEmpty())
                m.remove(QStringLiteral("note"));
            else
                m.insert(QStringLiteral("note"), note.trimmed());
            value = m;
        }
    }
    setSeriesSetting(seriesId, QStringLiteral("pageMarks"), marks);
}

QVariantMap Library::sourceCounts(const QString &media) const {
    QVariantMap out;
    for (const auto &value : Database::query(QStringLiteral("SELECT s.source, COUNT(*) AS n FROM library l JOIN series s ON s.id = l.series_id "
                                                            "WHERE s.media = ? GROUP BY s.source"),
                                             {media})) {
        const auto row = value.toMap();
        out.insert(row.value(QStringLiteral("source")).toString(), row.value(QStringLiteral("n")));
    }
    return out;
}

QVariantList Library::seriesOn(const QString &media, const QString &source) const {
    QVariantList out;
    for (const auto &value : Database::query(QStringLiteral("SELECT s.id, s.media, s.source, s.source_url AS sourceUrl, s.title, s.cover, s.extra "
                                                            "FROM library l JOIN series s ON s.id = l.series_id WHERE s.media = ? AND s.source = ? "
                                                            "ORDER BY s.title"),
                                             {media, source}))
        out.append(shapeEntry(value.toMap()));
    return withAllEdits(out);
}

void Library::followOwnFiles(bool now) {
    static std::atomic<qint64> last{0};
    const auto at = Database::now();
    if (at - last.exchange(at) < 30 && !now)
        return;
    runInBackground([this] {
        const auto moved = local::followMoves();
        if (moved.isEmpty())
            return;
        for (const auto &[from, to] : moved)
            Trackers::moveLinks(from, to, false);
        QMetaObject::invokeMethod(this, [this] { notifyChanged(); });
    });
}

Task *Library::migrate(const QString &fromId, const QString &toId, const QVariantMap &options) {
    return Task::run([this, fromId, toId, options]() -> QVariant {
        migration::Options o;
        o.progress = options.value(QStringLiteral("progress"), true).toBool();
        o.keepOld = options.value(QStringLiteral("keepOld"), false).toBool();
        const auto result = migration::move(fromId, toId, o);
        Trackers::moveLinks(fromId, toId, o.keepOld);
        QMetaObject::invokeMethod(this, [this, fromId, toId, keepOld = o.keepOld] {
            notifyChanged();
            emit saved(toId);
            if (!keepOld)
                emit removed(fromId);
        });
        return QVariantMap{{"read", result.read}, {"nextKey", result.nextKey}, {"id", toId}};
    });
}

namespace {

// Series finished in lately that never had their details read (saved from a
// search, imported, read straight from Home) know no genre or author, which
// Wrapped tells a year by. A few after each check, one try a month each.
void fillDetails() {
    const auto key = QStringLiteral("library.detailsTried");
    const qint64 now = Database::now();
    constexpr qint64 month = 30 * 86400;
    auto tried = Database::pref(key).toMap();
    for (auto it = tried.begin(); it != tried.end();)
        it = it.value().toLongLong() < now - month ? tried.erase(it) : std::next(it);
    int left = 5;
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT s.id, s.media, s.source, s.source_url FROM series s JOIN "
             "(SELECT series_id, MAX(updated_at) AS at FROM progress WHERE completed = 1 AND updated_at > ? GROUP BY series_id) p ON p.series_id = s.id "
             "WHERE s.media IN ('comic', 'novel') AND s.source != 'local' AND (COALESCE(s.genres, '') = '' OR COALESCE(s.author, '') = '') "
             "ORDER BY p.at DESC LIMIT 60"), {now - 365 * 86400})) {
        const auto row = value.toMap();
        const auto id = row.value(QStringLiteral("id")).toString();
        if (tried.contains(id))
            continue;
        if (left-- == 0)
            break;
        tried.insert(id, now);
        try {
            const auto source = row.value(QStringLiteral("source")).toString();
            const auto url = row.value(QStringLiteral("source_url")).toString();
            QString author;
            QStringList genres;
            if (row.value(QStringLiteral("media")).toString() == QLatin1String("comic")) {
                const auto site = comics::Registry::byKey(source);
                if (const auto details = site ? site->details(url) : std::nullopt) {
                    author = details->author;
                    genres = details->genres;
                }
            } else if (const auto site = novels::Registry::byKey(source)) {
                QList<novels::ChapterRef> chapters;
                const auto book = site->book(url, chapters);
                author = book.author;
                genres = book.genres;
            }
            Database::exec(QStringLiteral("UPDATE series SET author = COALESCE(NULLIF(author, ''), ?), genres = COALESCE(NULLIF(genres, ''), ?) WHERE id = ?"),
                           {author, genres.join(QStringLiteral(", ")), id});
        } catch (const Error &) {
        }
    }
    Database::setPref(key, tried);
}

} // namespace

Task *Library::checkUpdates(bool automatic, const QString &only) {
    const auto settings = App::instance()->settings();
    updates::Rules rules;
    rules.lists = settings.value(QStringLiteral("updateLists")).toStringList();
    rules.skipFinished = settings.value(QStringLiteral("updateSkipFinished")).toBool();
    rules.skipUnread = settings.value(QStringLiteral("updateSkipUnread")).toBool();
    rules.skipNotStarted = settings.value(QStringLiteral("updateSkipNotStarted")).toBool();
    const auto autoDownload = settings.value(QStringLiteral("autoDownloadLists")).toStringList();
    const auto autoEpisodes = settings.value(QStringLiteral("autoDownloadEpisodeLists")).toStringList();
    const auto episodeAudio = settings.value(QStringLiteral("autoDownloadAudio")).toString();
    // Checking by hand looks at every series the rules allow.
    const bool skipNotDue = automatic && settings.value(QStringLiteral("updateSkipNotDue"), true).toBool();
    // Read here, on the thread QNetworkInformation lives on.
    QString waitFor;
    if (automatic) {
        const auto *network = QNetworkInformation::instance();
        if (settings.value(QStringLiteral("updateOnlyUnmetered")).toBool() && network &&
            (network->isMetered() || network->transportMedium() == QNetworkInformation::TransportMedium::Cellular))
            waitFor = QStringLiteral("unmetered");
        else if (settings.value(QStringLiteral("updateOnlyCharging")).toBool() && !platform::charging())
            waitFor = QStringLiteral("charging");
    }
    return Task::run([this, rules, autoDownload, autoEpisodes, episodeAudio, waitFor, automatic, skipNotDue, only]() -> QVariant {
        if (!waitFor.isEmpty())
            return QVariantMap{{"checked", 0}, {"newUnits", 0}, {"waiting", waitFor}};
        // When the last check by itself began: Android's job skips one so
        // close to it (App::startBackgroundWork).
        if (automatic)
            Database::setPref(QStringLiteral("library.lastAutoCheck"), Database::now());
        const auto all = Database::query(QStringLiteral(
            "SELECT s.id, s.media, s.source, s.source_url, s.title, s.status, l.category, l.lists, l.known_units, l.last_checked, "
            "(SELECT COUNT(*) FROM progress p WHERE p.series_id = s.id) AS touched, "
            "(SELECT COUNT(*) FROM progress p WHERE p.series_id = s.id AND p.completed = 1) AS read_units "
            "FROM library l JOIN series s ON s.id = l.series_id WHERE s.media IN ('comic', 'novel', 'anime') AND s.source != 'local' "
            // Longest unchecked first: a check cut short (Android stops its
            // job after about ten minutes) is taken up where it ended.
            "ORDER BY l.last_checked IS NOT NULL, l.last_checked"));
        // Recent chapters' release dates, for when each series is due.
        QHash<QString, QList<qint64>> released;
        if (skipNotDue)
            for (const auto &value : Database::query(QStringLiteral(
                     "SELECT series_id, released_at FROM (SELECT u.series_id, u.released_at, "
                     "ROW_NUMBER() OVER (PARTITION BY u.series_id ORDER BY u.idx DESC) AS n FROM units u "
                     "JOIN library l ON l.series_id = u.series_id) WHERE n <= 24"))) {
                const auto row = value.toMap();
                if (const auto at = updates::releaseDate(row.value(QStringLiteral("released_at")).toString()))
                    released[row.value(QStringLiteral("series_id")).toString()].append(*at);
            }
        const qint64 startedAt = Database::now();
        QVariantList rows;
        QVariantList skipped;
        int notDue = 0;
        for (const auto &value : all) {
            const auto row = value.toMap();
            const updates::Entry entry{row.value(QStringLiteral("category")).toString(), row.value(QStringLiteral("status")).toString(),
                                       row.value(QStringLiteral("known_units")).toInt(), row.value(QStringLiteral("read_units")).toInt(),
                                       row.value(QStringLiteral("touched")).toInt() > 0, placedOf(row).more};
            if (!only.isEmpty()) {
                if (row.value("id").toString() == only) rows.append(row);
                continue;
            }
            if (!updates::shouldCheck(entry, rules)) {
                const auto reason = !updates::listed(entry, rules) ? "list"
                    : rules.skipFinished && updates::finishedStatus(entry.status) ? "finished"
                    : rules.skipNotStarted && !entry.started ? "unstarted" : "unread";
                skipped.append(QVariantMap{{"id", row.value("id")}, {"title", row.value("title")}, {"reason", QString::fromLatin1(reason)}});
                continue;
            }
            if (skipNotDue && !updates::due(released.value(row.value(QStringLiteral("id")).toString()),
                                            row.value(QStringLiteral("last_checked")).toLongLong(), startedAt)) {
                skipped.append(QVariantMap{{"id", row.value("id")}, {"title", row.value("title")}, {"reason", "due"}});
                ++notDue;
                continue;
            }
            rows.append(row);
        }
        // Anime kept from AniList: the episodes aired so far, for all of
        // them in a request or two.
        const auto anilistIdOf = [](const QVariantMap &row) {
            if (row.value(QStringLiteral("media")).toString() != QLatin1String("anime") ||
                row.value(QStringLiteral("source")).toString() != QLatin1String("anilist"))
                return 0;
            static const QRegularExpression id(QStringLiteral("/anime/(\\d+)"));
            return id.match(row.value(QStringLiteral("source_url")).toString()).captured(1).toInt();
        };
        QList<int> anilistIds;
        for (const auto &value : rows)
            if (const int id = anilistIdOf(value.toMap()); id > 0)
                anilistIds.append(id);
        const auto aired = anilistIds.isEmpty() ? QHash<int, int>() : Anime::airedEpisodes(anilistIds);
        QList<std::function<QVariantMap()>> jobs;
        for (const auto &value : rows) {
            const auto row = value.toMap();
            const int anilistId = anilistIdOf(row);
            jobs.append([row, anilistId, aired]() -> QVariantMap {
                const auto media = row.value(QStringLiteral("media")).toString();
                const auto url = row.value(QStringLiteral("source_url")).toString();
                if (anilistId > 0) {
                    if (!aired.contains(anilistId))
                        throw Error(QObject::tr("AniList did not answer."), 499);
                    // Episodes keyed by their number, as imports and the
                    // details page keep them.
                    QVariantList units;
                    for (int n = 1; n <= aired.value(anilistId); ++n)
                        units.append(QVariantMap{{"key", QString::number(n)}, {"number", QString::number(n)},
                                                 {"title", tr("Episode %1").arg(n)}});
                    return {{"id", row.value(QStringLiteral("id"))}, {"units", units}, {"quiet", units.isEmpty()}};
                }
                const auto units = media == QLatin1String("comic")   ? Comics::fetchUnits(url)
                                   : media == QLatin1String("anime") ? Anime::fetchUnits(url)
                                                                     : Novels::fetchUnits(url);
                return {{"id", row.value(QStringLiteral("id"))}, {"units", units}};
            });
        }
        const bool digest = Database::pref(QStringLiteral("setting.notifyDigest"), false).toBool();
        // The digest's count so far, kept as it grows: a check stopped
        // before the end leaves it for the next one to post.
        const auto pending = QJsonDocument::fromJson(Database::pref(QStringLiteral("library.pendingDigest")).toString().toUtf8()).object();
        QStringList updated;
        for (const auto &title : pending.value(QStringLiteral("titles")).toArray())
            updated.append(title.toString());
        int total = pending.value(QStringLiteral("total")).toInt();
        bool withEpisodes = pending.value(QStringLiteral("episodes")).toBool();
        int found = 0;
        QElapsedTimer sinceShown;
        sinceShown.start();
        bool unshown = false;
        // Each series is stored as soon as it is checked, so nothing found
        // is lost to a check cut short.
        const auto handle = [&](int i, const Outcome<QVariantMap> &result) {
            const qint64 now = Database::now();
            const auto row = rows.at(i).toMap();
            const auto id = row.value(QStringLiteral("id")).toString();
            const auto units = result.ok() ? result.value->value(QStringLiteral("units")).toList() : QVariantList();
            // Source health: when it last answered, and since when it fails.
            if (units.isEmpty()) {
                // Cancelled or skipped, or an anime that has not aired yet.
                if (result.status == 499 || (result.ok() && result.value->value(QStringLiteral("quiet")).toBool()))
                    return;
                Database::exec(QStringLiteral("INSERT INTO series_health(series_id, failing_since, failures, problem) VALUES(?, ?, 1, ?) "
                                              "ON CONFLICT(series_id) DO UPDATE SET failing_since = COALESCE(failing_since, excluded.failing_since), "
                                              "failures = failures + 1, problem = excluded.problem"),
                               {id, now, result.ok() ? QStringLiteral("No chapters listed") : result.error.left(300)});
                return;
            }
            Database::exec(QStringLiteral("INSERT INTO series_health(series_id, last_ok, failures) VALUES(?, ?, 0) "
                                          "ON CONFLICT(series_id) DO UPDATE SET last_ok = excluded.last_ok, failing_since = NULL, "
                                          "failures = 0, problem = NULL"),
                           {id, now});
            // Chapters not seen before, by key (a re-numbered list is not
            // news).
            QSet<QString> known;
            for (const auto &u : Library::cachedUnits(id))
                known.insert(u.toMap().value(QStringLiteral("key")).toString());
            const int knownCount = row.value(QStringLiteral("known_units")).toInt();
            const bool anime = row.value(QStringLiteral("media")).toString() == QLatin1String("anime");
            QVariantList fresh;
            // An anime's first check only learns its episodes: imports
            // and the details page count those watched, not those aired.
            if (knownCount > 0 && !(anime && row.value(QStringLiteral("last_checked")).isNull()))
                for (const auto &u : units)
                    if (!known.contains(u.toMap().value(QStringLiteral("key")).toString()))
                        fresh.append(u);
            // Never more than the list grew by: a source that changed its
            // chapters' links would otherwise make every chapter new.
            const int grew = std::max(0, int(units.size()) - knownCount);
            if (fresh.size() > grew)
                fresh = units.mid(units.size() - grew);
            storeUnits(id, units);
            Database::exec(QStringLiteral("UPDATE library SET last_checked = ?, new_units = new_units + ?, "
                                          "known_units = ?, latest_title = ? WHERE series_id = ?"),
                           {now, fresh.size(), units.size(), units.last().toMap().value(QStringLiteral("title")), id});
            unshown = true;
            if (fresh.isEmpty())
                return;
            Database::exec(QStringLiteral("UPDATE series_health SET last_new = ? WHERE series_id = ?"), {now, id});
            found += int(fresh.size());
            const auto title = row.value(QStringLiteral("title")).toString();
            // Its new chapters still count and show in Updates.
            const bool muted = seriesSettings(id).value(QStringLiteral("muted")).toBool();
            if (!muted) {
                total += int(fresh.size());
                withEpisodes = withEpisodes || anime;
                updated.append(title);
            }
            // One per series; more chapters later replace it.
            const auto latest = fresh.last().toMap().value(QStringLiteral("title")).toString();
            QStringList keys;
            for (const auto &u : std::as_const(fresh))
                keys.append(u.toMap().value(QStringLiteral("key")).toString());
            if (digest && !muted)
                Database::setPref(QStringLiteral("library.pendingDigest"),
                                  QString::fromUtf8(QJsonDocument(QJsonObject{{"total", total},
                                                                              {"episodes", withEpisodes},
                                                                              {"titles", QJsonArray::fromStringList(updated)}})
                                                        .toJson(QJsonDocument::Compact)));
            else if (!muted)
                Notifications::post({QStringLiteral("chapters"), QStringLiteral("chapters:") + id, title,
                                     (anime ? (fresh.size() == 1 ? tr("1 new episode") : tr("%1 new episodes").arg(fresh.size()))
                                            : (fresh.size() == 1 ? tr("1 new chapter") : tr("%1 new chapters").arg(fresh.size())))
                                         + (latest.isEmpty() ? QString() : QStringLiteral(" · ") + latest),
                                     QVariantMap{{"seriesId", id}},
                                     Database::pref(QStringLiteral("setting.notifyUpdates"), true).toBool(), false, keys});
            const auto on = placedOf(row).all();
            // New episodes, from where the show is watched. (One on no source
            // of its own has none to be downloaded from until it was played.)
            if (anime && std::any_of(on.begin(), on.end(), [&](const QString &list) { return autoEpisodes.contains(list); })) {
                auto from = Anime::downloadsFrom(row.value(QStringLiteral("source")).toString(), anilistIdOf(row));
                if (from.isEmpty())
                    return;
                const auto voice = seriesSettings(id).value(QStringLiteral("voice")).toString();
                from.insert(QStringLiteral("audio"), !episodeAudio.isEmpty() ? episodeAudio : !voice.isEmpty() ? voice
                                : Database::pref(QStringLiteral("setting.animeAudio")).toString());
                from.insert(QStringLiteral("auto"), true);
                for (auto &value : fresh) {
                    auto unit = value.toMap();
                    auto download = from;
                    if (from.contains(QStringLiteral("animeUrl")))
                        download.insert(QStringLiteral("number"), unit.value(QStringLiteral("number")).toDouble());
                    else
                        download.insert(QStringLiteral("episodeUrl"), unit.value(QStringLiteral("url")));
                    download.insert(QStringLiteral("image"), unit.value(QStringLiteral("image")));
                    unit.insert(QStringLiteral("download"), download);
                    value = unit;
                }
                const QVariantMap series{{"id", id}, {"media", row.value(QStringLiteral("media"))}, {"title", title}};
                if (App::windowless())
                    Downloads::queue(series, fresh);
                else
                    QMetaObject::invokeMethod(Downloads::instance(), [series, fresh] { Downloads::instance()->enqueue(series, fresh); });
                return;
            }
            if (!anime && row.value(QStringLiteral("source")).toString() != QLatin1String("wtr-lab")
                && std::any_of(on.begin(), on.end(), [&](const QString &id) { return autoDownload.contains(id); })) {
                // Not the copies by groups this series hides (or other than
                // the one it is read in).
                const auto chosen = seriesSettings(id);
                const auto picked = chosen.value(QStringLiteral("scanlator")).toString();
                const auto hidden = chosen.value(QStringLiteral("hiddenScanlators")).toStringList();
                if (!picked.isEmpty() || !hidden.isEmpty())
                    fresh.removeIf([&](const QVariant &u) {
                        const auto group = u.toMap().value(QStringLiteral("scanlator")).toString();
                        return (!picked.isEmpty() && group != picked) || hidden.contains(group);
                    });
                if (fresh.isEmpty())
                    return;
                const QVariantMap series{{"id", id}, {"media", row.value(QStringLiteral("media"))}, {"title", title}};
                if (App::windowless())
                    Downloads::queue(series, fresh);
                else
                    QMetaObject::invokeMethod(Downloads::instance(), [series, fresh] { Downloads::instance()->enqueue(series, fresh); });
            }
        };
        // A source's series a few at a time at most, as fast as it answers
        // without pushing back; sources side by side, on threads of their
        // own (searches meanwhile are not held up). The library shows what
        // is found every few seconds.
        QStringList sites;
        for (const auto &value : rows)
            sites.append(value.toMap().value(QStringLiteral("source")).toString());
        parallelByKeyEach<QVariantMap>(jobs, sites, 3, [&](int i, const Outcome<QVariantMap> &result) {
            handle(i, result);
            if (unshown && sinceShown.elapsed() > 3000) {
                unshown = false;
                sinceShown.restart();
                QMetaObject::invokeMethod(this, [this] { notifyChanged(); });
            }
        }, automatic ? 3 : 0);
        // One notification for the whole check (and any cut short before
        // it), when chosen.
        if (digest && total > 0)
            Notifications::post({QStringLiteral("chapters"), QStringLiteral("chapters:digest"),
                                 withEpisodes ? tr("%1 new chapters and episodes in your library").arg(total)
                                 : total == 1 ? tr("1 new chapter in your library") : tr("%1 new chapters in your library").arg(total),
                                 QLocale().createSeparatedList(updated.mid(0, 4)) + (updated.size() > 4 ? QStringLiteral(" …") : QString()),
                                 QVariantMap{{"page", "updates"}},
                                 Database::pref(QStringLiteral("setting.notifyUpdates"), true).toBool()});
        Database::setPref(QStringLiteral("library.pendingDigest"), QString());
        QMetaObject::invokeMethod(this, [this, found, updated] {
            notifyChanged();
            Upkeep::instance()->recount();
            if (found > 0)
                emit updatesFound(found, updated);
        });
        // New episodes of shows kept downloaded.
        if (App::windowless())
            Downloads::tendNow({}, {});
        else
            QMetaObject::invokeMethod(Downloads::instance(), [] { Downloads::instance()->tend(); });
        if (only.isEmpty())
            fillDetails();
        return QVariantMap{{"checked", rows.size()}, {"notDue", notDue}, {"skipped", skipped}, {"newUnits", found}, {"titles", updated}};
    });
}

Task *Library::found(int days) {
    return Task::run([days]() -> QVariant {
        const auto rows = Database::query(QStringLiteral(R"(
            SELECT f.series_id AS id, f.found_at, u.unit_key AS key, u.number, u.title, u.url, u.released_at AS released, u.scanlator, u.idx,
                   COALESCE(p.completed, 0) AS read,
                   EXISTS (SELECT 1 FROM downloads d WHERE d.series_id = f.series_id AND d.unit_key = f.unit_key AND d.status = 'done') AS downloaded
            FROM finds f JOIN library l ON l.series_id = f.series_id
            JOIN units u ON u.series_id = f.series_id AND u.unit_key = f.unit_key
            LEFT JOIN progress p ON p.series_id = f.series_id AND p.unit_key = f.unit_key
            WHERE f.found_at > ? ORDER BY f.found_at DESC, u.idx LIMIT 1200
        )"), {Database::now() - qint64(days) * 86400});
        QVariantList out;
        QVariantList series;
        QHash<QString, int> at;
        QString day;
        const auto close = [&] {
            if (!series.isEmpty())
                out.append(QVariantMap{{"day", day}, {"series", series}});
            series.clear();
            at.clear();
        };
        for (const auto &value : rows) {
            auto unit = value.toMap();
            const auto id = unit.take(QStringLiteral("id")).toString();
            const auto on = QDateTime::fromSecsSinceEpoch(unit.take(QStringLiteral("found_at")).toLongLong()).date().toString(Qt::ISODate);
            unit.remove(QStringLiteral("idx"));
            unit.insert(QStringLiteral("read"), unit.value(QStringLiteral("read")).toInt() > 0);
            unit.insert(QStringLiteral("downloaded"), unit.value(QStringLiteral("downloaded")).toInt() > 0);
            if (on != day) {
                close();
                day = on;
            }
            if (!at.contains(id)) {
                auto row = Library::instance()->seriesRow(id);
                if (row.isEmpty())
                    continue;
                row.remove(QStringLiteral("description"));
                row.insert(QStringLiteral("units"), QVariantList());
                at.insert(id, int(series.size()));
                series.append(row);
            }
            auto row = series.at(at.value(id)).toMap();
            auto units = row.value(QStringLiteral("units")).toList();
            units.append(unit);
            row.insert(QStringLiteral("units"), units);
            series[at.value(id)] = row;
        }
        close();
        return out;
    });
}

Task *Library::fresh(int limit) {
    return Task::run([limit]() -> QVariant {
        QVariantList out;
        const auto rows = Database::query(QStringLiteral(R"(
            SELECT l.series_id AS id, l.new_units AS count, l.latest_title AS latestTitle, COALESCE(f.at, 0) AS at
            FROM library l LEFT JOIN (SELECT series_id, MAX(found_at) AS at FROM finds GROUP BY series_id) f ON f.series_id = l.series_id
            WHERE l.new_units > 0 ORDER BY COALESCE(f.at, l.last_checked, 0) DESC, l.added_at DESC LIMIT ?
        )"), {limit});
        for (const auto &value : rows) {
            const auto entry = value.toMap();
            const auto id = entry.value(QStringLiteral("id")).toString();
            auto row = Library::instance()->seriesRow(id);
            if (row.isEmpty())
                continue;
            row.remove(QStringLiteral("description"));
            row.insert(QStringLiteral("count"), entry.value(QStringLiteral("count")));
            row.insert(QStringLiteral("latestTitle"), entry.value(QStringLiteral("latestTitle")));
            row.insert(QStringLiteral("at"), entry.value(QStringLiteral("at")));
            row.insert(QStringLiteral("units"), Database::query(QStringLiteral(R"(
                SELECT u.unit_key AS key, u.number, u.title FROM finds f JOIN units u ON u.series_id = f.series_id AND u.unit_key = f.unit_key
                LEFT JOIN progress p ON p.series_id = f.series_id AND p.unit_key = f.unit_key
                WHERE f.series_id = ? AND COALESCE(p.completed, 0) = 0 ORDER BY f.found_at DESC, CAST(u.number AS REAL) DESC LIMIT ?
            )"), {id, std::min(entry.value(QStringLiteral("count")).toInt(), 60)}));
            out.append(row);
        }
        return out;
    });
}

QVariantMap Library::stats() const {
    return {{"saved", Database::scalar(QStringLiteral("SELECT COUNT(*) FROM library")).toInt()},
            {"read", Database::scalar(QStringLiteral("SELECT COUNT(*) FROM progress WHERE completed = 1")).toInt()},
            {"series", Database::scalar(QStringLiteral("SELECT COUNT(DISTINCT series_id) FROM progress")).toInt()}};
}

} // namespace sc
