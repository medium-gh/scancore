#pragma once

#include "core/Http.h"

#include <QString>
#include <QUrl>

#include <functional>

namespace sc::video {

// A video kept for offline playback in `folder`: an HLS stream as a local
// playlist (video.m3u8) beside its segments, keys and init sections, played
// by mpv's HLS demuxer as it is (no re-encoding, encrypted streams stay
// encrypted); anything else as one file, downloaded in place with resume.
// Segments and partial files already there are kept, so a download that
// stopped goes on where it was. Blocking; runs on a worker, observes the
// caller's cancel flag. `progress(done, total)` reports segments or bytes.
// Bytes already present, estimated final bytes. Unknown lengths use zero.
using SizeCheck = std::function<void(qint64, qint64)>;
inline qint64 requiredBytes(qint64 have, qint64 estimate, bool merge) {
    constexpr qint64 reserve = 8 * 1024 * 1024;
    constexpr qint64 limit = (Q_INT64_C(1) << 60);
    const auto size = qBound<qint64>(0, qMax(have, estimate), limit);
    return size - qBound<qint64>(0, have, size) + (merge ? size + size / 50 : 0) + reserve;
}

struct Saved {
    QString file;
    bool hls = false;
};
Saved save(const QUrl &url, const Headers &headers, const QString &folder,
           const std::function<void(qint64 done, qint64 total)> &progress, const SizeCheck &check = {});

// A song sent in parts (HLS), as one file at `path` that any player opens:
// the parts one after another, an MP4 with an index in front of them. Not
// one that is locked, or that has no end (a station). `ending` is the file
// name's.
struct SavedSong {
    qint64 bytes = 0;
    QString ending;
};
SavedSong saveSong(const QUrl &url, const Headers &headers, const QString &path, qint64 most);

// One file from `url` into `path`, written as it arrives (`path`.part until
// complete), resuming a partial one with a Range request, as long as the file
// there is still as large as it was (`path`.part.size).
void streamToFile(const QUrl &url, const Headers &headers, const QString &path,
                  const std::function<void(qint64 done, qint64 total)> &progress, const SizeCheck &check = {});

QString ffmpeg();
QString episodeName(QString title, QString episode);
// Remux a completed download in a private temporary directory. Returns the
// new file's absolute path in its parent directory without replacing files.
QString mergeEpisode(const QString &program, const QString &folder, const QString &name, const QJsonObject &index);

// The highest variant at or below `maxHeight` of an HLS master playlist (the
// tallest when none is), as {uri, audioGroup}; for tests.
struct Variant {
    QString uri;
    QString audioGroup;
};
Variant pickVariant(const QString &master, int maxHeight = 1080);

} // namespace sc::video
