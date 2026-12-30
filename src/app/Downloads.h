#pragma once

#include "core/Http.h"
#include "core/Task.h"

#include <QObject>
#include <QQmlEngine>
#include <QHash>
#include <QSet>
#include <QTimer>

namespace sc {

// Offline copies of comic chapters (images), novel chapters (text) and anime
// episodes (video, with subtitles), kept in the app data folder and
// processed a few at a time (setting downloadsAtOnce), each source one or two.
class Downloads : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY policyChanged)
    Q_PROPERTY(bool unmetered READ unmetered WRITE setUnmetered NOTIFY policyChanged)
    // Only while the device is charging (phones and tablets).
    Q_PROPERTY(bool charging READ charging WRITE setCharging NOTIFY policyChanged)
    Q_PROPERTY(bool waiting READ waiting NOTIFY policyChanged)
    // …for the charger, not for a network.
    Q_PROPERTY(bool forCharger READ forCharger NOTIFY policyChanged)
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(int pending READ pending NOTIFY changed)
    Q_PROPERTY(QVariantMap mihon READ mihonStatus NOTIFY mihonChanged)

public:
    static Downloads *instance();
    static Downloads *create(QQmlEngine *, QJSEngine *) { return instance(); }

    int revision() const { return m_revision; }
    int pending() const;
    bool paused() const { return m_paused; }
    bool unmetered() const { return m_unmetered; }
    bool waiting() const { return m_waiting; }
    bool charging() const { return m_charging; }
    bool forCharger() const { return m_forCharger; }
    void setPaused(bool);
    void setUnmetered(bool);
    void setCharging(bool);
    // A setting of theirs changed: how many at once, how fast.
    void takeSettings();
    // The next chapters while one is read: how many (0: none), on Wi-Fi.
    Q_INVOKABLE bool allowAhead(const QString &seriesId) const;
    Q_INVOKABLE int aheadLimit(const QString &seriesId) const;
    Q_INVOKABLE void setAheadLimit(const QString &seriesId, int limit);

    // A show whose next episodes stay downloaded: how many (0: none), and
    // from where ({source, animeUrl?}). On Wi-Fi, within one size for all
    // shows together (setting keptEpisodesGB); a watched one goes. What was
    // downloaded by hand is never touched. `episodes`: as known now.
    Q_INVOKABLE int keeping(const QString &seriesId) const;
    Q_INVOKABLE void keep(const QVariantMap &series, int count, const QVariantMap &from, const QVariantList &episodes);
    // Fetches what is missing and drops what was watched, for one show or all
    // of them. `open`: an episode still in the player.
    Q_INVOKABLE void tend(const QString &seriesId = {}, const QString &open = {});
    // The same on this thread, only queueing; the downloads to drop.
    static QList<int> tendNow(const QString &seriesId, const QString &open);
    // What to take along when there is no network: of the titles read and
    // watched last, at most `titles`, the next chapters and episodes.
    // `counts`: how many of each, by media. One per title: {id, title, cover,
    // media, sourceUrl, source, have: how many of them are here, units: those
    // that are not, as enqueue takes them}.
    Q_INVOKABLE QVariantList trip(const QVariantMap &counts, int titles) const;
    // Looks whether what was downloaded is still where it was: the app's own
    // folder can have moved (an iPhone gives it another place with each
    // update), and files can be gone. How many are.
    static int findFiles();

    Q_INVOKABLE void enqueue(const QVariantMap &series, const QVariantList &units);
    // Only the queue, for SCANCORE to download when it next runs (Android's
    // check while it is closed); false when nothing could be kept.
    static bool queue(const QVariantMap &series, const QVariantList &units);
    Q_INVOKABLE sc::Task *items();
    Q_INVOKABLE sc::Task *reindexComics(const QString &seriesId, const QString &folder,
                                       const QVariantList &choices, bool apply);
    Q_INVOKABLE sc::Task *savedSeries(bool recentlyDownloaded);
    // Fetches the pictures of a show's downloaded episodes that have none
    // here yet: how many came.
    Q_INVOKABLE sc::Task *fetchStills(const QString &seriesId);
    Q_INVOKABLE QVariantMap states(const QString &seriesId) const;
    Q_INVOKABLE void remove(int id);
    Q_INVOKABLE void removeUnit(const QString &seriesId, const QString &unitKey);
    // A series' chapters from Mihon's folder stop counting as downloads;
    // the files stay.
    Q_INVOKABLE void unlinkSeries(const QString &seriesId);
    Q_INVOKABLE void retry(int id);
    Q_INVOKABLE void downloadNext(int id);
    Q_INVOKABLE void retryFailed();
    Q_INVOKABLE void clearFinished();
    Q_INVOKABLE QString folder() const;
    Q_INVOKABLE bool hasFolderPicker() const;
    Q_INVOKABLE bool canPreload() const;
    Q_INVOKABLE bool hasFfmpeg() const;
    Q_INVOKABLE void pickFolder();
    // The novel's downloaded chapters as an EPUB for e-readers: in the
    // computer's Downloads folder ({path}), or on Android shared through the
    // share sheet ({shared: true}). Fails when nothing is downloaded.
    Q_INVOKABLE sc::Task *exportEpub(const QString &seriesId);
    // What the downloads folder holds ("1.2 GB"). Walking a big folder takes
    // seconds, so it runs in the background (it froze the window, issue #39).
    Q_INVOKABLE sc::Task *sizeOnDisk() const;
    // The same in bytes and by what it is: {total, free: what the disk has
    // left (-1: not known), comic, novel, anime, music, other, series: {id: bytes}}.
    Q_INVOKABLE sc::Task *space() const;

    // A downloaded episode as the player takes a video ({url, subtitles,
    // audio, skips, mpvArgs}), or an empty map.
    Q_INVOKABLE QVariantMap localVideo(const QString &seriesId, const QString &unitKey) const;

    // Chapters in the Mihon downloads folders among the folders chosen in
    // Settings (Mihon's storage folder or its downloads folder) count as
    // downloads of the same chapters of library entries, read where they
    // are; nothing is copied. Runs in the background (also at start and
    // when the folders change), then mihonLinked.
    Q_INVOKABLE void relinkMihon();
    // The same, on this thread: {series, chapters, folders, roots,
    // unmatchedSeries, unmatchedChapters}. Call linked() after it.
    static QVariantMap linkMihonNow();
    void linked(const QVariantMap &result);
    // The last result, with `linking` while one runs.
    QVariantMap mihonStatus() const;
    // Chapters linked to files outside the app's own folder.
    Q_INVOKABLE int linkedCount() const;
    // Whether a download row's files are the user's own (never deleted).
    static bool isExternal(const QString &path);

    static QVariantList localPanels(const QString &seriesId, const QString &unitKey);
    static QVariantMap localNovelChapter(const QString &seriesId, const QString &unitKey);
    static QString unitFolder(const QString &seriesId, const QString &unitKey);

signals:
    void storageNotice(const QString &message);
    void policyChanged();
    void changed();
    void finished(const QString &title);
    void mihonChanged();
    void mihonLinked(const QVariantMap &result);

private:
    // Private so QML uses create(): Qt builds its own instance of a
    // singleton it can default-construct, and C++ and QML would then
    // work on different objects.
    explicit Downloads(QObject *parent = nullptr);

    static QVariantList reindexedPanels(const QString &path);
    void updatePolicy();
    bool m_paused = false;
    bool m_unmetered = false;
    bool m_waiting = false;
    bool m_charging = false;
    bool m_forCharger = false;
    // Android says nothing when the cable goes: looked at now and then.
    QTimer m_power;
    int m_atOnce = 3;
    QSet<int> m_removing;
    QSet<int> m_ahead;
    void pump();
    void runJob(const QVariantMap &row, const CancelFlag &flag);
    void notify();

    // Android's notification while SCANCORE is off the screen.
    void tell();

    int m_revision = 0;
    QSet<int> m_running;
    // Each running download's cancel flag (removing one stops it).
    QHash<int, CancelFlag> m_flags;
    QTimer m_throttle;
    bool m_linking = false;
    bool m_linkAgain = false;
};

} // namespace sc
