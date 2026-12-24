#pragma once

#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>
#include <QVariantList>

namespace sc {

// Songs played here, told to ListenBrainz and Last.fm: the one playing now,
// and one heard for half its length or four minutes. What can't be told
// (no connection) waits and goes along the next time.
class Scrobbler : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // [{key, label, name}]: `name` is the account, empty while signed out.
    // (Last.fm is only there in builds with its key.)
    Q_PROPERTY(QVariantList services READ services NOTIFY changed)
    Q_PROPERTY(bool active READ active NOTIFY changed)

public:
    static Scrobbler *instance();
    static Scrobbler *create(QQmlEngine *, QJSEngine *) { return instance(); }

    QVariantList services() const;
    bool active() const;
    // Where ListenBrainz shows an account's token, and signing in with it.
    Q_INVOKABLE QString tokenPage() const { return QStringLiteral("https://listenbrainz.org/settings/"); }
    Q_INVOKABLE sc::Task *useToken(const QString &token);
    // Last.fm: a page to allow SCANCORE on ({url, token}), then whose it is.
    // It is asked for until it is allowed or the task is cancelled.
    Q_INVOKABLE sc::Task *askLastFm();
    Q_INVOKABLE sc::Task *joinLastFm(const QString &token);
    Q_INVOKABLE void leave(const QString &key);

    Q_INVOKABLE void playing(const QVariantMap &song, double length);
    // `at`: when it began (milliseconds).
    Q_INVOKABLE void heard(const QVariantMap &song, double length, double at);

signals:
    void changed();

private:
    explicit Scrobbler(QObject *parent = nullptr);
    void pay();
    bool m_paying = false;
};

} // namespace sc
