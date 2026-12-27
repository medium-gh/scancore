#pragma once

#include <QString>
#include <QVariantList>

#include <functional>

namespace sc::ext {
class AnimeSource;
}
namespace sc::comics {
class Source;
}
namespace sc::novels {
class Source;
}

// Diagnostics: one source asked for everything a reader would, step after
// step, so that it is plain where it stops working. Nothing is kept of it, and
// nothing kept is used. Blocking.
namespace sc::sourcetest {

// [{step, state, ms, count, error, verifyUrl}]. `step`: "popular", "search",
// "details", "chapters", "episodes", "pages", "picture", "text", "videos" or
// "subtitles";
// `state`: "left" (not asked, or not yet), "busy", "ok", "none" (it answered
// with nothing) or "failed". `told` hears of every change.
using Told = std::function<void(const QVariantList &steps)>;

QVariantList run(comics::Source &source, const Told &told = {});
QVariantList run(novels::Source &source, const Told &told = {});
QVariantList run(ext::AnimeSource &source, const Told &told = {});
// The source of that key, whichever kind it is. Throws when there is none.
QVariantList run(const QString &key, const Told &told = {});

// What a title is searched by: its first two words, without marks around them.
QString words(const QString &title);

} // namespace sc::sourcetest
