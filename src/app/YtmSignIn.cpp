#include "YtmSignIn.h"

#include "Music.h"
#include "Platform.h"
#include "YtMusic.h"

#include "core/Task.h"

#ifdef SCANCORE_HAVE_NATIVE_BROWSER
#include "NativeBrowser.h"
#endif
#ifdef SCANCORE_HAVE_WEBENGINE
#include <QQuickWebEngineProfile>
#include <QWebEngineCookieStore>
#endif

#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>
#include <QUrlQuery>

namespace sc {

namespace {
const QUrl kHome(QStringLiteral("https://music.youtube.com/"));
constexpr int kTries = 20;

bool atHome(const QUrl &url) { return url.scheme() == QLatin1String("https") && url.host() == kHome.host(); }
} // namespace

YtmSignIn::YtmSignIn(QObject *parent) : QObject(parent) {
    m_timer.setInterval(500);
    connect(&m_timer, &QTimer::timeout, this, &YtmSignIn::look);
}

QString YtmSignIn::startUrl() const {
    // As music.youtube.com's own Sign in does it.
    QUrl back(QStringLiteral("https://www.youtube.com/signin"));
    back.setQuery(QUrlQuery{{"action_handle_signin", "true"}, {"app", "desktop"}, {"next", QString::fromLatin1(QUrl::toPercentEncoding(kHome.toString()))}});
    QUrl url(QStringLiteral("https://accounts.google.com/ServiceLogin"));
    url.setQuery(QUrlQuery{{"ltmpl", "music"}, {"service", "youtube"}, {"passive", "true"},
                           {"continue", QString::fromLatin1(QUrl::toPercentEncoding(back.toString(QUrl::FullyEncoded)))}});
    return url.toString(QUrl::FullyEncoded);
}

bool YtmSignIn::openWindow(const QString &close) {
    return platform::openSignIn(startUrl(), kHome.toString(), script(), QStringLiteral("YouTube Music"), close,
                                [self = QPointer<YtmSignIn>(this)](const QString &json, const QString &cookies) {
                                    if (!self)
                                        return;
                                    if (cookies.isEmpty()) {
                                        emit self->closed();
                                        return;
                                    }
                                    self->setWorking(true);
                                    self->page(json);
                                    self->take(cookies.toLatin1());
                                    if (!self->m_taken) {
                                        self->setWorking(false);
                                        emit self->failed(tr("YouTube Music didn't accept the sign-in. Try again."));
                                    }
                                });
}

void YtmSignIn::use(QObject *view) {
    m_view = view;
#ifdef SCANCORE_HAVE_WEBENGINE
    if (auto *profile = qobject_cast<QQuickWebEngineProfile *>(view)) {
        connect(profile->cookieStore(), &QWebEngineCookieStore::cookieAdded, this, [this](const QNetworkCookie &cookie) {
            m_seen.removeIf([&](const QNetworkCookie &c) { return c.hasSameIdentifier(cookie); });
            m_seen.append(cookie);
        });
        connect(profile->cookieStore(), &QWebEngineCookieStore::cookieRemoved, this, [this](const QNetworkCookie &cookie) {
            m_seen.removeIf([&](const QNetworkCookie &c) { return c.hasSameIdentifier(cookie); });
        });
    }
#endif
}

void YtmSignIn::visited(const QString &address) {
    if (m_taken)
        return;
    const bool home = atHome(QUrl(address));
    setWorking(home);
    if (!home) {
        m_timer.stop();
    } else if (!m_timer.isActive()) {
        m_ids.reset();
        m_tries = 0;
        m_timer.start();
    }
}

QString YtmSignIn::script() {
    return QStringLiteral("(function(){try{var g=function(k){return String(ytcfg.get(k)||'')};return JSON.stringify({in:!!ytcfg.get('LOGGED_IN'),"
                          "visitor:g('VISITOR_DATA'),id:g('DATASYNC_ID'),user:g('SESSION_INDEX')})}catch(e){return ''}})()");
}

// The ids come a moment after the page does, and the cookies on their own:
// both are looked for until they are there.
void YtmSignIn::look() {
    if (++m_tries > kTries) {
        m_timer.stop();
        setWorking(false);
        emit failed(tr("YouTube Music didn't accept the sign-in. Try again."));
        return;
    }
#ifdef SCANCORE_HAVE_NATIVE_BROWSER
    if (auto *browser = qobject_cast<NativeBrowser *>(m_view.data())) {
        const QPointer<YtmSignIn> self = this;
        if (!m_ids)
            browser->runJavaScript(script(), [self](const QString &json) { if (self) self->page(json); });
        else
            browser->cookies(kHome, [self](const QList<QNetworkCookie> &cookies) { if (self) self->take(ytm::cookieHeader(cookies)); });
        return;
    }
#endif
    if (!m_ids)
        emit ask();
    else
        take(ytm::cookieHeader(m_seen));
}

void YtmSignIn::page(const QString &json) {
    if (!m_taken)
        m_ids = ytm::pageSession(json);
}

void YtmSignIn::take(const QByteArray &cookie) {
    if (m_taken || !m_ids || !ytm::holdsAccount(cookie))
        return;
    auto session = *m_ids;
    session.cookie = cookie;
    m_taken = true;
    m_timer.stop();
    auto *task = Music::instance()->ytmSignIn(session);
    task->setParent(this);
    connect(task, &Task::finished, this, [this](const QVariant &who) {
        setWorking(false);
        emit done(who.toMap().value(QStringLiteral("name")).toString());
    });
    connect(task, &Task::failed, this, [this](const QString &error) {
        m_taken = false;
        setWorking(false);
        emit failed(error);
    });
}

void YtmSignIn::setWorking(bool on) {
    if (on == m_working)
        return;
    m_working = on;
    emit workingChanged();
}

} // namespace sc
