#pragma once

#include <QString>
#include <QVariant>
#include <QVariantList>
#include <QVariantMap>

#include <functional>
#include <optional>

namespace sc {

// Local SQLite store: library, progress, history, preferences, downloads and
// a key/value cache for metadata. A few connections are kept open and lent
// to whichever thread asks; WAL lets readers and the single writer work at
// the same time.
class Database {
public:
    static void open(const QString &path);
    static QString path();
    // Every connection to it that is not in use, so its file can be moved; the
    // next one needed opens it again.
    static void close();
    // Before the process ends: nothing more is opened. False when the system
    // still holds up an opening after this long.
    static bool finish(int msecs);
    // Gives back the memory the idle connections keep pages in.
    static void trim();

    // Statements that only make sense on one connection (an attached file, how
    // many rows the last one changed): this thread keeps the same one, and is
    // the only writer, for as long as this lives.
    class Session {
    public:
        Session();
        ~Session();
        Q_DISABLE_COPY_MOVE(Session)
    };

    // Tests: runs on the thread that opens a further connection, before it does.
    static void beforeOpening(std::function<void()> wait);

    // Runs one statement. SELECTs return rows as maps keyed by column name.
    static QVariantList query(const QString &sql, const QVariantList &binds = {});
    static QVariantMap one(const QString &sql, const QVariantList &binds = {});
    static QVariant scalar(const QString &sql, const QVariantList &binds = {});
    static void exec(const QString &sql, const QVariantList &binds = {});
    static void transaction(const std::function<void()> &work);

    // Cached JSON/text values with an expiry, used for metadata that is slow
    // to fetch (AniList pages, chapter lists, manifests).
    static std::optional<QByteArray> cacheGet(const QString &key, bool allowStale = false);
    static void cachePut(const QString &key, const QByteArray &value, qint64 ttlSeconds);
    static void cacheRemove(const QString &key);
    static void cachePrune();

    static QVariant pref(const QString &key, const QVariant &fallback = {});
    // Every one whose name starts with `prefix`, by the rest of its name.
    static QVariantMap prefs(const QString &prefix);
    static void setPref(const QString &key, const QVariant &value);

    static qint64 now();
};

} // namespace sc
