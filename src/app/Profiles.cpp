#include "Profiles.h"

#include "Customize.h"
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

QString Profiles::add(const QString &name, const QString &color) {
    const auto id = profiles::add(name, color);
    emit changed();
    return id;
}

void Profiles::rename(const QString &id, const QString &name, const QString &color) {
    profiles::rename(id, name, color);
    emit changed();
}

bool Profiles::remove(const QString &id) {
    const bool removed = profiles::remove(id);
    if (removed)
        emit changed();
    return removed;
}

void Profiles::switchTo(const QString &id) {
    if (id == active())
        return;
    profiles::switchTo(id);
    // What is open is written before the next run opens the other profile.
    Database::exec(QStringLiteral("PRAGMA wal_checkpoint(PASSIVE)"));
    if (Customize::instance()->canRestart())
        Customize::instance()->restart();
    else
        QTimer::singleShot(300, [] { QCoreApplication::quit(); });
}

} // namespace sc
