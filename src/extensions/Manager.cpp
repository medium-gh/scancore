#include "Manager.h"

#include "Apk.h"
#include "Health.h"
#include "Host.h"
#include "Index.h"
#include "Runtime.h"
#include "core/Database.h"
#include "core/Profiles.h"
#include "core/Http.h"
#include "core/Parallel.h"
#include "core/Text.h"

#include <atomic>

#include <QObject>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QReadWriteLock>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSqlDatabase>
#include <QSqlQuery>
#include <QVersionNumber>
#include <QSet>
#include <QUrlQuery>
#include <QThread>
#include <QUuid>
#include <QWaitCondition>

namespace sc::ext {

namespace {

struct RepoState {
    Repository repo;
    QList<Package> packages;
    QString etag;
    QString modified;
    QString error;
    QJsonObject indexCache;
};

struct Trust {
    qint64 versionCode = 0;
    QString signer;
};

struct State {
    bool loaded = false;
    bool packagesLoaded = false;
    QList<RepoState> repos;
    QHash<QString, Installed> installed;          // kind:pkg
    QHash<QString, Trust> trust;                  // kind:pkg
    QHash<QString, bool> enabled;                 // source key
    QHash<QString, QString> errors;               // source key
    QSet<QString> held;                           // kind:pkg
    QHash<QString, Installed> earlier;            // kind:pkg, before its last update
};

QReadWriteLock g_lock;
State g_state;
QString g_storage;
QMutex g_callbackMutex;
std::function<void()> g_changed;
// One install of a package at a time; different packages download in
// parallel (a new repository installs many at once).
QMutex g_busyMutex;
QWaitCondition g_busyFree;
QSet<QString> g_busy;

class BusyPackage {
public:
    explicit BusyPackage(QString key) : m_key(std::move(key)) {
        QMutexLocker lock(&g_busyMutex);
        while (g_busy.contains(m_key))
            g_busyFree.wait(&g_busyMutex);
        g_busy.insert(m_key);
    }
    ~BusyPackage() {
        QMutexLocker lock(&g_busyMutex);
        g_busy.remove(m_key);
        g_busyFree.wakeAll();
    }

private:
    QString m_key;
};

QString id(Kind kind, const QString &pkg) { return kindName(kind) + QLatin1Char(':') + pkg; }

QJsonArray packagesJson(const QList<Package> &packages) {
    QJsonArray out;
    for (const auto &p : packages)
        out.append(p.toJson());
    return out;
}

QList<Package> packagesFrom(const QByteArray &json) {
    QList<Package> out;
    for (const auto &value : QJsonDocument::fromJson(json).array())
        out.append(Package::fromJson(value.toObject()));
    return out;
}

QByteArray compact(const QJsonValue &value) {
    return value.isArray() ? QJsonDocument(value.toArray()).toJson(QJsonDocument::Compact)
                           : QJsonDocument(value.toObject()).toJson(QJsonDocument::Compact);
}

// Where an extension's file is on this device: a list that came from
// another one (or, on an iPhone, from before an update) names a folder that
// is not there.
QString here(const QString &path, const Package &package) {
    if (g_storage.isEmpty() || path.startsWith(g_storage + QLatin1Char('/')))
        return path;
    const auto own = QStringLiteral("%1/%2/%3/%4").arg(g_storage, kindName(package.kind), package.pkg, QFileInfo(path).fileName());
    return QFile::exists(path) || !QFile::exists(own) ? path : own;
}

// What was held or kept of extensions lives in two preferences: neither is
// worth a table.
const QString kHeld = QStringLiteral("extensions.held");
const QString kEarlier = QStringLiteral("extensions.earlier");
constexpr qint64 kKeepEarlier = 30 * 86400;

void discardFile(const QString &file) {
    QFile::setPermissions(file, QFile::ReadOwner | QFile::WriteOwner);
    QFile::remove(file);
}

void readKept(State &state) {
    const auto held = Database::pref(kHeld).toStringList();
    state.held = QSet<QString>(held.begin(), held.end());
    const auto earlier = QJsonDocument::fromJson(Database::pref(kEarlier).toByteArray()).object();
    for (auto it = earlier.begin(); it != earlier.end(); ++it) {
        const auto o = it.value().toObject();
        Installed i;
        i.package = Package::fromJson(o.value(QLatin1String("package")).toObject());
        i.repoUrl = o.value(QLatin1String("repo")).toString();
        i.signers = o.value(QLatin1String("signers")).toString().split(QLatin1Char(','), Qt::SkipEmptyParts);
        i.path = here(o.value(QLatin1String("path")).toString(), i.package);
        i.installedAt = o.value(QLatin1String("at")).toInteger();
        i.trusted = o.value(QLatin1String("trusted")).toBool();
        state.earlier.insert(it.key(), i);
    }
}

void writeHeld(const State &state) { Database::setPref(kHeld, QStringList(state.held.begin(), state.held.end())); }

void writeEarlier(const State &state) {
    QJsonObject out;
    for (auto it = state.earlier.begin(); it != state.earlier.end(); ++it)
        out.insert(it.key(), QJsonObject{{"package", it->package.toJson()}, {"repo", it->repoUrl}, {"signers", it->signers.join(QLatin1Char(','))},
                                         {"path", it->path}, {"at", it->installedAt}, {"trusted", it->trusted}});
    Database::setPref(kEarlier, out.isEmpty() ? QVariant() : QVariant(QString::fromUtf8(QJsonDocument(out).toJson(QJsonDocument::Compact))));
}

// Registry startup needs repository trust metadata but not the often large
// catalogue of available downloads. Callers hold the write lock.
void ensureMetadata() {
    if (g_state.loaded)
        return;
    State state;
    state.loaded = true;
    // Tools and tests without a library have no extensions.
    if (Database::path().isEmpty()) {
        state.packagesLoaded = true;
        g_state = state;
        return;
    }
    for (const auto &row : Database::query(QStringLiteral(
             "SELECT url, info, etag, modified, error FROM ext_repos ORDER BY added_at"))) {
        const auto r = row.toMap();
        RepoState repo;
        const auto info = QJsonDocument::fromJson(r.value("info").toByteArray()).object();
        repo.repo = Repository::fromJson(info);
        repo.indexCache = info.value("indexCache").toObject();
        repo.repo.url = r.value("url").toString();
        repo.etag = r.value("etag").toString();
        repo.modified = r.value("modified").toString();
        repo.error = r.value("error").toString();
        state.repos.append(repo);
    }
    for (const auto &row : Database::query(QStringLiteral(
             "SELECT kind, pkg, package, repo_url, signers, path, installed_at FROM ext_installed"))) {
        const auto r = row.toMap();
        Installed i;
        i.package = Package::fromJson(QJsonDocument::fromJson(r.value("package").toByteArray()).object());
        i.repoUrl = r.value("repo_url").toString();
        i.signers = r.value("signers").toString().split(QLatin1Char(','), Qt::SkipEmptyParts);
        i.path = here(r.value("path").toString(), i.package);
        i.installedAt = r.value("installed_at").toLongLong();
        state.installed.insert(id(i.package.kind, i.package.pkg), i);
    }
    for (const auto &row : Database::query(QStringLiteral("SELECT kind, pkg, version_code, signer FROM ext_trust"))) {
        const auto r = row.toMap();
        state.trust.insert(r.value("kind").toString() + QLatin1Char(':') + r.value("pkg").toString(),
                           {r.value("version_code").toLongLong(), r.value("signer").toString()});
    }
    for (const auto &row : Database::query(QStringLiteral("SELECT key, enabled, error FROM ext_sources"))) {
        const auto r = row.toMap();
        state.enabled.insert(r.value("key").toString(), r.value("enabled").toBool());
        if (!r.value("error").toString().isEmpty())
            state.errors.insert(r.value("key").toString(), r.value("error").toString());
    }
    readKept(state);
    state.loaded = true;
    g_state = state;
}

void ensureLoaded() {
    ensureMetadata();
    if (g_state.packagesLoaded)
        return;
    for (const auto &value : Database::query(QStringLiteral("SELECT url, packages FROM ext_repos"))) {
        const auto row = value.toMap();
        const auto url = row.value("url").toString();
        for (auto &repo : g_state.repos)
            if (repo.repo.url == url) {
                repo.packages = packagesFrom(row.value("packages").toByteArray());
                break;
            }
    }
    g_state.packagesLoaded = true;
}

template <typename F>
auto reading(F &&fn, bool needPackages = true) {
    {
        QReadLocker lock(&g_lock);
        if (g_state.loaded && (!needPackages || g_state.packagesLoaded))
            return fn(std::as_const(g_state));
    }
    QWriteLocker lock(&g_lock);
    if (needPackages)
        ensureLoaded();
    else
        ensureMetadata();
    return fn(std::as_const(g_state));
}

template <typename F>
auto writing(F &&fn) {
    QWriteLocker lock(&g_lock);
    ensureLoaded();
    return fn(g_state);
}

void changed() {
    std::function<void()> callback;
    {
        QMutexLocker lock(&g_callbackMutex);
        callback = g_changed;
    }
    if (callback)
        callback();
}

// An unsigned CloudStream extension keeps the repository the user trusted.
bool updateSource(const State &state, const Installed &installed, const QString &repoUrl) {
    if (installed.repoUrl.isEmpty() || installed.repoUrl == repoUrl)
        return true;
    if (installed.package.kind == Kind::CloudStream)
        return false;
    return std::none_of(state.repos.begin(), state.repos.end(),
                        [&](const RepoState &r) { return r.repo.url == installed.repoUrl; });
}

bool updatePackage(const Installed &installed, const Package &offered) {
    return installed.package.kind != Kind::CloudStream || installed.package.indexUrl.isEmpty() ||
           installed.package.indexUrl == offered.indexUrl;
}

// Signed with a repository's key, or trusted by hand at this version and key.
bool isTrusted(const State &state, const Installed &i) {
    if (isUnsignedKind(i.package.kind))
        return std::any_of(state.repos.begin(), state.repos.end(),
                           [&](const RepoState &r) { return r.repo.kind == i.package.kind && r.repo.url == i.repoUrl; });
    if (i.signers.isEmpty())
        return false;
    for (const auto &r : state.repos)
        if (r.repo.kind == i.package.kind && !r.repo.signingKey.isEmpty() && i.signers.contains(r.repo.signingKey))
            return true;
    const auto t = state.trust.value(id(i.package.kind, i.package.pkg));
    return t.versionCode == i.package.versionCode && t.signer == i.signers.last();
}

bool allowedHost(const QUrl &url) {
    if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty())
        return false;
    if (url.scheme() == QLatin1String("https"))
        return true;
    // Plain http only for development servers; extension code otherwise
    // comes over https.
    const auto host = url.host();
    return url.scheme() == QLatin1String("http") &&
           (host == QLatin1String("localhost") || host == QLatin1String("127.0.0.1") || host.endsWith(QLatin1String(".test")));
}

bool allowedRedirect(const QUrl &start, const QUrl &target) {
    if (!allowedHost(target))
        return false;
    if (start.scheme() != QLatin1String("https"))
        return true;
    const QHostAddress address(target.host());
    return target.scheme() == QLatin1String("https") && target.host() != QLatin1String("localhost") &&
           (address.isNull() || !Http::isLocalAddress(address));
}

// The files a repository folder may hold, most likely first: Mihon and
// Aniyomi indexes (and the repo.json beside them, or a store's index.pb,
// a tenth of its index.json),
// LNReader plugin lists (published under .dist/ on their own branch) and
// Mana's.
const QStringList kIndexFiles{QStringLiteral("index.min.json"), QStringLiteral("repo.json"), QStringLiteral("index.pb"),
                              QStringLiteral("index.json"),     QStringLiteral(".dist/plugins.min.json"),
                              QStringLiteral("plugins.min.json"), QStringLiteral("plugins.json"),
                              QStringLiteral("sources.json")};

// A file (its name has an extension: index.min.json, index.pb, a page)
// rather than a folder.
bool looksLikeFile(const QString &path) {
    const auto name = path.section(QLatin1Char('/'), -1);
    return name.contains(QLatin1Char('.')) && !name.endsWith(QLatin1Char('.'));
}

QUrl normalized(QString text) {
    text = text.trimmed();
    // "owner/repo": a GitHub repository.
    static const QRegularExpression shorthand(QStringLiteral(R"(^[A-Za-z0-9-]+/[A-Za-z0-9._-]+/?$)"));
    if (shorthand.match(text).hasMatch() && !text.section(QLatin1Char('/'), 0, 0).contains(QLatin1Char('.')))
        text.prepend(QStringLiteral("https://github.com/"));
    if (!text.contains(QLatin1String("://")))
        text.prepend(QStringLiteral("https://"));
    return QUrl(text);
}

// A GitHub repository's branches, the ones that hold repositories first:
// "repo" (Mihon and Aniyomi publish there), LNReader's "plugins/vX" (newest
// first), then the default and the rest. Empty when GitHub does not say
// (offline, or its API's hourly limit).
QStringList githubBranches(const QString &repo) {
    QStringList names;
    QString fallback;
    try {
        Request request;
        request.url = QUrl(QStringLiteral("https://api.github.com/repos/%1/branches?per_page=100").arg(repo));
        request.headers = {{"Accept", "application/vnd.github+json"}};
        request.timeoutMs = 15000;
        const auto response = Http::send(request);
        if (!response.ok())
            return {};
        for (const auto &value : QJsonDocument::fromJson(response.body).array())
            names.append(value.toObject().value("name").toString());
        request.url = QUrl(QStringLiteral("https://api.github.com/repos/%1").arg(repo));
        const auto info = Http::send(request);
        if (info.ok())
            fallback = QJsonDocument::fromJson(info.body).object().value("default_branch").toString();
    } catch (const Error &) {
        return {};
    }
    QStringList plugins;
    for (const auto &name : std::as_const(names))
        if (name.startsWith(QLatin1String("plugins/")))
            plugins.append(name);
    std::sort(plugins.begin(), plugins.end(), [](const QString &a, const QString &b) {
        return QVersionNumber::fromString(a.mid(9)) > QVersionNumber::fromString(b.mid(9));
    });
    QStringList out;
    if (names.contains(QLatin1String("repo")))
        out.append(QStringLiteral("repo"));
    out += plugins;
    if (!fallback.isEmpty())
        out.append(fallback);
    for (const auto *name : {"main", "master"})
        if (names.contains(QLatin1String(name)))
            out.append(QLatin1String(name));
    out.removeDuplicates();
    return out;
}

// The files to try for a link, most likely first. A link to a file is that
// file (a GitHub page of one becomes its raw address); a folder, a raw
// branch or a repository's page (GitHub, Codeberg/Forgejo/Gitea, GitLab,
// jsDelivr) becomes every index file on every branch that may hold one.
QList<QUrl> repositoryCandidates(const QString &text) {
    auto url = normalized(text);
    const auto host = url.host().toLower();
    auto parts = url.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
    const auto inFolder = [](const QString &base) {
        QList<QUrl> out;
        for (const auto &file : kIndexFiles)
            out.append(QUrl(base + file));
        return out;
    };
    const bool github = host == QLatin1String("github.com") || host == QLatin1String("www.github.com");
    if (github && parts.size() >= 2) {
        const auto repo = parts.at(0) + QLatin1Char('/') + QString(parts.at(1)).remove(QRegularExpression(QStringLiteral("\\.git$")));
        // github.com/<owner>/<repo>/(blob|raw)/<branch>/<file>: the file itself.
        if (parts.size() > 4 && (parts.at(2) == QLatin1String("blob") || parts.at(2) == QLatin1String("raw")) && looksLikeFile(url.path()))
            return {QUrl(QStringLiteral("https://raw.githubusercontent.com/%1/%2").arg(repo, parts.mid(3).join(QLatin1Char('/'))))};
        QStringList branches;
        QString folder;
        if (parts.size() > 3 && parts.at(2) == QLatin1String("tree")) {
            // A branch name may hold slashes (plugins/v3.0.0): the rest is
            // tried both as more of the branch and as a folder.
            for (int cut = parts.size(); cut > 3; --cut)
                branches.append(parts.mid(3, cut - 3).join(QLatin1Char('/')));
            folder = parts.mid(4).join(QLatin1Char('/'));
        }
        branches += githubBranches(repo);
        branches += {QStringLiteral("repo"), QStringLiteral("main"), QStringLiteral("master")};
        branches.removeDuplicates();
        QList<QUrl> out;
        for (const auto &branch : std::as_const(branches)) {
            out += inFolder(QStringLiteral("https://raw.githubusercontent.com/%1/%2/").arg(repo, branch));
            if (!folder.isEmpty() && !branch.contains(QLatin1Char('/')))
                out += inFolder(QStringLiteral("https://raw.githubusercontent.com/%1/%2/%3/").arg(repo, branch, folder));
        }
        return out;
    }
    if (looksLikeFile(url.path()))
        return {url};
    // A folder: its index files.
    auto base = url.toString(QUrl::RemoveQuery | QUrl::RemoveFragment);
    if (!base.endsWith(QLatin1Char('/')))
        base += QLatin1Char('/');
    QList<QUrl> out = inFolder(base);
    // raw.githubusercontent.com/<owner>/<repo>: its branches.
    if (host == QLatin1String("raw.githubusercontent.com") && parts.size() == 2) {
        out.clear();
        auto branches = githubBranches(parts.at(0) + QLatin1Char('/') + parts.at(1));
        branches += {QStringLiteral("repo"), QStringLiteral("main"), QStringLiteral("master")};
        branches.removeDuplicates();
        for (const auto &branch : std::as_const(branches))
            out += inFolder(base + branch + QLatin1Char('/'));
    } else if (parts.size() == 2) {
        // A repository's page elsewhere: Codeberg, Forgejo and Gitea serve
        // files at /raw/branch/<branch>/, GitLab at /-/raw/<branch>/.
        for (const auto *branch : {"main", "master", "repo"}) {
            out += inFolder(base + QStringLiteral("raw/branch/%1/").arg(QLatin1String(branch)));
            out += inFolder(base + QStringLiteral("-/raw/%1/").arg(QLatin1String(branch)));
        }
    }
    return out;
}

Response fetch(const QUrl &url, const QString &etag = {}, const QString &modified = {}, int maxBytes = 64 * 1024 * 1024) {
    if (!url.isValid() || !allowedHost(url))
        throw Error(QStringLiteral("Repositories must be https links."));
    Request request;
    request.url = url;
    request.timeoutMs = 30000;
    request.maxBytes = maxBytes;
    request.guard = [url](const QUrl &target) {
        return allowedRedirect(url, target) ? QString() : QStringLiteral("The repository redirected to an unsupported address.");
    };
    request.headers = {{"Accept", "application/json, application/x-protobuf, */*"}};
    if (!etag.isEmpty())
        request.headers.append({"If-None-Match", etag.toUtf8()});
    if (!modified.isEmpty())
        request.headers.append({"If-Modified-Since", modified.toUtf8()});
    const auto response = Http::send(request);
    if (response.status == 304)
        return response;
    if (response.status == 404)
        throw Error(QObject::tr("There is no repository at %1.").arg(url.toString()), 404);
    if (!response.ok())
        throw Error(QStringLiteral("%1 answered HTTP %2.").arg(url.host()).arg(response.status), response.status);
    return response;
}

QUrl containingUrl(const Response &response, const QUrl &requested) {
    return response.finalUrl.isValid() && !response.finalUrl.isEmpty() ? response.finalUrl : requested;
}

void readCloudStreamLists(RepoState &state, const QStringList &links) {
    constexpr int maxLists = 16;
    constexpr int perBatch = 4;
    constexpr int maxListBytes = 4 * 1024 * 1024;
    if (links.size() > maxLists)
        throw Error(QStringLiteral("The repository has too many extension lists."));

    auto cached = state.indexCache.value("lists").toObject();
    // Old releases cached only the first list. Keep those rows until the
    // corresponding list has been successfully read.
    if (cached.isEmpty() && !state.packages.isEmpty() && state.repo.listUrl != state.repo.url) {
        cached.insert(state.repo.listUrl, QJsonObject{{"packages", packagesJson(state.packages)}});
    }
    QJsonObject lists;
    int failed = 0;
    for (int start = 0; start < links.size(); start += perBatch) {
        QList<std::function<QJsonObject()>> jobs;
        for (const auto &link : links.mid(start, perBatch)) {
            jobs.append([link, manifest = QUrl(state.repo.url), previous = cached.value(link).toObject()] {
                const QUrl url(link);
                if (!allowedRedirect(manifest, url))
                    throw Error(QStringLiteral("An extension list has an unsupported address."));
                const auto reply = fetch(url, previous.value("etag").toString(), previous.value("modified").toString(), maxListBytes);
                if (reply.status == 304 && previous.contains("packages"))
                    return previous;
                const auto from = containingUrl(reply, url);
                auto doc = parseIndex(reply.body, from, Kind::CloudStream);
                if (!doc.hasPackages || doc.type != IndexDocument::Type::PluginList)
                    throw Error(QStringLiteral("An extension list could not be read."));
                doc.packages.removeIf([&](const Package &p) { return !allowedRedirect(from, QUrl(p.fileUrl)); });
                for (auto &p : doc.packages)
                    p.indexUrl = link;
                return QJsonObject{{"packages", packagesJson(doc.packages)},
                                   {"etag", QString::fromUtf8(reply.header("ETag"))},
                                   {"modified", QString::fromUtf8(reply.header("Last-Modified"))}};
            });
        }
        const auto results = parallel<QJsonObject>(jobs);
        for (int i = 0; i < results.size(); ++i) {
            const auto &link = links[start + i];
            if (results[i].ok())
                lists.insert(link, *results[i].value);
            else {
                ++failed;
                if (cached.contains(link))
                    lists.insert(link, cached.value(link));
            }
        }
    }
    if (CancelScope::cancelled())
        throw Error(QStringLiteral("Cancelled"), 499);
    if (failed && lists.isEmpty())
        throw Error(QStringLiteral("The repository's extension lists could not be read."));

    QMap<QString, Package> entries;
    QSet<QString> conflicts;
    for (const auto &link : links) {
        for (const auto &value : lists.value(link).toObject().value("packages").toArray()) {
            auto p = Package::fromJson(value.toObject());
            p.indexUrl = link;
            const auto key = p.pkg.toCaseFolded();
            auto at = entries.find(key);
            if (at == entries.end()) {
                entries.insert(key, p);
                continue;
            }
            // An unsigned list must not replace another list's URL under an
            // existing ID. Case collisions also share a folder on Windows.
            if (at->pkg != p.pkg || at->fileUrl != p.fileUrl) {
                conflicts.insert(key);
                continue;
            }
            const auto warning = std::max(at->warning, p.warning);
            const bool torrent = at->torrent || p.torrent;
            if (p.versionCode > at->versionCode) {
                p.indexUrl = at->indexUrl;
                *at = p;
            }
            at->warning = warning;
            at->torrent = torrent;
        }
    }
    for (const auto &id : conflicts)
        entries.remove(id);
    state.packages = entries.values();
    state.repo.listUrl = links.value(0);
    state.indexCache.insert("links", QJsonArray::fromStringList(links));
    state.indexCache.insert("lists", lists);
    state.error = failed ? QObject::tr("Some extension lists could not be refreshed. Saved results are shown where available.") : QString();
    if (!conflicts.isEmpty())
        state.error += (state.error.isEmpty() ? QString() : QStringLiteral(" ")) +
                       QStringLiteral("Extensions with conflicting package identifiers were hidden.");
}

// GitHub answers 60 questions an hour from one address, which a whole phone
// network may share. Refused, its own pages say the same about a release: its
// tag (where "latest" leads), its files and when it came out.
QByteArray releaseFromPages(const QString &repository) {
    const auto ask = [](const QString &url, const char *method = "GET") {
        Request request;
        request.url = QUrl(url);
        request.method = method;
        request.timeoutMs = 20000;
        return Http::send(request);
    };
    const auto latest = ask(QStringLiteral("https://github.com/%1/releases/latest").arg(repository), "HEAD");
    const auto place = latest.finalUrl.toString(QUrl::FullyEncoded);
    const auto cut = place.indexOf(QLatin1String("/releases/tag/"));
    if (!latest.ok() || cut < 0)
        return {};
    // (It may have been renamed: where it is now.)
    const auto home = place.left(cut), tag = place.mid(cut + 14);
    const auto files = ask(home + QStringLiteral("/releases/expanded_assets/") + tag);
    if (!files.ok())
        return {};
    const auto text = files.text();
    static const QRegularExpression link(QStringLiteral(R"re(href="(/[^"]+/releases/download/[^"]+)")re"));
    QJsonArray assets;
    for (auto it = link.globalMatch(text); it.hasNext();) {
        const auto path = it.next().captured(1);
        assets.append(QJsonObject{{"name", QUrl::fromPercentEncoding(path.section(QLatin1Char('/'), -1).toLatin1())},
                                  {"browser_download_url", QStringLiteral("https://github.com") + path}});
    }
    // As the API dates it: in its feed. An old one is no longer in there:
    // its first file's date then.
    static const QRegularExpression date(QStringLiteral(R"re(datetime="([^"]+)")re"));
    auto published = date.match(text).captured(1);
    for (const auto &entry : ask(home + QStringLiteral("/releases.atom")).text().split(QStringLiteral("<entry>")).mid(1))
        if (entry.contains(QStringLiteral("/releases/tag/") + tag + QLatin1Char('"')))
            published = entry.section(QStringLiteral("<updated>"), 1).section(QLatin1Char('<'), 0, 0);
    return QJsonDocument(QJsonObject{{"tag_name", QUrl::fromPercentEncoding(tag.toLatin1())}, {"published_at", published}, {"assets", assets}})
        .toJson(QJsonDocument::Compact);
}

// Echo's lists name no file or version: each extension's latest GitHub (or
// GitLab) release does, as Echo's app reads it (its tag is the version, its first
// .eapk the file; the version code is when it was published, so newer is
// larger). Kept an hour.
bool resolveEcho(Package &p) {
    if (p.kind != Kind::Echo || p.versionCode > 0)
        return true;
    QUrl url(p.fileUrl);
    QString repository;
    static const QRegularExpression github(QStringLiteral(R"(^/repos/([^/]+/[^/]+))"));
    static const QRegularExpression gitlab(QStringLiteral(R"(^(https://gitlab\.com/api/v4/projects/[^/?]+/releases))"));
    if (url.host() == QLatin1String("api.github.com")) {
        const auto m = github.match(url.path());
        if (!m.hasMatch())
            return false;
        repository = m.captured(1);
        url = QUrl(QStringLiteral("https://api.github.com/repos/%1/releases/latest").arg(repository));
    } else if (const auto m = gitlab.match(url.toString(QUrl::FullyEncoded)); m.hasMatch()) {
        url = QUrl(m.captured(1) + QStringLiteral("/permalink/latest"));
    } else if (!allowedHost(url) || !(url.host().endsWith(QLatin1String(".test")) || url.host() == QLatin1String("localhost") ||
                                      url.host() == QLatin1String("127.0.0.1"))) {
        // Nowhere else (a test server stands in for them).
        return false;
    }
    const auto key = QStringLiteral("echo-release|") + url.toString();
    auto body = Database::cacheGet(key);
    if (!body) {
        // When GitHub answers again.
        static std::atomic<qint64> rests{0};
        const auto now = QDateTime::currentSecsSinceEpoch();
        if (repository.isEmpty() || now >= rests) {
            Request request;
            request.url = url;
            request.timeoutMs = 20000;
            request.headers = {{"Accept", "application/vnd.github+json"}};
            const auto response = Http::send(request);
            if (response.ok())
                body = response.body;
            else if (repository.isEmpty() || (response.status != 403 && response.status != 429))
                return false;
            else
                rests = std::clamp(response.header("X-RateLimit-Reset").toLongLong(), now + 60, now + 3600);
        }
        if (!body)
            body = releaseFromPages(repository);
        if (body->isEmpty())
            return false;
        Database::cachePut(key, *body, 3600);
    }
    const auto doc = QJsonDocument::fromJson(*body);
    // A list of releases (the newest first) or one.
    QJsonObject release = doc.object();
    for (const auto &value : doc.array())
        if (!value.toObject().value("draft").toBool() && !value.toObject().value("prerelease").toBool()) {
            release = value.toObject();
            break;
        }
    // (GitLab names what a release holds and when it came out otherwise.)
    const auto assets = release.value("assets");
    const auto files = assets.isObject() ? assets.toObject().value("links").toArray() : assets.toArray();
    QString file;
    for (const auto &value : files) {
        const auto o = value.toObject();
        const auto name = o.value("name").toString();
        if (name.endsWith(QLatin1String(".eapk")) || (file.isEmpty() && name.endsWith(QLatin1String(".apk"))))
            file = o.value(o.contains("browser_download_url") ? "browser_download_url" : "url").toString();
        if (name.endsWith(QLatin1String(".eapk")))
            break;
    }
    const auto published = QDateTime::fromString(
        release.value(release.contains("published_at") ? "published_at" : "released_at").toString(), Qt::ISODate);
    if (file.isEmpty() || !published.isValid())
        return false;
    p.fileUrl = url.resolved(QUrl(file)).toString();
    p.versionName = release.value("tag_name").toString();
    p.versionCode = published.toSecsSinceEpoch();
    return true;
}

// The releases of those that are installed, for their updates. The others'
// are asked for as they are installed: a list of thirty would take half of
// what GitHub answers in an hour each time it is read.
void resolveEcho(QList<Package> &packages, const QList<Package> &before = {}) {
    const auto installed = reading([](const State &s) { return s.installed.keys(); }, false);
    QList<int> places;
    QList<std::function<Package()>> jobs;
    for (int i = 0; i < packages.size(); ++i)
        if (const auto &p = packages[i]; installed.contains(id(p.kind, p.pkg))) {
            places.append(i);
            jobs.append([p] {
                auto resolved = p;
                resolveEcho(resolved);
                return resolved;
            });
        }
    const auto results = parallel<Package>(jobs);
    for (int r = 0; r < results.size(); ++r) {
        auto &package = packages[places[r]];
        if (results[r].ok())
            package = *results[r].value;
        if (package.versionCode > 0)
            continue;
        for (const auto &old : before)
            if (old.pkg == package.pkg && old.versionCode > 0)
                package = old;
    }
}

// Reads a repository: follows repo.json, index_v2 and extension lists until
// it has the repository's details and its extensions.
RepoState read(const QUrl &start, std::optional<Kind> hint) {
    RepoState state;
    std::optional<Repository> repo;
    std::optional<QList<Package>> packages;
    QUrl next = start;
    QString listEtag, listModified;
    for (int step = 0; step < 4 && next.isValid(); ++step) {
        const auto response = fetch(next);
        const auto doc = parseIndex(response.body, containingUrl(response, next), hint);
        if (doc.type == IndexDocument::Type::Unknown)
            throw Error(step == 0 ? QObject::tr("That link is not an extension or plugin repository.")
                                  : QStringLiteral("The repository's files could not be read."));
        if (doc.repo && !repo)
            repo = doc.repo;
        if (doc.type == IndexDocument::Type::CloudStreamRepo) {
            state.repo = *doc.repo;
            state.repo.url = next.toString();
            readCloudStreamLists(state, doc.pluginLists);
            state.etag = QString::fromUtf8(response.header("ETag"));
            state.modified = QString::fromUtf8(response.header("Last-Modified"));
            return state;
        }
        if (doc.hasPackages && (!packages || doc.type == IndexDocument::Type::ExtensionList ||
                                doc.type == IndexDocument::Type::Store)) {
            packages = doc.packages;
            listEtag = QString::fromUtf8(response.header("ETag"));
            listModified = QString::fromUtf8(response.header("Last-Modified"));
        }
        // A legacy repository with a newer store (index_v2) is read as the
        // store.
        const bool better = doc.type == IndexDocument::Type::LegacyRepo && !doc.follow.endsWith(QLatin1String("index.min.json"));
        if (better) {
            repo.reset();
            packages.reset();
        } else if (repo && packages) {
            break;
        }
        next = doc.follow.isEmpty() ? QUrl() : QUrl(doc.follow);
    }
    if (!repo || !packages)
        throw Error(QStringLiteral("The repository's files could not be read."));
    if (!isUnsignedKind(repo->kind) && repo->signingKey.isEmpty())
        throw Error(QObject::tr("The repository has no signing key, so its extensions cannot be checked."));
    // One kind per repository: the hint, else what most extensions are.
    // These files say what they are, whatever link led there.
    Kind kind = repo->kind == Kind::CloudStream || repo->kind == Kind::Echo || repo->kind == Kind::Mana ? repo->kind : hint.value_or(repo->kind);
    if (!hint && !isUnsignedKind(repo->kind)) {
        int anime = 0;
        for (const auto &p : *packages)
            anime += p.kind == Kind::Aniyomi;
        kind = anime * 2 > packages->size() ? Kind::Aniyomi : Kind::Mihon;
    }
    repo->kind = kind;
    for (auto &p : *packages)
        p.kind = kind;
    if (kind == Kind::Echo)
        resolveEcho(*packages);
    state.repo = *repo;
    state.packages = *packages;
    state.etag = listEtag;
    state.modified = listModified;
    return state;
}

// A repository that publishes in another format now (index.pb where its
// index.min.json was) keeps its folder: what is there beside the file that
// is gone.
std::optional<RepoState> readBeside(const QUrl &gone, std::optional<Kind> hint) {
    const auto name = gone.path().section(QLatin1Char('/'), -1);
    if (std::none_of(kIndexFiles.begin(), kIndexFiles.end(), [&](const QString &file) { return file.section(QLatin1Char('/'), -1) == name; }))
        return std::nullopt;
    for (const auto &file : kIndexFiles) {
        const auto url = gone.resolved(QUrl(file));
        if (url == gone)
            continue;
        try {
            return read(url, hint);
        } catch (const Error &) {
            // Not that one.
        }
    }
    return std::nullopt;
}

bool isGone(const Error &e) { return e.status() == 404 || e.status() == 410; }

void storeRepo(const RepoState &r, bool fresh) {
    auto info = r.repo.toJson();
    if (!r.indexCache.isEmpty())
        info.insert("indexCache", r.indexCache);
    if (fresh)
        Database::exec(QStringLiteral("INSERT INTO ext_repos(url, kind, info, packages, etag, modified, refreshed_at, added_at, error) "
                                      "VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(url) DO UPDATE SET kind = excluded.kind, "
                                      "info = excluded.info, packages = excluded.packages, etag = excluded.etag, "
                                      "modified = excluded.modified, refreshed_at = excluded.refreshed_at, error = excluded.error"),
                       {r.repo.url, kindName(r.repo.kind), compact(info), compact(packagesJson(r.packages)), r.etag, r.modified,
                        Database::now(), Database::now(), r.error});
    else
        Database::exec(QStringLiteral("UPDATE ext_repos SET info = ?, packages = ?, etag = ?, modified = ?, refreshed_at = ?, error = ? WHERE url = ?"),
                       {compact(info), compact(packagesJson(r.packages)), r.etag, r.modified, Database::now(),
                        r.error.isEmpty() ? QVariant() : QVariant(r.error), r.repo.url});
}

QString contentBase(const QString &lang) { return baseLanguage(lang); }

bool inLanguage(const QString &lang, const QString &language) {
    const auto base = contentBase(lang);
    return base == language || base == QLatin1String("all") || base == QLatin1String("multi");
}

// On computers a Mihon extension that also comes as a Java jar is installed
// from the jar: the host runs it as it is, while converting the APK's
// Dalvik code fails for builds minified as Keiyoushi's are since lib 1.6.
bool usesJar(const Package &p) {
#ifdef Q_OS_ANDROID
    Q_UNUSED(p)
    return false;
#else
    return p.kind == Kind::Mihon && !p.jarUrl.isEmpty();
#endif
}

QString libProblem(const Package &p) {
    switch (libSupport(p.kind, p.lib)) {
    case LibSupport::Supported: return {};
    case LibSupport::TooNew: return QStringLiteral("%1 needs a newer SCANCORE. Update SCANCORE to use it.").arg(p.name);
    case LibSupport::TooOld: return QStringLiteral("%1 is too old for SCANCORE. Its repository may have a newer version.").arg(p.name);
    case LibSupport::Unknown: return QStringLiteral("%1 uses an extension version SCANCORE does not know (%2).").arg(p.name, p.lib);
    }
    return {};
}

} // namespace

void Manager::setStorage(const QString &folder) { g_storage = folder; }
QString Manager::storage() { return g_storage; }

void Manager::setChangedCallback(std::function<void()> callback) {
    QMutexLocker lock(&g_callbackMutex);
    g_changed = std::move(callback);
}

void Manager::reload() {
    QWriteLocker lock(&g_lock);
    g_state = State();
}

// ---------------------------------------------------------------- repositories

// CloudStream's ways of naming a repository: cloudstreamrepo://<address>,
// https://cs.repo/<address>, and short codes (a word, or "!word"), which
// cutt.ly or py.md redirect to its repo.json. Echo's codes are words too,
// which v.gd redirects to an extension list: tried when CloudStream has no
// repository by that code.
static QString cloudStreamAddress(const QString &text) {
    auto t = text.trimmed();
    static const QRegularExpression prefix(QStringLiteral(R"(^(cloudstreamrepo://|https?://cs\.repo/\??))"), QRegularExpression::CaseInsensitiveOption);
    if (const auto m = prefix.match(t); m.hasMatch()) {
        t = t.mid(m.capturedLength());
        return t.contains(QLatin1String("://")) ? t : QStringLiteral("https://") + t;
    }
    static const QRegularExpression code(QStringLiteral(R"(^!?[A-Za-z0-9_-]+$)"));
    if (!code.match(t).hasMatch())
        return text;
    const auto follow = [](const QUrl &url) -> QString {
        Request request;
        request.url = url;
        request.method = "HEAD";
        request.timeoutMs = 15000;
        const auto response = Http::send(request);
        if (response.finalUrl.host() == url.host())
            return {};
        return response.finalUrl.toString();
    };
    auto target = follow(t.startsWith(QLatin1Char('!')) ? QUrl(QStringLiteral("https://py.md/") + t.mid(1)) : QUrl(QStringLiteral("https://cutt.ly/") + t));
    if (target.isEmpty() && !t.startsWith(QLatin1Char('!')))
        target = follow(QUrl(QStringLiteral("https://v.gd/") + t));
    if (target.isEmpty())
        throw Error(QStringLiteral("No repository has the code %1.").arg(t), 404);
    return target;
}

RepositoryPreview Manager::preview(const QString &original, std::optional<Kind> hint) {
    const auto text = cloudStreamAddress(original);
    const auto first = normalized(text);
    if (!first.isValid() || first.host().isEmpty())
        throw Error(QObject::tr("That is not a link."));
    auto candidates = repositoryCandidates(text);
    // Which of them exist, asked all at once (a HEAD each); a server that
    // does not answer HEAD keeps its candidate.
    if (candidates.size() > 1) {
        QList<std::function<int()>> checks;
        for (const auto &candidate : std::as_const(candidates))
            checks.append([candidate] {
                if (!allowedHost(candidate))
                    return 404;
                Request request;
                request.url = candidate;
                request.method = "HEAD";
                request.timeoutMs = 15000;
                request.guard = [candidate](const QUrl &target) {
                    return allowedRedirect(candidate, target) ? QString() : QStringLiteral("Unsupported repository address.");
                };
                return Http::send(request).status;
            });
        const auto answers = parallel<int>(checks);
        QList<QUrl> existing;
        for (int i = 0; i < candidates.size(); ++i)
            if (!answers[i].ok() || (*answers[i].value != 404 && *answers[i].value != 410 && *answers[i].value != 400))
                existing.append(candidates[i]);
        if (existing.isEmpty())
            throw Error(QObject::tr("No extension or plugin repository was found at that link. Paste the repository's page, "
                                       "or the link to its index.min.json, repo.json or plugins.min.json."),
                        404);
        candidates = existing;
    }
    RepoState state;
    QString lastError;
    bool found = false;
    for (int i = 0; i < candidates.size() && !found; ++i) {
        try {
            state = read(candidates.at(i), hint);
            found = true;
        } catch (const Error &e) {
            // Not a repository there: the next one.
            if (candidates.size() == 1) {
                if (isGone(e))
                    if (auto beside = readBeside(candidates.first(), hint)) {
                        state = *beside;
                        found = true;
                        break;
                    }
                throw;
            }
            lastError = e.message();
        }
    }
    if (!found)
        throw Error(lastError.isEmpty() ? QObject::tr("That link is not an extension or plugin repository.") : lastError);
    // A plugin list names no repository: its GitHub owner and name do.
    if (isUnsignedKind(state.repo.kind) && (state.repo.name.isEmpty() || state.repo.name.contains(QLatin1Char('.')))) {
        const QUrl list(state.repo.url);
        const auto path = list.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
        const auto host = list.host().toLower();
        if ((host == QLatin1String("raw.githubusercontent.com") || host.endsWith(QLatin1String("github.com"))) && path.size() >= 2)
            state.repo.name = path.at(0) + QLatin1Char('/') + path.at(1);
        else if (host == QLatin1String("cdn.jsdelivr.net") && path.size() >= 3)
            state.repo.name = path.at(1) + QLatin1Char('/') + path.at(2).section(QLatin1Char('@'), 0, 0);
        state.repo.badge = state.repo.name;
    }
    RepositoryPreview preview;
    preview.repo = state.repo;
    preview.packages = state.packages;
    preview.indexCache = state.indexCache;
    preview.refreshError = state.error;
    preview.autoInstall = autoInstallSelection(state.packages, contentLanguage(),
                                               Database::pref(QStringLiteral("setting.showNsfwSources"), false).toBool());
    if (preview.indexCache.isEmpty() && preview.repo.listUrl.isEmpty())
        preview.repo.listUrl = state.repo.url;
    return preview;
}

Repository Manager::add(const RepositoryPreview &preview) {
    BusyPackage busy(QStringLiteral("repo:") + preview.repo.url);
    RepoState state;
    state.repo = preview.repo;
    state.packages = preview.packages;
    state.indexCache = preview.indexCache;
    state.error = preview.refreshError;
    storeRepo(state, true);
    writing([&](State &s) {
        s.repos.erase(std::remove_if(s.repos.begin(), s.repos.end(), [&](const RepoState &r) { return r.repo.url == state.repo.url; }),
                      s.repos.end());
        s.repos.append(state);
        return 0;
    });
    changed();
    return state.repo;
}

void Manager::removeRepository(const QString &url) {
    BusyPackage busy(QStringLiteral("repo:") + url);
    Database::exec(QStringLiteral("DELETE FROM ext_repos WHERE url = ?"), {url});
    writing([&](State &s) {
        s.repos.erase(std::remove_if(s.repos.begin(), s.repos.end(), [&](const RepoState &r) { return r.repo.url == url; }),
                      s.repos.end());
        return 0;
    });
    // Its extensions stay installed; those it vouched for need trust again.
    changed();
}

QList<Repository> Manager::repositories() {
    return reading([](const State &s) {
        QList<Repository> out;
        for (const auto &r : s.repos)
            out.append(r.repo);
        return out;
    }, false);
}

QList<RepositoryStatus> Manager::repositoryStatus() {
    return reading([](const State &s) {
        QList<RepositoryStatus> out;
        for (const auto &r : s.repos)
            out.append({r.repo, int(r.packages.size()), r.error});
        return out;
    });
}

std::optional<RepositoryLink> Manager::parseLink(const QString &link) {
    const QUrl url(link.trimmed());
    const auto scheme = url.scheme().toLower();
    // The action is the host and path together ("add-repo", "repos/add").
    const auto action = (url.host() + url.path()).toLower().remove(QLatin1Char('/'));
    std::optional<Kind> kind;
    if (scheme == QLatin1String("tachiyomi") || scheme == QLatin1String("mihon"))
        kind = Kind::Mihon;
    else if (scheme == QLatin1String("aniyomi"))
        kind = Kind::Aniyomi;
    else if (scheme == QLatin1String("lnreader"))
        kind = Kind::LNReader;
    else if (scheme == QLatin1String("cloudstreamrepo"))
        // The whole link is the repository's address.
        return RepositoryLink{link.trimmed(), Kind::CloudStream};
    else if (scheme == QLatin1String("mana")) {
        // mana://add-repo?url=…, and mana://install-source?repo=…&id=….
        const QUrlQuery query(url);
        const auto repo = query.queryItemValue(action == QLatin1String("install-source") ? QStringLiteral("repo") : QStringLiteral("url"), QUrl::FullyDecoded).trimmed();
        if (repo.isEmpty())
            return std::nullopt;
        return RepositoryLink{repo, Kind::Mana};
    } else if (scheme != QLatin1String("scancore"))
        return std::nullopt;
    const bool adds = action == QLatin1String("add-repo") || action == QLatin1String("addrepo") ||
                      action == QLatin1String("reposadd") || action == QLatin1String("repoadd") ||
                      action == QLatin1String("extension-store") || action == QLatin1String("add-extension-store");
    if (!adds)
        return std::nullopt;
    const auto target = QUrlQuery(url).queryItemValue(QStringLiteral("url"), QUrl::FullyDecoded).trimmed();
    if (target.isEmpty())
        return std::nullopt;
    if (scheme == QLatin1String("scancore"))
        kind = kindFrom(QUrlQuery(url).queryItemValue(QStringLiteral("kind")));
    return RepositoryLink{target, kind};
}

bool Manager::refresh(const QString &url) {
    BusyPackage busy(QStringLiteral("repo:") + url);
    auto current = reading([&](const State &s) -> std::optional<RepoState> {
        for (const auto &r : s.repos)
            if (r.repo.url == url)
                return r;
        return std::nullopt;
    });
    if (!current)
        throw Error(QStringLiteral("That repository is not added."));
    RepoState next = *current;
    try {
        if (current->repo.kind == Kind::CloudStream &&
            (current->indexCache.contains("links") || current->repo.listUrl != current->repo.url)) {
            const bool indexed = current->indexCache.contains("links");
            const auto manifest = fetch(QUrl(url), indexed ? current->etag : QString(), indexed ? current->modified : QString(),
                                        1024 * 1024);
            QStringList links;
            if (manifest.status == 304 && indexed) {
                for (const auto &link : current->indexCache.value("links").toArray())
                    links.append(link.toString());
            } else {
                const auto doc = parseIndex(manifest.body, containingUrl(manifest, QUrl(url)), Kind::CloudStream);
                if (doc.type != IndexDocument::Type::CloudStreamRepo)
                    throw Error(QStringLiteral("The repository's extension manifest could not be read."));
                links = doc.pluginLists;
                next.etag = QString::fromUtf8(manifest.header("ETag"));
                next.modified = QString::fromUtf8(manifest.header("Last-Modified"));
            }
            readCloudStreamLists(next, links);
        } else {
            const QUrl listUrl(current->repo.listUrl.isEmpty() ? current->repo.url : current->repo.listUrl);
            // Echo's list stays the same when its extensions get new releases.
            const bool echo = current->repo.kind == Kind::Echo;
            const auto newKey = [&](const Repository &found) {
                if (!isUnsignedKind(current->repo.kind) && !found.signingKey.isEmpty() && found.signingKey != current->repo.signingKey)
                    throw Error(QObject::tr("The repository's signing key changed. Remove it and add it again if you trust the new key."));
            };
            std::optional<RepoState> moved;
            Response response;
            try {
                response = fetch(listUrl, echo ? QString() : current->etag, echo ? QString() : current->modified);
            } catch (const Error &e) {
                if (isGone(e))
                    moved = readBeside(listUrl, current->repo.kind);
                if (!moved)
                    throw;
            }
            next.error.clear();
            if (moved) {
                newKey(moved->repo);
                next.repo.listUrl = moved->repo.listUrl.isEmpty() ? moved->repo.url : moved->repo.listUrl;
                next.packages = moved->packages;
                next.etag = moved->etag;
                next.modified = moved->modified;
            } else if (response.status != 304) {
                const auto doc = parseIndex(response.body, containingUrl(response, listUrl), current->repo.kind);
                if (!doc.hasPackages)
                    throw Error(QObject::tr("The repository's list could not be read."));
                if (doc.repo)
                    newKey(*doc.repo);
                next.packages = doc.packages;
                for (auto &p : next.packages) {
                    p.kind = current->repo.kind;
                    if (p.kind == Kind::CloudStream)
                        p.indexUrl = listUrl.toString();
                }
                if (echo)
                    resolveEcho(next.packages, current->packages);
                next.etag = QString::fromUtf8(response.header("ETag"));
                next.modified = QString::fromUtf8(response.header("Last-Modified"));
            }
        }
    } catch (const Error &e) {
        // A failed refresh may already have replaced some package lists
        // in next. Keep the last complete snapshot across restarts too.
        next = *current;
        next.error = e.message();
        storeRepo(next, false);
        writing([&](State &s) {
            for (auto &r : s.repos)
                if (r.repo.url == url)
                    r.error = next.error;
            return 0;
        });
        throw;
    }
    const bool updated = next.error != current->error || packagesJson(next.packages) != packagesJson(current->packages);
    storeRepo(next, false);
    writing([&](State &s) {
        for (auto &r : s.repos)
            if (r.repo.url == url)
                r = next;
        return 0;
    });
    if (updated)
        changed();
    return updated;
}

void Manager::refreshAll() {
    for (const auto &repo : repositories())
        try {
            refresh(repo.url);
        } catch (const Error &) {
            // Kept with the repository as its error.
        }
    // The versions from before an update are not kept for ever.
    writing([](State &s) {
        const auto old = Database::now() - kKeepEarlier;
        const auto had = s.earlier.size();
        s.earlier.removeIf([&](auto it) {
            if (it->installedAt > old)
                return false;
            discardFile(it->path);
            return true;
        });
        if (s.earlier.size() != had)
            writeEarlier(s);
        return 0;
    });
    // For "checked … ago" on the Extensions page.
    Database::setPref(QStringLiteral("extensions.checkedAt"), Database::now());
}

QList<Package> Manager::available(std::optional<Kind> kind, QStringList *repos) {
    return reading([&](const State &s) {
        QHash<QString, int> at;
        QList<Package> out;
        QStringList from;
        for (const auto &r : s.repos) {
            if (kind && r.repo.kind != *kind)
                continue;
            for (const auto &p : r.packages) {
                const auto key = id(p.kind, p.pkg);
                if (const auto installed = s.installed.constFind(key); installed != s.installed.cend() &&
                    (!updateSource(s, *installed, r.repo.url) || !updatePackage(*installed, p)))
                    continue;
                if (const auto i = at.value(key, -1); i >= 0) {
                    if (p.versionCode > out[i].versionCode) {
                        out[i] = p;
                        from[i] = r.repo.url;
                    }
                } else {
                    at.insert(key, int(out.size()));
                    out.append(p);
                    from.append(r.repo.url);
                }
            }
        }
        if (repos)
            *repos = from;
        return out;
    });
}

QString Manager::repositoryOf(Kind kind, const QString &pkg) {
    return reading([&](const State &s) {
        QString best;
        qint64 version = -1;
        const auto installed = s.installed.value(id(kind, pkg));
        for (const auto &r : s.repos)
            if (r.repo.kind == kind && updateSource(s, installed, r.repo.url))
                for (const auto &p : r.packages)
                    if (p.pkg == pkg && p.versionCode > version && updatePackage(installed, p)) {
                        version = p.versionCode;
                        best = r.repo.url;
                    }
        return best;
    });
}

QList<Package> Manager::autoInstallSelection(const QList<Package> &packages, const QString &language, bool adult) {
    QList<Package> out;
    for (const auto &p : packages) {
        if (p.torrent || (!adult && p.warning == ContentWarning::Nsfw) || !libProblem(p).isEmpty())
            continue;
        const auto base = contentBase(p.lang);
        bool wanted = base == language;
        // Multi-language extensions when one of their sources is in it.
        if (!wanted && (base == QLatin1String("all") || base == QLatin1String("multi") || base.isEmpty()))
            // (Mana's are one source for all of them.)
            wanted = p.kind == Kind::Mana || std::any_of(p.sources.begin(), p.sources.end(),
                                 [&](const SourceInfo &s) { return contentBase(s.lang) == language; });
        if (wanted)
            out.append(p);
    }
    return out;
}

// ---------------------------------------------------------------- extensions

Installed Manager::install(Kind kind, const QString &pkg) {
    BusyPackage busy(id(kind, pkg));
    // An installed extension updates from its own repository (see
    // updateSource); a new one from whichever offers the newest version.
    QList<QPair<Package, QString>> offers;
    reading([&](const State &s) {
        const auto current = s.installed.value(id(kind, pkg));
        for (const auto &r : s.repos) {
            if (r.repo.kind != kind || !updateSource(s, current, r.repo.url))
                continue;
            for (const auto &p : r.packages)
                if (p.pkg == pkg && updatePackage(current, p))
                    offers.append({p, r.repo.url});
        }
        return 0;
    });
    if (offers.isEmpty())
        throw Error(QObject::tr("No repository lists that extension."));
    QString repoUrl;
    std::optional<Package> listed;
    for (auto &[offer, from] : offers)
        if (resolveEcho(offer) && (!listed || offer.versionCode > listed->versionCode)) {
            listed = offer;
            repoUrl = from;
        }
    if (!listed)
        throw Error(QStringLiteral("The latest release of %1 could not be found. Try again later.").arg(offers.first().first.name));
    const auto &package = *listed;
    if (const auto problem = libProblem(package); !problem.isEmpty())
        throw Error(problem);
    if (package.torrent)
        throw Error(QStringLiteral("%1 plays torrents, which SCANCORE cannot.").arg(package.name));
    if (g_storage.isEmpty())
        throw Error(QStringLiteral("Extensions have nowhere to be stored."));
    if (pkg == QLatin1String(".") || pkg == QLatin1String("..") || pkg.contains(QLatin1Char('/')) ||
        pkg.contains(QLatin1Char('\\')) || pkg.contains(QLatin1Char(':')))
        throw Error(QStringLiteral("The extension has an invalid package identifier."));

    // CloudStream plugins run on a runtime phones download separately.
    if (kind == Kind::CloudStream)
        Runtime::installCloudStream();
    else if (kind == Kind::Echo)
        Runtime::installEcho();

    const QUrl fileUrl(usesJar(package) ? package.jarUrl : package.fileUrl);
    if (!allowedHost(fileUrl))
        throw Error(QStringLiteral("%1 is not offered over https.").arg(package.name));
    Request request;
    request.url = fileUrl;
    request.timeoutMs = 60000;
    request.maxBytes = 64 * 1024 * 1024;
    request.guard = [fileUrl](const QUrl &target) {
        return allowedRedirect(fileUrl, target) ? QString() : QStringLiteral("The extension download redirected to an unsupported address.");
    };
    const auto response = Http::send(request);
    if (!response.ok() || response.body.isEmpty())
        throw Error(QStringLiteral("%1 could not be downloaded (HTTP %2).").arg(package.name).arg(response.status), response.status);

    QStringList signers;
    if (isSignedFile(kind)) {
        signers = apkSigners(response.body);
        if (signers.isEmpty())
            throw Error(QStringLiteral("%1 is not signed, so SCANCORE will not install it.").arg(package.name));
        // An update must come from the key that signed what is installed.
        if (const auto old = installedPackage(kind, pkg); old && !old->signers.isEmpty())
            for (const auto &signer : old->signers)
                if (!signers.contains(signer))
                    throw Error(QObject::tr("This version of %1 is signed with a different key than the one installed. "
                                               "Remove it first if you trust the new key.")
                                    .arg(package.name));
    }

    const auto old = installedPackage(kind, pkg);
    const auto folder = QStringLiteral("%1/%2/%3").arg(g_storage, kindName(kind), pkg);
    const auto suffix = kind == Kind::CloudStream ? "cs3" : kind == Kind::Echo ? "eapk" : isPluginKind(kind) ? "js" : usesJar(package) ? "jar" : "apk";
    const auto path = QStringLiteral("%1/%2-%3.%4").arg(folder).arg(package.versionCode).arg(
        QUuid::createUuid().toString(QUuid::Id128), QLatin1String(suffix));
    const auto discard = discardFile;
    {
        QDir().mkpath(folder);
        // A virus scanner may hold a file just written for a moment, so its
        // move into place is refused (several installed at once): again.
        bool saved = false;
        QString why;
        for (int go = 0; go < 6 && !saved; ++go) {
            if (go)
                QThread::msleep(40u << go);
            QSaveFile file(path);
            saved = file.open(QIODevice::WriteOnly) && file.write(response.body) == response.body.size() && file.commit();
            why = file.errorString();
        }
        if (!saved)
            throw Error(QStringLiteral("%1 could not be saved (%2).").arg(package.name, why));
    }
    // Code is loaded from read-only files (Android 14 refuses writable ones).
    if (!QFile::setPermissions(path, QFile::ReadOwner | QFile::ReadGroup | QFile::ReadOther)) {
        discard(path);
        throw Error(QStringLiteral("%1 could not be set to read-only.").arg(package.name));
    }

    Installed installed;
    installed.package = package;
    installed.repoUrl = repoUrl;
    installed.signers = signers;
    installed.path = path;
    installed.installedAt = Database::now();
    const auto language = contentLanguage();
    const bool anyInLanguage = std::any_of(package.sources.begin(), package.sources.end(),
                                           [&](const SourceInfo &s) { return inLanguage(s.lang, language); });
    try {
        Database::transaction([&] {
            Database::query(QStringLiteral("INSERT INTO ext_installed(kind, pkg, package, repo_url, signers, path, installed_at) "
                                           "VALUES(?, ?, ?, ?, ?, ?, ?) ON CONFLICT(kind, pkg) DO UPDATE SET package = excluded.package, "
                                           "repo_url = excluded.repo_url, signers = excluded.signers, path = excluded.path, "
                                           "installed_at = excluded.installed_at"),
                            {kindName(kind), pkg, compact(package.toJson()), repoUrl, signers.join(QLatin1Char(',')), path,
                             installed.installedAt});
            // New sources start on in the content language, or all start on
            // if none match. Existing switches survive an update.
            for (const auto &s : package.sources)
                Database::query(QStringLiteral("INSERT OR IGNORE INTO ext_sources(key, enabled) VALUES(?, ?)"),
                                {sourceKey(kind, s.id), !anyInLanguage || inLanguage(s.lang, language)});
        });
    } catch (...) {
        discard(path);
        throw;
    }
    writing([&](State &s) {
        s.installed.insert(id(kind, pkg), installed);
        for (const auto &source : package.sources) {
            const auto key = sourceKey(kind, source.id);
            if (!s.enabled.contains(key))
                s.enabled.insert(key, !anyInLanguage || inLanguage(source.lang, language));
        }
        installed.trusted = isTrusted(s, installed);
        // An update that breaks a source can be taken back (goBack).
        if (old && old->package.versionCode != package.versionCode && QFile::exists(old->path)) {
            if (const auto before = s.earlier.value(id(kind, pkg)); !before.path.isEmpty())
                discardFile(before.path);
            auto kept = *old;
            kept.installedAt = installed.installedAt;
            s.earlier.insert(id(kind, pkg), kept);
            writeEarlier(s);
        } else if (old) {
            discardFile(old->path);
        }
        return 0;
    });
    changed();
    return installed;
}

Installed Manager::goBack(Kind kind, const QString &pkg) {
    const auto key = id(kind, pkg);
    BusyPackage busy(key);
    const auto now = installedPackage(kind, pkg);
    auto before = reading([&](const State &s) { return s.earlier.value(key); });
    if (!now || before.path.isEmpty() || !QFile::exists(before.path))
        throw Error(QObject::tr("The earlier version is not kept any more."));
    const bool trusted = before.trusted;
    before.installedAt = Database::now();
    Database::transaction([&] {
        Database::query(QStringLiteral("UPDATE ext_installed SET package = ?, repo_url = ?, signers = ?, path = ?, installed_at = ? "
                                       "WHERE kind = ? AND pkg = ?"),
                        {compact(before.package.toJson()), before.repoUrl, before.signers.join(QLatin1Char(',')), before.path, before.installedAt,
                         kindName(kind), pkg});
        for (const auto &s : before.package.sources)
            Database::query(QStringLiteral("INSERT OR IGNORE INTO ext_sources(key, enabled) VALUES(?, 1)"), {sourceKey(kind, s.id)});
    });
    writing([&](State &s) {
        s.installed.insert(key, before);
        s.earlier.remove(key);
        s.held.insert(key);
        writeEarlier(s);
        writeHeld(s);
        before.trusted = isTrusted(s, before);
        return 0;
    });
    discardFile(now->path);
    // What the other version failed at says nothing about this one.
    for (const auto &source : before.package.sources)
        forgetSourceError(sourceKey(kind, source.id));
    // It was trusted at that version, by hand.
    if (trusted && !before.trusted)
        trust(kind, pkg);
    else
        changed();
    before.held = true;
    return before;
}

void Manager::hold(Kind kind, const QString &pkg, bool held) {
    writing([&](State &s) {
        if (held)
            s.held.insert(id(kind, pkg));
        else
            s.held.remove(id(kind, pkg));
        writeHeld(s);
        return 0;
    });
    changed();
}

void Manager::uninstall(Kind kind, const QString &pkg) {
    BusyPackage busy(id(kind, pkg));
    const auto old = installedPackage(kind, pkg);
    Database::exec(QStringLiteral("DELETE FROM ext_installed WHERE kind = ? AND pkg = ?"), {kindName(kind), pkg});
    Database::exec(QStringLiteral("DELETE FROM ext_trust WHERE kind = ? AND pkg = ?"), {kindName(kind), pkg});
    if (old) {
        discardFile(old->path);
        if (const auto before = reading([&](const State &s) { return s.earlier.value(id(kind, pkg)).path; }, false); !before.isEmpty())
            discardFile(before);
        QDir().rmdir(QFileInfo(old->path).absolutePath());
    }
    writing([&](State &s) {
        s.installed.remove(id(kind, pkg));
        s.trust.remove(id(kind, pkg));
        if (s.held.remove(id(kind, pkg)))
            writeHeld(s);
        if (s.earlier.remove(id(kind, pkg)))
            writeEarlier(s);
        return 0;
    });
    changed();
}

QList<Installed> Manager::installed(std::optional<Kind> kind) {
    return reading([&](const State &s) {
        // The newest version the repositories offer of each installed
        // package, in one pass over them (hundreds installed, thousands
        // offered: Extensions and Sources ask often).
        // Updates come from the repository an extension was installed from
        // while it is still added: another repository listing the same
        // package cannot take it over.
        QHash<QString, const Package *> newest;
        for (const auto &i : s.installed)
            if (!kind || i.package.kind == *kind)
                newest.insert(id(i.package.kind, i.package.pkg), nullptr);
        for (const auto &r : s.repos) {
            if (kind && r.repo.kind != *kind)
                continue;
            for (const auto &p : r.packages) {
                const auto key = id(p.kind, p.pkg);
                const auto it = newest.find(key);
                if (it == newest.end() || !updateSource(s, s.installed.value(key), r.repo.url) ||
                    !updatePackage(s.installed.value(key), p))
                    continue;
                if (!*it || p.versionCode > (*it)->versionCode)
                    *it = &p;
            }
        }
        QList<Installed> out;
        out.reserve(newest.size());
        for (auto i : s.installed) {
            if (kind && i.package.kind != *kind)
                continue;
            i.trusted = isTrusted(s, i);
            i.lib = libSupport(i.package.kind, i.package.lib);
            // An APK installed before its repository offered the jar is
            // replaced by it, at the same version.
            i.held = s.held.contains(id(i.package.kind, i.package.pkg));
            i.earlier = s.earlier.value(id(i.package.kind, i.package.pkg)).package.versionName;
            if (const auto *p = newest.value(id(i.package.kind, i.package.pkg));
                p && !i.held && (p->versionCode > i.package.versionCode ||
                      (p->versionCode == i.package.versionCode && usesJar(*p) && i.path.endsWith(QLatin1String(".apk")))))
                i.update = *p;
            out.append(i);
        }
        std::sort(out.begin(), out.end(), [](const Installed &a, const Installed &b) {
            return a.package.name.compare(b.package.name, Qt::CaseInsensitive) < 0;
        });
        return out;
    });
}

std::optional<Installed> Manager::installedPackage(Kind kind, const QString &pkg) {
    return reading([&](const State &s) -> std::optional<Installed> {
        if (!s.installed.contains(id(kind, pkg)))
            return std::nullopt;
        auto i = s.installed.value(id(kind, pkg));
        i.trusted = isTrusted(s, i);
        i.lib = libSupport(i.package.kind, i.package.lib);
        return i;
    }, false);
}

void Manager::trust(Kind kind, const QString &pkg) {
    const auto i = installedPackage(kind, pkg);
    if (!i || i->signers.isEmpty())
        return;
    Database::exec(QStringLiteral("INSERT INTO ext_trust(kind, pkg, version_code, signer) VALUES(?, ?, ?, ?) "
                                  "ON CONFLICT(kind, pkg) DO UPDATE SET version_code = excluded.version_code, signer = excluded.signer"),
                   {kindName(kind), pkg, i->package.versionCode, i->signers.last()});
    writing([&](State &s) {
        s.trust.insert(id(kind, pkg), {i->package.versionCode, i->signers.last()});
        return 0;
    });
    changed();
}

QList<Installed> Manager::updates() {
    QList<Installed> out;
    for (const auto &i : installed())
        if (i.update)
            out.append(i);
    return out;
}

QList<Installed> Manager::installTrustedUpdates() {
    QList<Installed> out;
    for (const auto &i : updates()) {
        if (!i.trusted)
            continue;
        try {
            auto next = install(i.package.kind, i.package.pkg);
            if (next.trusted)
                out.append(next);
        } catch (const Error &) {
            // Left for the Extensions page, which shows the update.
        }
    }
    return out;
}

QList<Installed> Manager::restoreMissing() {
    QList<Installed> gone;
    for (const auto &i : installed())
        if (i.trusted && !QFile::exists(i.path))
            gone.append(i);
    if (gone.isEmpty())
        return {};
    // A list as old as the backup may name files since replaced.
    for (const auto &repo : repositories())
        try {
            refresh(repo.url);
        } catch (const Error &) {
            // Kept with the repository as its error.
        }
    QList<Installed> out;
    for (const auto &i : gone) {
        try {
            out.append(install(i.package.kind, i.package.pkg));
        } catch (const Error &) {
            // Offline, or no longer offered: tried again at the next check.
        }
    }
    return out;
}

void Manager::copySetup(QSqlDatabase &to) {
    // A key can be in a link's sign-in or its query.
    const auto open = [](const QString &link) {
        const QUrl url(link);
        return url.userInfo().isEmpty() && !url.hasQuery();
    };
    QSqlQuery query(to);
    const auto put = [&](const QString &sql, const QVariantList &values) {
        query.prepare(sql);
        for (const auto &value : values)
            query.addBindValue(value);
        if (!query.exec())
            throw Error(QStringLiteral("Could not copy the extensions."));
    };
    for (const auto &value : Database::query(QStringLiteral("SELECT url, kind, info, added_at FROM ext_repos"))) {
        const auto row = value.toMap();
        auto info = QJsonDocument::fromJson(row.value("info").toByteArray()).object();
        // Read whole again, not "unchanged since".
        info.remove(QStringLiteral("indexCache"));
        if (!open(row.value("url").toString()) || !open(info.value("listUrl").toString()))
            continue;
        put(QStringLiteral("INSERT INTO ext_repos(url, kind, info, added_at) VALUES(?, ?, ?, ?)"),
            {row.value("url"), row.value("kind"), QString::fromUtf8(compact(info)), row.value("added_at")});
    }
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT kind, pkg, package, repo_url, signers, path, installed_at FROM ext_installed"))) {
        const auto row = value.toMap();
        if (!open(row.value("repo_url").toString()))
            continue;
        auto package = QJsonDocument::fromJson(row.value("package").toByteArray()).object();
        for (const auto &key : package.keys())
            if (const auto text = package.value(key).toString(); text.contains(QLatin1String("://")) && !open(text))
                package.remove(key);
        put(QStringLiteral("INSERT INTO ext_installed(kind, pkg, package, repo_url, signers, path, installed_at) VALUES(?, ?, ?, ?, ?, ?, ?)"),
            {row.value("kind"), row.value("pkg"), QString::fromUtf8(compact(package)), row.value("repo_url"), row.value("signers"), row.value("path"),
             row.value("installed_at")});
    }
    for (const auto &value : Database::query(QStringLiteral("SELECT kind, pkg, version_code, signer FROM ext_trust"))) {
        const auto row = value.toMap();
        put(QStringLiteral("INSERT INTO ext_trust(kind, pkg, version_code, signer) VALUES(?, ?, ?, ?)"),
            {row.value("kind"), row.value("pkg"), row.value("version_code"), row.value("signer")});
    }
    for (const auto &value : Database::query(QStringLiteral("SELECT key, enabled FROM ext_sources"))) {
        const auto row = value.toMap();
        put(QStringLiteral("INSERT INTO ext_sources(key, enabled) VALUES(?, ?)"), {row.value("key"), row.value("enabled")});
    }
}

// ---------------------------------------------------------------- sources

std::optional<OfferedSource> Manager::offered(const QString &sourceKey) {
    const auto kind = kindFrom(sourceKey.section(QLatin1Char(':'), 0, 0));
    const auto wanted = sourceKey.section(QLatin1Char(':'), 1);
    if (!kind || wanted.isEmpty())
        return std::nullopt;
    return reading([&](const State &s) -> std::optional<OfferedSource> {
        std::optional<OfferedSource> best;
        for (const auto &r : s.repos) {
            if (r.repo.kind != *kind)
                continue;
            for (const auto &p : r.packages)
                for (const auto &source : p.sources)
                    if (source.id == wanted && (!best || p.versionCode > best->package.versionCode))
                        best = OfferedSource{p, source};
        }
        return best;
    });
}

QList<SourceEntry> Manager::sources(std::optional<Kind> kind) {
    return reading([&](const State &s) {
        // Registry rebuilds need only installed metadata. Avoid walking
        // every repository for update candidates on the UI thread.
        QList<Installed> all;
        const bool restricted = profiles::maturity() != profiles::All;
        for (const auto &installed : s.installed) {
            if (restricted && installed.package.warning == ContentWarning::Nsfw)
                continue;
            if (kind && installed.package.kind != *kind)
                continue;
            all.append(installed);
            all.last().trusted = isTrusted(s, installed);
        }
        std::sort(all.begin(), all.end(), [](const Installed &a, const Installed &b) {
            return a.package.name.compare(b.package.name, Qt::CaseInsensitive) < 0;
        });
        QList<SourceEntry> out;
        for (const auto &i : all)
            for (const auto &source : i.package.sources) {
                SourceEntry e;
                e.kind = i.package.kind;
                e.id = source.id;
                e.key = sourceKey(e.kind, source.id);
                e.name = source.name;
                e.lang = source.lang;
                e.baseUrl = source.baseUrl;
                e.pkg = i.package.pkg;
                e.path = i.path;
                e.signer = i.signers.isEmpty() ? QString() : i.signers.last();
                e.enabled = s.enabled.value(e.key, true);
                e.nsfw = i.package.warning == ContentWarning::Nsfw;
                e.mediaTypes = i.package.mediaTypes;
                if (!i.trusted)
                    e.blocked = QStringLiteral("%1 is not trusted yet.").arg(i.package.name);
                else
                    e.blocked = libProblem(i.package);
                out.append(e);
            }
        return out;
    }, false);
}

void Manager::setSourceEnabled(const QString &key, bool enabled) {
    Database::exec(QStringLiteral("INSERT INTO ext_sources(key, enabled) VALUES(?, ?) "
                                  "ON CONFLICT(key) DO UPDATE SET enabled = excluded.enabled"),
                   {key, enabled});
    writing([&](State &s) {
        s.enabled.insert(key, enabled);
        return 0;
    });
    changed();
}

void Manager::forgetSourceError(const QString &key) {
    health::forget(key);
    Database::exec(QStringLiteral("UPDATE ext_sources SET error = NULL WHERE key = ?"), {key});
    writing([&](State &s) {
        s.errors.remove(key);
        return 0;
    });
}

void Manager::recordSourceResult(const QString &key, const QString &error, const QString &method, qint64 ms) {
    if (!error.isEmpty() && health::offline())
        return;
    health::record(key, error, method, ms);
    // Its filters or settings say nothing about its site.
    if (error.isEmpty() && health::stepOf(method).isEmpty())
        return;
    // Written only when the health changes, not on every request.
    const bool same = reading([&](const State &s) { return s.errors.value(key) == error; });
    if (same)
        return;
    if (error.isEmpty())
        Database::exec(QStringLiteral("UPDATE ext_sources SET error = NULL, ok_at = ? WHERE key = ?"), {Database::now(), key});
    else
        Database::exec(QStringLiteral("INSERT INTO ext_sources(key, error, error_at) VALUES(?, ?, ?) "
                                      "ON CONFLICT(key) DO UPDATE SET error = excluded.error, error_at = excluded.error_at"),
                       {key, error, Database::now()});
    writing([&](State &s) {
        if (error.isEmpty())
            s.errors.remove(key);
        else
            s.errors.insert(key, error);
        return 0;
    });
}

QString Manager::sourceError(const QString &key) {
    const auto error = reading([&](const State &s) { return s.errors.value(key); });
    // Not the source's own fault, and said once at the top of the page.
    return error == QObject::tr("Extensions need the Extensions runtime. Install it in Settings → Extensions.") ? QString() : extensionErrorText(error);
}

QString Manager::preference(const QString &sourceKey, const QString &key) {
    return Database::scalar(QStringLiteral("SELECT value FROM ext_prefs WHERE source_key = ? AND key = ?"), {sourceKey, key}).toString();
}

void Manager::setPreference(const QString &sourceKey, const QString &key, const QString &value) {
    Database::exec(QStringLiteral("INSERT INTO ext_prefs(source_key, key, value) VALUES(?, ?, ?) "
                                  "ON CONFLICT(source_key, key) DO UPDATE SET value = excluded.value"),
                   {sourceKey, key, value});
}

} // namespace sc::ext
