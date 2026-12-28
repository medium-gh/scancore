#pragma once

#include <QString>

// A library file that can no longer be read (a disk that failed, power lost
// while it was written): what is still readable moves into a new one, what is
// missing comes from the newest copies, and the damaged file is kept beside it.
namespace sc::rescue {

struct Result {
    int titles = 0; // in the library afterwards
    int copied = 0; // of them, from a copy
    QString kept;   // the damaged file
};

// Noted as it is met, to be looked at before the next start opens it: a
// whole look takes too long for every start.
void suspect(const QString &db);
bool suspected(const QString &db);

// A repair that was cut short (the device went off, the app was ended): the
// file in its place is not whole, whatever it looks like.
bool unfinished(const QString &db);

// SQLite's own look through it. No connection to it may be open.
bool damaged(const QString &db);

// Leaves the new library in `db`'s place, open (Database). Throws when even
// that is impossible.
Result repair(const QString &db);

// A copy of a library as an earlier version left it, brought up to this
// one's (Database.cpp). It is not the library that is open.
void upgrade(const QString &file);

} // namespace sc::rescue
