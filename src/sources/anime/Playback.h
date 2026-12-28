#pragma once

#include <QJsonArray>
#include <QJsonObject>
#include <QVariant>

namespace sc::anime {

// How an episode from an anime source starts playing; the rules, apart from
// the calls (Anime.cpp).

// A video for QML (AnimeSource.h describes it), with its chapters
// (openings, endings, recaps) as AniSkip-style skips: [{type: op | ed |
// recap | mixed-op, start, end}].
QVariantMap videoMap(const QJsonObject &video);
QVariantList videoList(const QJsonArray &videos);

// What plays first, as Aniyomi picks it, over hosters as Anime.videos()
// lists them: the first preferred video of a hoster that answered, else
// the first with an address, else the first that can still get one.
// Videos that need a local server (which SCANCORE does not run) are passed
// over. {hoster, video} indexes, or null.
QVariant bestVideo(const QVariantList &hosters);
// How high a video is, as its name says ("1080p", "4K"); 0 when it does not.
int heightNamed(const QString &name);
// Only the videos of the highest quality up to `height`, or of the lowest
// there is above it; a stream that names none (it may have several) stays
// where nothing fits. 0: all of them.
QVariantList withinHeight(const QVariantList &hosters, int height);

// The episode numbered `number` (AniList's numbering) in a source's list
// (oldest first): by its number, else by its place when the source numbers
// none. Empty when it has no such episode. Of one listed twice, subbed and
// dubbed, the one with `audio` ("ja": the original; empty: the first).
QString episodeNumbered(const QJsonArray &episodes, double number, const QString &audio = {});

// The same in a list that can hold several seasons: with more than one of
// them, episode `episode` of `season`; else by its number alone. A film
// (`season` 0): the first there is.
QString episodeAt(const QJsonArray &episodes, int season, double episode);

// What a viewer typed to find subtitles: "Dark S1 E3", "Dark 1x03", "Dune
// (2021)", "Frieren Episode 12". What it does not say is -1 (the year: 0).
struct Wanted {
    QString title;
    int season = -1;
    int episode = -1;
    int year = 0;
};
Wanted wantedOf(const QString &typed);

// The language a subtitle says it is in, as a two-letter code: "eng",
// "English [CC]", "Spanish - Latin", "pt-BR"; empty when it says none.
QString subtitleCode(const QString &name);

// What kind of subtitle file it is, by what is in it ("srt", "vtt", "ass",
// "sub"); empty when it is none.
QString subtitleKind(const QByteArray &file);

// How the name of a video, a server or a show fits the audio asked for ("ja"
// for the original, "en", "hi", …): 1 it does, -1 it is the other kind (a
// dub when the original was asked for, a subbed one when a dub was), 0 it
// does not say. `from`: the language of the source, whose dubs are in it.
int audioFit(const QString &text, const QString &audio, const QString &from = {});

} // namespace sc::anime
