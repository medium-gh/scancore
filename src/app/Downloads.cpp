#include "Downloads.h"

#include "Anime.h"
#include "Library.h"
#include "Novels.h"
#include "OnDevice.h"
#include "App.h"
#include "Platform.h"
#include "core/Database.h"
#include "core/Epub.h"
#include "core/ImageCache.h"
#include "core/Parallel.h"
#include "core/Http.h"
#include "core/Text.h"
#include "core/Swarm.h"
#include "core/VideoSave.h"
#include "extensions/Host.h"
#include "sources/addons/Addon.h"
#include "sources/comics/Registry.h"
#include "sources/local/Local.h"
#include "sources/local/ComicExport.h"
#include "core/Profiles.h"
#ifdef Q_OS_ANDROID
#include <QObject>
#include <QtCore/private/qandroidextras_p.h>
#endif
#include "sources/local/MihonLayout.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QBuffer>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QMimeDatabase>
#include <QMutex>
#include <QLocale>
#include <QScopeGuard>
#include <QNetworkInformation>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTemporaryDir>
#include <QThread>

#include <algorithm>
#include <cmath>
#include <functional>
#include <optional>

namespace sc {

namespace {

constexpr int kMostAtOnce = 5;
// A chapter's pages fetched at once (a reader open on the same site still
// has connections left there).
constexpr int kPages = 4;
QThreadPool &pagePool() {
    static QThreadPool *pool = makePool(kMostAtOnce * kPages);
    return *pool;
}

// Waits, waking often enough to notice a cancel. False when cancelled.
bool pause(int ms) {
    QElapsedTimer timer;
    timer.start();
    while (timer.elapsed() < ms) {
        if (CancelScope::cancelled())
            return false;
        QThread::msleep(std::min<qint64>(50, ms - timer.elapsed()));
    }
    return !CancelScope::cancelled();
}

// Novel sites answer a quick run of chapters with 429s and empty pages, so
// chapters go one at a time with a random gap, and a refusal is retried
// after a growing wait.
QVariantMap fetchNovelChapterPaced(const QString &url) {
    if (Novels::hasCachedChapter(url))
        return Novels::fetchChapter(url);
    auto *random = QRandomGenerator::global();
    if (!pause(random->bounded(300, 2501)))
        throw Error(QStringLiteral("Cancelled"), 499);
    for (int attempt = 0;; ++attempt) {
        try {
            return Novels::fetchChapter(url);
        } catch (const Error &e) {
            const bool refused = e.status() == 429 || (e.status() >= 500 && e.status() != 501);
            if (!refused || attempt == 3)
                throw;
            if (!pause((3000 << attempt) + random->bounded(0, 1500)))
                throw Error(QStringLiteral("Cancelled"), 499);
        }
    }
}

QString hashed(const QString &value) {
    return QString::fromLatin1(QCryptographicHash::hash(value.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

QString root() {
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/downloads");
}

// A LIKE pattern for paths in the app's own downloads folder.
QString ownPattern() {
    auto prefix = root() + QLatin1Char('/');
    prefix.replace(QLatin1Char('\\'), QLatin1String("\\\\")).replace(QLatin1Char('%'), QLatin1String("\\%")).replace(QLatin1Char('_'), QLatin1String("\\_"));
    return prefix + QLatin1Char('%');
}

QString extensionFor(const QByteArray &contentType, const QString &url) {
    if (contentType.contains("webp"))
        return QStringLiteral("webp");
    if (contentType.contains("png"))
        return QStringLiteral("png");
    if (contentType.contains("gif"))
        return QStringLiteral("gif");
    if (contentType.contains("avif"))
        return QStringLiteral("avif");
    if (contentType.contains("jpeg") || contentType.contains("jpg"))
        return QStringLiteral("jpg");
    const auto suffix = QFileInfo(QUrl(url).path()).suffix().toLower();
    return suffix.isEmpty() ? QStringLiteral("jpg") : suffix;
}

// Why a page's download is not a picture (empty, or a web page or data a
// site sent in its place with a 200), else empty. Only clear cases: some
// sources send scrambled pictures the reader puts back together.
QString notAPicture(const QByteArray &body, const QByteArray &contentType) {
    if (body.isEmpty())
        return QStringLiteral("was empty");
    const auto type = contentType.toLower();
    const auto start = body.left(256).trimmed();
    if (type.startsWith("text/html") || start.startsWith("<!") || start.toLower().startsWith("<html"))
        return QStringLiteral("was a web page, not a picture");
    if (type.contains("json") || ((start.startsWith('{') || start.startsWith('<')) && !type.contains("svg")))
        return QStringLiteral("was not a picture");
    return {};
}

// Low-resolution pages enlarged twice on the computer (waifu2x), when the
// series asks (its reader's readerUpscale, else the reader's own setting)
// and the upscaler is installed. A page that fails keeps its own picture.
bool wantsUpscale(const QString &seriesId) {
    auto wanted = Library::instance()->seriesSettings(seriesId).value(QStringLiteral("reader")).toMap().value(QStringLiteral("readerUpscale"));
    if (!wanted.isValid())
        wanted = App::instance()->settings().value(QStringLiteral("readerUpscale"));
    return wanted.toBool() && OnDevice::instance()->upscalerInstalled();
}

// `progress(i)` after each page.
void upscalePages(const QString &folder, QJsonArray &index, const std::function<void(int)> &progress) {
    for (int i = 0; i < index.size(); ++i) {
        progress(i);
        if (CancelScope::cancelled())
            return;
        auto entry = index[i].toObject();
        const auto path = folder + QLatin1Char('/') + entry.value(QStringLiteral("file")).toString();
        QImage page(path);
        // Pages this wide already look sharp on any screen.
        if (page.isNull() || page.width() >= 1200)
            continue;
        try {
            const auto big = OnDevice::instance()->upscale(page);
            const auto name = QFileInfo(path).completeBaseName() + QStringLiteral(".jpg");
            if (!big.save(folder + QLatin1Char('/') + name + QStringLiteral(".part"), "JPEG", 92))
                continue;
            if (name != QFileInfo(path).fileName())
                QFile::remove(path);
            QFile::remove(folder + QLatin1Char('/') + name);
            QFile::rename(folder + QLatin1Char('/') + name + QStringLiteral(".part"), folder + QLatin1Char('/') + name);
            entry.insert(QStringLiteral("file"), name);
            entry.insert(QStringLiteral("width"), big.width());
            entry.insert(QStringLiteral("height"), big.height());
            entry.insert(QStringLiteral("upscaled"), true);
            index[i] = entry;
        } catch (const Error &e) {
            qWarning("Upscaling %s: %s", qPrintable(path), e.what());
            return;
        }
    }
}

// Reservations cover only bytes still to be written, including the temporary
// second copy made when remuxing. Jobs on different volumes stay independent.
struct SpaceClaim { QString volume; qint64 remaining; qint64 estimate; };
QMutex spaceLock;
QHash<int, SpaceClaim> spaceClaims;

void reserveSpace(int id, const QString &folder, qint64 have, qint64 estimate, bool merge) {
    const QStorageInfo disk(folder);
    QMutexLocker locker(&spaceLock);
    const auto required = video::requiredBytes(have, estimate, merge);
    auto available = disk.bytesAvailable();
    if (disk.isValid() && disk.isReady() && available >= 0) {
        for (auto it = spaceClaims.cbegin(); it != spaceClaims.cend(); ++it)
            if (it.key() != id && it->volume == disk.rootPath()) available -= it->remaining;
        if (available < required)
            throw Error(QObject::tr("Not enough space on %1. Need %2 free.").arg(disk.rootPath(), sizeText(required)), 507);
    }
    spaceClaims.insert(id, {disk.rootPath(), required, estimate});
}

QString illustrationPath(const QString &folder, const QString &url) {
    return folder + QStringLiteral("/image-") + QString::fromLatin1(QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha256).toHex());
}

void saveIllustrations(const QString &folder, const QVariantMap &chapter) {
    for (const auto &value : chapter.value("blocks").toList()) {
        const auto block = value.toMap();
        const auto url = block.value("image").toString();
        if (url.isEmpty()) continue;
        const auto path = illustrationPath(folder, url);
        if (QFile::exists(path)) continue;
        QByteArray bytes;
        try {
            bytes = ImageCache::fetch(url, block.value("referer").toString());
        } catch (const Error &e) {
            if (e.status() == 499) throw;
            continue; // Keep the chapter text and alternative text.
        }
        if (bytes.isEmpty()) continue;
        if (!bytes.startsWith("\xff\xd8") && !bytes.startsWith("\x89PNG")) {
            const auto image = QImage::fromData(bytes);
            bytes.clear();
            QBuffer buffer(&bytes);
            if (image.isNull() || !buffer.open(QIODevice::WriteOnly) || !image.save(&buffer, "PNG")) continue;
        }
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            throw Error(QStringLiteral("Could not save a chapter illustration. Check free space."));
    }
}

// What a finished download has in its folder: one of these.
constexpr const char *kIndexes[] = {"/index.json", "/chapter.json", "/video.json"};

void writeJson(const QString &path, const QJsonDocument &doc) {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly))
        throw Error(QObject::tr("Could not write to the downloads folder."));
    const auto bytes = doc.toJson(QJsonDocument::Compact);
    if (file.write(bytes) != bytes.size() || !file.commit())
        throw Error(QObject::tr("Could not write to the downloads folder."));
}

} // namespace

// Where a file in the reader's own folder is now: one that is no longer at
// `path` was moved with its folder, when the folder chosen in Settings has it
// under the same names.
static QString movedTo(const QString &path, const QString &folder) {
    if (path.isEmpty() || folder.isEmpty() || path.startsWith(QLatin1String("content:")) || folder.startsWith(QLatin1String("content:"))
        || QFileInfo::exists(path))
        return path;
    const auto parts = QDir::fromNativeSeparators(path).split(QLatin1Char('/'), Qt::SkipEmptyParts);
    for (auto n = std::min<qsizetype>(4, parts.size() - 1); n >= 1; --n)
        if (const auto there = QDir(folder).filePath(parts.last(n).join(QLatin1Char('/'))); QFileInfo::exists(there))
            return there;
    return path;
}

static QJsonObject comicRecord(const QString &folder) {
    QFile index(folder + QStringLiteral("/index.json"));
    if (!index.open(QIODevice::ReadOnly)) return {};
    auto record = QJsonDocument::fromJson(index.readAll()).object().value("export").toObject();
    if (record.isEmpty())
        return record;
    const auto now = Database::pref(QStringLiteral("setting.comicDownloadFolder")).toString();
    for (const auto *key : {"cbz", "directory"})
        if (const auto path = record.value(QLatin1String(key)).toString(); !path.isEmpty())
            record.insert(QLatin1String(key), movedTo(path, now));
    if (auto images = record.value("images").toArray(); !images.isEmpty() && !QFileInfo::exists(images[0].toString())) {
        for (auto image : images)
            image = movedTo(image.toString(), now);
        record.insert("images", images);
    }
    return record;
}

#ifdef Q_OS_ANDROID
static QJniObject downloadPicker() {
    return QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "downloadPicker",
        "(Landroid/content/Context;)Landroid/content/Intent;", QNativeInterface::QAndroidApplication::context().object());
}
#endif

bool Downloads::hasFfmpeg() const { return !video::ffmpeg().isEmpty(); }

static bool removeEpisode(const QString &folder) {
    QFile file(folder + QStringLiteral("/video.json"));
    if (!file.exists()) return true;
    if (!file.open(QIODevice::ReadOnly)) return false;
    const auto record = QJsonDocument::fromJson(file.readAll()).object();
    const auto path = movedTo(record.value("exported").toString(), Database::pref(QStringLiteral("setting.animeDownloadFolder")).toString());
    if (path.isEmpty()) return true;
    const QFileInfo info(path);
    if (!info.absoluteDir().exists()) return false;
    if (!info.exists()) return true;
    // Leave any replacement file at the same path alone.
    if (!info.isAbsolute() || info.isSymLink() || info.suffix() != "mkv"
        || info.size() != record.value("bytes").toInteger()
        || info.lastModified().toMSecsSinceEpoch() != record.value("modified").toInteger())
        return true;
    return QFile::remove(path);
}

bool Downloads::hasFolderPicker() const {
#ifdef Q_OS_ANDROID
    return downloadPicker().isValid();
#else
    return true;
#endif
}

void Downloads::pickFolder() {
#ifdef Q_OS_ANDROID
    const auto intent = downloadPicker();
    if (!intent.isValid()) return;
    QtAndroidPrivate::startActivity(intent, 6401, [this](int, int result, const QJniObject &data) {
        if (result != -1 || !data.isValid()) return;
        const auto tree = QJniObject::callStaticObjectMethod("com/mediumdev/scancore/Folders", "keepDownloadFolder",
            "(Landroid/content/Context;Landroid/content/Intent;)Ljava/lang/String;",
            QNativeInterface::QAndroidApplication::context().object(), data.object());
        const auto path = tree.isValid() ? tree.toString() : QString();
        QMetaObject::invokeMethod(this, [this, path] {
            if (!path.isEmpty()) App::instance()->setSetting("comicDownloadFolder", path);
            else emit storageNotice(tr("Folder access denied."));
        }, Qt::QueuedConnection);
    });
#endif
}

static bool suitableNetwork(bool restricted);

Downloads::Downloads(QObject *parent) : QObject(parent) {
    m_throttle.setSingleShot(true);
    m_throttle.setInterval(250);
    connect(&m_throttle, &QTimer::timeout, this, [this] {
        ++m_revision;
        emit changed();
    });
#ifdef Q_OS_ANDROID
    connect(this, &Downloads::changed, this, &Downloads::tell);
    connect(this, &Downloads::policyChanged, this, &Downloads::tell);
    platform::setDownloadsPaused([this] { setPaused(true); });
    if (!App::windowless()) {
        const auto inCheck = QStringLiteral("downloads.inCheck");
        if (platform::takeOverDownloads(Database::pref(inCheck).toBool()))
            Database::setPref("queue.paused", true);
        if (Database::pref(inCheck).toBool())
            Database::setPref(inCheck, QVariant());
    }
#endif
    // Device-local policy, independent of library checks.
    m_paused = Database::pref("queue.paused").toBool();
    m_unmetered = Database::pref("queue.unmetered").toBool();
    m_charging = Database::pref("queue.charging").toBool();
    m_power.setInterval(20000);
    connect(&m_power, &QTimer::timeout, this, [this] {
        if (m_forCharger != !platform::charging())
            updatePolicy();
    });
    takeSettings();
    if (auto *net = QNetworkInformation::instance()) {
        connect(net, &QNetworkInformation::isMeteredChanged, this, &Downloads::updatePolicy);
        connect(net, &QNetworkInformation::transportMediumChanged, this, &Downloads::updatePolicy);
        connect(net, &QNetworkInformation::reachabilityChanged, this, &Downloads::updatePolicy);
    }
    // Recover before new jobs can enter the pump.
    Database::exec(QStringLiteral("UPDATE downloads SET status = 'queued' WHERE status = 'running'"));
    m_forCharger = m_charging && !platform::charging();
    m_waiting = m_forCharger || !suitableNetwork(m_unmetered);
    if (m_charging)
        m_power.start();
    QTimer::singleShot(1500, this, &Downloads::updatePolicy);
    // What Mihon downloaded since the last start (it may still be in use).
    // (Those of the app's own folder first: one that moved with it would be
    // taken for a file of the reader's that is gone.)
    QTimer::singleShot(20000, this, [this] {
        runInBackground([this] {
            const int gone = findFiles();
            QMetaObject::invokeMethod(this, [this, gone] {
                if (gone > 0)
                    notify();
                if (!local::folders().isEmpty() || linkedCount() > 0)
                    relinkMihon();
                tend();
            });
        });
    });
}

Downloads *Downloads::instance() {
    static auto *downloads = [] {
        auto *created = new Downloads;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return downloads;
}

void Downloads::notify() {
    if (!m_throttle.isActive())
        m_throttle.start();
}

void Downloads::tell() {
    const auto left = m_paused || m_waiting ? 0 : pending();
    if (left == 0) {
        platform::downloadState(0, {}, {}, -1);
        return;
    }
    // The one furthest along.
    const auto row = Database::one(QStringLiteral("SELECT d.unit_title, d.done, d.total, s.title FROM downloads d LEFT JOIN series s ON s.id = d.series_id "
                                                  "WHERE d.status = 'running' ORDER BY d.total > 0 DESC, d.done * 1.0 / MAX(d.total, 1) DESC LIMIT 1"));
    const int total = row.value(QStringLiteral("total")).toInt();
    const auto unit = row.value(QStringLiteral("unit_title")).toString();
    const auto more = left > 1 ? tr("%1 left").arg(left) : QString();
    platform::downloadState(left, row.value(QStringLiteral("title")).toString(),
                            unit.isEmpty() || more.isEmpty() ? unit + more : unit + QStringLiteral(" · ") + more,
                            total > 0 ? std::min(1000, row.value(QStringLiteral("done")).toInt() * 1000 / total) : -1);
}

int Downloads::pending() const {
    return Database::scalar(QStringLiteral("SELECT COUNT(*) FROM downloads WHERE status IN ('queued', 'running')")).toInt();
}

QString Downloads::unitFolder(const QString &seriesId, const QString &unitKey) {
    const auto relative = hashed(seriesId) + '/' + hashed(unitKey);
    const auto legacy = root() + '/' + relative;
    const auto profile = profiles::active();
    if (profile == "default") return legacy;
    // Keep downloads already recorded in the shared folder. New downloads
    // need independent indexes even when two profiles pick the same book.
    if (QDir(legacy).exists() && Database::scalar(
            "SELECT path FROM downloads WHERE series_id=? AND unit_key=?", {seriesId, unitKey}).toString() == legacy)
        return legacy;
    return root() + "/profiles/" + hashed(profile) + '/' + relative;
}

void Downloads::enqueue(const QVariantMap &series, const QVariantList &units) {
    if (!queue(series, units))
        return;
    notify();
    pump();
}

bool Downloads::queue(const QVariantMap &series, const QVariantList &units) {
    const auto seriesId = series.value(QStringLiteral("id")).toString();
    if (seriesId.isEmpty())
        return false;
    // Called from QML: a storage failure is reported, not thrown through
    // the interface (which ends the app).
    try {
        // Kept, so the downloads list can name it before anything is read.
        if (!series.value(QStringLiteral("title")).toString().isEmpty())
            Library::upsertSeries(series);
        Database::transaction([&] {
            for (const auto &value : units) {
                const auto u = value.toMap();
                Database::query(QStringLiteral(R"(
                    INSERT INTO downloads(series_id, unit_key, unit_title, unit_url, status, created_at, extra)
                    VALUES(?, ?, ?, ?, 'queued', ?, ?)
                    ON CONFLICT(series_id, unit_key) DO UPDATE SET
                        status = CASE WHEN downloads.status IN ('done','running') THEN downloads.status ELSE 'queued' END, error = NULL,
                        extra = COALESCE(excluded.extra, NULLIF(downloads.extra, 'ahead'))
                )"),
                                {seriesId, u.value(QStringLiteral("key")).toString(), u.value(QStringLiteral("title")).toString(),
                                 u.value(QStringLiteral("url")).toString(), Database::now(),
                                 // Anime: where the episode's video comes from.
                                 u.value("ahead").toBool() ? QVariant(QStringLiteral("ahead")) : u.contains(QStringLiteral("download"))
                                     ? QVariant(QString::fromUtf8(QJsonDocument::fromVariant(u.value(QStringLiteral("download"))).toJson(QJsonDocument::Compact)))
                                     : QVariant()});
            }
        });
    } catch (const Error &e) {
        qWarning() << "Downloads: not queued:" << e.message();
        return false;
    }
    return true;
}

static bool suitableNetwork(bool restricted) {
    using Net = QNetworkInformation;
    const auto *net = Net::instance();
    if (!net) return !restricted;
    if (net->reachability() == Net::Reachability::Disconnected) return false;
    if (!restricted) return true;
    const auto medium = net->transportMedium();
    return !net->isMetered() && (medium == Net::TransportMedium::WiFi || medium == Net::TransportMedium::Ethernet);
}

bool Downloads::canPreload() const { return suitableNetwork(true); }

namespace {

const QString kKeepPref = QStringLiteral("queue.keep.");
// In a download's `extra`: SCANCORE's own choice, not the reader's.
const QString kKept = QStringLiteral("\"kept\":true");
// A new episode, as its list has them downloaded (Library::checkUpdates).
const QString kAuto = QStringLiteral("\"auto\":true");

// Downloaded ahead of being asked for: never on mobile data.
bool byItself(const QVariantMap &row) {
    const auto extra = row.value(QStringLiteral("extra")).toString();
    return extra == QLatin1String("ahead") || extra.contains(kKept) || extra.contains(kAuto);
}

qint64 episodeSize(const QString &folder) {
    qint64 bytes = 0;
    QDirIterator it(folder, QDir::Files);
    while (it.hasNext()) {
        it.next();
        bytes += it.fileInfo().size();
    }
    // Moved to the reader's own folder.
    QFile index(folder + QStringLiteral("/video.json"));
    if (index.open(QIODevice::ReadOnly))
        bytes += QJsonDocument::fromJson(index.readAll()).object().value(QLatin1String("bytes")).toInteger();
    return bytes;
}

} // namespace

int Downloads::keeping(const QString &seriesId) const {
    return seriesId.isEmpty() ? 0 : Database::pref(kKeepPref + seriesId).toMap().value(QStringLiteral("count")).toInt();
}

void Downloads::keep(const QVariantMap &series, int count, const QVariantMap &from, const QVariantList &episodes) {
    const auto id = series.value(QStringLiteral("id")).toString();
    if (id.isEmpty())
        return;
    const auto before = Database::pref(kKeepPref + id).toMap();
    if (count <= 0) {
        Database::setPref(kKeepPref + id, QVariant());
        // Those not begun go; what is here stays, as the reader's own.
        Database::exec(QStringLiteral("DELETE FROM downloads WHERE series_id = ? AND status = 'queued' AND instr(COALESCE(extra, ''), ?) > 0"), {id, kKept});
        Database::exec(QStringLiteral("UPDATE downloads SET extra = replace(extra, ?, '\"kept\":false') WHERE series_id = ? AND instr(COALESCE(extra, ''), ?) > 0"),
                       {kKept, id, kKept});
        notify();
        return;
    }
    QVariantMap now{{"count", count}, {"from", from}};
    // Fillers are not among them when they are skipped, or left out of the
    // show's list.
    if (Database::pref(QStringLiteral("setting.skipFiller")).toBool() || Library::instance()->seriesSettings(id).value(QStringLiteral("noFiller")).toBool()) {
        QStringList fillers;
        for (const auto &value : episodes)
            if (const auto episode = value.toMap(); episode.value(QStringLiteral("filler")).toBool())
                fillers.append(episode.value(QStringLiteral("key")).toString());
        if (!fillers.isEmpty())
            now.insert(QStringLiteral("fillers"), fillers);
    }
    // Deleted by hand: not fetched again, unless how many changed.
    if (before.value(QStringLiteral("count")).toInt() == count && before.contains(QStringLiteral("skip")))
        now.insert(QStringLiteral("skip"), before.value(QStringLiteral("skip")));
    try {
        Library::upsertSeries(series);
        if (!episodes.isEmpty())
            Library::storeUnits(id, episodes);
        Database::setPref(kKeepPref + id, now);
    } catch (const Error &e) {
        qWarning().noquote() << "Downloads: episodes not kept:" << e.message();
        return;
    }
    tend(id);
}

void Downloads::tend(const QString &seriesId, const QString &open) {
    if (seriesId.isEmpty() ? Database::prefs(kKeepPref).isEmpty() : keeping(seriesId) == 0)
        return;
    runInBackground([this, seriesId, open] {
        QList<int> gone;
        try {
            gone = tendNow(seriesId, open);
        } catch (const Error &e) {
            qWarning().noquote() << "Downloads: episodes not kept:" << e.message();
        }
        QMetaObject::invokeMethod(this, [this, gone] {
            for (const int id : gone)
                remove(id);
            notify();
            pump();
        });
    });
}

QList<int> Downloads::tendNow(const QString &seriesId, const QString &open) {
    // One at a time: two would count the same room twice.
    static QMutex mutex;
    QMutexLocker locker(&mutex);
    auto shows = Database::prefs(kKeepPref);
    if (!seriesId.isEmpty())
        shows = QVariantMap{{seriesId, shows.value(seriesId)}};
    QList<int> gone;
    qint64 used = 0;
    int here = 0, coming = 0;
    for (const auto &value : Database::query(
             QStringLiteral("SELECT d.id, d.series_id, d.unit_key, d.status, d.path, COALESCE(p.completed, 0) AS seen FROM downloads d "
                            "LEFT JOIN progress p ON p.series_id = d.series_id AND p.unit_key = d.unit_key WHERE instr(COALESCE(d.extra, ''), ?) > 0"),
             {kKept})) {
        const auto row = value.toMap();
        const auto show = row.value(QStringLiteral("series_id")).toString();
        if (row.value(QStringLiteral("seen")).toBool() && shows.contains(show) && row.value(QStringLiteral("unit_key")).toString() != open) {
            gone.append(row.value(QStringLiteral("id")).toInt());
            continue;
        }
        if (row.value(QStringLiteral("status")).toString() == QLatin1String("done")) {
            used += episodeSize(row.value(QStringLiteral("path")).toString());
            ++here;
        } else {
            ++coming;
        }
    }
    const qint64 each = here > 0 && used > 0 ? used / here : qint64(400) << 20;
    const qint64 limit = qint64(std::max(1, Database::pref(QStringLiteral("setting.keptEpisodesGB"), 5).toInt())) << 30;
    qint64 room = limit - used - coming * each;
    for (auto it = shows.cbegin(); it != shows.cend(); ++it) {
        const auto keep = it.value().toMap();
        const auto series = Library::instance()->seriesRow(it.key());
        const auto from = keep.value(QStringLiteral("from")).toMap();
        if (series.isEmpty() || from.value(QStringLiteral("source")).toString().isEmpty())
            continue;
        const auto units = Library::cachedUnits(it.key());
        QSet<QString> seen, have;
        for (const auto &row : Database::query(QStringLiteral("SELECT unit_key FROM progress WHERE series_id = ? AND completed = 1"), {it.key()}))
            seen.insert(row.toMap().value(QStringLiteral("unit_key")).toString());
        for (const auto &row : Database::query(QStringLiteral("SELECT unit_key FROM downloads WHERE series_id = ?"), {it.key()}))
            have.insert(row.toMap().value(QStringLiteral("unit_key")).toString());
        const auto skip = keep.value(QStringLiteral("skip")).toStringList(), fillers = keep.value(QStringLiteral("fillers")).toStringList();
        // From the one being watched, or after the last one finished.
        const auto last = Library::instance()->lastProgress(it.key());
        qsizetype at = 0;
        for (qsizetype i = 0; i < units.size(); ++i)
            if (units.at(i).toMap().value(QStringLiteral("key")).toString() == last.value(QStringLiteral("unitKey")).toString())
                at = i;
        QVariantList wanted;
        for (int n = 0; at < units.size() && n < keep.value(QStringLiteral("count")).toInt(); ++at) {
            auto unit = units.at(at).toMap();
            const auto key = unit.value(QStringLiteral("key")).toString();
            if (seen.contains(key) || fillers.contains(key) || unit.value(QStringLiteral("removed")).toBool())
                continue;
            ++n;
            if (have.contains(key) || skip.contains(key))
                continue;
            if (room < each)
                break;
            room -= each;
            auto download = from;
            download.insert(QStringLiteral("kept"), true);
            if (from.contains(QStringLiteral("animeUrl")))
                download.insert(QStringLiteral("number"), unit.value(QStringLiteral("number")).toDouble());
            else
                download.insert(QStringLiteral("episodeUrl"), unit.value(QStringLiteral("url")));
            unit.insert(QStringLiteral("download"), download);
            wanted.append(unit);
        }
        if (!wanted.isEmpty())
            queue(series, wanted);
    }
    return gone;
}

void Downloads::setPaused(bool value) {
    Database::setPref("queue.paused", value);
    m_paused = value;
    updatePolicy();
}

void Downloads::setUnmetered(bool value) {
    Database::setPref("queue.unmetered", value);
    m_unmetered = value;
    updatePolicy();
}

void Downloads::setCharging(bool value) {
    Database::setPref("queue.charging", value);
    m_charging = value;
    value ? m_power.start() : m_power.stop();
    updatePolicy();
}

void Downloads::takeSettings() {
    m_atOnce = std::clamp(Database::pref(QStringLiteral("setting.downloadsAtOnce"), 3).toInt(), 1, kMostAtOnce);
    swarm::setLimit(qint64(Database::pref(QStringLiteral("setting.downloadSpeed")).toDouble() * 1024 * 1024));
}

int Downloads::aheadLimit(const QString &id) const {
    // (Before 4.5.0 it was the next two, up to a number in all.)
    const auto chosen = Database::pref("queue.ahead." + id);
    return chosen.isValid() ? chosen.toInt() : Database::pref("queue.limit." + id).toInt() > 0 ? 2 : 0;
}

void Downloads::setAheadLimit(const QString &id, int limit) {
    if (id.isEmpty()) return;
    Database::setPref("queue.ahead." + id, std::clamp(limit, 0, 20));
    notify();
}

bool Downloads::allowAhead(const QString &id) const {
    const auto limit = aheadLimit(id);
    return limit > 0 && !paused() && suitableNetwork(true);
}

void Downloads::updatePolicy() {
    m_forCharger = m_charging && !platform::charging();
    m_waiting = m_forCharger || !suitableNetwork(m_unmetered);
    if (m_paused || m_waiting) {
        for (const auto &flag : std::as_const(m_flags)) *flag = true;
    } else if (!suitableNetwork(true)) {
        for (int id : std::as_const(m_ahead)) *m_flags.value(id) = true;
        pump();
    } else {
        pump();
    }
    emit policyChanged();
}

void Downloads::pump() {
    if (m_paused || m_waiting || !suitableNetwork(m_unmetered)) return;
    // One of each source at a time, two when many may run.
    const int ofOne = m_atOnce > 3 ? 2 : 1;
    while (m_running.size() < m_atOnce) {
        QVariantList exclude;
        QStringList marks;
        for (int id : std::as_const(m_running)) {
            exclude.append(id);
            marks.append(QStringLiteral("?"));
        }
        // One novel chapter at a time: the other slot is left to comics and anime.
        const bool novelRunning = Database::scalar(QStringLiteral("SELECT COUNT(*) FROM downloads "
                                                                  "WHERE status = 'running' AND series_id LIKE 'novel:%'"))
                                      .toInt() > 0;
        const auto sql = QStringLiteral("SELECT d.*, s.title AS series_title FROM downloads d "
                                        "LEFT JOIN series s ON s.id = d.series_id WHERE d.status = 'queued'%1%2%3 "
                                        "AND (SELECT COUNT(*) FROM downloads r JOIN series rs ON rs.id = r.series_id "
                                        "WHERE r.status = 'running' AND rs.source = s.source AND rs.media = s.media) < %4 "
                                        "ORDER BY d.priority DESC, d.created_at, d.id LIMIT 1")
                             .arg(marks.isEmpty() ? QString() : QStringLiteral(" AND d.id NOT IN (%1)").arg(marks.join(',')),
                                  novelRunning ? QStringLiteral(" AND d.series_id NOT LIKE 'novel:%'") : QString(),
                                  suitableNetwork(true) ? QString()
                                      : QStringLiteral(" AND COALESCE(d.extra,'') <> 'ahead' AND instr(COALESCE(d.extra,''), '\"kept\":true') = 0 "
                                                       "AND instr(COALESCE(d.extra,''), '\"auto\":true') = 0"))
                             .arg(ofOne);
        const auto row = Database::one(sql, exclude);
        if (row.isEmpty())
            return;
        const int id = row.value(QStringLiteral("id")).toInt();
        if (byItself(row)) m_ahead.insert(id);
        m_running.insert(id);
        const auto flag = std::make_shared<std::atomic_bool>(false);
        m_flags.insert(id, flag);
        Database::exec(QStringLiteral("UPDATE downloads SET status = 'running' WHERE id = ?"), {id});
        notify();
        runInBackground([this, row, flag] { runJob(row, flag); });
    }
}

namespace {

// Named the same whatever it is: Qt goes by what is in it.
QString stillPath(const QString &folder) { return folder + QStringLiteral("/still.jpg"); }

// The picture of a downloaded episode, beside it: the one it was shown with,
// else the one known of its AniList entry.
bool saveStill(const QString &seriesId, const QJsonObject &from, const QString &unitTitle, const QString &folder) {
    if (QFileInfo(stillPath(folder)).size() > 0)
        return false;
    auto address = from.value("image").toString();
    if (address.isEmpty()) {
        int anilist = seriesId.startsWith(QLatin1String("anime:anilist:")) ? seriesId.section(QLatin1Char(':'), 2).toInt() : 0;
        if (anilist <= 0)
            anilist = Database::pref(QStringLiteral("tracker.links")).toMap().value(seriesId).toMap().value(QStringLiteral("anilist")).toMap()
                          .value(QStringLiteral("id")).toInt();
        if (anilist <= 0)
            anilist = QJsonDocument::fromJson(Database::scalar(QStringLiteral("SELECT extra FROM series WHERE id = ?"), {seriesId}).toString().toUtf8())
                          .object().value("anilist").toInt();
        auto number = from.value("number").toDouble(-1);
        static const QRegularExpression first(QStringLiteral("\\d+(?:\\.\\d+)?"));
        if (number < 0)
            number = first.match(unitTitle).captured().toDouble();
        if (number == std::floor(number))
            address = Anime::stillOf(anilist, int(number));
    }
    if (!address.startsWith(QLatin1String("http")))
        return false;
    const auto body = ImageCache::fetch(address, {});
    if (!notAPicture(body, {}).isEmpty())
        return false;
    QSaveFile file(stillPath(folder));
    return file.open(QIODevice::WriteOnly) && file.write(body) == body.size() && file.commit();
}

} // namespace

void Downloads::runJob(const QVariantMap &row, const CancelFlag &flag) {
    CancelScope scope(flag);
    const int id = row.value(QStringLiteral("id")).toInt();
    const auto seriesId = row.value(QStringLiteral("series_id")).toString();
    const auto unitKey = row.value(QStringLiteral("unit_key")).toString();
    const auto unitUrl = row.value(QStringLiteral("unit_url")).toString();
    const auto folder = unitFolder(seriesId, unitKey);
    QString error;
    try {
        if (!QDir().mkpath(folder))
            throw Error(QStringLiteral("Could not create the downloads folder."));
        const QStorageInfo storage(folder);
        if (storage.isValid() && storage.isReady() && storage.bytesAvailable() >= 0 && storage.bytesAvailable() < 8 * 1024 * 1024)
            throw Error(QObject::tr("Storage is almost full. Free some space and retry the download."));
        if (seriesId.startsWith(QLatin1String("novel:"))) {
            const auto chapter = fetchNovelChapterPaced(unitUrl);
            saveIllustrations(folder, chapter);
            writeJson(folder + QStringLiteral("/chapter.json"), QJsonDocument::fromVariant(chapter));
            Database::exec(QStringLiteral("UPDATE downloads SET done = 1, total = 1 WHERE id = ?"), {id});
        } else if (seriesId.startsWith(QLatin1String("comic:"))) {
            auto source = comics::Registry::forUrl(unitUrl);
            if (!source)
                throw Error(QObject::tr("This source is no longer available."));
            const auto panels = source->panels(unitUrl, row.value(QStringLiteral("unit_title")).toString());
            if (panels.isEmpty())
                throw Error(QObject::tr("This chapter has no readable pages."));
            const bool upscale = wantsUpscale(seriesId);
            Database::exec(QStringLiteral("UPDATE downloads SET total = ?, done = 0 WHERE id = ?"), {panels.size() * (upscale ? 2 : 1), id});
            const auto referer = source->imageReferer();
            // One page, from what is here already or the site: how the
            // reader's list of them has it.
            const auto fetchPage = [&](int i) -> QJsonObject {
                if (CancelScope::cancelled())
                    throw Error(QStringLiteral("Cancelled"), 499);
                // Keep only a hash of the source URL, never its query string.
                const auto token = QCryptographicHash::hash(panels[i].url.toUtf8(), QCryptographicHash::Sha256).toHex();
                const auto checkpoint = folder + QStringLiteral("/.page-%1").arg(i);
                QFile saved(checkpoint);
                if (saved.open(QIODevice::ReadOnly)) {
                    const auto record = QJsonDocument::fromJson(saved.read(1024)).object();
                    saved.close();
                    const auto previous = record.value("file").toString();
                    if (record.value("url").toString() == QString::fromLatin1(token) &&
                        previous.startsWith(QStringLiteral("%1.").arg(i + 1, 4, 10, QLatin1Char('0'))) &&
                        QFileInfo(previous).fileName() == previous) {
                        QFile page(folder + '/' + previous);
                        if (page.open(QIODevice::ReadOnly) && page.size() > 0 && page.size() <= 40 * 1024 * 1024 &&
                            record.value("digest").toString() == QString::fromLatin1(QCryptographicHash::hash(page.readAll(), QCryptographicHash::Sha256).toHex()))
                            return {{"file", previous}, {"width", panels[i].width}, {"height", panels[i].height}};
                    }
                }
                Response response;
                // Extension pages ("extimage:") and images an extension
                // fetches itself come through the image cache's writers.
                const bool through = !panels[i].url.startsWith(QLatin1String("http")) || !referer.startsWith(QLatin1String("http"));
                Request request;
                request.url = QUrl(panels[i].url);
                request.lane = Lane::Images;
                request.timeoutMs = 30000;
                request.maxBytes = 40 * 1024 * 1024;
                request.headers = {{"Referer", referer.toUtf8()},
                                   {"Accept", Http::ImageAccept}};
                for (int attempt = 0; attempt < 3 && !response.ok(); ++attempt) {
                    // (What failed a moment ago is given a moment.)
                    if (attempt > 0 && !pause(700 * attempt))
                        throw Error(QStringLiteral("Cancelled"), 499);
                    try {
                        if (through) {
                            response.body = ImageCache::fetch(panels[i].url, referer);
                            response.status = 200;
                            response.contentType = QMimeDatabase().mimeTypeForData(response.body).name().toLatin1();
                        } else {
                            response = Http::send(request);
                        }
                    } catch (const Error &e) {
                        if (attempt == 2 || e.status() == 499)
                            throw;
                    }
                }
                if (!swarm::took(response.body.size()))
                    throw Error(QStringLiteral("Cancelled"), 499);
                if (!response.ok())
                    throw Error(QObject::tr("Page %1 could not be downloaded (HTTP %2).").arg(i + 1).arg(response.status), response.status);
                // A page is kept only once it is a picture: a site's error page
                // sent with a 200 would otherwise be marked downloaded.
                if (const auto why = notAPicture(response.body, response.contentType); !why.isEmpty())
                    throw Error(QStringLiteral("Page %1 %2.").arg(i + 1).arg(why));
                const auto name = QStringLiteral("%1.%2").arg(i + 1, 4, 10, QLatin1Char('0'))
                                      .arg(extensionFor(response.contentType, panels[i].url));
                QSaveFile file(folder + QLatin1Char('/') + name);
                if (!file.open(QIODevice::WriteOnly) || file.write(response.body) != response.body.size() || !file.commit())
                    throw Error(QObject::tr("Could not write to the downloads folder."));
                writeJson(checkpoint, QJsonDocument(QJsonObject{{"file", name}, {"url", QString::fromLatin1(token)},
                    {"digest", QString::fromLatin1(QCryptographicHash::hash(response.body, QCryptographicHash::Sha256).toHex())}}));
                return {{"file", name}, {"width", panels[i].width}, {"height", panels[i].height}};
            };
            // A few at once, fewer when the site pushes back. Once one cannot
            // be had, those not begun wait for another day.
            const auto lost = std::make_shared<std::atomic_bool>(false);
            QList<std::function<QJsonObject()>> jobs;
            for (int i = 0; i < panels.size(); ++i)
                jobs.append([&fetchPage, i, lost]() -> QJsonObject {
                    if (*lost)
                        throw Error(QStringLiteral("Skipped"), 499);
                    return fetchPage(i);
                });
            QList<QJsonObject> pages(panels.size());
            std::optional<Error> problem;
            int here = 0;
            parallelByKeyEach<QJsonObject>(jobs, QStringList(panels.size(), QStringLiteral("pages")), kPages, [&](int i, const Outcome<QJsonObject> &page) {
                if (!page.ok()) {
                    *lost = true;
                    if (!problem || problem->status() == 499)
                        problem = Error(page.error, page.status, page.verifyUrl);
                    return;
                }
                pages[i] = *page.value;
                Database::exec(QStringLiteral("UPDATE downloads SET done = ? WHERE id = ?"), {++here, id});
                QMetaObject::invokeMethod(this, [this] { notify(); });
            }, 0, kPages - 1, &pagePool());
            if (problem)
                throw *problem;
            QJsonArray index;
            for (const auto &page : std::as_const(pages))
                index.append(page);
            // Enlarging is the second half of the progress bar.
            if (upscale)
                upscalePages(folder, index, [&](int i) {
                    Database::exec(QStringLiteral("UPDATE downloads SET done = ? WHERE id = ?"), {int(panels.size()) + i, id});
                    QMetaObject::invokeMethod(this, [this] { notify(); });
                });
            const auto destination = Database::pref("setting.comicDownloadFolder").toString();
            QJsonObject record;
            QStringList files;
            if (!destination.isEmpty()) {
                for (const auto &page : index)
                    files.append(folder + '/' + page.toObject().value("file").toString());
                const auto number = Database::scalar("SELECT number FROM units WHERE series_id=? AND unit_key=?", {seriesId, unitKey});
                try {
                    if (local::writableFolder(destination))
                        record = local::exportComic(destination, row.value("series_title").toString(),
                            local::chapterName(number.toString(), row.value("unit_title").toString()),
                            files, Database::pref("setting.comicDownloadFormat").toString() == "images");
                } catch (const Error &e) {
                    if (e.status() == 499 || local::writableFolder(destination)) throw;
                }
                if (record.isEmpty()) QMetaObject::invokeMethod(this, [this, destination] {
                    auto *app = App::instance();
                    if (app->settings().value("comicDownloadFolder").toString() != destination) return;
                    app->setSetting("comicDownloadFolder", QString());
                    emit storageNotice(tr("Folder unavailable. Using app storage."));
                });
            }
            if (record.isEmpty()) {
                writeJson(folder + QStringLiteral("/index.json"), QJsonDocument(QJsonObject{{"panels", index}}));
            } else {
                try {
                    writeJson(folder + QStringLiteral("/index.json"), QJsonDocument(QJsonObject{{"export", record}}));
                } catch (...) {
                    local::removeComic(record);
                    throw;
                }
                for (const auto &page : files) QFile::remove(page);
            }
            for (int i = 0; i < panels.size(); ++i)
                QFile::remove(folder + QStringLiteral("/.page-%1").arg(i));
        } else if (seriesId.startsWith(QLatin1String("anime:"))) {
            QString work = folder;
            QString program;
            std::unique_ptr<QTemporaryDir> staging;
#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
            const auto destination = Database::pref("setting.animeDownloadFolder").toString();
            if (!destination.isEmpty()) {
                program = video::ffmpeg();
                if (program.isEmpty()) throw Error(tr("Install FFmpeg or choose app storage."));
                if (!QDir::isAbsolutePath(destination) || !QDir(destination).exists())
                    throw Error(tr("Anime download folder unavailable."));
                staging = std::make_unique<QTemporaryDir>(QDir(destination).filePath(".scancore-XXXXXX"));
                if (!staging->isValid()) throw Error(tr("Cannot write to the anime download folder."));
                work = staging->path();
            }
#endif
            const auto releaseSpace = qScopeGuard([id] {
                QMutexLocker locker(&spaceLock);
                spaceClaims.remove(id);
            });
            const auto space = [&](qint64 have, qint64 total) {
                reserveSpace(id, work, have, total, bool(staging));
            };
            space(0, 0);
            const auto from = QJsonDocument::fromJson(row.value(QStringLiteral("extra")).toByteArray()).object();
            if (from.value("source").toString().isEmpty())
                throw Error(QStringLiteral("Only episodes from an anime source can be downloaded."));
            // (Its picture is not worth failing for.)
            try {
                saveStill(seriesId, from, row.value(QStringLiteral("unit_title")).toString(), folder);
            } catch (const Error &e) {
                if (e.status() == 499)
                    throw;
            }
            const auto ask = [&] {
                return Anime::videoForDownload(from.value("source").toString(), from.value("episodeUrl").toString(),
                                               from.value("animeUrl").toString(), from.value("number").toDouble(-1), from.value("audio").toString());
            };
            // The video the player had (same server, address already
            // resolved), else what the source gives now.
            auto video = from.value("video").toObject().toVariantMap();
            if (video.value(QStringLiteral("url")).toString().isEmpty())
                video = ask();
            else // It may have been picked before its subtitles came.
                video = addons::withSubtitles(from.value("source").toString(), from.value("played").toString(), video);
            const auto headersOf = [](const QVariantMap &v) {
                Headers out;
                const auto wanted = v.value(QStringLiteral("headers")).toMap();
                for (auto it = wanted.begin(); it != wanted.end(); ++it)
                    out.append({it.key().toUtf8(), it.value().toString().toUtf8()});
                return out;
            };
            // Progress in thousandths: parts of a stream, or bytes of a file.
            Database::exec(QStringLiteral("UPDATE downloads SET total = 1000, done = 0 WHERE id = ?"), {id});
            const auto progress = [&](qint64 done, qint64 total) {
                const qint64 permille = total > 0 ? std::min<qint64>(999, done * 1000 / total) : 0;
                Database::exec(QStringLiteral("UPDATE downloads SET done = ? WHERE id = ?"), {permille, id});
                QMetaObject::invokeMethod(this, [this] { notify(); });
            };
            auto headers = headersOf(video);
            const int asked = Database::pref(QStringLiteral("setting.downloadHeight")).toInt(), tallest = asked > 0 ? asked : 1080;
            video::Saved saved;
            try {
                saved = video::save(QUrl(video.value(QStringLiteral("url")).toString()), headers, work, progress, space, tallest);
            } catch (const Error &e) {
                // A player's address can expire (signed links); the source
                // is asked once more.
                if (e.status() == 499 || e.status() == 507 || !from.contains("video"))
                    throw;
                video = ask();
                headers = headersOf(video);
                saved = video::save(QUrl(video.value(QStringLiteral("url")).toString()), headers, work, progress, space, tallest);
            }
            // Subtitles and separate audio tracks beside it. One that cannot
            // be fetched leaves the episode without it, not undownloaded.
            QJsonObject index{{"file", saved.file}, {"hls", saved.hls}, {"skips", QJsonArray::fromVariantList(video.value("skips").toList())}};
            qint64 parts = 0;
            for (const auto &part : QDir(work).entryInfoList(QDir::Files | QDir::Hidden))
                parts += part.size();
            int n = 0;
            for (const auto *kind : {"subtitles", "audio"}) {
                const bool subtitles = QLatin1String(kind) == QLatin1String("subtitles");
                QJsonArray tracks;
                for (const auto &value : video.value(QLatin1String(kind)).toList()) {
                    const auto track = value.toMap();
                    const QUrl url(track.value(QStringLiteral("url")).toString());
                    if (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http"))
                        continue;
                    auto suffix = QFileInfo(url.path()).suffix().toLower();
                    if (!suffix.contains(QRegularExpression(QStringLiteral("^[a-z0-9]{1,5}$"))))
                        suffix = subtitles ? QStringLiteral("vtt") : QStringLiteral("m4a");
                    const auto name = QStringLiteral("%1-%2.%3").arg(subtitles ? QStringLiteral("sub") : QStringLiteral("audio")).arg(++n).arg(suffix);
                    try {
                        const auto path = work + QLatin1Char('/') + name;
                        const auto base = parts - QFileInfo(path + QStringLiteral(".got")).size() - QFileInfo(path).size();
                        video::streamToFile(url, headers, path, [](qint64, qint64) {}, [&](qint64 have, qint64 total) {
                            space(base + have, base + std::max(have, total));
                        });
                        parts = base + QFileInfo(path).size();
                        tracks.append(QJsonObject{{"file", name}, {"lang", track.value(QStringLiteral("lang")).toString()}});
                    } catch (const Error &e) {
                        if (e.status() == 499 || e.status() == 507)
                            throw;
                        qWarning().noquote() << "Track not downloaded:" << e.message();
                    }
                }
                index.insert(QLatin1String(kind), tracks);
            }
            QString exported;
            if (staging) {
                Database::exec("UPDATE downloads SET done = total WHERE id = ?", {id});
                QMetaObject::invokeMethod(this, [this] { notify(); });
                const auto number = from.value("number").toDouble(-1);
                const auto name = video::episodeName(row.value("series_title").toString(),
                    number >= 0 ? QString::number(number) : row.value("unit_title").toString());
                parts = 0;
                for (const auto &part : QDir(work).entryInfoList(QDir::Files | QDir::Hidden)) parts += part.size();
                space(parts, parts);
                exported = video::mergeEpisode(program, work, name, index);
                const QFileInfo info(exported);
                index = QJsonObject{{"exported", exported}, {"bytes", info.size()},
                                    {"modified", info.lastModified().toMSecsSinceEpoch()}, {"skips", index.value("skips")}};
            }
            try {
                writeJson(folder + QStringLiteral("/video.json"), QJsonDocument(index));
            } catch (...) {
                if (!exported.isEmpty()) QFile::remove(exported);
                throw;
            }
            Database::exec(QStringLiteral("UPDATE downloads SET done = 1000 WHERE id = ?"), {id});
        } else {
            throw Error(QStringLiteral("This can not be downloaded."));
        }
    } catch (const Error &e) {
        error = e.message();
    } catch (const std::exception &e) {
        error = QString::fromUtf8(e.what());
    }
    if (!*flag || error.isEmpty())
        Database::exec(QStringLiteral("UPDATE downloads SET status = ?, error = ?, path = ? WHERE id = ?"),
                   {error.isEmpty() ? QStringLiteral("done") : QStringLiteral("failed"),
                    error.isEmpty() ? QVariant() : QVariant(error), folder, id});
    const auto title = QStringLiteral("%1 · %2").arg(row.value(QStringLiteral("series_title")).toString(),
                                                      row.value(QStringLiteral("unit_title")).toString());
    QMetaObject::invokeMethod(this, [this, id, title, ok = error.isEmpty(), flag, folder] {
        m_running.remove(id);
        m_ahead.remove(id);
        m_flags.remove(id);
        // Removed while it ran: what it had written goes too.
        if (m_removing.remove(id)) {
            local::removeComic(comicRecord(folder));
            removeEpisode(folder);
            QDir(folder).removeRecursively();
            Database::exec(QStringLiteral("DELETE FROM downloads WHERE id = ?"), {id});
        } else if (*flag && !ok) {
            // A policy hold preserves partial files and restarts only interrupted work.
            Database::exec(QStringLiteral("UPDATE downloads SET status='queued', error=NULL WHERE id=?"), {id});
        }
        notify();
        if (ok && !*flag)
            emit finished(title);
        pump();
    });
}

Task *Downloads::savedSeries(bool recentlyDownloaded) {
    return Task::run([recentlyDownloaded]() -> QVariant {
        // One card per series, even if the user has thousands of chapters.
        // Linked files count as offline; scanning a folder does not make
        // them new downloads.
        QString filter;
        QVariantList binds;
        if (recentlyDownloaded) {
            filter = QStringLiteral(" AND d.path LIKE ? ESCAPE '\\'");
            binds.append(ownPattern());
        }
        const auto order = recentlyDownloaded ? QStringLiteral("lastDownload DESC")
            : QStringLiteral("COALESCE((SELECT MAX(p.updated_at) FROM progress p WHERE p.series_id = s.id), 0) DESC, lastDownload DESC");
        auto rows = Database::query(QStringLiteral(
            "SELECT s.id, s.media, s.title, s.source, s.source_url AS sourceUrl, s.cover, s.extra, COUNT(*) AS savedUnits, "
            "MAX(d.created_at) AS lastDownload FROM downloads d JOIN series s ON s.id = d.series_id "
            "WHERE d.status = 'done'%1 GROUP BY s.id ORDER BY %2, s.id LIMIT 24").arg(filter, order), binds);
        for (auto &value : rows) {
            auto row = value.toMap();
            row.insert("extra", QJsonDocument::fromJson(row.value("extra").toByteArray()).toVariant());
            value = row;
        }
        return rows;
    });
}

Task *Downloads::fetchStills(const QString &seriesId) {
    return Task::run([seriesId]() -> QVariant {
        QList<std::function<bool()>> jobs;
        for (const auto &value : Database::query(QStringLiteral("SELECT unit_key, unit_title, extra FROM downloads WHERE series_id = ? AND status = 'done'"), {seriesId})) {
            const auto row = value.toMap();
            const auto folder = unitFolder(seriesId, row.value(QStringLiteral("unit_key")).toString());
            if (QFileInfo(stillPath(folder)).size() > 0 || !QFileInfo(folder).isDir())
                continue;
            jobs.append([=] { return saveStill(seriesId, QJsonDocument::fromJson(row.value(QStringLiteral("extra")).toByteArray()).object(),
                                               row.value(QStringLiteral("unit_title")).toString(), folder); });
        }
        int came = 0;
        parallelByKeyEach<bool>(jobs, QStringList(jobs.size(), QStringLiteral("stills")), 4,
                                [&](int, const Outcome<bool> &one) { came += one.ok() && *one.value; }, 0, 3, &pagePool());
        return came;
    });
}

Task *Downloads::items() {
    return Task::run([]() -> QVariant {
        // SCANCORE's own downloads one by one; chapters read from Mihon's
        // folder one row per series (there can be thousands).
        auto rows = Database::query(QStringLiteral(
            "SELECT d.id, d.series_id AS seriesId, d.unit_key AS unitKey, d.unit_title AS unitTitle, d.unit_url AS unitUrl, "
            "d.status, d.done, d.total, d.error, d.created_at AS createdAt, s.title AS seriesTitle, s.cover, s.media, "
            "s.source_url AS sourceUrl, s.source, s.extra, d.extra AS origin, p.percent, COALESCE(p.completed, 0) AS completed "
            "FROM downloads d LEFT JOIN series s ON s.id = d.series_id "
            "LEFT JOIN progress p ON p.series_id = d.series_id AND p.unit_key = d.unit_key "
            "WHERE d.status != 'done' OR d.path IS NULL OR d.path LIKE ? ESCAPE '\\' "
            "ORDER BY CASE d.status WHEN 'running' THEN 0 WHEN 'queued' THEN 1 WHEN 'failed' THEN 2 ELSE 3 END, "
            "CASE WHEN d.status = 'queued' THEN d.priority END DESC, "
            "CASE WHEN d.status = 'queued' THEN d.created_at END, d.created_at DESC, d.id"),
                                    {ownPattern()});
        const auto linked = Database::query(QStringLiteral(
            "SELECT -MIN(d.id) AS id, d.series_id AS seriesId, COUNT(*) AS linked, 'done' AS status, 1 AS done, 1 AS total, "
            "MAX(d.created_at) AS createdAt, s.title AS seriesTitle, s.cover, s.media, s.source_url AS sourceUrl, s.source, s.extra "
            "FROM downloads d LEFT JOIN series s ON s.id = d.series_id "
            "WHERE d.status = 'done' AND d.path NOT LIKE ? ESCAPE '\\' GROUP BY d.series_id ORDER BY s.title COLLATE NOCASE"),
                                                {ownPattern()});
        rows.append(linked);
        QMutexLocker locker(&spaceLock);
        // The series' extra (an AniList anime's id) as an object.
        for (auto &value : rows) {
            auto row = value.toMap();
            const auto claim = spaceClaims.constFind(row.value("id").toInt());
            if (claim != spaceClaims.cend() && claim->estimate > 0)
                row.insert("estimatedSize", sizeText(claim->estimate));
            row.insert(QStringLiteral("extra"), QJsonDocument::fromJson(row.value(QStringLiteral("extra")).toByteArray()).toVariant());
            const auto origin = QJsonDocument::fromJson(row.take(QStringLiteral("origin")).toByteArray()).object();
            if (row.value(QStringLiteral("media")).toString() == QLatin1String("anime") && !row.contains(QStringLiteral("linked"))) {
                const auto still = stillPath(unitFolder(row.value(QStringLiteral("seriesId")).toString(), row.value(QStringLiteral("unitKey")).toString()));
                row.insert(QStringLiteral("still"), QFileInfo(still).size() > 0 ? QUrl::fromLocalFile(still).toString() : QString());
                row.insert(QStringLiteral("image"), origin.value("image").toString());
                row.insert(QStringLiteral("number"), origin.value("number").toDouble(-1));
            }
            value = row;
        }
        return rows;
    });
}

void Downloads::unlinkSeries(const QString &seriesId) {
    auto unlinked = Database::pref(QStringLiteral("mihon.unlinked")).toStringList();
    const auto rows = Database::query(QStringLiteral("SELECT id, path FROM downloads WHERE series_id = ? AND status = 'done' AND path NOT LIKE ? ESCAPE '\\'"),
                                      {seriesId, ownPattern()});
    Database::transaction([&] {
        for (const auto &value : rows) {
            const auto row = value.toMap();
            if (const auto path = row.value(QStringLiteral("path")).toString(); !path.startsWith(QLatin1String("reindex:")) && !unlinked.contains(path))
                unlinked.append(path);
            Database::query(QStringLiteral("DELETE FROM downloads WHERE id = ?"), {row.value(QStringLiteral("id"))});
        }
    });
    Database::setPref(QStringLiteral("mihon.unlinked"), unlinked);
    notify();
}

QVariantMap Downloads::states(const QString &seriesId) const {
    QVariantMap out;
    for (const auto &value : Database::query(
             QStringLiteral("SELECT id, unit_key, status, done, total, path FROM downloads WHERE series_id = ?"), {seriesId})) {
        const auto row = value.toMap();
        out.insert(row.value(QStringLiteral("unit_key")).toString(),
                   QVariantMap{{"id", row.value(QStringLiteral("id"))}, {"status", row.value(QStringLiteral("status"))},
                               {"linked", isExternal(row.value("path").toString())},
                               {"done", row.value(QStringLiteral("done"))},
                               {"total", row.value(QStringLiteral("total"))}});
    }
    return out;
}

void Downloads::remove(int id) {
    const auto row = Database::one(QStringLiteral("SELECT series_id, unit_key, path, extra FROM downloads WHERE id = ?"), {id});
    if (row.isEmpty())
        return;
    // Kept, and deleted before it was watched: by hand, so not fetched again.
    const auto keepPref = kKeepPref + row.value(QStringLiteral("series_id")).toString();
    if (row.value(QStringLiteral("extra")).toString().contains(kKept)
        && !Database::scalar(QStringLiteral("SELECT completed FROM progress WHERE series_id = ? AND unit_key = ?"),
                             {row.value(QStringLiteral("series_id")), row.value(QStringLiteral("unit_key"))}).toBool())
        if (auto keep = Database::pref(keepPref).toMap(); !keep.isEmpty()) {
            auto skip = keep.value(QStringLiteral("skip")).toStringList();
            skip.append(row.value(QStringLiteral("unit_key")).toString());
            keep.insert(QStringLiteral("skip"), skip);
            Database::setPref(keepPref, keep);
        }
    // The user's own files (Mihon's downloads) stay where they are; the
    // chapter is remembered as unlinked so the next scan leaves it alone.
    if (const auto path = row.value(QStringLiteral("path")).toString(); isExternal(path)) {
        auto unlinked = Database::pref(QStringLiteral("mihon.unlinked")).toStringList();
        if (!path.startsWith(QLatin1String("reindex:")) && !unlinked.contains(path))
            unlinked.append(path);
        Database::setPref(QStringLiteral("mihon.unlinked"), unlinked);
        Database::exec(QStringLiteral("DELETE FROM downloads WHERE id = ?"), {id});
        notify();
        return;
    }
    // Running: it stops, then goes (see runJob).
    if (m_running.contains(id)) {
        m_removing.insert(id);
        if (const auto flag = m_flags.value(id))
            *flag = true;
        return;
    }
    const auto folder = unitFolder(row.value("series_id").toString(), row.value("unit_key").toString());
    if (!removeEpisode(folder)) {
        emit storageNotice(tr("Could not delete the episode. Check folder access."));
        return;
    }
    const auto record = comicRecord(folder);
    if (!record.isEmpty()) {
        if (m_removing.contains(id)) return;
        m_removing.insert(id);
        runInBackground([this, id, record, folder] {
            const bool ok = local::removeComic(record);
            QMetaObject::invokeMethod(this, [this, id, folder, ok] {
                m_removing.remove(id);
                if (!ok) {
                    emit storageNotice(tr("Could not delete the download. Check folder access."));
                    return;
                }
                QDir(folder).removeRecursively();
                Database::exec("DELETE FROM downloads WHERE id = ?", {id});
                notify();
            });
        });
        return;
    }
    QDir(folder).removeRecursively();
    Database::exec(QStringLiteral("DELETE FROM downloads WHERE id = ?"), {id});
    notify();
}

void Downloads::removeUnit(const QString &seriesId, const QString &unitKey) {
    const auto id = Database::scalar(QStringLiteral("SELECT id FROM downloads WHERE series_id = ? AND unit_key = ?"),
                                     {seriesId, unitKey});
    if (id.isValid())
        remove(id.toInt());
}

void Downloads::downloadNext(int id) {
    Database::exec(QStringLiteral("UPDATE downloads SET priority = "
                                  "(SELECT COALESCE(MAX(priority), 0) + 1 FROM downloads WHERE status = 'queued') "
                                  "WHERE id = ? AND status = 'queued'"), {id});
    notify();
    pump();
}

void Downloads::retry(int id) {
    Database::exec(QStringLiteral("UPDATE downloads SET status = 'queued', error = NULL WHERE id = ? AND status = 'failed'"),
                   {id});
    notify();
    pump();
}

void Downloads::retryFailed() {
    Database::exec(QStringLiteral("UPDATE downloads SET status = 'queued', error = NULL WHERE status = 'failed'"));
    notify();
    pump();
}

void Downloads::clearFinished() {
    Database::exec(QStringLiteral("DELETE FROM downloads WHERE status = 'failed'"));
    notify();
}

QString Downloads::folder() const { return root(); }

Task *Downloads::sizeOnDisk() const {
    return Task::run([dir = root()]() -> QVariant {
        qint64 total = 0;
        QDirIterator it(dir, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            it.next();
            total += it.fileInfo().size();
        }
        return sizeText(total);
    });
}

Task *Downloads::space() const {
    return Task::run([dir = root(), profile = hashed(profiles::active())]() -> QVariant {
        QHash<QString, QPair<QString, QString>> known;
        for (const auto &value : Database::query(QStringLiteral(
                 "SELECT DISTINCT d.series_id AS id, s.media FROM downloads d LEFT JOIN series s ON s.id = d.series_id"))) {
            const auto row = value.toMap();
            const auto id = row.value(QStringLiteral("id")).toString();
            known.insert(hashed(id), {id, row.value(QStringLiteral("media")).toString()});
        }
        qint64 total = 0;
        QHash<QString, qint64> kinds, series;
        const auto skip = dir.size() + 1;
        QDirIterator it(dir, QDir::Files, QDirIterator::Subdirectories);
        while (it.hasNext()) {
            it.next();
            const auto bytes = it.fileInfo().size();
            total += bytes;
            // <series>/<unit>/…, or profiles/<profile>/<series>/<unit>/…
            const auto path = it.filePath();
            const auto parts = QStringView(path).mid(skip).split(QLatin1Char('/'));
            const auto name = parts.value(0) != QLatin1String("profiles") ? parts.value(0).toString()
                : parts.value(1) == profile ? parts.value(2).toString() : QString();
            const auto found = known.constFind(name);
            if (found == known.cend()) {
                kinds[name == QLatin1String("songs") ? QStringLiteral("music") : QStringLiteral("other")] += bytes;
                continue;
            }
            series[found->first] += bytes;
            kinds[found->second.isEmpty() ? QStringLiteral("other") : found->second] += bytes;
        }
        QVariantMap each;
        for (auto of = series.cbegin(); of != series.cend(); ++of) each.insert(of.key(), of.value());
        const QStorageInfo disk(dir);
        return QVariantMap{{"total", total},
                           {"free", disk.isValid() && disk.isReady() ? disk.bytesAvailable() : qint64(-1)},
                           {"comic", kinds.value(QStringLiteral("comic"))},
                           {"novel", kinds.value(QStringLiteral("novel"))},
                           {"anime", kinds.value(QStringLiteral("anime"))},
                           {"music", kinds.value(QStringLiteral("music"))},
                           {"other", kinds.value(QStringLiteral("other"))},
                           {"series", each}};
    });
}

int Downloads::findFiles() {
    // (A drive that is not there now is no reason to give anything up.)
    if (!QDir(root()).exists())
        return 0;
    int gone = 0;
    for (const auto &value : Database::query(QStringLiteral("SELECT id, series_id, unit_key, path FROM downloads WHERE status = 'done' AND path IS NOT NULL"))) {
        const auto row = value.toMap();
        const auto path = row.value(QStringLiteral("path")).toString();
        const auto name = hashed(row.value(QStringLiteral("series_id")).toString()) + QLatin1Char('/') + hashed(row.value(QStringLiteral("unit_key")).toString());
        // (Mihon's, and the reader's own.)
        if (!path.endsWith(QLatin1Char('/') + name))
            continue;
        const auto kept = [](const QString &folder) {
            return std::any_of(std::begin(kIndexes), std::end(kIndexes), [&](const char *file) { return QFileInfo::exists(folder + QLatin1String(file)); });
        };
        if (kept(path))
            continue;
        const auto from = path.lastIndexOf(QLatin1String("/downloads/"));
        const auto now = root() + (from >= 0 ? path.mid(from + 10) : QLatin1Char('/') + name);
        if (now != path && kept(now)) {
            Database::exec(QStringLiteral("UPDATE downloads SET path = ? WHERE id = ?"), {now, row.value(QStringLiteral("id"))});
            continue;
        }
        Database::exec(QStringLiteral("UPDATE downloads SET status = 'failed', path = NULL, done = 0, error = ? WHERE id = ? AND status = 'done'"),
                       {tr("Its files are gone."), row.value(QStringLiteral("id"))});
        ++gone;
    }
    if (gone > 0)
        qWarning("Downloads: the files of %d are gone", gone);
    return gone;
}

QVariantList Downloads::trip(const QVariantMap &counts, int titles) const {
    QVariantList out;
    auto *library = Library::instance();
    for (const auto &value : Database::query(QStringLiteral(
             "SELECT l.series_id AS id, s.media, s.title, s.cover, s.source, s.source_url AS sourceUrl, MAX(p.updated_at) AS at "
             "FROM library l JOIN series s ON s.id = l.series_id JOIN progress p ON p.series_id = l.series_id "
             "WHERE l.category NOT IN ('completed', 'dropped') GROUP BY l.series_id ORDER BY at DESC LIMIT 200"))) {
        if (out.size() >= titles)
            break;
        auto row = value.toMap();
        const auto id = row.value(QStringLiteral("id")).toString(), media = row.value(QStringLiteral("media")).toString();
        const auto source = row.value(QStringLiteral("source")).toString(), address = row.value(QStringLiteral("sourceUrl")).toString();
        const int count = counts.value(media).toInt();
        // (Here already, or not to be had.)
        if (count <= 0 || address.startsWith(QLatin1String("file:")) || source.isEmpty() || source == QLatin1String("wtr-lab"))
            continue;
        QVariantMap from;
        const auto chosen = library->seriesSettings(id);
        if (media == QLatin1String("anime")) {
            from = Database::pref(kKeepPref + id).toMap().value(QStringLiteral("from")).toMap();
            if (from.value(QStringLiteral("source")).toString().isEmpty()) {
                static const QRegularExpression number(QStringLiteral("/anime/(\\d+)"));
                from = Anime::downloadsFrom(source, source == QLatin1String("anilist") ? number.match(address).captured(1).toInt() : 0);
            }
            if (from.isEmpty())
                continue;
            const auto voice = chosen.value(QStringLiteral("voice")).toString();
            if (!from.contains(QStringLiteral("audio")))
                from.insert(QStringLiteral("audio"), !voice.isEmpty() ? voice : Database::pref(QStringLiteral("setting.animeAudio")).toString());
        }
        const auto units = Library::cachedUnits(id);
        QSet<QString> read, have;
        for (const auto &one : Database::query(QStringLiteral("SELECT unit_key FROM progress WHERE series_id = ? AND completed = 1"), {id}))
            read.insert(one.toMap().value(QStringLiteral("unit_key")).toString());
        for (const auto &one : Database::query(QStringLiteral("SELECT unit_key FROM downloads WHERE series_id = ? AND status <> 'failed'"), {id}))
            have.insert(one.toMap().value(QStringLiteral("unit_key")).toString());
        const auto group = chosen.value(QStringLiteral("scanlator")).toString();
        const auto hidden = chosen.value(QStringLiteral("hiddenScanlators")).toStringList();
        const auto last = library->lastProgress(id).value(QStringLiteral("unitKey")).toString();
        qsizetype at = 0;
        for (qsizetype i = 0; i < units.size(); ++i)
            if (units.at(i).toMap().value(QStringLiteral("key")).toString() == last)
                at = i;
        QVariantList wanted;
        QSet<QString> numbers;
        int here = 0;
        for (; at < units.size() && here + wanted.size() < count; ++at) {
            auto unit = units.at(at).toMap();
            const auto key = unit.value(QStringLiteral("key")).toString(), by = unit.value(QStringLiteral("scanlator")).toString();
            const auto number = unit.value(QStringLiteral("number")).toString();
            if (read.contains(key) || unit.value(QStringLiteral("removed")).toBool() || (!group.isEmpty() && by != group) || hidden.contains(by))
                continue;
            // (The same chapter by another group.)
            if (!number.isEmpty() && media == QLatin1String("comic")) {
                if (numbers.contains(number))
                    continue;
                numbers.insert(number);
            }
            if (have.contains(key)) {
                ++here;
                continue;
            }
            if (!from.isEmpty()) {
                auto download = from;
                if (from.contains(QStringLiteral("animeUrl")))
                    download.insert(QStringLiteral("number"), unit.value(QStringLiteral("number")).toDouble());
                else
                    download.insert(QStringLiteral("episodeUrl"), unit.value(QStringLiteral("url")));
                download.insert(QStringLiteral("image"), unit.value(QStringLiteral("image")));
                unit.insert(QStringLiteral("download"), download);
            }
            wanted.append(unit);
        }
        if (wanted.isEmpty() && here == 0)
            continue;
        row.remove(QStringLiteral("at"));
        row.insert(QStringLiteral("have"), here);
        row.insert(QStringLiteral("units"), wanted);
        out.append(row);
    }
    return out;
}

bool Downloads::isExternal(const QString &path) {
    return !path.isEmpty() && !path.startsWith(root() + QLatin1Char('/'));
}


namespace {

// The chapters' pages, from the folder of images or CBZ Mihon saved.
QVariantList externalPanels(const QString &path) {
    QVariantList out;
    try {
        for (const auto &url : local::pages(path))
            out.append(QVariantMap{{"url", url}, {"width", 0}, {"height", 0}});
    } catch (const Error &) {
        // Moved or deleted: the chapter reads from its source instead.
    }
    return out;
}

} // namespace

int Downloads::linkedCount() const {
    return Database::scalar(QStringLiteral("SELECT COUNT(*) FROM downloads WHERE status = 'done' AND path NOT LIKE ? ESCAPE '\\'"),
                            {ownPattern()})
        .toInt();
}

QVariantMap Downloads::mihonStatus() const {
    auto status = Database::pref(QStringLiteral("mihon.link")).toMap();
    status.insert(QStringLiteral("linking"), m_linking);
    return status;
}

void Downloads::relinkMihon() {
    if (m_linking) {
        m_linkAgain = true;
        return;
    }
    m_linking = true;
    emit mihonChanged();
    runInBackground([this] {
        QVariantMap result;
        QElapsedTimer timer;
        timer.start();
        try {
            result = linkMihonNow();
            qInfo().noquote() << "Mihon downloads:" << result.value(QStringLiteral("chapters")).toInt() << "chapters linked in"
                              << timer.elapsed() << "ms";
        } catch (const Error &e) {
            result = {{"error", e.message()}};
        }
        QMetaObject::invokeMethod(this, [this, result]() mutable {
            m_linking = false;
            // Asked again while it ran (a folder added meanwhile): this
            // result is not the last word.
            if (std::exchange(m_linkAgain, false)) {
                result.insert(QStringLiteral("more"), true);
                relinkMihon();
            }
            linked(result);
        });
    });
}

void Downloads::linked(const QVariantMap &result) {
    notify();
    emit mihonChanged();
    emit mihonLinked(result);
}

QVariantMap Downloads::linkMihonNow() {
    using namespace local;
    // One at a time (start-up, a folder added and an import can overlap).
    static QMutex running;
    QMutexLocker lock(&running);
    struct Root {
        QString chosen;
        QString downloads;
    };
    QList<Root> roots;
    for (const auto &folder : folders())
        if (const auto downloads = mihon::downloadsFolder(folder); !downloads.isEmpty())
            roots.append({folder, downloads});
    int linkedSeries = 0, linkedChapters = 0, unmatchedSeries = 0, unmatchedChapters = 0;
    // Every chapter file linked by this pass; links to anything else (gone
    // from the folder, or its folder no longer chosen) are dropped below.
    QSet<QString> linkedPaths;
    // Series folders no library entry has, for "On this device".
    QVariantList others;
    QVariantMap rootsOut;
    if (!roots.isEmpty()) {
        // The comics the user has: the library, and what they have read.
        struct Entry {
            QString id;
            QString source;
        };
        QHash<QString, QList<Entry>> byTitle;
        QList<Entry> all;
        for (const auto &value : Database::query(QStringLiteral(
                 "SELECT id, title, source FROM series WHERE media = 'comic' AND (id IN (SELECT series_id FROM library) "
                 "OR id IN (SELECT series_id FROM progress))"))) {
            const auto row = value.toMap();
            const Entry entry{row.value(QStringLiteral("id")).toString(), row.value(QStringLiteral("source")).toString()};
            byTitle[mihon::normalized(row.value(QStringLiteral("title")).toString())].append(entry);
            all.append(entry);
        }
        // "Name (EN)" for each source key, as Mihon names its folders.
        QHash<QString, QPair<QString, QString>> sourceNames;
        const auto sourceOf = [&](const QString &key) {
            if (!sourceNames.contains(key)) {
                const auto found = comics::Registry::byKey(key);
                // Built-in sources name their language: "MangaDex (Español)".
                auto label = found ? found->label() : QString();
                label.remove(QRegularExpression(QStringLiteral(R"(\s*\([^)]*\)$)")));
                sourceNames.insert(key, found ? qMakePair(mihon::normalized(label), found->language().toLower())
                                              : qMakePair(QString(), QString()));
            }
            return sourceNames.value(key);
        };
        const auto sameSource = [&](const QString &key, const mihon::Source &folder) {
            const auto [name, lang] = sourceOf(key);
            return !name.isEmpty() && name == mihon::normalized(folder.name) &&
                   (folder.lang.isEmpty() || lang.isEmpty() || lang == folder.lang || folder.lang == QLatin1String("all") ||
                    lang.section(QLatin1Char('-'), 0, 0) == folder.lang.section(QLatin1Char('-'), 0, 0));
        };
        // Mihon's hash of each chapter address, for the series of one source
        // (built when a folder's name matches no title: renamed series).
        QHash<QString, QHash<QString, QString>> hashesBySource;
        const auto hashOwners = [&](const mihon::Source &folder) -> const QHash<QString, QString> & {
            const auto key = folder.name + QLatin1Char('|') + folder.lang;
            if (!hashesBySource.contains(key)) {
                QHash<QString, QString> owners;
                for (const auto &entry : all) {
                    if (!sameSource(entry.source, folder))
                        continue;
                    for (const auto &value : Database::query(QStringLiteral("SELECT url FROM units WHERE series_id = ?"), {entry.id})) {
                        auto url = value.toMap().value(QStringLiteral("url")).toString();
                        if (const auto wrapped = ext::unwrapUrl(url))
                            url = wrapped->url;
                        for (const auto &hash : mihon::hashesFor(url))
                            owners.insert(hash, entry.id);
                    }
                }
                hashesBySource.insert(key, owners);
            }
            return hashesBySource[key];
        };
        const auto unlinkedList = Database::pref(QStringLiteral("mihon.unlinked")).toStringList();
        const QSet<QString> skip(unlinkedList.begin(), unlinkedList.end());
        for (const auto &root : std::as_const(roots)) {
            rootsOut.insert(root.chosen, root.downloads);
            for (const auto &source : mihon::sources(root.downloads)) {
                for (const auto &series : mihon::series(source)) {
                    if (CancelScope::cancelled())
                        throw Error(QStringLiteral("Cancelled"), 499);
                    const auto found = mihon::chapters(series.path);
                    if (found.isEmpty())
                        continue;
                    const auto candidates = byTitle.value(mihon::normalized(series.name));
                    // The source it was downloaded from, else the only
                    // library entry with that title, else the entry of that
                    // source whose chapters Mihon's hashes name.
                    QString chosen;
                    for (const auto &candidate : candidates)
                        if (sameSource(candidate.source, source)) {
                            chosen = candidate.id;
                            break;
                        }
                    if (chosen.isEmpty() && candidates.size() == 1)
                        chosen = candidates.first().id;
                    if (chosen.isEmpty()) {
                        QHash<QString, int> votes;
                        int hashed = 0;
                        for (const auto &c : found)
                            if (!c.hash.isEmpty()) {
                                ++hashed;
                                if (const auto owner = hashOwners(source).value(c.hash); !owner.isEmpty())
                                    ++votes[owner];
                            }
                        int best = 0;
                        for (auto it = votes.cbegin(); it != votes.cend(); ++it)
                            if (it.value() > best) {
                                best = it.value();
                                chosen = it.key();
                            }
                        // Most of its chapters, not a stray collision.
                        if (best * 2 < hashed)
                            chosen.clear();
                    }
                    if (chosen.isEmpty()) {
                        ++unmatchedSeries;
                        others.append(QVariantMap{{"path", series.path}, {"name", series.name}, {"source", source.name}, {"root", root.chosen}});
                        continue;
                    }
                    const auto units = Library::cachedUnits(chosen);
                    QList<mihon::Unit> wanted;
                    wanted.reserve(units.size());
                    for (const auto &value : units) {
                        const auto u = value.toMap();
                        const auto url = u.value(QStringLiteral("url")).toString();
                        const auto wrapped = ext::unwrapUrl(url);
                        wanted.append({wrapped ? wrapped->url : url, u.value(QStringLiteral("title")).toString(),
                                       u.value(QStringLiteral("scanlator")).toString(), u.value(QStringLiteral("number")).toString()});
                    }
                    const auto matches = mihon::matchChapters(found, wanted);
                    int here = 0;
                    Database::transaction([&] {
                        for (int i = 0; i < found.size(); ++i) {
                            if (matches[i] < 0) {
                                ++unmatchedChapters;
                                continue;
                            }
                            if (skip.contains(found[i].path) || skip.contains(series.path))
                                continue;
                            const auto unit = units[matches[i]].toMap();
                            // A copy SCANCORE downloaded itself stays.
                            Database::query(QStringLiteral(R"(
                                INSERT INTO downloads(series_id, unit_key, unit_title, unit_url, status, done, total, path, created_at)
                                VALUES(?, ?, ?, ?, 'done', 1, 1, ?, ?)
                                ON CONFLICT(series_id, unit_key) DO UPDATE SET path = excluded.path, status = 'done', error = NULL
                                    WHERE (downloads.path IS NULL OR downloads.path NOT LIKE 'reindex:%')
                                      AND (downloads.status != 'done' OR downloads.path IS NULL OR downloads.path = '' OR downloads.path = excluded.path
                                        OR downloads.path NOT LIKE ? ESCAPE '\')
                            )"),
                                            {chosen, unit.value(QStringLiteral("key")).toString(), unit.value(QStringLiteral("title")).toString(),
                                             unit.value(QStringLiteral("url")).toString(), found[i].path, Database::now(), ownPattern()});
                            linkedPaths.insert(found[i].path);
                            ++here;
                        }
                    });
                    if (here > 0) {
                        ++linkedSeries;
                        linkedChapters += here;
                    }
                }
            }
        }
    }
    // Links whose file is no longer there (or no longer chosen).
    QVariantList stale;
    for (const auto &value : Database::query(QStringLiteral("SELECT id, path FROM downloads WHERE status = 'done' AND path NOT LIKE ? ESCAPE '\\'"),
                                             {ownPattern()})) {
        const auto row = value.toMap();
        if (!row.value("path").toString().startsWith(QLatin1String("reindex:")) &&
            !linkedPaths.contains(row.value(QStringLiteral("path")).toString()))
            stale.append(row.value(QStringLiteral("id")));
    }
    if (!stale.isEmpty())
        Database::transaction([&] {
            for (const auto &id : stale)
                Database::query(QStringLiteral("DELETE FROM downloads WHERE id = ?"), {id});
        });
    const QVariantMap result{{"at", Database::now()},
                             {"folders", int(roots.size())},
                             {"roots", rootsOut},
                             {"series", linkedSeries},
                             {"chapters", linkedChapters},
                             {"unmatchedSeries", unmatchedSeries},
                             {"unmatchedChapters", unmatchedChapters}};
    Database::setPref(QStringLiteral("mihon.link"), result);
    Database::setPref(QStringLiteral("mihon.others"), others);
    return result;
}

QVariantList Downloads::localPanels(const QString &seriesId, const QString &unitKey) {
    const auto path = Database::scalar(QStringLiteral("SELECT path FROM downloads WHERE series_id = ? AND unit_key = ? AND status = 'done'"),
                                       {seriesId, unitKey}).toString();
    if (path.startsWith(QLatin1String("reindex:")))
        return reindexedPanels(path);
    if (isExternal(path))
        return externalPanels(path);
    const auto folder = unitFolder(seriesId, unitKey);
    QFile file(folder + QStringLiteral("/index.json"));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    QVariantList out;
    const auto index = QJsonDocument::fromJson(file.readAll()).object();
    if (index.contains("export")) {
        try {
            for (const auto &url : local::comicPages(comicRecord(folder)))
                out.append(QVariantMap{{"url", url}, {"width", 0}, {"height", 0}});
        } catch (const Error &) {
            return {};
        }
        return out;
    }
    for (const auto &value : index.value("panels").toArray()) {
        const auto p = value.toObject();
        out.append(QVariantMap{{"url", QUrl::fromLocalFile(folder + QLatin1Char('/') + p.value("file").toString()).toString()},
                               {"width", p.value("width").toInt()},
                               {"height", p.value("height").toInt()}});
    }
    return out;
}

QVariantMap Downloads::localVideo(const QString &seriesId, const QString &unitKey) const {
    const auto folder = unitFolder(seriesId, unitKey);
    QFile file(folder + QStringLiteral("/video.json"));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    const auto index = QJsonDocument::fromJson(file.readAll()).object();
    const auto path = movedTo(index.value("exported").toString(folder + QLatin1Char('/') + index.value("file").toString()),
                              Database::pref(QStringLiteral("setting.animeDownloadFolder")).toString());
    if (!QFileInfo(path).isFile())
        return {};
    const auto tracks = [&](const char *kind) {
        QVariantList out;
        for (const auto &value : index.value(QLatin1String(kind)).toArray()) {
            const auto t = value.toObject();
            out.append(QVariantMap{{"url", QUrl::fromLocalFile(folder + QLatin1Char('/') + t.value("file").toString()).toString()},
                                   {"lang", t.value("lang").toString()}});
        }
        return out;
    };
    QVariantMap video{{"url", QUrl::fromLocalFile(path).toString()},
                      {"offline", true},
                      {"subtitles", tracks("subtitles")},
                      {"audio", tracks("audio")},
                      {"skips", index.value("skips").toArray().toVariantList()}};
    // mpv reads a local playlist as a list of files unless FFmpeg opens it
    // (only the video: external subtitles keep their own demuxer); its keys
    // and parts have names FFmpeg would otherwise refuse.
    if (index.value("hls").toBool())
        video.insert(QStringLiteral("mpvArgs"), QVariantMap{{"demuxer", "lavf"}, {"demuxer-lavf-o", "allowed_extensions=ALL"}});
    return video;
}

Task *Downloads::exportEpub(const QString &seriesId) {
    return Task::run([seriesId]() -> QVariant {
        const auto row = Library::instance()->seriesRow(seriesId);
        EpubBook book;
        book.id = seriesId;
        book.title = row.value(QStringLiteral("title")).toString();
        book.author = row.value(QStringLiteral("author")).toString();
        for (const auto &value : Library::cachedUnits(seriesId)) {
            const auto unit = value.toMap();
            const auto chapter = localNovelChapter(seriesId, unit.value(QStringLiteral("key")).toString());
            if (chapter.isEmpty())
                continue;
            auto title = chapter.value(QStringLiteral("title")).toString();
            if (title.isEmpty())
                title = unit.value(QStringLiteral("title")).toString();
            const auto blocks = chapter.value(QStringLiteral("blocks")).toList();
            const auto folder = unitFolder(seriesId, unit.value(QStringLiteral("key")).toString());
            for (const auto &v : blocks) {
                const auto url = v.toMap().value("image").toString();
                if (url.isEmpty() || book.illustrations.contains(url)) continue;
                QFile image(illustrationPath(folder, url));
                if (image.open(QIODevice::ReadOnly)) book.illustrations.insert(url, image.readAll());
            }
            book.chapters.append({title, blocks});
        }
        if (book.chapters.isEmpty())
            throw Error(tr("No chapters of this novel are downloaded. Download some first."));
        // The cover, when it still loads (a few seconds at most).
        const QUrl cover(row.value(QStringLiteral("cover")).toString());
        if (cover.scheme().startsWith(QLatin1String("http"))) {
            const auto image = Http::get(cover, {}, 8000);
            if (image.ok() && (image.body.startsWith("\xFF\xD8") || image.body.startsWith("\x89PNG")))
                book.cover = image.body;
        }
        const auto bytes = writeEpub(book);
        auto name = book.title;
        name.replace(QRegularExpression(QStringLiteral(R"([\\/:*?"<>|]+)")), QStringLiteral(" "));
        name = name.simplified().left(80);
        if (name.isEmpty())
            name = QStringLiteral("novel");
#ifdef Q_OS_ANDROID
        const auto folder = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/exports");
#else
        auto folder = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        if (folder.isEmpty())
            folder = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation);
#endif
        QDir().mkpath(folder);
        const auto path = folder + QLatin1Char('/') + name + QStringLiteral(".epub");
        QSaveFile file(path);
        if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit())
            throw Error(tr("The book could not be saved in %1.").arg(folder));
        QVariantMap out{{"path", path}, {"chapters", int(book.chapters.size())}};
#ifdef Q_OS_ANDROID
        QMetaObject::invokeMethod(qApp, [path, title = book.title] {
            platform::shareFile(path, QStringLiteral("application/epub+zip"), title);
        });
        out.insert(QStringLiteral("shared"), true);
#endif
        return out;
    });
}

QVariantMap Downloads::localNovelChapter(const QString &seriesId, const QString &unitKey) {
    QFile file(unitFolder(seriesId, unitKey) + QStringLiteral("/chapter.json"));
    if (!file.open(QIODevice::ReadOnly))
        return {};
    auto chapter = QJsonDocument::fromJson(file.readAll()).toVariant().toMap();
    auto blocks = chapter.value("blocks").toList();
    for (auto &v : blocks) {
        auto block = v.toMap();
        const auto url = block.value("image").toString();
        if (url.isEmpty()) continue;
        const auto path = illustrationPath(QFileInfo(file).absolutePath(), url);
        block.insert("offlineImage", QFile::exists(path) ? QUrl::fromLocalFile(path).toString() : QString());
        v = block;
    }
    if (!blocks.isEmpty()) chapter.insert("blocks", blocks);
    return chapter;
}

} // namespace sc
