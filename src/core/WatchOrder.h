#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QString>

#include <functional>
#include <optional>

// The order to watch a show's seasons, films and specials in, or to read a
// comic's or a novel's parts in, from AniList's relations. No network here:
// what is known goes in, the order comes out, with the titles that still have
// to be asked for.
//
// A family is of one kind: shows, comics or novels. Of what AniList has beside
// a comic or a novel, much is no part of reading it: one-shots, collections,
// anthologies, crossovers and what hardly anyone reads are left out, and
// another telling of it makes no order by itself.
namespace sc::watchorder {

// AniList's titles by id, each as it answers them ({id, format, status,
// episodes, duration, startDate, relations: {edges: [{relationType, node:
// {id, type}}]}, …}). A comic or a novel says its type (MANGA) and its
// neighbours' formats.
using Titles = QHash<int, QJsonObject>;

// One more answer: its titles, and those inside their relations that came
// with relations of their own. Only what the order needs is kept.
void add(Titles &titles, const QJsonArray &media);

struct Place {
    int id = 0;
    // "" for the story itself; else how it belongs to it, in AniList's words
    // ("SIDE_STORY", "SUMMARY", "SPIN_OFF", "ALTERNATIVE", …): those can be
    // left out.
    QString kind;
};

struct Order {
    // As they came out, but never a sequel before the part it follows when
    // the two came within weeks of each other.
    QList<Place> release;
    // As the story goes. Empty when that is (all but) the same for the
    // story's own titles.
    QList<Place> story;
    // Asked for next: titles the order needs and does not know yet. Empty
    // once it is whole.
    QList<int> missing;
};

// The order `seed` is part of. `shown` leaves titles out (adult ones); they
// still join what is around them.
Order arrange(int seed, const Titles &titles, const std::function<bool(const QJsonObject &)> &shown = {});

// A title's relations as AniList gives them, each with its whole node, from
// titles kept by the time they were asked for (`kept`: by id, empty when it is
// not there): what a page has to go on while AniList does not answer.
QJsonArray keptEdges(const QJsonObject &title, const std::function<QJsonObject(int)> &kept);

// Whether a title's relations ({relationType, node: {type, format}} edges)
// make an order of two or more likely, before anything else is asked.
bool likely(const QJsonArray &edges, const std::function<bool(const QJsonObject &)> &shown = {});
// The relations a watch order shows.
bool follows(const QString &relationType);

// What AniList is asked for of a comic or a novel: what its row says, and its
// relations. `deep`: the titles next to it with theirs as well, two steps of
// the family in one answer (`add` takes both).
QString bookFields(bool deep);

// Whether a comic or a novel has one, by its own relations: what a question
// brought of them is noted (`note`), so that its page knows without asking.
// `noted` is empty when nobody said yet, or when "no" was said a month ago: it
// may have gone on since.
constexpr int kStandsAlone = 30 * 86400;
bool likely(const QJsonObject &book, const std::function<bool(const QJsonObject &)> &shown = {});
void note(const QJsonObject &book);
std::optional<bool> noted(int id);

} // namespace sc::watchorder
