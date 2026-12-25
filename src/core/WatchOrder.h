#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QList>
#include <QString>

#include <functional>

// The order to watch a show's seasons, films and specials in, from AniList's
// relations. No network here: what is known goes in, the order comes out,
// with the titles that still have to be asked for.
namespace sc::watchorder {

// AniList's titles by id, each as it answers them ({id, format, status,
// episodes, duration, startDate, relations: {edges: [{relationType, node:
// {id, type}}]}, …}).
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

// Whether a title's relations ({relationType, node: {type, format}} edges)
// make an order of two or more likely, before anything else is asked.
bool likely(const QJsonArray &edges, const std::function<bool(const QJsonObject &)> &shown = {});
// The relations a watch order shows.
bool follows(const QString &relationType);

} // namespace sc::watchorder
