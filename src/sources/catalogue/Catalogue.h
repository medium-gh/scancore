#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonObject>
#include <QUrlQuery>
#include <QList>
#include <QString>
#include <QStringList>
#include <QVariantMap>

#include <memory>

namespace sc::catalogue {

// One title in a tracker's catalogue. Comics and novels opened from it keep
// the entry (series.extra), so tracking and comments know the title whichever
// source it is read on.
struct Entry {
    QString catalog;       // "comick", "anilist", "mal", "novelupdates"
    QString id;            // the title's id in that catalogue
    QString media;         // "comic" or "novel"
    QString title;
    QStringList titles;    // every name the catalogue knows, title first
    QString cover;
    QString type;          // Manga, Manhwa, Manhua, Novel, Light novel
    QString status;        // Ongoing, Completed, Cancelled, Hiatus
    int year = 0;
    QString lastChapter;
    QString rating;
    QString author;
    QString description;
    QString slug;          // Comick's page name
    QString url;           // the title's page on the catalogue's site
    bool adult = false;
    // Its newest chapter came out then (seconds; 0: not said).
    qint64 updatedAt = 0;
    // The same title on the trackers: {"comick": hid, "anilist": id, "mal": id}.
    QVariantMap ids;

    QVariantMap toMap() const;
    static Entry fromMap(const QVariantMap &map);
};

struct Shelf {
    // Shown under a translated title chosen by key (Router.shelfTitle):
    // trending, ongoing, newfollow, updated, popular, top, newest, manhwa, manga,
    // manhua, season, finished, completed, lightnovels.
    QString key;
    QList<Entry> entries;
    // The whole list is there a page at a time (Catalogue::list, "See all").
    bool more = false;
    // That list is by period ("7", "30" or "90" days; the shelf is the week's).
    bool periods = false;
    // It was asked for and nothing came: the last copy goes here.
    bool missed = false;
};

// One page of a shelf's whole list.
struct ListPage {
    QList<Entry> entries;
    bool hasNext = false;
};

// Browsing and "search everything" through a tracker's catalogue, chosen per
// media in Settings → Connections. Every call blocks; run on a worker.
class Catalogue {
public:
    virtual ~Catalogue() = default;

    virtual QString key() const = 0;
    virtual QString label() const = 0;
    // "comic" or "novel".
    virtual bool supports(const QString &media) const = 0;
    virtual QList<Shelf> shelves(const QString &media, bool mature) = 0;
    // A shelf's whole list (`key` as in Shelf), `page` from 1. `period`:
    // "7", "30" or "90" for a shelf with periods, else ignored. Throws for a
    // shelf without one (Shelf::more false).
    virtual ListPage list(const QString &media, const QString &key, int page, bool mature, const QString &period);
    // `filters`: the catalogue's own search filters (Comick's, see
    // comickQuery); the others take none. An empty query browses by them.
    virtual QList<Entry> search(const QString &media, const QString &query, bool mature,
                                const QVariantMap &filters) = 0;
    // Every name of a title; shelf entries can carry only one.
    virtual QStringList names(const Entry &entry) { return entry.titles; }
    // Adds what the lists leave out of a title: what it is about, who wrote
    // it, its genres. False when this catalogue cannot say.
    virtual bool fill(Entry &, QStringList & /*genres*/) { return false; }
};

// The catalogue the user browses a media with (settings "catalogComic" and
// "catalogNovel"): comick, anilist, mal, novelupdates or none. Safe on any thread.
QString chosen(const QString &media);

// Known catalogue or null for an unknown key or a catalogue this
// build cannot use (MyAnimeList without its client id).
std::shared_ptr<Catalogue> byKey(const QString &key);
// Where AniList says a title can be read (its "external links": official
// sites such as WEBTOON editions and Naver Webtoon). Cached for a week;
// empty when AniList is unreachable.
// What AniList's readers recommend after a title: by its AniList id, else
// by searching its name. Comics or novels as `media`, adult ones only when
// `mature`. Cached for a day; empty when AniList is unreachable or does
// not know the title.
QList<Entry> related(const QString &media, int anilistId, const QString &title, bool mature);
// Who is in a title, the main ones first: [{id, title (the name), cover,
// role ("main", "supporting" or empty), link}]. A comic with a Comick entry
// (`hid`, and its `slug` when known) is asked for there; else, and for novels
// and anime, AniList is, by its id or by the very name. `anilistFirst` asks
// AniList's entry before Comick's. Cached for a day; empty when nobody
// knows or answers.
QVariantList characters(const QString &media, int anilistId, const QString &title, const QString &hid = {}, const QString &slug = {},
                        bool anilistFirst = false);
// What AniList says of a character of its own, by their page there, without
// what would spoil the story. Empty for others'. Kept for a week.
QString characterAbout(const QString &link);
QString withoutSpoilers(const QString &text);
// A title's number on AniList by its number on MyAnimeList; 0 when it is not
// there or did not answer.
int anilistIdForMal(const QString &media, int malId);
// The novels these comics were made from, as AniList answers them, by the
// comic's number there: empty for one made from none. A week in the cache.
QHash<int, QJsonObject> sourceNovels(const QList<int> &comics);
// All that is known of a title, for its page while no source has it: its own
// catalogue's words, AniList's where that has none, and only what the entry
// says already when neither answers. The entry's map with its genres; kept
// for a day.
QVariantMap about(const Entry &entry);
// AniList's cover and page of a title ("comic", "novel" or "anime"), by its
// id there or its very name: {cover, link}, for showing it elsewhere. Empty
// for one it does not know and for adult ones. Kept for a week.
QVariantMap openCard(const QString &media, int anilistId, const QString &title);
// The catalogue for a media: the chosen one when it has that media, else
// AniList. Null when the user chose none.
std::shared_ptr<Catalogue> forMedia(const QString &chosen, const QString &media);
// MyAnimeList's public reads need SCANCORE's client id (set by main()).
void setMalClientId(const QString &id);
bool malAvailable();

// Comick's search query for a title and the filter sheet's choices
// (CatalogueFilters.qml): {sort, status, completed, showall, time, from, to,
// minimum, maximum, rating, country: [], demographic: [], genres: {slug: 1
// include | 2 exclude}, tags: {slug: {state, title}}, content: {rating:
// 1 | 2}, violence: {rating: 1 | 2}}.
QUrlQuery comickQuery(const QString &query, const QVariantMap &filters, bool mature = false);

// Parsers, public for the offline tests.
Entry comickEntry(const QJsonObject &comic);
QList<Entry> comickEntries(const QJsonArray &array, bool mature);
// A title's own page on Comick ({comic, authors, …}), its genres apart.
Entry comickPage(const QJsonObject &page, QStringList &genres);
Entry anilistEntry(const QJsonObject &media);
// Characters by their name, or the best known of all for an empty `query`:
// as in characters(), with `from` (what they are from) instead of a role.
// Those of a title for adults only when `mature`.
QVariantList findCharacters(const QString &query, bool mature);
QVariantList anilistPeople(const QJsonArray &characters, bool mature);
// The people of a title, as characters() gives them.
QVariantList anilistCharacters(const QJsonObject &media);
QVariantList comickCharacters(const QJsonObject &answer);
Entry malEntry(const QJsonObject &node);
// The lists in Comick's /top answer by shelf key, the lists by period as
// "key|7", "key|30" and "key|90" (the key alone is the week's); without
// adult content unless mature.
QHash<QString, QList<Entry>> comickTopLists(const QJsonObject &top, bool mature);
// Comick's shelves in the order they show, `size` titles each: lists from
// /top (`top`, as comickTopLists gives them) and searches (`searched`, by
// key). Keys with nothing are left out, but those in `missed` (an empty name
// for all of /top) keep their place.
QList<Shelf> comickShelves(const QHash<QString, QList<Entry>> &top, const QHash<QString, QList<Entry>> &searched, int size = 24,
                           const QStringList &missed = {});
// The search behind one of Comick's searched shelves ("ongoing": the most
// followed of those still coming out, …); empty for a key that is not one.
QUrlQuery comickListQuery(const QString &key, int page, int limit, bool mature);
// Comick's shelf keys whose lists are searches, in order.
QStringList comickSearchedKeys();

} // namespace sc::catalogue
