#pragma once

#include <QByteArray>
#include <QIODevice>
#include <QString>
#include <QStringList>

// What a music file says about itself: ID3 (MP3), Vorbis comments (FLAC,
// Ogg Vorbis, Opus) and iTunes atoms (M4A, M4B), read from the few places that
// hold them, never the whole file.
namespace sc::local {

struct AudioTags {
    QString title;
    QStringList artists;
    QString album;
    QString albumArtist;
    // Unsynced lyrics kept in the file (often LRC text).
    QString lyrics;
    int track = 0;
    int disc = 0;
    // Seconds, 0 when the file does not say.
    double duration = 0;
    // The embedded picture (the front cover when there are several).
    QByteArray art;
};

// A song, or a part of an audiobook.
bool isAudio(const QString &name);
// Always an audiobook (.m4b), never a song: isAudio leaves it out.
bool isBookFile(const QString &name);

// `name` picks the format by its extension (content:// addresses have
// none in the path). The picture is kept only with `wantArt`.
AudioTags readAudioTags(QIODevice &file, const QString &name, bool wantArt);
AudioTags readAudioTags(const QString &path, const QString &name, bool wantArt);

// Keeps a file's embedded picture in the cache for as long as the file is
// the same (`stamp`: its size and time); its address, or nothing.
QString saveArt(const QString &path, const QString &stamp, const QByteArray &art);
// "cover.jpg", "folder.png"…: the picture of all that lies beside it.
bool isFolderArt(const QString &name);

} // namespace sc::local
