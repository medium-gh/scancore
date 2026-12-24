#include "Music.h"
#include "Playlists.h"
#include "SoundCloud.h"
#include "YtMusic.h"

#include "core/Database.h"
#include "core/Http.h"
#include "extensions/Host.h"
#include "extensions/Manager.h"
#include "plugins/Runtime.h"
#include "sources/local/AudioTags.h"
#include "sources/local/Local.h"

#include <QObject>
#include <QCollator>
#include <QCryptographicHash>
#include <QDate>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QJsonArray>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QRandomGenerator>
#include <QUrl>

#include <algorithm>

namespace sc {

namespace {

// Your files ---------------------------------------------------------------

const QString kLocalIndex = QStringLiteral("music|local-index");

QString addressOf(const QString &path) {
    return path.startsWith(QLatin1String("content:")) ? path : QUrl::fromLocalFile(path).toString();
}

QString stampOf(const local::Entry &e) {
    return QStringLiteral("%1|%2").arg(e.size).arg(e.modified);
}

// The embedded picture, written once per version of the file.
QString saveArt(const QString &path, const QString &stamp, const QByteArray &art) {
    if (art.size() < 64)
        return {};
    const auto dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/music-art");
    QDir().mkpath(dir);
    const auto name = QString::fromLatin1(QCryptographicHash::hash((path + stamp).toUtf8(), QCryptographicHash::Sha1).toHex().left(20));
    const auto file = dir + QLatin1Char('/') + name + (art.startsWith("\x89PNG") ? QStringLiteral(".png") : QStringLiteral(".jpg"));
    if (!QFileInfo::exists(file)) {
        QFile out(file);
        if (!out.open(QIODevice::WriteOnly))
            return {};
        out.write(art);
    }
    return QUrl::fromLocalFile(file).toString();
}

// A folder's own picture (cover.jpg, folder.png, ...), for files without one.
bool isFolderArt(const QString &name) {
    static const QRegularExpression re(QStringLiteral("^(cover|folder|front|album|albumart[^.]*)\\.(jpe?g|png|webp)$"),
                                       QRegularExpression::CaseInsensitiveOption);
    return re.match(name).hasMatch();
}

QString baseName(const QString &name) {
    const auto dot = name.lastIndexOf(QLatin1Char('.'));
    return dot > 0 ? name.left(dot) : name;
}

QVariantMap songOfFile(const local::Entry &e, const QString &folder, const local::AudioTags &tags, const QString &art) {
    auto title = tags.title;
    auto artists = tags.artists;
    // Untagged files are often named "Artist - Title".
    if (title.isEmpty()) {
        title = baseName(e.name).replace(QLatin1Char('_'), QLatin1Char(' ')).trimmed();
        static const QRegularExpression track(QStringLiteral("^\\d{1,3}[ .\\-]+"));
        title.remove(track);
        const auto dash = title.indexOf(QStringLiteral(" - "));
        if (dash > 0 && artists.isEmpty()) {
            artists = {title.left(dash).trimmed()};
            title = title.mid(dash + 3).trimmed();
        }
    }
    return {{"id", QStringLiteral("local:") + e.path},
            {"type", QString()},
            {"label", QString()},
            {"title", title},
            {"artists", artists},
            {"album", tags.album.isEmpty() ? folder : tags.album},
            {"albumArtist", tags.albumArtist},
            {"track", tags.track},
            {"disc", tags.disc},
            {"duration", tags.duration},
            {"audio", addressOf(e.path)},
            {"file", e.path},
            {"cover", art},
            {"anime", QString()},
            {"local", true}};
}

// Music plugins ------------------------------------------------------------

// Music sources: SCANCORE's own plugins (the JavaScript runtime) and Echo
// extensions (the extension host).
QList<ext::SourceEntry> musicEntries() { return ext::Manager::sources(ext::Kind::Music) + ext::Manager::sources(ext::Kind::Echo); }

std::optional<ext::SourceEntry> musicSource(const QString &key) {
    for (const auto &e : musicEntries())
        if (e.key == key && e.enabled && e.blocked.isEmpty())
            return e;
    return std::nullopt;
}

ext::SourceEntry requireSource(const QString &key) {
    if (const auto source = musicSource(key))
        return *source;
    throw Error(QObject::tr("That music extension is not installed or is turned off."), 404);
}

// One of the music plugin contract's calls (docs/music-plugins.md):
// searchSongs(query, page), popularSongs(page), streamOf(song),
// lyricsOf(song). Echo's go to the host with the same names.
QJsonValue musicCall(const ext::SourceEntry &e, const QString &method, const QJsonArray &args, int timeoutMs) {
    if (e.kind != ext::Kind::Echo)
        return plugins::Runtime::call(plugins::PluginRef{e.key, e.id, e.path}, method, args, timeoutMs);
    QJsonObject params{{"source", e.id}, {"pkg", e.pkg}, {"apk", e.path}};
    if (!e.signer.isEmpty())
        params.insert(QStringLiteral("signer"), e.signer);
    if (method == QLatin1String("searchSongs")) {
        params.insert(QStringLiteral("query"), args.at(0));
        params.insert(QStringLiteral("page"), args.at(1));
    } else if (method == QLatin1String("popularSongs")) {
        params.insert(QStringLiteral("page"), args.at(0));
    } else if (method == QLatin1String("musicHome")) {
        if (args.at(0).isString())
            params.insert(QStringLiteral("tab"), args.at(0));
    } else if (method == QLatin1String("musicOpen")) {
        params.insert(QStringLiteral("item"), args.at(0));
        if (args.at(1).isString())
            params.insert(QStringLiteral("tab"), args.at(1));
    } else {
        params.insert(QStringLiteral("song"), args.at(0));
    }
    return ext::requireHost(ext::Kind::Echo)->call(method, params);
}

QString sourceName(const QString &key) {
    for (const auto &e : musicEntries())
        if (e.key == key)
            return e.name;
    return key;
}


} // namespace

Music::Music(QObject *parent) : QObject(parent) {}

Music *Music::instance() {
    static auto *music = new Music();
    return music;
}

namespace {
const QString kLibrary = QStringLiteral("music.library");
} // namespace

QVariantList Music::library() const {
    auto songs = Database::pref(kLibrary).toList();
    songs.removeIf([](const QVariant &song) {
        return song.toMap().value("id").toString().startsWith(QLatin1String("animethemes:"));
    });
    return songs;
}

bool Music::isSaved(const QString &id) const {
    if (id.isEmpty())
        return false;
    const auto all = library();
    return std::any_of(all.begin(), all.end(), [&](const QVariant &v) { return v.toMap().value("id").toString() == id; });
}

void Music::setSaved(const QVariantMap &song, bool saved) {
    if (song.value("source").toString() == QLatin1String(":soundcloud")) return;
    const auto id = song.value("id").toString();
    if (id.isEmpty())
        return;
    auto all = Database::pref(kLibrary).toList();
    all.erase(std::remove_if(all.begin(), all.end(), [&](const QVariant &v) { return v.toMap().value("id").toString() == id; }), all.end());
    if (saved) {
        auto kept = song;
        // What only this run of the app needs (a plugin's stream, the
        // queue's place) is not kept.
        for (const auto *key : {"stream", "headers", "queueIndex"})
            kept.remove(QLatin1String(key));
        kept.insert("savedAt", QDateTime::currentMSecsSinceEpoch());
        all.prepend(kept);
    }
    Database::setPref(kLibrary, all);
    ++m_libraryRevision;
    emit libraryChanged();
}

QStringList Music::musicFolders() {
    QStringList out;
    for (const auto &value : Database::pref(QStringLiteral("setting.musicFolders")).toList())
        if (!value.toString().isEmpty())
            out.append(value.toString());
    return out;
}

Task *Music::localSongs() {
    return Task::run([]() -> QVariant {
        QJsonObject before;
        if (const auto hit = Database::cacheGet(kLocalIndex, true))
            before = QJsonDocument::fromJson(*hit).object();
        QJsonObject index;
        QVariantList songs;
        // Folder by folder: the files' own pictures and lyrics sit beside them.
        QStringList pending = musicFolders();
        QSet<QString> seen;
        while (!pending.isEmpty() && songs.size() < 50000) {
            const auto dir = pending.takeFirst();
            if (seen.contains(dir))
                continue;
            seen.insert(dir);
            const auto list = local::entries(dir);
            QString folderArt;
            QHash<QString, QString> lrcs;
            for (const auto &e : list) {
                if (e.dir)
                    pending.append(e.path);
                else if (e.name.endsWith(QLatin1String(".lrc"), Qt::CaseInsensitive))
                    lrcs.insert(baseName(e.name).toLower(), e.path);
                else if (folderArt.isEmpty() && isFolderArt(e.name))
                    folderArt = addressOf(e.path);
            }
            // "content://…/tree/primary%3AMusic%2FAlbum" is "Album".
            const auto folder = QUrl::fromPercentEncoding(dir.toUtf8()).section(QRegularExpression(QStringLiteral("[/\\\\:]")), -1);
            for (const auto &e : list) {
                if (e.dir || !local::isAudio(e.name))
                    continue;
                const auto stamp = stampOf(e);
                QVariantMap song;
                const auto known = before.value(e.path).toObject();
                if (e.size >= 0 && known.value("stamp").toString() == stamp) {
                    song = known.value("song").toObject().toVariantMap();
                } else {
                    const auto tags = local::readAudioTags(e.path, e.name, true);
                    song = songOfFile(e, folder, tags, saveArt(e.path, stamp, tags.art));
                }
                if (song.value("cover").toString().isEmpty())
                    song.insert("cover", folderArt);
                song.insert("lrc", lrcs.value(baseName(e.name).toLower()));
                index.insert(e.path, QJsonObject{{"stamp", stamp}, {"song", QJsonObject::fromVariantMap(song)}});
                songs.append(song);
            }
        }
        Database::cachePut(kLocalIndex, QJsonDocument(index).toJson(QJsonDocument::Compact), 365 * 86400);
        // Album by album, in disc and track order; loose files by name.
        QCollator collator;
        collator.setNumericMode(true);
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        std::stable_sort(songs.begin(), songs.end(), [&](const QVariant &a, const QVariant &b) {
            const auto x = a.toMap(), y = b.toMap();
            if (const int c = collator.compare(x.value("album").toString(), y.value("album").toString()))
                return c < 0;
            if (x.value("disc").toInt() != y.value("disc").toInt())
                return x.value("disc").toInt() < y.value("disc").toInt();
            if (x.value("track").toInt() != y.value("track").toInt())
                return x.value("track").toInt() < y.value("track").toInt();
            return collator.compare(x.value("file").toString(), y.value("file").toString()) < 0;
        });
        return songs;
    });
}

QVariantList Music::parseLrc(const QString &lrc) {
    static const QRegularExpression stamp(QStringLiteral(R"(\[(\d+):(\d+(?:[.:]\d+)?)\])"));
    QList<QPair<double, QString>> lines;
    for (const auto &raw : lrc.split(QLatin1Char('\n'))) {
        auto it = stamp.globalMatch(raw);
        QList<double> times;
        qsizetype end = 0;
        while (it.hasNext()) {
            const auto m = it.next();
            if (m.capturedStart() != end)
                break;  // stamps only at the start of the line
            QString seconds = m.captured(2);
            seconds.replace(QLatin1Char(':'), QLatin1Char('.'));
            times.append(m.captured(1).toInt() * 60 + seconds.toDouble());
            end = m.capturedEnd();
        }
        if (times.isEmpty())
            continue;
        const auto text = raw.mid(end).trimmed();
        for (const double t : times)
            lines.append({t, text});
    }
    std::stable_sort(lines.begin(), lines.end(), [](const auto &a, const auto &b) { return a.first < b.first; });
    QVariantList out;
    for (const auto &[time, text] : lines)
        out.append(QVariantMap{{"time", time}, {"text", text}});
    return out;
}

Task *Music::lyrics(const QVariantMap &song, double duration) {
    if (song.value("source").toString() == QLatin1String(":soundcloud"))
        return Task::run([]() -> QVariant { return QVariantMap{{"found", false}}; });
    if (song.value("source").toString() == ytm::Key)
        return Task::run([song, duration]() -> QVariant {
            const auto r = ytm::lyrics(song, duration);
            const auto synced = parseLrc(r.value("lrc").toString());
            return QVariantMap{{"found", r.value("found").toBool()},
                               {"synced", synced},
                               {"plain", synced.isEmpty() ? r.value("plain").toString() : QString()},
                               {"instrumental", r.value("instrumental").toBool()},
                               {"credit", r.value("source").toString()}};
        });
    const auto file = song.value("file").toString();
    const auto lrc = song.value("lrc").toString();
    const auto source = song.value("source").toString();
    const auto raw = song.value("raw").toMap();
    return Task::run([file, lrc, source, raw]() -> QVariant {
        // Your own first: the .lrc beside the file, then lyrics kept in it.
        const auto ownText = [&]() -> QString {
            if (!lrc.isEmpty()) {
                QFile f(lrc);
                if (f.open(QIODevice::ReadOnly))
                    return QString::fromUtf8(f.readAll());
            }
            if (!file.isEmpty())
                return local::readAudioTags(file, file.section(QLatin1Char('/'), -1), false).lyrics;
            return {};
        }();
        if (!ownText.trimmed().isEmpty()) {
            const auto synced = parseLrc(ownText);
            return QVariantMap{{"found", true}, {"synced", synced}, {"plain", synced.isEmpty() ? ownText.trimmed() : QString()},
                               {"instrumental", false}, {"own", true}};
        }
        // The plugin the song came from, when it has lyrics.
        if (!source.isEmpty()) {
            if (const auto plugin = musicSource(source)) {
                try {
                    const auto o = musicCall(*plugin, QStringLiteral("lyricsOf"), {QJsonObject::fromVariantMap(raw)}, 20000).toObject();
                    const auto synced = parseLrc(o.value("synced").toString());
                    const auto plain = o.value("plain").toString().trimmed();
                    if (!synced.isEmpty() || !plain.isEmpty())
                        return QVariantMap{{"found", true}, {"synced", synced}, {"plain", synced.isEmpty() ? plain : QString()},
                                           {"instrumental", o.value("instrumental").toBool()}};
                } catch (const Error &) {
                    // The extension does not supply lyrics for this track.
                }
            }
        }
        return QVariantMap{{"found", false}};
    });
}

bool Music::soundCloudLoginAvailable() const { return !soundcloud::broker().isEmpty(); }

QString Music::soundCloudUser() const { return m_cloudUser; }

QString Music::startSoundCloudLogin() {
    if (!soundCloudLoginAvailable()) return {};
    ++m_cloudAttempt;
    quint32 random[8];
    QRandomGenerator::system()->fillRange(random);
    m_cloudVerifier = QByteArray(reinterpret_cast<const char *>(random), sizeof(random))
                          .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    const auto challenge = QCryptographicHash::hash(m_cloudVerifier, QCryptographicHash::Sha256)
                               .toBase64(QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
    return withQuery(soundcloud::broker().resolved(QUrl("/connect")), {{"challenge", QString::fromLatin1(challenge)}}).toString();
}

Task *Music::finishSoundCloudLogin(const QString &code) {
    const auto attempt = m_cloudAttempt;
    const auto verifier = m_cloudVerifier;
    // The token stays off the QML task result and out of persistent settings.
    const auto access = std::make_shared<QByteArray>();
    auto *task = Task::run([access, verifier, code]() -> QVariant {
        const auto origin = soundcloud::broker();
        if (origin.isEmpty() || verifier.isEmpty() || !QRegularExpression("^[0-9]{8}$").match(code).hasMatch())
            throw Error(QStringLiteral("Start sign-in and enter the eight digits shown in the browser."));
        Request req;
        req.url = origin.resolved(QUrl("/finish"));
        req.method = "POST";
        req.headers = {{"Content-Type", "application/json"}};
        req.body = QJsonDocument(QJsonObject{{"code", code}, {"verifier", QString::fromLatin1(verifier)}}).toJson(QJsonDocument::Compact);
        req.guard = [url = req.url](const QUrl &dest) {
            return dest == url ? QString() : QStringLiteral("Unexpected sign-in redirect.");
        };
        const auto reply = Http::send(req);
        if (!reply.ok()) throw Error(QStringLiteral("Check your code or restart SoundCloud sign-in."));
        *access = reply.json().object().value("access_token").toString().toLatin1();
        const auto me = soundcloud::fetch(QUrl("https://api.soundcloud.com/me"), *access).object();
        const auto name = me.value("username").toString();
        if (name.isEmpty()) throw Error(QStringLiteral("SoundCloud did not confirm your profile."));
        return name;
    });
    connect(task, &Task::finished, this, [this, access, attempt](const QVariant &name) {
        if (attempt != m_cloudAttempt) return;
        ++m_cloudAttempt;
        m_cloudVerifier.clear();
        soundcloud::setToken(*access);
        m_cloudUser = name.toString();
    });
    return task;
}

void Music::disconnectSoundCloud() {
    ++m_cloudAttempt;
    m_cloudVerifier.clear();
    m_cloudUser.clear();
    soundcloud::setToken({});
}

Task *Music::soundCloudLikes() {
    const auto auth = m_cloudUser.isEmpty() ? QByteArray() : soundcloud::token();
    return Task::run([auth]() -> QVariant {
        return soundcloud::tracksOf(soundcloud::fetch(QUrl("https://api.soundcloud.com/me/likes/tracks?limit=50"), auth));
    });
}

QVariantList Music::sources() const {
    QVariantList out;
    if (!soundcloud::token().isEmpty() || soundCloudLoginAvailable())
        out.append(QVariantMap{{"key", ":soundcloud"}, {"name", "SoundCloud"}, {"guest", !qgetenv("SCANCORE_SOUNDCLOUD_ACCESS_TOKEN").trimmed().isEmpty()}});
    for (const auto &e : musicEntries())
        if (e.enabled && e.blocked.isEmpty())
            out.append(QVariantMap{{"key", e.key}, {"name", e.name}, {"site", e.baseUrl}});
    return out;
}

QVariantMap Music::songOfPlugin(const QString &key, const QString &name, const QJsonObject &o) {
    QStringList artists;
    const auto a = o.value("artists");
    if (a.isArray())
        for (const auto &v : a.toArray())
            artists.append(v.toString());
    else if (!a.toString().isEmpty())
        artists = a.toString().split(QStringLiteral(", "), Qt::SkipEmptyParts);
    else if (!o.value("artist").toString().isEmpty())
        artists = {o.value("artist").toString()};
    return {{"id", key + QLatin1Char('|') + o.value("id").toVariant().toString()},
            {"type", QString()},
            {"label", QString()},
            {"title", o.value("title").toString()},
            {"artists", artists},
            {"album", o.value("album").toString()},
            {"cover", o.value("cover").toString()},
            {"duration", o.value("duration").toDouble()},
            {"anime", QString()},
            // Asked for when it plays (streamOf).
            {"audio", QString()},
            {"source", key},
            {"sourceName", name},
            {"raw", o.toVariantMap()}};
}

namespace {
QVariantList pluginSongs(const QString &key, const QString &method, const QJsonArray &args) {
    const auto plugin = requireSource(key);
    const auto name = sourceName(key);
    QJsonValue result;
    try {
        result = musicCall(plugin, method, args, 30000);
    } catch (const Error &e) {
        // A plugin without popular songs simply has none.
        if (method == QLatin1String("popularSongs") && e.message().contains(QLatin1String("cannot do that")))
            return {};
        ext::Manager::recordSourceResult(key, e.message());
        throw;
    }
    ext::Manager::recordSourceResult(key, {});
    QVariantList out;
    for (const auto &value : result.toArray()) {
        const auto o = value.toObject();
        if (!o.value("id").toVariant().toString().isEmpty() && !o.value("title").toString().isEmpty())
            out.append(Music::songOfPlugin(key, name, o));
        if (out.size() >= 200)
            break;
    }
    return out;
}
} // namespace

Task *Music::searchSource(const QString &key, const QString &query) {
    const auto q = query.simplified().left(200);
    if (key == QLatin1String(":soundcloud"))
        return Task::run([q]() -> QVariant { return soundcloud::search(q); });
    if (key.startsWith(QLatin1String(":soundcloud/")))
        return Task::run([section = key.section('/', 1), q, connected = !m_cloudUser.isEmpty()]() -> QVariant {
            return soundcloud::browse(section, q, connected);
        });
    return Task::run([key, q]() -> QVariant { return q.isEmpty() ? QVariantList() : pluginSongs(key, QStringLiteral("searchSongs"), {q, 1}); });
}

Task *Music::popularSource(const QString &key) {
    return Task::run([key]() -> QVariant { return pluginSongs(key, QStringLiteral("popularSongs"), {1}); });
}

// Music app mode -----------------------------------------------------------

namespace {
// An item of a shelf: a song (kind "song", or none), or an album, artist,
// playlist, radio or category that opens.
QVariantMap appItem(const QString &key, const QString &name, const QJsonObject &o) {
    const auto kind = o.value("kind").toString();
    if (kind.isEmpty() || kind == QLatin1String("song")) {
        auto song = Music::songOfPlugin(key, name, o);
        song.insert("kind", QStringLiteral("song"));
        return song;
    }
    return {{"kind", kind},
            {"id", key + QLatin1Char('|') + kind + QLatin1Char('|') + o.value("id").toVariant().toString()},
            {"title", o.value("title").toString()},
            {"subtitle", o.value("subtitle").toString()},
            {"cover", o.value("cover").toString()},
            {"color", o.value("color").toString()},
            {"source", key},
            {"sourceName", name},
            {"raw", o.toVariantMap()}};
}

QVariantList appShelves(const QString &key, const QString &name, const QJsonArray &shelves) {
    QVariantList out;
    for (const auto &value : shelves) {
        const auto s = value.toObject();
        QVariantList items;
        for (const auto &i : s.value("items").toArray()) {
            const auto o = i.toObject();
            if (o.value("title").toString().isEmpty())
                continue;
            items.append(appItem(key, name, o));
        }
        if (items.isEmpty())
            continue;
        const auto kind = s.value("kind").toString();
        out.append(QVariantMap{{"title", s.value("title").toString()},
                               {"subtitle", s.value("subtitle").toString()},
                               {"kind", kind == QLatin1String("songs") || kind == QLatin1String("categories") ? kind : QStringLiteral("items")},
                               {"items", items}});
    }
    return out;
}

// One app mode call; a source without it answers {unsupported: true}.
QVariant appCall(const QString &key, const QString &method, const QJsonArray &args) {
    const auto plugin = requireSource(key);
    const auto name = sourceName(key);
    QJsonValue result;
    try {
        result = musicCall(plugin, method, args, 30000);
    } catch (const Error &e) {
        if (e.message().contains(QLatin1String("cannot do that")))
            return QVariantMap{{"unsupported", true}};
        ext::Manager::recordSourceResult(key, e.message());
        throw;
    }
    ext::Manager::recordSourceResult(key, {});
    if (method == QLatin1String("musicRadio")) {
        QVariantList songs;
        for (const auto &value : result.toArray()) {
            const auto o = value.toObject();
            if (!o.value("id").toVariant().toString().isEmpty() && !o.value("title").toString().isEmpty())
                songs.append(Music::songOfPlugin(key, name, o));
        }
        return songs;
    }
    const auto o = result.toObject();
    QVariantList tabs;
    for (const auto &t : o.value("tabs").toArray())
        tabs.append(QVariantMap{{"id", t.toObject().value("id").toVariant().toString()}, {"title", t.toObject().value("title").toString()}});
    QVariantList songs;
    for (const auto &value : o.value("songs").toArray()) {
        const auto s = value.toObject();
        if (!s.value("id").toVariant().toString().isEmpty() && !s.value("title").toString().isEmpty())
            songs.append(Music::songOfPlugin(key, name, s));
    }
    return QVariantMap{{"tabs", tabs},
                       {"tab", o.value("tab").toVariant().toString()},
                       {"kind", o.value("kind").toString()},
                       {"title", o.value("title").toString()},
                       {"subtitle", o.value("subtitle").toString()},
                       {"description", o.value("description").toString()},
                       {"cover", o.value("cover").toString()},
                       {"background", o.value("background").toString()},
                       {"radio", o.value("radio").toBool()},
                       {"songs", songs},
                       {"shelves", appShelves(key, name, o.value("shelves").toArray())}};
}
} // namespace

Task *Music::appHome(const QString &key, const QString &tab) {
    if (key == ytm::Key)
        return ytmHome(tab);
    return Task::run([key, tab]() -> QVariant {
        return appCall(key, QStringLiteral("musicHome"), {tab.isEmpty() ? QJsonValue() : QJsonValue(tab)});
    });
}

Task *Music::appOpen(const QVariantMap &item, const QString &tab) {
    const auto key = item.value("source").toString();
    if (key == ytm::Key)
        return ytmOpen(item);
    if (key == QLatin1String(":own"))
        return Task::run([id = item.value("id").toString()]() -> QVariant {
            const auto playlist = Playlists::read(id);
            const auto songs = playlist.value("songs").toList();
            return QVariantMap{{"kind", "playlist"}, {"title", playlist.value("title")}, {"subtitle", QString()}, {"description", QString()},
                               {"songs", songs}, {"shelves", QVariantList()}, {"tabs", QVariantList()}, {"radio", false}};
        });
    const auto raw = QJsonObject::fromVariantMap(item.value("raw").toMap());
    return Task::run([key, raw, tab]() -> QVariant {
        return appCall(key, QStringLiteral("musicOpen"), {raw, tab.isEmpty() ? QJsonValue() : QJsonValue(tab)});
    });
}

Task *Music::appRadio(const QVariantMap &song) {
    const auto key = song.value("source").toString();
    if (key == ytm::Key)
        return Task::run([raw = song.value("raw").toMap()]() -> QVariant { return ytm::radio(raw, {}).value("songs"); });
    const auto raw = QJsonObject::fromVariantMap(song.value("raw").toMap());
    return Task::run([key, raw]() -> QVariant { return appCall(key, QStringLiteral("musicRadio"), {raw}); });
}

Task *Music::streamOf(const QVariantMap &song, bool again) {
    if (song.value("source").toString() == QLatin1String(":soundcloud"))
        return Task::run([id = song.value("id").toString()]() -> QVariant { return soundcloud::stream(id); });
    if (song.value("source").toString() == ytm::Key)
        return Task::run([id = song.value("raw").toMap().value("videoId").toString(), again]() -> QVariant { return ytm::stream(id, again); });
    const auto key = song.value("source").toString();
    const auto raw = song.value("raw").toMap();
    return Task::run([key, raw]() -> QVariant {
        const auto result = musicCall(requireSource(key), QStringLiteral("streamOf"), {QJsonObject::fromVariantMap(raw)}, 30000);
        const auto o = result.isString() ? QJsonObject{{"url", result.toString()}} : result.toObject();
        const QUrl url(o.value("url").toString());
        if (!url.isValid() || (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http")))
            throw Error(QObject::tr("The extension gave no address to play this song from."));
        return QVariantMap{{"url", url.toString()}, {"headers", o.value("headers").toObject().toVariantMap()}};
    });
}


// YouTube Music ------------------------------------------------------------

namespace {
const QString kYtmSaved = QStringLiteral("music.ytmSaved");
const QString kYtmHistory = QStringLiteral("music.ytmHistory");
const QString kYtmSearches = QStringLiteral("music.ytmSearches");
const QString kPicks = QStringLiteral("music.picks");

QVariantList withoutId(QVariantList list, const QString &id) {
    list.removeIf([&](const QVariant &v) { return v.toMap().value("id").toString() == id; });
    return list;
}
} // namespace

Task *Music::ytmHome(const QString &tab, const QString &next) {
    return Task::run([tab, next]() -> QVariant { return ytm::home(tab, next); });
}

Task *Music::ytmExplore() {
    return Task::run([]() -> QVariant { return ytm::explore(); });
}

Task *Music::ytmOpen(const QVariantMap &item, const QString &next) {
    auto raw = item.value("raw").toMap();
    if (raw.value("kind").toString().isEmpty())
        raw.insert("kind", item.value("kind"));
    if (raw.value("title").toString().isEmpty())
        raw.insert("title", item.value("title"));
    return Task::run([raw, next]() -> QVariant { return ytm::open(raw, next); });
}

Task *Music::ytmSearch(const QString &query, const QString &filter, const QString &next) {
    const auto q = query.simplified().left(200);
    return Task::run([q, filter, next]() -> QVariant {
        if (q.isEmpty() && next.isEmpty())
            return QVariantMap{};
        return ytm::search(q, filter, next);
    });
}

Task *Music::ytmSuggest(const QString &query) {
    const auto q = query.simplified().left(200);
    return Task::run([q]() -> QVariant { return q.isEmpty() ? QVariantMap{} : ytm::suggest(q); });
}

Task *Music::ytmRadio(const QVariantMap &from, const QString &next) {
    return Task::run([from, next]() -> QVariant { return ytm::radio(from, next); });
}

Task *Music::ytmRelated(const QVariantMap &song) {
    return Task::run([id = song.value("raw").toMap().value("videoId").toString()]() -> QVariant {
        return id.isEmpty() ? QVariantMap{{"shelves", QVariantList()}} : ytm::related(id);
    });
}

QVariantList Music::ytmSaved() const {
    return Database::pref(kYtmSaved).toList();
}

bool Music::ytmIsSaved(const QString &id) const {
    const auto all = ytmSaved();
    return !id.isEmpty() && std::any_of(all.begin(), all.end(), [&](const QVariant &v) { return v.toMap().value("id").toString() == id; });
}

void Music::ytmSetSaved(const QVariantMap &item, bool saved) {
    const auto id = item.value("id").toString();
    if (id.isEmpty())
        return;
    auto all = withoutId(ytmSaved(), id);
    if (saved) {
        QVariantMap kept;
        for (const auto *key : {"kind", "id", "title", "subtitle", "cover", "round", "source", "sourceName", "raw"})
            kept.insert(QLatin1String(key), item.value(QLatin1String(key)));
        kept.insert("savedAt", QDateTime::currentMSecsSinceEpoch());
        all.prepend(kept);
    }
    Database::setPref(kYtmSaved, all);
    ++m_ytmRevision;
    emit ytmChanged();
}

void Music::played(const QVariantMap &song) {
    if (song.value("source").toString() == ytm::Key)
        ytmPlayed(song);
}

QVariantList Music::picks() const {
    return Database::pref(kPicks).toList();
}

void Music::notePick(const QVariantMap &item) {
    // An app's playlist, album or artist has no id of its own.
    auto id = item.value("id").toString();
    if (id.isEmpty() && !item.value("raw").toMap().isEmpty())
        id = item.value("source").toString() + QLatin1Char('|')
            + QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(item.value("raw").toMap())).toJson(QJsonDocument::Compact)).left(400);
    if (id.isEmpty() || item.value("title").toString().isEmpty())
        return;
    auto kept = item;
    for (const auto *key : {"stream", "headers", "queueIndex", "savedAt", "plays", "playedAt", "songs", "covers"})
        kept.remove(QLatin1String(key));
    kept.insert("id", id);
    auto all = withoutId(picks(), id);
    all.prepend(kept);
    while (all.size() > 16)
        all.removeLast();
    Database::setPref(kPicks, all);
}

void Music::forgetPick(const QString &id) {
    Database::setPref(kPicks, withoutId(picks(), id));
}

QVariantList Music::ytmHistory() const {
    return Database::pref(kYtmHistory).toList();
}

void Music::ytmPlayed(const QVariantMap &song) {
    const auto id = song.value("id").toString();
    if (id.isEmpty())
        return;
    auto all = ytmHistory();
    int plays = 0;
    for (const auto &v : all)
        if (v.toMap().value("id").toString() == id)
            plays = v.toMap().value("plays").toInt();
    all = withoutId(all, id);
    QVariantMap kept;
    for (const auto *key : {"kind", "id", "title", "artists", "artistLinks", "album", "albumId", "cover", "duration", "isVideo", "source", "sourceName", "raw"})
        kept.insert(QLatin1String(key), song.value(QLatin1String(key)));
    kept.insert("plays", plays + 1);
    kept.insert("playedAt", QDateTime::currentMSecsSinceEpoch());
    all.prepend(kept);
    while (all.size() > 300)
        all.removeLast();
    Database::setPref(kYtmHistory, all);
    ++m_ytmRevision;
    emit ytmChanged();
}

void Music::ytmForget(const QString &id) {
    Database::setPref(kYtmHistory, withoutId(ytmHistory(), id));
    ++m_ytmRevision;
    emit ytmChanged();
}

void Music::ytmClearHistory() {
    Database::setPref(kYtmHistory, QVariantList());
    ++m_ytmRevision;
    emit ytmChanged();
}

QStringList Music::ytmSearches() const {
    return Database::pref(kYtmSearches).toStringList();
}

void Music::ytmAddSearch(const QString &query) {
    const auto q = query.simplified().left(200);
    if (q.isEmpty())
        return;
    auto all = ytmSearches();
    all.removeIf([&](const QString &x) { return x.compare(q, Qt::CaseInsensitive) == 0; });
    all.prepend(q);
    while (all.size() > 12)
        all.removeLast();
    Database::setPref(kYtmSearches, all);
    ++m_ytmRevision;
    emit ytmChanged();
}

void Music::ytmClearSearches() {
    Database::setPref(kYtmSearches, QStringList());
    ++m_ytmRevision;
    emit ytmChanged();
}

} // namespace sc
