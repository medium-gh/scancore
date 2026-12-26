#pragma once

#include <QList>
#include <QPair>
#include <QString>

// The user's own files keep their place, lists and notes when they are
// renamed or moved within the chosen folders: what was read or saved is
// known again by its size and time (or name), a folder by what is in it.
namespace sc::local {

// What tells a file or a folder again.
struct Print {
    QString path;
    QString name;
    bool dir = false;
    qint64 size = -1;
    qint64 modified = 0;
    QString inside; // a folder's: the names and sizes in it, as one short text
};
Print printOf(const QString &path, const QString &name, bool dir, qint64 size, qint64 modified);

// Which of those gone is which of those that are new, as {old, new} places in
// the lists. Only where exactly one fits the other, both ways.
QList<QPair<int, int>> samePlaces(const QList<Print> &gone, const QList<Print> &fresh);

// Looks at the own titles that were read or saved: remembers their prints,
// and carries those whose file has gone over to where it is now. The ids that
// changed, {old, new}. A folder that cannot be read (a card that is out) moves
// nothing. Any thread; takes a moment on big folders.
QList<QPair<QString, QString>> followMoves();

} // namespace sc::local
