#include "VideoSave.h"

#include "core/Parallel.h"
#include "core/StreamRelay.h"
#include "core/Swarm.h"

#include <QObject>
#include <QCoreApplication>
#include <QtEndian>
#include <QDir>
#include <QJsonArray>
#include <QJsonObject>
#include <QProcess>
#include <QStandardPaths>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QRegularExpression>
#include <QSaveFile>

namespace sc::video {

namespace {

// A song's parts fetched at once; the image lane's per-host limit applies too.
constexpr int kBatch = 6;

// KEY=VALUE pairs of an HLS tag, values unquoted.
QHash<QString, QString> attributes(const QString &line) {
    QHash<QString, QString> out;
    static const QRegularExpression pair(QStringLiteral(R"(([A-Z0-9-]+)=("[^"]*"|[^,]*))"));
    const auto colon = line.indexOf(QLatin1Char(':'));
    auto it = pair.globalMatch(line.mid(colon + 1));
    while (it.hasNext()) {
        const auto m = it.next();
        auto value = m.captured(2);
        if (value.startsWith(QLatin1Char('"')))
            value = value.mid(1, value.size() - 2);
        out.insert(m.captured(1), value);
    }
    return out;
}

// "length@offset" as a Range header says it; without an offset it goes on from
// where the last one ended.
QByteArray byteRange(const QString &said, qint64 &end) {
    const auto parts = said.split(QLatin1Char('@'));
    const qint64 length = parts.value(0).toLongLong(), offset = parts.size() > 1 ? parts.value(1).toLongLong() : end;
    end = offset + length;
    return QByteArray::number(offset) + '-' + QByteArray::number(end - 1);
}

// A master playlist's separate audio track of this group (the default one);
// none when the sound comes with the picture.
QString audioOf(const QString &master, const QString &group) {
    QString uri;
    if (!group.isEmpty())
        for (const auto &line : master.split(QLatin1Char('\n'))) {
            if (!line.startsWith(QLatin1String("#EXT-X-MEDIA:")))
                continue;
            const auto a = attributes(line.trimmed());
            if (a.value(QStringLiteral("TYPE")) != QLatin1String("AUDIO") || a.value(QStringLiteral("GROUP-ID")) != group ||
                a.value(QStringLiteral("URI")).isEmpty())
                continue;
            if (uri.isEmpty() || a.value(QStringLiteral("DEFAULT")) == QLatin1String("YES"))
                uri = a.value(QStringLiteral("URI"));
        }
    return uri;
}

QString withUri(QString line, const QString &uri) {
    static const QRegularExpression attr(QStringLiteral(R"(URI="[^"]*")"));
    return line.replace(attr, QStringLiteral("URI=\"%1\"").arg(uri));
}

Response fetch(const QUrl &url, const Headers &headers, const QByteArray &range = {}, qint64 maxBytes = 256 * 1024 * 1024,
               int attempts = 3, int timeoutMs = 60000) {
    Request request;
    request.url = url;
    request.headers = headers;
    if (!range.isEmpty())
        request.headers.append({"Range", "bytes=" + range});
    request.timeoutMs = timeoutMs;
    request.maxBytes = maxBytes;
    request.lane = Lane::Images;
    Response response;
    for (int attempt = 0; attempt < attempts; ++attempt) {
        try {
            response = Http::send(request);
            if (response.ok())
                return response;
            if (response.status == 403 || response.status == 404 || response.status == 410)
                break;
        } catch (const Error &e) {
            if (attempt == attempts - 1 || e.status() == 499)
                throw;
        }
    }
    throw Error(QObject::tr("The video server answered %1.").arg(response.status), response.status);
}

void writeFile(const QString &path, const QByteArray &data) {
    QSaveFile file(path);
    if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size() || !file.commit())
        throw Error(QObject::tr("Could not write to the downloads folder."));
}

// What a segment holds, as ffmpeg checks it against the name.
QString segmentSuffix(const QByteArray &head) {
    if (!head.isEmpty() && uchar(head.at(0)) == 0x47)
        return QStringLiteral("ts");
    const auto box = head.mid(4, 4);
    if (box == "ftyp" || box == "styp" || box == "moof" || box == "sidx")
        return QStringLiteral("m4s");
    if (head.startsWith("ID3") || (head.size() > 1 && uchar(head.at(0)) == 0xFF && (uchar(head.at(1)) & 0xF0) == 0xF0))
        return QStringLiteral("aac");
    return QStringLiteral("ts");
}

QString existingSegment(const QString &folder, const QString &base) {
    for (const auto *suffix : {"ts", "m4s", "aac"}) {
        const auto name = base + QLatin1Char('.') + QLatin1String(suffix);
        if (QFileInfo(folder + QLatin1Char('/') + name).size() > 0)
            return name;
    }
    return {};
}

struct Segment {
    QUrl url;
    QByteArray range;
    QString base;
    int line = 0;
    bool encrypted = false;
};

// One media playlist: its segments, keys and init sections downloaded, and
// a copy pointing at them written as `name`.
void saveMedia(const QUrl &url, const Headers &headers, const QString &folder, const QString &prefix, const QString &name,
               qint64 &done, qint64 &total, const std::function<void(qint64, qint64)> &progress,
               const SizeCheck &check, qint64 &bytes) {
    const auto response = fetch(url, headers, {}, 16 * 1024 * 1024);
    // Parts are relative to where the playlist ended up after redirects.
    const QUrl base = response.finalUrl.isValid() ? response.finalUrl : url;
    const auto text = QString::fromUtf8(response.body);
    if (!text.startsWith(QLatin1String("#EXTM3U")))
        throw Error(QStringLiteral("The video's playlist could not be read."));
    auto lines = text.split(QLatin1Char('\n'));
    QList<Segment> segments;
    QHash<QString, QString> keys;
    QByteArray pendingRange;
    qint64 rangeEnd = 0;
    int extras = 0;
    bool encrypted = false;
    for (int i = 0; i < lines.size(); ++i) {
        auto line = lines[i].trimmed();
        lines[i] = line;
        if (line.isEmpty())
            continue;
        if (line.startsWith(QLatin1String("#EXT-X-KEY:")) || line.startsWith(QLatin1String("#EXT-X-MAP:"))) {
            const auto a = attributes(line);
            const auto uri = a.value(QStringLiteral("URI"));
            const bool map = line.startsWith(QLatin1String("#EXT-X-MAP:"));
            if (!map)
                encrypted = a.value(QStringLiteral("METHOD"), QStringLiteral("NONE")) != QLatin1String("NONE");
            if (uri.isEmpty() || a.value(QStringLiteral("METHOD")) == QLatin1String("NONE"))
                continue;
            QByteArray range;
            if (map && a.contains(QStringLiteral("BYTERANGE"))) {
                qint64 from = 0;
                range = byteRange(a.value(QStringLiteral("BYTERANGE")), from);
                line.remove(QRegularExpression(QStringLiteral(R"(,?BYTERANGE="[^"]*")")));
            }
            const auto cacheKey = uri + QLatin1Char('|') + QString::fromLatin1(range);
            auto local = keys.value(cacheKey);
            if (local.isEmpty()) {
                local = QStringLiteral("%1-%2.%3").arg(prefix, map ? QStringLiteral("init") : QStringLiteral("key")).arg(++extras);
                local = map ? local + QStringLiteral(".mp4") : local + QStringLiteral(".key");
                const auto path = folder + QLatin1Char('/') + local;
                if (QFileInfo(path).size() == 0)
                    writeFile(path, fetch(base.resolved(QUrl(uri)), headers, range).body);
                keys.insert(cacheKey, local);
            }
            lines[i] = withUri(line, local);
        } else if (line.startsWith(QLatin1String("#EXT-X-BYTERANGE:"))) {
            pendingRange = byteRange(line.mid(17), rangeEnd);
            // Each range becomes a file of its own.
            lines[i].clear();
        } else if (!line.startsWith(QLatin1Char('#'))) {
            segments.append({base.resolved(QUrl(line)), std::exchange(pendingRange, QByteArray()),
                             QStringLiteral("%1-%2").arg(prefix).arg(segments.size() + 1, 5, 10, QLatin1Char('0')), i, encrypted});
        }
    }
    if (segments.isEmpty())
        throw Error(QStringLiteral("The video's playlist lists no parts."));
    total += segments.size();
    const auto before = bytes;
    qsizetype here = 0;
    const auto have = [&](int index, const QString &name) {
        lines[segments[index].line] = name;
        bytes += QFileInfo(folder + QLatin1Char('/') + name).size();
        ++here;
        ++done;
    };
    const auto tell = [&] {
        if (check && here > 0)
            check(bytes, before + (bytes - before) * segments.size() / here);
        progress(done, total);
    };
    QList<int> missing;
    for (int i = 0; i < segments.size(); ++i) {
        if (const auto name = existingSegment(folder, segments[i].base); !name.isEmpty())
            have(i, name);
        else
            missing.append(i);
    }
    if (here > 0)
        tell();
    swarm::parts(int(missing.size()), [&](int i) {
        const auto &segment = segments[missing[i]];
        Request request;
        request.url = segment.url;
        request.headers = headers;
        if (!segment.range.isEmpty())
            request.headers.append({"Range", "bytes=" + segment.range});
        request.lane = Lane::Images;
        request.timeoutMs = 60000;
        request.maxBytes = 256 * 1024 * 1024;
        return request;
    }, [&](int i, Response &response) {
        const auto &segment = segments[missing[i]];
        // (All of the file came, not the piece of it.)
        if (const auto from = segment.range.split('-').value(0).toLongLong(), to = segment.range.split('-').value(1).toLongLong();
            !segment.range.isEmpty() && response.status == 200 && response.body.size() > to - from + 1)
            response.body = response.body.mid(from, to - from + 1);
        // Saved without the picture some sites wrap parts in (see
        // StreamRelay.h); encrypted parts and ranges stay as sent.
        if (!segment.encrypted && segment.range.isEmpty())
            response.body.remove(0, mediaStart(response.body, true));
        const auto name = segment.base + QLatin1Char('.') + segmentSuffix(response.body.left(16));
        writeFile(folder + QLatin1Char('/') + name, response.body);
        have(missing[i], name);
        tell();
    }, [&](int i, const QString &why) {
        return QStringLiteral("Part %1 of the video could not be downloaded: %2").arg(missing[i] + 1).arg(why);
    });
    lines.removeAll(QString());
    writeFile(folder + QLatin1Char('/') + name, lines.join(QLatin1Char('\n')).toUtf8() + '\n');
}

// A box of an MP4 file: where it starts, its length and its name.
struct Box {
    qsizetype at = 0, size = 0;
    QByteArray name;
};

QList<Box> boxesIn(const QByteArray &data, qsizetype from, qsizetype to) {
    QList<Box> out;
    while (to - from >= 8) {
        qint64 size = qFromBigEndian<quint32>(data.constData() + from);
        if (size == 1 && to - from >= 16)
            size = qFromBigEndian<qint64>(data.constData() + from + 8);
        else if (size == 0)
            size = to - from;
        if (size < 8 || size > to - from)
            break;
        out.append({from, qsizetype(size), data.mid(from + 4, 4)});
        from += size;
    }
    return out;
}

// The number at `offset` of the box `path` leads to ("moov/trak/mdia/mdhd"):
// a full box, whose fields sit 8 bytes later in its version 1.
quint32 numberIn(const QByteArray &data, const QString &path, int offset) {
    qsizetype from = 0, to = data.size();
    for (const auto &name : path.split(QLatin1Char('/'))) {
        const auto boxes = boxesIn(data, from, to);
        const auto found = std::find_if(boxes.begin(), boxes.end(), [&](const Box &b) { return b.name == name.toLatin1(); });
        if (found == boxes.end())
            return 0;
        from = found->at + 8;
        to = found->at + found->size;
    }
    if (to - from < 24)
        return 0;
    return qFromBigEndian<quint32>(data.constData() + from + offset + (data.at(from) == 1 ? 8 : 0));
}

// What says where each part of an MP4 in parts starts and how long it is:
// with it a player knows the song's length and can go to any moment of it.
QByteArray partsIndex(const QByteArray &init, const QList<qint64> &sizes, const QList<double> &seconds) {
    const auto scale = numberIn(init, QStringLiteral("moov/trak/mdia/mdhd"), 12), track = numberIn(init, QStringLiteral("moov/trak/tkhd"), 12);
    if (scale == 0 || track == 0 || sizes.size() > 0xffff)
        return {};
    QByteArray body;
    const auto put = [&body](quint32 value) {
        char bytes[4];
        qToBigEndian(value, bytes);
        body.append(bytes, 4);
    };
    put(0);
    put(track);
    put(scale);
    put(0);
    put(0);
    put(quint32(sizes.size()));
    double at = 0;
    for (int i = 0; i < sizes.size(); ++i) {
        put(quint32(sizes[i]));
        put(quint32(qRound64((at + seconds[i]) * scale) - qRound64(at * scale)));
        put(0x90000000);
        at += seconds[i];
    }
    QByteArray out(8, '\0');
    qToBigEndian(quint32(body.size() + 8), out.data());
    out.replace(4, 4, "sidx");
    return out + body;
}

// A part of a song without what is only about the part: its time in front,
// or, of an MP4, all but the sound itself.
QByteArray plainPart(QByteArray part, bool mp4) {
    if (!mp4) {
        part.remove(0, mediaStart(part, true));
        if (part.startsWith("ID3") && part.size() > 10)
            part.remove(0, 10 + (qsizetype(part.at(6) & 0x7f) << 21 | (part.at(7) & 0x7f) << 14 | (part.at(8) & 0x7f) << 7 | (part.at(9) & 0x7f)));
        return part;
    }
    QByteArray out;
    for (const auto &box : boxesIn(part, 0, part.size()))
        if (box.name == "moof" || box.name == "mdat")
            out += part.mid(box.at, box.size);
    return out;
}

} // namespace

SavedSong saveSong(const QUrl &url, const Headers &headers, const QString &path, qint64 most) {
    const auto onlyStreamed = [] { return Error(QObject::tr("This song can only be streamed.")); };
    auto list = fetch(url, headers, {}, 16 * 1024 * 1024);
    QUrl base = list.finalUrl.isValid() ? list.finalUrl : url;
    if (const auto master = QString::fromUtf8(list.body); master.contains(QLatin1String("#EXT-X-STREAM-INF"))) {
        const auto variant = pickVariant(master);
        const auto audio = audioOf(master, variant.audioGroup);
        const auto song = base.resolved(QUrl(audio.isEmpty() ? variant.uri : audio));
        list = fetch(song, headers, {}, 16 * 1024 * 1024);
        base = list.finalUrl.isValid() ? list.finalUrl : song;
    }
    if (!list.body.startsWith("#EXTM3U"))
        throw onlyStreamed();
    struct Part {
        QUrl url;
        QByteArray range;
    };
    QList<Part> parts;
    QList<double> seconds;
    std::optional<Part> start;
    QByteArray range;
    qint64 rangeEnd = 0;
    double length = 0;
    bool ends = false;
    for (const auto &raw : QString::fromUtf8(list.body).split(QLatin1Char('\n'))) {
        const auto line = raw.trimmed();
        if (line.startsWith(QLatin1String("#EXT-X-KEY:"))) {
            // Locked: it stays with who sends it.
            if (attributes(line).value(QStringLiteral("METHOD"), QStringLiteral("NONE")) != QLatin1String("NONE"))
                throw onlyStreamed();
        } else if (line.startsWith(QLatin1String("#EXT-X-MAP:"))) {
            const auto a = attributes(line);
            qint64 from = 0;
            const Part map{base.resolved(QUrl(a.value(QStringLiteral("URI")))),
                           a.contains(QStringLiteral("BYTERANGE")) ? byteRange(a.value(QStringLiteral("BYTERANGE")), from) : QByteArray()};
            // Two songs in one, each made another way: not one file.
            if (start && (start->url != map.url || start->range != map.range))
                throw onlyStreamed();
            start = map;
        } else if (line.startsWith(QLatin1String("#EXT-X-BYTERANGE:"))) {
            range = byteRange(line.mid(17), rangeEnd);
        } else if (line.startsWith(QLatin1String("#EXTINF:"))) {
            length = line.mid(8).section(QLatin1Char(','), 0, 0).toDouble();
        } else if (line == QLatin1String("#EXT-X-ENDLIST")) {
            ends = true;
        } else if (!line.isEmpty() && !line.startsWith(QLatin1Char('#'))) {
            parts.append({base.resolved(QUrl(line)), std::exchange(range, {})});
            seconds.append(std::exchange(length, 0));
        }
    }
    // (One without an end is a station, not a song.)
    if (parts.isEmpty() || !ends)
        throw onlyStreamed();

    QFile file(path);
    const auto write = [&file](const QByteArray &data) {
        if (file.write(data) != data.size())
            throw Error(QObject::tr("There is no room left for the song."));
    };
    if (!file.open(QIODevice::WriteOnly))
        throw Error(QObject::tr("The song couldn't be saved."));
    const auto init = start ? fetch(start->url, headers, start->range).body : QByteArray();
    write(init);
    // Kept free for the index, which needs every part's size.
    const auto indexAt = file.pos();
    if (start) {
        QByteArray room(32 + 12 * parts.size(), '\0');
        qToBigEndian(quint32(room.size()), room.data());
        room.replace(4, 4, "free");
        write(room);
    }
    QList<qint64> sizes;
    QByteArray head;
    for (int from = 0; from < parts.size(); from += kBatch) {
        if (CancelScope::cancelled())
            throw Error(QStringLiteral("Cancelled"), 499);
        QList<std::function<QByteArray()>> jobs;
        for (int i = from; i < std::min<int>(from + kBatch, parts.size()); ++i)
            jobs.append([&, i] { return plainPart(fetch(parts[i].url, headers, parts[i].range).body, start.has_value()); });
        for (const auto &part : parallel<QByteArray>(jobs)) {
            if (!part.ok())
                throw Error(part.error, part.status);
            if (part.value->isEmpty())
                throw onlyStreamed();
            if (head.isEmpty()) {
                head = part.value->left(16);
                // Whole files one after the other: no player reads on.
                if (const auto box = head.mid(4, 4); !start && (box == "ftyp" || box == "styp" || box == "moof"))
                    throw onlyStreamed();
            }
            write(*part.value);
            sizes.append(part.value->size());
            if (file.pos() > most)
                throw onlyStreamed();
        }
    }
    if (start)
        if (const auto index = partsIndex(init, sizes, seconds); !index.isEmpty()) {
            file.seek(indexAt);
            write(index);
        }
    if (!file.flush())
        throw Error(QObject::tr("There is no room left for the song."));
    const uchar first = uchar(head.at(0)), second = head.size() > 1 ? uchar(head.at(1)) : 0;
    return {file.size(), start                                    ? QStringLiteral("m4a")
                         : first == 0x47                          ? QStringLiteral("ts")
                         : head.startsWith("OggS")                ? QStringLiteral("ogg")
                         : first == 0xFF && (second & 0xF6) == 0xF0 ? QStringLiteral("aac")
                                                                  : QStringLiteral("mp3")};
}

Variant pickVariant(const QString &master, int maxHeight) {
    const auto lines = master.split(QLatin1Char('\n'));
    Variant best, tallest;
    int bestHeight = -1, tallestHeight = -1;
    qint64 bestRate = -1, tallestRate = -1;
    for (int i = 0; i < lines.size(); ++i) {
        const auto line = lines[i].trimmed();
        if (!line.startsWith(QLatin1String("#EXT-X-STREAM-INF:")))
            continue;
        QString uri;
        for (int j = i + 1; j < lines.size() && uri.isEmpty(); ++j)
            if (const auto next = lines[j].trimmed(); !next.isEmpty() && !next.startsWith(QLatin1Char('#')))
                uri = next;
        if (uri.isEmpty())
            continue;
        const auto a = attributes(line);
        const int height = a.value(QStringLiteral("RESOLUTION")).section(QLatin1Char('x'), 1, 1).toInt();
        const qint64 rate = a.value(QStringLiteral("BANDWIDTH")).toLongLong();
        const Variant variant{uri, a.value(QStringLiteral("AUDIO"))};
        if (height > tallestHeight || (height == tallestHeight && rate > tallestRate)) {
            tallest = variant;
            tallestHeight = height;
            tallestRate = rate;
        }
        if ((height <= maxHeight) && (height > bestHeight || (height == bestHeight && rate > bestRate))) {
            best = variant;
            bestHeight = height;
            bestRate = rate;
        }
    }
    return best.uri.isEmpty() ? tallest : best;
}

void streamToFile(const QUrl &url, const Headers &headers, const QString &path,
                  const std::function<void(qint64, qint64)> &progress, const SizeCheck &check) {
    swarm::file(url, headers, path, progress, check);
}

Saved save(const QUrl &url, const Headers &headers, const QString &folder,
           const std::function<void(qint64, qint64)> &progress, const SizeCheck &check, int maxHeight) {
    QDir().mkpath(folder);
    bool hls = url.path().endsWith(QLatin1String(".m3u8"), Qt::CaseInsensitive);
    QString master;
    if (!hls) {
        // Asked for its start only: a playlist says so in its first line.
        try {
            const auto head = fetch(url, headers, "0-2047", 4 * 1024 * 1024, 1, 15000);
            if (head.body.startsWith("#EXTM3U") || head.contentType.contains("mpegurl")) {
                hls = true;
                if (head.status == 200)
                    master = QString::fromUtf8(head.body);
            }
        } catch (const Error &e) {
            if (e.status() == 499)
                throw;
            // Too large to be a playlist (the Range was ignored), or no
            // answer to it: a plain file, which streamToFile tries again.
        }
    }
    if (!hls) {
        auto suffix = QFileInfo(url.path()).suffix().toLower();
        if (!QStringList{QStringLiteral("mp4"), QStringLiteral("mkv"), QStringLiteral("webm"), QStringLiteral("m4v"), QStringLiteral("mov"),
                         QStringLiteral("ts")}
                 .contains(suffix))
            suffix = QStringLiteral("mp4");
        const auto name = QStringLiteral("video.") + suffix;
        streamToFile(url, headers, folder + QLatin1Char('/') + name, progress, check);
        return {name, false};
    }
    QUrl base = url;
    if (master.isEmpty()) {
        const auto response = fetch(url, headers, {}, 16 * 1024 * 1024);
        master = QString::fromUtf8(response.body);
        if (response.finalUrl.isValid())
            base = response.finalUrl;
    }
    qint64 done = 0, total = 0, bytes = 0;
    if (!master.contains(QLatin1String("#EXT-X-STREAM-INF"))) {
        saveMedia(url, headers, folder, QStringLiteral("v"), QStringLiteral("video.m3u8"), done, total, progress, check, bytes);
        return {QStringLiteral("video.m3u8"), true};
    }
    const auto variant = pickVariant(master, maxHeight);
    const auto audioUri = audioOf(master, variant.audioGroup);
    saveMedia(base.resolved(QUrl(variant.uri)), headers, folder, QStringLiteral("v"), QStringLiteral("v.m3u8"), done, total, progress, check, bytes);
    QString out = QStringLiteral("#EXTM3U\n");
    if (!audioUri.isEmpty()) {
        saveMedia(base.resolved(QUrl(audioUri)), headers, folder, QStringLiteral("a"), QStringLiteral("a.m3u8"), done, total, progress, check, bytes);
        out += QStringLiteral("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"a\",NAME=\"audio\",DEFAULT=YES,AUTOSELECT=YES,URI=\"a.m3u8\"\n"
                              "#EXT-X-STREAM-INF:BANDWIDTH=1,AUDIO=\"a\"\nv.m3u8\n");
    } else {
        out += QStringLiteral("#EXT-X-STREAM-INF:BANDWIDTH=1\nv.m3u8\n");
    }
    writeFile(folder + QStringLiteral("/video.m3u8"), out.toUtf8());
    return {QStringLiteral("video.m3u8"), true};
}

QString ffmpeg() {
#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    const auto bundled = QStandardPaths::findExecutable(QStringLiteral("ffmpeg"), {QCoreApplication::applicationDirPath()});
    return bundled.isEmpty() ? QStandardPaths::findExecutable(QStringLiteral("ffmpeg")) : bundled;
#else
    return {};
#endif
}

QString episodeName(QString title, QString episode) {
    const auto clean = [](QString text) {
        text.replace(QRegularExpression(QStringLiteral("[\\x00-\\x1f<>:\"/\\\\|?*]")), QStringLiteral("_"));
        text = text.simplified().left(100);
        while (!text.isEmpty() && (text.back() == '.' || text.back().isSpace() || text.back().isHighSurrogate()))
            text.chop(1);
        return text;
    };
    title = clean(title);
    episode = clean(episode);
    if (title.isEmpty()) title = QStringLiteral("SCANCORE");
    if (episode.isEmpty()) episode = QStringLiteral("Episode");
    if (episode.front().isDigit()) episode.prepend(QStringLiteral("Episode "));
    return title + QStringLiteral(" - ") + episode;
}

QString mergeEpisode(const QString &program, const QString &folder, const QString &name, const QJsonObject &index) {
#if !defined(Q_OS_ANDROID) && !defined(Q_OS_IOS)
    QStringList args{"-nostdin", "-loglevel", "error", "-xerror", "-n"};
    const auto input = [&](const QString &file) {
        args << "-protocol_whitelist" << "file,crypto,data";
        if (file.endsWith(".m3u8")) args << "-allowed_extensions" << "ALL";
        args << "-i" << file;
    };
    input(index.value("file").toString());
    QStringList maps{"-map", "0:v:0", "-map", "0:a?", "-map", "0:s?"};
    if (!index.value("subtitles").toArray().isEmpty()) {
        maps.removeLast();
        maps.removeLast();
    }
    int n = 0;
    for (const auto &kind : {QStringLiteral("audio"), QStringLiteral("subtitles")}) {
        for (const auto &item : index.value(kind).toArray()) {
            const auto track = item.toObject();
            input(track.value("file").toString());
            maps << "-map" << QString::number(++n) + (kind == "audio" ? ":a:0" : ":s:0");
        }
    }
    // Keep the original video and audio. Caption titles are attached to the
    // output subtitle streams in the same order as the source's tracks.
    args << maps << "-c" << "copy";
    const auto captions = index.value("subtitles").toArray();
    for (int i = 0; i < captions.size(); ++i) {
        const auto caption = captions.at(i).toObject();
        const auto stream = QStringLiteral(":s:%1").arg(i);
        args << "-metadata" + stream << "title=" + caption.value("lang").toString();
        if (!caption.value("file").toString().endsWith(".ass"))
            args << "-c" + stream << "srt";
    }
    const auto output = QStringLiteral("merged.mkv");
    QProcess process;
    process.setWorkingDirectory(folder);
    process.setStandardOutputFile(QProcess::nullDevice());
    process.setStandardErrorFile(QProcess::nullDevice());
    process.start(program, args << output);
    if (!process.waitForStarted(10000))
        throw Error(QStringLiteral("Could not start FFmpeg."));
    QElapsedTimer timer;
    timer.start();
    while (!process.waitForFinished(150) && process.state() != QProcess::NotRunning) {
        if (CancelScope::cancelled() || timer.elapsed() > 30 * 60 * 1000) {
            process.kill();
            process.waitForFinished();
            if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
            throw Error(QStringLiteral("Merging timed out."));
        }
    }
    QFile file(QDir(folder).filePath(output));
    if (process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0 || file.size() <= 0)
        throw Error(QStringLiteral("FFmpeg could not merge this episode. Check the tracks and free space."));
    if (CancelScope::cancelled()) throw Error(QStringLiteral("Cancelled"), 499);
    QDir parent(folder);
    if (parent.cdUp()) {
        for (int i = 1; i <= 9999; ++i) {
            const auto path = parent.filePath(name + (i == 1 ? QString() : QStringLiteral(" (%1)").arg(i)) + ".mkv");
            if (QFileInfo::exists(path)) continue;
            if (file.rename(path)) return path;
            if (!QFileInfo::exists(path)) break;
        }
    }
    throw Error(QStringLiteral("Could not save the merged episode."));
#else
    Q_UNUSED(program)
    Q_UNUSED(folder)
    Q_UNUSED(name)
    Q_UNUSED(index)
    throw Error(QStringLiteral("FFmpeg unavailable."));
#endif
}

} // namespace sc::video
