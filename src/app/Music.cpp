#include "Music.h"
#include "App.h"
#include "KeptSongs.h"
#include "Lyrics.h"
#include "Playlists.h"
#include "SoundCloud.h"
#include "YtMusic.h"

#include "core/Database.h"
#include "core/Http.h"
#include "extensions/Host.h"
#include "extensions/Manager.h"
#include "plugins/Runtime.h"
#include "sources/local/AudioTags.h"
#include "sources/local/BookFiles.h"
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
#include <QMutex>
#include <QRegularExpression>
#include <QRandomGenerator>
#include <QSet>
#include <QUrl>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <functional>

namespace sc {

namespace {

// Your files ---------------------------------------------------------------

const QString kLocalIndex = QStringLiteral("music|local-index");
// Raised when files are read better than before: known ones are read again.
constexpr int kReading = 2;

QString addressOf(const QString &path) {
    return path.startsWith(QLatin1String("content:")) ? path : QUrl::fromLocalFile(path).toString();
}

QString stampOf(const local::Entry &e) {
    return QStringLiteral("%1|%2").arg(e.size).arg(e.modified);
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

namespace {
const QString kYtmAccount = QStringLiteral("ytm.account");
const QString kYtmSaved = QStringLiteral("music.ytmSaved");
const QString kYtmOwed = QStringLiteral("ytm.owed");

QVariantList withoutId(QVariantList list, const QString &id);
const QString kLibrary = QStringLiteral("music.library");

ytm::Session sessionOf(const QVariantMap &kept) {
    return {kept.value("cookie").toString().toLatin1(), kept.value("visitor").toString(), kept.value("channel").toString(), kept.value("user").toString()};
}

QVariantMap personOf(const QVariantMap &kept) {
    if (kept.value("cookie").toString().isEmpty())
        return {};
    return {{"name", kept.value("name")}, {"handle", kept.value("handle")}, {"picture", kept.value("picture")}};
}
} // namespace

Music::Music(QObject *parent) : QObject(parent) {
    const auto kept = Database::pref(kYtmAccount).toMap();
    ytm::setSession(sessionOf(kept));
    m_ytmAccount = personOf(kept);
}

Task *Music::ytmSignIn(const ytm::Session &session) {
    auto *task = Task::run([session, before = sessionOf(Database::pref(kYtmAccount).toMap())]() -> QVariant {
        ytm::setSession(session);
        try {
            return ytm::account();
        } catch (...) {
            ytm::setSession(before);
            throw;
        }
    });
    connect(task, &Task::finished, this, [this, session](const QVariant &who) {
        auto kept = who.toMap();
        kept.insert("cookie", QString::fromLatin1(session.cookie));
        kept.insert("visitor", session.visitor);
        kept.insert("channel", session.channel);
        kept.insert("user", session.user);
        Database::setPref(kYtmAccount, kept);
        m_ytmAccount = personOf(kept);
        emit ytmAccountChanged();
        ytmPull(true);
    });
    return task;
}

void Music::ytmPull(bool now) {
    const auto at = QDateTime::currentMSecsSinceEpoch();
    if (!ytm::signedIn() || (!now && at - m_pulledAt < 30 * 60 * 1000))
        return;
    m_pulledAt = at;
    payYtm();
    auto *task = Task::run([]() -> QVariant { return ytm::library(); });
    task->setParent(this);
    connect(task, &Task::failed, this, [this, task] {
        m_pulledAt = 0;
        task->deleteLater();
    });
    connect(task, &Task::finished, this, [this, task, cookie = Database::pref(kYtmAccount).toMap().value("cookie")](const QVariant &result) {
        task->deleteLater();
        // Somebody else by now.
        if (Database::pref(kYtmAccount).toMap().value("cookie") != cookie)
            return;
        const auto theirs = result.toMap();
        // Taken out here, and the account not told of it yet.
        QSet<QString> gone;
        for (const auto &v : Database::pref(kYtmOwed).toList())
            if (!v.toMap().value("on").toBool())
                gone.insert(v.toMap().value("id").toString());
        // Added after what is here, in the account's order.
        const auto merge = [&gone](const QString &pref, const QVariantList &more) {
            auto all = Database::pref(pref).toList();
            QSet<QString> have;
            for (const auto &v : std::as_const(all))
                have.insert(v.toMap().value("id").toString());
            const auto before = all.size();
            for (const auto &v : more) {
                const auto id = v.toMap().value("id").toString();
                if (id.isEmpty() || have.contains(id) || gone.contains(id))
                    continue;
                have.insert(id);
                all.append(v);
            }
            if (all.size() == before)
                return false;
            Database::setPref(pref, all);
            return true;
        };
        if (merge(kLibrary, theirs.value("songs").toList())) {
            ++m_libraryRevision;
            emit libraryChanged();
        }
        if (merge(kYtmSaved, theirs.value("items").toList())) {
            ++m_ytmRevision;
            emit ytmChanged();
        }
    });
}

void Music::tellYtm(const QString &what, const QString &id, const QVariantMap &raw, bool on) {
    if (!ytm::signedIn())
        return;
    auto owed = withoutId(Database::pref(kYtmOwed).toList(), id);
    owed.append(QVariantMap{{"what", what}, {"id", id}, {"raw", raw}, {"on", on}, {"at", QDateTime::currentMSecsSinceEpoch()}});
    Database::setPref(kYtmOwed, owed);
    payYtm();
}

void Music::payYtm() {
    const auto owed = Database::pref(kYtmOwed).toList();
    if (m_paying || owed.isEmpty() || !ytm::signedIn())
        return;
    m_paying = true;
    // Told in order; the first that can't be leaves the rest for later.
    auto *task = Task::run([owed]() -> QVariant {
        QVariantList told;
        for (const auto &v : owed) {
            const auto one = v.toMap();
            const auto raw = one.value("raw").toMap();
            try {
                if (one.value("what") == QLatin1String("like"))
                    ytm::like(raw.value("videoId").toString(), one.value("on").toBool());
                else
                    ytm::keep(raw, one.value("on").toBool());
            } catch (const Error &e) {
                // (One the account will never take is not asked for again.)
                if (e.status() != 400 && e.status() != 404)
                    break;
            }
            told.append(one);
        }
        return told;
    });
    task->setParent(this);
    connect(task, &Task::finished, this, [this, task](const QVariant &result) {
        task->deleteLater();
        m_paying = false;
        auto left = Database::pref(kYtmOwed).toList();
        const auto told = result.toList();
        left.removeIf([&](const QVariant &v) {
            return std::any_of(told.cbegin(), told.cend(), [one = v.toMap()](const QVariant &t) {
                return t.toMap().value("id") == one.value("id") && t.toMap().value("at").toDouble() == one.value("at").toDouble();
            });
        });
        Database::setPref(kYtmOwed, left);
        // Changed again while it was told.
        if (!told.isEmpty() && !left.isEmpty())
            payYtm();
    });
    connect(task, &Task::failed, this, [this, task] {
        task->deleteLater();
        m_paying = false;
    });
}

void Music::ytmSignOut() {
    Database::setPref(kYtmAccount, QVariantMap());
    Database::setPref(kYtmOwed, QVariantList());
    ytm::setSession({});
    m_ytmAccount = {};
    emit ytmAccountChanged();
}

Music *Music::instance() {
    static auto *music = new Music();
    return music;
}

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
    if (song.value("source").toString() == ytm::Key)
        tellYtm(QStringLiteral("like"), id, song.value("raw").toMap(), saved);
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
        // What lies in a folder of audiobooks is no song.
        QSet<QString> books;
        for (const auto &folder : local::audiobookFolders())
            books.insert(local::placeKey(folder));
        // Folder by folder: the files' own pictures and lyrics sit beside them.
        QStringList pending = musicFolders();
        QSet<QString> seen;
        while (!pending.isEmpty() && songs.size() < 50000) {
            const auto dir = pending.takeFirst();
            if (seen.contains(dir) || books.contains(local::placeKey(dir)))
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
                else if (folderArt.isEmpty() && local::isFolderArt(e.name))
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
                if (e.size >= 0 && known.value("stamp").toString() == stamp && known.value("reading").toInt() == kReading) {
                    song = known.value("song").toObject().toVariantMap();
                } else {
                    const auto tags = local::readAudioTags(e.path, e.name, true);
                    song = songOfFile(e, folder, tags, local::saveArt(e.path, stamp, tags.art));
                }
                if (song.value("cover").toString().isEmpty())
                    song.insert("cover", folderArt);
                song.insert("lrc", lrcs.value(baseName(e.name).toLower()));
                index.insert(e.path, QJsonObject{{"stamp", stamp}, {"reading", kReading}, {"song", QJsonObject::fromVariantMap(song)}});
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

QVariantList Music::parseLrc(const QString &lrc) { return lyrics::fromLrc(lrc); }

Task *Music::lyrics(const QVariantMap &song, double duration) {
    if (const auto kept = KeptSongs::instance()->lyricsOf(song.value("id").toString()); !kept.isEmpty())
        return Task::resolved(kept);
    return Task::run([song, duration]() -> QVariant { return lyricsNow(song, duration); });
}

QVariantMap Music::lyricsNow(const QVariantMap &song, double duration) {
    auto found = lyricsAsFound(song, duration);
    if (auto lines = found.value("synced").toList(); !lines.isEmpty()) {
        lyrics::spell(lines);
        found.insert("synced", lines);
    }
    return found;
}

QVariantMap Music::lyricsAsFound(const QVariantMap &song, double duration) {
    if (song.value("source").toString() == QLatin1String(":soundcloud"))
        return {{"found", false}};
    if (song.value("source").toString() == ytm::Key) {
        const auto r = ytm::lyrics(song, duration);
        const auto words = r.value("lines").toList();
        const auto synced = words.isEmpty() ? parseLrc(r.value("lrc").toString()) : words;
        return {{"found", r.value("found").toBool()},
                {"synced", synced},
                {"plain", synced.isEmpty() ? r.value("plain").toString() : QString()},
                {"instrumental", r.value("instrumental").toBool()},
                {"credit", r.value("source").toString()}};
    }
    const auto file = song.value("file").toString();
    const auto lrc = song.value("lrc").toString();
    const auto source = song.value("source").toString();
    const auto raw = song.value("raw").toMap();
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
            // Looked up by its name, as YouTube Music's are.
            const auto artists = song.value("artists").toStringList();
            const auto title = song.value("title").toString(), artist = artists.isEmpty() ? QString() : artists.first();
            const double length = duration > 0 ? duration : song.value("duration").toDouble();
            if (!title.isEmpty() && !artist.isEmpty() && length > 0) {
                if (const auto words = lyrics::wordByWord(title, artist, length); !words.isEmpty())
                    return QVariantMap{{"found", true}, {"synced", words.value("lines")}, {"credit", words.value("credit")}};
                try {
                    const auto r = lyrics::lrclib(title, artist, song.value("album").toString(), length);
                    const auto synced = parseLrc(r.value("lrc").toString());
                    if (!r.isEmpty())
                        return QVariantMap{{"found", true}, {"synced", synced}, {"plain", synced.isEmpty() ? r.value("plain").toString() : QString()},
                                           {"instrumental", r.value("instrumental").toBool()}, {"credit", r.value("source").toString()}};
                } catch (const Error &) {
                }
            }
        }
    }
    return QVariantMap{{"found", false}};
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
        ext::Manager::recordSourceResult(key, e.message(), method);
        throw;
    }
    ext::Manager::recordSourceResult(key, {}, method);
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
        // (A song without a radio says nothing about the source.)
        if (method != QLatin1String("musicRadio"))
            ext::Manager::recordSourceResult(key, e.message(), method);
        throw;
    }
    ext::Manager::recordSourceResult(key, {}, method);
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

// Songs to go on with after one of an app source: the source's own radio
// from it and, where that has few or none, more by its artist.
QVariantList alike(const QVariantMap &song) {
    const auto key = song.value("source").toString(), title = song.value("title").toString();
    QVariantList out;
    QSet<QString> seen{song.value("id").toString()};
    const auto take = [&](const std::function<QVariantList()> &ask) {
        try {
            for (const auto &v : ask()) {
                const auto it = v.toMap();
                const auto id = it.value("id").toString();
                // (Another upload of it is the same song.)
                if (seen.contains(id) || it.value("title").toString().compare(title, Qt::CaseInsensitive) == 0)
                    continue;
                seen.insert(id);
                out.append(v);
            }
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
        }
    };
    if (const auto raw = song.value("raw").toMap(); !raw.isEmpty())
        take([&] { return appCall(key, QStringLiteral("musicRadio"), {QJsonObject::fromVariantMap(raw)}).toList(); });
    if (const auto artist = song.value("artists").toStringList().value(0); out.size() < 6 && !artist.isEmpty())
        take([&] { return pluginSongs(key, QStringLiteral("searchSongs"), {artist, 1}); });
    return out;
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
    return Task::run([song]() -> QVariant { return alike(song); });
}

Task *Music::streamOf(const QVariantMap &song, bool again) {
    // (Not one that is done already: who asks waits for it to say so.)
    if (const auto kept = KeptSongs::instance()->streamOf(song.value("id").toString()); !again && !kept.isEmpty())
        return Task::run([kept]() -> QVariant { return kept; });
    return Task::run([song, again]() -> QVariant { return streamNow(song, again); });
}

QVariantMap Music::streamNow(const QVariantMap &song, bool again) {
    const auto key = song.value("source").toString();
    const auto raw = song.value("raw").toMap();
    if (key == QLatin1String(":soundcloud"))
        return soundcloud::stream(song.value("id").toString());
    if (key == ytm::Key)
        return ytm::stream(raw.value("videoId").toString(), again);
    const auto method = QStringLiteral("streamOf");
    const auto plugin = requireSource(key);
    QJsonValue result;
    try {
        result = musicCall(plugin, method, {QJsonObject::fromVariantMap(raw)}, 30000);
    } catch (const Error &e) {
        if (e.status() != 499)
            ext::Manager::recordSourceResult(key, e.message(), method);
        throw;
    }
    ext::Manager::recordSourceResult(key, {}, method);
    const auto o = result.isString() ? QJsonObject{{"url", result.toString()}} : result.toObject();
    const QUrl url(o.value("url").toString());
    if (!url.isValid() || (url.scheme() != QLatin1String("https") && url.scheme() != QLatin1String("http")))
        throw Error(QObject::tr("The extension gave no address to play this song from."));
    return {{"url", url.toString()}, {"headers", o.value("headers").toObject().toVariantMap()}};
}


// YouTube Music ------------------------------------------------------------

namespace {
const QString kYtmHistory = QStringLiteral("music.ytmHistory");
const QString kYtmSearches = QStringLiteral("music.ytmSearches");
const QString kYtmMine = QStringLiteral("music.ytmMine");
// The songs of the other sources played last, whole, and what came of them.
const QString kHeard = QStringLiteral("music.heard");
const QString kMine = QStringLiteral("music.mine");
const QString kPicks = QStringLiteral("music.picks");
const QString kQueue = QStringLiteral("music.queue");
const QString kQueuePlace = QStringLiteral("music.queueAt");

QVariantList withoutId(QVariantList list, const QString &id) {
    list.removeIf([&](const QVariant &v) { return v.toMap().value("id").toString() == id; });
    return list;
}

// How much each song was listened to lately, in seconds: a day counts half
// as much every two weeks, and one that was skipped hardly at all.
struct Listened {
    double seconds = 0;
    QString title, artist, cover;
    int daysAgo = 90;
};
QHash<QString, Listened> listenedLately() {
    QHash<QString, Listened> out;
    const auto today = QDate::currentDate();
    for (const auto &value : Database::query(QStringLiteral("SELECT song, day, title, artist, cover, SUM(seconds) AS seconds FROM music_plays "
                                                            "WHERE day >= ? GROUP BY song, day ORDER BY day"),
                                             {today.addDays(-90).toString(Qt::ISODate)})) {
        const auto row = value.toMap();
        auto &song = out[row.value("song").toString()];
        const auto days = QDate::fromString(row.value("day").toString(), Qt::ISODate).daysTo(today);
        song.seconds += row.value("seconds").toDouble() * std::exp2(-double(std::max<qint64>(0, days)) / 14.0);
        song.title = row.value("title").toString();
        song.artist = row.value("artist").toString();
        song.cover = row.value("cover").toString();
        song.daysAgo = std::max(0, int(days));
    }
    return out;
}
// (About a song's length: one heard through weighs one.)
constexpr double kSong = 200;
// A heart is as good as three plays, for a while.
double heartOf(const QVariantMap &song) {
    const auto at = song.value("savedAt").toLongLong();
    return at > 0 ? 3 * std::exp2(-double(QDateTime::currentMSecsSinceEpoch() - at) / (60.0 * 864e5)) : 0;
}
// Heard, or skipped, in the last two weeks: nothing to suggest.
constexpr int kFresh = 14;
QSet<QString> heardLately(const QHash<QString, Listened> &lately) {
    QSet<QString> out;
    for (auto it = lately.cbegin(); it != lately.cend(); ++it)
        if (it->daysAgo < kFresh)
            out.insert(it.key());
    return out;
}
// The shelves of songs without those. (Few left: as it was.)
QVariantMap without(QVariantMap answer, const QSet<QString> &heard) {
    auto shelves = answer.value("shelves").toList();
    for (auto &value : shelves) {
        auto shelf = value.toMap();
        if (shelf.value("kind") != QLatin1String("songs"))
            continue;
        auto items = shelf.value("items").toList();
        items.removeIf([&](const QVariant &song) { return heard.contains(song.toMap().value("id").toString()); });
        if (items.size() < 4)
            continue;
        shelf.insert("items", items);
        value = shelf;
    }
    answer.insert("shelves", shelves);
    return answer;
}

// Suggestions as they are kept ({shelves, at}), and whether it is time for
// newer ones: after six hours, or half an hour once something was played.
QVariantMap withAge(QVariantMap kept, qint64 played) {
    const auto at = kept.value("at").toLongLong(), age = QDateTime::currentMSecsSinceEpoch() - at;
    kept.insert("stale", kept.value("shelves").toList().isEmpty() || age > 6 * 36e5 || (age > 18e5 && played > at));
    return kept;
}

// The best of them, no two by the same artist: three songs of one say the
// same three times.
struct Weighed {
    double sum = 0;
    QVariantMap what;
};
QVariantList bestOf(QList<Weighed> all, int most) {
    std::sort(all.begin(), all.end(), [](const Weighed &a, const Weighed &b) { return a.sum > b.sum; });
    QVariantList out;
    QSet<QString> artists;
    for (const auto &w : std::as_const(all)) {
        const auto artist = w.what.value("artists").toStringList().value(0).toLower();
        if (out.size() == most || (!artist.isEmpty() && artists.contains(artist)))
            continue;
        artists.insert(artist);
        out.append(w.what);
    }
    return out;
}
} // namespace

Task *Music::ytmHome(const QString &tab, const QString &next) {
    return Task::run([tab, next]() -> QVariant { return ytm::home(tab, next); });
}

Task *Music::ytmMine() const {
    const auto now = QDateTime::currentMSecsSinceEpoch();
    QHash<QString, Weighed> artists;
    QList<Weighed> songs;
    const auto lately = listenedLately();
    for (const auto &v : ytmHistory()) {
        const auto song = v.toMap();
        // (Played before that was counted, or without being counted: its
        // plays say it.)
        const auto heard = lately.constFind(song.value("id").toString());
        const double weight = heard != lately.cend() ? heard->seconds / kSong
            : std::max(1, song.value("plays").toInt()) * std::exp2(-double(now - song.value("playedAt").toLongLong()) / (14.0 * 864e5));
        songs.append({weight, song});
        for (const auto &a : song.value("artistLinks").toList()) {
            const auto artist = a.toMap();
            if (const auto id = artist.value("id").toString(); !id.isEmpty()) {
                artists[id].sum += weight;
                artists[id].what = artist;
            }
        }
    }
    // Artists kept in the library count too.
    for (const auto &v : ytmSaved()) {
        const auto item = v.toMap();
        const auto id = item.value("raw").toMap().value("browseId").toString();
        if (item.value("kind") != QLatin1String("artist") || id.isEmpty())
            continue;
        artists[id].sum += 3;
        artists[id].what = {{"name", item.value("title")}, {"id", id}};
    }
    return Task::run([songs = bestOf(songs, 3), artists = bestOf(artists.values(), 6), heard = heardLately(lately)]() -> QVariant {
        auto out = without(ytm::mine(songs, artists, [&](const QVariantMap &some) { Task::report(without(some, heard)); }), heard);
        out.insert("at", QDateTime::currentMSecsSinceEpoch());
        if (!out.value("shelves").toList().isEmpty())
            Database::setPref(kYtmMine, out);
        return out;
    });
}

QVariantMap Music::ytmMineKept() const {
    return withAge(Database::pref(kYtmMine).toMap(), ytmHistory().value(0).toMap().value("playedAt").toLongLong());
}

QVariantMap Music::mineKept(const QString &from) const {
    qint64 played = 0;
    for (const auto &v : Database::pref(kHeard).toList())
        if (const auto song = v.toMap(); from == QLatin1String("all") || song.value("source").toString() == from) {
            played = song.value("playedAt").toLongLong();
            break;
        }
    return withAge(Database::pref(kMine).toMap().value(from).toMap(), played);
}

Task *Music::mine(const QString &from) {
    QHash<QString, QString> names;
    for (const auto &e : musicEntries())
        if (e.enabled && e.blocked.isEmpty() && (from == QLatin1String("all") || e.key == from))
            names.insert(e.key, e.name);
    return Task::run([from, names]() -> QVariant {
        QHash<QString, QVariantMap> whole;
        for (const auto &v : Database::pref(kHeard).toList())
            whole.insert(v.toMap().value("id").toString(), v.toMap());
        QList<Weighed> songs;
        const auto lately = listenedLately();
        // Those with a heart count too, played lately or not.
        QHash<QString, double> hearts;
        for (const auto &v : Database::pref(kLibrary).toList()) {
            const auto song = v.toMap();
            const auto id = song.value("id").toString();
            if (!names.contains(song.value("source").toString()))
                continue;
            hearts.insert(id, heartOf(song));
            if (!lately.contains(id))
                songs.append({hearts.value(id) * kSong, song});
        }
        for (auto it = lately.cbegin(); it != lately.cend(); ++it) {
            const auto key = it.key().section(QLatin1Char('|'), 0, 0);
            // Half a minute of it at least: not one that was skipped.
            if (!names.contains(key) || it->seconds < 30)
                continue;
            auto song = whole.value(it.key());
            if (song.isEmpty())
                song = {{"id", it.key()}, {"title", it->title}, {"artists", it->artist.split(QStringLiteral(", "), Qt::SkipEmptyParts)},
                        {"cover", it->cover}, {"source", key}};
            songs.append({it->seconds + hearts.value(it.key()) * kSong, song});
        }
        QVariantList shelves;
        const auto told = [&] { return QVariantMap{{"shelves", shelves}, {"at", QDateTime::currentMSecsSinceEpoch()}}; };
        const auto heard = heardLately(lately);
        QSet<QString> seen;
        for (const auto &value : bestOf(songs, 3)) {
            if (CancelScope::cancelled())
                throw Error(QStringLiteral("Cancelled"), 499);
            const auto song = value.toMap();
            seen.insert(song.value("id").toString());
            QVariantList items, again;
            for (const auto &v : alike(song)) {
                const auto id = v.toMap().value("id").toString();
                if (items.size() == 24 || seen.contains(id))
                    continue;
                seen.insert(id);
                (heard.contains(id) ? again : items).append(v);
            }
            // (Few that are new: those heard lately after them.)
            if (items.size() < 4)
                items += again;
            if (items.size() < 4)
                continue;
            shelves.append(QVariantMap{{"title", QObject::tr("Because you played %1").arg(song.value("title").toString())}, {"subtitle", QString()}, {"kind", QStringLiteral("songs")},
                                       {"items", items}, {"wide", false}, {"more", QVariant()}});
            Task::report(told());
        }
        auto out = told();
        if (songs.isEmpty())
            return out;
        // (Those of sources long gone make room. None answered: what there
        // was stays, asked for again in ten minutes.)
        auto kept = Database::pref(kMine).toMap();
        if (kept.size() >= 6 && !kept.contains(from))
            kept.clear();
        if (shelves.isEmpty()) {
            out.insert("shelves", kept.value(from).toMap().value("shelves"));
            out.insert("at", out.value("at").toLongLong() - 350 * 60000);
        }
        kept.insert(from, out);
        Database::setPref(kMine, kept);
        return out;
    });
}

Task *Music::ytmExplore() {
    return Task::run([]() -> QVariant { return ytm::explore(); });
}

Task *Music::ytmVideo(const QVariantMap &song) {
    return Task::run([song]() -> QVariant { return ytm::video(song); });
}

Task *Music::ytmOpen(const QVariantMap &item, const QString &next) {
    auto raw = item.value("raw").toMap();
    if (raw.value("kind").toString().isEmpty())
        raw.insert("kind", item.value("kind"));
    if (raw.value("title").toString().isEmpty())
        raw.insert("title", item.value("title"));
    // The charts' country is the one picked last.
    if (raw.value("country").toString().isEmpty())
        raw.insert("country", Database::pref(QStringLiteral("setting.ytmCharts")));
    return Task::run([raw, next]() -> QVariant { return ytm::open(raw, next); });
}

Task *Music::playlistFrom(const QString &link) {
    return Task::run([link = link.trimmed()]() -> QVariant {
        static const Headers page{{"User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"},
                                  {"Accept-Language", "en"}};
        QUrl url(link);
        const auto on = [&](const char *site) {
            const auto host = url.host().toLower(), name = QString::fromLatin1(site);
            return host == name || host.endsWith(QLatin1Char('.') + name);
        };
        const auto ask = [&](const QUrl &from) {
            const auto answer = Http::get(from, page, 20000);
            if (!answer.ok())
                throw Error(answer.status == 404 ? QObject::tr("That playlist is private or gone.") : QObject::tr("The playlist could not be read (error %1).").arg(answer.status));
            return answer;
        };
        // A short link says where it leads.
        if (on("spotify.link") || on("link.deezer.com") || on("deezer.page.link") || on("spotify.app.link"))
            url = ask(url).finalUrl;
        static const QRegularExpression spotify(QStringLiteral("/(playlist|album)/([A-Za-z0-9]+)")), deezer(QStringLiteral("/(playlist|album)/(\\d+)"));
        QVariantMap found;
        bool cut = false;
        if (const auto m = spotify.match(url.path()); on("open.spotify.com") && m.hasMatch()) {
            found = Playlists::fromSpotify(ask(QUrl(QStringLiteral("https://open.spotify.com/embed/%1/%2").arg(m.captured(1), m.captured(2)))).text());
            // The page shows a hundred at most.
            cut = m.captured(1) == QLatin1String("playlist") && found.value("songs").toList().size() == 100;
        } else if (const auto d = deezer.match(url.path()); on("deezer.com") && d.hasMatch()) {
            const auto address = QStringLiteral("https://api.deezer.com/%1/%2").arg(d.captured(1), d.captured(2));
            const auto answer = ask(QUrl(address)).json().object();
            if (answer.contains(QLatin1String("error")))
                throw Error(QObject::tr("That playlist is private or gone."));
            found = Playlists::fromDeezer(answer);
            auto songs = found.value("songs").toList();
            const int all = std::min(answer.value(QLatin1String("nb_tracks")).toInt(), 5000);
            while (songs.size() < all) {
                const auto more = Playlists::fromDeezer(ask(QUrl(QStringLiteral("%1/tracks?limit=100&index=%2").arg(address).arg(songs.size()))).json().object())
                                      .value("songs").toList();
                if (more.isEmpty())
                    break;
                songs += more;
            }
            found.insert("songs", songs);
        } else if (on("music.apple.com")) {
            found = Playlists::fromAppleMusic(ask(url).text());
        } else if (const auto list = QUrlQuery(url).queryItemValue(QStringLiteral("list")); (on("youtube.com") || on("youtu.be")) && !list.isEmpty()) {
            const QVariantMap raw{{"browseId", QString(QStringLiteral("VL") + list)}, {"kind", QStringLiteral("playlist")}};
            found = ytm::open(raw, {});
            auto songs = found.value("songs").toList();
            auto next = found.value("next").toString();
            for (int pages = 0; !next.isEmpty() && pages < 50; ++pages) {
                const auto more = ytm::open(raw, next);
                songs += more.value("songs").toList();
                next = more.value("next").toString();
            }
            found.insert("songs", songs);
        } else {
            throw Error(QObject::tr("Playlists can come from YouTube, Spotify, Apple Music and Deezer."));
        }
        const auto songs = found.value("songs").toList();
        if (songs.isEmpty())
            throw Error(QObject::tr("That playlist is private or gone."));
        auto title = found.value("title").toString().simplified().left(100);
        if (title.isEmpty())
            title = QStringLiteral("Playlist");
        auto *lists = Playlists::instance();
        QString id;
        QMetaObject::invokeMethod(lists, [&] { id = lists->make(title, songs); }, Qt::BlockingQueuedConnection);
        return QVariantMap{{"id", id}, {"title", title}, {"count", songs.size()}, {"cut", cut}};
    });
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
    auto raw = item.value("raw").toMap();
    raw.insert("kind", item.value("kind"));
    tellYtm(QStringLiteral("keep"), id, raw, saved);
}

void Music::played(const QVariantMap &song) {
    if (App::instance()->incognito())
        return;
    const auto source = song.value("source").toString(), id = song.value("id").toString();
    if (source != ytm::Key) {
        // Kept whole, for a radio from it (mine). SoundCloud's own site has
        // its history itself.
        if (source.isEmpty() || source.startsWith(QLatin1Char(':')) || id.isEmpty())
            return;
        QVariantMap kept;
        for (const auto *key : {"id", "title", "artists", "cover", "duration", "source", "sourceName", "raw"})
            kept.insert(QLatin1String(key), song.value(QLatin1String(key)));
        kept.insert("playedAt", QDateTime::currentMSecsSinceEpoch());
        auto all = withoutId(Database::pref(kHeard).toList(), id);
        all.prepend(kept);
        while (all.size() > 80)
            all.removeLast();
        Database::setPref(kHeard, all);
        return;
    }
    ytmPlayed(song);
    if (!ytm::signedIn() || !Database::pref(QStringLiteral("setting.ytmHistory"), true).toBool())
        return;
    runInBackground([video = song.value("raw").toMap().value("videoId").toString()] {
        try {
            ytm::remember(video);
        } catch (const Error &) {
        }
    });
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

Task *Music::keptQueue() const {
    return Task::run([]() -> QVariant {
        auto out = Database::pref(kQueue).toMap();
        if (!out.isEmpty())
            out.insert(Database::pref(kQueuePlace).toMap());
        return out;
    });
}

void Music::keepQueue(const QVariantMap &queue) {
    // In the background, the latest only: a long queue takes a moment.
    static std::atomic<int> turn = 0;
    runInBackground([queue, mine = ++turn] {
        static QMutex one;
        const QMutexLocker lock(&one);
        if (mine != turn)
            return;
        auto kept = queue;
        auto songs = kept.value("songs").toList();
        for (auto &value : songs) {
            auto song = value.toMap();
            // (An address found for this run is no good in the next.)
            for (const auto *key : {"stream", "headers", "queueIndex", "savedAt", "plays", "playedAt"})
                song.remove(QLatin1String(key));
            value = song;
        }
        kept.insert("songs", songs);
        try {
            Database::setPref(kQueue, songs.isEmpty() ? QVariant() : QVariant(kept));
        } catch (const Error &) {
        }
    });
}

void Music::keepQueuePlace(int index, const QString &id, double at) {
    Database::setPref(kQueuePlace, QVariantMap{{"index", index}, {"id", id}, {"at", at}});
}

QVariantMap Music::taste() const {
    QHash<QString, double> sums;
    QVariantMap heard;
    const auto lately = listenedLately();
    for (auto it = lately.cbegin(); it != lately.cend(); ++it) {
        if (it->daysAgo < kFresh)
            heard.insert(it.key(), it->daysAgo);
        if (it->seconds >= 30)
            for (const auto &artist : it->artist.split(QStringLiteral(", "), Qt::SkipEmptyParts))
                sums[artist.toLower()] += it->seconds / kSong;
    }
    for (const auto &v : library())
        for (const auto &artist : v.toMap().value("artists").toStringList())
            sums[artist.toLower()] += heartOf(v.toMap());
    double most = 0;
    for (const auto sum : std::as_const(sums))
        most = std::max(most, sum);
    QVariantMap artists;
    for (auto it = sums.cbegin(); most > 0 && it != sums.cend(); ++it)
        artists.insert(it.key(), std::sqrt(it.value() / most));
    return {{"artists", artists}, {"heard", heard}};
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
