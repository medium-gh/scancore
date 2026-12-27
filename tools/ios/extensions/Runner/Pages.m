// SPDX-License-Identifier: GPL-2.0-or-later
// The web pages that extensions open, on iPhone and iPad: the system's own
// browser behind the app's view, where nobody sees them. Everything here runs
// on the main thread.
#import "Pages.h"
#import "Run.h"

#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

typedef void (^Answered)(id value);

// How long the page waits for what the extension says, and the host for news.
static const int64_t kQuestion = 30, kNews = 25;
// A page that nothing happens in and nobody asks of (in rounds of kNews).
static const int kForgotten = 12;
static NSString *const kCall = @"\x01scancore";

static NSMutableDictionary<NSNumber *, id> *pages;

static NSString *jsonOf(id value)
{
    if (!value || ![NSJSONSerialization isValidJSONObject:@[value]]) return @"null";
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:NSJSONWritingFragmentsAllowed | NSJSONWritingWithoutEscapingSlashes error:nil];
    return data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : @"null";
}

static id fromJson(NSString *text)
{
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingFragmentsAllowed error:nil] : nil;
}

static void answer(NSNumber *ask, id result)
{
    scancore_java_send(jsonOf(@{@"id": @0, @"method": @"answer", @"params": @{@"ask": ask, @"result": result ?: NSNull.null}}).UTF8String);
}

static void after(int64_t seconds, dispatch_block_t what)
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), what);
}

static UIWindow *appWindow(void)
{
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class]) {
            UIWindow *window = ((UIWindowScene *)scene).windows.firstObject;
            if (window) return window;
        }
    return nil;
}

// Cookies of these pages are gone with the app; the host keeps them.
static WKWebsiteDataStore *store(void)
{
    static WKWebsiteDataStore *one;
    if (!one) one = [WKWebsiteDataStore nonPersistentDataStore];
    return one;
}

static NSHTTPCookie *cookieOf(NSDictionary *given)
{
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    all[NSHTTPCookieName] = given[@"name"];
    all[NSHTTPCookieValue] = given[@"value"];
    all[NSHTTPCookieDomain] = given[@"domain"];
    all[NSHTTPCookiePath] = given[@"path"];
    if ([given[@"secure"] boolValue]) all[NSHTTPCookieSecure] = @"TRUE";
    if ([given[@"httpOnly"] boolValue]) all[@"HttpOnly"] = @"TRUE";
    if (given[@"expires"]) all[NSHTTPCookieExpires] = [NSDate dateWithTimeIntervalSince1970:[given[@"expires"] doubleValue] / 1000];
    return [NSHTTPCookie cookieWithProperties:all];
}

@interface ScancorePage : NSObject <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply, WKHTTPCookieStoreObserver>
@end

@implementation ScancorePage {
    NSNumber *_number;
    WKWebView *_view;
    // What happened, until the host asks, and its question that waits.
    NSMutableArray<NSDictionary *> *_news;
    NSNumber *_asked;
    int _quiet;
    // What the page or the browser asks the extension.
    NSMutableDictionary<NSNumber *, Answered> *_questions;
    NSInteger _lastQuestion;
    // Navigations that the extension itself asked for.
    int _own;
    BOOL _cookiesChanged;
}

- (instancetype)initWithNumber:(NSNumber *)number
{
    if (!(self = [super init])) return nil;
    _number = number;
    _news = [NSMutableArray array];
    _questions = [NSMutableDictionary dictionary];
    WKWebViewConfiguration *how = [[WKWebViewConfiguration alloc] init];
    how.websiteDataStore = store();
    how.allowsInlineMediaPlayback = YES;
    how.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    [how.userContentController addScriptMessageHandlerWithReply:self contentWorld:WKContentWorld.pageWorld name:@"scancorePage"];
    _view = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 390, 760) configuration:how];
    _view.navigationDelegate = self;
    _view.UIDelegate = self;
    _view.userInteractionEnabled = NO;
    _view.accessibilityElementsHidden = YES;
    // (A page in no window would stand still.)
    [appWindow() insertSubview:_view atIndex:0];
    [store().httpCookieStore addObserver:self];
    return self;
}

- (void)close
{
    [store().httpCookieStore removeObserver:self];
    [_view stopLoading];
    _view.navigationDelegate = nil;
    _view.UIDelegate = nil;
    [_view.configuration.userContentController removeAllScriptMessageHandlers];
    [_view.configuration.userContentController removeAllUserScripts];
    [_view removeFromSuperview];
    _view = nil;
    // Whoever waits for an answer gets one: the browser insists on that.
    NSArray<Answered> *open = _questions.allValues;
    [_questions removeAllObjects];
    for (Answered done in open) done(nil);
    if (_asked) answer(_asked, nil);
    _asked = nil;
    [pages removeObjectForKey:_number];
}

// ---- What the host asks ----------------------------------------------------

- (void)take:(NSDictionary *)params ask:(NSNumber *)ask
{
    NSString *what = params[@"do"];
    if ([what isEqualToString:@"next"]) return [self tellNews:ask];
    _quiet = 0;
    if ([what isEqualToString:@"answer"]) {
        id value = params[@"value"];
        [self answered:params[@"q"] value:value == NSNull.null ? nil : value];
    } else if ([what isEqualToString:@"load"]) {
        [self load:params];
    } else if ([what isEqualToString:@"run"]) {
        [self run:params[@"script"] number:params[@"n"]];
    } else if ([what isEqualToString:@"stopLoading"]) {
        [_view stopLoading];
    } else if ([what isEqualToString:@"reload"]) {
        _own++;
        [_view reload];
    } else if ([what isEqualToString:@"goBack"] && _view.canGoBack) {
        _own++;
        [_view goBack];
    } else if ([what isEqualToString:@"goForward"] && _view.canGoForward) {
        _own++;
        [_view goForward];
    } else if ([what isEqualToString:@"close"]) {
        [self close];
    }
    answer(ask, @YES);
}

- (void)load:(NSDictionary *)params
{
    WKUserContentController *content = _view.configuration.userContentController;
    [content removeAllUserScripts];
    for (NSString *script in params[@"scripts"])
        [content addUserScript:[[WKUserScript alloc] initWithSource:script injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    if (params[@"agent"]) _view.customUserAgent = params[@"agent"];
    dispatch_group_t cookies = dispatch_group_create();
    for (NSDictionary *given in params[@"cookies"]) {
        NSHTTPCookie *cookie = cookieOf(given);
        if (!cookie) continue;
        dispatch_group_enter(cookies);
        [store().httpCookieStore setCookie:cookie completionHandler:^{ dispatch_group_leave(cookies); }];
    }
    NSURL *url = [NSURL URLWithString:params[@"url"]];
    dispatch_group_notify(cookies, dispatch_get_main_queue(), ^{
        WKWebView *view = self->_view;
        if (!view) return;
        if (!url) return [self happened:@"failed" with:@{@"of": params[@"url"], @"text": @"Not an address"}];
        self->_own++;
        if (params[@"html"]) {
            [view loadHTMLString:params[@"html"] baseURL:url];
            return;
        }
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        [params[@"headers"] enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSString *value, BOOL *stop) { [request setValue:value forHTTPHeaderField:name]; }];
        if (params[@"body"]) {
            request.HTTPMethod = @"POST";
            request.HTTPBody = [[NSData alloc] initWithBase64EncodedString:params[@"body"] options:0];
        }
        [view loadRequest:request];
    });
}

- (void)run:(NSString *)script number:(NSNumber *)number
{
    [_view evaluateJavaScript:script completionHandler:^(id result, NSError *error) { [self happened:@"ran" with:@{@"n": number, @"value": error ? @"null" : jsonOf(result)}]; }];
}

// ---- What the host hears ---------------------------------------------------

- (void)tellNews:(NSNumber *)ask
{
    _asked = ask;
    if (_news.count) return [self flush];
    after(kNews, ^{
        if (self->_asked != ask) return;
        if (++self->_quiet >= kForgotten) return [self close];
        self->_asked = nil;
        answer(ask, @[]);
    });
}

- (void)flush
{
    if (!_asked || !_news.count) return;
    NSArray *news = _news;
    NSNumber *ask = _asked;
    _news = [NSMutableArray array];
    _asked = nil;
    answer(ask, news);
}

- (void)happened:(NSString *)event with:(NSDictionary *)more
{
    if (!_view) return;
    _quiet = 0;
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:more];
    all[@"event"] = event;
    if (_view.URL) all[@"url"] = _view.URL.absoluteString;
    if (_view.title.length) all[@"title"] = _view.title;
    all[@"back"] = @(_view.canGoBack);
    all[@"forward"] = @(_view.canGoForward);
    [_news addObject:all];
    [self flush];
}

// Something that waits for the extension's word; nil when none comes.
- (void)question:(NSString *)event with:(NSDictionary *)more then:(Answered)done
{
    if (!_view) return done(nil);
    NSNumber *number = @(++_lastQuestion);
    _questions[number] = done;
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:more];
    all[@"q"] = number;
    [self happened:event with:all];
    after(kQuestion, ^{ [self answered:number value:nil]; });
}

- (void)answered:(NSNumber *)number value:(id)value
{
    Answered done = _questions[number];
    [_questions removeObjectForKey:number];
    if (done) done(value);
}

// What the page's script says (app-page.js): the answer's JSON, or nothing.
- (void)said:(NSString *)text then:(void (^)(NSString *))done
{
    NSDictionary *what = fromJson(text);
    if (![what isKindOfClass:NSDictionary.class]) return done(@"");
    Answered answered = ^(id value) { done(value ? jsonOf(value) : @""); };
    if (what[@"call"]) return [self question:@"call" with:what then:answered];
    if (what[@"log"]) {
        [self happened:@"log" with:@{@"text": what[@"log"], @"level": what[@"level"] ?: @"log"}];
    } else if (what[@"request"]) {
        NSDictionary *request = @{@"of": what[@"request"], @"verb": what[@"verb"] ?: @"GET", @"headers": what[@"headers"] ?: @{}, @"from": what[@"from"] ?: @""};
        if (what[@"waits"]) return [self question:@"request" with:request then:answered];
        [self happened:@"request" with:request];
    }
    done(@"");
}

- (void)cookies:(void (^)(NSArray *))done
{
    NSString *host = _view.URL.host.lowercaseString;
    [store().httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *all) {
        NSMutableArray *mine = [NSMutableArray array];
        for (NSHTTPCookie *cookie in all) {
            NSString *domain = cookie.domain.lowercaseString, *bare = [domain hasPrefix:@"."] ? [domain substringFromIndex:1] : domain;
            if (!host || !([host isEqualToString:bare] || [host hasSuffix:[@"." stringByAppendingString:bare]])) continue;
            NSMutableDictionary *one = [@{@"name": cookie.name, @"value": cookie.value, @"domain": domain, @"path": cookie.path, @"secure": @(cookie.secure), @"httpOnly": @(cookie.HTTPOnly)} mutableCopy];
            if (cookie.expiresDate) one[@"expires"] = @((int64_t)(cookie.expiresDate.timeIntervalSince1970 * 1000));
            [mine addObject:one];
        }
        done(mine);
    }];
}

// ---- What the browser says -------------------------------------------------

- (void)cookiesDidChangeInCookieStore:(WKHTTPCookieStore *)cookieStore
{
    if (_cookiesChanged) return;
    _cookiesChanged = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * (int64_t)NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        self->_cookiesChanged = NO;
        if (self->_view) [self cookies:^(NSArray *all) { if (all.count) [self happened:@"cookies" with:@{@"cookies": all}]; }];
    });
}

- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
                 replyHandler:(void (^)(id, NSString *))reply
{
    if (![message.body isKindOfClass:NSString.class]) return reply(@"", nil);
    [self said:message.body then:^(NSString *text) { reply(text, nil); }];
}

// A page may wait for the answer here and nowhere else.
- (void)webView:(WKWebView *)view runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt defaultText:(NSString *)text
    initiatedByFrame:(WKFrameInfo *)frame completionHandler:(void (^)(NSString *))done
{
    if (![prompt hasPrefix:kCall]) return done(nil);
    [self said:[prompt substringFromIndex:kCall.length] then:done];
}

- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)how
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features
{
    // One view, as Android's has unless the extension wants more.
    if (action.navigationType == WKNavigationTypeLinkActivated) [view loadRequest:action.request];
    return nil;
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decide
{
    NSString *of = action.request.URL.absoluteString ?: @"", *scheme = action.request.URL.scheme.lowercaseString ?: @"";
    const BOOL web = [scheme hasPrefix:@"http"];
    NSDictionary *request = @{@"of": of, @"verb": action.request.HTTPMethod ?: @"GET", @"headers": action.request.allHTTPHeaderFields ?: @{}, @"from": view.URL.absoluteString ?: @""};
    if (action.targetFrame && !action.targetFrame.isMainFrame) {
        if (web) [self happened:@"request" with:request];
        return decide(WKNavigationActionPolicyAllow);
    }
    if (_own > 0) {
        _own--;
        return decide(WKNavigationActionPolicyAllow);
    }
    [self question:@"navigate" with:request then:^(id taken) {
        const BOOL known = web || [@[@"about", @"data", @"blob"] containsObject:scheme];
        decide([taken isEqual:@YES] || !known ? WKNavigationActionPolicyCancel : WKNavigationActionPolicyAllow);
    }];
}

- (void)webView:(WKWebView *)view decidePolicyForNavigationResponse:(WKNavigationResponse *)answer decisionHandler:(void (^)(WKNavigationResponsePolicy))decide
{
    if (answer.forMainFrame && [answer.response isKindOfClass:NSHTTPURLResponse.class]) {
        const NSInteger status = ((NSHTTPURLResponse *)answer.response).statusCode;
        if (status >= 400) [self happened:@"status" with:@{@"status": @(status), @"of": answer.response.URL.absoluteString ?: @"", @"type": answer.response.MIMEType ?: @""}];
    }
    decide(answer.canShowMIMEType ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
}

- (void)webView:(WKWebView *)view didCommitNavigation:(WKNavigation *)navigation
{
    [self happened:@"started" with:@{}];
}

- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation
{
    [self cookies:^(NSArray *all) { [self happened:@"finished" with:@{@"cookies": all}]; }];
}

- (void)failed:(NSError *)error
{
    // Given up for another page, or by the extension.
    if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled) return;
    if ([error.domain isEqualToString:@"WebKitErrorDomain"] && error.code == 102) return;
    NSURL *url = error.userInfo[NSURLErrorFailingURLErrorKey] ?: _view.URL;
    [self happened:@"failed" with:@{@"of": url.absoluteString ?: @"", @"text": error.localizedDescription ?: @""}];
}

- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }

- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self failed:error]; }

// Its process had too little memory: the page is over.
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view
{
    [self happened:@"failed" with:@{@"of": view.URL.absoluteString ?: @"", @"text": @"The page was stopped by the system"}];
}

@end

bool scancore_pages_take(const char *line)
{
    // (The host writes "ask" and "method" first.)
    const char *method = strstr(line, "\"method\":\"page\"");
    if (strncmp(line, "{\"ask\":", 7) != 0 || !method || method - line > 40) return false;
    NSDictionary *said = fromJson(@(line));
    NSDictionary *params = said[@"params"];
    NSNumber *ask = said[@"ask"], *number = params[@"page"];
    if (!ask || !number) return false;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!pages) pages = [NSMutableDictionary dictionary];
        ScancorePage *page = pages[number];
        if (!page && [params[@"do"] isEqualToString:@"load"]) pages[number] = page = [[ScancorePage alloc] initWithNumber:number];
        if (page) [page take:params ask:ask];
        else answer(ask, nil);
    });
    return true;
}
