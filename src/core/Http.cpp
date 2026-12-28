#include "Http.h"

#include "Cookies.h"

#include <QObject>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkCookie>
#include <QNetworkInformation>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QRegularExpression>
#include <QSslConfiguration>
#include <QTcpSocket>
#include <QHostInfo>
#include <QNetworkProxy>
#include <QThread>
#include <QThreadStorage>
#include <QTimer>

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <memory>
#include <mutex>
#include <thread>

namespace sc {

namespace {

thread_local CancelFlag t_cancel;
std::atomic_bool g_shutdown = false;

std::mutex g_uaMutex;
QByteArray g_userAgent = Http::BrowserUA;
QByteArray g_checkAgent;
std::function<QByteArray()> g_findCheckAgent;

std::atomic_bool g_hasTestHandler = false;
std::mutex g_testMutex;
Http::TestHandler g_testHandler;

// Bounds concurrent requests per host and overall, separately for pages/API
// calls and for images, so a long chapter cannot starve search requests.
class Limiter {
public:
    Limiter(int perHost, int total) : m_perHost(perHost), m_total(total) {}

    bool acquire(const QString &host) {
        std::unique_lock lock(m_mutex);
        while (true) {
            if (CancelScope::cancelled())
                return false;
            if (m_active < m_total && m_hosts.value(host) < m_perHost) {
                ++m_active;
                m_hosts[host] += 1;
                return true;
            }
            m_cv.wait_for(lock, std::chrono::milliseconds(50));
        }
    }

    void release(const QString &host) {
        {
            std::lock_guard lock(m_mutex);
            --m_active;
            if (--m_hosts[host] <= 0)
                m_hosts.remove(host);
        }
        m_cv.notify_all();
    }

private:
    std::mutex m_mutex;
    std::condition_variable m_cv;
    QHash<QString, int> m_hosts;
    int m_active = 0;
    int m_perHost;
    int m_total;
};

Limiter &limiter(Lane lane) {
    // Never destroyed: a request may still be giving its place back while the
    // process ends.
    static auto *pages = new Limiter(4, 12);
    static auto *images = new Limiter(6, 32);
    return lane == Lane::Images ? *images : *pages;
}

// A connection manager, and the requests on it.
struct Line {
    QNetworkAccessManager *manager = nullptr;
    int running = 0;
    bool retired = false;
    QElapsedTimer age;
    // Sites a request to got stuck here, and when: the next ones go
    // elsewhere for a while.
    QHash<QString, qint64> stuck;
};
using LinePtr = std::shared_ptr<Line>;

// A request sent. Times in ms since it was, -1 until then.
struct Attempt {
    QNetworkReply *reply = nullptr;
    LinePtr line;
    QElapsedTimer since;
    qint64 sent = -1;
    qint64 first = -1;
    qint64 last = 0;
    qint64 received = 0;
    qint64 total = -1;
};
using AttemptPtr = std::shared_ptr<Attempt>;

// What came of a request, from the connections' thread to whoever asked.
struct Exchange {
    std::mutex mutex;
    std::condition_variable arrived;
    bool done = false;
    bool timedOut = false;
    bool tooLarge = false;
    Response response;
    QNetworkReply::NetworkError error = QNetworkReply::NoError;
    QString errorText;
    // Whoever asked has gone.
    std::atomic_bool left = false;

    // The connections' thread's.
    QNetworkRequest request;
    QByteArray method;
    QByteArray body;
    QString host;
    Lane lane = Lane::Pages;
    qint64 maxBytes = 0;
    int timeoutMs = 0;
    bool repeatable = false;
    bool addressBound = false;
    QElapsedTimer since;
    QList<AttemptPtr> attempts;
    int asked = 0;
    bool over = false;
};
using ExchangePtr = std::shared_ptr<Exchange>;

// The app's connections, on a thread of their own and shared by every worker:
// a request goes over the connection the last one to that site opened, where
// each worker had its own and nearly every request began with a new one (a
// lookup and two handshakes, a third of a second on a phone), and each had
// its own thread and copy of the system's certificates to keep.
//
// A connection now and then stands still for seconds (a packet lost, a wait
// that doubles each time) while others carry the same picture in a twentieth
// of one. A picture stuck that way is asked for again over another
// connection, and the first to come whole is taken.
class Connections : public QObject {
public:
    // Null once the app is ending.
    static Connections *get() {
        // (Made here if nobody has yet: a manager takes a jar of its own
        // thread's for its own.)
        CookieJar::shared();
        std::lock_guard lock(s_mutex);
        if (s_closed || !QCoreApplication::instance())
            return nullptr;
        if (!s_instance) {
            s_instance = new Connections;
            qAddPostRoutine(&Connections::close);
        }
        return s_instance;
    }
    static bool closed() { return s_closed; }

    static void close() {
        Connections *open = nullptr;
        {
            std::lock_guard lock(s_mutex);
            s_closed = true;
            open = std::exchange(s_instance, nullptr);
        }
        if (!open)
            return;
        QMetaObject::invokeMethod(open, [open] {
            open->m_ended = true;
            delete std::exchange(open->m_watch, nullptr);
            // (Nobody waits for them any more.)
            for (const auto &exchange : std::as_const(open->m_running))
                exchange->over = true;
            for (auto *lines : {&open->m_pages, &open->m_images})
                for (const auto &line : std::as_const(*lines))
                    delete std::exchange(line->manager, nullptr);
            open->m_running.clear();
            open->m_pages.clear();
            open->m_images.clear();
            QThread::currentThread()->quit();
        }, Qt::QueuedConnection);
        // (Never deleted: something may still hold it, and it is the end.)
        open->m_thread->wait(4000);
    }

    void ask(const ExchangePtr &exchange, const QNetworkRequest &request, const Request &from) {
        exchange->request = request;
        exchange->method = from.method;
        exchange->body = from.body;
        exchange->host = from.url.host().toLower();
        exchange->lane = from.lane;
        exchange->maxBytes = from.maxBytes;
        exchange->timeoutMs = from.timeoutMs;
        exchange->addressBound = from.addressBound;
        exchange->repeatable = from.repeatable || (from.lane == Lane::Images && from.method == "GET");
        QMetaObject::invokeMethod(this, [this, exchange] {
            if (exchange->left || m_ended)
                return;
            exchange->since.start();
            m_running.append(exchange);
            start(exchange);
            if (!m_watch) {
                m_watch = new QTimer(this);
                m_watch->setInterval(100);
                connect(m_watch, &QTimer::timeout, this, [this] { look(); });
            }
            if (!m_watch->isActive())
                m_watch->start();
        }, Qt::QueuedConnection);
    }
    static void renew() {
        std::lock_guard lock(s_mutex);
        if (s_instance)
            QMetaObject::invokeMethod(s_instance, [open = s_instance] { open->renewAll(); }, Qt::QueuedConnection);
    }
    void leave(const ExchangePtr &exchange) {
        exchange->left = true;
        QMetaObject::invokeMethod(this, [this, exchange] { end(exchange); }, Qt::QueuedConnection);
    }
    // A connection to a site that is about to be asked for pictures, open by
    // the time it is.
    void warm(const QString &host) {
        QMetaObject::invokeMethod(this, [this, host] {
            if (m_ended || (m_warmed.contains(host) && m_clock.elapsed() - m_warmed.value(host) < 45000))
                return;
            m_warmed.insert(host, m_clock.elapsed());
            auto config = QSslConfiguration::defaultConfiguration();
            config.setAllowedNextProtocols({QSslConfiguration::ALPNProtocolHTTP2, QSslConfiguration::NextProtocolHttp1_1});
            quietest(Lane::Images, host)->manager->connectToHostEncrypted(host, 443, config);
        }, Qt::QueuedConnection);
    }

private:
    Connections() : m_thread(new QThread) {
        m_clock.start();
        m_thread->setObjectName(QStringLiteral("connections"));
        m_thread->moveToThread(QCoreApplication::instance()->thread());
        moveToThread(m_thread);
        m_thread->start();
        // Another network: see renewConnections().
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this] {
            if (s_closed)
                return;
            if (auto *network = QNetworkInformation::instance()) {
                connect(network, &QNetworkInformation::transportMediumChanged, this, [this] { renewAll(); });
                connect(network, &QNetworkInformation::reachabilityChanged, this, [this] { renewAll(); });
            }
        }, Qt::QueuedConnection);
    }

    // Pages and answers share one; pictures have three, so one that stalls
    // does not hold up a screen of them. Two more of either when those are
    // stuck.
    static qsizetype usual(Lane lane) { return lane == Lane::Images ? 3 : 1; }
    QList<LinePtr> &linesOf(Lane lane) { return lane == Lane::Images ? m_images : m_pages; }
    bool isStuck(const LinePtr &line, const QString &host) const {
        const auto it = line->stuck.constFind(host);
        return it != line->stuck.cend() && m_clock.elapsed() - *it < 10000;
    }

    // The first that is free, so one request after another keeps to the same
    // connection; not one of `besides`.
    LinePtr quietest(Lane lane, const QString &host, const QList<LinePtr> &besides = {}) {
        auto &lines = linesOf(lane);
        LinePtr best, any;
        for (const auto &line : std::as_const(lines)) {
            if (!any || line->running < any->running)
                any = line;
            if (!besides.contains(line) && !isStuck(line, host) && (!best || line->running < best->running))
                best = line;
        }
        if (best && (best->running == 0 || lines.size() >= usual(lane)))
            return best;
        if (!best && any && lines.size() >= usual(lane) + 2)
            return any;
        auto line = std::make_shared<Line>();
        line->manager = new QNetworkAccessManager;
        // The jar lives on another thread, so it stays its own.
        line->manager->setCookieJar(&CookieJar::shared());
        line->manager->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
        line->manager->setAutoDeleteReplies(false);
        line->age.start();
        lines.append(line);
        return line;
    }

    void start(const ExchangePtr &exchange) {
        QList<LinePtr> tried;
        for (const auto &attempt : std::as_const(exchange->attempts))
            tried.append(attempt->line);
        const auto attempt = std::make_shared<Attempt>();
        attempt->line = quietest(exchange->lane, exchange->host, tried);
        attempt->since.start();
        auto *manager = attempt->line->manager;
        auto *reply = exchange->method == "GET"    ? manager->get(exchange->request)
                      : exchange->method == "POST" ? manager->post(exchange->request, exchange->body)
                                                   : manager->sendCustomRequest(exchange->request, exchange->method, exchange->body);
        attempt->reply = reply;
        ++attempt->line->running;
        ++exchange->asked;
        exchange->attempts.append(attempt);
        connect(reply, &QNetworkReply::requestSent, reply, [attempt] {
            if (attempt->sent < 0)
                attempt->sent = attempt->last = attempt->since.elapsed();
        });
        connect(reply, &QNetworkReply::metaDataChanged, reply, [attempt] {
            if (attempt->first < 0)
                attempt->first = attempt->last = attempt->since.elapsed();
        });
        connect(reply, &QNetworkReply::downloadProgress, reply, [this, attempt, exchange](qint64 received, qint64 total) {
            if (received > attempt->received)
                attempt->last = attempt->since.elapsed();
            attempt->received = received;
            attempt->total = total;
            if (received <= exchange->maxBytes || exchange->over)
                return;
            exchange->tooLarge = true;
            settle(exchange, {}, QNetworkReply::NoError, {});
        });
        connect(reply, &QNetworkReply::finished, this, [this, exchange, attempt] { finish(exchange, attempt); });
    }

    // Whether a request is likely to come sooner asked again. Each limit is
    // longer while asking a site again has not helped: it is slow, or the
    // network is, not a connection stuck.
    bool isLate(const Exchange &exchange, const Attempt &attempt) const {
        const double patience = m_patience.value(exchange.host, 1);
        const auto over = [patience](qint64 ms, qint64 limit) { return ms > qint64(limit * patience); };
        const auto now = attempt.since.elapsed();
        if (attempt.sent < 0)
            return over(now, 900);
        const bool picture = exchange.lane == Lane::Images;
        // Everything asked of a site goes over one connection: what else is
        // on a stuck one is stuck too.
        if (picture && isStuck(attempt.line, exchange.host) && now - attempt.last > 250)
            return true;
        const auto typical = m_answers.value(exchange.host, -1);
        if (attempt.first < 0) {
            if (!exchange.repeatable)
                return false;
            return over(now - attempt.sent, typical < 0 ? 2000 : std::clamp<qint64>(typical * 5 + 200, 400, 3000));
        }
        // (A page may be written as it is sent.)
        if (over(now - attempt.last, !picture ? 2000 : typical < 0 ? 700 : std::clamp<qint64>(typical * 5 + 200, 400, 700)))
            return true;
        // Coming, but at a crawl where others do not.
        const auto spent = now - attempt.first;
        if (!picture || m_speed <= 0 || attempt.total <= 0 || attempt.received <= 0 || !over(spent, 1200))
            return false;
        const double speed = double(attempt.received) / spent;
        return speed * 6 < m_speed && double(attempt.total - attempt.received) / speed > 1500;
    }

    void look() {
        const auto running = m_running;
        for (const auto &exchange : running) {
            if (exchange->over)
                continue;
            if (exchange->since.elapsed() > exchange->timeoutMs + 5000) {
                exchange->timedOut = true;
                const auto line = exchange->attempts.isEmpty() ? LinePtr() : exchange->attempts.constFirst()->line;
                settle(exchange, {}, QNetworkReply::OperationCanceledError, {});
                renewIfLost(line);
                continue;
            }
            if (exchange->attempts.isEmpty() || !isLate(*exchange, *exchange->attempts.constLast()))
                continue;
            const auto line = exchange->attempts.constLast()->line;
            line->stuck.insert(exchange->host, m_clock.elapsed());
            if (exchange->asked < 3 && (exchange->repeatable || exchange->method == "GET"))
                start(exchange);
        }
    }

    void finish(const ExchangePtr &exchange, const AttemptPtr &attempt) {
        auto *reply = attempt->reply;
        const auto line = attempt->line;
        exchange->attempts.removeOne(attempt);
        --line->running;
        reply->deleteLater();
        if (m_ended)
            return;
        const auto error = reply->error();
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const bool lost = !exchange->over && !exchange->left &&
                          (error == QNetworkReply::OperationCanceledError || error == QNetworkReply::TimeoutError ||
                           error == QNetworkReply::RemoteHostClosedError || error == QNetworkReply::TemporaryNetworkFailureError ||
                           error == QNetworkReply::NetworkSessionFailedError || error == QNetworkReply::UnknownNetworkError);
        if (exchange->addressBound && status == 403 && !exchange->over && !exchange->left && exchange->asked < 3) {
            line->stuck.insert(exchange->host, m_clock.elapsed());
            if (exchange->attempts.isEmpty())
                start(exchange);
        }
        // While another is on its way, one that failed is only let go.
        else if (!exchange->over && (exchange->attempts.isEmpty() || (status > 0 && status != 429 && status < 500 && !lost))) {
            Response response;
            response.status = status;
            response.contentType = reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().toLower();
            response.finalUrl = reply->url();
            response.headers = reply->rawHeaderPairs();
            response.body = reply->readAll();
            if (!lost && status > 0)
                learn(*exchange, *attempt, response.body.size());
#ifdef SCANCORE_TEST_HOOKS
            qInfo() << "LAB net" << exchange->host << exchange->since.elapsed() << "ms sent" << attempt->sent << "first" << attempt->first
                    << "bytes" << response.body.size() << "status" << status << "asked" << exchange->asked;
#endif
            settle(exchange, std::move(response), error, reply->errorString());
        }
        if (line->retired)
            retire(line);
        else if (lost && status == 0)
            renewIfLost(line);
        tidy(exchange->lane);
    }

    // What came goes to whoever asked, and the rest of its requests end.
    void settle(const ExchangePtr &exchange, Response response, QNetworkReply::NetworkError error, const QString &errorText) {
        {
            std::lock_guard lock(exchange->mutex);
            exchange->response = std::move(response);
            exchange->error = error;
            exchange->errorText = errorText;
            exchange->done = true;
        }
        exchange->arrived.notify_all();
        end(exchange);
    }
    void end(const ExchangePtr &exchange) {
        exchange->over = true;
        m_running.removeOne(exchange);
        if (m_running.isEmpty() && m_watch)
            m_watch->stop();
        const auto attempts = exchange->attempts;
        for (const auto &attempt : attempts)
            attempt->reply->abort();
    }

    // How soon a site answers and how fast pictures come, and whether asking
    // again helped.
    void learn(const Exchange &exchange, const Attempt &attempt, qint64 bytes) {
        attempt.line->stuck.remove(exchange.host);
        if (attempt.sent >= 0 && attempt.first >= attempt.sent) {
            if (m_answers.size() > 200)
                m_answers.clear();
            const auto took = attempt.first - attempt.sent;
            const auto it = m_answers.find(exchange.host);
            if (it == m_answers.end())
                m_answers.insert(exchange.host, took);
            else
                *it = (*it * 3 + took) / 4;
        }
        if (const auto spent = attempt.since.elapsed() - attempt.first; exchange.lane == Lane::Images && attempt.first >= 0 && bytes > 30000) {
            const double speed = double(bytes) / std::max<qint64>(spent, 5);
            m_speed = m_speed <= 0 ? speed : (m_speed * 3 + speed) / 4;
        }
        // (Several are asked again at once: that counts once.)
        if (exchange.asked > 1 && m_clock.elapsed() - m_judged > 1000) {
            m_judged = m_clock.elapsed();
            const bool helped = attempt.since.elapsed() + 50 < exchange.since.elapsed();
            if (m_patience.size() > 200)
                m_patience.clear();
            const double patience = m_patience.value(exchange.host, 1);
            m_patience.insert(exchange.host, helped ? std::max(1.0, patience * 0.7) : std::min(4.0, patience * 1.5));
        }
    }

    // The next goes over a new one. (A site that never answers would have
    // them all made again each time.)
    void renewIfLost(const LinePtr &line) {
        if (line && !line->retired && line->age.elapsed() > 20000)
            retire(line);
    }
    // Those made while others were stuck go again once idle, stuck ones first.
    void tidy(Lane lane) {
        auto &lines = linesOf(lane);
        while (lines.size() > usual(lane)) {
            LinePtr idle;
            for (const auto &line : std::as_const(lines))
                if (line->running == 0 && (!idle || (idle->stuck.isEmpty() && !line->stuck.isEmpty())))
                    idle = line;
            if (!idle)
                return;
            retire(idle);
        }
    }
    // Takes no more requests, and goes with its last.
    void retire(const LinePtr &line) {
        line->retired = true;
        m_pages.removeOne(line);
        m_images.removeOne(line);
        if (line->running == 0 && line->manager)
            std::exchange(line->manager, nullptr)->deleteLater();
    }
    void renewAll() {
        const auto lines = m_pages + m_images;
        for (const auto &line : lines)
            retire(line);
        m_warmed.clear();
        m_answers.clear();
        m_speed = 0;
        m_patience.clear();
    }

    static inline std::mutex s_mutex;
    static inline std::atomic_bool s_closed = false;
    static inline Connections *s_instance = nullptr;
    QThread *m_thread;
    QElapsedTimer m_clock;
    // The connections' thread's.
    QList<LinePtr> m_pages;
    QList<LinePtr> m_images;
    QList<ExchangePtr> m_running;
    QTimer *m_watch = nullptr;
    // Each site's usual time to answer (ms), how much longer than usual is
    // waited before asking it again, and when a connection was last opened
    // ahead; and pictures' usual speed (bytes a ms).
    QHash<QString, qint64> m_answers;
    QHash<QString, double> m_patience;
    QHash<QString, qint64> m_warmed;
    double m_speed = 0;
    qint64 m_judged = -1000;
    bool m_ended = false;
};

// The interface's own thread's, for the odd request made there (it goes on
// handling events meanwhile).
QNetworkAccessManager &manager() {
    // One per thread, deleted as its thread finishes. Not a thread_local:
    // Windows runs those destructors while holding the loader lock, and a
    // manager's destructor waits up to 5 s for its own network thread,
    // which cannot end while that lock is held. Every worker leaving the
    // pool (60 s idle, or at quit) then held the lock for 5 s, one after
    // another: quitting took minutes (the in-app update's installer gave
    // up on SCANCORE) and anything waiting on a thread to end, the
    // interface included, waited too. QThreadStorage deletes it before.
    static QThreadStorage<QNetworkAccessManager *> managers;
    if (!managers.hasLocalData()) {
        auto *nam = new QNetworkAccessManager;
        // The jar lives on the main thread (created at startup), so managers
        // on worker threads use it without taking ownership.
        nam->setCookieJar(&CookieJar::shared());
        nam->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
        nam->setAutoDeleteReplies(false);
        managers.setLocalData(nam);
    }
    return *managers.localData();
}

QList<QPointer<QNetworkAccessManager>> &appManagers() {
    static QList<QPointer<QNetworkAccessManager>> all;
    return all;
}

struct Slot {
    Lane lane;
    QString host;
    bool held = false;
    ~Slot() {
        if (held)
            limiter(lane).release(host);
    }
};

} // namespace

CancelScope::CancelScope(CancelFlag flag) : m_previous(t_cancel) { t_cancel = std::move(flag); }
CancelScope::~CancelScope() { t_cancel = m_previous; }
bool CancelScope::cancelled() { return g_shutdown.load() || (t_cancel && t_cancel->load()); }
void CancelScope::cancelAll() { g_shutdown.store(true); }

QNetworkAccessManager *appManager(QObject *parent) {
    auto *manager = new QNetworkAccessManager(parent);
    appManagers().append(manager);
    return manager;
}

void renewConnections() { Connections::renew(); }

void closeConnections() {
    Connections::close();
    // Ends the manager's own thread, and waits for it.
    for (const auto &manager : std::as_const(appManagers()))
        if (manager)
            manager->clearConnectionCache();
}

CancelFlag CancelScope::current() { return t_cancel; }

QJsonDocument Response::json() const {
    QJsonParseError error{};
    auto doc = QJsonDocument::fromJson(body, &error);
    if (error.error != QJsonParseError::NoError) {
        if (isHtml() || body.trimmed().startsWith('<'))
            throw Error(isChallenge()    ? QObject::tr("The site asked for a browser check.")
                        : status >= 500 ? QObject::tr("The site is down right now. Try again in a while.")
                                        : QObject::tr("The site returned a web page instead of data."),
                        status,
                        isChallenge() ? QStringLiteral("%1://%2/").arg(finalUrl.scheme(), finalUrl.host()) : QString());
        throw Error(QObject::tr("The site returned data SCANCORE could not read."), status);
    }
    return doc;
}

QByteArray Response::header(const QByteArray &name) const {
    for (const auto &[key, value] : headers)
        if (key.compare(name, Qt::CaseInsensitive) == 0)
            return value;
    return {};
}

bool Response::isChallenge() const {
    if (!(status == 403 || status == 503 || status == 429 || isHtml()))
        return false;
    static const QRegularExpression title(
        QStringLiteral(R"(<title[^>]*>\s*(Just a moment|Attention Required|Access denied|DDoS-Guard))"),
        QRegularExpression::CaseInsensitiveOption);
    const auto head = QString::fromUtf8(body.left(8192));
    if (title.match(head).hasMatch())
        return true;
    // Cloudflare adds its challenge-platform script to ordinary pages too, so
    // it only marks a check on a refused request.
    const bool refused = status == 403 || status == 503 || status == 429;
    return refused && (head.contains(QLatin1String("cf-mitigated")) || head.contains(QLatin1String("challenge-platform")));
}

QByteArray Http::chromeUserAgent(int major) {
#if defined(Q_OS_WIN)
    const char *platform = "Windows NT 10.0; Win64; x64";
#elif defined(Q_OS_MACOS)
    const char *platform = "Macintosh; Intel Mac OS X 10_15_7";
#else
    // What Chrome sends on every Linux, whatever the processor.
    const char *platform = "X11; Linux x86_64";
#endif
    return QByteArray("Mozilla/5.0 (") + platform + ") AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + QByteArray::number(major) +
           ".0.0.0 Safari/537.36";
}

void Http::setUserAgent(const QByteArray &ua) {
    std::lock_guard lock(g_uaMutex);
    g_userAgent = ua;
}

QByteArray Http::userAgent() {
    std::lock_guard lock(g_uaMutex);
    return g_userAgent;
}

void Http::setCheckAgent(std::function<QByteArray()> find) {
    std::lock_guard lock(g_uaMutex);
    g_findCheckAgent = std::move(find);
    g_checkAgent.clear();
}

QByteArray Http::checkAgent() {
    std::lock_guard lock(g_uaMutex);
    if (g_findCheckAgent) {
        g_checkAgent = g_findCheckAgent();
        g_findCheckAgent = nullptr;
    }
    return g_checkAgent.isEmpty() ? g_userAgent : g_checkAgent;
}

bool Http::passedCheck(const QUrl &url) {
    const auto cookies = CookieJar::shared().cookiesForUrl(url);
    return std::any_of(cookies.begin(), cookies.end(), [](const QNetworkCookie &c) { return c.name() == "cf_clearance"; });
}

bool Http::tested() { return g_hasTestHandler; }

void Http::setTestHandler(TestHandler handler) {
    std::lock_guard lock(g_testMutex);
    g_testHandler = std::move(handler);
    g_hasTestHandler = bool(g_testHandler);
}

namespace {

// A network failure worth one more try: the connection dropped or the
// network blinked, as opposed to a bad address or a refusal.
struct LookupError : Error {
    using Error::Error;
};

struct TransientError : Error {
    using Error::Error;
};

Response settled(const Request &request, const QString &host, Response response, QNetworkReply::NetworkError error, const QString &errorText,
                 bool timedOut) {
    // Stopped partway: a part of a picture is not the picture.
    const bool stopped = timedOut || error == QNetworkReply::OperationCanceledError || error == QNetworkReply::TimeoutError ||
                         (error == QNetworkReply::RemoteHostClosedError && request.lane == Lane::Images);
    if (response.status == 0 || (stopped && response.ok())) {
        if (timedOut || error == QNetworkReply::OperationCanceledError || error == QNetworkReply::TimeoutError)
            throw Error(QObject::tr("%1 took too long to respond.").arg(host), 504);
        if (error == QNetworkReply::HostNotFoundError) {
            const auto problem = QObject::tr("Could not resolve %1. Check DNS or try another network.").arg(response.finalUrl.host());
            if (response.finalUrl != request.url) throw Error(problem, 502);
            throw LookupError(problem, 502);
        }
        if (error == QNetworkReply::SslHandshakeFailedError)
            throw Error(QObject::tr("Secure connection to %1 failed.").arg(host), 502);
        const auto message = QObject::tr("Could not reach %1 (%2).").arg(host, errorText);
        // (The last two: a shared connection the site had just ended.)
        if (error == QNetworkReply::RemoteHostClosedError || error == QNetworkReply::TemporaryNetworkFailureError ||
            error == QNetworkReply::NetworkSessionFailedError || error == QNetworkReply::UnknownNetworkError ||
            error == QNetworkReply::ProxyConnectionClosedError || error == QNetworkReply::ContentReSendError ||
            error == QNetworkReply::ProtocolFailure)
            throw TransientError(message, 502);
        throw Error(message, 502);
    }
    return response;
}

// GitHub's files (extension repositories, SCANCORE's own downloads) are on
// four addresses. Where a network cannot reach the first of them, Qt stays
// with it for 30 seconds, longer than these requests last, and Android gives
// the same first one every time: extensions could not be installed there.
bool onGitHub(const QUrl &url) {
    const auto host = url.host().toLower();
    return url.scheme() == QLatin1String("https") && url.port(443) == 443 &&
           (host.endsWith(QLatin1String(".githubusercontent.com")) || host.endsWith(QLatin1String(".github.io")));
}

struct Detours {
    struct Known {
        QHostAddress address;
        QDeadlineTimer until;
    };
    std::mutex mutex;
    QHash<QString, Known> known;
};
Detours &detours() {
    static auto *all = new Detours;
    return *all;
}

// Null for the usual way. Asked on the worker threads only: it may take a
// moment, once every few minutes for a host.
QHostAddress detourFor(const QString &host) {
    auto &all = detours();
    std::lock_guard lock(all.mutex);
    if (const auto it = all.known.constFind(host); it != all.known.cend() && !it->until.hasExpired())
        return it->address;
    const auto address = Http::answering(QHostInfo::fromName(host).addresses(), 443);
    all.known.insert(host, {address, QDeadlineTimer(std::chrono::minutes(5))});
    return address;
}
void forgetDetour(const QString &host) {
    auto &all = detours();
    std::lock_guard lock(all.mutex);
    all.known.remove(host);
}

Response sendOnce(const Request &request) {
    if (request.url.scheme() != QLatin1String("https") && request.url.scheme() != QLatin1String("http"))
        throw Error(QStringLiteral("Unsupported address: %1").arg(request.url.toString()));
    if (CancelScope::cancelled())
        throw Error(QStringLiteral("Cancelled"), 499);
    if (g_hasTestHandler) {
        Http::TestHandler handler;
        {
            std::lock_guard lock(g_testMutex);
            handler = g_testHandler;
        }
        if (handler)
            if (auto answer = handler(request)) {
                if (answer->finalUrl.isEmpty())
                    answer->finalUrl = request.url;
                return *answer;
            }
    }

    Slot slot{request.lane, request.url.host().toLower()};
    slot.held = limiter(request.lane).acquire(slot.host);
    if (!slot.held)
        throw Error(QStringLiteral("Cancelled"), 499);

    QNetworkRequest req(request.url);
    req.setHeader(QNetworkRequest::UserAgentHeader, Http::passedCheck(request.url) ? Http::checkAgent() : Http::userAgent());
    // Covers come from extensions and plugins too: one pointing at SCANCORE's
    // own site gets no session.
    if (request.ownCookies || (request.lane == Lane::Images && CookieJar::isProtected(request.url))) {
        req.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        req.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    }
    req.setAttribute(QNetworkRequest::Http2AllowedAttribute, true);
    // A guarded request's redirects come back here, each to be asked first.
    if (request.guard)
        req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    req.setTransferTimeout(request.timeoutMs);
    for (const auto &[name, value] : request.headers) {
        if (name.compare("User-Agent", Qt::CaseInsensitive) == 0)
            req.setHeader(QNetworkRequest::UserAgentHeader, value);
        else
            req.setRawHeader(name, value);
    }

    if (const auto *app = QCoreApplication::instance(); app && QThread::currentThread() != app->thread()) {
        const auto detour = onGitHub(request.url) ? detourFor(slot.host) : QHostAddress();
        if (!detour.isNull()) {
            // To that address, still as the site itself: its name in the
            // request, and its certificate the one that counts.
            auto direct = request.url;
            direct.setHost(detour.toString());
            req.setUrl(direct);
            req.setPeerVerifyName(slot.host);
            req.setRawHeader("Host", slot.host.toLatin1());
            req.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
            req.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
        }
        auto *connections = Connections::get();
        if (!connections)
            throw Error(QStringLiteral("Cancelled"), 499);
        const auto exchange = std::make_shared<Exchange>();
        connections->ask(exchange, req, request);
        std::unique_lock lock(exchange->mutex);
        while (!exchange->done) {
            exchange->arrived.wait_for(lock, std::chrono::milliseconds(40));
            if (!exchange->done && (CancelScope::cancelled() || Connections::closed())) {
                if (!Connections::closed())
                    connections->leave(exchange);
                throw Error(QStringLiteral("Cancelled"), 499);
            }
        }
        if (exchange->tooLarge)
            throw Error(QStringLiteral("The response from %1 was too large.").arg(slot.host), 502);
        if (!detour.isNull()) {
            exchange->response.finalUrl = request.url;
            if (exchange->response.status == 0)
                forgetDetour(slot.host);
        }
        return settled(request, slot.host, std::move(exchange->response), exchange->error, exchange->errorText, exchange->timedOut);
    }

    auto &nam = manager();
    QNetworkReply *reply = nullptr;
    if (request.method == "GET")
        reply = nam.get(req);
    else if (request.method == "POST")
        reply = nam.post(req, request.body);
    else
        reply = nam.sendCustomRequest(req, request.method, request.body);
    std::unique_ptr<QNetworkReply> owner(reply);

    QEventLoop loop;
    bool tooLarge = false;
    bool cancelled = false;
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    QObject::connect(reply, &QNetworkReply::downloadProgress, &loop, [&](qint64 received, qint64) {
        if (received > request.maxBytes) {
            tooLarge = true;
            reply->abort();
        }
    });
    QTimer poll;
    poll.setInterval(40);
    QObject::connect(&poll, &QTimer::timeout, &loop, [&] {
        if (CancelScope::cancelled()) {
            cancelled = true;
            reply->abort();
        }
    });
    poll.start();
    QTimer deadline;
    deadline.setSingleShot(true);
    bool timedOut = false;
    QObject::connect(&deadline, &QTimer::timeout, &loop, [&] {
        timedOut = true;
        reply->abort();
    });
    deadline.start(request.timeoutMs + 5000);
    if (!reply->isFinished())
        loop.exec(QEventLoop::ExcludeUserInputEvents);

    if (cancelled)
        throw Error(QStringLiteral("Cancelled"), 499);
    if (tooLarge)
        throw Error(QStringLiteral("The response from %1 was too large.").arg(slot.host), 502);

    Response response;
    response.status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    response.contentType = reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().toLower();
    response.finalUrl = reply->url();
    response.headers = reply->rawHeaderPairs();
    response.body = reply->readAll();
    return settled(request, slot.host, std::move(response), reply->error(), reply->errorString(), timedOut);
}

bool waitBeforeRetry(qint64 ms = 400) {
    for (qint64 waited = 0; waited < ms; waited += 50) {
        if (CancelScope::cancelled())
            return false;
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    return !CancelScope::cancelled();
}

// The longest server-requested delay worth waiting for before one retry.
// A longer one fails at once, as before.
constexpr qint64 kMaxRetryAfterMs = 8000;

} // namespace

qint64 Http::retryAfterMs(const Response &response, const QDateTime &now) {
    const auto value = response.header("Retry-After").trimmed();
    if (value.isEmpty())
        return -1;
    bool number = false;
    const auto seconds = value.toLongLong(&number);
    if (number)
        return seconds < 0 || seconds > 86400 ? -1 : seconds * 1000;
    // An HTTP date: "Wed, 21 Oct 2026 07:28:00 GMT".
    auto text = QString::fromLatin1(value);
    if (text.endsWith(QLatin1String(" GMT")))
        text = text.chopped(4) + QStringLiteral(" +0000");
    const auto at = QDateTime::fromString(text, Qt::RFC2822Date);
    if (!at.isValid())
        return -1;
    return std::max<qint64>(0, now.msecsTo(at));
}

namespace {

// GETs are retried once after a dropped connection or a passing gateway
// error, which otherwise surface as a failed page that works on Try again.
// A 429 or 503 naming a short delay (Retry-After) is retried after it.
Response sendRetrying(const Request &request) {
    const bool idempotent = request.method == "GET";
    try {
        auto response = sendOnce(request);
        if (!idempotent || response.isChallenge())
            return response;
        const auto delay = response.status == 429 || response.status == 503
                               ? Http::retryAfterMs(response, QDateTime::currentDateTimeUtc())
                               : -1;
        if (delay > kMaxRetryAfterMs)
            return response;
        const bool gateway = response.status == 502 || response.status == 503 || response.status == 504;
        if ((delay < 0 && !gateway) || !waitBeforeRetry(std::max<qint64>(delay, 400)))
            return response;
    } catch (const LookupError &) {
        // A lookup can race a network change as a phone wakes up. There
        // was no connection yet, so an unredirected POST is safe to retry.
        if (!waitBeforeRetry(900))
            throw;
    } catch (const TransientError &) {
        if (!idempotent || !waitBeforeRetry())
            throw;
    }
    return sendOnce(request);
}

QHostAddress subnet(const char *text, int &length) {
    const auto [address, bits] = QHostAddress::parseSubnet(QString::fromLatin1(text));
    length = bits;
    return address;
}

} // namespace

bool Http::isLocalAddress(const QHostAddress &given) {
    QHostAddress address = given;
    bool v4 = false;
    // IPv4 written inside IPv6 (::ffff:127.0.0.1) is that IPv4 address.
    if (const quint32 ipv4 = address.toIPv4Address(&v4); v4)
        address = QHostAddress(ipv4);
    if (address.isNull() || address.isLoopback() || address.isLinkLocal() || address.isMulticast() ||
        address.isBroadcast() || address.isUniqueLocalUnicast() || address.isSiteLocal())
        return true;
    static const char *const kNetworks[] = {
        "0.0.0.0/8",     "10.0.0.0/8",     "100.64.0.0/10", "127.0.0.0/8", "169.254.0.0/16", "172.16.0.0/12",
        "192.0.0.0/24",  "192.168.0.0/16", "198.18.0.0/15", "224.0.0.0/4", "240.0.0.0/4",
        "::/128",        "::1/128",        "fc00::/7",      "fe80::/10",
        // NAT64, 6to4 and Teredo carry IPv4 addresses (any of the above).
        "64:ff9b::/96",  "2002::/16",      "2001::/32",
    };
    for (const auto *network : kNetworks) {
        int length = 0;
        const auto base = subnet(network, length);
        if (address.protocol() == base.protocol() && address.isInSubnet(base, length))
            return true;
    }
    return false;
}

namespace {

// Redirects followed by hand: a guarded request's, so the guard sees each
// address, and those of a request carrying credentials, so they stay with
// their origin. As Qt's own policy, never from https down to http. `strict`
// (guarded requests): only representation and transfer preferences go on
// to another origin; otherwise only credentials are dropped.
Response sendGuarded(const Request &request, bool strict) {
    if (const auto refused = request.guard(request.url); !refused.isEmpty())
        throw Error(refused, 403);
    Request hop = request;
    for (int redirects = 0;; ++redirects) {
        auto response = sendRetrying(hop);
        const int status = response.status;
        const auto location = response.header("Location");
        if ((status != 301 && status != 302 && status != 303 && status != 307 && status != 308) || location.isEmpty())
            return response;
        if (redirects == 10)
            throw Error(QStringLiteral("%1 redirected too many times.").arg(request.url.host()), 502);
        const auto next = hop.url.resolved(QUrl::fromEncoded(location));
        if (hop.url.scheme() == QLatin1String("https") && next.scheme() != QLatin1String("https"))
            throw Error(QStringLiteral("%1 redirected to an insecure address.").arg(hop.url.host()), 502);
        if (const auto refused = request.guard(next); !refused.isEmpty())
            throw Error(refused, 403);
        // A permitted destination can still belong to a different origin.
        const auto port = [](const QUrl &url) { return url.port(url.scheme() == QLatin1String("https") ? 443 : 80); };
        if (next.scheme() != hop.url.scheme() || next.host() != hop.url.host() || port(next) != port(hop.url)) {
            hop.headers.removeIf([strict](const auto &header) {
                if (!strict)
                    return Http::isCredentialHeader(header.first);
                const auto name = header.first.toLower();
                return name != "accept" && name != "accept-language" && name != "accept-encoding"
                    && name != "content-type" && name != "range" && name != "user-agent";
            });
        }
        // As browsers: 303 (and 301/302 after a POST) go on as a GET.
        if (status == 303 || ((status == 301 || status == 302) && hop.method == "POST")) {
            hop.method = "GET";
            hop.body.clear();
            hop.headers.removeIf([](const auto &header) { return header.first.compare("Content-Type", Qt::CaseInsensitive) == 0; });
        }
        hop.url = next;
    }
}

} // namespace

QHostAddress Http::answering(const QList<QHostAddress> &addresses, quint16 port, int patienceMs) {
    if (addresses.size() < 2)
        return {};
    for (qsizetype i = 0; i < std::min<qsizetype>(addresses.size(), 6); ++i) {
        QTcpSocket socket;
        socket.setProxy(QNetworkProxy::NoProxy);
        socket.connectToHost(addresses.at(i), port);
        if (socket.waitForConnected(patienceMs)) {
            socket.abort();
            return i == 0 ? QHostAddress() : addresses.at(i);
        }
        if (CancelScope::cancelled())
            break;
    }
    return {};
}

bool Http::isCredentialHeader(const QByteArray &name) {
    const auto lower = name.trimmed().toLower();
    if (lower == "authorization" || lower == "proxy-authorization" || lower == "cookie")
        return true;
    for (const char *part : {"token", "secret", "password", "api-key", "apikey", "api_key", "session", "auth", "signature"})
        if (lower.contains(part))
            return true;
    return false;
}

Response Http::send(const Request &request) {
    if (request.guard)
        return sendGuarded(request, true);
    const bool credentials = std::any_of(request.headers.begin(), request.headers.end(),
                                         [](const auto &header) { return Http::isCredentialHeader(header.first); });
    // (GitHub's too: its downloads go on to another host of its own.)
    if (!credentials && !onGitHub(request.url) && request.url.host() != QLatin1String("github.com"))
        return sendRetrying(request);
    // Followed here rather than by Qt, so each hop is checked for credentials
    // whatever Qt itself would forward.
    Request scoped = request;
    scoped.guard = [](const QUrl &) { return QString(); };
    return sendGuarded(scoped, false);
}

Response Http::get(const QUrl &url, const Headers &headers, int timeoutMs, bool repeatable) {
    Request request;
    request.url = url;
    request.headers = headers;
    request.timeoutMs = timeoutMs;
    request.repeatable = repeatable;
    return send(request);
}

void Http::expectPictures(const QString &host) {
    if (g_hasTestHandler || g_shutdown)
        return;
    if (auto *connections = Connections::get())
        connections->warm(host);
}

Response Http::postForm(const QUrl &url, const QList<QPair<QString, QString>> &form, const Headers &headers) {
    Request request;
    request.url = url;
    request.method = "POST";
    request.headers = headers;
    request.headers.append(QPair<QByteArray, QByteArray>("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8"));
    QByteArrayList pairs;
    for (const auto &[key, value] : form)
        pairs.append(QUrl::toPercentEncoding(key) + '=' + QUrl::toPercentEncoding(value));
    request.body = pairs.join('&');
    return send(request);
}

Response Http::postJson(const QUrl &url, const QByteArray &json, const Headers &headers, bool repeatable) {
    Request request;
    request.repeatable = repeatable;
    request.url = url;
    request.method = "POST";
    request.headers = headers;
    request.headers.append(QPair<QByteArray, QByteArray>("Content-Type", "application/json"));
    request.body = json;
    return send(request);
}

Response Http::getOk(const QUrl &url, const Headers &headers, int timeoutMs) {
    auto response = get(url, headers, timeoutMs);
    if (response.isChallenge())
        throw Error(QStringLiteral("%1 asked for a browser check. Open it once in SCANCORE to pass it.").arg(url.host()),
                    403, QStringLiteral("%1://%2/").arg(url.scheme(), url.host()));
    if (!response.ok())
        throw Error((response.status >= 500 ? QObject::tr("%1 is unavailable right now (%2).") : QStringLiteral("%1 responded with HTTP %2."))
                        .arg(url.host()).arg(response.status),
                    response.status);
    return response;
}

QJsonDocument Http::getJson(const QUrl &url, const Headers &headers, int timeoutMs) {
    Headers all = headers;
    bool hasAccept = false;
    for (const auto &h : headers)
        hasAccept |= h.first.compare("Accept", Qt::CaseInsensitive) == 0;
    if (!hasAccept)
        all.append(QPair<QByteArray, QByteArray>("Accept", "application/json, text/plain, */*"));
    const auto response = getOk(url, all, timeoutMs);
    // A body cut off in transit is not JSON but is not a web page either;
    // fetching it again usually works.
    QJsonParseError error{};
    auto doc = QJsonDocument::fromJson(response.body, &error);
    if (error.error == QJsonParseError::NoError)
        return doc;
    if (response.isHtml() || response.body.trimmed().startsWith('<') || !waitBeforeRetry())
        return response.json();
    return getOk(url, all, timeoutMs).json();
}

QUrl withQuery(QUrl url, std::initializer_list<QPair<QString, QString>> params) {
    QUrlQuery query(url);
    for (const auto &[key, value] : params)
        query.addQueryItem(key, QString::fromUtf8(QUrl::toPercentEncoding(value)));
    url.setQuery(query);
    return url;
}

bool hostMatches(const QString &host, const QString &allowed) {
    const auto h = host.toLower();
    return h == allowed || h.endsWith(QLatin1Char('.') + allowed);
}

} // namespace sc
