#include "Playlists.h"

#include "core/Database.h"
#include "core/Http.h"

#include <QObject>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QHash>
#include <QJsonDocument>
#include <QMutex>
#include <QRegularExpression>
#include <QSet>
#include <QUuid>

#include <algorithm>

namespace sc {

namespace {

constexpr qint64 kGoneLifetime = 180 * 86400;

QVariantMap songKept(QVariantMap song) {
    for (const auto *key : {"stream", "headers", "queueIndex", "savedAt", "plays", "playedAt"})
        song.remove(QLatin1String(key));
    // Nothing kept for what says nothing.
    for (auto it = song.begin(); it != song.end();) {
        const auto &v = it.value();
        const bool empty = !v.isValid() || (v.typeId() == QMetaType::QString && v.toString().isEmpty()) ||
                           (v.typeId() == QMetaType::QVariantList && v.toList().isEmpty());
        it = empty ? song.erase(it) : std::next(it);
    }
    return song;
}

bool allowed(const QVariantMap &song) {
    return !song.value("id").toString().isEmpty() && song.value("source").toString() != QLatin1String(":soundcloud");
}

QVariantList songsOf(const QVariant &json) {
    return QJsonDocument::fromJson(json.toByteArray()).array().toVariantList();
}

QString jsonOf(const QVariantList &songs) {
    return QString::fromUtf8(QJsonDocument(QJsonArray::fromVariantList(songs)).toJson(QJsonDocument::Compact));
}

QString idOf(const QVariant &song) { return song.toMap().value("id").toString(); }

// A file of the user's is known by where it is; elsewhere by a mark of that.
QString shared(const QString &id) {
    if (!id.startsWith(QLatin1String("local:")) || id.startsWith(QLatin1String("local:#")))
        return id;
    return QStringLiteral("local:#") + QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

double secondsIn(const QVariantList &songs) {
    double out = 0;
    for (const auto &s : songs)
        out += s.toMap().value("duration").toDouble();
    return out;
}

// Songs as Q_INVOKABLE hands them over: only those a playlist may hold,
// each once.
QVariantList taken(const QVariantList &songs, QSet<QString> have = {}) {
    QVariantList out;
    for (const auto &v : songs) {
        const auto song = v.toMap();
        const auto id = song.value("id").toString();
        if (!allowed(song) || have.contains(id))
            continue;
        have.insert(id);
        out.append(songKept(song));
    }
    return out;
}

// What the texts say, so that one of thousands of songs isn't read again at
// every look: a little of each list, and the songs of the last one looked at.
// Each goes by its text, so whoever changes that needs to tell nobody.
struct Text {
    qsizetype size = -1;
    quint64 mark = 0;
    Text() = default;
    explicit Text(const QString &t) : size(t.size()), mark(quint64(qHash(t, 1)) ^ (quint64(qHash(t, 2)) << 32)) {}
    bool operator==(const Text &) const = default;
};
struct Glance {
    Text text;
    qsizetype count = 0;
    double seconds = 0;
    QStringList covers;
};
QMutex looks;
QHash<QString, Glance> glances;
struct {
    QString id;
    Text text;
    QVariantList songs;
} last;

QVariantList songsIn(const QString &id, const QString &text) {
    const Text now(text);
    {
        const QMutexLocker lock(&looks);
        if (last.id == id && last.text == now)
            return last.songs;
    }
    const auto songs = songsOf(text);
    const QMutexLocker lock(&looks);
    last = {id, now, songs};
    return songs;
}

Glance glanceAt(const QString &id, const QString &text) {
    const Text now(text);
    {
        const QMutexLocker lock(&looks);
        if (const auto it = glances.constFind(id); it != glances.cend() && it->text == now)
            return *it;
    }
    const auto songs = songsIn(id, text);
    Glance out{now, songs.size(), secondsIn(songs), {}};
    for (const auto &s : songs) {
        const auto cover = s.toMap().value("cover").toString();
        if (!cover.isEmpty() && !out.covers.contains(cover))
            out.covers.append(cover);
        if (out.covers.size() == 4)
            break;
    }
    const QMutexLocker lock(&looks);
    glances.insert(id, out);
    return out;
}

// `read`: the songs are as load() gives them.
void store(const QString &id, const QVariantList &songs, bool read = false) {
    const auto text = jsonOf(songs);
    if (read) {
        const QMutexLocker lock(&looks);
        last = {id, Text(text), songs};
    }
    Database::query(QStringLiteral("UPDATE playlists SET songs = ?, changed_at = ? WHERE id = ?"), {text, Database::now(), id});
}

QVariantList load(const QString &id) {
    return songsIn(id, Database::scalar(QStringLiteral("SELECT songs FROM playlists WHERE id = ? AND removed = 0"), {id}).toString());
}

// A song only its name is known of: found on a source when it plays.
QVariantMap wanted(const QString &title, const QStringList &artists, const QString &album, double duration) {
    const auto key = (title + QLatin1Char('|') + artists.join(QLatin1Char(','))).toLower().simplified();
    return songKept({{"id", QString(QStringLiteral("find:") + QString::fromLatin1(QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha1).toHex().left(16)))},
                     {"title", title},
                     {"artists", artists},
                     {"album", album},
                     {"duration", duration},
                     {"source", QStringLiteral(":find")}});
}

QStringList splitArtists(const QString &text) {
    QStringList out;
    static const QRegularExpression between(QStringLiteral("\\s*[;,]\\s*"));
    for (const auto &a : text.split(between, Qt::SkipEmptyParts))
        out.append(a.trimmed());
    return out;
}

QString cell(QString text) {
    static const QRegularExpression special(QStringLiteral("[\",\\r\\n]"));
    if (!text.contains(special))
        return text;
    return QLatin1Char('"') + text.replace(QLatin1Char('"'), QStringLiteral("\"\"")) + QLatin1Char('"');
}

QList<QStringList> rowsOf(const QString &text, QChar separator) {
    QList<QStringList> rows;
    QStringList row;
    QString field;
    bool quoted = false;
    for (qsizetype i = 0; i < text.size(); ++i) {
        const auto c = text.at(i);
        if (quoted) {
            if (c != QLatin1Char('"'))
                field += c;
            else if (i + 1 < text.size() && text.at(i + 1) == QLatin1Char('"')) {
                field += c;
                ++i;
            } else
                quoted = false;
        } else if (c == QLatin1Char('"') && field.isEmpty())
            quoted = true;
        else if (c == separator) {
            row.append(field);
            field.clear();
        } else if (c == QLatin1Char('\n')) {
            if (field.endsWith(QLatin1Char('\r')))
                field.chop(1);
            row.append(field);
            field.clear();
            if (row.size() > 1 || !row.first().trimmed().isEmpty())
                rows.append(row);
            row.clear();
        } else
            field += c;
    }
    if (!field.isEmpty() || !row.isEmpty()) {
        row.append(field);
        rows.append(row);
    }
    return rows;
}

} // namespace

Playlists::Playlists(QObject *parent) : QObject(parent) {
    Database::query(QStringLiteral("DELETE FROM playlists WHERE removed = 1 AND changed_at < ?"), {Database::now() - kGoneLifetime});
}

Playlists *Playlists::instance() {
    static auto *playlists = new Playlists();
    return playlists;
}

void Playlists::touched() {
    ++m_revision;
    emit changed();
}

QVariantList Playlists::all() const {
    QVariantList out;
    for (const auto &value : Database::query(QStringLiteral("SELECT id, title, songs, changed_at FROM playlists WHERE removed = 0 ORDER BY changed_at DESC, rowid DESC"))) {
        const auto row = value.toMap();
        const auto glance = glanceAt(row.value("id").toString(), row.value("songs").toString());
        out.append(QVariantMap{{"id", row.value("id")},
                               {"title", row.value("title")},
                               {"count", glance.count},
                               {"seconds", glance.seconds},
                               {"cover", glance.covers.value(0)},
                               {"covers", glance.covers},
                               {"changed", row.value("changed_at")}});
    }
    return out;
}

QVariantMap Playlists::read(const QString &id) {
    const auto rows = Database::query(QStringLiteral("SELECT title, songs FROM playlists WHERE id = ? AND removed = 0"), {id});
    if (rows.isEmpty())
        return {};
    const auto songs = songsIn(id, rows.first().toMap().value("songs").toString());
    return {{"id", id}, {"title", rows.first().toMap().value("title")}, {"songs", songs}, {"seconds", secondsIn(songs)}};
}

int Playlists::foundAgain(const QString &songId, const QVariantMap &song) {
    if (!allowed(song))
        return 0;
    int out = 0;
    for (const auto &value : Database::query(QStringLiteral("SELECT id, songs FROM playlists WHERE removed = 0"))) {
        auto songs = songsOf(value.toMap().value("songs"));
        bool here = false;
        for (auto &s : songs)
            if (idOf(s) == songId) {
                s = songKept(song);
                here = true;
            }
        if (!here)
            continue;
        store(value.toMap().value("id").toString(), songs);
        ++out;
    }
    if (out)
        touched();
    return out;
}

QString Playlists::make(const QString &title, const QVariantList &songs) {
    const auto name = title.simplified().left(100);
    if (name.isEmpty())
        return {};
    const auto id = QUuid::createUuid().toString(QUuid::WithoutBraces);
    const auto now = Database::now();
    Database::query(QStringLiteral("INSERT INTO playlists(id, title, songs, created_at, changed_at) VALUES(?, ?, ?, ?, ?)"),
                    {id, name, jsonOf(taken(songs)), now, now});
    touched();
    return id;
}

int Playlists::add(const QString &id, const QVariantList &songs) {
    auto all = load(id);
    QSet<QString> have;
    for (const auto &s : all)
        have.insert(idOf(s));
    const auto fresh = taken(songs, have);
    if (fresh.isEmpty())
        return 0;
    store(id, all + songsOf(jsonOf(fresh)), true);
    touched();
    return int(fresh.size());
}

bool Playlists::has(const QString &id, const QString &songId) const {
    const auto all = load(id);
    return std::any_of(all.begin(), all.end(), [&](const QVariant &s) { return idOf(s) == songId; });
}

void Playlists::remove(const QString &id, const QString &songId) {
    auto all = load(id);
    if (!all.removeIf([&](const QVariant &s) { return idOf(s) == songId; }))
        return;
    store(id, all, true);
    touched();
}

void Playlists::move(const QString &id, int from, int to) {
    auto all = load(id);
    if (from == to || from < 0 || to < 0 || from >= all.size() || to >= all.size())
        return;
    all.move(from, to);
    store(id, all, true);
    touched();
}

void Playlists::rename(const QString &id, const QString &title) {
    const auto name = title.simplified().left(100);
    if (name.isEmpty())
        return;
    Database::query(QStringLiteral("UPDATE playlists SET title = ?, changed_at = ? WHERE id = ?"), {name, Database::now(), id});
    touched();
}

void Playlists::setSongs(const QString &id, const QVariantList &songs) {
    store(id, taken(songs));
    touched();
}

void Playlists::drop(const QString &id) {
    Database::query(QStringLiteral("UPDATE playlists SET removed = 1, changed_at = ? WHERE id = ?"), {Database::now(), id});
    touched();
}

void Playlists::putBack(const QString &id) {
    // Later than its removal, so other devices take it back too.
    Database::query(QStringLiteral("UPDATE playlists SET removed = 0, changed_at = MAX(?, changed_at + 1) WHERE id = ?"), {Database::now(), id});
    touched();
}

// ------------------------------------------------------------------- files

QByteArray Playlists::toCsv(const QVariantList &songs) {
    // The last column is the song as this app keeps it, so a playlist read
    // back plays from the same places. Where a file is stays out of it.
    QString out = QStringLiteral("Title,Artist,Album,Duration,SCANCORE\r\n");
    for (const auto &v : songs) {
        auto song = v.toMap();
        const auto artists = song.value("artists").toStringList().join(QStringLiteral("; "));
        const auto seconds = qRound64(song.value("duration").toDouble());
        QString own;
        if (!song.value("local").toBool())
            own = QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(songKept(song))).toJson(QJsonDocument::Compact));
        out += QStringList{cell(song.value("title").toString()), cell(artists), cell(song.value("album").toString()),
                           seconds > 0 ? QString::number(seconds) : QString(), cell(own)}
                   .join(QLatin1Char(',')) +
               QStringLiteral("\r\n");
    }
    // A mark that it is UTF-8, which spreadsheets need.
    return QByteArrayLiteral("\xEF\xBB\xBF") + out.toUtf8();
}

QVariantList Playlists::fromCsv(const QString &text) {
    const auto firstLine = text.section(QLatin1Char('\n'), 0, 0);
    const auto separator = firstLine.contains(QLatin1Char('\t')) ? QLatin1Char('\t')
        : firstLine.count(QLatin1Char(';')) > firstLine.count(QLatin1Char(',')) ? QLatin1Char(';') : QLatin1Char(',');
    const auto rows = rowsOf(text, separator);
    if (rows.isEmpty())
        return {};
    int title = -1, artist = -1, album = -1, duration = -1, own = -1;
    bool thousandths = false;
    const auto head = rows.first();
    for (int i = 0; i < head.size(); ++i) {
        const auto name = head.at(i).trimmed().toLower();
        if (title < 0 && (name == QLatin1String("title") || name == QLatin1String("track name") || name == QLatin1String("name") ||
                          name == QLatin1String("song") || name == QLatin1String("track") || name == QLatin1String("song name") || name == QLatin1String("track title")))
            title = i;
        else if (artist < 0 && name.contains(QLatin1String("artist")) && !name.contains(QLatin1String("album")) && !name.contains(QLatin1String("uri")) &&
                 !name.contains(QLatin1String("genre")) && !name.contains(QLatin1String(" id")))
            artist = i;
        else if (album < 0 && (name == QLatin1String("album") || name == QLatin1String("album name")))
            album = i;
        else if (duration < 0 && name.contains(QLatin1String("duration"))) {
            duration = i;
            thousandths = name.contains(QLatin1String("ms"));
        } else if (name == QLatin1String("scancore"))
            own = i;
    }
    if (title < 0)
        throw Error(QObject::tr("This file has no column of song titles."));
    QVariantList out;
    for (int r = 1; r < rows.size(); ++r) {
        const auto &row = rows.at(r);
        if (own >= 0) {
            const auto song = QJsonDocument::fromJson(row.value(own).toUtf8()).object().toVariantMap();
            // Only a song from a source: a file's address means nothing here.
            if (allowed(song) && !song.value("source").toString().isEmpty() && !song.value("title").toString().isEmpty() && song.value("audio").toString().isEmpty()) {
                out.append(songKept(song));
                continue;
            }
        }
        const auto name = row.value(title).trimmed();
        if (name.isEmpty())
            continue;
        out.append(wanted(name, splitArtists(row.value(artist)), row.value(album).trimmed(), row.value(duration).toDouble() / (thousandths ? 1000 : 1)));
    }
    return taken(out);
}

QVariantList Playlists::fromM3u(const QString &text, const QString &folder) {
    QVariantList out;
    QString named;
    double seconds = 0;
    static const QRegularExpression info(QStringLiteral("^#EXTINF:\\s*(-?[\\d.]+)[^,]*,(.*)$"));
    for (const auto &raw : text.split(QLatin1Char('\n'))) {
        const auto line = raw.trimmed();
        if (const auto m = info.match(line); m.hasMatch()) {
            seconds = std::max(0.0, m.captured(1).toDouble());
            named = m.captured(2).trimmed();
            continue;
        }
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        // "Artist - Title", or the file's name for one without.
        QString address = line;
        if (address.startsWith(QLatin1String("file:")))
            address = QUrl(address).toLocalFile();
        auto label = named.isEmpty() ? QFileInfo(QString(address).replace(QLatin1Char('\\'), QLatin1Char('/'))).completeBaseName() : named;
        const auto dash = label.indexOf(QLatin1String(" - "));
        auto song = wanted(dash > 0 ? label.mid(dash + 3).trimmed() : label, dash > 0 ? splitArtists(label.left(dash)) : QStringList(), {}, seconds);
        // One that is here plays as it is.
        if (!folder.isEmpty() && !address.contains(QLatin1String("://"))) {
            const auto path = QDir(folder).absoluteFilePath(QString(address).replace(QLatin1Char('\\'), QLatin1Char('/')));
            if (QFileInfo(path).isFile()) {
                song.insert("id", QString(QStringLiteral("local:") + path));
                song.insert("audio", QUrl::fromLocalFile(path).toString());
                song.insert("file", path);
                song.insert("local", true);
                song.remove("source");
            }
        }
        if (!song.value("title").toString().isEmpty())
            out.append(song);
        named.clear();
        seconds = 0;
    }
    return taken(out);
}

bool Playlists::saveAs(const QString &id, const QUrl &file) const {
    const auto playlist = get(id);
    if (playlist.isEmpty())
        return false;
    QFile out(file.isLocalFile() ? file.toLocalFile() : file.toString());
    const auto bytes = toCsv(playlist.value("songs").toList());
    return out.open(QIODevice::WriteOnly | QIODevice::Truncate) && out.write(bytes) == bytes.size();
}

QVariantMap Playlists::fromSpotify(const QString &page) {
    static const QRegularExpression data(QStringLiteral("<script id=\"__NEXT_DATA__\"[^>]*>(.*?)</script>"), QRegularExpression::DotMatchesEverythingOption);
    auto at = QJsonDocument::fromJson(data.match(page).captured(1).toUtf8()).object();
    for (const auto *key : {"props", "pageProps", "state", "data", "entity"})
        at = at.value(QLatin1String(key)).toObject();
    QVariantList songs;
    for (const auto &value : at.value(QLatin1String("trackList")).toArray()) {
        const auto t = value.toObject();
        const auto title = t.value(QLatin1String("title")).toString().trimmed();
        auto artists = t.value(QLatin1String("subtitle")).toString();
        artists.replace(QChar(0x00A0), QLatin1Char(' '));
        if (!title.isEmpty())
            songs.append(wanted(title, splitArtists(artists), {}, t.value(QLatin1String("duration")).toDouble() / 1000));
    }
    QString cover;
    double most = 0;
    for (const auto &value : at.value(QLatin1String("coverArt")).toObject().value(QLatin1String("sources")).toArray())
        if (const double width = value.toObject().value(QLatin1String("width")).toDouble(); cover.isEmpty() || width > most) {
            cover = value.toObject().value(QLatin1String("url")).toString();
            most = width;
        }
    const auto title = at.value(QLatin1String("title")).toString();
    return {{"title", title.isEmpty() ? at.value(QLatin1String("name")).toString() : title}, {"cover", cover}, {"songs", songs}};
}

QVariantMap Playlists::fromAppleMusic(const QString &page) {
    static const QRegularExpression data(QStringLiteral("<script[^>]*id=\"?serialized-server-data\"?[^>]*>(.*?)</script>"),
                                         QRegularExpression::DotMatchesEverythingOption);
    const auto all = QJsonDocument::fromJson(data.match(page).captured(1).toUtf8());
    const auto first = (all.isArray() ? all.array() : all.object().value(QLatin1String("data")).toArray()).at(0).toObject();
    QString title, by;
    QVariantList songs;
    for (const auto &value : first.value(QLatin1String("data")).toObject().value(QLatin1String("sections")).toArray()) {
        const auto section = value.toObject();
        const auto kind = section.value(QLatin1String("itemKind")).toString();
        for (const auto &i : section.value(QLatin1String("items")).toArray()) {
            const auto item = i.toObject();
            const auto nameOf = [&](QLatin1String links) { return item.value(links).toArray().at(0).toObject().value(QLatin1String("title")).toString(); };
            const auto name = item.value(QLatin1String("title")).toString().trimmed();
            if (kind == QLatin1String("containerDetailHeaderLockup")) {
                title = name;
                by = nameOf(QLatin1String("subtitleLinks"));
            } else if (kind == QLatin1String("trackLockup") && !name.isEmpty()) {
                auto artist = item.value(QLatin1String("artistName")).toString();
                if (artist.isEmpty())
                    artist = nameOf(QLatin1String("subtitleLinks"));
                // An album says its artist once.
                artist = artist.isEmpty() ? by : artist;
                artist.replace(QLatin1String(" & "), QLatin1String(", "));
                auto song = wanted(name, splitArtists(artist), nameOf(QLatin1String("tertiaryLinks")), item.value(QLatin1String("duration")).toDouble() / 1000);
                // Its picture's address leaves the size and format open.
                auto cover = item.value(QLatin1String("artwork")).toObject().value(QLatin1String("dictionary")).toObject().value(QLatin1String("url")).toString();
                cover.replace(QLatin1String("{w}x{h}{c}.{f}"), QLatin1String("500x500bb.jpg")).replace(QLatin1String("{w}x{h}bb.{f}"), QLatin1String("500x500bb.jpg"));
                if (cover.startsWith(QLatin1String("https://")) && !cover.contains(QLatin1Char('{')))
                    song.insert("cover", cover);
                songs.append(song);
            }
        }
    }
    return {{"title", title}, {"songs", songs}};
}

QVariantMap Playlists::fromDeezer(const QJsonObject &answer) {
    QVariantList songs;
    const auto list = answer.contains(QLatin1String("tracks")) ? answer.value(QLatin1String("tracks")).toObject() : answer;
    for (const auto &value : list.value(QLatin1String("data")).toArray()) {
        const auto t = value.toObject();
        const auto title = t.value(QLatin1String("title")).toString().trimmed();
        if (title.isEmpty())
            continue;
        const auto album = t.value(QLatin1String("album")).toObject();
        auto song = wanted(title, {t.value(QLatin1String("artist")).toObject().value(QLatin1String("name")).toString()},
                           album.value(QLatin1String("title")).toString(), t.value(QLatin1String("duration")).toDouble());
        if (const auto cover = album.value(QLatin1String("cover_big")).toString(); !cover.isEmpty())
            song.insert("cover", cover);
        songs.append(song);
    }
    return {{"title", answer.value(QLatin1String("title")).toString()}, {"cover", answer.value(QLatin1String("picture_big")).toString()}, {"songs", songs}};
}

Task *Playlists::openFile(const QUrl &file) {
    return Task::run([this, file]() -> QVariant {
        const auto path = file.isLocalFile() ? file.toLocalFile() : file.toString();
        QFile in(path);
        if (!in.open(QIODevice::ReadOnly) || in.size() > 20 * 1024 * 1024)
            throw Error(QObject::tr("That file could not be read."));
        auto text = QString::fromUtf8(in.readAll());
        if (text.startsWith(QChar(0xFEFF)))
            text.remove(0, 1);
        // Told by what is in it: an address from Android has no ending.
        const bool list = text.startsWith(QLatin1String("#EXTM3U")) || path.endsWith(QLatin1String(".m3u"), Qt::CaseInsensitive) ||
                          path.endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive);
        const auto songs = list ? fromM3u(text, file.isLocalFile() ? QFileInfo(path).absolutePath() : QString()) : fromCsv(text);
        if (songs.isEmpty())
            throw Error(QObject::tr("No songs in that file."));
        auto name = QFileInfo(QUrl::fromPercentEncoding(file.fileName().toUtf8())).completeBaseName().replace(QLatin1Char('_'), QLatin1Char(' ')).simplified();
        name = name.section(QLatin1Char(':'), -1).section(QLatin1Char('/'), -1);
        if (name.isEmpty())
            name = QStringLiteral("Playlist");
        QString id;
        QMetaObject::invokeMethod(this, [&] { id = make(name, songs); }, Qt::BlockingQueuedConnection);
        return QVariantMap{{"id", id}, {"title", name}, {"count", songs.size()}};
    });
}

// -------------------------------------------------------------------- sync

QJsonObject Playlists::forSync() {
    QJsonObject out;
    for (const auto &value : Database::query(QStringLiteral("SELECT id, title, songs, created_at, changed_at, removed FROM playlists"))) {
        const auto row = value.toMap();
        const bool gone = row.value("removed").toBool();
        QVariantList songs;
        if (!gone)
            for (const auto &v : songsOf(row.value("songs"))) {
                auto song = v.toMap();
                // Where a file is, here only; its cover may be a file too.
                if (song.value("local").toBool()) {
                    for (const auto *key : {"audio", "file", "cover", "lrc", "stamp"})
                        song.remove(QLatin1String(key));
                    song.insert("id", shared(song.value("id").toString()));
                }
                songs.append(song);
            }
        out.insert(row.value("id").toString(),
                   QJsonArray{row.value("title").toString(), QJsonArray::fromVariantList(songs), row.value("created_at").toLongLong(),
                              row.value("changed_at").toLongLong(), gone ? 1 : 0});
    }
    return out;
}

int Playlists::merge(const QJsonObject &playlists) {
    int changes = 0;
    for (auto it = playlists.begin(); it != playlists.end(); ++it) {
        const auto p = it.value().toArray();
        const auto at = p.at(3).toInteger();
        const auto rows = Database::query(QStringLiteral("SELECT songs, changed_at FROM playlists WHERE id = ?"), {it.key()});
        const auto here = rows.isEmpty() ? QVariantMap() : rows.first().toMap();
        if (it.key().isEmpty() || at <= here.value("changed_at", -1).toLongLong())
            continue;
        const bool gone = p.at(4).toInt() != 0;
        if (gone && rows.isEmpty())
            continue;
        // Files known here keep where they are.
        QHash<QString, QVariant> known;
        for (const auto &s : songsOf(here.value("songs")))
            if (s.toMap().value("local").toBool())
                known.insert(shared(idOf(s)), s);
        QVariantList songs;
        for (const auto &s : p.at(1).toArray()) {
            const auto song = s.toObject().toVariantMap();
            if (allowed(song))
                songs.append(known.value(song.value("id").toString(), song));
        }
        Database::query(QStringLiteral("INSERT INTO playlists(id, title, songs, created_at, changed_at, removed) VALUES(?, ?, ?, ?, ?, ?) "
                                       "ON CONFLICT(id) DO UPDATE SET title = excluded.title, songs = CASE WHEN excluded.removed THEN songs ELSE excluded.songs END, "
                                       "changed_at = excluded.changed_at, removed = excluded.removed"),
                        {it.key(), p.at(0).toString().left(100), jsonOf(songs), p.at(2).toInteger(), at, gone ? 1 : 0});
        ++changes;
    }
    if (changes)
        QMetaObject::invokeMethod(instance(), [] { instance()->touched(); }, Qt::QueuedConnection);
    return changes;
}

} // namespace sc
