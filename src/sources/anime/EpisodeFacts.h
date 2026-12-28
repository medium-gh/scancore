#pragma once

#include <QByteArray>
#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>

// What is known of a show's episodes beyond the source they play from: which
// of AniList's titles a source's show is, that title's names, pictures and
// days put onto the source's own episodes, and which are fillers.
namespace sc::anime {

// A show's title taken apart, so that "Show II", "Show 2nd Season (Dub)" and
// "Show Season 2" are one and the same.
struct ShowTitle {
    QString name;  // its letters and digits
    QString loose; // the same without what romanizations and spellings differ in
    int season = 1;
    int part = 0;
    int year = 0;
};
ShowTitle showTitle(const QString &title);
// As it is searched for: without the audio, quality and year put after it.
QString plainShowTitle(const QString &title);

// Which of `found` (AniList media) a source's show is, listed there under one
// of `titles`, with episodes up to number `last` and from `year` (0: not
// known). Empty when none is sure enough: a wrong one would name every
// episode wrongly.
QJsonObject sameShow(const QJsonArray &found, const QStringList &titles, int last = 0, int year = 0);

// Whether a site's listing is one of `titles`, written as sites for films
// and series write them: "Show (Season 2) WEB-DL 1080p [Hindi & English]".
// `season`: the one looked for (0: a film); `year`: when it came out, 0 when
// not known. A listing with nothing of that around its name is none.
bool listedAs(const QString &listing, const QStringList &titles, int season, int year = 0);

// A name that only says which one it is: "Episode 12", "EP 12", "12".
bool plainEpisodeName(const QString &name);

// The highest whole number among a source's episodes, and the lowest.
struct NumberRange {
    int first = 0;
    int last = 0;
};
NumberRange numbersOf(const QVariantList &units);
// The seasons a source counts from 1 in one list (its specials aside).
QSet<int> seasonsOf(const QVariantList &units);

// A source's episodes with the names, pictures, days and marks known for
// them, by number ("12") or by season and number ("2:5"). Their keys,
// addresses and numbers stay the source's; what is not known, too.
QVariantList dressed(const QVariantList &units, const QHash<QString, QVariantMap> &known);

// The episodes that are out (`known`, as above) and not among the files of
// `units`, by season (0: all in one list): [{season, numbers, text: "5–7,
// 13"}]. Seasons none of whose episodes are there say nothing.
QVariantList missingAmong(const QVariantList &units, const QHash<QString, QVariantMap> &known);
// The seasons of `units` nothing is known of.
QVariantList lostSeasons(const QVariantList &units, const QHash<QString, QVariantMap> &known);
// "5–7, 13".
QString ranges(const QList<int> &numbers);

// How far each of AniList's titles among a source's episodes (dressed) was
// watched: {id: highest of its own episodes among `done` (their keys)}, 0 for
// one not begun.
QHash<int, int> titlesWatched(const QVariantList &units, const QSet<QString> &done);
// An episode's number for a title of `total` episodes (0: not known): a
// source that counts on from the season before has a 13 where the title ends
// at 12, and then only how many were watched says how far it is.
int withinTotal(int number, int total, int watched);

// Which of a MyAnimeList title's episodes are fillers ("filler") or recaps
// ("recap"), from its page of them, or from Jikan's answer (a mirror of it).
struct EpisodeMarks {
    QHash<int, QString> marks;
    int rows = 0; // how many were listed
};
EpisodeMarks marksOnPage(const QByteArray &html);
EpisodeMarks marksInAnswer(const QJsonObject &answer);

} // namespace sc::anime
