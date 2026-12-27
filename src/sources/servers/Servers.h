#pragma once

#include "core/Http.h"
#include "sources/comics/ComicSource.h"
#include "sources/novels/NovelSource.h"

#include <QList>
#include <QString>
#include <QStringList>
#include <memory>

namespace sc::ext {
class AnimeSource;
}

namespace sc::servers {

// The reader's own servers (Settings → Sources → Your servers): Komga,
// Kavita, Suwayomi and OPDS catalogues (Opds.h), each a comic source keyed
// "server-<id>" (OPDS also a novel source), and Jellyfin (Jellyfin.cpp),
// an anime source keyed "aniyomi:server-<id>". Not
// part of the bundled sites: they are the reader's own libraries. Covers
// and pages are plain links on the server with the referer
// "server:<id>", so the image cache asks for them with the server's login
// (registerImages) and no password is ever kept in a link.
struct Server {
    QString id;
    QString kind; // "komga", "kavita", "suwayomi", "opds", "jellyfin", "emby" or "addon"
    QString label;
    // Up to the server's root, no trailing slash; an OPDS catalogue's own
    // feed address.
    QString url;
    QString username;
    QString password;
    // Kavita: an API key from the user's Kavita settings (instead of a
    // username and password).
    QString apiKey;
    // An add-on (addons/Addon.h) may be told what is played and added to
    // the library: only when the reader allowed it.
    bool events = false;
    // An add-on's catalogues the reader does not want ("movie/top").
    QStringList hiddenCatalogues;
};

// An address as typed, with how it is asked: at home (a private address, a
// name of the home's own) http, for hardly a server there has a certificate;
// on the internet https, so no password goes out readable.
QString withScheme(const QString &typed);

QList<Server> load();
void save(const QList<Server> &servers);
std::optional<Server> byId(const QString &id);

// The headers that log in to `server` (Basic for Komga and Suwayomi, a
// token from logging in for Kavita and Jellyfin, kept for its lifetime).
// Throws on a refused login.
Headers authHeaders(const Server &server, bool fresh = false);

std::unique_ptr<comics::Source> createSource(const Server &server);
// OPDS catalogues also hold books (EPUB): the novels' side of the server.
std::unique_ptr<novels::Source> createNovelSource(const Server &server);
// Jellyfin and add-ons: their shows and films as an anime source; nothing
// for the others.
std::unique_ptr<ext::AnimeSource> createAnimeSource(const Server &server);
Headers jellyfinHeaders(const Server &server, bool fresh);
// Jellyfin or Emby.
bool isVideoServer(const QString &kind);
void forgetJellyfinLogins();
// Where an episode of a Jellyfin server got to (or that it was watched),
// sent to the server so its other apps resume there. `episodeUrl` as the
// source lists it; other sources are ignored. Blocks; failures are only
// logged. Calls in quick succession are thinned out.
void videoWatched(const QString &sourceKey, const QString &episodeUrl, double seconds, bool completed);

// A chapter finished in SCANCORE is marked read on the server too (as
// Mihon's Komga and Kavita trackers do). Blocks (call it in the
// background); failures are only logged. `sourceKey` "server-<id>"; other sources are ignored.
void chapterRead(const QString &sourceKey, const QString &seriesUrl, const QString &chapterUrl, const QString &number);

// Komga and Kavita as trackers for series read from other sources (as
// Mihon's are): the server's series by title ([{id, title, titles,
// detail, total}]), and one moved forward so every chapter up to
// `progress` is read. Blocking; throw Error.
QVariantList trackerSearch(const Server &server, const QString &title);
void trackerPush(const Server &server, const QVariant &id, int progress);

// Lets the image cache fetch "server:<id>" images with their login. Once.
void registerImages();
// `length` bytes of a file on a server from `from` (from its end when below
// 0), and how large it is. Throws, also when the server sends whole files only.
QByteArray bytesOf(const QUrl &url, const Headers &headers, qint64 from, qint64 length, qint64 *size = nullptr);

} // namespace sc::servers
