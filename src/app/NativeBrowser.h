#pragma once

#include <QJsonObject>
#include <QList>
#include <QNetworkCookie>
#include <QObject>
#include <QPointer>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QWindow>
#include <QtQml/qqmlregistration.h>

#include <functional>
#include <memory>

namespace sc {

class NativeBrowser;

// One page in the system's browser engine: WebView2 on Windows
// (NativeBrowser_win.cpp), WKWebView on macOS and iOS (NativeBrowser_mac.mm). What
// each platform does; NativeBrowser holds what they share.
class BrowserBackend {
public:
    virtual ~BrowserBackend() = default;
    virtual QWindow *window() const = 0;
    virtual void load(const QUrl &url, const QJsonObject &headers) = 0;
    virtual void reload() = 0;
    virtual bool back() = 0;
    virtual void setUserAgent(const QString &agent) = 0;
    // Ad networks blocked from now on (a page becomes a site check).
    virtual void setBlockAds(bool block) = 0;
    virtual void runJavaScript(const QString &script, std::function<void(const QString &json)> done) = 0;
    // The cookies the engine sends to `url`, values and all (HttpOnly too).
    virtual void cookies(const QUrl &url, std::function<void(const QList<QNetworkCookie> &)> done) = 0;
};

struct BrowserOptions {
    // A page nobody sees (the extensions' browser checks).
    bool hidden = false;
    // Its own cookies, gone with it.
    bool offTheRecord = false;
    // Ad networks never load.
    bool blockAds = false;
    // Scripts run in every page before the page's own; they can post text
    // back with __scancorePost(text) (NativeBrowser::message).
    QStringList startScripts;
};

std::shared_ptr<BrowserBackend> createBrowserBackend(NativeBrowser *owner, const BrowserOptions &options);

// The system browser engine's version ("131.0.2903.70"), or empty when it
// is missing; the app's user agent names the same Chrome (main.cpp).
QString nativeBrowserVersion();

// A site's browser check or a sign-in page (NativeWebView.qml), or a check
// nobody sees (WebBridge). `window` goes in a WindowContainer: a native view,
// drawn over whatever shares its area.
class NativeBrowser : public QObject {
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *window READ window NOTIFY windowChanged)
    Q_PROPERTY(QString url READ url NOTIFY urlChanged)
    Q_PROPERTY(QString title READ title NOTIFY titleChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    Q_PROPERTY(QString userAgent READ userAgent WRITE setUserAgent NOTIFY userAgentChanged)
    // A site's check: the page stays on its site, ad networks are blocked,
    // and its cookies go to SCANCORE's own requests as they arrive (a
    // clearance ends the check, see App.siteCleared).
    Q_PROPERTY(bool siteCheck READ siteCheck WRITE setSiteCheck NOTIFY siteCheckChanged)
    // Its own cookies, gone with it. Set as it is made: a page that is
    // already there keeps what it has.
    Q_PROPERTY(bool offTheRecord READ offTheRecord WRITE setOffTheRecord)

public:
    explicit NativeBrowser(QObject *parent = nullptr);
    NativeBrowser(const BrowserOptions &options, QObject *parent);
    ~NativeBrowser() override;

    QWindow *window() const;
    QString url() const { return m_url.toString(); }
    QUrl currentUrl() const { return m_url; }
    QString title() const { return m_title; }
    bool loading() const { return m_loading; }
    QString error() const { return m_error; }
    QString userAgent() const { return m_userAgent; }
    void setUserAgent(const QString &agent);
    bool siteCheck() const { return m_siteCheck; }
    void setSiteCheck(bool on);
    bool offTheRecord() const { return m_options.offTheRecord; }
    void setOffTheRecord(bool on) { m_options.offTheRecord = on; }

    Q_INVOKABLE void load(const QString &url);
    void load(const QUrl &url, const QJsonObject &headers);
    Q_INVOKABLE void reload();
    Q_INVOKABLE bool back();
    void runJavaScript(const QString &script, std::function<void(const QString &json)> done);
    void cookies(const QUrl &url, std::function<void(const QList<QNetworkCookie> &)> done);
    // The site a check stays on (the first page loaded).
    QUrl home() const { return m_home; }

    // From the backends.
    void backendUrl(const QUrl &url);
    void backendTitle(const QString &title);
    void backendLoading(bool loading);
    void backendFinished(bool ok);
    void backendError(const QString &error);
    void backendMessage(const QString &text);
    void backendWindow();
    bool allowNavigation(const QUrl &url) const;
    bool blockRequest(const QUrl &url) const;

Q_SIGNALS:
    void windowChanged();
    void urlChanged();
    void titleChanged();
    void loadingChanged();
    void errorChanged();
    void userAgentChanged();
    void siteCheckChanged();
    void visited(const QString &address);
    void loadFinished(bool ok);
    void message(const QString &text);

private:
    void ensureBackend();
    void readCookies();

    BrowserOptions m_options;
    std::shared_ptr<BrowserBackend> m_backend;
    QUrl m_url;
    QUrl m_home;
    QString m_title;
    QString m_userAgent;
    QString m_error;
    bool m_loading = false;
    bool m_siteCheck = false;
    QTimer m_cookieTimer;
};

} // namespace sc
