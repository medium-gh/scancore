#pragma once

#include <QJsonArray>
#include <QString>
#include <QStringList>
#include <QUrl>

// Subtitles from OpenSubtitles.com, with the key the viewer has there
// (setting "openSubtitlesKey"): looked for and fetched only when asked to.
namespace sc::opensubs {

struct Wanted {
    QString imdb; // "tt0903747"; of a show, the show's
    int tmdb = 0;
    QString name; // when there is no id
    int year = 0;
    int season = 0; // 0: a film
    int episode = 0;
    QStringList languages; // "en", "pt"
    QString hash; // of the file (OpenSubtitles' own kind)
};

// [{url: "opensubtitles:123", lang, name (the release it was made for), from,
// hi, forced, same (made for this very file)}]. Blocking; throws Error.
QJsonArray search(const QString &key, const Wanted &wanted);
// Where that one is to be had now: counts towards the day's downloads.
QUrl fileAddress(const QString &key, const QString &url);
bool isOne(const QString &url);

// How well subtitles made for `release` fit a video called `playing`:
// 100 the same name, less for the same group, source and size.
int fits(const QString &playing, const QString &release);

} // namespace sc::opensubs
