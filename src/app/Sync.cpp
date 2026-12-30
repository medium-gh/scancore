#include "Sync.h"
#include <QObject>
#include <QSqlDatabase>
#include <QSqlError>
#include <QSqlRecord>
#include <QSqlQuery>
#include <QScopeGuard>
#include "Extensions.h"

#include "Activity.h"
#include "App.h"
#include "Library.h"
#include "Live.h"
#include "Playlists.h"
#include "core/Migration.h"
#include "core/Profiles.h"
#include "core/Database.h"
#include "core/ListOrder.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkInformation>
#include <QSaveFile>
#include <QUuid>
#include <QSet>
#include <QXmlStreamReader>

namespace sc {

namespace {

constexpr int kFormatVersion = 1;
// Removals older than this are no longer sent: every device has seen them.
constexpr qint64 kRemovalLifetime = 180 * 86400;

QString platformName() {
#if defined(Q_OS_ANDROID)
    return QStringLiteral("android");
#elif defined(Q_OS_WIN)
    return QStringLiteral("windows");
#elif defined(Q_OS_MACOS)
    return QStringLiteral("macos");
#elif defined(Q_OS_IOS)
    return QStringLiteral("ios");
#else
    return QStringLiteral("linux");
#endif
}

const auto kRestoreOwnPref = QStringLiteral("sync.restoreOwn");

QString ownFile() { return Activity::deviceId() + QStringLiteral(".json"); }

// ------------------------------------------------------------------ folder

class FolderStore : public Sync::Store {
public:
    explicit FolderStore(const QString &root) : m_dir(root + QStringLiteral("/SCANCORE Sync/devices")) {}
    void ensure() override {
        if (!QDir().mkpath(m_dir.path()))
            throw Error(QObject::tr("Could not use the folder %1.").arg(QDir::toNativeSeparators(m_dir.path())));
    }
    QList<Sync::Entry> list() override {
        QList<Sync::Entry> entries;
        for (const auto &info : m_dir.entryInfoList({QStringLiteral("*.json")}, QDir::Files))
            entries.append({info.fileName(), QString::number(info.lastModified().toMSecsSinceEpoch()) + QLatin1Char('/') +
                                                 QString::number(info.size()), {}});
        return entries;
    }
    QByteArray read(const QString &name) override {
        QFile file(m_dir.filePath(name));
        if (!file.open(QIODevice::ReadOnly))
            throw Error(QStringLiteral("Could not read %1.").arg(name));
        return file.readAll();
    }
    void write(const QString &name, const QByteArray &data) override {
        QSaveFile file(m_dir.filePath(name));
        if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit())
            throw Error(QStringLiteral("Could not write to %1.").arg(QDir::toNativeSeparators(m_dir.path())));
    }

private:
    QDir m_dir;
};

// ------------------------------------------------------------------ WebDAV

class WebDavStore : public Sync::Store {
public:
    WebDavStore(QString url, const QString &user, const QString &password) : m_root(std::move(url)) {
        if (!m_root.endsWith(QLatin1Char('/')))
            m_root += QLatin1Char('/');
        m_auth = "Basic " + (user + QLatin1Char(':') + password).toUtf8().toBase64();
    }
    void ensure() override {
        for (const auto &path : {QStringLiteral("SCANCORE/"), QStringLiteral("SCANCORE/devices/")}) {
            const auto response = call("MKCOL", m_root + path);
            // 201 made it; 405 means it is there already.
            if (!response.ok() && response.status != 405 && response.status != 301)
                fail(response, path);
        }
    }
    QList<Sync::Entry> list() override {
        const QByteArray body = R"(<?xml version="1.0" encoding="utf-8"?>)"
                                R"(<d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getlastmodified/>)"
                                R"(<d:getcontentlength/></d:prop></d:propfind>)";
        const auto response = call("PROPFIND", devices(), body, {{"Depth", "1"}, {"Content-Type", "application/xml"}});
        if (response.status != 207)
            fail(response, QStringLiteral("SCANCORE/devices/"));
        QList<Sync::Entry> entries;
        QXmlStreamReader xml(response.body);
        QString href, tag;
        while (!xml.atEnd()) {
            xml.readNext();
            if (xml.isStartElement() && xml.namespaceUri() == QLatin1String("DAV:")) {
                const auto name = xml.name();
                if (name == QLatin1String("response"))
                    href.clear(), tag.clear();
                else if (name == QLatin1String("href"))
                    href = xml.readElementText();
                else if (name == QLatin1String("getetag") || name == QLatin1String("getlastmodified") ||
                         name == QLatin1String("getcontentlength"))
                    tag += xml.readElementText() + QLatin1Char('|');
            } else if (xml.isEndElement() && xml.name() == QLatin1String("response") &&
                       xml.namespaceUri() == QLatin1String("DAV:")) {
                const auto file = QUrl::fromPercentEncoding(href.section(QLatin1Char('/'), -1).toUtf8());
                if (file.endsWith(QLatin1String(".json")))
                    entries.append({file, tag, {}});
            }
        }
        if (xml.hasError())
            throw Error(QStringLiteral("The WebDAV file list was incomplete. Try syncing again."));
        return entries;
    }
    QByteArray read(const QString &name) override {
        const auto response = call("GET", devices() + QString::fromLatin1(QUrl::toPercentEncoding(name)));
        if (!response.ok())
            fail(response, name);
        return response.body;
    }
    void write(const QString &name, const QByteArray &data) override {
        const auto response = call("PUT", devices() + QString::fromLatin1(QUrl::toPercentEncoding(name)), data,
                                   {{"Content-Type", "application/json"}});
        if (!response.ok())
            fail(response, name);
    }

private:
    QString devices() const { return m_root + QStringLiteral("SCANCORE/devices/"); }
    Response call(const QByteArray &method, const QString &url, const QByteArray &body = {}, Headers headers = {}) {
        Request request;
        request.method = method;
        request.url = QUrl(url);
        request.body = body;
        headers.append({"Authorization", m_auth});
        request.headers = headers;
        request.timeoutMs = 30000;
        return Http::send(request);
    }
    [[noreturn]] static void fail(const Response &response, const QString &what) {
        if (response.status == 401 || response.status == 403)
            throw Error(QObject::tr("The WebDAV server refused the user name or password."), response.status);
        if (response.status == 404 || response.status == 409)
            throw Error(QObject::tr("The WebDAV server has no folder at that address."), response.status);
        if (response.status == 507)
            throw Error(QObject::tr("The WebDAV server is out of space."), response.status);
        throw Error(QStringLiteral("The WebDAV server answered %1 for %2.").arg(response.status).arg(what), response.status);
    }

    QString m_root;
    QByteArray m_auth;
};

// ------------------------------------------------------------------ website

// A SCANCORE website keeps each account's device snapshots
// (/api/app/devices), signed in through the app's cookies.
class ServerStore : public Sync::Store {
public:
    explicit ServerStore(QString site) : m_site(std::move(site)) {}
    void ensure() override {}
    QList<Sync::Entry> list() override {
        const auto since = Database::pref(QStringLiteral("account.devicesSince"), 0).toLongLong();
        const auto response =
            Http::get(QUrl(m_site + QStringLiteral("/api/app/devices?since=%1").arg(since)), {{"Accept", "application/json"}}, 30000);
        if (!response.ok())
            throw Error(QStringLiteral("The website answered %1 for device sync.").arg(response.status), response.status);
        QList<Sync::Entry> entries;
        for (const auto &value : response.json().object().value("devices").toArray()) {
            const auto device = value.toObject();
            const auto updated = qint64(device.value("updatedAt").toDouble());
            m_newest = std::max(m_newest, updated);
            entries.append({device.value("deviceId").toString() + QStringLiteral(".json"), QString::number(updated),
                            QJsonDocument(device.value("data").toObject()).toJson(QJsonDocument::Compact)});
        }
        return entries;
    }
    bool incremental() const override { return true; }
    QByteArray read(const QString &) override { return {}; }
    void write(const QString &name, const QByteArray &data) override {
        const auto snapshot = QJsonDocument::fromJson(data).object();
        const auto device = snapshot.value("device").toObject();
        Request request;
        request.method = "PUT";
        request.url = QUrl(m_site + QStringLiteral("/api/app/devices/") + name.chopped(5));
        request.body = QJsonDocument(QJsonObject{{"name", device.value("name")},
                                                 {"platform", device.value("platform")},
                                                 {"data", snapshot}})
                           .toJson(QJsonDocument::Compact);
        request.headers = {{"Content-Type", "application/json"}, {"Accept", "application/json"}};
        request.timeoutMs = 30000;
        const auto response = Http::send(request);
        if (!response.ok())
            throw Error(QStringLiteral("The website answered %1 when saving this device.").arg(response.status), response.status);
        if (m_newest > 0)
            Database::setPref(QStringLiteral("account.devicesSince"), m_newest);
    }

private:
    QString m_site;
    qint64 m_newest = 0;
};

QJsonObject seriesJson(const QVariantMap &row) {
    QJsonObject out;
    for (const auto *key : {"media", "source", "sourceUrl", "title", "cover", "author", "status", "genres"}) {
        const auto value = row.value(QLatin1String(key)).toString();
        if (!value.isEmpty())
            out.insert(QLatin1String(key), value);
    }
    const auto extra = QJsonDocument::fromJson(row.value("extra").toByteArray());
    if (extra.isObject())
        out.insert(QStringLiteral("extra"), extra.object());
    return out;
}

} // namespace

// ------------------------------------------------------------------ snapshot

// Use the same conflict clocks for backups and live devices. Never import
// credentials, extensions, local paths or device identity during a merge.
static QJsonObject readingSnapshot(QSqlDatabase *backup) {
    const auto rows = [backup](const QString &sql, const QVariantList &binds = {}) -> QVariantList {
        if (!backup) return Database::query(sql, binds);
        QSqlQuery q(*backup);
        if (!q.prepare(sql))
            throw Error(QStringLiteral("This older backup needs a full restore."));
        for (const auto &v : binds) q.addBindValue(v);
        if (!q.exec()) throw Error(QStringLiteral("Could not read the backup."));
        QVariantList records;
        const auto fields = q.record();
        while (q.next()) {
            QVariantMap row;
            for (int i = 0; i < fields.count(); ++i) row.insert(fields.fieldName(i), q.value(i));
            records.append(row);
        }
        if (q.lastError().isValid()) throw Error(QStringLiteral("Could not read the backup."));
        return records;
    };
    const auto removalCutoff = backup ? 0 : Database::now() - kRemovalLifetime;
    QJsonObject series;
    for (const auto &value : rows(QStringLiteral(R"(
            SELECT id, media, source, source_url AS sourceUrl, title, cover, author, status, genres, extra FROM series
            WHERE id IN (SELECT series_id FROM library UNION SELECT series_id FROM progress UNION SELECT series_id FROM series_settings UNION SELECT series_id FROM bookmarks) AND source != 'local'
        )"))) {
        const auto row = value.toMap();
        series.insert(row.value("id").toString(), seriesJson(row));
    }
    QJsonObject library;
    // A backup from before 3.7 has no such column.
    const bool several = !backup || !rows(QStringLiteral("SELECT 1 FROM pragma_table_info('library') WHERE name = 'lists'")).isEmpty();
    for (const auto &value : rows(
             QStringLiteral("SELECT series_id, category, added_at, COALESCE(changed_at, added_at) AS changed, favourite, %1 AS lists FROM library "
                            "WHERE series_id NOT LIKE '%:local:%'").replace(QLatin1String("%1"), several ? QStringLiteral("lists") : QStringLiteral("NULL")))) {
        const auto row = value.toMap();
        // [category, added, changed, favourite, [own lists besides]]; apps
        // before 2.0 read the first three, before 3.7 the first four.
        QJsonArray entry{row.value("category").toString(), row.value("added_at").toLongLong(), row.value("changed").toLongLong(),
                         row.value("favourite").toInt()};
        if (several)
            entry.append(QJsonArray::fromStringList(lists::unpacked(row.value("lists").toString())));
        library.insert(row.value("series_id").toString(), entry);
    }
    QJsonObject removed;
    for (const auto &value : rows(QStringLiteral("SELECT series_id, removed_at FROM library_removed WHERE removed_at > ?"),
                                             {removalCutoff})) {
        const auto row = value.toMap();
        removed.insert(row.value("series_id").toString(), row.value("removed_at").toLongLong());
    }
    QJsonObject progress;
    // A backup from before finished_at has no such column.
    const bool finishes = !backup || !rows(QStringLiteral("SELECT 1 FROM pragma_table_info('progress') WHERE name = 'finished_at'")).isEmpty();
    for (const auto &value : rows(QStringLiteral(
             "SELECT series_id, unit_key, unit_title, unit_number, unit_url, position, percent, completed, updated_at, %1 AS finished_at FROM progress "
             "WHERE series_id NOT LIKE '%:local:%'").replace(QLatin1String("%1"), finishes ? QStringLiteral("finished_at") : QStringLiteral("NULL")))) {
        const auto row = value.toMap();
        const auto id = row.value("series_id").toString();
        auto units = progress.value(id).toObject();
        units.insert(row.value("unit_key").toString(),
                     QJsonArray{row.value("unit_title").toString(), row.value("unit_number").toString(), row.value("unit_url").toString(),
                                row.value("position").toString(), row.value("percent").toDouble(), row.value("completed").toInt(),
                                row.value("updated_at").toLongLong(), row.value("finished_at").toLongLong()});
        progress.insert(id, units);
    }
    // Bookmarks, and those taken off lately: {series: {chapter: when}}.
    QJsonObject bookmarks;
    for (const auto &value : rows(QStringLiteral("SELECT series_id, unit_key, created_at FROM bookmarks WHERE series_id NOT LIKE '%:local:%'"))) {
        const auto row = value.toMap();
        auto units = bookmarks.value(row.value("series_id").toString()).toObject();
        units.insert(row.value("unit_key").toString(), row.value("created_at").toLongLong());
        bookmarks.insert(row.value("series_id").toString(), units);
    }
    QJsonObject bookmarksRemoved;
    for (const auto &value : rows(QStringLiteral("SELECT series_id, unit_key, removed_at FROM bookmarks_removed WHERE removed_at > ?"),
                                             {removalCutoff})) {
        const auto row = value.toMap();
        auto units = bookmarksRemoved.value(row.value("series_id").toString()).toObject();
        units.insert(row.value("unit_key").toString(), row.value("removed_at").toLongLong());
        bookmarksRemoved.insert(row.value("series_id").toString(), units);
    }
    // History taken out: {scope: when}, so it goes on every device.
    QJsonObject historyCleared;
    QHash<QString, qint64> cleared;
    for (const auto &value : rows(QStringLiteral("SELECT scope, cleared_at FROM history_cleared"))) {
        const auto row = value.toMap();
        cleared.insert(row.value("scope").toString(), row.value("cleared_at").toLongLong());
    }
    for (auto it = cleared.begin(); it != cleared.end(); ++it)
        if (!it.key().contains(QLatin1String(":local:")))
            historyCleared.insert(it.key(), it.value());
    // Each series' own settings: {series: [settings, changed]}.
    QJsonObject seriesSettings;
    for (const auto &value : rows(QStringLiteral("SELECT series_id, value, changed_at FROM series_settings WHERE series_id NOT LIKE '%:local:%'"))) {
        const auto row = value.toMap();
        seriesSettings.insert(row.value("series_id").toString(),
                              QJsonArray{QJsonDocument::fromJson(row.value("value").toByteArray()).object(), row.value("changed_at").toLongLong()});
    }
    const auto prefs = rows(QStringLiteral("SELECT value FROM prefs WHERE key='libraryCategories'"));
    const auto categories = prefs.isEmpty() ? QJsonObject{} :
        QJsonDocument::fromJson(prefs.first().toMap().value("value").toByteArray()).object().value("v").toObject();
    return {{"format", "scancore-sync"},
            {"version", kFormatVersion},
            {"device", QJsonObject{{"id", Activity::deviceId()},
                                   {"name", Activity::deviceName()},
                                   {"platform", platformName()},
                                   {"app", QCoreApplication::applicationVersion()}}},
            {"updatedAt", Database::now()},
            {"series", series},
            {"library", library},
            {"removed", removed},
            {"progress", progress},
            {"historyCleared", historyCleared},
            {"bookmarks", bookmarks},
            {"bookmarksRemoved", bookmarksRemoved},
            {"seriesSettings", seriesSettings},
            {"categories", QJsonArray{categories.value("list").toArray(), categories.value("changed").toInteger(),
                                      categories.value("layout").toObject()}}};
}

int Sync::mergeBackup(const QString &path) {
    const auto name = QUuid::createUuid().toString();
    const auto cleanup = qScopeGuard([&] { QSqlDatabase::removeDatabase(name); });
    auto db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), name);
    db.setConnectOptions(QStringLiteral("QSQLITE_OPEN_READONLY"));
    db.setDatabaseName(path);
    if (!db.open() || !QSqlQuery(db).exec(QStringLiteral("PRAGMA trusted_schema=OFF")))
        throw Error(QObject::tr("Could not open this backup."));
    return merge(readingSnapshot(&db), true);
}

QJsonObject Sync::snapshot() {
    auto result = readingSnapshot(nullptr);
    result.insert("activity", Activity::rowsForSync());
    result.insert("playlists", Playlists::forSync());
    result.insert("seriesTime", Activity::seriesForSync());
    result.insert("year", Activity::yearForSync());
    result.insert("moved", QJsonObject::fromVariantMap(migration::moves()));
    result.insert("look", App::lookForSync());
    result.insert("extensions", Extensions::setupForSync());
    return result;
}

QString Sync::platform() { return platformName(); }

QJsonObject Sync::unitPayload(const QString &seriesId, const QString &unitKey) {
    if (seriesId.contains(QLatin1String(":local:")))
        return {};
    const auto rows = Database::query(QStringLiteral("SELECT unit_title, unit_number, unit_url, position, percent, completed, updated_at "
                                                     "FROM progress WHERE series_id = ? AND unit_key = ?"),
                                      {seriesId, unitKey});
    const auto series = Database::query(QStringLiteral("SELECT media, source, source_url AS sourceUrl, title, cover, author, status, genres, "
                                                       "extra FROM series WHERE id = ? AND source != 'local'"),
                                        {seriesId});
    if (rows.isEmpty() || series.isEmpty())
        return {};
    const auto row = rows.first().toMap();
    return {{"seriesId", seriesId},
            {"series", seriesJson(series.first().toMap())},
            {"unitKey", unitKey},
            {"unit", QJsonArray{row.value("unit_title").toString(), row.value("unit_number").toString(), row.value("unit_url").toString(),
                                row.value("position").toString(), row.value("percent").toDouble(), row.value("completed").toInt(),
                                row.value("updated_at").toLongLong()}}};
}

namespace {
constexpr auto kPositions = "sync.positionChoices";

// Device clocks have one-second resolution. A simultaneous update must
// converge on the same completion flag and percentage on both devices.
struct ProgressStamp {
    qint64 time = -1;
    bool completed = false;
    double percent = 0;

    static ProgressStamp from(const QVariantMap &row) {
        return {row.value("updated_at", -1).toLongLong(), row.value("completed").toBool(), row.value("percent").toDouble()};
    }
    bool accepts(const QJsonArray &p) const {
        if (p.size() < 7 || !p.at(4).isDouble() || !p.at(6).isDouble()) return false;
        const auto at = p.at(6).toInteger();
        if (at != time) return at > time;
        if (bool(p.at(5).toInt()) != completed) return !completed;
        return std::clamp(p.at(4).toDouble(), 0.0, 1.0) > percent;
    }
};

// Changed on two devices in the same second: each has to choose the same
// one, so the one that says more wins, and of two as long the later letters.
// (Kept wins over taken out, see merge.)
std::pair<qsizetype, QByteArray> weight(const QJsonArray &what) {
    const auto text = QJsonDocument(what).toJson(QJsonDocument::Compact);
    return {text.size(), text};
}

bool rememberPosition(QVariantList &choices, const QString &id, const QString &key, const QJsonArray &p, qint64 localAt) {
    const auto at = p.at(6).toInteger();
    if (localAt < 0 || at <= localAt || at - localAt > 2 * 86400 || at > Database::now() + 300 ||
        p.at(5).toInt() || p.at(4).toDouble() <= 0 || p.at(3).toString().isEmpty())
        return false;
    const auto old = Database::one(QStringLiteral(
        "SELECT s.title,p.percent,p.position FROM progress p JOIN series s ON s.id=p.series_id "
        "WHERE p.series_id=? AND p.unit_key=? AND p.completed=0"), {id, key});
    const double before = old.value("percent").toDouble();
    if (old.value("position").toString().isEmpty() || before - p.at(4).toDouble() < 0.25)
        return false;
    choices.prepend(QVariantMap{{"id", id}, {"key", key}, {"title", old.value("title")},
        {"unit", p.at(0).toString()}, {"at", at}, {"token", QUuid::createUuid().toString()},
        {"previous", old.value("position")}, {"before", before},
        {"incoming", p.at(3).toString()}, {"after", p.at(4).toDouble()}});
    return true;
}
} // namespace

bool Sync::mergeUnit(const QJsonObject &payload) {
    const auto id = payload.value("seriesId").toString();
    const auto key = payload.value("unitKey").toString();
    const auto p = payload.value("unit").toArray();
    if (id.isEmpty() || key.isEmpty() || p.size() < 7 || id.contains(QLatin1String(":local:")))
        return false;
    const qint64 at = p.at(6).toInteger();
    if (at <= migration::movedAt(id, migration::moves()) || at <= Library::clearedAt(id, Library::historyCleared()))
        return false;
    auto map = payload.value("series").toObject().toVariantMap();
    if (!profiles::allowsSeries(map, profiles::maturity(), true))
        return false;
    bool merged = false;
    Database::transaction([&] {
        const auto local = ProgressStamp::from(Database::one(QStringLiteral(
            "SELECT updated_at, completed, percent FROM progress WHERE series_id = ? AND unit_key = ?"), {id, key}));
        if (!local.accepts(p)) return;
        if (local.time >= 0) {
            auto choices = Database::pref(kPositions).toList();
            if (!Database::pref("account.localOnly").toBool() && rememberPosition(choices, id, key, p, local.time))
                Database::setPref(kPositions, choices.mid(0, 20));
        }
        if (!Database::scalar(QStringLiteral("SELECT 1 FROM series WHERE id = ?"), {id}).isValid()) {
            if (map.value(QStringLiteral("title")).toString().isEmpty())
                return;
            map.insert(QStringLiteral("id"), id);
            Library::upsertSeries(map);
        }
        Database::query(QStringLiteral(R"(
            INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, position, percent, completed, updated_at)
            VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(series_id, unit_key) DO UPDATE SET unit_title = excluded.unit_title,
                unit_number = excluded.unit_number, unit_url = excluded.unit_url, position = excluded.position,
                percent = excluded.percent, completed = MAX(progress.completed, excluded.completed),
                updated_at = excluded.updated_at
        )"),
                        {id, key, p.at(0).toString(), p.at(1).toString(), p.at(2).toString(),
                         p.at(3).toString().isEmpty() ? QVariant() : QVariant(p.at(3).toString()), std::clamp(p.at(4).toDouble(), 0.0, 1.0),
                         p.at(5).toInt() ? 1 : 0, at});
        merged = true;
    });
    return merged;
}

namespace {

// Only keep a displaced unfinished position while it still corresponds to
// the exact row installed by this merge. New reading supersedes the choice.
bool stillCurrent(const QVariantMap &choice) {
    const auto row = Database::one(QStringLiteral(
        "SELECT updated_at,position,completed FROM progress WHERE series_id=? AND unit_key=?"),
        {choice.value("id"), choice.value("key")});
    return !row.isEmpty() && !row.value("completed").toBool()
        && row.value("updated_at").toLongLong() == choice.value("at").toLongLong()
        && row.value("position").toString() == choice.value("incoming").toString();
}
} // namespace

QVariantList Sync::positionChoices() const {
    QVariantList result;
    if (Database::pref("account.localOnly").toBool()) return result;
    for (const auto &entry : Database::pref(kPositions).toList())
        if (stillCurrent(entry.toMap())) result.append(entry);
    return result;
}

bool Sync::choosePosition(const QString &token, bool previous) {
    bool applied = false;
    Database::transaction([&] {
        if (Database::pref("account.localOnly").toBool()) return;
        auto choices = Database::pref(kPositions).toList();
        for (qsizetype i = 0; i < choices.size(); ++i) {
            const auto choice = choices.at(i).toMap();
            if (choice.value("token").toString() != token) continue;
            if (stillCurrent(choice)) {
                if (previous)
                    Database::exec(QStringLiteral("UPDATE progress SET position=?, percent=?, updated_at=? WHERE series_id=? AND unit_key=?"),
                                   {choice.value("previous"), choice.value("before"),
                                    std::max(Database::now(), choice.value("at").toLongLong() + 1),
                                    choice.value("id"), choice.value("key")});
                applied = true;
            }
            choices.removeAt(i);
            Database::setPref(kPositions, choices);
            break;
        }
    });
    if (applied) Library::instance()->notifyChanged();
    return applied;
}

int Sync::merge(const QJsonObject &s, bool own, bool missingOnly) {
    if (s.value("format").toString() != QLatin1String("scancore-sync"))
        throw Error(QStringLiteral("That is not a SCANCORE sync file."));
    const auto device = s.value("device").toObject().value("id").toString();
    if (device.isEmpty() || (device == Activity::deviceId() && !own))
        return 0;
    // Series moved to another source there: their old progress goes here too.
    const int moved = missingOnly ? 0 : migration::applyMoves(s.value("moved").toObject().toVariantMap());
    const auto series = s.value("series").toObject();
    const auto library = s.value("library").toObject();
    const auto removed = s.value("removed").toObject();
    const auto progress = s.value("progress").toObject();
    int changes = 0;

    QSet<QString> ensured;
    // A series the progress or library refers to, from the snapshot, unless
    // stored here already.
    const auto level = profiles::maturity();
    const auto ensureSeries = [&](const QString &id) {
        if (ensured.contains(id))
            return true;
        const auto row = series.value(id).toObject();
        if (level != profiles::All && !profiles::allowsSeries(row.toVariantMap(), level, true))
            return false;
        if (Database::scalar(QStringLiteral("SELECT 1 FROM series WHERE id = ?"), {id}).isValid()) {
            ensured.insert(id);
            return true;
        }
        if (row.isEmpty())
            return false;
        auto map = row.toVariantMap();
        ensured.insert(id);
        map.insert(QStringLiteral("id"), id);
        Library::upsertSeries(map);
        return true;
    };

    Database::transaction([&] {
        // Library: the latest change to each series wins.
        QHash<QString, qint64> localSaved;
        QHash<QString, QVariantMap> localEntry;
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id, COALESCE(changed_at, added_at) AS at, category, favourite, lists FROM library"))) {
            const auto row = value.toMap();
            localSaved.insert(row.value("series_id").toString(), row.value("at").toLongLong());
            localEntry.insert(row.value("series_id").toString(), row);
        }
        QHash<QString, qint64> localRemoved;
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id, removed_at FROM library_removed")))
            localRemoved.insert(value.toMap().value("series_id").toString(), value.toMap().value("removed_at").toLongLong());
        QSet<QString> ids;
        for (const auto &id : library.keys())
            ids.insert(id);
        for (const auto &id : removed.keys())
            ids.insert(id);
        for (const auto &id : std::as_const(ids)) {
            const auto entry = library.value(id).toArray();
            qint64 savedAt = entry.isEmpty() ? -1 : entry.at(2).toInteger();
            const qint64 removedAt = removed.contains(id) ? removed.value(id).toInteger() : -1;
            if (missingOnly) {
                // This is an explicit re-add. A normal sync would apply the
                // newer local removal again at the next exchange.
                if (localSaved.contains(id) || entry.size() < 3 || savedAt < 0 || savedAt < removedAt)
                    continue;
                savedAt = QDateTime::currentMSecsSinceEpoch();
            }
            const qint64 remoteAt = std::max(savedAt, removedAt);
            const qint64 localAt = std::max(localSaved.value(id, -1), localRemoved.value(id, -1));
            if (remoteAt < localAt || remoteAt < 0)
                continue;
            if (remoteAt == localAt) {
                if (savedAt < removedAt)
                    continue;
                // (What an older app does not send counts as the same.)
                const auto here = localEntry.value(id);
                const auto hereLists = QJsonArray::fromStringList(lists::unpacked(here.value("lists").toString()));
                const auto thereLists = QJsonArray::fromStringList(lists::unpacked(lists::packed(entry.at(4).toVariant().toStringList())));
                if (localSaved.value(id, -1) == localAt &&
                    weight({entry.at(0).toString(QStringLiteral("reading")), entry.size() > 3 ? entry.at(3).toInt() : here.value("favourite").toInt(),
                            entry.size() > 4 ? thereLists : hereLists}) <=
                        weight({here.value("category").toString(), here.value("favourite").toInt(), hereLists}))
                    continue;
            }
            if (savedAt >= removedAt) {
                if (!ensureSeries(id))
                    continue;
                // An older app sends no favourite, or only one list; those
                // here stay.
                const bool hasFavourite = entry.size() > 3, hasLists = entry.size() > 4;
                Database::query(QStringLiteral("INSERT INTO library(series_id, category, added_at, changed_at, favourite, lists) VALUES(?, ?, ?, ?, ?, ?) "
                                               "ON CONFLICT(series_id) DO UPDATE SET category = excluded.category, "
                                               "changed_at = excluded.changed_at%1%2")
                                    .arg(hasFavourite ? QStringLiteral(", favourite = excluded.favourite") : QString(),
                                         hasLists ? QStringLiteral(", lists = excluded.lists") : QString()),
                                {id, entry.at(0).toString(QStringLiteral("reading")), entry.at(1).toInteger(), savedAt,
                                 hasFavourite ? entry.at(3).toInt() : 0, lists::packed(entry.at(4).toVariant().toStringList())});
                Database::query(QStringLiteral("DELETE FROM library_removed WHERE series_id = ?"), {id});
            } else {
                Database::query(QStringLiteral("DELETE FROM library WHERE series_id = ?"), {id});
                Database::query(QStringLiteral("INSERT OR REPLACE INTO library_removed(series_id, removed_at) VALUES(?, ?)"),
                                {id, removedAt});
            }
            ++changes;
        }

        if (missingOnly) return;

        // History taken out there, then progress: the latest save of each
        // chapter or episode wins, unless its history was taken out since.
        changes += Library::applyHistoryCleared(s.value("historyCleared").toObject().toVariantMap());
        const auto cleared = Library::historyCleared();
        QHash<QString, ProgressStamp> localProgress;
        QSet<QString> undated; // finished here at a time not known
        for (const auto &value : Database::query(QStringLiteral("SELECT series_id, unit_key, updated_at, completed, percent, finished_at FROM progress"))) {
            const auto row = value.toMap();
            const auto key = QString(row.value("series_id").toString() + QLatin1Char('\n') + row.value("unit_key").toString());
            localProgress.insert(key, ProgressStamp::from(row));
            if (row.value("completed").toBool() && row.value("finished_at").isNull())
                undated.insert(key);
        }
        const auto moves = migration::moves();
        auto choices = Database::pref(kPositions).toList();
        const bool review = !own && !Database::pref("account.localOnly").toBool();
        bool changedChoices = false;
        for (auto it = progress.begin(); it != progress.end(); ++it) {
            const auto units = it.value().toObject();
            const qint64 movedAway = std::max(migration::movedAt(it.key(), moves), Library::clearedAt(it.key(), cleared));
            bool known = false;
            for (auto unit = units.begin(); unit != units.end(); ++unit) {
                const auto p = unit.value().toArray();
                const qint64 at = p.at(6).toInteger();
                // From before this series was moved to another source.
                const auto local = localProgress.value(it.key() + QLatin1Char('\n') + unit.key());
                if (at <= movedAway || !local.accepts(p)) {
                    // Told first by itself (Live), without when it was finished.
                    if (at > movedAway && p.at(7).toInteger() > 0 && undated.contains(it.key() + QLatin1Char('\n') + unit.key()))
                        Database::query(QStringLiteral("UPDATE progress SET finished_at = ? WHERE series_id = ? AND unit_key = ?"),
                                        {p.at(7).toInteger(), it.key(), unit.key()});
                    continue;
                }
                if (!known && !(known = ensureSeries(it.key())))
                    break;
                const auto localAt = local.time;
                if (review && localAt > movedAway && rememberPosition(choices, it.key(), unit.key(), p, localAt))
                    changedChoices = true;
                Database::query(QStringLiteral(R"(
                    INSERT INTO progress(series_id, unit_key, unit_title, unit_number, unit_url, position, percent, completed, updated_at, finished_at)
                    VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                    ON CONFLICT(series_id, unit_key) DO UPDATE SET unit_title = excluded.unit_title,
                        finished_at = COALESCE(MIN(progress.finished_at, excluded.finished_at), progress.finished_at, excluded.finished_at),
                        unit_number = excluded.unit_number, unit_url = excluded.unit_url, position = excluded.position,
                        percent = excluded.percent, completed = MAX(progress.completed, excluded.completed),
                        updated_at = excluded.updated_at
                )"),
                                {it.key(), unit.key(), p.at(0).toString(), p.at(1).toString(), p.at(2).toString(),
                                 p.at(3).toString().isEmpty() ? QVariant() : QVariant(p.at(3).toString()),
                                 std::clamp(p.at(4).toDouble(), 0.0, 1.0), p.at(5).toInt() ? 1 : 0, at,
                                 p.at(7).toInteger() > 0 ? QVariant(p.at(7).toInteger()) : QVariant()});
                ++changes;
            }
        }

        // Bookmarks: taking one and taking it off, the latest wins.
        const auto bookmarks = s.value("bookmarks").toObject();
        const auto bookmarksRemoved = s.value("bookmarksRemoved").toObject();
        const auto addedAt = [](const QString &id, const QString &key) {
            const auto added = Database::scalar(QStringLiteral("SELECT created_at FROM bookmarks WHERE series_id = ? AND unit_key = ?"), {id, key});
            return added.isValid() ? added.toLongLong() : -1;
        };
        const auto takenAt = [](const QString &id, const QString &key) {
            const auto removed = Database::scalar(QStringLiteral("SELECT removed_at FROM bookmarks_removed WHERE series_id = ? AND unit_key = ?"), {id, key});
            return removed.isValid() ? removed.toLongLong() : -1;
        };
        for (auto it = bookmarks.begin(); it != bookmarks.end(); ++it) {
            const auto units = it.value().toObject();
            for (auto unit = units.begin(); unit != units.end(); ++unit) {
                const qint64 at = unit.value().toInteger();
                if (at <= addedAt(it.key(), unit.key()) || at < takenAt(it.key(), unit.key()) || !ensureSeries(it.key()))
                    continue;
                Database::query(QStringLiteral("INSERT OR REPLACE INTO bookmarks(series_id, unit_key, created_at) VALUES(?, ?, ?)"),
                                {it.key(), unit.key(), at});
                Database::query(QStringLiteral("DELETE FROM bookmarks_removed WHERE series_id = ? AND unit_key = ?"), {it.key(), unit.key()});
                ++changes;
            }
        }
        for (auto it = bookmarksRemoved.begin(); it != bookmarksRemoved.end(); ++it) {
            const auto units = it.value().toObject();
            for (auto unit = units.begin(); unit != units.end(); ++unit) {
                const qint64 at = unit.value().toInteger();
                if (at <= std::max(addedAt(it.key(), unit.key()), takenAt(it.key(), unit.key())))
                    continue;
                Database::query(QStringLiteral("DELETE FROM bookmarks WHERE series_id = ? AND unit_key = ?"), {it.key(), unit.key()});
                Database::query(QStringLiteral("INSERT OR REPLACE INTO bookmarks_removed(series_id, unit_key, removed_at) VALUES(?, ?, ?)"),
                                {it.key(), unit.key(), at});
                ++changes;
            }
        }

        // The user's own lists: the latest change wins, as a whole.
        const auto categories = s.value("categories").toArray();
        const auto listsAt = categories.size() >= 2 ? categories.at(1).toInteger() : 0;
        const auto ownLists = Database::pref(QStringLiteral("libraryCategories")).toMap();
        if (listsAt > Library::categoriesChangedAt() ||
            (listsAt > 0 && listsAt == Library::categoriesChangedAt() && categories.size() >= 3 &&
             weight({categories.at(0), categories.at(2)}) >
                 weight({QJsonArray::fromVariantList(ownLists.value("list").toList()), QJsonObject::fromVariantMap(ownLists.value("layout").toMap())}))) {
            // From an older version (no layout): this device's layout stays.
            Library::storeCategories(categories.at(0).toArray().toVariantList(), categories.at(1).toInteger(),
                                     categories.size() >= 3 ? categories.at(2).toObject().toVariantMap() : Library::storedListLayout());
            ++changes;
        }

        if (changedChoices) Database::setPref(kPositions, choices.mid(0, 20));
        // Series settings: the latest change wins, as a whole.
        const auto settings = s.value("seriesSettings").toObject();
        for (auto it = settings.begin(); it != settings.end(); ++it) {
            const auto entry = it.value().toArray();
            const qint64 at = entry.at(1).toInteger();
            const auto local = Database::one(QStringLiteral("SELECT value, changed_at FROM series_settings WHERE series_id = ?"), {it.key()});
            const qint64 localAt = local.isEmpty() ? -1 : local.value("changed_at").toLongLong();
            if (at < localAt || (at == localAt && weight({entry.at(0).toObject()}) <=
                                                       weight({QJsonDocument::fromJson(local.value("value").toByteArray()).object()})) ||
                !ensureSeries(it.key()))
                continue;
            Database::query(QStringLiteral("INSERT OR REPLACE INTO series_settings(series_id, value, changed_at) VALUES(?, ?, ?)"),
                            {it.key(), QString::fromUtf8(QJsonDocument(entry.at(0).toObject()).toJson(QJsonDocument::Compact)), at});
            ++changes;
        }
    });
    if (missingOnly) return changes;
    if (!own)
        Extensions::noteSetupElsewhere(device, s.value("device").toObject().value("name").toString(), s.value("extensions").toObject());
    Activity::mergeRows(device, s.value("activity").toArray(), own);
    Activity::mergeYear(device, s.value("year").toObject());
    Activity::mergeSeries(device, s.value("seriesTime").toObject());
    changes += Playlists::merge(s.value("playlists").toObject());
    // The look: the latest change wins, as a whole.
    if (s.value("look").isArray() && App::mergeLook(s.value("look").toArray()))
        ++changes;
    return changes + moved;
}

QVariantMap Sync::exchange(Store &store, const QString &seenKey) {
    store.ensure();
    auto seen = Database::pref(seenKey).toMap();
    auto devices = Database::pref(QStringLiteral("sync.devices")).toMap();
    const auto own = ownFile();
    // This device's own copy is read back once after its library was taken
    // off it (signed out): signing in again brings it back instead of
    // overwriting it with nothing.
    const bool restoreOwn = Database::pref(kRestoreOwnPref).toBool();
    int merged = 0;
    // Each peer commits independently. A later read or upload can fail after
    // a valid peer has already changed the library. Refresh those views too.
    bool finished = false;
    const auto refreshPartial = qScopeGuard([&] {
        if (!finished && merged > 0)
            QMetaObject::invokeMethod(Library::instance(), [] { Library::instance()->notifyChanged(); }, Qt::QueuedConnection);
    });
    bool foundOwn = false;
    bool incomplete = false;
    for (const auto &entry : store.list()) {
        const bool self = entry.name == own;
        foundOwn |= self;
        if ((self && !restoreOwn) || (!self && !entry.tag.isEmpty() && seen.value(entry.name).toString() == entry.tag))
            continue;
        const auto data = entry.inlineData.isEmpty() ? store.read(entry.name) : entry.inlineData;
        const auto snapshot = QJsonDocument::fromJson(data).object();
        const auto device = snapshot.value("device").toObject();
        if (snapshot.value("format") != QStringLiteral("scancore-sync") || device.value("id").toString().isEmpty() ||
            (self && device.value("id").toString() != Activity::deviceId())) {
            // A cloud folder can expose a partial write. Do not acknowledge it
            // or overwrite our only recovery copy while restoring this device.
            if (self)
                throw Error(QStringLiteral("This device’s sync copy is incomplete. Try again once it finishes downloading."));
            incomplete = true;
            continue;
        }
        merged += merge(snapshot, self);
        if (!entry.tag.isEmpty())
            seen.insert(entry.name, entry.tag);
        devices.insert(device.value("id").toString(), QVariantMap{{"name", device.value("name").toString()},
                                                                 {"platform", device.value("platform").toString()},
                                                                 {"updatedAt", snapshot.value("updatedAt").toInteger()}});
    }
    // This device's snapshot, unless nothing in it changed since the last
    // write (otherwise two devices would keep answering each other).
    auto mine = snapshot();
    auto content = mine;
    content.remove(QStringLiteral("updatedAt"));
    const auto hash = QString::fromLatin1(
        QCryptographicHash::hash(QJsonDocument(content).toJson(QJsonDocument::Compact), QCryptographicHash::Sha1).toHex());
    const auto hashKey = seenKey + QStringLiteral(".written");
    // The server returns only changes. Folder and WebDAV listings are complete,
    // so a missing file there must be recreated even if our data is unchanged.
    if (incomplete && store.incremental())
        throw Error(QStringLiteral("A device’s sync copy is incomplete. Try syncing again."));
    if ((!foundOwn && !store.incremental()) || Database::pref(hashKey).toString() != hash) {
        store.write(own, QJsonDocument(mine).toJson(QJsonDocument::Compact));
        Database::setPref(hashKey, hash);
    }
    Database::setPref(seenKey, seen);
    Database::setPref(QStringLiteral("sync.devices"), devices);
    if (restoreOwn)
        Database::setPref(kRestoreOwnPref, false);
    if (incomplete)
        throw Error(QStringLiteral("A device’s sync copy is incomplete. It will be retried on the next sync."));
    finished = true;
    return {{"merged", merged}, {"devices", devices.size()}};
}

std::unique_ptr<Sync::Store> Sync::serverStore(const QString &site) { return std::make_unique<ServerStore>(site); }

// ------------------------------------------------------------------ service

Sync::Sync(QObject *parent) : QObject(parent) {
    m_soon.setSingleShot(true);
    connect(&m_soon, &QTimer::timeout, this, [this] {
        // A change that can still be taken back waits.
        if (const int left = Library::undoLeft(); left > 0)
            return m_soon.start(left + 100);
        if (!kind().isEmpty() && !m_syncing)
            sync();
    });
    // Other devices' changes arrive without anything happening here.
    connect(&m_periodic, &QTimer::timeout, this, [this] {
        if (!kind().isEmpty() && !m_syncing)
            sync();
    });
    m_periodic.start(15 * 60 * 1000);
    if (auto *network = QNetworkInformation::instance())
        connect(network, &QNetworkInformation::reachabilityChanged, this, [this](auto reachability) {
            if (reachability != QNetworkInformation::Reachability::Online || kind() != "webdav" ||
                Database::pref("account.localOnly").toBool()) return;
            if (m_syncing) m_dirty = true;
            else m_soon.start(3000);
        });
    connect(Library::instance(), &Library::changed, this, &Sync::schedule);
    connect(Playlists::instance(), &Playlists::changed, this, &Sync::schedule);
    if (!kind().isEmpty())
        QTimer::singleShot(8000, this, [this] { sync(); });
}

Sync *Sync::instance() {
    static auto *sync = [] {
        auto *created = new Sync;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return sync;
}

QString Sync::kind() const { return Database::pref(QStringLiteral("sync.kind")).toString(); }
QString Sync::location() const { return Database::pref(QStringLiteral("sync.location")).toString(); }
QString Sync::user() const { return Database::pref(QStringLiteral("sync.user")).toString(); }
QString Sync::deviceName() const { return Activity::deviceName(); }

QString Sync::lastSync() const {
    const auto at = Database::pref(QStringLiteral("sync.lastSync")).toLongLong();
    return at > 0 ? QString::number(at) : QString();
}

QVariantList Sync::devices() const {
    QVariantList out{QVariantMap{{"id", Activity::deviceId()}, {"name", Activity::deviceName()}, {"platform", platformName()},
                                 {"updatedAt", lastSync()}, {"self", true}}};
    const auto seen = Database::pref(QStringLiteral("sync.devices")).toMap();
    for (auto it = seen.begin(); it != seen.end(); ++it) {
        if (it.key() == Activity::deviceId())
            continue;
        auto device = it.value().toMap();
        device.insert(QStringLiteral("id"), it.key());
        device.insert(QStringLiteral("self"), false);
        out.append(device);
    }
    return out;
}

std::unique_ptr<Sync::Store> Sync::currentStore() const {
    const auto k = kind();
    if (k == QLatin1String("folder"))
        return std::make_unique<FolderStore>(location());
    if (k == QLatin1String("webdav"))
        return std::make_unique<WebDavStore>(location(), user(), Database::pref(QStringLiteral("sync.password")).toString());
    return nullptr;
}

void Sync::schedule() {
    if (kind().isEmpty() || Live::applying())
        return;
    if (m_syncing) {
        m_dirty = true;
        return;
    }
    if (m_soon.isActive())
        return;
    constexpr qint64 kQuiet = 20000;
    constexpr qint64 kMinGap = 90000;
    const qint64 sinceLast = QDateTime::currentMSecsSinceEpoch() - m_lastEnded;
    m_soon.start(int(std::clamp(kMinGap - sinceLast, kQuiet, kMinGap)));
}

Task *Sync::useWebDav(const QString &url, const QString &user, const QString &password) {
    if (Database::pref(QStringLiteral("account.localOnly"), false).toBool())
        return Task::run([]() -> QVariant { throw Error(QObject::tr("Turn off local-only mode before starting sync.")); });
    const auto address = url.trimmed();
    auto *task = Task::run([address, user, password]() -> QVariant {
        const QUrl parsed(address);
        if (!parsed.isValid() || (parsed.scheme() != QLatin1String("https") && parsed.scheme() != QLatin1String("http")) ||
            parsed.host().isEmpty())
            throw Error(QObject::tr("Enter the WebDAV address, starting with https://."));
        WebDavStore store(address, user, password);
        store.ensure();
        store.list();
        return QVariantMap{{"ok", true}};
    });
    task->then(this, [this, address, user, password](const QVariant &) {
        if (Database::pref(QStringLiteral("account.localOnly"), false).toBool()) return;
        Database::setPref(QStringLiteral("sync.kind"), QStringLiteral("webdav"));
        Database::setPref(QStringLiteral("sync.location"), address);
        Database::setPref(QStringLiteral("sync.user"), user);
        Database::setPref(QStringLiteral("sync.password"), password);
        Database::setPref(QStringLiteral("sync.seen"), QVariantMap());
        Database::setPref(QStringLiteral("sync.seen.written"), QString());
        emit changed();
        sync();
    });
    return task;
}

Task *Sync::useFolder(const QUrl &folder) {
    if (Database::pref(QStringLiteral("account.localOnly"), false).toBool())
        return Task::run([]() -> QVariant { throw Error(QObject::tr("Turn off local-only mode before starting sync.")); });
    const auto path = folder.isLocalFile() ? folder.toLocalFile() : folder.toString();
    auto *task = Task::run([path]() -> QVariant {
        if (path.isEmpty() || !QFileInfo(path).isDir())
            throw Error(QObject::tr("Choose a folder."));
        FolderStore store(path);
        store.ensure();
        store.list();
        return QVariantMap{{"ok", true}};
    });
    task->then(this, [this, path](const QVariant &) {
        if (Database::pref(QStringLiteral("account.localOnly"), false).toBool()) return;
        Database::setPref(QStringLiteral("sync.kind"), QStringLiteral("folder"));
        Database::setPref(QStringLiteral("sync.location"), path);
        Database::setPref(QStringLiteral("sync.user"), QString());
        Database::setPref(QStringLiteral("sync.password"), QString());
        Database::setPref(QStringLiteral("sync.seen"), QVariantMap());
        Database::setPref(QStringLiteral("sync.seen.written"), QString());
        emit changed();
        sync();
    });
    return task;
}

void Sync::stop() {
    for (const auto *key : {"sync.kind", "sync.location", "sync.user", "sync.password", "sync.seen.written"})
        Database::setPref(QLatin1String(key), QString());
    Database::setPref(QStringLiteral("sync.seen"), QVariantMap());
    Database::setPref(QStringLiteral("sync.devices"), QVariantMap());
    Database::setPref(QStringLiteral("sync.lastSync"), 0);
    m_soon.stop();
    m_error.clear();
    emit changed();
}

Task *Sync::sync() {
    if (Database::pref(QStringLiteral("account.localOnly"), false).toBool())
        return Task::run([]() -> QVariant { throw Error(QObject::tr("Turn off local-only mode before starting sync.")); });
    if (m_syncing && m_task)
        return m_task;
    auto store = std::shared_ptr<Store>(currentStore());
    if (!store)
        return Task::resolved(QVariantMap{{"merged", 0}, {"devices", 0}});
    m_soon.stop();
    m_dirty = false;
    m_syncing = true;
    emit changed();
    Activity::instance()->flush();
    auto *task = Task::run([store]() -> QVariant { return exchange(*store, QStringLiteral("sync.seen")); });
    QQmlEngine::setObjectOwnership(task, QQmlEngine::CppOwnership);
    m_task = task;
    connect(task, &Task::changed, this, [this, task] {
        if (task->loading())
            return;
        m_error = task->ok() ? QString() : task->error();
        if (task->ok()) {
            Database::setPref(QStringLiteral("sync.lastSync"), Database::now());
            if (task->result().toMap().value(QStringLiteral("merged")).toInt() > 0) {
                // Merged changes are not a reason to sync again.
                const bool dirty = m_dirty;
                Library::instance()->notifyChanged();
                m_dirty = dirty;
            }
        }
        m_syncing = false;
        m_lastEnded = QDateTime::currentMSecsSinceEpoch();
        emit changed();
        task->deleteLater();
        if (m_dirty) {
            m_dirty = false;
            schedule();
        }
    });
    return task;
}

} // namespace sc
