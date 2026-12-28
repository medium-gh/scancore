#include "Extensions.h"

#include "App.h"
#include "CrashLog.h"
#include "Images.h"
#include "WebBridge.h"
#include "core/Http.h"
#include "extensions/AppleHost.h"
#include "extensions/ExtensionSource.h"
#ifdef SCANCORE_HAVE_ANDROID_HOST
#include "extensions/JniHost.h"
#endif
#include "extensions/Health.h"
#include "extensions/Manager.h"
#include "extensions/ProcessHost.h"
#include "core/Database.h"
#include "core/Profiles.h"
#include "core/Parallel.h"
#include "core/Text.h"
#include "extensions/Runtime.h"
#include "mana/ManaHost.h"
#include "sources/SourceTest.h"
#include "sources/anime/Registry.h"
#include "sources/comics/Registry.h"
#include "sources/novels/Registry.h"
#include "sources/servers/Servers.h"

#include <QBuffer>
#include <QObject>
#include <QPainter>
#include <QThreadPool>

#include <QTimer>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QSysInfo>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QLocale>
#include <QMutex>
#include <QRegularExpression>

namespace sc {

#ifndef SCANCORE_HOST_DEV_LIB
#define SCANCORE_HOST_DEV_LIB ""
#endif

namespace {

// The extension host's start-up: the installed runtime, else (development
// builds) the host built from host/.
ext::ProcessHost::Launch hostLaunch() {
    const auto data = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    const auto bundled = ext::Runtime::bundledDir();
    auto launch = ext::ProcessHost::find(ext::Runtime::activeDir(), QStringLiteral(SCANCORE_HOST_DEV_LIB),
                                         bundled.isEmpty() ? QString() : data + QStringLiteral("/extensions/host.jsa"));
    launch.root = data + QStringLiteral("/extensions/host");
    launch.userAgent = QString::fromUtf8(Http::userAgent());
    launch.appVersion = QCoreApplication::applicationVersion();
    return launch;
}

std::shared_ptr<ext::ProcessHost> processHost() { return std::dynamic_pointer_cast<ext::ProcessHost>(ext::host(ext::Kind::Mihon)); }

// A page that came cut into tiles, put together (mana::ManaHost::setPuzzle).
QByteArray solvePuzzle(const QByteArray &picture, const mana::ManaHost::Tiles &where) {
    const auto cut = decodeImage(picture);
    const auto plan = where(cut.size());
    const auto commands = plan.value("commands").toArray();
    if (commands.isEmpty())
        return picture;
    const auto rect = [](const QJsonObject &o) {
        const auto at = o.value("origin").toObject(), size = o.value("size").toObject();
        return QRectF(at.value("x").toDouble(), at.value("y").toDouble(), size.value("width").toDouble(), size.value("height").toDouble());
    };
    const auto asked = plan.value("size").toObject();
    const QSize size(asked.value("width").toInt(cut.width()), asked.value("height").toInt(cut.height()));
    if (size.isEmpty() || size.width() > 20000 || size.height() > 60000)
        return picture;
    QImage whole(size, QImage::Format_RGB32);
    // What no tile covers keeps the page's own picture.
    whole.fill(Qt::white);
    QPainter painter(&whole);
    painter.drawImage(0, 0, cut);
    for (const auto &command : commands)
        painter.drawImage(rect(command.toObject().value("destination").toObject()), cut, rect(command.toObject().value("source").toObject()));
    painter.end();
    QByteArray out;
    QBuffer buffer(&out);
    buffer.open(QIODevice::WriteOnly);
    whole.save(&buffer, "JPEG", 95);
    return out.isEmpty() ? picture : out;
}

} // namespace

Extensions::Extensions(QObject *parent) : QObject(parent) {
    // The Python novel-site pack older versions could download (about
    // 400 MB) is gone: removed in the background.
    const QString pack = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/lncrawl");
    if (QDir(pack).exists())
        QThreadPool::globalInstance()->start([pack] { QDir(pack).removeRecursively(); });
    // Many sources may answer at once: told once a second.
    m_healthTimer.setSingleShot(true);
    m_healthTimer.setInterval(1000);
    connect(&m_healthTimer, &QTimer::timeout, this, [this] {
        m_healthPending = false;
        ++m_healthRevision;
        emit healthChanged();
    });
    ext::health::onChange([this] {
        if (!m_healthPending.exchange(true))
            QMetaObject::invokeMethod(this, [this] { m_healthTimer.start(); });
    });
}

Extensions *Extensions::instance() {
    static auto *extensions = [] {
        auto *created = new Extensions;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return extensions;
}

void Extensions::startHost() {
    // Mana's sources run in the app itself, on every system.
    ext::setHost(ext::Kind::Mana, std::make_shared<mana::ManaHost>());
    mana::ManaHost::setPuzzle(solvePuzzle);
    serveSourcePages();
    ext::ExtensionSource::installImageWriter();
    // One host runs comic (Mihon) and anime (Aniyomi, CloudStream) extensions.
#if defined(SCANCORE_HAVE_ANDROID_HOST)
    // Built into the APK: nothing to download.
    const std::shared_ptr<ext::Host> host =
        ext::JniHost::create({QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/host"),
                              QString::fromUtf8(Http::userAgent()), QCoreApplication::applicationVersion()});
    ext::setHost(ext::Kind::Mihon, host);
    ext::setHost(ext::Kind::Aniyomi, host);
    ext::setHost(ext::Kind::CloudStream, host);
    ext::setHost(ext::Kind::Echo, host);
#elif defined(Q_OS_IOS)
    // Its Java is in the package (tools/ios/extensions). A copy built without
    // it says of the extensions that need it that they cannot run.
    std::shared_ptr<ext::Host> host = ext::AppleHost::create({QCoreApplication::applicationDirPath(),
        QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/host"),
        QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/extensions/java.log"),
        QString::fromUtf8(Http::userAgent()), QCoreApplication::applicationVersion()});
    if (!host)
        host = std::make_shared<ext::ProcessHost>(ext::ProcessHost::Launch{});
    ext::setHost(ext::Kind::Mihon, host);
    ext::setHost(ext::Kind::Aniyomi, host);
    ext::setHost(ext::Kind::CloudStream, host);
    ext::setHost(ext::Kind::Echo, host);
#elif !defined(Q_OS_ANDROID)
    ext::Runtime::setDir(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/runtime"));
    const auto host = std::make_shared<ext::ProcessHost>(hostLaunch());
    ext::setHost(ext::Kind::Mihon, host);
    ext::setHost(ext::Kind::Aniyomi, host);
    ext::setHost(ext::Kind::CloudStream, host);
    ext::setHost(ext::Kind::Echo, host);
    // A runtime from an older SCANCORE runs an older host (issue #14: lib
    // values it could not read, no anime): the user chose to have one, so
    // its replacement downloads by itself.
    // The app carries its runtime: one downloaded before is not needed.
    if (!ext::Runtime::bundledDir().isEmpty() && QFileInfo::exists(ext::Runtime::dir()))
        QThreadPool::globalInstance()->start([] { ext::Runtime::remove(); });
    else if (ext::Runtime::outdated()) {
        auto *update = installRuntime();
        connect(update, &Task::changed, update, [update] {
            if (!update->loading())
                qInfo() << "Extensions runtime update:" << (update->ok() ? QStringLiteral("installed") : update->error());
        });
    }
#endif
    // Development hook: SCANCORE_START {"extensions": {"repo": url,
    // "install": [package or "lnreader:<id>", …]}} adds a repository and
    // installs from it, for smoke tests against a local test repository.
    const auto start = App::instance()->startAction().value(QStringLiteral("extensions")).toMap();
    if (start.isEmpty())
        return;
    auto *task = Task::run([start]() -> QVariant {
        ext::Manager::add(ext::Manager::preview(start.value(QStringLiteral("repo")).toString()));
        // "pkg" (a Mihon extension) or "<kind>:pkg" ("lnreader:fixture").
        for (const auto &pkg : start.value(QStringLiteral("install")).toStringList()) {
            const auto kind = pkg.contains(QLatin1Char(':')) ? ext::kindFrom(pkg.section(QLatin1Char(':'), 0, 0)) : std::nullopt;
            ext::Manager::install(kind.value_or(ext::Kind::Mihon), kind ? pkg.section(QLatin1Char(':'), 1) : pkg);
        }
        return true;
    });
    connect(task, &Task::changed, task, [task] {
        if (!task->loading())
            qInfo() << "Start extensions:" << (task->ok() ? QStringLiteral("installed") : task->error());
    });
}

void Extensions::stopHost() {
    if (auto host = processHost())
        host->stop();
    ext::setHost(ext::Kind::Mihon, nullptr);
    ext::setHost(ext::Kind::Aniyomi, nullptr);
    ext::setHost(ext::Kind::CloudStream, nullptr);
    ext::setHost(ext::Kind::Echo, nullptr);
    ext::setHost(ext::Kind::Mana, nullptr);
}

bool Extensions::runtimeAvailable() const { return !ext::Runtime::platform().isEmpty(); }

bool Extensions::runtimeBundled() const { return !ext::Runtime::bundledDir().isEmpty(); }

bool Extensions::runtimeInstalled() const {
    auto host = ext::host(ext::Kind::Mihon);
    return host && host->available();
}

Task *Extensions::installRuntime() {
    m_busy = true;
    m_busyWith = QStringLiteral("runtime");
    m_status = QStringLiteral("Starting…");
    emit changed();
    auto *task = Task::run([this]() -> QVariant {
        // The running host holds the old runtime's files: it keeps working
        // while the new one downloads and stops just before the swap.
        ext::Runtime::install([this](const QString &status) { setStatus(status); }, [] {
            if (auto host = processHost())
                host->stop();
        });
        if (auto host = processHost())
            host->setLaunch(hostLaunch());
        return true;
    });
    connect(task, &Task::changed, this, [this, task] {
        if (task->loading())
            return;
        m_busy = false;
        m_status = task->ok() ? QString() : task->error();
        emit changed();
    });
    return task;
}

void Extensions::removeRuntime() {
    if (auto host = processHost())
        host->stop();
    ext::Runtime::remove();
    if (auto host = processHost())
        host->setLaunch(hostLaunch());
    emit changed();
}

void Extensions::setStatus(const QString &status) {
    QMetaObject::invokeMethod(this, [this, status] {
        m_status = status;
        emit changed();
    });
}

// ---------------------------------------------------------------- the Extensions page

namespace {

QMutex g_previewMutex;
QHash<QString, ext::RepositoryPreview> g_previews;

std::optional<ext::Kind> kindOf(const QString &name) { return name.isEmpty() ? std::nullopt : ext::kindFrom(name); }

ext::Kind requireKind(const QString &name) {
    const auto kind = ext::kindFrom(name);
    if (!kind)
        throw Error(QObject::tr("Unknown kind of extension."));
    return *kind;
}

// Language names as the extension lists show them: "Português (Brasil)",
// "Multi" for extensions with sources in several languages.
bool isManyLanguages(const QString &code) {
    const auto lower = code.toLower();
    return lower.isEmpty() || lower == QLatin1String("all") || lower == QLatin1String("multi");
}
QString extensionLanguage(const QString &code) {
    if (isManyLanguages(code))
        return QStringLiteral("Multi");
    QString name = languageName(code);
    if (name == code) {
        const QLocale locale(code);
        if (locale.language() != QLocale::C)
            name = locale.nativeLanguageName();
    }
    if (!name.isEmpty())
        name[0] = name[0].toUpper();
    if (code.contains(QLatin1Char('-')) && name != code) {
        const QLocale locale(QString(code).replace(QLatin1Char('-'), QLatin1Char('_')));
        const auto region = code.section(QLatin1Char('-'), 1);
        const auto territory = region == QLatin1String("419") ? QStringLiteral("Latinoamérica")
                               : locale.territory() != QLocale::AnyTerritory ? locale.nativeTerritoryName()
                                                                            : region;
        name += QStringLiteral(" (%1)").arg(territory);
    }
    return name;
}

QString domainOf(const QString &url) {
    auto host = QUrl(url).host();
    if (host.startsWith(QLatin1String("www.")))
        host = host.mid(4);
    return host;
}

QString warningOf(const ext::Package &p) { return p.warning == ext::ContentWarning::Nsfw ? QStringLiteral("nsfw") : QString(); }

QString libProblemText(const ext::Package &p) {
    switch (ext::libSupport(p.kind, p.lib)) {
    case ext::LibSupport::Supported:
        return p.torrent ? QObject::tr("Needs a torrent client") : QString();
    case ext::LibSupport::TooNew: return QObject::tr("Needs a newer SCANCORE");
    case ext::LibSupport::TooOld: return QObject::tr("Too old for SCANCORE");
    case ext::LibSupport::Unknown: return QObject::tr("Unknown extension version");
    }
    return {};
}

QVariantMap packageMap(const ext::Package &p) {
    const auto site = !p.site.isEmpty() ? p.site : p.sources.isEmpty() ? QString() : p.sources.first().baseUrl;
    return QVariantMap{{"id", ext::kindName(p.kind) + QLatin1Char(':') + p.pkg},
                       {"kind", ext::kindName(p.kind)},
                       {"media", ext::mediaOf(p.kind, p.mediaTypes)},
                       {"pkg", p.pkg},
                       {"name", p.name},
                       {"version", p.versionName},
                       {"lang", p.lang},
                       {"languageName", extensionLanguage(p.lang)},
                       {"icon", p.iconUrl},
                       {"nsfw", p.warning == ext::ContentWarning::Nsfw},
                       {"site", domainOf(site)},
                       {"problem", libProblemText(p)}};
}

} // namespace

void Extensions::notifyExtensionsChanged() {
    ++m_revision;
    emit extensionsChanged();
}

QString Extensions::hostLog() const {
    const auto path = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/host.log");
    return QFileInfo(path).size() > 0 ? QUrl::fromLocalFile(path).toString() : QString();
}

Task *Extensions::diagnostics() {
    const auto logPath = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/extensions/host.log");
    const bool installed = runtimeInstalled();
    const bool available = runtimeAvailable();
    return Task::run([logPath, installed, available]() -> QVariant {
        QVariantMap out{{"hostVersion", QString::fromLatin1(ext::Runtime::HostVersion)},
                        {"runtimeAvailable", available},
                        {"runtimeInstalled", installed},
                        {"system", QSysInfo::prettyProductName() + QStringLiteral(" · ") + QSysInfo::currentCpuArchitecture()},
                        {"qt", QString::fromLatin1(qVersion())}};
        if (installed) {
            try {
                const auto host = ext::requireHost(ext::Kind::Mihon);
                QElapsedTimer clock;
                clock.start();
                out.insert(QStringLiteral("host"), host->call(QStringLiteral("hello"), {}).toObject().toVariantMap());
                out.insert(QStringLiteral("hostAnswerMs"), clock.elapsed());
                out.insert(QStringLiteral("networkUse"), host->call(QStringLiteral("networkUse"), {}).toObject().toVariantMap());
            } catch (const Error &e) {
                out.insert(QStringLiteral("hostError"), e.message());
            } catch (const std::exception &e) {
                out.insert(QStringLiteral("hostError"), QString::fromUtf8(e.what()));
            }
        }
        try {
            out.insert("database", Database::scalar(QStringLiteral("PRAGMA quick_check(1)")).toString() == "ok"
                                      ? QStringLiteral("ok") : QStringLiteral("error"));
            out.insert("schema", Database::scalar(QStringLiteral("PRAGMA user_version")));
        } catch (const Error &) {
            out.insert("database", QStringLiteral("error"));
        }
        const QFileInfo cache(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
        const QStorageInfo volume(cache.absoluteFilePath());
        out.insert("cacheWritable", cache.isDir() && cache.isWritable());
        if (volume.isValid() && volume.isReady())
            out.insert("cacheFreeMiB", volume.bytesAvailable() / (1024 * 1024));
        // The last lines of the host's log (it can be long).
        QFile log(logPath);
        if (log.open(QIODevice::ReadOnly)) {
            if (log.size() > 64 * 1024)
                log.seek(log.size() - 64 * 1024);
            auto lines = QString::fromUtf8(log.readAll()).split(QLatin1Char('\n'));
            if (lines.size() > 120)
                lines = lines.mid(lines.size() - 120);
            // Seeking into a long file can start in the middle of a secret.
            if (log.size() > 64 * 1024 && !lines.isEmpty()) lines.removeFirst();
            out.insert(QStringLiteral("log"), crashlog::sanitize(lines.join(QLatin1Char('\n')).trimmed()));
        }
        return out;
    });
}

Task *Extensions::testSource(const QString &key) {
    return Task::run([key]() -> QVariant { return sourcetest::run(key, [](const QVariantList &steps) { Task::report(steps); }); });
}

QVariantList Extensions::sourceHealth() const {
    const auto records = ext::health::all();
    if (records.isEmpty())
        return {};
    const bool grown = profiles::maturity() == profiles::All;
    QHash<QString, QVariantMap> known;
    for (const auto &s : ext::Manager::sources())
        if (s.enabled && (grown || !s.nsfw))
            known.insert(s.key, {{"name", s.name}, {"language", extensionLanguage(s.lang)}, {"media", ext::mediaOf(s.kind, s.mediaTypes)}});
    for (const auto &s : servers::load())
        if (servers::isVideoServer(s.kind) || s.kind == QLatin1String("addon"))
            known.insert(QStringLiteral("aniyomi:server-") + s.id, {{"name", s.label}, {"language", QString()}, {"media", QStringLiteral("anime")}});
    QVariantList out;
    for (const auto &h : records) {
        auto row = known.value(h.key);
        if (row.isEmpty())
            continue;
        const auto state = h.state();
        QVariantList recent;
        for (const auto c : h.recent)
            recent.append(c == QLatin1Char('+'));
        row.insert("key", h.key);
        row.insert("state", state == ext::health::State::Good ? "good" : state == ext::health::State::Failing ? "failing" : "unsteady");
        row.insert("recent", recent);
        row.insert("worked", h.worked());
        row.insert("okAt", h.okAt);
        row.insert("errorAt", h.errorAt);
        row.insert("error", ext::extensionErrorText(h.error));
        row.insert("step", h.step);
        row.insert("ms", h.ms);
        out.append(row);
    }
    return out;
}

Task *Extensions::repairSource(const QString &key) {
    return Task::run([this, key]() -> QVariant {
        QString site, pkg;
        std::optional<ext::Kind> kind;
        for (const auto &s : ext::Manager::sources())
            if (s.key == key) {
                site = s.baseUrl;
                pkg = s.pkg;
                kind = s.kind;
            }
        if (!site.isEmpty())
            try {
                ext::ExtensionSource::forgetCookies(site);
            } catch (const Error &) {
                // The host is not up: it has no cookies in memory either.
            }
        Database::exec(QStringLiteral("DELETE FROM cache WHERE instr(key, ?) > 0"), {key});
        bool updated = false;
        if (kind) {
            try {
                if (const auto repo = ext::Manager::repositoryOf(*kind, pkg); !repo.isEmpty())
                    ext::Manager::refresh(repo);
            } catch (const Error &) {
                // Kept with the repository as its error.
            }
            for (const auto &i : ext::Manager::updates())
                if (i.package.kind == *kind && i.package.pkg == pkg && i.trusted) {
                    const auto id = ext::kindName(*kind) + QLatin1Char(':') + pkg;
                    setInstalling(id, true);
                    try {
                        ext::Manager::install(*kind, pkg);
                        updated = true;
                    } catch (const Error &) {
                        // As it was: the test tells whether it works.
                    }
                    setInstalling(id, false);
                }
        }
        ext::Manager::forgetSourceError(key);
        return QVariantMap{{"updated", updated}};
    });
}

QStringList Extensions::installing() const { return QStringList(m_installing.begin(), m_installing.end()); }

int Extensions::updateCount() const {
    // Read by many bindings at once: counted once per change.
    if (m_updateCountAt != m_revision) {
        m_updateCount = int(ext::Manager::updates().size());
        m_updateCountAt = m_revision;
    }
    return m_updateCount;
}

qint64 Extensions::checkedAt() const { return Database::pref(QStringLiteral("extensions.checkedAt"), 0).toLongLong(); }

void Extensions::setInstalling(const QString &id, bool on) {
    QMetaObject::invokeMethod(this, [this, id, on] {
        if (on)
            m_installing.insert(id);
        else
            m_installing.remove(id);
        emit installingChanged();
        // One more installed: its sources show, but not a re-read per install.
        if (!on)
            listsChangedSoon();
    });
}

void Extensions::listsChangedSoon() {
    if (m_listsPending)
        return;
    m_listsPending = true;
    QTimer::singleShot(2000, this, [this] {
        m_listsPending = false;
        notifyExtensionsChanged();
    });
}

QVariantList Extensions::repositories() const {
    QVariantList out;
    for (const auto &r : ext::Manager::repositoryStatus())
        out.append(QVariantMap{{"url", r.repo.url},
                               {"name", r.repo.name.isEmpty() ? domainOf(r.repo.url) : r.repo.name},
                               {"kind", ext::kindName(r.repo.kind)},
                               {"media", ext::kindMedia(r.repo.kind)},
                               {"website", r.repo.website},
                               {"domain", domainOf(r.repo.url)},
                               {"count", r.count},
                               {"error", r.error}});
    return out;
}

QVariantMap Extensions::repositoryLink(const QString &text) const {
    const auto trimmed = text.trimmed();
    if (const auto link = ext::Manager::parseLink(trimmed))
        return QVariantMap{{"url", link->url}, {"kind", link->kind ? ext::kindName(*link->kind) : QString()}};
    // "owner/repo": a GitHub repository.
    static const QRegularExpression shorthand(QStringLiteral(R"(^[A-Za-z0-9-]+/[A-Za-z0-9._-]+/?$)"));
    if (shorthand.match(trimmed).hasMatch() && !trimmed.section(QLatin1Char('/'), 0, 0).contains(QLatin1Char('.')))
        return QVariantMap{{"url", QStringLiteral("https://github.com/") + trimmed}, {"kind", QString()}};
    // A CloudStream repository code (a word, or "!word").
    static const QRegularExpression code(QStringLiteral(R"(^!?[A-Za-z0-9_-]+$)"));
    if (code.match(trimmed).hasMatch())
        return QVariantMap{{"url", trimmed}, {"kind", QStringLiteral("cloudstream")}};
    // A plain address: an index, a repo.json, a store or a plugin list.
    const QUrl url = QUrl::fromUserInput(trimmed);
    if (trimmed.contains(QLatin1Char(' ')) || !url.isValid() || url.host().isEmpty() || !url.host().contains(QLatin1Char('.')) ||
        (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http")))
        return {};
    return QVariantMap{{"url", trimmed}, {"kind", QString()}};
}

Task *Extensions::previewRepository(const QString &link, const QString &kind) {
    return Task::run([link, kind]() -> QVariant {
        auto target = link.trimmed();
        auto hint = kindOf(kind);
        if (const auto parsed = ext::Manager::parseLink(target)) {
            target = parsed->url;
            if (!hint)
                hint = parsed->kind;
        }
        const auto preview = ext::Manager::preview(target, hint);
        {
            QMutexLocker lock(&g_previewMutex);
            g_previews.insert(preview.repo.url, preview);
        }
        // Languages by how many extensions each has, content language first.
        const auto language = contentLanguage();
        QHash<QString, int> counts;
        for (const auto &p : preview.packages)
            counts[baseLanguage(p.lang)] += 1;
        QStringList codes = counts.keys();
        std::sort(codes.begin(), codes.end(), [&](const QString &a, const QString &b) {
            if ((a == language) != (b == language))
                return a == language;
            return counts.value(a) > counts.value(b);
        });
        QVariantList languages;
        for (const auto &code : codes)
            languages.append(QVariantMap{{"value", code}, {"label", extensionLanguage(code)}, {"count", counts.value(code)}});
        QStringList autoNames;
        for (const auto &p : preview.autoInstall)
            autoNames.append(p.name);
        return QVariantMap{{"url", preview.repo.url},
                           {"name", preview.repo.name.isEmpty() ? domainOf(preview.repo.url) : preview.repo.name},
                           {"domain", domainOf(preview.repo.url)},
                           {"website", preview.repo.website},
                           {"kind", ext::kindName(preview.repo.kind)},
                           {"media", ext::kindMedia(preview.repo.kind)},
                           {"count", preview.packages.size()},
                           {"languages", languages},
                           {"autoInstall", autoNames},
                           {"language", language},
                           {"languageName", extensionLanguage(language)},
                           {"added", std::ranges::any_of(ext::Manager::repositories(),
                                                         [&](const ext::Repository &r) { return r.url == preview.repo.url; })}};
    });
}

Task *Extensions::addRepository(const QString &url, bool install) {
    return Task::run([this, url, install]() -> QVariant {
        std::optional<ext::RepositoryPreview> preview;
        {
            QMutexLocker lock(&g_previewMutex);
            if (g_previews.contains(url))
                preview = g_previews.take(url);
        }
        if (!preview)
            preview = ext::Manager::preview(url);
        const auto repo = ext::Manager::add(*preview);
        QList<ext::Package> wanted;
        if (install)
            for (const auto &p : preview->autoInstall)
                if (!ext::Manager::installedPackage(p.kind, p.pkg))
                    wanted.append(p);
        if (!wanted.isEmpty())
            QMetaObject::invokeMethod(this, [this, wanted] { installInBackground(wanted); });
        return QVariantMap{{"name", repo.name.isEmpty() ? domainOf(repo.url) : repo.name},
                           {"media", ext::kindMedia(repo.kind)},
                           {"queued", int(wanted.size())}};
    });
}

// Installs a few at a time on worker threads; the page shows how far it got.
void Extensions::installInBackground(const QList<ext::Package> &packages) {
    for (const auto &p : packages)
        ensureRuntime(p.kind);
    if (m_queueBatches++ == 0) {
        m_stopQueue = false;
        m_queueTotal = 0;
        m_queueDone = 0;
    }
    m_queueTotal += int(packages.size());
    emit queueChanged();
    runInBackground([this, packages] {
        QList<std::function<bool()>> jobs;
        for (const auto &p : packages)
            jobs.append([this, p] {
                if (m_stopQueue)
                    return false;
                const auto id = ext::kindName(p.kind) + QLatin1Char(':') + p.pkg;
                setInstalling(id, true);
                try {
                    ext::Manager::install(p.kind, p.pkg);
                } catch (...) {
                    setInstalling(id, false);
                    ++m_queueDone;
                    queueProgress();
                    throw;
                }
                setInstalling(id, false);
                ++m_queueDone;
                queueProgress();
                return true;
            });
        int installed = 0;
        int failed = 0;
        QString firstError;
        for (const auto &r : parallel(jobs)) {
            if (!r.ok()) {
                ++failed;
                if (firstError.isEmpty())
                    firstError = r.error;
            } else if (*r.value) {
                ++installed;
            }
        }
        QMetaObject::invokeMethod(this, [this, installed, failed, firstError] {
            if (--m_queueBatches == 0) {
                m_queueTotal = 0;
                m_queueDone = 0;
                emit queueChanged();
            }
            emit installsFinished(installed, failed, firstError);
        });
    });
}

// At most a few times a second, however fast installs finish.
void Extensions::queueProgress() {
    if (m_progressPending.exchange(true))
        return;
    QMetaObject::invokeMethod(this, [this] {
        QTimer::singleShot(250, this, [this] {
            m_progressPending = false;
            emit queueChanged();
        });
    });
}

void Extensions::stopInstalls() { m_stopQueue = true; }

void Extensions::removeRepository(const QString &url) { ext::Manager::removeRepository(url); }

Task *Extensions::refreshRepositories() {
    return Task::run([this]() -> QVariant {
        ext::Manager::refreshAll();
        QMetaObject::invokeMethod(this, [this] { notifyExtensionsChanged(); });
        return int(ext::Manager::updates().size());
    });
}

namespace {

QStringList pinnedKeys() { return App::instance()->settings().value(QStringLiteral("pinnedSources")).toStringList(); }

void savePinned(QStringList keys) {
    keys.removeDuplicates();
    App::instance()->setSetting(QStringLiteral("pinnedSources"), keys);
}

QVariantMap sourceMap(const ext::SourceEntry &s, const QString &language) {
    return QVariantMap{{"key", s.key},
                       {"pinned", pinnedKeys().contains(s.key)},
                       {"name", s.name},
                       {"lang", s.lang},
                       {"languageName", extensionLanguage(s.lang)},
                       {"preferred", baseLanguage(s.lang) == language},
                       {"baseUrl", s.baseUrl},
                       {"enabled", s.enabled},
                       {"blocked", s.blocked},
                       {"error", ext::Manager::sourceError(s.key)}};
}

} // namespace

// Every installed extension with its sources (`brief`: their count, how
// many fail, and their names and sites as one text for searching, not the
// list: 1,000 sources as JavaScript objects held Extensions' first frame
// back on phones).
QVariantList Extensions::installedRows(const QString &kind, bool brief, const QString &query) const {
    const auto language = contentLanguage();
    const auto q = query.trimmed().toLower();
    // The sources by their extension, in one pass.
    QHash<QString, QList<ext::SourceEntry>> byExtension;
    for (const auto &s : ext::Manager::sources(kindOf(kind)))
        byExtension[ext::kindName(s.kind) + QLatin1Char(':') + s.pkg].append(s);
    QVariantList out;
    // Pinned: any of its sources is.
    const auto pinnedList = pinnedKeys();
    const QSet<QString> pinned(pinnedList.begin(), pinnedList.end());
    QSet<QString> pinnedExtensions;
    for (auto it = byExtension.cbegin(); it != byExtension.cend(); ++it)
        for (const auto &s : it.value())
            if (pinned.contains(s.key))
                pinnedExtensions.insert(it.key());
    const auto idOf = [](const ext::Installed &i) { return ext::kindName(i.package.kind) + QLatin1Char(':') + i.package.pkg; };
    auto list = ext::Manager::installed(kindOf(kind));
    if (profiles::maturity() != profiles::All)
        list.removeIf([](const ext::Installed &i) { return i.package.warning == ext::ContentWarning::Nsfw; });
    std::sort(list.begin(), list.end(), [&](const ext::Installed &a, const ext::Installed &b) {
        // Updates and extensions waiting for trust first, then pinned ones.
        const bool aNeeds = a.update || !a.trusted, bNeeds = b.update || !b.trusted;
        if (aNeeds != bNeeds)
            return aNeeds;
        const bool aPinned = pinnedExtensions.contains(idOf(a)), bPinned = pinnedExtensions.contains(idOf(b));
        if (aPinned != bPinned)
            return aPinned;
        return QString::localeAwareCompare(a.package.name, b.package.name) < 0;
    });
    for (const auto &i : list) {
        auto map = packageMap(i.package);
        map.insert(QStringLiteral("trusted"), i.trusted);
        map.insert(QStringLiteral("update"), i.update ? i.update->versionName : QString());
        map.insert(QStringLiteral("held"), i.held);
        map.insert(QStringLiteral("earlier"), i.earlier);
        map.insert(QStringLiteral("repo"), i.repoUrl);
        map.insert(QStringLiteral("signer"), i.signers.isEmpty() ? QString() : i.signers.last().left(16));
        if (map.value(QStringLiteral("problem")).toString().isEmpty() && i.lib != ext::LibSupport::Supported)
            map.insert(QStringLiteral("problem"), libProblemText(i.package));
        const auto own = byExtension.value(map.value(QStringLiteral("id")).toString());
        map.insert(QStringLiteral("pinned"), pinnedExtensions.contains(map.value(QStringLiteral("id")).toString()));
        if (brief) {
            int broken = 0;
            QStringList text;
            QString error;
            for (const auto &s : own) {
                if (const auto failed = ext::Manager::sourceError(s.key); !failed.isEmpty()) {
                    ++broken;
                    if (error.isEmpty())
                        error = failed;
                }
                text << s.name << s.baseUrl;
            }
            map.insert(QStringLiteral("errorText"), error);
            const auto sourceText = text.join(QLatin1Char(' ')).toLower();
            if (!q.isEmpty() && !i.package.name.toLower().contains(q) && !i.package.pkg.toLower().contains(q) && !sourceText.contains(q))
                continue;
            map.insert(QStringLiteral("sourceCount"), int(own.size()));
            map.insert(QStringLiteral("brokenCount"), broken);
            map.insert(QStringLiteral("sourceText"), sourceText);
        } else {
            QVariantList sources;
            for (const auto &s : own)
                sources.append(sourceMap(s, language));
            map.insert(QStringLiteral("sources"), sources);
        }
        out.append(map);
    }
    return out;
}

QVariantList Extensions::installed(const QString &kind) const { return installedRows(kind, false); }
QVariantList Extensions::installedBrief(const QString &kind, const QString &query) const { return installedRows(kind, true, query); }

QVariantList Extensions::installedSources(const QString &id) const {
    const auto language = contentLanguage();
    QVariantList out;
    for (const auto &s : ext::Manager::sources(kindOf(id.section(QLatin1Char(':'), 0, 0))))
        if (ext::kindName(s.kind) + QLatin1Char(':') + s.pkg == id)
            out.append(sourceMap(s, language));
    return out;
}

int Extensions::installedCount(const QString &kind) const { return int(ext::Manager::installed(kindOf(kind)).size()); }

QVariantList Extensions::available(const QString &kind) const {
    const auto language = contentLanguage();
    const bool adult = Database::pref(QStringLiteral("setting.showNsfwSources"), false).toBool();
    QSet<QString> have;
    for (const auto &i : ext::Manager::installed(kindOf(kind)))
        have.insert(ext::kindName(i.package.kind) + QLatin1Char(':') + i.package.pkg);
    struct Row {
        bool preferred;
        QString language;
        QString name;
        QVariantMap map;
    };
    QList<Row> rows;
    QStringList repos;
    const auto packages = ext::Manager::available(kindOf(kind), &repos);
    for (int i = 0; i < packages.size(); ++i) {
        const auto &p = packages[i];
        auto map = packageMap(p);
        QStringList searchText{p.name, p.pkg};
        for (const auto &source : p.sources)
            searchText << source.name << source.id << source.baseUrl;
        map.insert(QStringLiteral("searchText"), searchText.join(QLatin1Char(' ')).toLower());
        map.insert(QStringLiteral("repo"), repos.value(i));
        if (have.contains(map.value(QStringLiteral("id")).toString()) || (!adult && p.warning == ext::ContentWarning::Nsfw))
            continue;
        const auto base = baseLanguage(p.lang);
        rows.append({base == language, map.value(QStringLiteral("languageName")).toString(), p.name, map});
    }
    std::sort(rows.begin(), rows.end(), [](const Row &a, const Row &b) {
        if (a.preferred != b.preferred)
            return a.preferred;
        if (a.language != b.language)
            return QString::localeAwareCompare(a.language, b.language) < 0;
        return QString::localeAwareCompare(a.name, b.name) < 0;
    });
    QVariantList out;
    out.reserve(rows.size());
    for (auto &r : rows) {
        r.map.insert(QStringLiteral("preferred"), r.preferred);
        out.append(r.map);
    }
    return out;
}

QVariantList Extensions::availableRows(const QVariantMap &filter) const {
    const auto q = filter.value(QStringLiteral("query")).toString().trimmed().toLower();
    const auto language = filter.value(QStringLiteral("language")).toString();
    const auto media = filter.value(QStringLiteral("media")).toString();
    const auto repo = filter.value(QStringLiteral("repo")).toString();
    const int most = filter.value(QStringLiteral("limit")).toInt();
    QVariantList out;
    QString last;
    for (const auto &row : available()) {
        if (most > 0 && out.size() >= most)
            break;
        auto map = row.toMap();
        const auto rowLanguage = map.value(QStringLiteral("languageName")).toString();
        if ((!language.isEmpty() && rowLanguage != language) || (!media.isEmpty() && map.value(QStringLiteral("media")).toString() != media) ||
            (!repo.isEmpty() && map.value(QStringLiteral("repo")).toString() != repo) ||
            (!q.isEmpty() && !map.value(QStringLiteral("searchText")).toString().contains(q)))
            continue;
        map.insert(QStringLiteral("heading"), out.isEmpty() || rowLanguage != last);
        last = rowLanguage;
        out.append(map);
    }
    return out;
}

QVariantList Extensions::pageRows(const QVariantMap &filter) const {
    const auto text = [&](const char *key) { return filter.value(QLatin1String(key)).toString(); };
    const auto query = text("query").trimmed();
    const auto media = text("media");
    const bool installedTab = text("tab") != QLatin1String("available");
    const int columns = qMax(1, filter.value(QStringLiteral("columns")).toInt());
    QVariantList out;
    // A group: its heading, then its lines.
    const auto group = [&](const QString &name, const QString &label, const QVariantList &items) {
        if (items.isEmpty())
            return;
        const auto key = name + QLatin1Char('/') + label;
        out.append(QVariantMap{{"key", key}, {"heading", true}, {"group", name}, {"label", label}, {"count", int(items.size())}, {"first", out.isEmpty()}});
        for (qsizetype i = 0; i < items.size(); i += columns)
            out.append(QVariantMap{{"key", key + QLatin1Char('/') + QString::number(i / columns)}, {"heading", false}, {"cells", items.mid(i, columns)}});
    };

    if (installedTab || !query.isEmpty()) {
        QVariantList updates, untrusted, failing, all;
        QHash<QString, QVariantList> byKind;
        for (const auto &row : installedRows(QString(), true, query)) {
            const auto map = row.toMap();
            const auto kind = map.value(QStringLiteral("media")).toString();
            if (!media.isEmpty() && kind != media)
                continue;
            all.append(map);
            if (!map.value(QStringLiteral("trusted")).toBool())
                untrusted.append(map);
            else if (!map.value(QStringLiteral("update")).toString().isEmpty())
                updates.append(map);
            else if (map.value(QStringLiteral("brokenCount")).toInt() > 0 || !map.value(QStringLiteral("problem")).toString().isEmpty())
                failing.append(map);
            else
                byKind[kind].append(map);
        }
        if (!query.isEmpty())
            group(QStringLiteral("installed"), QString(), all);
        else {
            group(QStringLiteral("updates"), QString(), updates);
            group(QStringLiteral("trust"), QString(), untrusted);
            group(QStringLiteral("errors"), QString(), failing);
            for (const auto *kind : {"comic", "novel", "anime", "music"})
                group(QStringLiteral("kind"), QLatin1String(kind), byKind.value(QLatin1String(kind)));
        }
    }
    if (!installedTab || !query.isEmpty()) {
        // One language's, and those with several in them; or by language, the
        // reader's own first.
        const auto wanted = text("language");
        auto asked = filter;
        asked.insert(QStringLiteral("limit"), 0);
        asked.remove(QStringLiteral("language"));
        QStringList order;
        QHash<QString, QVariantList> byLanguage;
        QSet<QString> near;
        for (const auto &row : availableRows(asked)) {
            const auto map = row.toMap();
            const auto language = map.value(QStringLiteral("languageName")).toString();
            const bool many = isManyLanguages(map.value(QStringLiteral("lang")).toString());
            if (query.isEmpty() && !wanted.isEmpty() && language != wanted && !many)
                continue;
            if (!byLanguage.contains(language))
                order.append(language);
            byLanguage[language].append(map);
            if (language == wanted || many || map.value(QStringLiteral("preferred")).toBool())
                near.insert(language);
        }
        const auto rank = [&](const QString &language) { return language == wanted ? 0 : !near.contains(language) ? 3 : isManyLanguages(language) ? 2 : 1; };
        std::stable_sort(order.begin(), order.end(), [&](const QString &a, const QString &b) { return rank(a) < rank(b); });
        for (const auto &language : std::as_const(order))
            group(QStringLiteral("language"), language, byLanguage.value(language));
    }
    return out;
}

QStringList Extensions::installedKinds() const {
    QStringList out;
    for (const auto &i : ext::Manager::installed(kindOf(QString())))
        if (const auto media = ext::mediaOf(i.package.kind, i.package.mediaTypes); !out.contains(media))
            out.append(media);
    return out;
}

QVariantMap Extensions::extension(const QString &id) const {
    QVariantMap out;
    const auto kind = id.section(QLatin1Char(':'), 0, 0);
    for (const auto &row : installedRows(kind, true, QString()))
        if (row.toMap().value(QStringLiteral("id")) == id)
            out = row.toMap();
    const bool here = !out.isEmpty();
    QVariantList offers;
    if (!here) {
        QStringList from;
        const auto packages = ext::Manager::available(kindOf(kind), &from);
        for (int i = 0; i < packages.size() && out.isEmpty(); ++i) {
            const auto &p = packages[i];
            if (ext::kindName(p.kind) + QLatin1Char(':') + p.pkg != id)
                continue;
            out = packageMap(p);
            out.insert(QStringLiteral("repo"), from.value(i));
            for (const auto &s : p.sources)
                offers.append(QVariantMap{{"name", s.name}, {"languageName", extensionLanguage(s.lang)}, {"baseUrl", s.baseUrl}});
        }
    }
    if (out.isEmpty())
        return out;
    out.insert(QStringLiteral("installed"), here);
    for (const auto &r : ext::Manager::repositories())
        if (r.url == out.value(QStringLiteral("repo")).toString())
            out.insert(QStringLiteral("repoName"), r.name);
    out.insert(QStringLiteral("offers"), offers);
    return out;
}

QVariantMap Extensions::offering(const QString &sourceKey) const {
    const auto found = ext::Manager::offered(sourceKey);
    if (!found) {
        for (const auto &i : ext::Manager::installed(ext::kindFrom(sourceKey.section(QLatin1Char(':'), 0, 0))))
            for (const auto &source : i.package.sources)
                if (ext::kindName(i.package.kind) + QLatin1Char(':') + source.id == sourceKey)
                    return {{"source", source.name}, {"installed", true}};
        return {};
    }
    const auto &package = found->package;
    bool ready = libProblemText(package).isEmpty();
#ifdef Q_OS_IOS
    ready = ready && (ext::isPluginKind(package.kind) || runtimeInstalled());
#endif
    return {{"kind", ext::kindName(package.kind)}, {"pkg", package.pkg}, {"name", package.name}, {"source", found->source.name},
            {"installed", ext::Manager::installedPackage(package.kind, package.pkg).has_value()}, {"ready", ready}};
}

QVariantMap Extensions::availableSummary() const {
    const auto rows = available();
    QStringList languages;
    QString own;
    for (const auto &row : rows) {
        const auto map = row.toMap();
        const auto name = map.value(QStringLiteral("languageName")).toString();
        if (!languages.contains(name))
            languages.append(name);
        if (own.isEmpty() && map.value(QStringLiteral("preferred")).toBool())
            own = name;
    }
    return {{QStringLiteral("count"), int(rows.size())}, {QStringLiteral("languages"), languages}, {QStringLiteral("own"), own}};
}

Task *Extensions::install(const QString &kind, const QString &pkg) {
    if (const auto k = ext::kindFrom(kind))
        ensureRuntime(*k);
    return Task::run([this, kind, pkg]() -> QVariant {
        const auto k = requireKind(kind);
        const auto id = kind + QLatin1Char(':') + pkg;
        setInstalling(id, true);
        try {
            const auto installed = ext::Manager::install(k, pkg);
            setInstalling(id, false);
            // Its first source: the toast's "Browse" opens it.
            const QString source = installed.package.sources.isEmpty()
                ? QString()
                : kind + QLatin1Char(':') + installed.package.sources.first().id;
            return QVariantMap{{"name", installed.package.name}, {"trusted", installed.trusted},
                               {"media", ext::mediaOf(k, installed.package.mediaTypes)},
                               {"kind", kind}, {"pkg", pkg}, {"source", source},
                               {"signer", installed.signers.isEmpty() ? QString() : installed.signers.last().left(16)}};
        } catch (...) {
            setInstalling(id, false);
            throw;
        }
    });
}

void Extensions::uninstall(const QString &kind, const QString &pkg) {
    if (const auto k = ext::kindFrom(kind))
        ext::Manager::uninstall(*k, pkg);
}

void Extensions::trust(const QString &kind, const QString &pkg) {
    if (const auto k = ext::kindFrom(kind))
        ext::Manager::trust(*k, pkg);
}

Task *Extensions::goBack(const QString &kind, const QString &pkg) {
    return Task::run([this, kind, pkg]() -> QVariant {
        const auto id = kind + QLatin1Char(':') + pkg;
        setInstalling(id, true);
        try {
            const auto back = ext::Manager::goBack(requireKind(kind), pkg);
            setInstalling(id, false);
            return QVariantMap{{"name", back.package.name}, {"version", back.package.versionName}};
        } catch (...) {
            setInstalling(id, false);
            throw;
        }
    });
}

void Extensions::hold(const QString &kind, const QString &pkg, bool held) {
    if (const auto k = ext::kindFrom(kind))
        ext::Manager::hold(*k, pkg, held);
}

Task *Extensions::updateAll() {
    return Task::run([this]() -> QVariant {
        QList<std::function<bool()>> jobs;
        for (const auto &i : ext::Manager::updates())
            jobs.append([this, i] {
                const auto id = ext::kindName(i.package.kind) + QLatin1Char(':') + i.package.pkg;
                setInstalling(id, true);
                try {
                    ext::Manager::install(i.package.kind, i.package.pkg);
                } catch (...) {
                    setInstalling(id, false);
                    throw;
                }
                setInstalling(id, false);
                return true;
            });
        const auto results = parallel(jobs);
        int installed = 0;
        QString error;
        for (const auto &r : results)
            if (r.ok())
                ++installed;
            else if (error.isEmpty())
                error = r.error;
        if (installed == 0 && !error.isEmpty())
            throw Error(error);
        return QVariantMap{{"installed", installed}};
    });
}

void Extensions::setSourceEnabled(const QString &key, bool enabled) { ext::Manager::setSourceEnabled(key, enabled); }

void Extensions::setPinned(const QString &key, bool pinned) {
    auto keys = pinnedKeys();
    keys.removeAll(key);
    if (pinned)
        keys.append(key);
    savePinned(keys);
    notifyExtensionsChanged();
}

void Extensions::setExtensionPinned(const QString &id, bool pinned) {
    auto keys = pinnedKeys();
    for (const auto &s : ext::Manager::sources(kindOf(id.section(QLatin1Char(':'), 0, 0))))
        if (ext::kindName(s.kind) + QLatin1Char(':') + s.pkg == id) {
            keys.removeAll(s.key);
            if (pinned)
                keys.append(s.key);
        }
    savePinned(keys);
    notifyExtensionsChanged();
}

Task *Extensions::sourceSettings(const QString &key) {
    return Task::run([key]() -> QVariant {
        if (auto novel = novels::Registry::byKey(key))
            return novel->preferences().toVariantList();
        if (auto show = anime::Registry::byKey(key))
            return show->preferences().toVariantList();
        auto source = comics::Registry::byKey(key);
        if (!source)
            throw Error(QObject::tr("That source is not installed."));
        return source->preferences().toVariantList();
    });
}

Task *Extensions::setSourceSetting(const QString &key, const QString &setting, const QVariant &input) {
    // A multiselect's choices are a JS array (#21).
    const auto value = App::plain(input);
    return Task::run([key, setting, value]() -> QVariant {
        if (auto novel = novels::Registry::byKey(key)) {
            novel->setPreference(setting, QJsonValue::fromVariant(value));
            return novel->preferences().toVariantList();
        }
        if (auto show = anime::Registry::byKey(key)) {
            show->setPreference(setting, QJsonValue::fromVariant(value));
            return show->preferences().toVariantList();
        }
        auto source = comics::Registry::byKey(key);
        if (!source)
            throw Error(QObject::tr("That source is not installed."));
        source->setPreference(setting, QJsonValue::fromVariant(value));
        // The source may list other settings now (one switch shows more).
        return source->preferences().toVariantList();
    });
}

// ---------------------------------------------------------------- setup

namespace {

const auto kElsewherePref = QStringLiteral("ext.elsewhere");
// Offers put aside up to 4.2: the key of a whole offer.
const auto kDismissedPref = QStringLiteral("ext.setupDismissed");
// Repositories and extensions put aside, each for itself.
const auto kLeftPref = QStringLiteral("ext.setupLeft");

void leaveOut(const QStringList &things) {
    auto left = Database::pref(kLeftPref).toStringList() + things;
    left.removeDuplicates();
    if (!things.isEmpty())
        Database::setPref(kLeftPref, left);
}

QString packageId(ext::Kind kind, const QString &pkg) { return ext::kindName(kind) + QLatin1Char(':') + pkg; }

QStringList sortedUnique(QStringList list) {
    list.removeAll(QString());
    list.removeDuplicates();
    list.sort();
    return list;
}

} // namespace

QJsonObject Extensions::setupForSync() {
    QStringList repos;
    for (const auto &repo : ext::Manager::repositories())
        repos.append(repo.url);
    QStringList packages;
    for (const auto &installed : ext::Manager::installed())
        packages.append(packageId(installed.package.kind, installed.package.pkg));
    return {{"repos", QJsonArray::fromStringList(sortedUnique(repos))}, {"packages", QJsonArray::fromStringList(sortedUnique(packages))}};
}

void Extensions::noteSetupElsewhere(const QString &deviceId, const QString &deviceName, const QJsonObject &setup) {
    if (deviceId.isEmpty() || !setup.contains(QStringLiteral("repos")))
        return;
    auto all = Database::pref(kElsewherePref).toMap();
    const QVariantMap entry{{"name", deviceName},
                            {"repos", setup.value("repos").toVariant()},
                            {"packages", setup.value("packages").toVariant()}};
    if (all.value(deviceId) == entry)
        return;
    all.insert(deviceId, entry);
    Database::setPref(kElsewherePref, all);
    QMetaObject::invokeMethod(instance(), [] { emit instance()->setupOfferChanged(); });
}

QVariantMap Extensions::setupOffer() const {
    QSet<QString> reposHere;
    for (const auto &repo : ext::Manager::repositories())
        reposHere.insert(repo.url);
    QSet<QString> installedHere;
    QSet<QString> sourcesHere;
    for (const auto &installed : ext::Manager::installed()) {
        installedHere.insert(packageId(installed.package.kind, installed.package.pkg));
        for (const auto &source : installed.package.sources)
            sourcesHere.insert(ext::kindName(installed.package.kind) + QLatin1Char(':') + source.id);
    }
    QHash<QString, QString> names;
    QHash<QString, QString> bySource;
    for (const auto &package : ext::Manager::available()) {
        const auto id = packageId(package.kind, package.pkg);
        names.insert(id, package.name);
        for (const auto &source : package.sources)
            bySource.insert(ext::kindName(package.kind) + QLatin1Char(':') + source.id, id);
    }
    QStringList repos;
    QStringList packages;
    QStringList devices;
    const auto left = Database::pref(kLeftPref).toStringList();
    // What the account's other devices have.
    const auto elsewhere = Database::pref(kElsewherePref).toMap();
    for (auto it = elsewhere.begin(); it != elsewhere.end(); ++it) {
        const auto entry = it.value().toMap();
        bool gives = false;
        for (const auto &url : entry.value("repos").toStringList())
            if (!reposHere.contains(url) && !repos.contains(url) && !left.contains(url)) {
                repos.append(url);
                gives = true;
            }
        for (const auto &id : entry.value("packages").toStringList())
            if (!installedHere.contains(id) && !packages.contains(id) && !left.contains(id)) {
                packages.append(id);
                gives = true;
            }
        if (gives && !devices.contains(entry.value("name").toString()))
            devices.append(entry.value("name").toString());
    }
    // What the library's series come from, not installed here.
    int series = 0;
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT source, COUNT(*) AS n FROM series WHERE id IN (SELECT series_id FROM library) GROUP BY source"))) {
        const auto row = value.toMap();
        const auto key = row.value("source").toString();
        const auto kind = key.section(QLatin1Char(':'), 0, 0);
        if (!ext::kindFrom(kind) || sourcesHere.contains(key) || !bySource.contains(key) || left.contains(bySource.value(key)))
            continue;
        series += row.value("n").toInt();
        if (const auto id = bySource.value(key); !installedHere.contains(id) && !packages.contains(id))
            packages.append(id);
    }
    // One from a file, or gone from its repository: nothing here has it.
    if (repos.isEmpty())
        packages.removeIf([&](const QString &id) { return !names.contains(id); });
    if (repos.isEmpty() && packages.isEmpty())
        return {};
    const auto key = QString::fromLatin1(
        QCryptographicHash::hash((sortedUnique(repos).join(QLatin1Char('\n')) + QLatin1Char('|') + sortedUnique(packages).join(QLatin1Char('\n'))).toUtf8(),
                                 QCryptographicHash::Sha1)
            .toHex());
    if (Database::pref(kDismissedPref).toString() == key)
        return {};
    QVariantList rows;
    for (const auto &id : packages)
        rows.append(QVariantMap{{"id", id}, {"name", names.value(id, id.section(QLatin1Char('.'), -1))}});
    return {{"repos", repos}, {"packages", packages}, {"rows", rows}, {"devices", devices}, {"series", series}, {"key", key}};
}

void Extensions::dismissSetupOffer(const QVariantMap &offer) {
    leaveOut(offer.value("repos").toStringList() + offer.value("packages").toStringList());
    emit setupOfferChanged();
}

Task *Extensions::applySetup(const QStringList &repos, const QStringList &packages) {
    return Task::run([this, repos, packages]() -> QVariant {
        QSet<QString> here;
        for (const auto &repo : ext::Manager::repositories())
            here.insert(repo.url);
        int added = 0;
        QStringList failed;
        for (const auto &url : repos) {
            if (here.contains(url))
                continue;
            try {
                ext::Manager::add(ext::Manager::preview(url));
                ++added;
            } catch (const Error &e) {
                failed.append(e.message());
            } catch (...) {
                failed.append(url);
            }
        }
        QList<ext::Package> wanted;
        QSet<QString> want(packages.begin(), packages.end());
        for (const auto &package : ext::Manager::available())
            if (want.remove(packageId(package.kind, package.pkg)) && !ext::Manager::installedPackage(package.kind, package.pkg))
                wanted.append(package);
        // No repository has these: asking again would change nothing.
        if (failed.isEmpty())
            leaveOut(QStringList(want.begin(), want.end()));
        if (!wanted.isEmpty())
            QMetaObject::invokeMethod(this, [this, wanted] { installInBackground(wanted); });
        QMetaObject::invokeMethod(this, [this] {
            notifyExtensionsChanged();
            emit setupOfferChanged();
        });
        return QVariantMap{{"repos", added}, {"queued", int(wanted.size())}, {"missing", int(want.size())},
                           {"error", failed.value(0)}};
    });
}

// Shared as https://scancore.onl/setup#<data>: the part after # never
// reaches the site, which only offers to open SCANCORE with it
// (scancore://setup?d=<data>).
QString Extensions::setupLink() const {
    const auto setup = setupForSync();
    const QJsonObject compact{{"r", setup.value("repos")}, {"p", setup.value("packages")}};
    const auto data = QJsonDocument(compact).toJson(QJsonDocument::Compact).toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    return QStringLiteral("https://scancore.onl/setup#") + QString::fromLatin1(data);
}

QVariantMap Extensions::readSetupLink(const QString &text) const {
    const auto trimmed = text.trimmed();
    QString data;
    static const QRegularExpression web(QStringLiteral(R"(^https?://[^/\s]+/setup/?#([A-Za-z0-9_-]+)$)"));
    static const QRegularExpression app(QStringLiteral(R"(^scancore://setup/?\?d=([A-Za-z0-9_-]+)$)"), QRegularExpression::CaseInsensitiveOption);
    if (const auto m = web.match(trimmed); m.hasMatch())
        data = m.captured(1);
    else if (const auto m = app.match(trimmed); m.hasMatch())
        data = m.captured(1);
    if (data.isEmpty())
        return {};
    const auto json = QJsonDocument::fromJson(QByteArray::fromBase64(data.toLatin1(), QByteArray::Base64UrlEncoding)).object();
    QStringList repos;
    for (const auto &value : json.value("r").toArray())
        if (const auto url = value.toString(); url.startsWith(QLatin1String("http")) || !repositoryLink(url).isEmpty())
            repos.append(url);
    QStringList packages;
    QHash<QString, QString> names;
    for (const auto &package : ext::Manager::available())
        names.insert(packageId(package.kind, package.pkg), package.name);
    QVariantList rows;
    for (const auto &value : json.value("p").toArray()) {
        const auto id = value.toString();
        if (!ext::kindFrom(id.section(QLatin1Char(':'), 0, 0)) || id.section(QLatin1Char(':'), 1).isEmpty())
            continue;
        packages.append(id);
        rows.append(QVariantMap{{"id", id}, {"name", names.value(id, id.section(QLatin1Char('.'), -1))}});
    }
    if (repos.isEmpty() && packages.isEmpty())
        return {};
    return {{"repos", repos}, {"packages", packages}, {"rows", rows}};
}

// The runtime the extensions run in (desktop), fetched with the first one
// that needs it rather than as a step of its own.
void Extensions::ensureRuntime(ext::Kind kind) {
    if (ext::isPluginKind(kind) || !runtimeAvailable() || runtimeInstalled() || m_busyWith == QLatin1String("runtime"))
        return;
    installRuntime();
}

} // namespace sc
