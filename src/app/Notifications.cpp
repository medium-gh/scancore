#include "Notifications.h"

#include "App.h"
#include "Downloads.h"
#include "HomeWidget.h"
#include "Library.h"
#include "Platform.h"
#include "SiteNotifications.h"
#include "core/Database.h"

#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QUrl>
#include <QUuid>

namespace sc {

namespace {

constexpr int kKept = 300;
// The start of what a button on a computer's notification opens; the rest
// is a number only that button has, so no web page can press it.
const QString kPressed = QStringLiteral("scancore://notice/");

QVariantMap rowMap(const QVariantMap &row) {
    return {{"id", row.value("id")},
            {"kind", row.value("kind")},
            {"title", row.value("title")},
            {"body", row.value("body")},
            {"action", QJsonDocument::fromJson(row.value("action").toString().toUtf8()).toVariant()},
            {"createdAt", row.value("created_at").toLongLong() * 1000},
            {"read", !row.value("read_at").isNull()}};
}

// The same item as the system shows it: a tap opens what it is about, new
// chapters come with their cover and what can be done with them.
platform::Notice noticeOf(const Notifications::Item &item) {
    platform::Notice notice{item.title, item.body, item.key.isEmpty() ? item.kind : item.key};
    if (item.kind == QLatin1String("friends"))
        notice.link = QStringLiteral("scancore://friends");
    if (item.kind != QLatin1String("chapters"))
        return notice;
    const auto id = item.action.value(QStringLiteral("seriesId")).toString();
    notice.link = id.isEmpty() ? QStringLiteral("scancore://updates")
                               : QStringLiteral("scancore://series/") + QString::fromUtf8(QUrl::toPercentEncoding(id));
    // With the app lock on, what is read stays behind it.
    if (!Database::pref(QStringLiteral("lock.pin")).toString().isEmpty()) {
        notice.title = QStringLiteral("SCANCORE");
        notice.body = Notifications::tr("New in your library");
        notice.tag = QStringLiteral("chapters:locked");
        notice.link = QStringLiteral("scancore://updates");
        return notice;
    }
#if defined(Q_OS_ANDROID) || defined(Q_OS_WIN) || defined(Q_OS_LINUX)
    const auto row = id.isEmpty() ? QVariantMap() : Library::instance()->seriesRow(id);
    if (row.isEmpty())
        return notice;
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/notices");
    QDir().mkpath(dir);
    const auto name = QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Md5).toHex().left(16));
    const auto pictured = [&](const QString &file, const QSize &size, bool crop) {
        return HomeWidget::picture(row.value(QStringLiteral("cover")).toString(), row.value(QStringLiteral("source")).toString(),
                                   dir + QLatin1Char('/') + name + file, size, crop);
    };
#ifdef Q_OS_ANDROID
    notice.picture = pictured(QStringLiteral(".jpg"), {144, 204}, false);
#else
    // Computers show it as a square.
    notice.picture = pictured(QStringLiteral("-square.jpg"), {144, 144}, true);
#endif
    if (item.units.isEmpty())
        return notice;
    const auto act = [&](const char *what) {
        const auto asked = QJsonDocument(QJsonObject{{"do", QLatin1String(what)}, {"series", id}, {"units", QJsonArray::fromStringList(item.units)}, {"key", item.key}})
                               .toJson(QJsonDocument::Compact);
#ifdef Q_OS_ANDROID
        return QString::fromUtf8(asked);
#else
        const auto number = QUuid::createUuid().toString(QUuid::Id128);
        Database::cachePut(QStringLiteral("notice:") + number, asked, 7LL * 24 * 3600);
        return kPressed + number;
#endif
    };
    const bool anime = row.value(QStringLiteral("media")).toString() == QLatin1String("anime");
    notice.buttons.append({anime ? Notifications::tr("Mark watched") : Notifications::tr("Mark read"), act("read")});
    if (!anime)
        notice.buttons.append({Notifications::tr("Download"), act("download")});
#endif
    return notice;
}

} // namespace

Notifications::Notifications(QObject *parent) : QObject(parent) {
    runInBackground([this] {
        const int unread = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM notifications WHERE read_at IS NULL")).toInt();
        QMetaObject::invokeMethod(this, [this, unread] {
            m_unread = unread;
            bump();
        });
    });
}

Notifications *Notifications::instance() {
    static auto *notifications = [] {
        auto *created = new Notifications;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return notifications;
}

void Notifications::bump() {
    ++m_revision;
    emit changed();
}

void Notifications::refreshUnread() {
    runInBackground([this] {
        const int unread = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM notifications WHERE read_at IS NULL")).toInt();
        QMetaObject::invokeMethod(this, [this, unread] {
            m_unread = unread;
            bump();
        });
    });
}

Task *Notifications::list(int limit) {
    return Task::run([limit]() -> QVariant {
        QVariantList out;
        for (const auto &value : Database::query(
                 QStringLiteral("SELECT id, kind, title, body, action, created_at, read_at FROM notifications "
                                "ORDER BY created_at DESC, id DESC LIMIT ?"),
                 {limit}))
            out.append(rowMap(value.toMap()));
        return out;
    });
}

void Notifications::markRead(qint64 id) {
    runInBackground([this, id] {
        // One from the site: read there too.
        if (const auto key = Database::scalar(QStringLiteral("SELECT key FROM notifications WHERE id = ? AND read_at IS NULL"), {id}).toString();
            key.startsWith(QLatin1String("site:")))
            SiteNotifications::markRead({key.mid(5)});
        Database::exec(QStringLiteral("UPDATE notifications SET read_at = ? WHERE id = ? AND read_at IS NULL"), {Database::now(), id});
        refreshUnread();
    });
}

void Notifications::markAllRead() {
    m_unread = 0;
    bump();
    runInBackground([this] {
        if (Database::scalar(QStringLiteral("SELECT 1 FROM notifications WHERE read_at IS NULL AND key LIKE 'site:%'")).isValid())
            SiteNotifications::markRead({}, true);
        Database::exec(QStringLiteral("UPDATE notifications SET read_at = ? WHERE read_at IS NULL"), {Database::now()});
        refreshUnread();
    });
}

void Notifications::remove(qint64 id) {
    runInBackground([this, id] {
        Database::exec(QStringLiteral("DELETE FROM notifications WHERE id = ?"), {id});
        refreshUnread();
    });
}

void Notifications::clear() {
    m_unread = 0;
    bump();
    runInBackground([this] {
        Database::exec(QStringLiteral("DELETE FROM notifications"));
        refreshUnread();
    });
}

void Notifications::add(const QString &kind, const QString &title, const QString &body, bool system, const QVariantMap &action, const QStringList &units) {
    const auto series = action.value(QStringLiteral("seriesId")).toString();
    post({kind, series.isEmpty() ? QString() : kind + QLatin1Char(':') + series, title, body, action, system, false, units});
}

void Notifications::post(const Item &item) {
    runInBackground([item] {
        const auto action = QString::fromUtf8(QJsonDocument::fromVariant(item.action).toJson(QJsonDocument::Compact));
        Database::transaction([&] {
            if (!item.key.isEmpty())
                Database::exec(QStringLiteral("DELETE FROM notifications WHERE key = ?"), {item.key});
            Database::exec(QStringLiteral("INSERT INTO notifications(kind, key, title, body, action, created_at) VALUES(?, ?, ?, ?, ?, ?)"),
                           {item.kind, item.key.isEmpty() ? QVariant() : QVariant(item.key), item.title, item.body, action, Database::now()});
            Database::exec(QStringLiteral("DELETE FROM notifications WHERE id NOT IN "
                                          "(SELECT id FROM notifications ORDER BY created_at DESC, id DESC LIMIT ?)"),
                           {kKept});
        });
        QMetaObject::invokeMethod(instance(), [item] {
            instance()->refreshUnread();
            emit instance()->arrived(item.title, item.body);
        });
        if (!item.system)
            return;
        QMetaObject::invokeMethod(instance(), [item, notice = noticeOf(item)] {
            const bool onScreen = QGuiApplication::applicationState() == Qt::ApplicationActive;
            if ((item.urgent || !onScreen) && !platform::notify(notice))
                App::instance()->notify(notice.title, notice.body, notice.link);
        });
    });
}

// What a button asks ({do, series, units, key}): those chapters marked read
// or downloaded, and the notice in SCANCORE's own list read.
static void act(const QByteArray &json) {
    const auto asked = QJsonDocument::fromJson(json).object();
    const auto id = asked.value(QLatin1String("series")).toString();
    // Another profile's, or gone since.
    const auto series = id.isEmpty() ? QVariantMap() : Library::instance()->seriesRow(id);
    if (series.isEmpty())
        return;
    if (const auto key = asked.value(QLatin1String("key")).toString(); !key.isEmpty())
        Notifications::readUnder(key);
    QSet<QString> keys;
    for (const auto &key : asked.value(QLatin1String("units")).toArray())
        keys.insert(key.toString());
    QVariantList units;
    for (const auto &unit : Library::cachedUnits(id))
        if (keys.contains(unit.toMap().value(QStringLiteral("key")).toString()))
            units.append(unit);
    if (units.isEmpty())
        return;
    if (asked.value(QLatin1String("do")).toString() == QLatin1String("download"))
        Downloads::instance()->enqueue(series, units);
    else
        Library::instance()->markUnits(series, units, true);
}

void Notifications::readUnder(const QString &key) {
    runInBackground([key] {
        Database::exec(QStringLiteral("UPDATE notifications SET read_at = ? WHERE key = ? AND read_at IS NULL"), {Database::now(), key});
        instance()->refreshUnread();
    });
}

bool Notifications::pressed(const QString &link) {
    if (!link.startsWith(kPressed, Qt::CaseInsensitive))
        return false;
    const auto key = QStringLiteral("notice:") + link.mid(kPressed.size()).remove(QLatin1Char('/')).toLower();
    try {
        // Once: the notification goes with it.
        if (const auto asked = Database::cacheGet(key)) {
            Database::cacheRemove(key);
            act(*asked);
        }
    } catch (const Error &e) {
        qWarning().noquote() << "Notifications:" << e.message();
    }
    return true;
}

void Notifications::carryOut() {
#ifdef Q_OS_ANDROID
    const auto path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/notice-actions");
    // Taken first: one tapped meanwhile starts a new file.
    const auto taken = path + QStringLiteral(".now");
    if (!QFile::exists(taken) && !QFile::rename(path, taken))
        return;
    QFile file(taken);
    if (!file.open(QIODevice::ReadOnly))
        return;
    const auto lines = file.readAll().split('\n');
    file.close();
    try {
        for (const auto &line : lines)
            act(line);
    } catch (const Error &e) {
        qWarning().noquote() << "Notifications:" << e.message();
    }
    QFile::remove(taken);
#endif
}

void Notifications::withdraw(const QString &key) {
    runInBackground([key] {
        Database::exec(QStringLiteral("DELETE FROM notifications WHERE key = ?"), {key});
        instance()->refreshUnread();
    });
}

void Notifications::askPermission() { platform::askNotificationPermission(); }

bool Notifications::systemAllowed() const { return platform::notificationsAllowed(); }

} // namespace sc
