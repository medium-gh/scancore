#pragma once

#include "extensions/AnimeSource.h"

#include <QString>
#include <QStringList>

#include <memory>

// Shows and films from video files on this device: the folders chosen in
// Settings → Sources (the videoFolders setting), read as a show source. A
// folder is a show, its season folders seasons of it, and files side by side
// go together by the names in them ("Show - 05", "Show S01E05"); a file
// alone is a film. Any video file also opens on its own.
namespace sc::local {

inline const auto kVideosKey = QStringLiteral("aniyomi:local");

QStringList videoFolders();
bool isVideo(const QString &name);
bool isSubtitle(const QString &name);

// The one source over all of them.
std::shared_ptr<ext::AnimeSource> videoSource();
// The folders changed: looked through again when next asked.
void forgetVideos();

// What a video file's name says. "[Group] Show Name - S2 - 05v2 [1080p]":
// title "Show Name", season 2, number 5.
struct VideoName {
    QString title;
    QString episode;      // its own name, after the number
    double number = -1;   // -1: none in it
    double last = -1;     // the last of several in one file ("E01-E02")
    int season = -1;
    int year = 0;
    bool guessed = false; // a number that may be part of the title
    bool marked = false;  // a group's tag, a quality or a codec: a release, not somebody's own recording
};
VideoName readVideoName(const QString &fileName);
// "Season 2", "S02", "Specials": the season a folder is of its show, or -1.
int seasonOfFolder(const QString &name);

// The shows of the folders, for looking up what they are.
struct OwnShow {
    struct Part {
        int season = -1; // -1: its files name none
        int files = 0;
        QList<double> numbers;
    };
    QString url; // as the source lists it
    QString title;
    QString other; // what its files call it, where that is another name
    int year = 0;
    bool film = false;
    // Named the way shows are, not like somebody's own recordings: those are
    // nobody else's business by their names.
    bool named = false;
    QList<Part> parts; // by season
};
QList<OwnShow> ownShows(bool fresh = false);
// Its episodes as an anime's units: {number, season, episode}.
QVariantList unitsOf(const OwnShow &show);

} // namespace sc::local
