#include "NativeBrowser.h"

#include "SignInPages.h"
#include "WebBridge.h"

namespace sc {

NativeBrowser::NativeBrowser(QObject *parent) : NativeBrowser(BrowserOptions{}, parent) {}

NativeBrowser::NativeBrowser(const BrowserOptions &options, QObject *parent) : QObject(parent), m_options(options) {
    // A check's cookies, read as they come: Cloudflare's clearance arrives
    // a few seconds into the page, with no event for it in either engine.
    m_cookieTimer.setInterval(1000);
    connect(&m_cookieTimer, &QTimer::timeout, this, &NativeBrowser::readCookies);
}

NativeBrowser::~NativeBrowser() = default;

void NativeBrowser::ensureBackend() {
    if (m_backend)
        return;
    auto options = m_options;
    options.blockAds = options.blockAds || m_siteCheck;
    m_backend = createBrowserBackend(this, options);
    if (m_backend && !m_userAgent.isEmpty())
        m_backend->setUserAgent(m_userAgent);
}

QWindow *NativeBrowser::window() const {
    if (m_options.hidden)
        return nullptr;
    const_cast<NativeBrowser *>(this)->ensureBackend();
    return m_backend ? m_backend->window() : nullptr;
}

void NativeBrowser::setUserAgent(const QString &agent) {
    if (agent == m_userAgent)
        return;
    m_userAgent = agent;
    if (m_backend)
        m_backend->setUserAgent(agent);
    emit userAgentChanged();
}

void NativeBrowser::setSiteCheck(bool on) {
    if (on == m_siteCheck)
        return;
    m_siteCheck = on;
    if (m_backend)
        m_backend->setBlockAds(on || m_options.blockAds);
    if (on && !m_options.hidden)
        m_cookieTimer.start();
    else
        m_cookieTimer.stop();
    emit siteCheckChanged();
}

void NativeBrowser::load(const QString &url) { load(QUrl::fromUserInput(url), {}); }

void NativeBrowser::load(const QUrl &url, const QJsonObject &headers) {
    if (!url.isValid())
        return;
    if (m_home.isEmpty())
        m_home = url;
    ensureBackend();
    if (m_backend)
        m_backend->load(url, headers);
}

bool NativeBrowser::back() { return m_backend && m_backend->back(); }

void NativeBrowser::reload() {
    if (m_backend)
        m_backend->reload();
}

void NativeBrowser::runJavaScript(const QString &script, std::function<void(const QString &)> done) {
    if (!m_backend)
        return done({});
    m_backend->runJavaScript(script, std::move(done));
}

void NativeBrowser::cookies(const QUrl &url, std::function<void(const QList<QNetworkCookie> &)> done) {
    if (!m_backend)
        return done({});
    m_backend->cookies(url, std::move(done));
}

void NativeBrowser::readCookies() {
    if (!m_backend || !m_url.isValid() || !m_url.scheme().startsWith(QLatin1String("http")))
        return;
    const QPointer<NativeBrowser> self = this;
    const auto *signIn = signInPage(m_home);
    const auto url = signIn ? QUrl(signIn->cookies) : m_url;
    m_backend->cookies(url, [self, url](const QList<QNetworkCookie> &cookies) {
        if (self)
            noteBrowserCookies(url, cookies, true);
    });
}

void NativeBrowser::backendUrl(const QUrl &url) {
    if (url == m_url)
        return;
    m_url = url;
    emit urlChanged();
    emit visited(url.toString());
}

void NativeBrowser::backendTitle(const QString &title) {
    if (title == m_title)
        return;
    m_title = title;
    emit titleChanged();
}

void NativeBrowser::backendLoading(bool loading) {
    if (loading == m_loading)
        return;
    m_loading = loading;
    emit loadingChanged();
}

void NativeBrowser::backendFinished(bool ok) {
    backendLoading(false);
    if (m_siteCheck)
        readCookies();
    if (m_siteCheck && m_backend && m_url == m_home && signInPage(m_home))
        m_backend->runJavaScript(rememberMe(), [](const QString &) {});
    emit loadFinished(ok);
}

void NativeBrowser::backendError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

void NativeBrowser::backendMessage(const QString &text) { emit message(text); }

void NativeBrowser::backendWindow() { emit windowChanged(); }

bool NativeBrowser::allowNavigation(const QUrl &url) const {
    if (m_siteCheck && !m_options.hidden && signInPage(m_home))
        return url.scheme() == QLatin1String("https");
    // A check stays on its site: an ad that sends the page elsewhere, on a
    // tap or by itself, goes nowhere.
    return !(m_siteCheck || m_options.hidden) || m_home.isEmpty() || !url.scheme().startsWith(QLatin1String("http")) || sameSite(m_home, url);
}

bool NativeBrowser::blockRequest(const QUrl &url) const { return (m_siteCheck || m_options.blockAds) && isAdHost(url.host()); }

} // namespace sc
