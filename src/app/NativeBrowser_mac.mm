// NativeBrowser on macOS, iPhone and iPad: a WKWebView, shown through a foreign QWindow (that
// QML puts in a WindowContainer) or in a window nobody sees. Its cookie store
// hands over every cookie with its value, HttpOnly ones too, which Qt's own
// web view cannot.
#include "NativeBrowser.h"
#include "SignInPages.h"

#include <QDateTime>

#ifdef Q_OS_IOS
#import <UIKit/UIKit.h>
#else
#import <AppKit/AppKit.h>
#endif
#import <WebKit/WebKit.h>

namespace sc {
class MacBackend;
}

@interface SCBrowserDelegate : NSObject <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property(nonatomic, assign) sc::MacBackend *owner;
@end

namespace sc {

namespace {

// What pages call to talk back (NativeBrowser::message).
NSString *const kPrelude = @"window.__scancorePost = (t) => { try { window.webkit.messageHandlers.scancore.postMessage(String(t)); } catch (e) {} };";

NSString *ns(const QString &s) { return s.toNSString(); }

// How large a page is until it is shown: as a window or a phone would be.
#ifdef Q_OS_IOS
constexpr CGSize kSize{390, 760};

UIWindow *mainWindow() {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:[UIWindowScene class]])
            if (UIWindow *window = static_cast<UIWindowScene *>(scene).windows.firstObject)
                return window;
    return nil;
}
#else
constexpr CGSize kSize{1280, 800};
#endif

// Ad networks, as WebKit's content rules: one rule per host.
NSString *adRules() {
    static const QStringList hosts{
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com",
        "popads.net", "popcash.net", "propellerads.com", "propellerclick.com", "adsterra.com", "adsterratech.com",
        "highperformanceformat.com", "profitablecpmrate.com", "profitablegatecpm.com", "effectiveratecpm.com",
        "exoclick.com", "exosrv.com", "juicyads.com", "trafficjunky.net", "hilltopads.net", "clickadu.com",
        "adcash.com", "monetag.com", "onclickads.net", "onclickalgo.com", "a-ads.com", "adskeeper.com",
        "mgid.com", "revcontent.com", "taboola.com", "outbrain.com", "pubfuture.com", "galaksion.com",
        "admaven.com", "ad-maven.com", "adtelligent.com", "bidgear.com", "richads.com", "evadav.com",
        "pushwhy.com", "rollerads.com", "dtscout.com", "dtscdn.com"};
    QStringList rules;
    for (auto host : hosts)
        rules << QStringLiteral(R"({"trigger":{"url-filter":"^https?://([^/]*\\.)?%1[:/]"},"action":{"type":"block"}})")
                     .arg(host.replace(QLatin1Char('.'), QLatin1String("\\\\.")));
    return ns(QLatin1Char('[') + rules.join(QLatin1Char(',')) + QLatin1Char(']'));
}

} // namespace

class MacBackend : public BrowserBackend, public std::enable_shared_from_this<MacBackend> {
public:
    MacBackend(NativeBrowser *owner, const BrowserOptions &options) : owner(owner), m_options(options) {
        m_delegate = [[SCBrowserDelegate alloc] init];
        m_delegate.owner = this;
        WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
        // Off the record: its cookies gone with it. Otherwise the same store
        // as the anime player's (Qt WebView's).
        config.websiteDataStore = options.offTheRecord ? [WKWebsiteDataStore nonPersistentDataStore] : [WKWebsiteDataStore defaultDataStore];
        WKUserContentController *content = config.userContentController;
        [content addScriptMessageHandler:m_delegate name:@"scancore"];
        [content addUserScript:[[WKUserScript alloc] initWithSource:kPrelude injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        for (const auto &script : options.startScripts)
            [content addUserScript:[[WKUserScript alloc] initWithSource:ns(script) injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
        m_view = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, kSize.width, kSize.height) configuration:config];
        m_view.navigationDelegate = m_delegate;
        m_view.UIDelegate = m_delegate;
        [m_view addObserver:m_delegate forKeyPath:@"URL" options:NSKeyValueObservingOptionNew context:nil];
        [m_view addObserver:m_delegate forKeyPath:@"title" options:NSKeyValueObservingOptionNew context:nil];
        [m_view addObserver:m_delegate forKeyPath:@"loading" options:NSKeyValueObservingOptionNew context:nil];
        if (options.hidden) {
#ifdef Q_OS_IOS
            // Behind the app's own view, which covers it: a page in no window
            // would stand still.
            [mainWindow() insertSubview:m_view atIndex:0];
#else
            // A window off every screen and never shown: the page still runs.
            m_hiddenWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(-20000, -20000, 1280, 800)
                                                         styleMask:NSWindowStyleMaskBorderless
                                                           backing:NSBackingStoreBuffered
                                                             defer:NO];
            m_hiddenWindow.releasedWhenClosed = NO;
            m_hiddenWindow.contentView = m_view;
#endif
        } else {
            m_window = QWindow::fromWinId(reinterpret_cast<WId>((__bridge void *)m_view));
        }
        if (options.blockAds)
            setBlockAds(true);
    }

    ~MacBackend() override {
        m_delegate.owner = nullptr;
        [m_view removeObserver:m_delegate forKeyPath:@"URL"];
        [m_view removeObserver:m_delegate forKeyPath:@"title"];
        [m_view removeObserver:m_delegate forKeyPath:@"loading"];
        [m_view stopLoading];
        m_view.navigationDelegate = nil;
        m_view.UIDelegate = nil;
        [m_view.configuration.userContentController removeScriptMessageHandlerForName:@"scancore"];
        if (m_window)
            m_window->deleteLater();
#ifdef Q_OS_IOS
        if (m_options.hidden)
            [m_view removeFromSuperview];
#else
        if (m_hiddenWindow) {
            m_hiddenWindow.contentView = nil;
            [m_hiddenWindow close];
        }
#endif
    }

    QWindow *window() const override { return m_window; }

    void load(const QUrl &url, const QJsonObject &headers) override {
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.toNSURL()];
        for (auto it = headers.begin(); it != headers.end(); ++it)
            [request setValue:ns(it.value().toString()) forHTTPHeaderField:ns(it.key())];
        [m_view loadRequest:request];
    }

    bool back() override {
        if (![m_view canGoBack]) return false;
        [m_view goBack];
        return true;
    }
    void reload() override { [m_view reload]; }

    void setUserAgent(const QString &agent) override { m_view.customUserAgent = agent.isEmpty() ? nil : ns(agent); }

    void setBlockAds(bool block) override {
        if (!block || m_blocking)
            return;
        m_blocking = true;
        WKUserContentController *content = m_view.configuration.userContentController;
        [[WKContentRuleListStore defaultStore] compileContentRuleListForIdentifier:@"scancore-ads"
                                                            encodedContentRuleList:adRules()
                                                                 completionHandler:^(WKContentRuleList *list, NSError *) {
                                                                     if (list)
                                                                         [content addContentRuleList:list];
                                                                 }];
    }

    void runJavaScript(const QString &script, std::function<void(const QString &)> done) override {
        [m_view evaluateJavaScript:ns(script)
                 completionHandler:^(id result, NSError *error) {
                     if (error || !result)
                         return done({});
                     if ([result isKindOfClass:[NSNumber class]]) {
                         NSNumber *n = result;
                         // Booleans as JSON, as WebView2 gives them.
                         if (CFGetTypeID((__bridge CFTypeRef)n) == CFBooleanGetTypeID())
                             return done(n.boolValue ? QStringLiteral("true") : QStringLiteral("false"));
                         return done(QString::fromNSString(n.stringValue));
                     }
                     if ([result isKindOfClass:[NSString class]])
                         return done(QString::fromNSString(result));
                     done({});
                 }];
    }

    void cookies(const QUrl &url, std::function<void(const QList<QNetworkCookie> &)> done) override {
        const auto host = url.host().toLower();
        [m_view.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *all) {
            QList<QNetworkCookie> out;
            for (NSHTTPCookie *c in all) {
                auto domain = QString::fromNSString(c.domain).toLower();
                const auto bare = domain.startsWith(QLatin1Char('.')) ? domain.mid(1) : domain;
                if (host != bare && !host.endsWith(QLatin1Char('.') + bare))
                    continue;
                QNetworkCookie cookie(QString::fromNSString(c.name).toUtf8(), QString::fromNSString(c.value).toUtf8());
                cookie.setDomain(domain);
                cookie.setPath(QString::fromNSString(c.path));
                if (c.expiresDate)
                    cookie.setExpirationDate(QDateTime::fromNSDate(c.expiresDate));
                cookie.setHttpOnly(c.HTTPOnly);
                cookie.setSecure(c.secure);
                out.append(cookie);
            }
            done(out);
        }];
    }

    // From the delegate.
    void changed(NSString *key) {
        if (!owner)
            return;
        if ([key isEqualToString:@"URL"])
            owner->backendUrl(m_view.URL ? QUrl::fromNSURL(m_view.URL) : QUrl());
        else if ([key isEqualToString:@"title"])
            owner->backendTitle(m_view.title ? QString::fromNSString(m_view.title) : QString());
        else if ([key isEqualToString:@"loading"])
            owner->backendLoading(m_view.loading);
    }

    NativeBrowser *owner;

private:
    BrowserOptions m_options;
    SCBrowserDelegate *m_delegate = nil;
    WKWebView *m_view = nil;
#ifndef Q_OS_IOS
    NSWindow *m_hiddenWindow = nil;
#endif
    QPointer<QWindow> m_window;
    bool m_blocking = false;
};

std::shared_ptr<BrowserBackend> createBrowserBackend(NativeBrowser *owner, const BrowserOptions &options) {
    return std::make_shared<MacBackend>(owner, options);
}

QString nativeBrowserVersion() { return {}; }

} // namespace sc

@implementation SCBrowserDelegate

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    Q_UNUSED(object)
    Q_UNUSED(change)
    Q_UNUSED(context)
    if (self.owner)
        self.owner->changed(keyPath);
}

- (void)webView:(WKWebView *)webView
    decidePolicyForNavigationAction:(WKNavigationAction *)action
                    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler {
    Q_UNUSED(webView)
    const bool mainFrame = action.targetFrame && action.targetFrame.isMainFrame;
    if (self.owner && self.owner->owner && mainFrame && !self.owner->owner->allowNavigation(QUrl::fromNSURL(action.request.URL)))
        return decisionHandler(WKNavigationActionPolicyCancel);
    decisionHandler(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    Q_UNUSED(webView)
    Q_UNUSED(navigation)
    if (self.owner && self.owner->owner)
        self.owner->owner->backendFinished(true);
}

- (void)webView:(WKWebView *)webView didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    Q_UNUSED(webView)
    Q_UNUSED(navigation)
    Q_UNUSED(error)
    if (self.owner && self.owner->owner)
        self.owner->owner->backendFinished(false);
}

- (void)webView:(WKWebView *)webView didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    Q_UNUSED(webView)
    Q_UNUSED(navigation)
    Q_UNUSED(error)
    if (self.owner && self.owner->owner)
        self.owner->owner->backendFinished(false);
}

// Open sign-in links in this same session.
- (WKWebView *)webView:(WKWebView *)webView
    createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
               forNavigationAction:(WKNavigationAction *)action
                    windowFeatures:(WKWindowFeatures *)features {
    Q_UNUSED(configuration)
    Q_UNUSED(features)
    if (self.owner && self.owner->owner && sc::signInPage(self.owner->owner->home())
        && [action.request.URL.scheme isEqualToString:@"https"])
        [webView loadRequest:action.request];
    return nil;
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    Q_UNUSED(controller)
    if (self.owner && self.owner->owner && [message.body isKindOfClass:[NSString class]])
        self.owner->owner->backendMessage(QString::fromNSString(message.body));
}

@end
