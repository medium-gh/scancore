#pragma once

#include "core/Task.h"

#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>
#include <QVariantList>

namespace sc {

// Local music, connected services and user-installed extensions.
class Music : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // Raised whenever songs are saved to or removed from the library.
    Q_PROPERTY(int libraryRevision READ libraryRevision NOTIFY libraryChanged)
    // Raised when YouTube Music's saved albums, artists and playlists, its
    // history or its recent searches change.
    Q_PROPERTY(int ytmRevision READ ytmRevision NOTIFY ytmChanged)

public:
    static Music *instance();
    static Music *create(QQmlEngine *, QJSEngine *) { return instance(); }

    Q_INVOKABLE QString startSoundCloudLogin();
    Q_INVOKABLE sc::Task *finishSoundCloudLogin(const QString &code);
    Q_INVOKABLE void disconnectSoundCloud();
    Q_INVOKABLE sc::Task *soundCloudLikes();
    Q_INVOKABLE QString soundCloudUser() const;
    Q_INVOKABLE bool soundCloudLoginAvailable() const;

    // Songs in the folders chosen on the Music page (the musicFolders
    // setting), album by album. Tags are read once per version of a file;
    // a .lrc beside a file is its `lrc`.
    Q_INVOKABLE sc::Task *localSongs();
    static QStringList musicFolders();
    // A song's lyrics: {synced: [{time, text}], plain, instrumental, found}.
    // A file of yours (its .lrc, then lyrics kept in it) is asked first,
    // followed by the source extension if available.
    Q_INVOKABLE sc::Task *lyrics(const QVariantMap &song, double duration);

    // Music plugins (extensions of kind "music", see docs/music-plugins.md)
    // that are installed, on and trusted: [{key, name, site}].
    Q_INVOKABLE QVariantList sources() const;
    // One plugin's songs for a search, or its popular ones (empty when it
    // has none). Its songs carry {source, sourceName, raw} and no audio:
    // streamOf says where they play.
    Q_INVOKABLE sc::Task *searchSource(const QString &key, const QString &query);
    Q_INVOKABLE sc::Task *popularSource(const QString &key);
    // Music app mode (docs/music-plugins.md), for a source that has it:
    // its home {tabs, tab, shelves}, an album, artist, playlist, radio or
    // category opened {kind, title, subtitle, description, cover, radio,
    // songs, shelves}, and a radio of songs after a song. A source without
    // it answers {unsupported: true}. A shelf is {title, subtitle, kind:
    // songs | items | categories, items}.
    Q_INVOKABLE sc::Task *appHome(const QString &key, const QString &tab = {});
    Q_INVOKABLE sc::Task *appOpen(const QVariantMap &item, const QString &tab = {});
    Q_INVOKABLE sc::Task *appRadio(const QVariantMap &song);
    // {url, headers} for a plugin's song, and its loudness (dB over the
    // usual) where the source says.
    // `again`: where it played before does not any more.
    Q_INVOKABLE sc::Task *streamOf(const QVariantMap &song, bool again = false);
    // A song from a source plays now (asked for ahead, it may never).
    Q_INVOKABLE void played(const QVariantMap &song);
    // What was picked to play, the latest first: a song, or the playlist,
    // album or artist it was played from ({kind, id, title, cover, source,
    // …}, as it opens or plays again).
    Q_INVOKABLE QVariantList picks() const;
    Q_INVOKABLE void notePick(const QVariantMap &item);
    Q_INVOKABLE void forgetPick(const QString &id);
    // A plugin's answer as a song (public for the tests).
    static QVariantMap songOfPlugin(const QString &key, const QString &name, const QJsonObject &o);

    // YouTube Music, built in (Settings: musicMode "ytm"); see YtMusic.h for
    // the shapes. Its songs and items carry source ":ytm" and go through
    // appOpen, appRadio, streamOf and lyrics like an app source's. A
    // continuation token ('next' of an answer) asks for what follows.
    Q_INVOKABLE sc::Task *ytmHome(const QString &tab, const QString &next = {});
    Q_INVOKABLE sc::Task *ytmExplore();
    Q_INVOKABLE sc::Task *ytmOpen(const QVariantMap &item, const QString &next = {});
    Q_INVOKABLE sc::Task *ytmSearch(const QString &query, const QString &filter = {}, const QString &next = {});
    Q_INVOKABLE sc::Task *ytmSuggest(const QString &query);
    // {songs, next}: a radio after a song ({videoId}) or of an album or
    // artist ({playlistId, params}).
    Q_INVOKABLE sc::Task *ytmRadio(const QVariantMap &from, const QString &next = {});
    Q_INVOKABLE sc::Task *ytmRelated(const QVariantMap &song);
    // On this device only: albums, artists and playlists saved, songs
    // played ({...song, plays, playedAt}, the latest first) and searches.
    int ytmRevision() const { return m_ytmRevision; }
    Q_INVOKABLE QVariantList ytmSaved() const;
    Q_INVOKABLE bool ytmIsSaved(const QString &id) const;
    Q_INVOKABLE void ytmSetSaved(const QVariantMap &item, bool saved);
    Q_INVOKABLE QVariantList ytmHistory() const;
    Q_INVOKABLE void ytmClearHistory();
    Q_INVOKABLE void ytmForget(const QString &id);
    Q_INVOKABLE QStringList ytmSearches() const;
    Q_INVOKABLE void ytmAddSearch(const QString &query);
    Q_INVOKABLE void ytmClearSearches();
    void ytmPlayed(const QVariantMap &song);

    // Songs saved to the library, the latest first:
    // files of yours and plugins' songs alike, each as it was when saved.
    int libraryRevision() const { return m_libraryRevision; }
    Q_INVOKABLE QVariantList library() const;
    Q_INVOKABLE bool isSaved(const QString &id) const;
    Q_INVOKABLE void setSaved(const QVariantMap &song, bool saved);

    // Parsers, public for the tests.
    // "[mm:ss.xx] text" lines into [{time, text}] by time; tags and empty
    // stamps are left out, several stamps on a line repeat it.
    static QVariantList parseLrc(const QString &lrc);

signals:
    void libraryChanged();
    void ytmChanged();

private:
    explicit Music(QObject *parent = nullptr);
    int m_libraryRevision = 0;
    int m_ytmRevision = 0;
    QByteArray m_cloudVerifier;
    quint64 m_cloudAttempt = 0;
    QString m_cloudUser;
};

} // namespace sc
