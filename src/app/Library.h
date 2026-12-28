#pragma once

#include "core/Task.h"

#include <QHash>
#include <QMutex>
#include <QObject>
#include <QQmlEngine>
#include <QVariantMap>

namespace sc {

// Library, reading/watching progress and history for every media type,
// stored in the local database. Series are identified as
// "<media>:<source>:<source url or id>".
class Library : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Bumped on every change so bindings that read the library re-evaluate.
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // Only the lists (names, order, hidden ones): what list pickers follow,
    // as revision moves on every page read.
    Q_PROPERTY(int listsRevision READ listsRevision NOTIFY listsChanged)
    Q_PROPERTY(int unreadUpdates READ unreadUpdates NOTIFY changed)

public:
    static Library *instance();
    static Library *create(QQmlEngine *, QJSEngine *) { return instance(); }

    int revision() const { return m_revision; }
    int listsRevision() const { return m_listsRevision; }
    int unreadUpdates() const;

    Q_INVOKABLE static QString idFor(const QString &media, const QString &source, const QString &key);

    Q_INVOKABLE bool isSaved(const QString &seriesId) const;
    // The list a series stands on: reading (watching, for anime), planned,
    // paused (on hold), completed or dropped; without one of those the first
    // of the user's own.
    Q_INVOKABLE QString category(const QString &seriesId) const;
    // Every list it is on: that one, then the user's own besides.
    Q_INVOKABLE QStringList lists(const QString &seriesId) const;
    // How many of these series are on each list: {list id: count}.
    Q_INVOKABLE QVariantMap listCounts(const QStringList &seriesIds) const;
    // Onto a list, or off it: one of the built-in ones at a time, any number
    // of the user's own (lists::put).
    Q_INVOKABLE void setOnList(const QStringList &seriesIds, const QString &list, bool on);
    // Onto the list chosen for new series, unless it is there already.
    Q_INVOKABLE void save(const QVariantMap &series);
    Q_INVOKABLE void remove(const QString &seriesId);
    // The user's own lists (issue #9): [{id, name, media}] in their order.
    // A series only on one that is removed goes to reading. A list made in one part of
    // the library (media: comic, novel, anime, music) belongs to it; one
    // without (older, or made in Settings) to every part.
    Q_INVOKABLE QVariantList customCategories() const { return storedCategories(); }
    Q_INVOKABLE QString addCategory(const QString &name, const QString &media = {});
    // Which media each list holds: {list id: [media]}.
    Q_INVOKABLE QVariantMap listMedia() const;
    // Built-in lists keep their ids (trackers, sync and backups rely on
    // them); renaming one changes only its display name, and an empty name
    // gives it back its own.
    Q_INVOKABLE void renameCategory(const QString &id, const QString &name);
    Q_INVOKABLE void removeCategory(const QString &id);
    // Moves a list (built-in or own) `by` places among all lists; with
    // skipHidden, hidden ones are passed over as the library does not show
    // them.
    Q_INVOKABLE void moveCategory(const QString &id, int by, bool skipHidden = false);
    // A hidden list leaves the library's chips and pickers; its series stay
    // on it (and under All).
    Q_INVOKABLE void setCategoryHidden(const QString &id, bool hidden);
    // How the lists are shown: {order: [every list id], hidden: [ids],
    // names: {builtinId: name}}.
    Q_INVOKABLE QVariantMap listLayout() const;
    Q_INVOKABLE bool isFavourite(const QString &seriesId) const;
    Q_INVOKABLE void setFavourite(const QString &seriesId, bool favourite);
    Q_INVOKABLE void markSeen(const QString &seriesId);
    // Every series' new chapters and episodes seen at once (the Library
    // badge back to 0); nothing is marked read or watched.
    Q_INVOKABLE void markAllSeen();

    // brief: only what the library page shows (no description, genres,
    // extra or reading position).
    Q_INVOKABLE sc::Task *entries(const QString &media = QString(), bool brief = false);
    // The library's filters. rules: {status: [...], genres, notGenres,
    // sources, notSources: [...], from: [source keys, one of them], tracked,
    // started: "only" or "not"}. Returns {ids: {id: true} for the series that
    // pass, named: {id: true} for those whose author or genres hold the text,
    // statuses, genres, sources: [{value, count}] there are to choose from}.
    Q_INVOKABLE sc::Task *sift(const QString &media, const QVariantMap &rules, const QString &text = {});
    Q_INVOKABLE sc::Task *history(const QString &media = QString(), int limit = 60);
    // What is in the library, or was read or watched, by title: every word of
    // `text` somewhere in it, whatever the accents.
    Q_INVOKABLE sc::Task *find(const QString &text, int limit = 8);
    Q_INVOKABLE sc::Task *continueItems(const QString &media, int limit = 12);
    Q_INVOKABLE void forget(const QString &seriesId);
    Q_INVOKABLE void clearHistory(const QString &media = QString());

    Q_INVOKABLE void recordProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position,
                                    double percent, bool completed);
    // The same for a chapter or episode still going, as it goes: written
    // beside the interface (another write under way, an import or a sync,
    // would hold up the page being scrolled). Only the latest place counts.
    Q_INVOKABLE void keepPlace(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent);
    Q_INVOKABLE void markUnits(const QVariantMap &series, const QVariantList &units, bool completed);
    // Finished elsewhere, as a tracker says (Trackers): these units of the
    // series, at `when` (seconds). Any thread; notifyChanged() is the caller's.
    static void finishedElsewhere(const QString &seriesId, const QVariantList &units, qint64 when);
    // Undo (LibraryUndo.cpp): keep() the series as they are, with what was
    // read of them when that is what changes; make the change; settle(); and
    // putBack() if it was a mistake. Whoever listens hears of one change, and
    // trackers and sync only once the time to take it back has passed.
    Q_INVOKABLE int keep(const QStringList &seriesIds, bool progress);
    Q_INVOKABLE void settle(int kept);
    Q_INVOKABLE void putBack(int kept);
    static int undoLeft();   // ms
    Q_INVOKABLE sc::Task *animeCardStatus();
    Q_INVOKABLE QVariantMap progressMap(const QString &seriesId) const;
    Q_INVOKABLE QVariantMap lastProgress(const QString &seriesId) const;
    Q_INVOKABLE QVariantMap seriesRow(const QString &seriesId) const;
    // A stored cover that no longer loads (sites move their images): asks
    // the comic's source for its details again, once per series and run,
    // and stores the new cover.
    Q_INVOKABLE void refreshCover(const QString &seriesId);
    // The chapter list saved the last time the series was opened, so its
    // page can show it before the site answers.
    Q_INVOKABLE QVariantList storedUnits(const QString &seriesId) const { return cachedUnits(seriesId); }

    // Bookmarked chapters: {unitKey: true}.
    Q_INVOKABLE QVariantMap bookmarks(const QString &seriesId) const;
    Q_INVOKABLE void setBookmarked(const QString &seriesId, const QStringList &unitKeys, bool bookmarked);
    // A series' own settings (chapter sort and filters, reader options).
    // Several series shown as one in the library (the seasons of a show):
    // each keeps its own progress, source and trackers. One that is in a set
    // already brings the rest of it along.
    Q_INVOKABLE void combine(const QStringList &seriesIds);
    // Out of their set; a set of one is none.
    Q_INVOKABLE void separate(const QStringList &seriesIds);
    Q_INVOKABLE void nameSet(const QString &set, const QString &name);
    // Whose cover and name its set has.
    Q_INVOKABLE void firstInSet(const QString &seriesId);

    Q_INVOKABLE QVariantMap seriesSettings(const QString &seriesId) const;
    Q_INVOKABLE void setSeriesSetting(const QString &seriesId, const QString &key, const QVariant &value);

    // The details the user changed (title, description, author, status,
    // genres, a cover link): {title, …}, kept in the series' settings so
    // they sync. An empty value gives back the source's.
    Q_INVOKABLE QVariantMap edits(const QString &seriesId) const;
    Q_INVOKABLE void setEdits(const QString &seriesId, const QVariantMap &edits);
    // A picture on this device as the cover, copied into the app's data
    // (not synced: other devices show the cover link, or the source's).
    Q_INVOKABLE bool setCoverFile(const QString &seriesId, const QString &url);
    Q_INVOKABLE void clearCoverFile(const QString &seriesId);
    Q_INVOKABLE bool hasCoverFile(const QString &seriesId) const { return !coverFile(seriesId).isEmpty(); }
    // The series as shown: the user's changes over the source's, which stay
    // as originalTitle, originalCover and so on.
    Q_INVOKABLE QVariantMap shown(const QVariantMap &series) const;
    static QVariantMap withEdits(QVariantMap row, const QVariantMap &edits);
    static QString coverFile(const QString &seriesId);

    // A note on a series, and pages bookmarked in it: [{unitKey, unitTitle,
    // unitNumber, page, position, note, at}] newest first; page is the
    // comic page (0-based), position the novel reader's place. Kept in the
    // series' settings, so they sync.
    Q_INVOKABLE sc::Task *readingIndex(bool notes, const QString &media);
    // Everything written and marked in comics and novels as one text
    // (Markdown): notes, bookmarks with theirs, and highlighted passages.
    Q_INVOKABLE sc::Task *notesText();
    Q_INVOKABLE QStringList linkedEditions(const QString &id) const;
    Q_INVOKABLE void linkEdition(const QString &id, const QString &other, bool link);
    Q_INVOKABLE QString note(const QString &seriesId) const;
    Q_INVOKABLE void setNote(const QString &seriesId, const QString &note);
    Q_INVOKABLE QVariantList pageMarks(const QString &seriesId) const;
    Q_INVOKABLE bool hasPageMark(const QString &seriesId, const QString &unitKey, int page) const;
    Q_INVOKABLE void addPageMark(const QString &seriesId, const QVariantMap &mark);
    Q_INVOKABLE void removePageMark(const QString &seriesId, const QString &unitKey, int page);
    Q_INVOKABLE void setPageMarkNote(const QString &seriesId, const QString &unitKey, int page, const QString &note);

    // How many saved series each source holds: {sourceKey: count}.
    Q_INVOKABLE QVariantMap sourceCounts(const QString &media) const;
    // The saved series on one source, as "Move to another source" takes them.
    Q_INVOKABLE QVariantList seriesOn(const QString &media, const QString &source) const;
    // Moves a series to another source (its series and chapters already
    // stored, as the new source's series page stores them): library entry,
    // progress by chapter number and tracker links. options: {progress,
    // keepOld}. {read, nextKey}
    // Own files renamed or moved within their folders keep their place
    // (sources/local/Moved.h). Looks in the background, at most twice a minute
    // (now: at once).
    void followOwnFiles(bool now = false);
    Q_INVOKABLE sc::Task *migrate(const QString &fromId, const QString &toId, const QVariantMap &options = {});

    // Checks saved comics and novels for new chapters, those the update
    // rules (Settings > Library) pick. An automatic check also waits for an
    // unmetered network or a charger when asked to.
    Q_INVOKABLE sc::Task *checkUpdates(bool automatic = false, const QString &only = {});
    // What turned up in the library lately, newest day first: [{day
    // ("2026-12-22"), series: [{id, media, source, sourceUrl, title, cover,
    // extra, units: [{key, number, title, url, released, scanlator, read,
    // downloaded}]}]}].
    Q_INVOKABLE sc::Task *found(int days = 45);
    // What came out of the titles in the library and has not been looked at,
    // the latest first: each title with {count, latestTitle, at, units:
    // [{key, number, title}]} (its unread new ones).
    Q_INVOKABLE sc::Task *fresh(int limit = 12);
    Q_INVOKABLE QVariantMap stats() const;

    // Used by services.
    static void upsertSeries(const QVariantMap &series);
    // Custom lists as stored, with when they last changed (sync keeps the
    // newest); any thread.
    static QVariantList storedCategories();
    static qint64 categoriesChangedAt();
    static void storeCategories(const QVariantList &categories, qint64 changedAt);
    // With the lists' order, hidden ones and built-in names (synced along).
    static QVariantMap storedListLayout();
    static void storeCategories(const QVariantList &categories, qint64 changedAt, const QVariantMap &layout);
    // reading, planned, paused, completed, dropped.
    static const QStringList &builtinCategories();
    // The custom list with this name (case aside), made when there is none
    // (imports from other apps); any thread.
    static QString categoryNamed(const QString &name, const QString &media = {});
    // Returns the list as stored: with the chapters kept that the source
    // no longer lists (withKeptUnits).
    static QVariantList storeUnits(const QString &seriesId, const QVariantList &units);
    static QVariantList withKeptUnits(const QString &seriesId, const QVariantList &units);
    static QVariantList cachedUnits(const QString &seriesId);
    // History taken out (forget, clearHistory): {scope: when}, scope being a
    // series id, "<media>:*" or "*". Progress saved until then, from sync or
    // the website, is not taken back; any thread.
    static QHash<QString, qint64> historyCleared();
    static qint64 clearedAt(const QString &seriesId, const QHash<QString, qint64> &cleared);
    // Another device's clearings: the newer ones are kept and remove what
    // they cover here. How many progress rows went.
    static int applyHistoryCleared(const QVariantMap &remote);
    void notifyChanged();

signals:
    void changed();
    void listsChanged();
    void updatesFound(int count, const QStringList &titles);
    // The user saved or removed a series (not sync, which writes directly).
    void saved(const QString &seriesId);
    void removed(const QString &seriesId);
    // Reading or watching moved on in a chapter or episode (recordProgress).
    void progressRecorded(const QString &seriesId, const QString &unitKey);

private:
    void saveProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent,
                      bool completed);
    // Its first half, on any thread. Whether it had been finished before.
    static bool storeProgress(const QVariantMap &series, const QVariantMap &unit, const QVariantMap &position, double percent,
                              bool completed);
    struct Place {
        QVariantMap series, unit, position;
        double percent = 0;
    };
    // Writes the places kept and not written yet; on any thread.
    void writePlaces();
    QMutex m_placesLock;   // m_places, m_placesDue
    QMutex m_placesWriting; // one writer at a time, in order
    QHash<QString, Place> m_places;
    bool m_placesDue = false;
    static void markCopiesRead(const QString &seriesId, const QStringList &keys);
    // Private so QML uses create(): Qt builds its own instance of a
    // singleton it can default-construct, and C++ and QML would then
    // work on different objects.
    explicit Library(QObject *parent = nullptr);

    // Whether the trackers are told of it once its Undo has passed.
    static bool tellLater(const QString &seriesId);

    int m_revision = 0;
    int m_listsRevision = 0;
    int m_batch = 0;
    bool m_batchChanged = false;
};

} // namespace sc
