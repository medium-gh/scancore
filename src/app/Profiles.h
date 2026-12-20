#pragma once

#include <QObject>
#include <QSet>
#include <QVariantList>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

namespace sc {

// The profiles on this device for the interface (core/Profiles.h).
class Profiles : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{id, name, color, avatar, maturity, locked, active}], the first
    // profile first.
    Q_PROPERTY(QVariantList list READ list NOTIFY changed)
    // The active profile's maturity (core::profiles::Maturity), fixed for
    // the run, and whether it keeps anything out.
    Q_PROPERTY(int maturity READ maturity CONSTANT)
    Q_PROPERTY(bool restricted READ restricted CONSTANT)
    // Whether profiles can be changed from here: any profile that sees all
    // titles can; a restricted one only after a PIN of one that does
    // (unlockManage), unless none of those has a PIN.
    Q_PROPERTY(bool canManage READ canManage NOTIFY changed)
    Q_PROPERTY(QString active READ active CONSTANT)
    Q_PROPERTY(bool askOnStart READ askOnStart WRITE setAskOnStart NOTIFY changed)
    // Show "Who is reading?" now (at start).
    Q_PROPERTY(bool askNow READ askNow CONSTANT)

public:
    static Profiles *instance();
    static Profiles *create(QQmlEngine *, QJSEngine *) { return instance(); }

    QVariantList list() const;
    QString active() const;
    bool askOnStart() const;
    bool askNow() const;
    void setAskOnStart(bool on);
    int maturity() const;
    bool restricted() const { return maturity() > 0; }
    bool canManage() const;

    Q_INVOKABLE QString add(const QString &name, const QString &color);
    Q_INVOKABLE void rename(const QString &id, const QString &name, const QString &color);
    Q_INVOKABLE void setLook(const QString &id, const QString &avatar);
    Q_INVOKABLE bool setMaturity(const QString &id, int maturity);
    // A four-digit PIN, or empty for none.
    Q_INVOKABLE bool setPin(const QString &id, const QString &pin);
    Q_INVOKABLE bool remove(const QString &id);
    // Whether a profile needs its PIN before it opens or changes here.
    Q_INVOKABLE bool needsPin(const QString &id) const;
    // Opens a locked profile for this run when the PIN is right.
    Q_INVOKABLE bool unlock(const QString &id, const QString &pin);
    // A restricted profile managing profiles: a PIN of one that sees all.
    Q_INVOKABLE bool unlockManage(const QString &pin);
    // Starts SCANCORE again on that profile (on phones it closes, and opens
    // on it next time). Refused while it needs its PIN.
    Q_INVOKABLE bool switchTo(const QString &id);

signals:
    void changed();

private:
    Profiles() = default;
    // Changes to a profile: allowed to manage, and unlocked if locked.
    bool mayChange(const QString &id) const;

    QSet<QString> m_unlocked;
    bool m_manageUnlocked = false;
};

} // namespace sc
