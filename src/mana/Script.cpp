#include "Script.h"

#include "Cipher.h"
#include "core/Database.h"
#include "core/Http.h"
#include "core/Parallel.h"
#include "plugins/Reach.h"

#include "quickjs.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMutex>
#include <QObject>
#include <QSet>
#include <QThread>
#include <QUuid>
#include <QWaitCondition>

#include <algorithm>
#include <deque>
#include <map>

namespace sc::mana {

namespace {

constexpr qint64 kIdleMs = 15 * 60 * 1000;
// JavaScript itself (not waiting for a site) may run this long per turn.
constexpr qint64 kBusyMs = 20000;
constexpr size_t kStack = 8 * 1024 * 1024;
constexpr size_t kMemory = 384 * 1024 * 1024;

QMutex g_pagesMutex;
std::function<void(const QJsonObject &, Script::PageAnswer)> g_pages;

std::function<void(const QJsonObject &, Script::PageAnswer)> pages() {
    QMutexLocker lock(&g_pagesMutex);
    return g_pages;
}

struct Pending {
    QMutex mutex;
    QWaitCondition done;
    bool finished = false;
    bool ok = false;
    Answer answer;
    QString error, verifyUrl;
    int status = 0;
    void finish(bool success, const Answer &result, const QString &message = {}, const QString &verify = {}, int code = 0) {
        QMutexLocker lock(&mutex);
        if (finished)
            return;
        finished = true;
        ok = success;
        answer = result;
        error = message;
        verifyUrl = verify;
        status = code;
        done.wakeAll();
    }
};

QByteArray resource(const char *path) {
    QFile file(QString::fromLatin1(path));
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// ---------------------------------------------------------------- values
// A JavaScript value that is let go of by itself.
class Value {
public:
    Value(JSContext *js, JSValue value) : m_js(js), m_value(value) {}
    ~Value() { JS_FreeValue(m_js, m_value); }
    Value(const Value &) = delete;
    Value &operator=(const Value &) = delete;
    operator JSValueConst() const { return m_value; }
    JSValue take() { return std::exchange(m_value, JS_UNDEFINED); }

private:
    JSContext *m_js;
    JSValue m_value;
};

QString textOf(JSContext *js, JSValueConst value) {
    size_t size = 0;
    const char *text = JS_ToCStringLen(js, &size, value);
    if (!text) {
        JS_FreeValue(js, JS_GetException(js));
        return {};
    }
    const auto out = QString::fromUtf8(text, qsizetype(size));
    JS_FreeCString(js, text);
    return out;
}

JSValue newText(JSContext *js, const QString &text) {
    const auto utf8 = text.toUtf8();
    return JS_NewStringLen(js, utf8.constData(), size_t(utf8.size()));
}

JSValue newBytes(JSContext *js, const QByteArray &bytes) {
    return JS_NewUint8ArrayCopy(js, reinterpret_cast<const uint8_t *>(bytes.constData()), size_t(bytes.size()));
}

QByteArray bytesOf(JSContext *js, JSValueConst value) {
    size_t size = 0;
    const auto *data = JS_GetUint8Array(js, &size, value);
    if (!data) {
        JS_FreeValue(js, JS_GetException(js));
        return {};
    }
    return QByteArray(reinterpret_cast<const char *>(data), qsizetype(size));
}

QString textAt(JSContext *js, JSValueConst object, const char *name) {
    const Value value(js, JS_GetPropertyStr(js, object, name));
    return JS_IsUndefined(value) || JS_IsNull(value) ? QString() : textOf(js, value);
}

double numberAt(JSContext *js, JSValueConst object, const char *name, double other = 0) {
    const Value value(js, JS_GetPropertyStr(js, object, name));
    double out = other;
    if (JS_IsUndefined(value) || JS_IsNull(value) || JS_ToFloat64(js, &out, value) < 0)
        return other;
    return out;
}

QHash<QString, QString> mapAt(JSContext *js, JSValueConst object, const char *name) {
    QHash<QString, QString> out;
    const Value map(js, JS_GetPropertyStr(js, object, name));
    JSPropertyEnum *names = nullptr;
    uint32_t count = 0;
    if (!JS_IsObject(map) || JS_GetOwnPropertyNames(js, &names, &count, map, JS_GPN_STRING_MASK | JS_GPN_ENUM_ONLY) < 0)
        return out;
    for (uint32_t i = 0; i < count; ++i) {
        const Value key(js, JS_AtomToString(js, names[i].atom)), value(js, JS_GetProperty(js, map, names[i].atom));
        out.insert(textOf(js, key), textOf(js, value));
    }
    JS_FreePropertyEnum(js, names, count);
    return out;
}

// What a picture's first bytes say it is.
QString pictureType(const QByteArray &data) {
    if (data.startsWith("\xff\xd8\xff"))
        return QStringLiteral("image/jpeg");
    if (data.startsWith("\x89PNG"))
        return QStringLiteral("image/png");
    if (data.startsWith("GIF8"))
        return QStringLiteral("image/gif");
    if (data.startsWith("RIFF") && data.mid(8, 4) == "WEBP")
        return QStringLiteral("image/webp");
    if (data.mid(4, 4) == "ftyp")
        return data.mid(8, 3) == "avi" ? QStringLiteral("image/avif") : QStringLiteral("image/heic");
    return {};
}

// ---------------------------------------------------------------- threads
class Engine;

// One thread with the engines on it: runs what is posted to it, and the
// engines' timers when they are due.
class Loop : public QThread {
public:
    explicit Loop(int number) {
        setObjectName(QStringLiteral("mana-%1").arg(number));
        setStackSize(uint(kStack) * 2);
        m_clock.start();
        start();
    }
    void post(std::function<void()> job) {
        QMutexLocker lock(&m_mutex);
        m_jobs.push_back(std::move(job));
        m_wake.wakeAll();
    }
    void end() {
        QMutexLocker lock(&m_mutex);
        m_ending = true;
        m_wake.wakeAll();
    }
    bool ending() const { return m_ending; }
    qint64 now() const { return m_clock.elapsed(); }

    // On this thread only.
    Engine *engine(const SourceRef &source);
    Engine *engine(quint64 serial) const { return m_bySerial.value(serial); }
    void unload(const QString &key);
    void arm(quint64 serial, int id, qint64 ms) { m_timers.emplace(now() + ms, qMakePair(serial, id)); }

protected:
    void run() override;

private:
    QMutex m_mutex;
    QWaitCondition m_wake;
    std::deque<std::function<void()>> m_jobs;
    std::atomic_bool m_ending{false};
    QElapsedTimer m_clock;
    QHash<QString, Engine *> m_engines;
    QHash<quint64, Engine *> m_bySerial;
    std::multimap<qint64, QPair<quint64, int>> m_timers;
    quint64 m_serial = 0;
};

struct Body {
    QByteArray bytes;
    QByteArray type;
    QString operation;
};

class Engine {
public:
    Engine(Loop *loop, quint64 serial, const SourceRef &source) : m_loop(loop), m_serial(serial), m_source(source) { m_used.start(); }
    ~Engine();

    const SourceRef &source() const { return m_source; }
    quint64 serial() const { return m_serial; }
    qint64 idle() const { return m_pending.isEmpty() ? m_used.elapsed() : 0; }

    void start(const QString &method, const QJsonObject &params, const std::shared_ptr<Pending> &pending);
    void cancel(const std::shared_ptr<Pending> &pending);
    void fire(int id);
    void answered(int message, const std::function<JSValue(JSContext *)> &value, const QString &error);

private:
    void load();
    // Runs JavaScript and everything it set off.
    void enter(const std::function<void()> &work);
    JSValue host(const char *name, const QList<JSValue> &args);
    QString exceptionText();
    void evaluate(const QByteArray &code, const char *name, const QString &failure);

    static Engine *of(JSContext *js) { return static_cast<Engine *>(JS_GetContextOpaque(js)); }
    static int interrupted(JSContext *, void *engine);
    template <JSValue (Engine::*Function)(JSContext *, int, JSValueConst *)>
    static JSValue native(JSContext *js, JSValueConst, int argc, JSValueConst *argv) {
        return (of(js)->*Function)(js, argc, argv);
    }

    JSValue log(JSContext *js, int argc, JSValueConst *argv);
    JSValue timer(JSContext *js, int argc, JSValueConst *argv);
    JSValue untimer(JSContext *js, int argc, JSValueConst *argv);
    JSValue utf8(JSContext *js, int argc, JSValueConst *argv);
    JSValue text(JSContext *js, int argc, JSValueConst *argv);
    JSValue atob(JSContext *js, int argc, JSValueConst *argv);
    JSValue btoa(JSContext *js, int argc, JSValueConst *argv);
    JSValue stored(JSContext *js, int argc, JSValueConst *argv);
    JSValue store(JSContext *js, int argc, JSValueConst *argv);
    JSValue send(JSContext *js, int argc, JSValueConst *argv);
    JSValue settle(JSContext *js, int argc, JSValueConst *argv);
    JSValue page(JSContext *js, int argc, JSValueConst *argv);

    JSValue fetch(JSContext *js, int id, JSValueConst message);
    JSValue newBody(JSContext *js, const Body &body);

    Loop *m_loop;
    quint64 m_serial;
    SourceRef m_source;
    JSRuntime *m_runtime = nullptr;
    JSContext *m_js = nullptr;
    bool m_loaded = false;
    int m_depth = 0;
    qint64 m_since = -1;
    bool m_stopped = false;
    int m_lastCall = 0;
    QHash<int, std::shared_ptr<Pending>> m_pending;
    QHash<QString, Body> m_bodies;
    int m_lastBody = 0;
    QHash<QString, CancelFlag> m_fetches;
    QSet<int> m_timers;
    QSet<QString> m_pages;
    QElapsedTimer m_used;
};

struct Pool {
    QList<Loop *> loops;
    QMutex mutex;
    QHash<QString, Loop *> places;
    int next = 0;
    Pool() {
        const int count = std::clamp(QThread::idealThreadCount() / 2, 2, 4);
        for (int i = 0; i < count; ++i)
            loops.append(new Loop(i));
        if (auto *app = QCoreApplication::instance())
            QObject::connect(app, &QCoreApplication::aboutToQuit, app, [this] {
                for (auto *loop : loops)
                    loop->end();
                for (auto *loop : loops)
                    loop->wait(2000);
            });
    }
    // Sources take turns, so those searched together spread over the threads.
    Loop *of(const QString &key) {
        QMutexLocker lock(&mutex);
        auto &loop = places[key];
        if (!loop)
            loop = loops.at(next++ % loops.size());
        return loop;
    }
};

Pool &pool() {
    static Pool *instance = new Pool;
    return *instance;
}

Engine *Loop::engine(const SourceRef &source) {
    auto *engine = m_engines.value(source.key);
    if (engine && engine->source().path != source.path) {
        unload(source.key);
        engine = nullptr;
    }
    if (!engine) {
        engine = new Engine(this, ++m_serial, source);
        m_engines.insert(source.key, engine);
        m_bySerial.insert(engine->serial(), engine);
    }
    return engine;
}

void Loop::unload(const QString &key) {
    if (auto *engine = m_engines.take(key)) {
        m_bySerial.remove(engine->serial());
        delete engine;
    }
}

void Loop::run() {
    qint64 swept = now();
    while (!m_ending) {
        std::function<void()> job;
        {
            QMutexLocker lock(&m_mutex);
            const qint64 due = m_timers.empty() ? now() + 60000 : m_timers.begin()->first;
            if (m_jobs.empty() && !m_ending && due > now())
                m_wake.wait(&m_mutex, QDeadlineTimer(due - now()));
            if (!m_jobs.empty()) {
                job = std::move(m_jobs.front());
                m_jobs.pop_front();
            }
        }
        if (job)
            job();
        while (!m_ending && !m_timers.empty() && m_timers.begin()->first <= now()) {
            const auto [serial, id] = m_timers.begin()->second;
            m_timers.erase(m_timers.begin());
            if (auto *one = m_bySerial.value(serial))
                one->fire(id);
        }
        if (now() - swept > 60000) {
            swept = now();
            const auto keys = m_engines.keys();
            for (const auto &key : keys)
                if (m_engines.value(key)->idle() > kIdleMs)
                    unload(key);
        }
    }
    const auto keys = m_engines.keys();
    for (const auto &key : keys)
        unload(key);
}

// ---------------------------------------------------------------- the engine
Engine::~Engine() {
    if (const auto ask = pages())
        for (const auto &name : std::as_const(m_pages))
            ask({{"page", name}, {"do", "close"}}, [](const QJsonValue &, const QString &) {});
    for (const auto &flag : std::as_const(m_fetches))
        flag->store(true);
    for (const auto &pending : std::as_const(m_pending))
        pending->finish(false, {}, QStringLiteral("The source was closed."));
    if (m_js)
        JS_FreeContext(m_js);
    if (m_runtime)
        JS_FreeRuntime(m_runtime);
}

int Engine::interrupted(JSContext *, void *engine) {
    auto *self = static_cast<Engine *>(engine);
    if (self->m_loop->ending())
        return 1;
    if (self->m_since < 0 || self->m_loop->now() - self->m_since < kBusyMs)
        return 0;
    self->m_stopped = true;
    return 1;
}

QString Engine::exceptionText() {
    const Value error(m_js, JS_GetException(m_js));
    auto message = JS_IsObject(error) ? textAt(m_js, error, "message") : textOf(m_js, error);
    if (message.isEmpty())
        message = textOf(m_js, error);
    static const bool trace = qEnvironmentVariableIsSet("SCANCORE_PLUGIN_TRACE");
    if (trace && JS_IsObject(error))
        qInfo().noquote() << "mana" << m_source.key << message << textAt(m_js, error, "stack");
    return message;
}

void Engine::enter(const std::function<void()> &work) {
    m_used.restart();
    if (m_depth++ == 0) {
        m_since = m_loop->now();
        m_stopped = false;
    }
    work();
    if (--m_depth == 0) {
        JSContext *js = nullptr;
        int ran = 0;
        while ((ran = JS_ExecutePendingJob(m_runtime, &js)) != 0) {
            if (ran < 0)
                qWarning().noquote() << "mana" << m_source.key << exceptionText();
            if (m_stopped || m_loop->ending())
                break;
        }
        m_since = -1;
        if (m_stopped) {
            // What it was doing may be half done: it starts afresh next time.
            const auto stopped = std::exchange(m_pending, {});
            for (const auto &pending : stopped)
                pending->finish(false, {}, QStringLiteral("The source ran too long and was stopped."), {}, 504);
            m_loop->post([loop = m_loop, key = m_source.key] { loop->unload(key); });
        }
    }
}

void Engine::evaluate(const QByteArray &code, const char *name, const QString &failure) {
    // (QuickJS reads to a zero past the end, which QByteArray keeps there.)
    const Value result(m_js, JS_Eval(m_js, code.constData(), size_t(code.size()), name, JS_EVAL_TYPE_GLOBAL));
    if (JS_IsException(result))
        throw Error(failure.arg(exceptionText()), 501);
}

void Engine::load() {
    if (m_loaded)
        return;
    if (m_js) {
        JS_FreeContext(m_js);
        JS_FreeRuntime(m_runtime);
        m_js = nullptr;
        m_runtime = nullptr;
    }
    QFile file(m_source.path);
    if (!file.open(QIODevice::ReadOnly))
        throw Error(QStringLiteral("The source's file is missing. Install it again."), 404);
    const auto code = file.readAll();
    m_runtime = JS_NewRuntime();
    JS_SetMaxStackSize(m_runtime, kStack);
    JS_SetMemoryLimit(m_runtime, kMemory);
    JS_SetInterruptHandler(m_runtime, &Engine::interrupted, this);
    m_js = JS_NewContext(m_runtime);
    JS_SetContextOpaque(m_js, this);

    auto natives = JS_NewObject(m_js);
    const auto add = [&](const char *name, JSCFunction *function, int count) {
        JS_SetPropertyStr(m_js, natives, name, JS_NewCFunction(m_js, function, name, count));
    };
    add("log", &native<&Engine::log>, 2);
    add("timer", &native<&Engine::timer>, 2);
    add("untimer", &native<&Engine::untimer>, 1);
    add("utf8", &native<&Engine::utf8>, 1);
    add("text", &native<&Engine::text>, 2);
    add("atob", &native<&Engine::atob>, 1);
    add("btoa", &native<&Engine::btoa>, 1);
    add("stored", &native<&Engine::stored>, 1);
    add("store", &native<&Engine::store>, 2);
    add("send", &native<&Engine::send>, 2);
    add("settle", &native<&Engine::settle>, 5);
    if (pages())
        add("page", &native<&Engine::page>, 2);
    {
        const Value global(m_js, JS_GetGlobalObject(m_js));
        JS_SetPropertyStr(m_js, global, "__native", natives);
    }
    evaluate(resource(":/plugins/mana-http.js"), "mana-http.js", QStringLiteral("SCANCORE's source runtime failed: %1"));
    evaluate(resource(":/plugins/mana.js"), "mana.js", QStringLiteral("SCANCORE's source runtime failed: %1"));
    evaluate(code, "source.js", QStringLiteral("This source does not run in SCANCORE: %1"));
    m_loaded = true;
}

JSValue Engine::host(const char *name, const QList<JSValue> &args) {
    const Value global(m_js, JS_GetGlobalObject(m_js));
    const Value object(m_js, JS_GetPropertyStr(m_js, global, "__scancore"));
    const Value function(m_js, JS_GetPropertyStr(m_js, object, name));
    QVarLengthArray<JSValueConst, 4> values;
    for (const auto &arg : args)
        values.append(arg);
    auto result = JS_Call(m_js, function, object, int(values.size()), values.data());
    for (const auto &arg : args)
        JS_FreeValue(m_js, arg);
    if (JS_IsException(result))
        qWarning().noquote() << "mana" << m_source.key << name << exceptionText();
    return result;
}

void Engine::start(const QString &method, const QJsonObject &params, const std::shared_ptr<Pending> &pending) {
    const int id = ++m_lastCall;
    m_pending.insert(id, pending);
    QString failed;
    int status = 0;
    enter([&] {
        try {
            load();
            const auto text = QString::fromUtf8(QJsonDocument(params).toJson(QJsonDocument::Compact));
            const auto result = host("call", {JS_NewInt32(m_js, id), newText(m_js, method), newText(m_js, text)});
            if (JS_IsException(result))
                failed = QStringLiteral("The source failed.");
            JS_FreeValue(m_js, result);
        } catch (const Error &e) {
            failed = e.message();
            status = e.status();
        }
    });
    if (!failed.isEmpty())
        if (const auto waiting = m_pending.take(id))
            waiting->finish(false, {}, failed, {}, status);
}

void Engine::cancel(const std::shared_ptr<Pending> &pending) {
    const int id = m_pending.key(pending, 0);
    if (!id || !m_loaded)
        return;
    m_pending.remove(id);
    enter([&] { JS_FreeValue(m_js, host("cancel", {JS_NewInt32(m_js, id)})); });
}

void Engine::fire(int id) {
    if (!m_timers.remove(id) || !m_loaded)
        return;
    enter([&] { JS_FreeValue(m_js, host("fire", {JS_NewInt32(m_js, id)})); });
}

void Engine::answered(int message, const std::function<JSValue(JSContext *)> &value, const QString &error) {
    if (!m_loaded)
        return;
    enter([&] {
        JS_FreeValue(m_js, host("answer", {JS_NewInt32(m_js, message), JS_NewBool(m_js, error.isEmpty()),
                                           error.isEmpty() ? value(m_js) : newText(m_js, error)}));
    });
}

// ---------------------------------------------------------------- what JavaScript calls
JSValue Engine::log(JSContext *js, int argc, JSValueConst *argv) {
    static const bool trace = qEnvironmentVariableIsSet("SCANCORE_PLUGIN_TRACE");
    if (trace && argc > 1)
        qInfo().noquote() << "mana" << m_source.key << textOf(js, argv[1]).left(2000);
    return JS_UNDEFINED;
}

JSValue Engine::timer(JSContext *js, int argc, JSValueConst *argv) {
    int id = 0;
    double ms = 0;
    if (argc > 1 && !JS_ToInt32(js, &id, argv[0]) && !JS_ToFloat64(js, &ms, argv[1])) {
        m_timers.insert(id);
        m_loop->arm(m_serial, id, qint64(std::clamp(ms, 0.0, 86400000.0)));
    }
    return JS_UNDEFINED;
}

JSValue Engine::untimer(JSContext *js, int argc, JSValueConst *argv) {
    int id = 0;
    if (argc > 0 && !JS_ToInt32(js, &id, argv[0]))
        m_timers.remove(id);
    return JS_UNDEFINED;
}

JSValue Engine::utf8(JSContext *js, int argc, JSValueConst *argv) { return newBytes(js, argc ? textOf(js, argv[0]).toUtf8() : QByteArray()); }

JSValue Engine::text(JSContext *js, int argc, JSValueConst *argv) {
    return newText(js, plugins::decodeText(argc ? bytesOf(js, argv[0]) : QByteArray(), argc > 1 ? textOf(js, argv[1]) : QString()));
}

JSValue Engine::atob(JSContext *js, int argc, JSValueConst *argv) {
    const auto decoded = QByteArray::fromBase64Encoding(argc ? textOf(js, argv[0]).toLatin1() : QByteArray());
    if (!decoded)
        return JS_ThrowTypeError(js, "The string is not Base64.");
    return newText(js, QString::fromLatin1(*decoded));
}

JSValue Engine::btoa(JSContext *js, int argc, JSValueConst *argv) {
    return newText(js, argc ? QString::fromLatin1(textOf(js, argv[0]).toLatin1().toBase64()) : QString());
}

JSValue Engine::stored(JSContext *js, int argc, JSValueConst *argv) {
    return newText(js, Database::scalar(QStringLiteral("SELECT value FROM ext_prefs WHERE source_key = ? AND key = ?"),
                                        {m_source.key, QStringLiteral("store:") + textOf(js, argc ? argv[0] : JS_UNDEFINED)})
                           .toString());
}

JSValue Engine::store(JSContext *js, int argc, JSValueConst *argv) {
    if (argc < 2)
        return JS_UNDEFINED;
    const auto key = QStringLiteral("store:") + textOf(js, argv[0]);
    const auto value = textOf(js, argv[1]);
    if (value.isEmpty())
        Database::exec(QStringLiteral("DELETE FROM ext_prefs WHERE source_key = ? AND key = ?"), {m_source.key, key});
    else
        Database::exec(QStringLiteral("INSERT INTO ext_prefs(source_key, key, value) VALUES(?, ?, ?) "
                                      "ON CONFLICT(source_key, key) DO UPDATE SET value = excluded.value"),
                       {m_source.key, key, value});
    return JS_UNDEFINED;
}

JSValue Engine::settle(JSContext *js, int argc, JSValueConst *argv) {
    int id = 0, status = 0;
    if (argc < 5 || JS_ToInt32(js, &id, argv[0]) || JS_ToInt32(js, &status, argv[4]))
        return JS_UNDEFINED;
    const auto pending = m_pending.take(id);
    const auto text = textOf(js, argv[2]);
    if (!pending)
        return JS_UNDEFINED;
    if (JS_ToBool(js, argv[1]) <= 0) {
        pending->finish(false, {}, text, textOf(js, argv[3]), status);
        return JS_UNDEFINED;
    }
    Answer answer;
    answer.value = QJsonDocument::fromJson("[" + text.toUtf8() + "]").array().at(0);
    if (const auto o = answer.value.toObject(); o.contains("body"))
        answer.body = m_bodies.take(o.value("body").toString()).bytes;
    else if (o.contains("base64"))
        answer.body = QByteArray::fromBase64(o.value("base64").toString().toLatin1());
    pending->finish(true, answer);
    return JS_UNDEFINED;
}

JSValue Engine::page(JSContext *js, int argc, JSValueConst *argv) {
    int id = 0;
    const auto ask = pages();
    if (argc < 2 || JS_ToInt32(js, &id, argv[0]) || !ask)
        return JS_ThrowTypeError(js, "There is no browser page here.");
    auto what = QJsonDocument::fromJson(textOf(js, argv[1]).toUtf8()).object();
    // Told apart from the other sources', and from this one's before it was
    // started afresh.
    const auto name = QStringLiteral("%1#%2#%3").arg(m_source.key).arg(m_serial).arg(what.value("page").toInt());
    what.insert(QStringLiteral("page"), name);
    if (what.value("do").toString() == QLatin1String("close"))
        m_pages.remove(name);
    else
        m_pages.insert(name);
    if (const auto refused = what.contains("url") ? plugins::refusal(QUrl(what.value("url").toString())) : QString(); !refused.isEmpty())
        return JS_ThrowTypeError(js, "%s", refused.toUtf8().constData());
    ask(what, [loop = m_loop, serial = m_serial, id](const QJsonValue &value, const QString &error) {
        const auto json = QString::fromUtf8(QJsonDocument(QJsonArray{value}).toJson(QJsonDocument::Compact));
        loop->post([loop, serial, id, json, error] {
            if (auto *self = loop->engine(serial))
                self->answered(id, [&](JSContext *c) { return newText(c, json); }, error);
        });
    });
    return JS_UNDEFINED;
}

JSValue Engine::newBody(JSContext *js, const Body &body) {
    const auto id = QString::number(++m_lastBody);
    m_bodies.insert(id, body);
    auto out = JS_NewObject(js);
    JS_SetPropertyStr(js, out, "bodyID", newText(js, id));
    JS_SetPropertyStr(js, out, "sessionID", JS_NewString(js, "scancore"));
    return out;
}

// The host half of Mana's bridge (its BridgeOperation).
JSValue Engine::send(JSContext *js, int argc, JSValueConst *argv) {
    int id = 0;
    if (argc < 2 || JS_ToInt32(js, &id, argv[0]) || !JS_IsObject(argv[1]))
        return JS_ThrowTypeError(js, "Invalid request.");
    const auto message = argv[1];
    const auto object = [js] { return JS_NewObject(js); };
    const auto gone = [js] { return JS_ThrowTypeError(js, "The response is no longer there."); };
    const auto refused = [js](const Error &e) {
        auto error = JS_NewError(js);
        JS_SetPropertyStr(js, error, "name", JS_NewString(js, "OperationError"));
        JS_SetPropertyStr(js, error, "message", newText(js, e.message()));
        return JS_Throw(js, error);
    };
    switch (int(numberAt(js, message, "operation", -1))) {
    case 0: return fetch(js, id, message);
    case 1: { // Read
        const auto body = m_bodies.constFind(textAt(js, message, "bodyID"));
        if (body == m_bodies.cend())
            return gone();
        auto out = object();
        switch (int(numberAt(js, message, "reader"))) {
        case 1: JS_SetPropertyStr(js, out, "value", newText(js, QString::fromLatin1(body->bytes.toBase64()))); break;
        case 2: JS_SetPropertyStr(js, out, "bytes", newBytes(js, body->bytes)); break;
        default: JS_SetPropertyStr(js, out, "value", newText(js, plugins::decodeText(body->bytes, plugins::charsetOf(body->type))));
        }
        return out;
    }
    case 2: // Release
        m_bodies.remove(textAt(js, message, "bodyID"));
        return object();
    case 3: // Cancel
        if (const auto flag = m_fetches.take(textAt(js, message, "requestID")))
            flag->store(true);
        return object();
    case 4: { // CreateBody
        const Value bytes(js, JS_GetPropertyStr(js, message, "bytes"));
        return newBody(js, {JS_IsObject(bytes) ? bytesOf(js, bytes) : QByteArray::fromBase64(textAt(js, message, "value").toLatin1()), {},
                            textAt(js, message, "operationID")});
    }
    case 8: { // EndOperation
        const auto operation = textAt(js, message, "operationID");
        const Value keep(js, JS_GetPropertyStr(js, message, "keepBodyIDs"));
        QSet<QString> kept;
        const int count = JS_IsObject(keep) ? int(numberAt(js, keep, "length")) : 0;
        for (int i = 0; i < count; ++i) {
            const Value one(js, JS_GetPropertyUint32(js, keep, uint32_t(i)));
            kept.insert(textOf(js, one));
        }
        m_bodies.removeIf([&](const QHash<QString, Body>::iterator &it) { return it->operation == operation && !kept.contains(it.key()); });
        return object();
    }
    case 9: { // Decrypt
        const auto spec = QJsonDocument::fromJson(textAt(js, message, "spec").toUtf8()).object();
        try {
            if (const auto held = textAt(js, message, "bodyID"); !held.isEmpty()) {
                const auto body = m_bodies.constFind(held);
                if (body == m_bodies.cend())
                    return gone();
                const auto plain = decrypt(spec, body->bytes);
                const auto type = pictureType(plain);
                auto out = newBody(js, {plain, type.toLatin1(), textAt(js, message, "operationID")});
                if (!type.isEmpty())
                    JS_SetPropertyStr(js, out, "contentType", newText(js, type));
                return out;
            }
            const Value bytes(js, JS_GetPropertyStr(js, message, "bytes"));
            auto out = object();
            JS_SetPropertyStr(js, out, "bytes",
                              newBytes(js, decrypt(spec, JS_IsObject(bytes) ? bytesOf(js, bytes)
                                                                            : QByteArray::fromBase64(textAt(js, message, "value").toLatin1()))));
            return out;
        } catch (const Error &e) {
            return refused(e);
        }
    }
    case 10: { // DeriveKey: may take a while, so not here.
        const auto spec = QJsonDocument::fromJson(textAt(js, message, "spec").toUtf8()).object();
        fanoutPool().start([loop = m_loop, serial = m_serial, id, spec] {
            const auto key = QString::fromLatin1(deriveKey(spec).toBase64());
            loop->post([loop, serial, id, key] {
                if (auto *self = loop->engine(serial))
                    self->answered(id, [&](JSContext *c) {
                        auto out = JS_NewObject(c);
                        JS_SetPropertyStr(c, out, "value", newText(c, key));
                        return out;
                    }, {});
            });
        });
        return JS_UNDEFINED;
    }
    default: return object(); // RetainBody, Invalidate, BeginOperation
    }
}

JSValue Engine::fetch(JSContext *js, int id, JSValueConst message) {
    static const char *const kMethods[] = {"GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"};
    Request request;
    request.url = QUrl(textAt(js, message, "url"));
    request.method = kMethods[std::clamp(int(numberAt(js, message, "method")), 0, 6)];
    request.timeoutMs = int(std::clamp(numberAt(js, message, "timeoutMs", 30000), 1000.0, 120000.0));
    const bool picture = numberAt(js, message, "origin") > 0;
    if (picture) {
        request.lane = Lane::Images;
        request.maxBytes = 48 * 1024 * 1024;
    }
    // A pass is only good for the browser it was given to, whatever browser
    // the source says it is.
    const bool passed = Http::passedCheck(request.url);
    bool named = false, accepts = false;
    const auto headers = mapAt(js, message, "headers");
    for (auto it = headers.begin(); it != headers.end(); ++it) {
        if (it.key().compare(QLatin1String("user-agent"), Qt::CaseInsensitive) == 0) {
            if (passed)
                continue;
            named = true;
        }
        accepts = accepts || it.key().compare(QLatin1String("accept"), Qt::CaseInsensitive) == 0;
        request.headers.append({it.key().toLatin1(), it.value().toUtf8()});
    }
    if (!named)
        request.headers.append({"User-Agent", Http::checkAgent()});
    if (picture && !accepts)
        request.headers.append({QByteArray("Accept"), QByteArray(Http::ImageAccept)});
    {
        const Value bytes(js, JS_GetPropertyStr(js, message, "bytes"));
        request.body = JS_IsObject(bytes) ? bytesOf(js, bytes) : textAt(js, message, "body").toUtf8();
    }
    request.guard = plugins::reachRefusal;
    const auto name = textAt(js, message, "requestID"), operation = textAt(js, message, "operationID");
    const auto cancel = std::make_shared<std::atomic_bool>(false);
    m_fetches.insert(name, cancel);
    // Waiting for the site holds a pool thread, not this one.
    fanoutPool().start([loop = m_loop, serial = m_serial, id, name, operation, request, cancel, key = m_source.key] {
        CancelScope scope(cancel);
        static const bool trace = qEnvironmentVariableIsSet("SCANCORE_PLUGIN_TRACE");
        QElapsedTimer timer;
        timer.start();
        Response response;
        QString error = plugins::refusal(request.url);
        if (error.isEmpty()) {
            try {
                response = Http::send(request);
            } catch (const Error &e) {
                error = e.message().isEmpty() ? QStringLiteral("The site could not be reached.") : e.message();
            }
        }
        if (trace)
            qInfo().noquote() << "mana" << key << request.method << request.url.toString() << "->" << response.status << response.body.size() << "bytes"
                              << timer.elapsed() << "ms" << error
                              << (response.status >= 400 ? QString::fromUtf8(response.body.left(200)).simplified() : QString());
        loop->post([=] {
            auto *self = loop->engine(serial);
            if (!self)
                return;
            self->m_fetches.remove(name);
            self->answered(id, [&](JSContext *c) {
                auto out = self->newBody(c, {response.body, response.contentType, operation});
                JS_SetPropertyStr(c, out, "status", JS_NewInt32(c, response.status));
                JS_SetPropertyStr(c, out, "url", newText(c, response.finalUrl.toString(QUrl::FullyEncoded)));
                QHash<QByteArray, QByteArray> joined;
                for (const auto &[header, value] : response.headers) {
                    auto &all = joined[header.toLower()];
                    all = all.isEmpty() ? value : all + ", " + value;
                }
                // Checks SCANCORE knows and Mana's own test for them does not.
                if (response.isChallenge())
                    joined.insert("cf-mitigated", "challenge");
                auto map = JS_NewObject(c);
                for (auto it = joined.begin(); it != joined.end(); ++it)
                    // (Qt gives several of one name, cookies above all, on lines of their own.)
                    JS_SetPropertyStr(c, map, it.key().constData(), newText(c, QString::fromUtf8(it.value()).replace(QLatin1Char('\n'), QLatin1String(", "))));
                JS_SetPropertyStr(c, out, "headers", map);
                return out;
            }, error);
        });
    });
    return JS_UNDEFINED;
}

} // namespace

// ---------------------------------------------------------------- Script
Answer Script::call(const SourceRef &source, const QString &method, const QJsonObject &params, int timeoutMs) {
    auto *loop = pool().of(source.key);
    auto pending = std::make_shared<Pending>();
    loop->post([loop, source, method, params, pending] { loop->engine(source)->start(method, params, pending); });
    QElapsedTimer clock;
    clock.start();
    QMutexLocker lock(&pending->mutex);
    while (!pending->finished) {
        pending->done.wait(&pending->mutex, 100);
        if (pending->finished)
            break;
        const bool cancelled = CancelScope::cancelled();
        if (cancelled || clock.elapsed() > timeoutMs) {
            lock.unlock();
            loop->post([loop, source, pending] { loop->engine(source)->cancel(pending); });
            throw cancelled ? Error(QStringLiteral("Cancelled"), 499) : Error(QObject::tr("The extension took too long to answer."), 504);
        }
    }
    if (!pending->ok)
        throw Error(pending->error.isEmpty() ? QObject::tr("The extension failed.") : pending->error, pending->status, pending->verifyUrl);
    return pending->answer;
}

void Script::setPages(std::function<void(const QJsonObject &, PageAnswer)> open) {
    QMutexLocker lock(&g_pagesMutex);
    g_pages = std::move(open);
}

void Script::unload(const QString &key) {
    auto *loop = pool().of(key);
    loop->post([loop, key] { loop->unload(key); });
}

} // namespace sc::mana
