#pragma once

#include <QByteArray>
#include <QFileInfo>
#include <QString>

namespace sc {

// What kind of file a song is, as a speaker or TV wants it named: from its
// first bytes, else what its server calls it, else its name.
inline QString soundType(const QByteArray &head, const QByteArray &said, const QString &path) {
    const auto byte = [&](int i) { return i < head.size() ? quint8(head.at(i)) : 0; };
    if (head.startsWith("#EXTM3U"))
        return QStringLiteral("application/x-mpegURL");
    if (head.startsWith("ID3"))
        return QStringLiteral("audio/mpeg");
    if (head.startsWith("OggS"))
        return QStringLiteral("audio/ogg");
    if (head.startsWith("fLaC"))
        return QStringLiteral("audio/flac");
    if (head.startsWith("RIFF") && head.mid(8, 4) == "WAVE")
        return QStringLiteral("audio/wav");
    if (head.startsWith("FORM") && head.mid(8, 3) == "AIF")
        return QStringLiteral("audio/aiff");
    if (head.mid(4, 4) == "ftyp")
        return QStringLiteral("audio/mp4");
    if (head.startsWith("\x1a\x45\xdf\xa3"))
        return QStringLiteral("audio/webm");
    // A frame with no tag before it: ADTS is AAC, the rest is MP3.
    if (byte(0) == 0xFF && (byte(1) & 0xF6) == 0xF0)
        return QStringLiteral("audio/aac");
    if (byte(0) == 0xFF && (byte(1) & 0xE0) == 0xE0)
        return QStringLiteral("audio/mpeg");
    const auto name = said.split(';').first().trimmed().toLower();
    if (name.contains("mpegurl"))
        return QStringLiteral("application/x-mpegURL");
    if (name == "application/ogg")
        return QStringLiteral("audio/ogg");
    if (name.startsWith("audio/"))
        return QString::fromLatin1(name);
    if (name == "video/mp4" || name == "video/webm")
        return QStringLiteral("audio/") + QString::fromLatin1(name.mid(6));
    const auto suffix = QFileInfo(path).suffix().toLower();
    if (suffix == QLatin1String("m3u8"))
        return QStringLiteral("application/x-mpegURL");
    if (suffix == QLatin1String("m4a") || suffix == QLatin1String("mp4") || suffix == QLatin1String("m4b"))
        return QStringLiteral("audio/mp4");
    if (suffix == QLatin1String("ogg") || suffix == QLatin1String("oga") || suffix == QLatin1String("opus"))
        return QStringLiteral("audio/ogg");
    for (const auto *known : {"flac", "wav", "aac", "webm"})
        if (suffix == QLatin1String(known))
            return QStringLiteral("audio/") + suffix;
    return QStringLiteral("audio/mpeg");
}

// How the parts of a song in HLS come, for a Chromecast, which has to be
// told; "" when the playlist does not say (one of playlists).
inline QString soundSegments(const QByteArray &playlist) {
    if (playlist.contains("#EXT-X-STREAM-INF") || !playlist.contains("#EXTINF"))
        return {};
    if (playlist.contains("#EXT-X-MAP"))
        return QStringLiteral("fmp4");
    for (const auto &line : playlist.split('\n')) {
        const auto part = line.trimmed();
        if (part.isEmpty() || part.startsWith('#'))
            continue;
        const auto path = part.left(part.indexOf('?') < 0 ? part.size() : part.indexOf('?')).toLower();
        if (path.endsWith(".mp3"))
            return QStringLiteral("mp3");
        if (path.endsWith(".aac"))
            return QStringLiteral("aac");
        if (path.endsWith(".m4s") || path.endsWith(".mp4") || path.endsWith(".m4a"))
            return QStringLiteral("fmp4");
        break;
    }
    return QStringLiteral("ts");
}

} // namespace sc
