#pragma once

#include <QByteArray>
#include <QList>
#include <QString>

#include <functional>
#include <optional>

// A ZIP file read in parts. What it holds is listed at its end and every file
// in it stands by itself, so a page of a comic that is somewhere else (a
// server, a download that has only begun) needs its own bytes only.
namespace sc::zip {

struct Part {
    QString name;
    // Where its header starts, and how many bytes it takes, packed and not.
    qint64 at = 0, packed = 0, size = 0;
    // 0: as it is, 8: deflated.
    int method = 0;
    // The name and what follows it, as long as the list at the end says.
    int before = 0;
};

// `length` bytes from `from` (fewer at the file's end); throws sc::Error.
using Read = std::function<QByteArray(qint64 from, qint64 length)>;

// How much of the end is asked for first.
constexpr qint64 kTail = 22 + 65535;

// The files (no folders) of a ZIP of `size` bytes; none when it is no ZIP,
// or one that cannot be read in parts (locked, cut into several files).
std::optional<QList<Part>> list(qint64 size, const Read &read);

// One file's bytes; throws sc::Error when they are damaged or more than `most`.
QByteArray unpack(const Part &part, const Read &read, qint64 most);

// Deflated bytes unpacked: `expected` of them, `most` at the most (`tooLarge`
// then, and nothing). A damaged one gives as much as could be read.
QByteArray inflated(const QByteArray &packed, qint64 expected, qint64 most, bool *tooLarge = nullptr);

// Whether deflated files can be read in this build.
bool canInflate();

// A part as the end of an address ("zip=120-3000-4000-8-36.jpg"), and back.
QString mark(const Part &part);
std::optional<Part> marked(const QString &fragment);

} // namespace sc::zip
