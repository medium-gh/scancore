#include "Swarm.h"

#include "Cookies.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QObject>
#include <QSaveFile>
#include <QThread>
#include <QTimer>

#include <algorithm>
#include <atomic>
#include <exception>
#include <limits>
#include <memory>
#include <vector>

#ifdef Q_OS_WIN
#include <io.h>
#include <qt_windows.h>
#include <winioctl.h>
#endif

namespace sc::swarm {

namespace {

#if defined(Q_OS_ANDROID) || defined(Q_OS_IOS)
constexpr int kMost = 12;
#else
constexpr int kMost = 16;
#endif
constexpr int kGentle = 2;
constexpr qint64 kKb = 1024, kMb = 1024 * kKb;
// What is new begins with this many: a site's protection takes many at once
// for an attack, and then answers none of them for minutes.
constexpr int kFirstOfFile = 2, kFirstOfParts = 4;
// Connections are opened one after another, this far apart.
constexpr qint64 kApartMs = 90;
// Silent for this long, a connection is stuck: another asks for its piece.
constexpr qint64 kStuckMs = 8000, kNoAnswerMs = 30000;
// Nothing from any of several for this long: they are too many for the site,
// and one alone goes on.
constexpr qint64 kTooManyMs = 5000;
// Nothing from anywhere for this long: the network is gone.
constexpr qint64 kGoneMs = 60000;
// Not one answer since the start: nobody is there.
constexpr qint64 kNobodyMs = 120000;

std::atomic_bool g_gentle = false;

// What all downloads may take together: filled as time goes by, up to half a
// second's worth, and taken from by whatever comes in (which can leave it in
// debt).
std::atomic<qint64> g_limit = 0;
QMutex g_shareLock;
double g_share = 0;
QElapsedTimer g_shareSince;

qint64 share(qint64 wanted, bool here) {
    const qint64 limit = g_limit;
    if (limit <= 0)
        return wanted;
    QMutexLocker lock(&g_shareLock);
    if (!g_shareSince.isValid())
        g_shareSince.start();
    g_share = std::min(limit / 2.0, g_share + g_shareSince.nsecsElapsed() / 1e9 * double(limit));
    g_shareSince.restart();
    // (Here already: only counted.)
    const auto given = here ? wanted : std::clamp<qint64>(qint64(g_share), 0, wanted);
    g_share -= double(given);
    return given;
}
// How much of an answer waits unread: with a limit little, so that the
// server is told to wait.
qint64 waitingRoom() { return g_limit > 0 ? std::max<qint64>(64 * kKb, g_limit / 4) : 0; }

// What worked at a site, for the next download from it.
QMutex g_knownLock;
QHash<QString, int> g_known;
int knownPace(const QString &host, int first) {
    QMutexLocker lock(&g_knownLock);
    return std::clamp(g_known.value(host, first), 1, 12);
}
void keepPace(const QString &host, int target) {
    QMutexLocker lock(&g_knownLock);
    if (g_known.size() > 200)
        g_known.clear();
    g_known.insert(host, target);
}

// (Another port is another server.)
QString siteOf(const QUrl &url) { return url.host().toLower() + (url.port() < 0 ? QString() : QLatin1Char(':') + QString::number(url.port())); }

Error stoppedError() { return Error(QStringLiteral("Cancelled"), 499); }
Error answered(int status) { return Error(QObject::tr("The video server answered %1.").arg(status), status); }

// The requests and their connections; what is asked for is up to what
// derives from it.
class Crew {
public:
    Crew(const QUrl &url, int first) : m_pace(kMost, knownPace(siteOf(url), first)), m_host(url.host()), m_site(siteOf(url)) {}
    virtual ~Crew() = default;

    void run() {
        QTimer ticks;
        QObject::connect(&ticks, &QTimer::timeout, &m_loop, [this] { guarded([this] { tick(); }); });
        ticks.start(100);
        m_clock.start();
        guarded([this] { fill(); });
        if (!m_over)
            m_loop.exec(QEventLoop::ExcludeUserInputEvents);
        ticks.stop();
        guarded([this] { closing(); });
        for (auto &hand : m_hands)
            drop(*hand);
        m_hands.clear();
        // (What did not work is as good to know.)
        keepPace(m_site, m_pace.target());
        if (m_problem)
            std::rethrow_exception(m_problem);
    }

protected:
    // One connection and what it is on.
    struct Hand {
        std::unique_ptr<QNetworkAccessManager> line;
        QNetworkReply *reply = nullptr;
        bool headed = false;
        // Its last request came to an end: the connection is there for the next.
        bool warm = false;
        // `got`: what came, `kept`: what of it was new.
        qint64 begun = 0, last = 0, got = 0, kept = 0;
        // A piece of a file: from..to, `at` the next byte to come. Or a part.
        qint64 from = 0, to = -1, at = 0;
        // Its request goes to here, `to` when others took nothing of it.
        qint64 until = -1;
        int part = -1;
        // What came just now.
        QByteArray data;
        qint64 rate() const { return last > begun ? got * 1000 / (last - begun) : 0; }
    };
    using HandPtr = std::shared_ptr<Hand>;

    // The next thing for a free one: true when it was given a request.
    virtual bool give(Hand &hand) = 0;
    // Whether there would be something for one more.
    virtual bool more() const = 0;
    virtual void headed(Hand &) {}
    virtual void came(Hand &hand) = 0;
    // Its reply has ended (still there to look at); `why` is empty when well.
    virtual void ended(Hand &hand, int status, const QString &why) = 0;
    // It went silent.
    virtual void stuck(Hand &hand) = 0;
    // It is let go of, and what it is on is there for another.
    virtual void leave(Hand &hand) = 0;
    virtual void every() {}
    virtual void closing() {}

    void finish() {
        m_over = true;
        m_loop.quit();
    }
    void fail(const Error &error) {
        if (!m_problem)
            m_problem = std::make_exception_ptr(error);
        finish();
    }
    qint64 now() const { return m_clock.elapsed(); }
    int busy() const {
        return int(std::count_if(m_hands.begin(), m_hands.end(), [](const HandPtr &h) { return h->reply != nullptr; }));
    }
    // The longest any took to answer so far; 0 when none has.
    qint64 answer() const { return m_answer; }
    // It has said that it is asked too much: fewer and larger requests.
    bool sparing() const { return m_pushed >= 0; }
    // Whether another connection brings something just now.
    bool othersMove(const Hand &hand) const {
        return std::any_of(m_hands.begin(), m_hands.end(), [&](const HandPtr &h) {
            return h.get() != &hand && h->reply && h->headed && now() - h->last < 3000;
        });
    }
    int moving() const {
        return int(std::count_if(m_hands.begin(), m_hands.end(), [&](const HandPtr &h) { return h->reply && h->headed && now() - h->last < 3000; }));
    }
    void pause(qint64 ms) { m_pausedUntil = std::max(m_pausedUntil, now() + ms); }
    // The server wants fewer at once, or less soon.
    void pushedBack(QNetworkReply *reply) {
        // (Many hung up on at once are one time: that may be the network.)
        if (!reply) {
            pause(400);
            if (m_pushed >= 0 && now() - m_pushed < 300)
                return;
        }
        m_pushed = now();
        // (Those that are let in are how many it takes.)
        m_pace.pushedBack(now(), moving() + 1);
        if (reply) {
            // Whoever goes on asking is locked out altogether by some: each
            // time in a row it is left alone for longer.
            pause(400 << std::min(5, m_refused++));
            Response said;
            said.headers = reply->rawHeaderPairs();
            if (const auto wait = Http::retryAfterMs(said, QDateTime::currentDateTimeUtc()); wait > 0)
                pause(std::min<qint64>(wait, 30000));
        }
    }

    void start(Hand &hand, const QUrl &url, const Headers &headers, const QByteArray &range, bool plain) {
        if (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http"))
            throw Error(QStringLiteral("Unsupported address: %1").arg(url.toString()));
        if (!hand.line) {
            hand.line = std::make_unique<QNetworkAccessManager>();
            // (Which would make it its own on the thread the jar is from.)
            auto *jar = &CookieJar::shared();
            auto *whose = jar->parent();
            hand.line->setCookieJar(jar);
            if (jar->thread() == QThread::currentThread())
                jar->setParent(whose);
            hand.line->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
            hand.line->setAutoDeleteReplies(false);
        }
        QNetworkRequest request(url);
        request.setHeader(QNetworkRequest::UserAgentHeader, Http::passedCheck(url) ? Http::checkAgent() : Http::userAgent());
        // (Qt's HTTP/2 takes all that comes, however full the waiting room.)
        request.setAttribute(QNetworkRequest::Http2AllowedAttribute, g_limit <= 0);
        bool cookies = CookieJar::isProtected(url);
        for (const auto &[name, value] : headers) {
            if (name.compare("User-Agent", Qt::CaseInsensitive) == 0)
                request.setHeader(QNetworkRequest::UserAgentHeader, value);
            else
                request.setRawHeader(name, value);
            cookies |= name.compare("Cookie", Qt::CaseInsensitive) == 0;
        }
        if (cookies) {
            request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
            request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        }
        // Pieces are of the file as it is, not of something packed.
        if (plain)
            request.setRawHeader("Accept-Encoding", "identity");
        if (!range.isEmpty())
            request.setRawHeader("Range", "bytes=" + range);
        request.setTransferTimeout(int(kNoAnswerMs) * 2);
        auto *reply = hand.line->get(request);
        reply->setReadBufferSize(waitingRoom());
        hand.reply = reply;
        hand.headed = false;
        hand.begun = hand.last = now();
        hand.got = hand.kept = 0;
        auto *mine = &hand;
        QObject::connect(reply, &QNetworkReply::metaDataChanged, &m_loop, [this, mine, reply] {
            if (mine->reply != reply || mine->headed)
                return;
            const int status = statusOf(reply);
            // (A redirect on its way.)
            if (status == 0 || (status >= 300 && status < 400))
                return;
            guarded([&] {
                mine->headed = true;
                mine->last = now();
                m_answer = std::max(m_answer, now() - mine->begun);
                if (status < 400)
                    m_refused = std::max(0, m_refused - 1);
                headed(*mine);
            });
        });
        QObject::connect(reply, &QNetworkReply::readyRead, &m_loop, [this, mine, reply] {
            if (mine->reply == reply && mine->headed)
                guarded([&] { arrived(*mine); });
        });
        QObject::connect(reply, &QNetworkReply::finished, &m_loop, [this, mine, reply] {
            if (mine->reply == reply)
                guarded([&] { done(*mine); });
        });
    }
    // Leaves what it is on.
    void drop(Hand &hand) {
        if (auto *reply = std::exchange(hand.reply, nullptr)) {
            hand.warm = reply->isFinished() && reply->error() == QNetworkReply::NoError;
            reply->disconnect(&m_loop);
            reply->abort();
            reply->deleteLater();
        }
    }
    static int statusOf(const QNetworkReply *reply) { return reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(); }

    void fill() {
        if (m_over || now() < m_pausedUntil)
            return;
        const int most = g_gentle || g_limit > 0 ? std::min(kGentle, m_pace.target()) : m_pace.target();
        while (!m_over && busy() < most) {
            HandPtr free;
            for (const auto &hand : m_hands)
                if (!hand->reply && (!free || hand->warm))
                    free = hand;
            const bool dials = !free || !free->warm;
            if (dials && m_dialled >= 0 && now() - m_dialled < kApartMs)
                break;
            if (!free) {
                free = std::make_shared<Hand>();
                m_hands.push_back(free);
            }
            if (!give(*free))
                break;
            if (dials)
                m_dialled = now();
        }
    }

    std::vector<HandPtr> m_hands;
    Pace m_pace;
    // When anything last came, over any of them.
    qint64 m_moved = 0;
    bool m_over = false;

private:
    // Nothing may be thrown through Qt's event handling.
    template <typename Work>
    void guarded(Work work) {
        try {
            work();
        } catch (...) {
            if (!m_problem)
                m_problem = std::current_exception();
            finish();
        }
    }
    // `ended`: all of it is here.
    void arrived(Hand &hand, bool ended = false) {
        const auto waiting = hand.reply->bytesAvailable();
        if (waiting <= 0)
            return;
        // What a server says when it refuses is no part of the file.
        if (const int status = statusOf(hand.reply); status < 200 || status >= 300) {
            hand.last = now();
            hand.reply->skip(waiting);
            return;
        }
        hand.last = m_moved = now();
        const auto some = share(waiting, ended);
        if (some <= 0)
            return;
        hand.data = hand.reply->read(some);
        hand.got += some;
        m_pace.moved(some);
        came(hand);
    }
    // Only the one that came furthest stays.
    void alone() {
        HandPtr stays;
        for (const auto &hand : m_hands)
            if (hand->reply && (!stays || std::pair(hand->headed, hand->last) > std::pair(stays->headed, stays->last)))
                stays = hand;
        for (const auto &hand : m_hands)
            if (hand->reply && hand != stays) {
                leave(*hand);
                drop(*hand);
            }
        m_alone = now();
        m_pace.alone(now());
    }
    void done(Hand &hand) {
        auto *reply = hand.reply;
        const int status = statusOf(reply);
        if (reply->error() == QNetworkReply::NoError && status >= 200 && status < 300 && hand.headed) {
            arrived(hand, true);
            // (All of its piece was there, and it is on another one.)
            if (hand.reply != reply)
                return fill();
        }
        const auto why = reply->error() == QNetworkReply::NoError ? QString() : reply->errorString();
        hand.last = std::max(hand.last, hand.begun);
        ended(hand, status, why);
        if (hand.reply == reply)
            drop(hand);
        fill();
    }
    void tick() {
        if (CancelScope::cancelled())
            throw stoppedError();
        const auto at = now();
        if (busy() > 1 && m_moved > 0 && at - std::max(m_moved, m_alone) > kTooManyMs)
            alone();
        for (const auto &hand : m_hands) {
            if (!hand->reply || m_over)
                continue;
            // What waited for its turn.
            if (const auto room = waitingRoom(); hand->reply->readBufferSize() != room)
                hand->reply->setReadBufferSize(room);
            if (g_limit > 0 && hand->headed) {
                arrived(*hand);
                if (!hand->reply || m_over)
                    continue;
            }
            const auto silent = now() - hand->last;
            const bool others = othersMove(*hand);
            // (One that waits for its answer much longer than the others did
            // is not let in. With nothing coming anywhere it is not this
            // one's fault.)
            const auto answer = m_answer > 0 ? std::clamp<qint64>(m_answer * 6, 5000, kNoAnswerMs) : kNoAnswerMs;
            if (silent > (hand->headed ? kStuckMs : answer) * (others ? 1 : 2)) {
                stuck(*hand);
                drop(*hand);
            }
        }
        if (m_over)
            return;
        if (m_answer == 0 && m_moved == 0 && at > kNobodyMs)
            throw Error(QObject::tr("The download stopped: %1").arg(QObject::tr("%1 took too long to respond.").arg(m_host)));
        every();
        if (!g_gentle && g_limit <= 0)
            m_pace.look(at, busy(), more());
        fill();
    }

    QString m_host, m_site;
    QEventLoop m_loop;
    QElapsedTimer m_clock;
    qint64 m_pausedUntil = 0, m_pushed = -1;
    // When the last connection was opened, when all but one were let go, and
    // the longest any took to answer.
    qint64 m_dialled = -1, m_alone = 0, m_answer = 0;
    int m_refused = 0;
    std::exception_ptr m_problem;
};

bool busyAnswer(int status) { return status == 429 || status == 503 || status == 509 || status == 420; }

constexpr qint64 kNoEnd = std::numeric_limits<qint64>::max();

struct Span {
    qint64 from = 0, to = -1; // both of it
};

class FileCrew : public Crew {
public:
    FileCrew(const QUrl &url, const Headers &headers, const QString &path, const std::function<void(qint64, qint64)> &progress,
             const std::function<void(qint64, qint64)> &check)
        : Crew(url, kFirstOfFile), m_url(url), m_direct(url), m_headers(headers), m_path(path), m_file(path + QStringLiteral(".got")), m_progress(progress), m_check(check) {
        for (const auto &header : headers)
            m_secret |= Http::isCredentialHeader(header.first);
        load();
    }

    // False when the file at the address turned out to be another one than
    // what is here: to be begun again.
    bool save() {
        if (!m_file.open(QIODevice::ReadWrite))
            throw Error(QObject::tr("Could not write to the downloads folder."));
#ifdef Q_OS_WIN
        // Pieces ahead of the rest are written without filling the gap first.
        DWORD said = 0;
        DeviceIoControl(HANDLE(_get_osfhandle(m_file.handle())), FSCTL_SET_SPARSE, nullptr, 0, nullptr, 0, &said, nullptr);
#endif
        if (!complete())
            run();
        if (m_another)
            return false;
        const auto size = m_total >= 0 ? m_total : have();
        if (m_file.size() != size && !m_file.resize(size))
            throw Error(QObject::tr("Could not write to the downloads folder."));
        m_file.close();
        QFile::remove(m_path);
        if (!m_file.rename(m_path))
            throw Error(QObject::tr("Could not write to the downloads folder."));
        QFile::remove(mapPath());
        if (m_check)
            m_check(size, size);
        m_progress(size, size);
        return true;
    }
    void clear() {
        m_file.close();
        QFile::remove(mapPath());
        if (m_file.exists() && !m_file.remove())
            throw Error(QObject::tr("Could not write to the downloads folder."));
    }

protected:
    bool give(Hand &hand) override {
        // One finds out what the server does before others come.
        if (!m_pieces) {
            if (busy() > 0)
                return false;
            const auto from = m_whole ? 0 : firstGap().from;
            hand.from = hand.at = from;
            hand.to = m_total >= 0 ? m_total - 1 : -1;
            hand.until = kNoEnd;
            m_skip = m_whole ? have() : 0;
            begin(hand, m_whole || (from == 0 && m_plain) ? QByteArray() : QByteArray::number(from) + '-');
            return true;
        }
        // Each has a long stretch to itself, as every request counts for a
        // site that allows only so many.
        if (const auto gap = firstGap(); gap.to >= gap.from) {
            hand.from = hand.at = gap.from;
            hand.to = gap.to;
        } else {
            // Nothing left to begin: half of what takes longest.
            Hand *slowest = nullptr;
            double most = 0;
            for (const auto &other : m_hands) {
                if (!other->reply || other->to < 0)
                    continue;
                if (now() - other->last > (other->headed ? 2500 : std::max<qint64>(3000, answer() * 4))) {
                    // Silent, or not let in: the whole rest of it.
                    if (!other->headed)
                        pushedBack(nullptr);
                    dropped(*other);
                    return give(hand);
                }
                const auto left = other->to - other->at + 1;
                const auto rate = other->got * 1000 / std::max<qint64>(1, now() - other->begun);
                const double takes = rate > 0 ? double(left) / rate : 0;
                if (takes > (sparing() ? 8 : 2) && left >= 32 * kKb && takes > most) {
                    most = takes;
                    slowest = other.get();
                }
            }
            if (!slowest)
                return false;
            const auto middle = slowest->at + (slowest->to - slowest->at + 1) / 2;
            hand.from = hand.at = middle;
            hand.to = slowest->to;
            slowest->to = middle - 1;
        }
        hand.until = hand.to;
        begin(hand, QByteArray::number(hand.from) + '-' + QByteArray::number(hand.to));
        return true;
    }
    bool more() const override {
        if (!m_pieces)
            return false;
        const auto gap = firstGap();
        return gap.to - gap.from > 4 * kMb
               || std::any_of(m_hands.begin(), m_hands.end(), [](const HandPtr &h) {
                      return h->reply && h->to - h->at > std::max(kMb, h->rate() * 3);
                  });
    }

    void headed(Hand &hand) override {
        const int status = statusOf(hand.reply);
        if (status != 200 && status != 206)
            return;
        const auto length = hand.reply->header(QNetworkRequest::ContentLengthHeader).toLongLong();
        if (status == 206) {
            // "bytes 100-199/200"
            const auto said = hand.reply->rawHeader("Content-Range").trimmed();
            const auto start = said.mid(said.indexOf(' ') + 1).split('-').value(0).trimmed().toLongLong();
            auto whole = said.split('/').value(1).trimmed().toLongLong();
            if (whole <= 0 && length > 0 && hand.until == kNoEnd)
                whole = hand.from + length;
            if (start != hand.from || said.isEmpty()) {
                // Not what was asked for: no pieces from this one.
                m_plain = true;
                if (m_pieces)
                    return missed(hand, 0, QStringLiteral("range"));
                m_whole = true;
                return drop(hand);
            }
            if (whole > 0 && m_total > 0 && whole != m_total)
                return other(hand);
            if (whole > 0) {
                const bool first = !m_pieces;
                m_total = whole;
                if (hand.to < 0 || hand.to >= whole)
                    hand.to = whole - 1;
                if (first) {
                    // Its request is for all the rest, and all of it is its
                    // own until another takes half of that.
                    m_pieces = true;
                    for (const auto &s : std::as_const(m_have))
                        if (s.from > hand.from)
                            hand.to = std::min(hand.to, s.from - 1);
                }
                // Asked for there from here on, without the way around.
                const auto there = hand.reply->url();
                if (!m_wayRound && (!m_secret || there.host() == m_url.host()))
                    m_direct = there;
            }
            looked();
            return fill();
        }
        // The whole file, whatever was asked for.
        if (m_pieces)
            return missed(hand, 0, QStringLiteral("range"));
        if (length > 0) {
            if (m_total > 0 && have() > 0 && length != m_total)
                return other(hand);
            m_total = length;
        }
        if (hand.from > 0 || m_skip > 0) {
            // It goes by what is here already, up to where that ends.
            m_skip = m_total > 0 && !m_have.isEmpty() && m_have[0].from == 0 ? m_have[0].to + 1 : 0;
            if (m_skip == 0)
                m_have.clear();
        }
        hand.from = hand.at = 0;
        hand.to = m_total > 0 ? m_total - 1 : -1;
        hand.until = kNoEnd;
        m_whole = true;
        looked();
    }

    void came(Hand &hand) override {
        const auto data = std::exchange(hand.data, {});
        qsizetype read = 0;
        while (read < data.size()) {
            if (m_skip > 0) {
                const auto less = std::min<qint64>(m_skip, data.size() - read);
                m_skip -= less;
                read += less;
                hand.at += less;
                if (m_skip == 0)
                    hand.from = hand.at;
                continue;
            }
            const auto room = hand.to >= 0 ? hand.to - hand.at + 1 : data.size() - read;
            const auto part = std::min<qint64>(room, data.size() - read);
            if (part > 0) {
                if (!m_file.seek(hand.at) || m_file.write(data.constData() + read, part) != part)
                    throw Error(QObject::tr("Could not write to the downloads folder (is the disk full?)."));
                hand.at += part;
                read += part;
                m_fresh += part;
                hand.kept += part;
                if (m_misses > 0 && m_fresh > 256 * kKb)
                    m_misses = 0;
            }
            if (hand.to < 0 || hand.at <= hand.to)
                continue;
            // All of it. It goes on if its request does and nobody has what
            // follows (any more).
            keep(hand);
            if (complete())
                return finish();
            const auto next = hand.at <= hand.until ? gapAt(hand.at) : Span();
            if (next.to < next.from || next.from != hand.at) {
                // (A request that ends here ends by itself, and its
                // connection serves the next.)
                if (hand.at <= hand.until || read < data.size())
                    drop(hand);
                return;
            }
            hand.from = hand.at;
            hand.to = std::min(next.to, hand.until);
        }
    }

    void ended(Hand &hand, int status, const QString &why) override {
        const bool well = why.isEmpty() && status >= 200 && status < 300;
        keep(hand);
        if (complete())
            return finish();
        if (well) {
            if (m_total < 0 && !m_pieces) {
                // It never said how much there was.
                m_total = have();
                return finish();
            }
            if (hand.to >= 0 && hand.at > hand.to)
                return;
            return missed(hand, 0, QObject::tr("The download stopped before the end; it goes on from there next time."));
        }
        if (status == 416) {
            // Asked past the end: it is all here, or the file is another one.
            const auto whole = hand.reply->rawHeader("Content-Range").split('/').value(1).trimmed().toLongLong();
            const auto here = have();
            if (whole > 0 && whole == here && m_have.size() == 1) {
                m_total = whole;
                return finish();
            }
            if (m_pieces || here > 0)
                return other(hand);
            m_plain = m_whole = true;
            return;
        }
        missed(hand, status, why);
    }
    void leave(Hand &hand) override { keep(hand); }
    void stuck(Hand &hand) override {
        keep(hand);
        missed(hand, 0, QObject::tr("The download stopped: %1").arg(QObject::tr("%1 took too long to respond.").arg(m_direct.host())));
    }

    void every() override {
        if (now() - m_told < 500)
            return;
        m_told = now();
        if (m_total < 0 && !m_whole)
            return;
        const auto here = have();
        if (m_check)
            m_check(here, m_total);
        m_progress(here, m_total);
        if (now() - m_noted > 3000)
            note();
    }
    void closing() override {
        for (const auto &hand : m_hands)
            keep(*hand);
        if (!complete() || m_total < 0)
            note();
        m_file.flush();
    }

private:
    QString mapPath() const { return m_path + QStringLiteral(".got.map"); }
    void begin(Hand &hand, const QByteArray &range) { start(hand, m_direct, m_headers, range, true); }

    // What of the file is here, in order, never touching one another.
    static void add(QList<Span> &spans, Span span) {
        if (span.to < span.from)
            return;
        QList<Span> out;
        for (const auto &s : std::as_const(spans)) {
            if (s.to + 1 < span.from || s.from > span.to + 1)
                out.append(s);
            else
                span = {std::min(span.from, s.from), std::max(span.to, s.to)};
        }
        out.insert(std::lower_bound(out.begin(), out.end(), span, [](const Span &a, const Span &b) { return a.from < b.from; }), span);
        spans = out;
    }
    void keep(Hand &hand) {
        add(m_have, {hand.from, hand.at - 1});
        hand.from = hand.at;
    }
    QList<Span> written() const {
        auto all = m_have;
        for (const auto &hand : m_hands)
            if (hand->reply && m_skip == 0)
                add(all, {hand->from, hand->at - 1});
        return all;
    }
    qint64 have() const {
        qint64 sum = 0;
        for (const auto &s : written())
            sum += s.to - s.from + 1;
        return sum;
    }
    bool complete() const { return m_total >= 0 && m_have.size() == 1 && m_have[0].from == 0 && m_have[0].to >= m_total - 1; }
    // The first bytes neither here nor on their way, at or after `from`.
    Span gapAt(qint64 from) const {
        auto taken = m_have;
        for (const auto &hand : m_hands)
            if (hand->reply)
                add(taken, {hand->from, hand->to >= 0 ? hand->to : hand->at - 1});
        const qint64 last = m_total >= 0 ? m_total - 1 : std::numeric_limits<qint64>::max() / 4;
        for (const auto &s : std::as_const(taken)) {
            if (s.to < from)
                continue;
            if (s.from > from)
                return {from, std::min(last, s.from - 1)};
            from = s.to + 1;
        }
        return from > last ? Span() : Span{from, last};
    }
    Span firstGap() const { return gapAt(0); }

    void looked() {
        note();
        if (m_check)
            m_check(have(), m_total);
    }
    void other(Hand &hand) {
        // Once more from another server of theirs, before all is thrown away.
        if (++m_others < 3 && m_pieces)
            return missed(hand, 0, QStringLiteral("size"));
        m_another = true;
        finish();
    }
    void missed(Hand &hand, int status, const QString &why) {
        // `hand` is dropped by whoever called, or here.
        const bool alone = !othersMove(hand);
        // Hung up on after a good part of it: the rest is asked for at once.
        if (hand.headed && hand.kept >= 64 * kKb && status < 400)
            return dropped(hand);
        const bool refused = status >= 400 && status < 500 && status != 408 && status != 425 && !busyAnswer(status);
        if (busyAnswer(status) || (!alone && !hand.headed) || (!alone && status >= 400)) {
            pushedBack(status ? hand.reply : nullptr);
            // (Others go on, but not for ever.)
            if (!alone && ++m_turned < 200)
                return dropped(hand);
        }
        ++m_misses;
        m_fresh = 0;
        if (refused) {
            if (m_direct != m_url) {
                // The way there may have been for once.
                m_direct = m_url;
                m_wayRound = true;
                return dropped(hand);
            }
            if (!m_pieces && !m_plain && !m_whole) {
                // Some refuse only the asking for a piece.
                m_plain = m_whole = true;
                return dropped(hand);
            }
            if (m_misses >= 2)
                return fail(answered(status));
        }
        if (status == 0 && !hand.headed && m_pieces && m_direct != m_url && m_misses == 3) {
            m_direct = m_url;
            m_wayRound = true;
        }
        if (alone && m_pieces && why == QLatin1String("range") && m_misses >= 3) {
            // It gives none any more.
            m_pieces = false;
            m_plain = m_whole = true;
        }
        const bool gone = now() - m_moved > kGoneMs;
        if ((m_misses >= 6 && gone) || (m_misses >= 5 && (status >= 500 || m_moved == 0)) || m_misses >= 12)
            return fail(status >= 400 ? answered(status) : Error(why.contains(QLatin1Char(' ')) ? why : QObject::tr("The download stopped: %1").arg(why), 0));
        pause(std::min<qint64>(8000, 300 << std::min(5, m_misses)));
        dropped(hand);
    }
    void dropped(Hand &hand) {
        keep(hand);
        drop(hand);
    }

    void load() {
        // Begun by a version before 4.4.1: the first bytes, one after another.
        const auto old = m_path + QStringLiteral(".part");
        if (!m_file.exists() && QFileInfo(old).size() > 0 && QFile::rename(old, m_file.fileName())) {
            QFile size(old + QStringLiteral(".size"));
            if (size.open(QIODevice::ReadOnly))
                m_total = size.readAll().toLongLong();
            if (m_total <= 0)
                m_total = -1;
            add(m_have, {0, QFileInfo(m_file.fileName()).size() - 1});
        } else if (QFile map(mapPath()); map.open(QIODevice::ReadOnly)) {
            // "total 0-99 200-299"
            const auto words = map.read(1024 * 1024).simplified().split(' ');
            m_total = words.value(0).toLongLong();
            const auto size = QFileInfo(m_file.fileName()).size();
            for (const auto &word : words.mid(1)) {
                const auto ends = word.split('-');
                add(m_have, {ends.value(0).toLongLong(), std::min(ends.value(1).toLongLong(), size - 1)});
            }
            if (m_total <= 0)
                m_total = -1;
        }
        QFile::remove(old);
        QFile::remove(old + QStringLiteral(".size"));
        // (Without knowing how much there was, only what is at its start.)
        if (m_total < 0 && !m_have.isEmpty())
            m_have = m_have[0].from == 0 ? QList<Span>{m_have[0]} : QList<Span>();
    }
    void note() {
        m_noted = now();
        m_file.flush();
        QByteArray text = QByteArray::number(m_total);
        for (const auto &s : written())
            text += ' ' + QByteArray::number(s.from) + '-' + QByteArray::number(s.to);
        QSaveFile map(mapPath());
        if (map.open(QIODevice::WriteOnly) && map.write(text) == text.size())
            map.commit();
    }

    const QUrl m_url;
    QUrl m_direct;
    const Headers m_headers;
    const QString m_path;
    QFile m_file;
    const std::function<void(qint64, qint64)> m_progress, m_check;
    QList<Span> m_have;
    qint64 m_total = -1, m_skip = 0, m_fresh = 0, m_told = 0, m_noted = 0;
    // `m_pieces`: the server gives pieces. `m_whole`: it sends all of it.
    // `m_plain`: it is not asked for a piece. `m_wayRound`: only the address
    // given works, not the one it leads to.
    bool m_pieces = false, m_whole = false, m_plain = false, m_wayRound = false, m_secret = false, m_another = false;
    int m_misses = 0, m_turned = 0, m_others = 0;
};

class PartsCrew : public Crew {
public:
    PartsCrew(int count, const std::function<Request(int)> &ask, const std::function<void(int, Response &)> &take,
              const std::function<QString(int, const QString &)> &failed)
        : Crew(ask(0).url, kFirstOfParts), m_parts(count), m_ask(ask), m_take(take), m_failed(failed) {}

protected:
    struct Part {
        bool done = false;
        int open = 0, tries = 0;
        qint64 after = 0;
    };

    bool give(Hand &hand) override {
        int pick = -1;
        for (int i = m_next; i < int(m_parts.size()); ++i) {
            const auto &part = m_parts[i];
            if (i == m_next && part.done) {
                ++m_next;
                continue;
            }
            if (!part.done && part.open == 0 && part.after <= now()) {
                pick = i;
                break;
            }
        }
        if (pick < 0) {
            // The last ones: a slow one is asked for a second time, and the
            // first to be there counts.
            qint64 longest = std::max<qint64>(3000, m_took / std::max(1, m_count) * 5 / 2);
            for (const auto &other : m_hands)
                if (other->reply && m_parts[other->part].open == 1 && now() - other->begun > longest) {
                    longest = now() - other->begun;
                    pick = other->part;
                }
            if (pick < 0)
                return false;
        }
        const auto request = m_ask(pick);
        QByteArray range;
        Headers headers;
        for (const auto &header : request.headers) {
            if (header.first.compare("Range", Qt::CaseInsensitive) == 0)
                range = header.second.mid(6);
            else
                headers.append(header);
        }
        ++m_parts[pick].open;
        hand.part = pick;
        m_bodies.remove(&hand);
        start(hand, request.url, headers, range, !range.isEmpty());
        return true;
    }
    bool more() const override {
        int waiting = 0;
        for (int i = m_next; i < int(m_parts.size()) && waiting < 4; ++i)
            waiting += !m_parts[i].done && m_parts[i].open == 0;
        return waiting >= 4;
    }
    void came(Hand &hand) override {
        auto &body = m_bodies[&hand];
        body += std::exchange(hand.data, {});
        if (body.size() > 256 * kMb)
            throw Error(QStringLiteral("The response from %1 was too large.").arg(hand.reply->url().host()), 502);
    }
    void ended(Hand &hand, int status, const QString &why) override {
        auto &part = m_parts[hand.part];
        --part.open;
        const int index = hand.part;
        const auto announced = hand.reply->header(QNetworkRequest::ContentLengthHeader);
        const auto packed = !hand.reply->rawHeader("Content-Encoding").isEmpty();
        auto body = m_bodies.take(&hand);
        // (A connection that ends early looks well to Qt when it was not
        // told a length; told one, less is not all of it.)
        const bool shorter = announced.isValid() && !packed && body.size() < announced.toLongLong();
        if (!why.isEmpty() || status < 200 || status >= 300 || shorter)
            return missed(hand, index, status, why);
        if (part.done)
            return;
        part.done = true;
        m_took += now() - hand.begun;
        ++m_count;
        // Whoever else is on it can leave it.
        for (const auto &other : m_hands)
            if (other.get() != &hand && other->reply && other->part == index) {
                --part.open;
                m_bodies.remove(other.get());
                drop(*other);
            }
        Response response;
        response.status = status;
        response.contentType = hand.reply->header(QNetworkRequest::ContentTypeHeader).toByteArray().toLower();
        response.finalUrl = hand.reply->url();
        response.headers = hand.reply->rawHeaderPairs();
        response.body = std::move(body);
        m_take(index, response);
        if (m_count == int(m_parts.size()))
            finish();
    }
    void leave(Hand &hand) override {
        --m_parts[hand.part].open;
        m_bodies.remove(&hand);
    }
    void stuck(Hand &hand) override {
        --m_parts[hand.part].open;
        m_bodies.remove(&hand);
        missed(hand, hand.part, 0, QObject::tr("%1 took too long to respond.").arg(hand.reply->url().host()));
    }

private:
    void missed(Hand &hand, int index, int status, const QString &why) {
        auto &part = m_parts[index];
        if (part.done)
            return;
        const bool refused = status >= 400 && status < 500 && status != 408 && status != 425 && !busyAnswer(status);
        if (busyAnswer(status) || (othersMove(hand) && (!hand.headed || status == 403)))
            pushedBack(status ? hand.reply : nullptr);
        ++part.tries;
        const bool gone = m_moved == 0 || now() - m_moved > kGoneMs;
        if ((refused && part.tries >= 3) || part.tries >= 10 || (part.tries >= 5 && (status >= 500 || gone))) {
            const auto said = status >= 400 ? answered(status).message() : why;
            return fail(Error(m_failed ? m_failed(index, said) : said, status));
        }
        part.after = now() + std::min<qint64>(8000, 300 << std::min(5, part.tries));
    }

    std::vector<Part> m_parts;
    const std::function<Request(int)> m_ask;
    const std::function<void(int, Response &)> m_take;
    const std::function<QString(int, const QString &)> m_failed;
    QHash<const Hand *, QByteArray> m_bodies;
    int m_next = 0, m_count = 0;
    qint64 m_took = 0;
};

} // namespace

Pace::Pace(int most, int start) : m_most(std::max(1, most)), m_cap(m_most), m_target(std::clamp(start, 1, m_most)) {}

void Pace::again(qint64 now) {
    m_from = now;
    m_bytes = 0;
}

void Pace::raise(qint64 now) {
    // (Of those that bring a lot each, a few are enough.)
    const double each = m_best / m_target;
    const int enough = each > 4e6 ? 4 : each > 2e6 ? 8 : m_most;
    const int step = m_climbing && m_target < 8 ? m_target : m_target / 2;
    const int next = std::min({m_most, m_cap, enough, m_target + std::max(m_target > 1 ? 2 : 1, step)});
    if (next <= m_target)
        return;
    m_before = m_target;
    m_target = next;
    m_settled = now + (m_climbing ? 500 : 1000);
}

void Pace::look(qint64 now, int open, bool more) {
    // What it once refused, it may take later.
    if (m_cap < m_most && now >= m_capped) {
        m_cap += m_lone ? m_cap : 1;
        m_capped = now + 10000;
    }
    // Only as many as meant to be, all of them at work, say something (one
    // that is asked for anew is away for a moment).
    if (open == m_target)
        m_full = now;
    if (m_from < 0 || now < m_settled || !more || open > m_target || now - m_full > 700)
        return again(now);
    if (now - m_from < (m_climbing ? 800 : 1500))
        return;
    const double rate = double(m_bytes) * 1000 / double(now - m_from);
    again(now);
    if (m_before > 0) {
        const int before = std::exchange(m_before, 0);
        if (rate > m_best * 1.1) {
            m_best = rate;
            m_wait = 10000;
            return raise(now);
        }
        // More of them bring no more.
        m_climbing = false;
        m_target = before;
        m_settled = now + 500;
        m_hold = now + m_wait;
        m_wait = std::min<qint64>(m_wait * 2, 60000);
        return;
    }
    m_best = m_best > 0 && now < m_hold ? (m_best + rate) / 2 : rate;
    if (now >= m_hold)
        raise(now);
}

void Pace::alone(qint64 now) {
    pushedBack(now, 2);
    m_lone = true;
    m_capped = now + 20000;
}

void Pace::pushedBack(qint64 now, int open) {
    m_climbing = m_lone = false;
    m_cap = std::clamp(open - 1, 1, m_cap);
    m_capped = now + 60000;
    m_target = std::clamp(std::min(m_target, m_cap), 1, m_most);
    m_before = 0;
    m_hold = now + 15000;
    again(now);
}

void file(const QUrl &url, const Headers &headers, const QString &path, const std::function<void(qint64, qint64)> &progress,
          const std::function<void(qint64, qint64)> &check) {
    for (int turn = 0;; ++turn) {
        FileCrew crew(url, headers, path, progress, check);
        if (crew.save())
            return;
        crew.clear();
        if (turn == 2)
            throw Error(QObject::tr("The download stopped before the end; it goes on from there next time."));
    }
}

void parts(int count, const std::function<Request(int)> &ask, const std::function<void(int, Response &)> &take,
           const std::function<QString(int, const QString &)> &failed) {
    if (count <= 0)
        return;
    if (Http::tested()) {
        for (int i = 0; i < count; ++i) {
            auto response = Http::send(ask(i));
            if (!response.ok()) {
                const auto why = answered(response.status);
                throw Error(failed ? failed(i, why.message()) : why.message(), response.status);
            }
            take(i, response);
        }
        return;
    }
    PartsCrew(count, ask, take, failed).run();
}

void setGentle(bool on) { g_gentle = on; }

void setLimit(qint64 bytes) { g_limit = std::max<qint64>(0, bytes); }

bool took(qint64 bytes) {
    share(bytes, true);
    while (!CancelScope::cancelled()) {
        {
            QMutexLocker lock(&g_shareLock);
            if (g_limit <= 0 || g_share + (g_shareSince.isValid() ? g_shareSince.nsecsElapsed() / 1e9 * double(g_limit) : 0) >= 0)
                return true;
        }
        QThread::msleep(40);
    }
    return false;
}

} // namespace sc::swarm
