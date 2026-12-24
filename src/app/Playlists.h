#pragma once

#include "core/Task.h"

#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>
#include <QUrl>
#include <QVariantList>

class QSqlDatabase;

namespace sc {

// Playlists of the user's own: songs from any source or their files, in
// their order. A song is kept as it was when added (Music's song map), so
// one whose source is gone still says what it was and can be found again.
// Synced whole, the latest change to each playlist wins. SoundCloud's songs
// stay out, as they do from the library.
class Playlists : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    static Playlists *instance();
    static Playlists *create(QQmlEngine *, QJSEngine *) { return instance(); }

    int revision() const { return m_revision; }
    // [{id, title, count, seconds, cover, covers, changed}], the latest
    // changed first.
    Q_INVOKABLE QVariantList all() const;
    // {id, title, songs, seconds}; empty when there is none.
    Q_INVOKABLE QVariantMap get(const QString &id) const { return read(id); }
    static QVariantMap read(const QString &id);
    // Its id.
    Q_INVOKABLE QString make(const QString &title, const QVariantList &songs = {});
    // How many went in: those in it already are left out.
    Q_INVOKABLE int add(const QString &id, const QVariantList &songs);
    Q_INVOKABLE bool has(const QString &id, const QString &songId) const;
    Q_INVOKABLE void remove(const QString &id, const QString &songId);
    Q_INVOKABLE void move(const QString &id, int from, int to);
    Q_INVOKABLE void rename(const QString &id, const QString &title);
    // A song known by its name only, found on a source: it takes its place
    // in every playlist that has it.
    Q_INVOKABLE int foundAgain(const QString &songId, const QVariantMap &song);
    // Deleting keeps the songs a while: putBack() undoes it.
    Q_INVOKABLE void drop(const QString &id);
    Q_INVOKABLE void putBack(const QString &id);
    // Its songs as they were, for undoing one taken out.
    Q_INVOKABLE void setSongs(const QString &id, const QVariantList &songs);

    // A CSV any spreadsheet and most music apps read.
    Q_INVOKABLE bool saveAs(const QString &id, const QUrl &file) const;
    // A CSV (this app's or another's) or an M3U: {id, title, count}.
    Q_INVOKABLE sc::Task *openFile(const QUrl &file);

    // Pure parts, public for the tests.
    static QByteArray toCsv(const QVariantList &songs);
    static QVariantList fromCsv(const QString &text);
    static QVariantList fromM3u(const QString &text, const QString &folder);
    // A playlist's or album's public page on another service: {title, cover,
    // songs (known by name)}.
    static QVariantMap fromSpotify(const QString &page);
    static QVariantMap fromAppleMusic(const QString &page);
    static QVariantMap fromDeezer(const QJsonObject &answer);

    // For sync: {id: [title, songs, created, changed, removed]}, without
    // where files are on this device.
    static QJsonObject forSync();
    static int merge(const QJsonObject &playlists);

signals:
    void changed();

private:
    explicit Playlists(QObject *parent = nullptr);
    void touched();
    int m_revision = 0;
};

} // namespace sc
