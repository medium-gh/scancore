#include "extensions/Health.h"

#include "core/Database.h"

#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>

#include <algorithm>
#include <atomic>

namespace sc::ext::health {

namespace {

const QString kPref = QStringLiteral("sources.health");
// Sources nobody asked for this long are left out.
constexpr qint64 kForgetAfter = 90 * 86400;

struct Entry {
    Health health;
    // The last request, to count a run of the same as one (not kept).
    QString lastStep;
    qint64 lastAt = 0;
};

QMutex g_lock;
QHash<QString, Entry> g_entries;
// The database they were read from: each profile has its own.
QString g_from;
qint64 g_writtenAt = 0;
bool g_unwritten = false;
std::atomic_bool g_offline = false;
std::function<void()> g_told;

// All below with the lock held.
void read() {
    if (g_from == Database::path())
        return;
    g_entries.clear();
    g_from = Database::path();
    g_unwritten = false;
    const auto kept = QJsonDocument::fromJson(Database::pref(kPref).toByteArray()).object();
    for (auto it = kept.begin(); it != kept.end(); ++it) {
        const auto o = it.value().toObject();
        Entry e;
        e.health = {it.key(), o.value(QLatin1String("recent")).toString().right(Kept), o.value(QLatin1String("ok")).toInteger(),
                    o.value(QLatin1String("failed")).toInteger(), o.value(QLatin1String("error")).toString(), o.value(QLatin1String("step")).toString(),
                    o.value(QLatin1String("ms")).toInt(), o.value(QLatin1String("broken")).toString().split(QLatin1Char(' '), Qt::SkipEmptyParts)};
        g_entries.insert(it.key(), e);
    }
}

void write() {
    QJsonObject out;
    const auto old = Database::now() - kForgetAfter;
    for (const auto &e : std::as_const(g_entries)) {
        const auto &h = e.health;
        if (std::max(h.okAt, h.errorAt) < old)
            continue;
        QJsonObject o{{"recent", h.recent}};
        if (h.okAt)
            o.insert(QStringLiteral("ok"), h.okAt);
        if (h.errorAt) {
            o.insert(QStringLiteral("failed"), h.errorAt);
            o.insert(QStringLiteral("error"), h.error);
            o.insert(QStringLiteral("step"), h.step);
        }
        if (h.ms)
            o.insert(QStringLiteral("ms"), h.ms);
        if (!h.broken.isEmpty())
            o.insert(QStringLiteral("broken"), h.broken.join(QLatin1Char(' ')));
        out.insert(h.key, o);
    }
    Database::setPref(kPref, QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact)));
    g_writtenAt = Database::now();
    g_unwritten = false;
}

} // namespace

State Health::state() const {
    const auto failed = recent.size() - worked();
    if (recent.endsWith(QLatin1String("--")) || recent == QLatin1String("-"))
        return State::Failing;
    return failed * 5 >= recent.size() && failed > 0 ? State::Unsteady : State::Good;
}

bool Health::weak() const {
    return state() == State::Failing || (!broken.isEmpty() && Database::now() - errorAt < 3 * 86400);
}

QString stepOf(const QString &method) {
    static const QHash<QString, QString> steps = [] {
        QHash<QString, QString> out;
        const auto put = [&](const char *step, std::initializer_list<const char *> methods) {
            for (const auto *m : methods)
                out.insert(QString::fromLatin1(m), QString::fromLatin1(step));
        };
        put("popular", {"popular", "latest", "popularNovels", "popularSongs", "musicHome"});
        put("search", {"search", "searchNovels", "searchSongs"});
        put("details", {"details", "seasons", "parseNovel", "parsePage", "musicOpen"});
        put("chapters", {"chapters"});
        put("episodes", {"episodes"});
        put("pages", {"pages"});
        put("text", {"parseChapter"});
        put("videos", {"hosters", "hosterVideos", "resolveVideo", "played"});
        put("song", {"streamOf"});
        return out;
    }();
    return steps.value(method);
}

void setOffline(bool offline) { g_offline = offline; }
bool offline() { return g_offline; }

void record(const QString &key, const QString &error, const QString &method, qint64 ms) {
    const auto step = stepOf(method);
    if (step.isEmpty() || g_offline)
        return;
    std::function<void()> told;
    {
        QMutexLocker lock(&g_lock);
        read();
        auto &e = g_entries[key];
        auto &h = e.health;
        h.key = key;
        const auto now = Database::now();
        const auto outcome = QLatin1Char(error.isEmpty() ? '+' : '-');
        const bool turned = h.recent.isEmpty() || h.recent.back() != outcome;
        if (turned || e.lastStep != step || now - e.lastAt >= 60)
            h.recent = (h.recent + outcome).right(Kept);
        e.lastStep = step;
        e.lastAt = now;
        if (error.isEmpty()) {
            h.okAt = now;
            h.broken.removeAll(step);
            if (ms > 0)
                h.ms = int(h.ms ? (qint64(h.ms) * 3 + ms) / 4 : ms);
        } else {
            static const QStringList content{QStringLiteral("chapters"), QStringLiteral("episodes"), QStringLiteral("pages"),
                                             QStringLiteral("text"), QStringLiteral("videos")};
            if (content.contains(step) && !h.broken.contains(step))
                h.broken.append(step);
            h.errorAt = now;
            h.error = error.left(400);
            h.step = step;
        }
        if (turned || now - g_writtenAt >= 60)
            write();
        else
            g_unwritten = true;
        told = g_told;
    }
    if (told)
        told();
}

void onChange(std::function<void()> told) {
    QMutexLocker lock(&g_lock);
    g_told = std::move(told);
}

QList<Health> all() {
    QList<Health> out;
    {
        QMutexLocker lock(&g_lock);
        read();
        for (const auto &e : std::as_const(g_entries))
            out.append(e.health);
    }
    std::sort(out.begin(), out.end(), [](const Health &a, const Health &b) {
        const auto sa = int(a.state()), sb = int(b.state());
        return sa != sb ? sa > sb : std::max(a.okAt, a.errorAt) > std::max(b.okAt, b.errorAt);
    });
    return out;
}

QStringList weak() {
    QMutexLocker lock(&g_lock);
    read();
    QStringList out;
    for (const auto &e : std::as_const(g_entries))
        if (e.health.weak())
            out.append(e.health.key);
    return out;
}

void flush() {
    QMutexLocker lock(&g_lock);
    if (g_unwritten && g_from == Database::path())
        write();
}

void forget(const QString &key) {
    QMutexLocker lock(&g_lock);
    read();
    if (g_entries.remove(key))
        write();
}

} // namespace sc::ext::health
