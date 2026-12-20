// NativeBrowser on Windows: a WebView2 page in a window of its own (that
// QML puts in a WindowContainer, or nobody sees). The cookie manager hands
// over every cookie with its value, HttpOnly ones too, which Qt's own web
// view cannot.
#include "NativeBrowser.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QStandardPaths>
#include <QTimeZone>

#include <windows.h>
#include <wrl.h>

#include <WebView2.h>
// The SDK marks a member with a Clang attribute behind __has_attribute,
// which newer MSVC defines without knowing __attribute__.
#if defined(_MSC_VER) && !defined(__clang__) && !defined(__attribute__)
#define __attribute__(x)
#define SCANCORE_NO_ATTRIBUTE
#endif
#include <WebView2EnvironmentOptions.h>
#ifdef SCANCORE_NO_ATTRIBUTE
#undef __attribute__
#undef SCANCORE_NO_ATTRIBUTE
#endif

#include <string>
#include <vector>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace sc {

namespace {

// A string WebView2 allocated, freed once read.
QString take(LPWSTR text) {
    if (!text)
        return {};
    const auto s = QString::fromWCharArray(text);
    CoTaskMemFree(text);
    return s;
}

std::wstring wide(const QString &s) { return s.toStdWString(); }

// One environment (one group of browser processes and one profile folder)
// for every page, started with the first.
struct Environment {
    ComPtr<ICoreWebView2Environment> env;
    HRESULT failed = S_OK;
    bool starting = false;
    std::vector<std::function<void(ICoreWebView2Environment *, HRESULT)>> waiting;
};

Environment &environment() {
    static Environment e;
    return e;
}

void withEnvironment(std::function<void(ICoreWebView2Environment *, HRESULT)> then) {
    auto &e = environment();
    if (e.env || FAILED(e.failed))
        return then(e.env.Get(), e.failed);
    e.waiting.push_back(std::move(then));
    if (e.starting)
        return;
    e.starting = true;
    const auto done = [](HRESULT hr, ICoreWebView2Environment *created) {
        auto &e = environment();
        e.starting = false;
        if (SUCCEEDED(hr) && created)
            e.env = created;
        else
            e.failed = FAILED(hr) ? hr : E_FAIL;
        auto waiting = std::move(e.waiting);
        e.waiting.clear();
        for (auto &then : waiting)
            then(e.env.Get(), e.failed);
    };
    const auto folder = QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/browser"));
    auto options = Microsoft::WRL::Make<CoreWebView2EnvironmentOptions>();
    const HRESULT hr = CreateCoreWebView2EnvironmentWithOptions(
        nullptr, wide(folder).c_str(), options.Get(),
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>([done](HRESULT hr, ICoreWebView2Environment *env) -> HRESULT {
            done(hr, env);
            return S_OK;
        }).Get());
    if (FAILED(hr))
        done(hr, nullptr);
}

QString failure(HRESULT hr) {
    if (hr == HRESULT_FROM_WIN32(ERROR_FILE_NOT_FOUND))
        return QCoreApplication::translate("NativeBrowser", "Microsoft Edge WebView2 is not installed on this PC.");
    return QCoreApplication::translate("NativeBrowser", "The page could not open (%1).").arg(QString::number(quint32(hr), 16));
}

// What pages call to talk back (NativeBrowser::message).
const char *const kPrelude = R"(window.__scancorePost = (t) => { try { window.chrome.webview.postMessage(String(t)); } catch (e) {} };)";

class WinBackend : public BrowserBackend, public std::enable_shared_from_this<WinBackend> {
public:
    WinBackend(NativeBrowser *owner, const BrowserOptions &options) : m_owner(owner), m_options(options), m_block(options.blockAds) {
        m_window = new QWindow();
        m_window->setFlags(Qt::FramelessWindowHint);
        if (options.hidden)
            m_window->resize(1280, 800);
        m_hwnd = HWND(m_window->winId());
        QObject::connect(m_window, &QWindow::widthChanged, &m_context, [this] { fit(); });
        QObject::connect(m_window, &QWindow::heightChanged, &m_context, [this] { fit(); });
        QObject::connect(m_window, &QWindow::visibleChanged, &m_context, [this] { show(); });
        QObject::connect(m_window, &QWindow::activeChanged, &m_context, [this] {
            if (m_controller && m_window && m_window->isActive())
                m_controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
        });
    }

    ~WinBackend() override {
        if (m_controller)
            m_controller->Close();
        if (m_window)
            m_window->deleteLater();
    }

    void start() {
        const std::weak_ptr<WinBackend> weak = weak_from_this();
        withEnvironment([weak](ICoreWebView2Environment *env, HRESULT hr) {
            if (const auto self = weak.lock())
                self->created(env, hr);
        });
    }

    QWindow *window() const override { return m_window; }

    void load(const QUrl &url, const QJsonObject &headers) override {
        m_pendingUrl = url;
        m_pendingHeaders = headers;
        if (m_view)
            navigate();
    }

    bool back() override {
        BOOL available = FALSE;
        return m_view && SUCCEEDED(m_view->get_CanGoBack(&available)) && available && SUCCEEDED(m_view->GoBack());
    }

    void reload() override {
        if (m_view)
            m_view->Reload();
    }

    void setUserAgent(const QString &agent) override {
        m_agent = agent;
        applyAgent();
    }

    void setBlockAds(bool block) override {
        m_block = block;
        if (block)
            addFilter();
    }

    void runJavaScript(const QString &script, std::function<void(const QString &)> done) override {
        if (!m_view)
            return done({});
        const HRESULT hr = m_view->ExecuteScript(wide(script).c_str(),
                                                 Callback<ICoreWebView2ExecuteScriptCompletedHandler>([done](HRESULT hr, LPCWSTR json) -> HRESULT {
                                                     done(SUCCEEDED(hr) && json ? QString::fromWCharArray(json) : QString());
                                                     return S_OK;
                                                 }).Get());
        if (FAILED(hr))
            done({});
    }

    void cookies(const QUrl &url, std::function<void(const QList<QNetworkCookie> &)> done) override {
        ComPtr<ICoreWebView2_2> view2;
        ComPtr<ICoreWebView2CookieManager> manager;
        if (!m_view || FAILED(m_view.As(&view2)) || FAILED(view2->get_CookieManager(&manager)) || !manager)
            return done({});
        const HRESULT hr = manager->GetCookies(
            wide(url.toString(QUrl::FullyEncoded)).c_str(),
            Callback<ICoreWebView2GetCookiesCompletedHandler>([done](HRESULT hr, ICoreWebView2CookieList *list) -> HRESULT {
                QList<QNetworkCookie> out;
                UINT count = 0;
                if (SUCCEEDED(hr) && list)
                    list->get_Count(&count);
                for (UINT i = 0; i < count; ++i) {
                    ComPtr<ICoreWebView2Cookie> c;
                    if (FAILED(list->GetValueAtIndex(i, &c)) || !c)
                        continue;
                    LPWSTR name = nullptr, value = nullptr, domain = nullptr, path = nullptr;
                    c->get_Name(&name);
                    c->get_Value(&value);
                    c->get_Domain(&domain);
                    c->get_Path(&path);
                    QNetworkCookie cookie(take(name).toUtf8(), take(value).toUtf8());
                    cookie.setDomain(take(domain));
                    cookie.setPath(take(path));
                    BOOL session = TRUE, httpOnly = FALSE, secure = FALSE;
                    double expires = -1;
                    c->get_IsSession(&session);
                    c->get_Expires(&expires);
                    c->get_IsHttpOnly(&httpOnly);
                    c->get_IsSecure(&secure);
                    if (!session && expires > 0)
                        cookie.setExpirationDate(QDateTime::fromMSecsSinceEpoch(qint64(expires * 1000), QTimeZone::UTC));
                    cookie.setHttpOnly(httpOnly);
                    cookie.setSecure(secure);
                    out.append(cookie);
                }
                done(out);
                return S_OK;
            }).Get());
        if (FAILED(hr))
            done({});
    }

private:
    void created(ICoreWebView2Environment *env, HRESULT hr) {
        if (FAILED(hr) || !env)
            return m_owner->backendError(failure(hr));
        m_env = env;
        const std::weak_ptr<WinBackend> weak = weak_from_this();
        auto handler = Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>([weak](HRESULT hr, ICoreWebView2Controller *controller) -> HRESULT {
            if (const auto self = weak.lock())
                self->ready(hr, controller);
            else if (controller)
                controller->Close();
            return S_OK;
        });
        // Off the record: an InPrivate page, its cookies gone with it.
        ComPtr<ICoreWebView2Environment10> env10;
        ComPtr<ICoreWebView2ControllerOptions> options;
        if (m_options.offTheRecord && SUCCEEDED(m_env.As(&env10)) && SUCCEEDED(env10->CreateCoreWebView2ControllerOptions(&options))) {
            options->put_IsInPrivateModeEnabled(TRUE);
            hr = env10->CreateCoreWebView2ControllerWithOptions(m_hwnd, options.Get(), handler.Get());
        } else {
            hr = m_env->CreateCoreWebView2Controller(m_hwnd, handler.Get());
        }
        if (FAILED(hr))
            m_owner->backendError(failure(hr));
    }

    void ready(HRESULT hr, ICoreWebView2Controller *controller) {
        if (FAILED(hr) || !controller)
            return m_owner->backendError(failure(hr));
        m_controller = controller;
        m_controller->get_CoreWebView2(&m_view);
        if (!m_view)
            return m_owner->backendError(failure(E_FAIL));
        fit();
        show();
        ComPtr<ICoreWebView2Settings> settings;
        if (SUCCEEDED(m_view->get_Settings(&settings)) && settings) {
            settings->put_IsStatusBarEnabled(FALSE);
            settings->put_AreDevToolsEnabled(FALSE);
            settings->put_IsWebMessageEnabled(TRUE);
        }
        applyAgent();
        m_view->AddScriptToExecuteOnDocumentCreated(wide(QString::fromUtf8(kPrelude)).c_str(), nullptr);
        for (const auto &script : m_options.startScripts)
            m_view->AddScriptToExecuteOnDocumentCreated(wide(script).c_str(), nullptr);

        const std::weak_ptr<WinBackend> weak = weak_from_this();
        EventRegistrationToken token;
        m_view->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>(
                                           [weak](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
                                               const auto self = weak.lock();
                                               if (!self)
                                                   return S_OK;
                                               LPWSTR uri = nullptr;
                                               args->get_Uri(&uri);
                                               if (!self->m_owner->allowNavigation(QUrl(take(uri)))) {
                                                   args->put_Cancel(TRUE);
                                                   return S_OK;
                                               }
                                               self->m_owner->backendLoading(true);
                                               return S_OK;
                                           })
                                           .Get(),
                                       &token);
        m_view->add_SourceChanged(Callback<ICoreWebView2SourceChangedEventHandler>([weak](ICoreWebView2 *view, ICoreWebView2SourceChangedEventArgs *) -> HRESULT {
                                      if (const auto self = weak.lock()) {
                                          LPWSTR uri = nullptr;
                                          view->get_Source(&uri);
                                          self->m_owner->backendUrl(QUrl(take(uri)));
                                      }
                                      return S_OK;
                                  }).Get(),
                                  &token);
        m_view->add_DocumentTitleChanged(Callback<ICoreWebView2DocumentTitleChangedEventHandler>([weak](ICoreWebView2 *view, IUnknown *) -> HRESULT {
                                             if (const auto self = weak.lock()) {
                                                 LPWSTR title = nullptr;
                                                 view->get_DocumentTitle(&title);
                                                 self->m_owner->backendTitle(take(title));
                                             }
                                             return S_OK;
                                         }).Get(),
                                         &token);
        m_view->add_NavigationCompleted(Callback<ICoreWebView2NavigationCompletedEventHandler>(
                                            [weak](ICoreWebView2 *, ICoreWebView2NavigationCompletedEventArgs *args) -> HRESULT {
                                                if (const auto self = weak.lock()) {
                                                    BOOL ok = FALSE;
                                                    args->get_IsSuccess(&ok);
                                                    self->m_owner->backendFinished(ok);
                                                }
                                                return S_OK;
                                            })
                                            .Get(),
                                        &token);
        // Keep interactive sign-in on this WebView and in its cookie store.
        m_view->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>([weak](ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *args) -> HRESULT {
                                           args->put_Handled(TRUE);
                                           const auto self = weak.lock();
                                           BOOL tapped = FALSE;
                                           args->get_IsUserInitiated(&tapped);
                                           if (!self || !tapped || self->m_owner->home() != QUrl(QStringLiteral("https://www.novellist.co/sign-in")))
                                               return S_OK;
                                           LPWSTR uri = nullptr;
                                           if (SUCCEEDED(args->get_Uri(&uri))) {
                                               const QUrl url(take(uri));
                                               if (url.scheme() == QLatin1String("https") && self->m_owner->allowNavigation(url))
                                                   self->load(url, {});
                                           }
                                           return S_OK;
                                       }).Get(),
                                       &token);
        m_view->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                                           [weak](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *args) -> HRESULT {
                                               if (const auto self = weak.lock()) {
                                                   LPWSTR text = nullptr;
                                                   if (SUCCEEDED(args->TryGetWebMessageAsString(&text)))
                                                       self->m_owner->backendMessage(take(text));
                                               }
                                               return S_OK;
                                           })
                                           .Get(),
                                       &token);
        m_view->add_WebResourceRequested(Callback<ICoreWebView2WebResourceRequestedEventHandler>(
                                             [weak](ICoreWebView2 *, ICoreWebView2WebResourceRequestedEventArgs *args) -> HRESULT {
                                                 const auto self = weak.lock();
                                                 if (!self || !self->m_env)
                                                     return S_OK;
                                                 ComPtr<ICoreWebView2WebResourceRequest> request;
                                                 LPWSTR uri = nullptr;
                                                 if (FAILED(args->get_Request(&request)) || !request || FAILED(request->get_Uri(&uri)))
                                                     return S_OK;
                                                 if (!self->m_owner->blockRequest(QUrl(take(uri))))
                                                     return S_OK;
                                                 ComPtr<ICoreWebView2WebResourceResponse> response;
                                                 if (SUCCEEDED(self->m_env->CreateWebResourceResponse(nullptr, 403, L"Blocked", L"", &response)))
                                                     args->put_Response(response.Get());
                                                 return S_OK;
                                             })
                                             .Get(),
                                         &token);
        if (m_block)
            addFilter();
        if (m_pendingUrl.isValid())
            navigate();
    }

    // Every request passes the ad check while ads are blocked (frames too,
    // where the engine has the newer filter).
    void addFilter() {
        if (!m_view || m_filterAdded)
            return;
        m_filterAdded = true;
        ComPtr<ICoreWebView2_22> view22;
        if (SUCCEEDED(m_view.As(&view22)))
            view22->AddWebResourceRequestedFilterWithRequestSourceKinds(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL,
                                                                        COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL);
        else
            m_view->AddWebResourceRequestedFilter(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL);
    }

    void navigate() {
        const auto uri = wide(m_pendingUrl.toString(QUrl::FullyEncoded));
        if (!m_pendingHeaders.isEmpty()) {
            ComPtr<ICoreWebView2Environment2> env2;
            ComPtr<ICoreWebView2_2> view2;
            if (SUCCEEDED(m_env.As(&env2)) && SUCCEEDED(m_view.As(&view2))) {
                QString lines;
                for (auto it = m_pendingHeaders.begin(); it != m_pendingHeaders.end(); ++it)
                    lines += it.key() + QStringLiteral(": ") + it.value().toString() + QStringLiteral("\r\n");
                ComPtr<ICoreWebView2WebResourceRequest> request;
                if (SUCCEEDED(env2->CreateWebResourceRequest(uri.c_str(), L"GET", nullptr, wide(lines).c_str(), &request))
                    && SUCCEEDED(view2->NavigateWithWebResourceRequest(request.Get())))
                    return;
            }
        }
        m_view->Navigate(uri.c_str());
    }

    void applyAgent() {
        if (!m_view || m_agent.isEmpty())
            return;
        ComPtr<ICoreWebView2Settings> settings;
        ComPtr<ICoreWebView2Settings2> settings2;
        if (SUCCEEDED(m_view->get_Settings(&settings)) && settings && SUCCEEDED(settings.As(&settings2)))
            settings2->put_UserAgent(wide(m_agent).c_str());
    }

    void fit() {
        if (!m_controller)
            return;
        RECT bounds{};
        GetClientRect(m_hwnd, &bounds);
        m_controller->put_Bounds(bounds);
    }

    // A page nobody sees still runs as if seen, so its check goes on.
    void show() {
        if (m_controller)
            m_controller->put_IsVisible(m_options.hidden || (m_window && m_window->isVisible()));
    }

    NativeBrowser *m_owner;
    BrowserOptions m_options;
    bool m_block;
    bool m_filterAdded = false;
    QPointer<QWindow> m_window;
    HWND m_hwnd = nullptr;
    QObject m_context;
    ComPtr<ICoreWebView2Environment> m_env;
    ComPtr<ICoreWebView2Controller> m_controller;
    ComPtr<ICoreWebView2> m_view;
    QString m_agent;
    QUrl m_pendingUrl;
    QJsonObject m_pendingHeaders;
};

} // namespace

std::shared_ptr<BrowserBackend> createBrowserBackend(NativeBrowser *owner, const BrowserOptions &options) {
    auto backend = std::make_shared<WinBackend>(owner, options);
    backend->start();
    return backend;
}

QString nativeBrowserVersion() {
    LPWSTR version = nullptr;
    if (FAILED(GetAvailableCoreWebView2BrowserVersionString(nullptr, &version)))
        return {};
    return take(version);
}

} // namespace sc
