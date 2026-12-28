#pragma once

#include <QJsonObject>
#include <QString>
#include <QVariantMap>

namespace sc::discord {

// What Discord shows for `what`: {media: "comic", "novel", "anime" or
// "music", title, unit (a chapter or episode, a song's artists), album,
// cover, link, start and end (ms since 1970, 0 when not known), paused}.
// `hide`: only what kind of thing it is.
QJsonObject activity(const QVariantMap &what, bool hide);

// The same for Discord's Android app. It passes a status on as it comes: the
// name and the logo, which Discord on a computer looks up by itself, have to
// be in it ("Game" and a question mark without them).
QJsonObject forAndroid(QJsonObject activity);

// `cover` when Discord can fetch it by itself: pictures of the open
// catalogues and music services. Others (a source's own, a file) are kept
// to the reader's device: empty.
QString publicCover(const QString &cover);

} // namespace sc::discord
