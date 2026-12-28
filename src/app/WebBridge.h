#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QNetworkCookie>
#include <QString>
#include <QUrl>

#include <functional>

namespace sc {

// Shares the embedded browser's cookies with the app's HTTP client, so a
// browser check passed in the verification window also lets SCANCORE's own
// requests through. The browser uses the client's user agent because
// Cloudflare ties clearance cookies to it. No-op without Qt WebEngine (the
// system's browser engine hands its cookies over itself, NativeBrowser).
// Called by each embedded browser view as it is created (App.prepareWeb):
// the first call starts Chromium, about half a second, so not at start-up.
void installWebBridge();
// Called with the site's domain when the embedded browser's window receives
// a Cloudflare clearance (the reader passed the check there).
void setClearanceSeen(std::function<void(const QString &domain)> seen);
// The reader's check window is open (true) or closed: ad networks are
// blocked while one is. The hidden checks always block them.
void setSiteCheckOpen(bool open);
// The name a host is registered under ("manga.example.co.uk" ->
// "example.co.uk"), and whether `url` is on the same site as `home` (or a
// browser check's own host): a check window stays on its site.
QString registeredSite(QString host);
bool sameSite(const QUrl &home, const QUrl &url);
// An ad or pop-under network's host (never loaded in a site's check).
bool isAdHost(QString host);
// Cookies the system's browser engine holds for `url` (a check page,
// NativeBrowser), saved for SCANCORE's own requests; a clearance the jar did
// not have is the check passed (setClearanceSeen) when `announce`. Returns
// whether that clearance came.
bool noteBrowserCookies(const QUrl &url, const QList<QNetworkCookie> &cookies, bool announce);

// Passes a browser check without the reader, for extensions (the host asks,
// see host/desktop/AppBrowserCheck.kt): `url` opens in a page nobody sees,
// in a private profile with the extension's user agent and headers. `done`
// gets the site's cookies (raw Set-Cookie form) once Cloudflare set a
// clearance, or nothing when the check wants the reader or 30 seconds pass.
// One check at a time, as each sets the profile's user agent. GUI thread.
// Windows and macOS use the system's browser engine (NativeBrowser); with
// neither `done` gets nothing at once.
void solveBrowserCheck(const QUrl &url, const QString &userAgent, const QJsonObject &headers, std::function<void(const QJsonArray &cookies)> done);

// Pages nobody sees for sources that ask for one (mana::Script::setPages).
// Does nothing without the system's browser engine (NativeBrowser).
void serveSourcePages();

} // namespace sc
