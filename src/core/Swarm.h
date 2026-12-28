#pragma once

#include "core/Http.h"

#include <QHash>
#include <QString>
#include <QUrl>

#include <functional>

// Large downloads over several connections of their own at once, as many as
// the server has use for: a file in pieces, or the parts of a stream. A slow
// connection never holds the others up, and what one could not bring another
// asks for. Everything here blocks, runs on a worker thread and stops with
// the caller's cancel flag.
namespace sc::swarm {

// How many requests to have open at once. More as long as more of them bring
// more, back when they do not, and fewer when the server pushes back. Times
// are milliseconds of any clock that only goes on.
class Pace {
public:
    explicit Pace(int most, int start = 4);
    int target() const { return m_target; }
    void moved(qint64 bytes) { m_bytes += bytes; }
    // Asked a few times a second: how many are open, and whether there is
    // work for another.
    void look(qint64 now, int open, bool more);
    // The server refused one while `open` others were there.
    void pushedBack(qint64 now, int open);
    // It served none of several any more: one from here on.
    void alone(qint64 now);

private:
    void raise(qint64 now);
    void again(qint64 now);
    int m_most, m_cap, m_target;
    // From the start until more bring no more, in larger and quicker steps.
    bool m_climbing = true, m_lone = false;
    // What it was before more were tried; 0 while none are.
    int m_before = 0;
    qint64 m_bytes = 0, m_from = -1, m_settled = 0, m_hold = 0, m_wait = 10000, m_capped = 0, m_full = 0;
    double m_best = 0;
};

// One file into `path`, in pieces where the server gives any, else as it
// comes. What has arrived is kept in `path`.got (which pieces: `path`.got.map)
// and goes on from there next time, as long as the file at the address is
// still as large as it was. `progress(done, total)` and `check(have, total)`
// in bytes; -1 is an unknown total. What `check` throws ends the download.
void file(const QUrl &url, const Headers &headers, const QString &path,
          const std::function<void(qint64, qint64)> &progress, const std::function<void(qint64, qint64)> &check = {});

// `count` requests, begun in order. `take(index, response)` has each answer
// as it is there, in any order, on the calling thread; what it throws ends
// it all. One that cannot be had ends it with an Error whose message
// `failed(index, why)` words.
void parts(int count, const std::function<Request(int)> &ask, const std::function<void(int, Response &)> &take,
           const std::function<QString(int, const QString &)> &failed = {});

// While something plays from the internet, downloads leave it room.
void setGentle(bool on);

// So many bytes a second for all downloads together; 0: as fast as it goes.
void setLimit(qint64 bytes);
// For what is downloaded elsewhere: `bytes` came. Waits until it is another
// download's turn; false when it was cancelled meanwhile.
bool took(qint64 bytes);

} // namespace sc::swarm
