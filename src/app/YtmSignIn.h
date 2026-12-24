#pragma once

#include <QNetworkCookie>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QTimer>

#include "YtMusic.h"

#include <optional>

namespace sc {

// Signing in to YouTube Music (YtmSignInPage.qml): Google's own page in a web
// view with cookies of its own, gone with it. Once it comes back to
// music.youtube.com signed in, those cookies and the ids of the page are
// what Music keeps (Music::ytmSignIn); QML never sees them.
class YtmSignIn : public QObject {
    Q_OBJECT
    QML_ELEMENT
    // Back on music.youtube.com and reading who it is.
    Q_PROPERTY(bool working READ working NOTIFY workingChanged)

public:
    explicit YtmSignIn(QObject *parent = nullptr);
    Q_INVOKABLE QString startUrl() const;
    // Android: a window of the system's own over the app (closed() when it
    // was shut without signing in). False where a page here has the view.
    Q_INVOKABLE bool openWindow(const QString &close);
    // The view showing the page: a NativeBrowser, or Qt WebEngine's profile
    // (Linux), whose page is asked in QML (ask, then page).
    Q_INVOKABLE void use(QObject *view);
    Q_INVOKABLE void visited(const QString &address);
    // What a web view answered to `script`.
    Q_INVOKABLE void page(const QString &json);
    // What to ask the page: its ids, as JSON.
    Q_INVOKABLE static QString script();
    bool working() const { return m_working; }

signals:
    void workingChanged();
    void ask();
    // The session is kept and its account known, or why not.
    void done(const QString &name);
    void failed(const QString &error);
    void closed();

private:
    void look();
    void take(const QByteArray &cookie);
    void setWorking(bool on);

    QPointer<QObject> m_view;
    QList<QNetworkCookie> m_seen;
    std::optional<ytm::Session> m_ids;
    QTimer m_timer;
    int m_tries = 0;
    bool m_working = false;
    bool m_taken = false;
};

} // namespace sc
