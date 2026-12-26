#include "core/Profiles.h"

#include "core/Database.h"

#include <algorithm>

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QRandomGenerator>
#include <QSaveFile>

namespace sc::profiles {
namespace {

constexpr auto kDefault = "default";
QMutex g_lock;
QString g_dataDir;
QJsonObject g_state;
// The profile this run uses: fixed at start, whatever profiles.json says
// later (a switch is for the next start).
QString g_active = QString::fromLatin1(kDefault);
// Started by a switch: the profile was just picked, so not asked again.
bool g_switched = false;

QString file() { return g_dataDir + QStringLiteral("/profiles.json"); }

void save() {
    QSaveFile out(file());
    if (out.open(QIODevice::WriteOnly)) {
        out.write(QJsonDocument(g_state).toJson(QJsonDocument::Indented));
        out.commit();
    }
}

QJsonArray profilesArray() {
    auto list = g_state.value(QStringLiteral("profiles")).toArray();
    // The first profile is always there.
    bool hasDefault = false;
    for (const auto &value : list)
        hasDefault = hasDefault || value.toObject().value(QStringLiteral("id")).toString() == QLatin1String(kDefault);
    if (!hasDefault)
        list.prepend(QJsonObject{{"id", kDefault}, {"name", QString()}, {"color", QString()}});
    return list;
}

// The profile's entry, or an empty object.
QJsonObject find(const QString &id) {
    for (const auto &value : profilesArray())
        if (value.toObject().value(QStringLiteral("id")).toString() == id)
            return value.toObject();
    return {};
}

// Changes one profile's entry and saves.
template <typename F> void edit(const QString &id, F change) {
    auto list = profilesArray();
    for (int i = 0; i < list.size(); ++i) {
        auto p = list[i].toObject();
        if (p.value(QStringLiteral("id")).toString() != id)
            continue;
        change(p);
        list[i] = p;
    }
    g_state.insert(QStringLiteral("profiles"), list);
    save();
}

QString pinHash(const QString &salt, const QString &pin) {
    return QString::fromLatin1(QCryptographicHash::hash((salt + QLatin1Char(':') + pin).toUtf8(), QCryptographicHash::Sha256).toHex());
}

bool exists(const QString &id) {
    for (const auto &value : profilesArray())
        if (value.toObject().value(QStringLiteral("id")).toString() == id)
            return true;
    return false;
}

} // namespace

void load(const QString &dataDir) {
    QMutexLocker locker(&g_lock);
    g_dataDir = dataDir;
    QFile in(file());
    if (in.open(QIODevice::ReadOnly))
        g_state = QJsonDocument::fromJson(in.readAll()).object();
    const auto active = g_state.value(QStringLiteral("active")).toString();
    g_active = !active.isEmpty() && exists(active) ? active : QString::fromLatin1(kDefault);
    g_switched = g_state.take(QStringLiteral("switched")).toBool();
    if (g_switched)
        save();
    // Until 4.2.0 they lay beside each profile's library.
    const QDir others(dataDir + QStringLiteral("/profiles"));
    for (const auto &id : others.entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        const auto old = others.filePath(id + QStringLiteral("/cookies.txt"));
        if (!QFile::exists(old))
            continue;
        QDir().mkpath(dataDir + QStringLiteral("/cookies"));
        if (!QFile::rename(old, dataDir + QStringLiteral("/cookies/") + id + QStringLiteral(".txt")))
            QFile::remove(old);
    }
}

QString active() {
    QMutexLocker locker(&g_lock);
    return g_active;
}

QString ownDir(const QString &id) {
    QMutexLocker locker(&g_lock);
    const auto which = id.isEmpty() ? g_active : id;
    if (which == QLatin1String(kDefault))
        return g_dataDir;
    const auto dir = g_dataDir + QStringLiteral("/profiles/") + which;
    QDir().mkpath(dir);
    return dir;
}

QString databasePath(const QString &id) { return ownDir(id) + QStringLiteral("/scancore.db"); }

// The other profiles' cookies lie together in a folder of their own: Android's
// backup leaves it out, and its rules can only name whole folders.
QString cookiesPath(const QString &id) {
    QMutexLocker locker(&g_lock);
    const auto which = id.isEmpty() ? g_active : id;
    if (which == QLatin1String(kDefault))
        return g_dataDir + QStringLiteral("/cookies.txt");
    QDir().mkpath(g_dataDir + QStringLiteral("/cookies"));
    return g_dataDir + QStringLiteral("/cookies/") + which + QStringLiteral(".txt");
}

QVariantList list() {
    QMutexLocker locker(&g_lock);
    QVariantList out;
    for (const auto &value : profilesArray()) {
        auto p = value.toObject().toVariantMap();
        p.insert(QStringLiteral("locked"), !p.take(QStringLiteral("pinHash")).toString().isEmpty());
        p.remove(QStringLiteral("pinSalt"));
        p.insert(QStringLiteral("maturity"), std::clamp(p.value(QStringLiteral("maturity")).toInt(), 0, 2));
        p.insert(QStringLiteral("avatar"), p.value(QStringLiteral("avatar")).toString());
        p.insert(QStringLiteral("active"), p.value(QStringLiteral("id")).toString() == g_active);
        out.append(p);
    }
    return out;
}

QString add(const QString &name, const QString &color) {
    QMutexLocker locker(&g_lock);
    const auto id = QStringLiteral("p%1%2").arg(QDateTime::currentSecsSinceEpoch(), 0, 36).arg(QRandomGenerator::global()->bounded(1296), 2, 36, QLatin1Char('0'));
    auto list = profilesArray();
    list.append(QJsonObject{{"id", id}, {"name", name.trimmed()}, {"color", color}});
    g_state.insert(QStringLiteral("profiles"), list);
    save();
    return id;
}

void rename(const QString &id, const QString &name, const QString &color) {
    QMutexLocker locker(&g_lock);
    edit(id, [&](QJsonObject &p) {
        p.insert(QStringLiteral("name"), name.trimmed());
        if (!color.isEmpty())
            p.insert(QStringLiteral("color"), color);
    });
}

void setLook(const QString &id, const QString &avatar) {
    QMutexLocker locker(&g_lock);
    edit(id, [&](QJsonObject &p) { p.insert(QStringLiteral("avatar"), avatar.left(24)); });
}

void setMaturity(const QString &id, int maturity) {
    QMutexLocker locker(&g_lock);
    edit(id, [&](QJsonObject &p) { p.insert(QStringLiteral("maturity"), std::clamp(maturity, 0, 2)); });
}

int maturity(const QString &id) {
    QMutexLocker locker(&g_lock);
    return std::clamp(find(id.isEmpty() ? g_active : id).value(QStringLiteral("maturity")).toInt(), 0, 2);
}

bool allowsSeries(const QVariantMap &series, int level, bool incoming) {
    if (level == All) return true;
    auto extra = series.value("extra").toMap();
    if (extra.isEmpty() && series.value("extra").typeId() == QMetaType::QString)
        extra = QJsonDocument::fromJson(series.value("extra").toByteArray()).object().toVariantMap();
    bool classified = false;
    for (const auto *key : {"isAdult", "adult", "nsfw"}) {
        for (const auto &flag : {series.value(key), extra.value(key)}) {
            if (flag.toBool()) return false;
            if (flag.typeId() == QMetaType::Bool) classified = true;
        }
    }
    if (incoming && !classified) return false;
    const auto raw = series.value("genres");
    const auto genres = raw.typeId() == QMetaType::QString ? raw.toString().split(',') : raw.toStringList();
    for (auto name : genres) {
        name = name.trimmed().toLower();
        if (name == "hentai" || name == "adult" || name == "18+" || name == "smut" || name == "erotica") return false;
        if (level == Kids && (name == "ecchi" || name == "horror" || name == "psychological" || name == "thriller")) return false;
    }
    return true;
}

bool setPin(const QString &id, const QString &pin) {
    if (!pin.isEmpty() && (pin.size() != 4 || !std::all_of(pin.begin(), pin.end(), [](QChar c) { return c.isDigit(); })))
        return false;
    QMutexLocker locker(&g_lock);
    if (!exists(id))
        return false;
    edit(id, [&](QJsonObject &p) {
        if (pin.isEmpty()) {
            p.remove(QStringLiteral("pinSalt"));
            p.remove(QStringLiteral("pinHash"));
            return;
        }
        const auto salt = QString::number(QRandomGenerator::system()->generate64(), 36);
        p.insert(QStringLiteral("pinSalt"), salt);
        p.insert(QStringLiteral("pinHash"), pinHash(salt, pin));
    });
    return true;
}

bool locked(const QString &id) {
    QMutexLocker locker(&g_lock);
    return !find(id).value(QStringLiteral("pinHash")).toString().isEmpty();
}

bool checkPin(const QString &id, const QString &pin) {
    QMutexLocker locker(&g_lock);
    const auto p = find(id);
    const auto hash = p.value(QStringLiteral("pinHash")).toString();
    return hash.isEmpty() || hash == pinHash(p.value(QStringLiteral("pinSalt")).toString(), pin);
}

bool remove(const QString &id) {
    QMutexLocker locker(&g_lock);
    if (id == g_active || id == QLatin1String(kDefault) || id.isEmpty() || id.contains(QLatin1Char('/')) || id.contains(QLatin1Char('.')))
        return false;
    QJsonArray kept;
    for (const auto &value : profilesArray())
        if (value.toObject().value(QStringLiteral("id")).toString() != id)
            kept.append(value);
    g_state.insert(QStringLiteral("profiles"), kept);
    if (g_state.value(QStringLiteral("active")).toString() == id)
        g_state.insert(QStringLiteral("active"), g_active);
    save();
    QDir(g_dataDir + QStringLiteral("/profiles/") + id).removeRecursively();
    QFile::remove(g_dataDir + QStringLiteral("/cookies/") + id + QStringLiteral(".txt"));
    return true;
}

void switchTo(const QString &id) {
    QMutexLocker locker(&g_lock);
    if (!exists(id))
        return;
    g_state.insert(QStringLiteral("active"), id);
    if (id != g_active)
        g_state.insert(QStringLiteral("extensionsFrom"), Database::path());
    g_state.insert(QStringLiteral("switched"), true);
    save();
}

// Unset, a TV asks (as streaming apps do there), anything else does not.
bool g_askDefault = false;

void setAskByDefault(bool on) {
    QMutexLocker locker(&g_lock);
    g_askDefault = on;
}

static bool asking() {
    const auto ask = g_state.value(QStringLiteral("ask"));
    return ask.isBool() ? ask.toBool() : g_askDefault;
}

bool askOnStart() {
    QMutexLocker locker(&g_lock);
    return asking();
}

bool askNow() {
    QMutexLocker locker(&g_lock);
    // A locked profile is asked for at every start, not just when asking.
    const bool activeLocked = !find(g_active).value(QStringLiteral("pinHash")).toString().isEmpty();
    return !g_switched && (activeLocked || (asking() && profilesArray().size() > 1));
}

void setAskOnStart(bool on) {
    QMutexLocker locker(&g_lock);
    g_state.insert(QStringLiteral("ask"), on);
    save();
}

void carryExtensions() {
    QString from;
    {
        QMutexLocker locker(&g_lock);
        from = g_state.value(QStringLiteral("extensionsFrom")).toString();
        if (from.isEmpty())
            return;
        g_state.remove(QStringLiteral("extensionsFrom"));
        save();
    }
    if (from == Database::path() || !QFile::exists(from))
        return;
    // Both databases come from this version (the other was open until the
    // restart), so their tables have the same columns.
    static const QStringList tables{"ext_repos", "ext_installed", "ext_trust", "ext_sources", "ext_prefs"};
    try {
        const Database::Session session;
        Database::exec(QStringLiteral("ATTACH DATABASE ? AS previous"), {from});
        try {
            Database::transaction([&] {
                for (const auto &table : tables) {
                    Database::query(QStringLiteral("DELETE FROM main.%1").arg(table));
                    Database::query(QStringLiteral("INSERT INTO main.%1 SELECT * FROM previous.%1").arg(table));
                }
            });
        } catch (...) {
            Database::exec(QStringLiteral("DETACH DATABASE previous"));
            throw;
        }
        Database::exec(QStringLiteral("DETACH DATABASE previous"));
    } catch (const std::exception &) {
        qWarning("Extensions not carried over from %s", qPrintable(from));
    }
}

void keepExtensions(const QString &previous) {
    if (previous == Database::path() || !QFile::exists(previous))
        return;
    try {
        const Database::Session session;
        Database::exec(QStringLiteral("ATTACH DATABASE ? AS previous"), {previous});
        try {
            // Their files are here, so they go before the backup's; how a
            // source is set up comes from the backup where it says.
            Database::transaction([] {
                for (const auto &table : {"ext_repos", "ext_installed", "ext_trust"})
                    Database::query(QStringLiteral("INSERT OR REPLACE INTO main.%1 SELECT * FROM previous.%1").arg(QLatin1String(table)));
                for (const auto &table : {"ext_sources", "ext_prefs"})
                    Database::query(QStringLiteral("INSERT OR IGNORE INTO main.%1 SELECT * FROM previous.%1").arg(QLatin1String(table)));
            });
        } catch (...) {
            Database::exec(QStringLiteral("DETACH DATABASE previous"));
            throw;
        }
        Database::exec(QStringLiteral("DETACH DATABASE previous"));
    } catch (const std::exception &) {
        qWarning("Extensions not kept from %s", qPrintable(previous));
    }
}

} // namespace sc::profiles
