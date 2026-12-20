#include "Profiles.h"

#include "Customize.h"
#include "Platform.h"
#include "core/Database.h"
#include "core/Profiles.h"

#include <QCoreApplication>
#include <QJSEngine>
#include <QTimer>

namespace sc {

Profiles *Profiles::instance() {
    static auto *created = [] {
        auto *p = new Profiles;
        QJSEngine::setObjectOwnership(p, QJSEngine::CppOwnership);
        return p;
    }();
    return created;
}

QVariantList Profiles::list() const { return profiles::list(); }
QString Profiles::active() const { return profiles::active(); }
bool Profiles::askOnStart() const { return profiles::askOnStart(); }
bool Profiles::askNow() const { return profiles::askNow(); }

void Profiles::setAskOnStart(bool on) {
    if (on == askOnStart())
        return;
    profiles::setAskOnStart(on);
    emit changed();
}

int Profiles::maturity() const {
    // Fixed at start: a change to the active profile counts from the next.
    static const int atStart = profiles::maturity();
    return atStart;
}

bool Profiles::canManage() const {
    if (!restricted() || m_manageUnlocked)
        return true;
    for (const auto &value : profiles::list()) {
        const auto p = value.toMap();
        if (p.value("maturity").toInt() == profiles::All && p.value("locked").toBool())
            return false;
    }
    return true;
}

bool Profiles::needsPin(const QString &id) const {
    return profiles::locked(id) && !m_unlocked.contains(id);
}

bool Profiles::mayChange(const QString &id) const {
    return canManage() && (id == active() || !needsPin(id));
}

QString Profiles::add(const QString &name, const QString &color) {
    if (!canManage())
        return {};
    const auto id = profiles::add(name, color);
    emit changed();
    return id;
}

void Profiles::rename(const QString &id, const QString &name, const QString &color) {
    if (!mayChange(id))
        return;
    profiles::rename(id, name, color);
    emit changed();
}

void Profiles::setLook(const QString &id, const QString &avatar) {
    if (!mayChange(id))
        return;
    profiles::setLook(id, avatar);
    emit changed();
}

bool Profiles::setMaturity(const QString &id, int maturity) {
    if (!mayChange(id))
        return false;
    profiles::setMaturity(id, maturity);
    emit changed();
    return true;
}

bool Profiles::setPin(const QString &id, const QString &pin) {
    if (!mayChange(id) || !profiles::setPin(id, pin))
        return false;
    if (!pin.isEmpty())
        m_unlocked.insert(id);
    emit changed();
    return true;
}

bool Profiles::remove(const QString &id) {
    if (!mayChange(id))
        return false;
    const bool removed = profiles::remove(id);
    if (removed)
        emit changed();
    return removed;
}

bool Profiles::unlock(const QString &id, const QString &pin) {
    if (!profiles::checkPin(id, pin))
        return false;
    m_unlocked.insert(id);
    emit changed();
    return true;
}

bool Profiles::unlockManage(const QString &pin) {
    for (const auto &value : profiles::list()) {
        const auto p = value.toMap();
        const auto id = p.value("id").toString();
        if (p.value("maturity").toInt() == profiles::All && p.value("locked").toBool() && profiles::checkPin(id, pin)) {
            m_manageUnlocked = true;
            emit changed();
            return true;
        }
    }
    return false;
}

bool Profiles::switchTo(const QString &id) {
    if (needsPin(id))
        return false;
    if (id == active())
        return true;
    profiles::switchTo(id);
    // What is open is written before the next run opens the other profile.
    Database::exec(QStringLiteral("PRAGMA wal_checkpoint(PASSIVE)"));
    if (Customize::instance()->canRestart())
        Customize::instance()->restart();
    else if (!platform::relaunch())
        QTimer::singleShot(300, [] { QCoreApplication::quit(); });
    return true;
}

} // namespace sc
