#pragma once

#include <QObject>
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
    // [{id, name, color, active}], the first profile first.
    Q_PROPERTY(QVariantList list READ list NOTIFY changed)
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

    Q_INVOKABLE QString add(const QString &name, const QString &color);
    Q_INVOKABLE void rename(const QString &id, const QString &name, const QString &color);
    Q_INVOKABLE bool remove(const QString &id);
    // Starts SCANCORE again on that profile (on phones it closes, and opens
    // on it next time).
    Q_INVOKABLE void switchTo(const QString &id);

signals:
    void changed();

private:
    Profiles() = default;
};

} // namespace sc
