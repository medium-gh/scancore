#pragma once

#include <QByteArray>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

// A song's lyrics with the time of every word, where someone has timed them,
// and lyrics in other scripts spelled in Latin letters.
//
// A line: {time, text, end, words: [{at, end, text}], latin}. Everything
// after `text` is there only when known; the words' texts put together are
// the line's.
namespace sc::lyrics {

// Looks for lyrics timed word by word: {lines, credit}, or empty. Blocking.
QVariantMap wordByWord(const QString &title, const QString &artist, double duration);
// LRCLIB's: {found, lrc (timed, LRC), plain, instrumental, source}, or empty.
QVariantMap lrclib(const QString &title, const QString &artist, const QString &album, double duration);

// LRC, with the times inside a line ("<00:12.30>word") when it has them.
QVariantList fromLrc(const QString &lrc);
QVariantList fromTtml(const QString &ttml);
// KRC, unpacked. `about` gets its title line.
QVariantList fromKrc(const QString &krc, QString *about = nullptr);
QString unpackKrc(const QByteArray &packed);

// Fills in `latin` for the lines written in other scripts.
void spell(QVariantList &lines);
// Korean as it is said ("같이 사랑해요" is "gachi saranghaeyo").
QString spellKorean(const QString &text);

// Whether an answer is the song: title and artist agree, and the lengths
// are within a few seconds.
bool fits(const QString &title, const QString &artist, double duration, const QString &theirTitle, const QString &theirArtist,
          double theirDuration);

} // namespace sc::lyrics
