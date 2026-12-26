#pragma once

#include <QHash>
#include <QList>
#include <QSet>
#include <QString>
#include <QStringList>

// Audiobooks from files on this device: which files are one book, in which
// order, and the arithmetic of a place in one. Nothing here plays or keeps
// anything (Audiobooks does), so the tests can ask it directly.
namespace sc::local {

// The folders chosen for audiobooks (the audiobookFolders setting), and
// those chosen for music (musicFolders).
QStringList audiobookFolders();
QStringList songFolders();

// One name for a folder or a file however its address is written: Android
// has one for a folder that was chosen and another for the same folder
// inside a chosen one.
QString placeKey(const QString &path);
// iPhone: the app's own folder in Files has another address after every
// update. One in it, under today's `home`; any other as it is.
QString underHome(const QString &path, const QString &home);
// `key` is `folder` or lies in it (both as placeKey gives them).
bool isWithin(const QString &key, const QString &folder);
// "content://…/tree/primary%3AMusic%2FAlbum" is "Album".
QString folderName(const QString &path);

struct BookFile {
    QString path, name;
    qint64 size = -1;
    qint64 modified = 0;
    // The folder it lies in, for one deeper than the book's own ("CD 2").
    QString folder = {};
};

// A folder and what of it plays; folders without a sound in them are left
// out, however deep.
struct BookFolder {
    QString path, name;
    QList<BookFile> files;
    QList<BookFolder> folders;
    // Its own picture (cover.jpg), as an address.
    QString art;
    bool empty() const { return files.isEmpty() && folders.isEmpty(); }
};

// Reads `path`, all the way down. Folders in `apart` (placeKeys) are left
// to whoever chose them, `seen` keeps two chosen folders from giving the
// same book twice. `wholeOnly`: a folder of music, where only .m4b are books.
BookFolder scanBooks(const QString &path, const QSet<QString> &apart, QSet<QString> &seen, bool wholeOnly = false);

struct BookGroup {
    // The folder, or the one file, that is the book.
    QString path;
    QString name;
    bool folder = false;
    QList<BookFile> files; // in the order they are heard
    QString art;
    // The folder it would become one book with (empty: none).
    QString joins;
};

// What the listener said of a folder ("split" or "join", by placeKey), and
// the books begun (their placeKeys): files that come later never split or
// join those.
struct BookChoices {
    QHash<QString, QString> shape;
    QSet<QString> begun;
};

// "CD 1", "Disc 2", "Dune - CD 03", "Part 3", or just numbers: the folders of
// one book.
bool looksLikeDiscs(const QStringList &names);
// The books in a chosen folder. A folder is one book when its folders look
// like discs, or when it has more loose files than folders and whole books
// (.m4b, or above 200 MB); else each of them is looked at by itself.
QList<BookGroup> groupBooks(const BookFolder &root, const BookChoices &choices = {});

// What a book is known by when it was moved or renamed: its files' names and
// sizes in order; empty when a size is not known.
QString printOf(const QList<BookFile> &files);

struct BookChapter {
    double start = 0;
    QString title;
};
// As files tell of them they may be out of order, double, before the start
// or past the end. The first begins at 0; nothing usable is one chapter.
// `length` 0: not known.
QList<BookChapter> cleanChapters(QList<BookChapter> chapters, double length);

struct BookPlace {
    int file = 0;
    double at = 0;
    bool operator==(const BookPlace &) const = default;
};
// So many seconds on (or back) in files of these lengths (0: not known).
// Back goes into the file before; on stops at the next one's start, so
// nothing is missed, and short of the book's end.
BookPlace movedBy(const QList<double> &lengths, BookPlace from, double seconds);
// How far through the book, 0 to 1: by time, or by files while a length is
// not known.
double partHeard(const QList<double> &lengths, BookPlace at);

} // namespace sc::local
