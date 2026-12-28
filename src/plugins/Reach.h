#pragma once

#include <QByteArray>
#include <QString>
#include <QUrl>

namespace sc::plugins {

// Why code from a repository (plugins, Mana sources) may not open an
// address: it reaches sites on the internet only, over http(s), never this
// device, its network or SCANCORE's own site. Empty when it may.
QString refusal(const QUrl &url);

// refusal(), and where the name leads: an address written another way
// (2130706433, ::ffff:127.0.0.1) or a public name that resolves to this
// device or its network is refused too. Asked for every redirect as well
// (Request::guard), so a site cannot send a plugin on to such places, or to
// SCANCORE's own site with the account's session. Blocking.
QString reachRefusal(const QUrl &url);

// The charset a content type names, and text read in one (UTF-8 when it
// names none, or one Qt does not know).
QString charsetOf(const QByteArray &contentType);
QString decodeText(const QByteArray &bytes, const QString &label);

} // namespace sc::plugins
