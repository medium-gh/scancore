#include "AppleHost.h"

#include "core/Http.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <QUuid>

#include <chrono>

#ifdef Q_OS_IOS
#include <QOperatingSystemVersion>
#include <dlfcn.h>
#endif

namespace sc::ext {

// One helper process, from its start to its end.
struct AppleHost::Run {
    AppleHost *owner = nullptr;
    void *link = nullptr;
    std::atomic<bool> ready{false};
    std::atomic<bool> gone{false};
    QString why;                     // it is gone
    QString pictures;                // where the host may write them
    QHash<QString, QString> handed;  // our file (as it was) -> the helper's
};

std::optional<AppleHost::Link> AppleHost::find() {
#ifdef Q_OS_IOS
    if (QOperatingSystemVersion::current() < QOperatingSystemVersion(QOperatingSystemVersion::IOS, 26))
        return std::nullopt;
    const auto path = QFile::encodeName(QCoreApplication::applicationDirPath() + QStringLiteral("/Frameworks/ExtensionLink.framework/ExtensionLink"));
    if (!QFile::exists(QFile::decodeName(path)))
        return std::nullopt;
    void *library = dlopen(path.constData(), RTLD_NOW | RTLD_LOCAL);
    if (!library) {
        qWarning("Extension helper: %s", dlerror());
        return std::nullopt;
    }
    Link link;
    link.open = reinterpret_cast<decltype(link.open)>(dlsym(library, "scancore_helper_open"));
    link.send = reinterpret_cast<decltype(link.send)>(dlsym(library, "scancore_helper_send"));
    link.close = reinterpret_cast<decltype(link.close)>(dlsym(library, "scancore_helper_close"));
    if (link.open && link.send && link.close)
        return link;
#endif
    return std::nullopt;
}

AppleHost::AppleHost(Link link, Launch launch) : m_link(link), m_launch(std::move(launch)), m_idle(new QTimer) {
    m_idle->setSingleShot(true);
    m_idle->setInterval(10 * 60 * 1000);
    QObject::connect(m_idle, &QTimer::timeout, m_idle, [this] {
        if (busy() || hostHeld()) {
            m_idle->start();
            return;
        }
        std::shared_ptr<Run> run;
        {
            std::lock_guard lock(m_mutex);
            run.swap(m_run);
        }
        if (run) {
            ++m_ending;
            QThreadPool::globalInstance()->start([this, run] {
                end(run);
                --m_ending;
            });
        }
    });
    if (auto *app = QCoreApplication::instance())
        m_idle->moveToThread(app->thread());
}

AppleHost::~AppleHost() {
    m_idle->disconnect();
    m_idle->deleteLater();
    stop();
    while (m_ending)
        QThread::msleep(10);
}

void AppleHost::setIdleTimeout(int ms) { m_idle->setInterval(ms); }

std::shared_ptr<AppleHost::Run> AppleHost::running() const {
    std::lock_guard lock(m_mutex);
    return m_run;
}

std::shared_ptr<AppleHost::Run> AppleHost::started() {
    // One call starts it, the others wait for that.
    while (!m_starting.try_lock_for(std::chrono::milliseconds(50))) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
    }
    std::lock_guard starting(m_starting, std::adopt_lock);
    auto run = running();
    if (run && run->ready)
        return run;
    if (!run) {
        run = std::make_shared<Run>();
        run->owner = this;
        {
            std::lock_guard lock(m_mutex);
            m_run = run;
        }
        void *link = m_link.open([](const char *text, void *context) { static_cast<Run *>(context)->owner->receive(QByteArray(text)); },
                                 [](const char *text, void *context) {
                                     auto *run = static_cast<Run *>(context);
                                     run->owner->lost(run, QString::fromUtf8(text));
                                 },
                                 run.get());
        bool gone;
        {
            std::lock_guard lock(m_mutex);
            run->link = link;
            gone = run->gone;
        }
        if (gone) {
            m_link.close(link);
            throw Error(run->why, 503);
        }
    }
    const auto answer = LineHost::call(QStringLiteral("helper.start"), {{"userAgent", m_launch.userAgent}, {"appVersion", m_launch.appVersion}});
    run->pictures = answer.toObject().value(QStringLiteral("pictures")).toString();
    run->ready = true;
    return run;
}

QJsonValue AppleHost::call(const QString &method, const QJsonObject &params) {
    for (bool again = false;; again = true) {
        const auto run = started();
        QMetaObject::invokeMethod(m_idle, [idle = m_idle] { idle->start(); });
        try {
            return callOn(run, method, params);
        } catch (const Error &) {
            if (again || !run->gone || CancelScope::cancelled())
                throw;
        }
    }
}

QJsonValue AppleHost::callOn(const std::shared_ptr<Run> &run, const QString &method, QJsonObject params) {
    const auto apk = params.value(QStringLiteral("apk")).toString();
    if (!apk.isEmpty())
        params.insert(QStringLiteral("apk"), handed(run, apk, params.value(QStringLiteral("pkg")).toString()));
    const auto target = params.value(QStringLiteral("target")).toString();
    if (target.isEmpty())
        return LineHost::call(method, params);

    const auto name = QUuid::createUuid().toString(QUuid::Id128);
    params.insert(QStringLiteral("target"), run->pictures + QLatin1Char('/') + name);
    const auto result = LineHost::call(method, params);
    const auto picture = LineHost::call(QStringLiteral("helper.take"), {{"name", name}}).toObject();
    const auto bytes = QByteArray::fromBase64(picture.value(QStringLiteral("base64")).toString().toLatin1());
    // Whole or not at all, as the host does it on other systems.
    QFile part(target + QStringLiteral(".part"));
    if (!part.open(QIODevice::WriteOnly) || part.write(bytes) != bytes.size() || !part.flush()) {
        part.remove();
        throw Error(QStringLiteral("Could not write to the app data folder."));
    }
    part.close();
    QFile::remove(target);
    if (!part.rename(target)) {
        part.remove();
        throw Error(QStringLiteral("Could not write to the app data folder."));
    }
    return result;
}

// The extension's file as the helper has it, sent there when it does not:
// kept under the package's name and what is in it.
QString AppleHost::handed(const std::shared_ptr<Run> &run, const QString &path, const QString &pkg) {
    const QFileInfo info(path);
    const auto state = QStringLiteral("%1|%2|%3").arg(path).arg(info.size()).arg(info.lastModified().toMSecsSinceEpoch());
    {
        std::lock_guard lock(m_mutex);
        if (const auto known = run->handed.value(state); !known.isEmpty())
            return known;
    }
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return path; // The host says that it is missing.
    const auto bytes = file.readAll();
    auto name = pkg.isEmpty() ? info.completeBaseName() : pkg;
    for (auto &letter : name)
        if (!letter.isLetterOrNumber() && letter != QLatin1Char('.') && letter != QLatin1Char('_') && letter != QLatin1Char('-'))
            letter = QLatin1Char('_');
    if (name.startsWith(QLatin1Char('.')))
        name.prepend(QLatin1Char('_'));
    name += QLatin1Char('@') + QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex().left(16)) + QLatin1Char('.') + info.suffix();
    const auto method = QStringLiteral("helper.keep");
    auto there = LineHost::call(method, {{"name", name}}).toObject().value(QStringLiteral("path")).toString();
    if (there.isEmpty())
        there = LineHost::call(method, {{"name", name}, {"base64", QString::fromLatin1(bytes.toBase64())}}).toObject().value(QStringLiteral("path")).toString();
    std::lock_guard lock(m_mutex);
    run->handed.insert(state, there);
    return there;
}

void AppleHost::sendLine(const QByteArray &line) {
    const auto run = running();
    void *link = nullptr;
    if (run) {
        std::lock_guard lock(m_mutex);
        link = run->gone ? nullptr : run->link;
    }
    if (link)
        m_link.send(link, line.constData());
    // (A line with id 0 waits for nothing: a cancelled call, an answer.)
    else if (!line.startsWith("{\"id\":0,"))
        failAll(QObject::tr("The extension host stopped."));
}

void AppleHost::lost(Run *run, const QString &why) {
    std::shared_ptr<Run> mine;
    bool opened;
    {
        std::lock_guard lock(m_mutex);
        run->why = why;
        run->gone = true;
        opened = run->link != nullptr;
        if (m_run.get() == run)
            m_run.swap(mine);
    }
    qWarning("Extension helper: %s", qPrintable(why));
    // Not from the link's own thread, which this is.
    if (mine && opened)
        QThreadPool::globalInstance()->start([close = m_link.close, mine] { close(mine->link); });
    if (mine)
        failAll(why);
}

// A run that is no longer m_run: told to finish what it keeps, then closed.
void AppleHost::end(const std::shared_ptr<Run> &run) {
    if (!run->link)
        return;
    if (!run->gone)
        m_link.send(run->link, "{\"id\":0,\"method\":\"shutdown\"}\n");
    for (int i = 0; i < 30 && !run->gone; ++i)
        QThread::msleep(50);
    m_link.close(run->link);
}

void AppleHost::stop() {
    std::shared_ptr<Run> run;
    {
        std::lock_guard lock(m_mutex);
        run.swap(m_run);
        // Still being opened: started() closes it.
        if (run && !run->link) {
            run->why = QStringLiteral("The extension host was stopped.");
            run->gone = true;
        }
    }
    if (!run)
        return;
    end(run);
    failAll(QStringLiteral("The extension host was stopped."));
}

} // namespace sc::ext
