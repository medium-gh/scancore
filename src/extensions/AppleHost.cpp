#include "AppleHost.h"

#include "core/Http.h"

#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>

#include <algorithm>
#include <mutex>
#include <vector>

#ifdef Q_OS_IOS
#include <dlfcn.h>
#endif

namespace sc::ext {

namespace {

// The host that answers arrive for; replaced when the app sets up another.
std::mutex g_mutex;
std::weak_ptr<AppleHost> g_current;

// Texts for a C function, which wants them all at once.
class Texts {
public:
    explicit Texts(const QStringList &list) {
        for (const auto &text : list)
            m_bytes.push_back(QFile::encodeName(text));
        for (const auto &bytes : m_bytes)
            m_list.push_back(bytes.constData());
    }
    const char *const *data() const { return m_list.data(); }
    int size() const { return int(m_list.size()); }

private:
    std::vector<QByteArray> m_bytes;
    std::vector<const char *> m_list;
};

} // namespace

struct AppleHost::State {
    Java java;
    Launch launch;
    std::once_flag started;
    QString why; // it did not start, or is over
    std::mutex mutex;
};

AppleHost::AppleHost(Java java, Launch launch) : m_state(std::make_unique<State>()) {
    m_state->java = java;
    m_state->launch = std::move(launch);
}

AppleHost::~AppleHost() = default;

std::shared_ptr<AppleHost> AppleHost::create(Java java, Launch launch) {
    std::shared_ptr<AppleHost> host(new AppleHost(java, std::move(launch)));
    std::lock_guard lock(g_mutex);
    g_current = host;
    return host;
}

std::shared_ptr<AppleHost> AppleHost::create(Launch launch) {
#ifdef Q_OS_IOS
    const auto frameworks = launch.app + QStringLiteral("/Frameworks/");
    if (!QFile::exists(frameworks + QStringLiteral("Java.framework/Java")))
        return nullptr;
    void *library = dlopen(QFile::encodeName(frameworks + QStringLiteral("ExtensionRunner.framework/ExtensionRunner")).constData(), RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        qWarning("Extension host: %s", dlerror());
        return nullptr;
    }
    Java java;
    java.start = reinterpret_cast<decltype(java.start)>(dlsym(library, "scancore_java_start"));
    java.send = reinterpret_cast<decltype(java.send)>(dlsym(library, "scancore_java_send"));
    java.memory = reinterpret_cast<decltype(java.memory)>(dlsym(library, "scancore_java_memory"));
    if (java.start && java.send && java.memory)
        return create(java, std::move(launch));
#else
    Q_UNUSED(launch)
#endif
    return nullptr;
}

QStringList AppleHost::options(const Launch &launch, quint64 left) {
    // Java shares what iOS lets the app have with pages, pictures and video:
    // a quarter of what is left now, and enough to work at all.
    const auto heap = left ? std::clamp<quint64>((left >> 20) / 4, 96, 512) : 256;
    const auto frameworks = launch.app + QStringLiteral("/Frameworks/");
    const auto jars = launch.app + QStringLiteral("/ExtensionHost/jars");
    QStringList path;
    for (const auto &jar : QDir(jars).entryList({QStringLiteral("*.jar")}, QDir::Files, QDir::Name))
        path.append(jars + QLatin1Char('/') + jar);
    return {
        QStringLiteral("-Xmx%1m").arg(heap),
        // Large as on computers: Java's regular expressions recurse per
        // character, and some extensions run theirs over whole pages.
        QStringLiteral("-Xss16m"),
        // The app's own signals stay the app's.
        QStringLiteral("-Xrs"),
        // Memory goes back to the app once it is not needed.
        QStringLiteral("-XX:+UseSerialGC"), QStringLiteral("-XX:MinHeapFreeRatio=10"), QStringLiteral("-XX:MaxHeapFreeRatio=25"),
        QStringLiteral("-XX:CompressedClassSpaceSize=64m"),
        QStringLiteral("-XX:+DisplayVMOutputToStderr"),
        QStringLiteral("-XX:ErrorFile=") + QFileInfo(launch.log).path() + QStringLiteral("/java-crash.log"),
        QStringLiteral("-Dfile.encoding=UTF-8"), QStringLiteral("--sun-misc-unsafe-memory-access=allow"),
        QStringLiteral("-Dcom.dokar.quickjs.library.path=") + frameworks + QStringLiteral("QuickJS.framework"), QStringLiteral("-Dcom.dokar.quickjs.library.name=QuickJS"),
        QStringLiteral("-Dorg.sqlite.lib.path=") + frameworks + QStringLiteral("SQLite.framework"), QStringLiteral("-Dorg.sqlite.lib.name=SQLite"),
        QStringLiteral("-Djava.io.tmpdir=") + QDir::tempPath(), QStringLiteral("-Duser.home=") + QDir::homePath(),
        QStringLiteral("-Djava.class.path=") + path.join(QLatin1Char(':')),
    };
}

void AppleHost::said(const char *line, void *) {
    std::shared_ptr<AppleHost> host;
    {
        std::lock_guard lock(g_mutex);
        host = g_current.lock();
    }
    if (!host)
        return;
    if (line)
        return host->receive(QByteArray(line));
    {
        std::lock_guard lock(host->m_state->mutex);
        host->m_state->why = QObject::tr("The extension host stopped.");
    }
    host->failAll(QObject::tr("The extension host stopped."));
}

QJsonValue AppleHost::call(const QString &method, const QJsonObject &params) {
    // On the worker thread asking, not at app start: some seconds.
    std::call_once(m_state->started, [this] {
        const auto &launch = m_state->launch;
        QDir().mkpath(launch.root);
        QDir().mkpath(QFileInfo(launch.log).path());
        quint64 used = 0, left = 0;
        m_state->java.memory(&used, &left);
        QElapsedTimer timer;
        timer.start();
        const Texts options(AppleHost::options(launch, left));
        const Texts arguments({QStringLiteral("--root"), launch.root, QStringLiteral("--log"), launch.log, QStringLiteral("--user-agent"), launch.userAgent,
                               QStringLiteral("--app-version"), launch.appVersion});
        const auto library = QFile::encodeName(launch.app + QStringLiteral("/Frameworks/Java.framework/Java"));
        if (const char *why = m_state->java.start(library.constData(), "com/mediumdev/scancore/host/desktop/Embedded", options.data(), options.size(), arguments.data(),
                                                  arguments.size(), &AppleHost::said, nullptr)) {
            qWarning("Extension host: %s", why);
            std::lock_guard lock(m_state->mutex);
            m_state->why = QStringLiteral("The extension host could not start.");
            return;
        }
        quint64 now = 0;
        m_state->java.memory(&now, &left);
        qInfo("Extension host: started in %lld ms, %lld MB, %lld MB left", (long long)timer.elapsed(), ((long long)now - (long long)used) >> 20, (long long)(left >> 20));
    });
    {
        std::lock_guard lock(m_state->mutex);
        if (!m_state->why.isEmpty())
            throw Error(m_state->why, 503);
    }
    return LineHost::call(method, params);
}

void AppleHost::sendLine(const QByteArray &line) { m_state->java.send(line.trimmed().constData()); }

} // namespace sc::ext
