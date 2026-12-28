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

// The episode numbered `number` (AniList's numbering) in a source's list
// (oldest first): by its number, else by its place when the source numbers
// none. Empty when it has no such episode. Of one listed twice, subbed and
// dubbed, the one with `audio` ("ja": the original; empty: the first).
QString episodeNumbered(const QJsonArray &episodes, double number, const QString &audio = {});

// How the name of a video, a server or a show fits the audio asked for ("ja"
// for the original, "en", "hi", …): 1 it does, -1 it is the other kind (a
// dub when the original was asked for, a subbed one when a dub was), 0 it
// does not say. `from`: the language of the source, whose dubs are in it.
int audioFit(const QString &text, const QString &audio, const QString &from = {});

} // namespace sc::anime
