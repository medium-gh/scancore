#pragma once

#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>

namespace sc {

class Comics : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit Comics(QObject *parent = nullptr) : QObject(parent) {}

    // [{key, label, enabled, disabledReason, nsfw, hasLatest}]
    Q_INVOKABLE QVariantList sources() const;
    // The same for the built-in sources only (not extensions', of which
    // readers have hundreds), and every source's key.
    Q_INVOKABLE QVariantList builtinSources() const;
    Q_INVOKABLE QStringList sourceKeys() const;
    // The content languages of the enabled sources: [{value, label}].
    Q_INVOKABLE QVariantList languages() const;
    Q_INVOKABLE QString sourceLabel(const QString &key) const;
    Q_INVOKABLE QString sourceForUrl(const QString &url) const;
    Q_INVOKABLE QString seriesId(const QString &url) const;

    // {comics: [...], providers: [{source, label, ok, count, error}]}
    Q_INVOKABLE sc::Task *search(const QString &query, const QString &source = QStringLiteral("all"));
    // Titles from the comic catalogue the user chose (Comick, AniList or
    // MyAnimeList), which knows far more series and their other
    // names than any one source: {comics: [{catalog, catalogId, hid, title,
    // titles, cover, type, status, year, ids, ...}], catalog, label}.
    // `filters`: Comick's search filters (Catalogue.h, comickQuery); with
    // them an empty query browses. `catalogKey`: a catalogue other than the
    // chosen one ("comick" while Comick's filters are on).
    Q_INVOKABLE sc::Task *catalog(const QString &query, const QVariantMap &filters = {}, const QString &catalogKey = {});
    // Comick's genres ([{slug, name, group, count}]) and tags ([{slug,
    // title, count}]: the 300 most used, or with `all` every one, about
    // 9,500), cached for a day.
    Q_INVOKABLE sc::Task *comickGenres();
    Q_INVOKABLE sc::Task *comickTags(bool all = false);
    // That catalogue's shelves: {catalog, label, shelves: [{key, items,
    // more, periods}]}; `more`: catalogList has the whole list.
    Q_INVOKABLE sc::Task *catalogFeeds(bool mature = false, bool refresh = false);
    // A catalogue's title (comic or novel) for its page while no source has
    // it: {series: the entry with its description, author and genres,
    // chapters: []}. What the entry says already when nothing answers.
    Q_INVOKABLE sc::Task *about(const QVariantMap &entry);
    // Titles readers of `series` went on to (AniList's recommendations, by
    // the AniList id it carries or its name), as catalogue entries for
    // ReadFromDialog. `media`: "comic" or "novel".
    Q_INVOKABLE sc::Task *related(const QVariantMap &series, const QString &media = QStringLiteral("comic"));
    // Who is in `series`, the main ones first (catalogue::characters), from
    // the catalogue it is linked to. `media`: "comic", "novel" or "anime".
    Q_INVOKABLE sc::Task *characters(const QVariantMap &series, const QString &media = QStringLiteral("comic"));
    // What is said of a character on their page (`link`), as text; empty when
    // nothing is (catalogue::characterAbout).
    Q_INVOKABLE sc::Task *characterAbout(const QString &link);
    // Characters by name, or the best known (catalogue::findCharacters).
    Q_INVOKABLE sc::Task *findCharacters(const QString &query);
    // For you: what readers of the series read most lately went on to,
    // most recommended first, without what is already read or in the
    // library, or was set aside. Each entry has "because" (the series it
    // came from) and "forYou" true. `media`: "comic" or "novel".
    Q_INVOKABLE sc::Task *forYou(const QString &media = QStringLiteral("comic"));
    // Leaves an entry out of For you from now on.
    Q_INVOKABLE void notInterested(const QVariantMap &entry);
    // A shelf's whole list a page at a time ("See all"): {items, hasNext,
    // catalog, label}. `period`: "7", "30" or "90" days for a shelf with
    // periods.
    Q_INVOKABLE sc::Task *catalogList(const QString &key, int page, const QString &period = {});
    // Where a catalogue title can be read: the series on SCANCORE's sources
    // listed under any of its names, content language first, without
    // taken-down ones. {matches: [{source, sourceLabel, language, preferred,
    // url, title, cover}], contentLanguage}
    // Finds a catalogue title on the sources: those "All sources" searches,
    // or with `language`, every source in that language (built-in ones
    // switched off for their language too).
    // Only built-in sources by default: one tap must not wait on every
    // installed extension. `scope` "extensions": every installed extension,
    // in any language (moving a series); a source key: that source alone
    // (an extension the reader picked).
    Q_INVOKABLE sc::Task *resolve(const QVariantMap &item, const QString &language = QString(), const QString &scope = QString());
    // Whether an extension for comics is installed and on.
    Q_INVOKABLE bool hasExtensions() const;
    Q_INVOKABLE bool isExtension(const QString &sourceKey) const;
    // Languages other than the content language that have comic sources:
    // [{value, label, count}], English first, then most sources first.
    Q_INVOKABLE QVariantList otherLanguages() const;
    // {series: {...}, chapters: [...], offline: bool, error?: string}
    Q_INVOKABLE sc::Task *series(const QString &url, const QVariantMap &summary = {});
    // {panels: [{url, width, height}], referer, offline}
    Q_INVOKABLE sc::Task *panels(const QString &chapterUrl, const QString &seriesId = QString(),
                                 const QString &unitKey = QString(), const QString &chapterName = QString(),
                                 const QVariantList &alternates = {});
    // One source by itself, a page at a time: "popular", "latest" or
    // "search" (with `query` and the states of its filters).
    // {items: [...], hasNextPage}
    Q_INVOKABLE sc::Task *browse(const QString &source, const QString &listing, int page,
                                 const QString &query = QString(), const QVariantList &filters = {}, bool refresh = false);
    // Its search filters as its extension describes them: [{type, name,
    // values, state, filters}] (header, separator, select, text, checkbox,
    // tristate, sort, group).
    Q_INVOKABLE sc::Task *filters(const QString &source);
    // Popular or latest source titles: {items, more, failed, sources, updates (alias for items)}
    Q_INVOKABLE sc::Task *latest(int limit = 40, bool refresh = false, const QString &scope = QStringLiteral("all"),
                               const QString &listing = QStringLiteral("latest"));

    Q_INVOKABLE QString imageReferer(const QString &url) const;
    // The reader's own servers (Settings → Sources → Your servers):
    // [{id, kind, label, url, username, hasPassword, hasKey}] (no secrets).
    Q_INVOKABLE QVariantList servers() const;
    // Adds or changes one ({id?, kind, label, url, username, password,
    // apiKey}; an empty password or key keeps the saved one). Returns its id.
    Q_INVOKABLE QString saveServer(const QVariantMap &server);
    Q_INVOKABLE void removeServer(const QString &id);
    // The add-ons among them, as addons::about has them, from what was last
    // heard of each.
    Q_INVOKABLE QVariantList addons() const;
    // The same of one that is asked now, by its id, or by its address before
    // it is added. Fails with why it cannot be reached.
    Q_INVOKABLE sc::Task *askAddon(const QString &idOrAddress);
    // Lets an add-on hear what is played and added to the library (or not).
    Q_INVOKABLE void setServerEvents(const QString &id, bool allowed);
    // Moves an add-on up (-1) or down (1) among the others: the order their
    // streams and catalogues are asked and listed in.
    Q_INVOKABLE void moveAddon(const QString &id, int by);
    // Shows one of an add-on's catalogues, or leaves it out.
    Q_INVOKABLE void setAddonCatalogue(const QString &id, const QString &catalogue, bool on);
    // Logs in and searches once: {ok, count} or fails with why; Jellyfin
    // also {video: true, more} (its first page of shows and films).
    Q_INVOKABLE sc::Task *testServer(const QString &id);
    // The series' page on its site, for "Open on the website".
    Q_INVOKABLE sc::Task *webUrl(const QString &url);
    // Warms the image cache for the first pages of an upcoming chapter.
    Q_INVOKABLE void prefetch(const QVariantList &panels, const QString &referer, int count = 6);
    // Whether a page's picture is on this device, so showing it asks no site.
    Q_INVOKABLE bool pageHere(const QString &url) const;

    // Catalogue helpers shared with Novels (blocking).
    static QVariantMap catalogShelves(const QString &media, bool mature, bool refresh = false);
    static QVariantMap catalogListing(const QString &media, const QString &key, int page, bool mature, const QString &period);
    static QVariantMap catalogSearch(const QString &media, const QString &query, bool mature,
                                     const QVariantMap &filters = {}, const QString &catalogKey = {});
    static QStringList catalogNames(const QVariantMap &item);

    // Chapter list as library units ({key, number, title, url, released}).
    static QVariantList fetchUnits(const QString &url);

signals:
    // Something was set aside from For you.
    void forYouChanged();
};

} // namespace sc
