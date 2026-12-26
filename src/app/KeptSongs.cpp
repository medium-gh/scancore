#include "KeptSongs.h"

#include "Downloads.h"
#include "Music.h"
#include "core/ImageCache.h"
#include "core/Profiles.h"
#include "core/VideoSave.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <utility>

namespace sc {

namespace {

constexpr int kAtOnce = 2;
// A part at a time: servers slow a long file down, and a lost connection
// costs one part.
constexpr qint64 kPart = 1024 * 1024;
constexpr qint64 kMost = 400 * 1024 * 1024;

QString nameOf(const QString &id) {
    return QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha1).toHex().left(24));
}

QString endingOf(const QByteArray &type, const QString &mime) {
    const auto t = (mime.isEmpty() ? QString::fromLatin1(type) : mime).toLower();
    if (t.contains(QLatin1String("webm")))
        return QStringLiteral("webm");
    if (t.contains(QLatin1String("ogg")) || t.contains(QLatin1String("opus")))
        return QStringLiteral("ogg");
    if (t.contains(QLatin1String("mpeg")) || t.contains(QLatin1String("mp3")))
        return QStringLiteral("mp3");
    if (t.contains(QLatin1String("flac")))
        return QStringLiteral("flac");
    return QStringLiteral("m4a");
}

// The song as it was, without what only its queue knew.
QVariantMap plainSong(QVariantMap song) {
    for (const auto *key : {"stream", "headers", "queueIndex", "savedAt", "plays", "playedAt", "keptAt"})
        song.remove(QLatin1String(key));
    return song;
}

} // namespace

KeptSongs::KeptSongs(QObject *parent) : QObject(parent) {
    const auto root = Downloads::instance()->folder();
    const auto who = profiles::active();
    m_folder = who == QLatin1String("default") ? root + QStringLiteral("/songs")
                                               : root + QStringLiteral("/profiles/") + nameOf(who).left(16) + QStringLiteral("/songs");
    read();
    connect(Downloads::instance(), &Downloads::policyChanged, this, &KeptSongs::pump);
    QMetaObject::invokeMethod(this, &KeptSongs::pump, Qt::QueuedConnection);
}

KeptSongs *KeptSongs::instance() {
    static auto *songs = [] {
        auto *created = new KeptSongs;
        QJSEngine::setObjectOwnership(created, QJSEngine::CppOwnership);
        return created;
    }();
    return songs;
}

void KeptSongs::read() {
    QFile file(m_folder + QStringLiteral("/index.json"));
    if (file.open(QIODevice::ReadOnly)) {
        const auto o = QJsonDocument::fromJson(file.readAll()).object();
        for (const auto &v : o.value(QLatin1String("kept")).toArray().toVariantList())
            if (QFileInfo::exists(m_folder + QLatin1Char('/') + v.toMap().value("file").toString()))
                m_kept.append(v);
        m_waiting = o.value(QLatin1String("waiting")).toArray().toVariantList();
        for (const auto &v : std::as_const(m_waiting))
            m_due.insert(v.toMap().value("id").toString());
    }
    touched();
}

void KeptSongs::write() {
    QDir().mkpath(m_folder);
    // Those on their way start over next time.
    auto waiting = m_waiting;
    for (const auto &task : std::as_const(m_running))
        if (task)
            waiting.prepend(task->property("song"));
    QSaveFile file(m_folder + QStringLiteral("/index.json"));
    if (!file.open(QIODevice::WriteOnly))
        return;
    file.write(QJsonDocument(QJsonObject{{"kept", QJsonArray::fromVariantList(m_kept)}, {"waiting", QJsonArray::fromVariantList(waiting)}})
                   .toJson(QJsonDocument::Compact));
    file.commit();
}

void KeptSongs::touched() {
    m_places.clear();
    for (int i = 0; i < m_kept.size(); ++i)
        m_places.insert(m_kept.at(i).toMap().value("id").toString(), i);
    ++m_revision;
    emit changed();
}

QStringList KeptSongs::covers() {
    const auto root = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/downloads");
    QStringList folders{root + QStringLiteral("/songs")}, links;
    for (const auto &who : QDir(root + QStringLiteral("/profiles")).entryList(QDir::Dirs | QDir::NoDotAndDotDot))
        folders.append(root + QStringLiteral("/profiles/") + who + QStringLiteral("/songs"));
    for (const auto &folder : std::as_const(folders)) {
        QFile file(folder + QStringLiteral("/index.json"));
        if (!file.open(QIODevice::ReadOnly))
            continue;
        for (const auto &v : QJsonDocument::fromJson(file.readAll()).object().value(QLatin1String("kept")).toArray())
            if (const auto cover = v.toObject().value(QLatin1String("song")).toObject().value(QLatin1String("cover")).toString(); !cover.isEmpty())
                links.append(cover);
    }
    return links;
}

qint64 KeptSongs::bytes() const {
    qint64 all = 0;
    for (const auto &v : m_kept)
        all += v.toMap().value("bytes").toLongLong();
    return all;
}

bool KeptSongs::can(const QVariantMap &song) const {
    const auto source = song.value("source").toString();
    if (song.value("id").toString().isEmpty() || !song.value("file").toString().isEmpty() || song.value("local").toBool()
        || source == QLatin1String(":soundcloud") || source == QLatin1String(":find"))
        return false;
    const auto audio = song.value("audio").toString();
    return audio.startsWith(QLatin1String("https:")) || audio.startsWith(QLatin1String("http:")) || (audio.isEmpty() && !source.isEmpty());
}

QString KeptSongs::stateOf(const QString &id) const {
    if (m_places.contains(id))
        return QStringLiteral("kept");
    if (m_running.contains(id))
        return QStringLiteral("running");
    return m_due.contains(id) ? QStringLiteral("waiting") : QString();
}

QStringList KeptSongs::idsOf(const QVariantList &songs) const {
    QStringList out;
    for (const auto &v : songs) {
        const auto song = v.toMap();
        const auto id = song.value("id").toString();
        if (can(song) || !stateOf(id).isEmpty())
            out.append(id);
    }
    return out;
}

QString KeptSongs::stateOfAll(const QStringList &ids) const {
    qsizetype here = 0;
    for (const auto &id : ids) {
        if (m_running.contains(id) || m_due.contains(id))
            return QStringLiteral("running");
        here += m_places.contains(id);
    }
    return here > 0 && here == ids.size() ? QStringLiteral("kept") : QString();
}

QVariantList KeptSongs::songs() const {
    QVariantList out;
    for (auto it = m_kept.crbegin(); it != m_kept.crend(); ++it)
        out.append(it->toMap().value("song"));
    return out;
}

void KeptSongs::keep(const QVariantList &songs) {
    bool more = false;
    for (const auto &v : songs) {
        const auto song = v.toMap();
        if (!can(song) || !stateOf(song.value("id").toString()).isEmpty())
            continue;
        m_waiting.append(plainSong(song));
        m_due.insert(song.value("id").toString());
        more = true;
    }
    if (!more)
        return;
    QDir().mkpath(m_folder);
    pump();
    write();
    touched();
}

void KeptSongs::drop(const QStringList &list) {
    const QSet<QString> ids(list.begin(), list.end());
    m_waiting.removeIf([&](const QVariant &v) { return ids.contains(v.toMap().value("id").toString()); });
    m_due.subtract(ids);
    for (const auto &id : ids)
        if (const auto task = m_running.take(id))
            task->cancel();
    m_kept.removeIf([&](const QVariant &v) {
        const auto record = v.toMap();
        if (!ids.contains(record.value("id").toString()))
            return false;
        const auto file = m_folder + QLatin1Char('/') + record.value("file").toString();
        QFile::remove(file);
        QFile::remove(m_folder + QLatin1Char('/') + nameOf(record.value("id").toString()) + QStringLiteral(".json"));
        return true;
    });
    write();
    touched();
    pump();
}

void KeptSongs::dropAll() {
    QStringList ids;
    for (const auto &v : std::as_const(m_kept))
        ids.append(v.toMap().value("id").toString());
    for (const auto &v : std::as_const(m_waiting))
        ids.append(v.toMap().value("id").toString());
    drop(ids + m_running.keys());
}

void KeptSongs::pump() {
    const auto *rules = Downloads::instance();
    if (rules->paused() || rules->waiting())
        return;
    const bool starts = m_running.size() < kAtOnce && !m_waiting.isEmpty();
    while (m_running.size() < kAtOnce && !m_waiting.isEmpty()) {
        const auto song = m_waiting.takeFirst().toMap();
        const auto id = song.value("id").toString();
        m_due.remove(id);
        auto *task = Task::run([song, folder = m_folder]() -> QVariant { return fetch(song, folder); });
        task->setProperty("song", song);
        QJSEngine::setObjectOwnership(task, QJSEngine::CppOwnership);
        m_running.insert(id, task);
        const auto over = [this, id, task] {
            task->deleteLater();
            // (Taken out meanwhile: nothing is waited for.)
            const bool wanted = m_running.value(id) == task;
            if (wanted)
                m_running.remove(id);
            return wanted;
        };
        connect(task, &Task::finished, this, [this, id, over](const QVariant &record) {
            if (!over()) {
                QFile::remove(m_folder + QLatin1Char('/') + record.toMap().value("file").toString());
                return;
            }
            m_kept.append(record);
            ++m_came;
            pump();
            write();
            touched();
            if (pending() == 0)
                emit settled(std::exchange(m_came, 0), std::exchange(m_failed, 0), std::exchange(m_reason, {}));
        });
        connect(task, &Task::failed, this, [this, over](const QString &error) {
            if (!over())
                return;
            ++m_failed;
            m_reason = error;
            pump();
            write();
            touched();
            if (pending() == 0)
                emit settled(std::exchange(m_came, 0), std::exchange(m_failed, 0), std::exchange(m_reason, {}));
        });
    }
    if (starts)
        touched();
}

QVariantMap KeptSongs::streamOf(const QString &id) const {
    const auto at = m_places.value(id, -1);
    if (at < 0)
        return {};
    const auto record = m_kept.at(at).toMap();
    const auto file = m_folder + QLatin1Char('/') + record.value("file").toString();
    if (!QFileInfo::exists(file))
        return {};
    return {{"url", QUrl::fromLocalFile(file).toString()}, {"loudness", record.value("loudness")}};
}

QVariantMap KeptSongs::lyricsOf(const QString &id) const {
    if (!m_places.contains(id))
        return {};
    QFile file(m_folder + QLatin1Char('/') + nameOf(id) + QStringLiteral(".json"));
    return file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll()).object().toVariantMap() : QVariantMap();
}

QVariantMap KeptSongs::fetch(const QVariantMap &song, const QString &folder) {
    const auto id = song.value("id").toString();
    const auto name = nameOf(id);
    // (Made by the index at the same moment, it says it failed.)
    if (!QDir().mkpath(folder) && !QDir(folder).exists())
        throw Error(QObject::tr("The song couldn't be saved."));
    const auto partPath = folder + QLatin1Char('/') + name + QStringLiteral(".part");
    QVariantMap stream;
    qint64 size = 0;
    QByteArray type;
    QString ending;
    for (int attempt = 0;; ++attempt) {
        const auto audio = song.value("audio").toString();
        stream = audio.isEmpty() ? Music::streamNow(song, attempt > 0) : QVariantMap{{"url", audio}};
        const auto url = stream.value("url").toString();
        // Sent in parts, which its address or its first line says.
        bool inParts = url.contains(QLatin1String(".m3u8"));
        if (!inParts && url.contains(QLatin1String("/manifest/")))
            throw Error(QObject::tr("This song can only be streamed."));
        Headers headers;
        const auto given = stream.value("headers").toMap();
        for (auto it = given.cbegin(); it != given.cend(); ++it)
            headers.append({it.key().toLatin1(), it.value().toString().toUtf8()});
        QFile part(partPath);
        if (!part.open(QIODevice::WriteOnly))
            throw Error(QObject::tr("The song couldn't be saved."));
        size = 0;
        bool refused = false;
        while (!inParts) {
            Request request;
            request.url = QUrl(url);
            request.headers = headers;
            request.headers.append({"Range", "bytes=" + QByteArray::number(size) + '-' + QByteArray::number(size + kPart - 1)});
            request.timeoutMs = 30000;
            request.maxBytes = kMost;
            request.lane = Lane::Images;
            request.addressBound = true;
            Response answer;
            for (int left = 3;; --left) {
                try {
                    answer = Http::send(request);
                    break;
                } catch (const Error &) {
                    if (left <= 1 || CancelScope::cancelled())
                        throw;
                }
            }
            // Past the end: the last part was a whole one.
            if (answer.status == 416 && size > 0)
                break;
            if (!answer.ok() || answer.body.isEmpty()) {
                refused = true;
                break;
            }
            if (size == 0 && answer.body.startsWith("#EXTM3U")) {
                inParts = true;
                break;
            }
            if (type.isEmpty())
                type = answer.contentType;
            if (part.write(answer.body) != answer.body.size())
                throw Error(QObject::tr("There is no room left for the song."));
            size += answer.body.size();
            // The whole of it at once, or its last part.
            if (answer.status != 206 || answer.body.size() < kPart)
                break;
            const auto total = answer.header("Content-Range").split('/').value(1).toLongLong();
            if (total > 0 && size >= total)
                break;
        }
        part.close();
        if (inParts) {
            try {
                const auto saved = video::saveSong(QUrl(url), headers, partPath, kMost);
                size = saved.bytes;
                ending = saved.ending;
            } catch (const Error &e) {
                QFile::remove(partPath);
                refused = e.status() >= 400 && e.status() != 499;
                if (!refused)
                    throw;
            }
        }
        if (!refused && size > 0)
            break;
        // The link may have been an old one: once more with another.
        if (attempt > 0) {
            QFile::remove(partPath);
            throw Error(QObject::tr("The song couldn't be downloaded."));
        }
    }
    const auto file = name + QLatin1Char('.') + (ending.isEmpty() ? endingOf(type, stream.value("mime").toString()) : ending);
    QFile::remove(folder + QLatin1Char('/') + file);
    if (!QFile::rename(partPath, folder + QLatin1Char('/') + file))
        throw Error(QObject::tr("The song couldn't be saved."));
    // Its cover and lyrics come along; without them it still plays.
    if (const auto cover = song.value("cover").toString(); cover.startsWith(QLatin1String("http"))) {
        try {
            ImageCache::fetch(cover, {});
        } catch (const Error &) {
        }
    }
    try {
        const auto lyrics = Music::lyricsNow(song, song.value("duration").toDouble());
        if (lyrics.value("found").toBool()) {
            QFile out(folder + QLatin1Char('/') + name + QStringLiteral(".json"));
            if (out.open(QIODevice::WriteOnly))
                out.write(QJsonDocument(QJsonObject::fromVariantMap(lyrics)).toJson(QJsonDocument::Compact));
        }
    } catch (const Error &) {
    }
    return {{"id", id},     {"song", song},
            {"file", file}, {"bytes", size},
            {"loudness", stream.value("loudness")}, {"at", QDateTime::currentMSecsSinceEpoch()}};
}

} // namespace sc
