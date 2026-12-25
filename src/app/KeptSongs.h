#pragma once

#include "core/Http.h"
#include "core/Task.h"

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QQmlEngine>
#include <QSet>
#include <QStringList>
#include <QVariantList>

namespace sc {

// Songs kept on this device to play offline: each one's file with its
// lyrics, two at a time, in "songs" beside the other downloads. What is there
// and what still waits is in an index.json with them, so backups and sync
// never carry it to a device without the files. Files of yours are here
// already, and SoundCloud's songs are not kept.
class KeptSongs : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    // Waiting or being downloaded.
    Q_PROPERTY(int pending READ pending NOTIFY changed)
    Q_PROPERTY(qint64 bytes READ bytes NOTIFY changed)

public:
    static KeptSongs *instance();
    static KeptSongs *create(QQmlEngine *, QJSEngine *) { return instance(); }

    int revision() const { return m_revision; }
    int pending() const { return int(m_waiting.size() + m_running.size()); }
    qint64 bytes() const;
    Q_INVOKABLE bool can(const QVariantMap &song) const;
    // "kept", "running", "waiting" or "".
    Q_INVOKABLE QString stateOf(const QString &id) const;
    // Of these songs, those that can be here or are, by their ids.
    Q_INVOKABLE QStringList idsOf(const QVariantList &songs) const;
    // Of many: "kept" when all of them are, "running" while one is on its
    // way, else "".
    Q_INVOKABLE QString stateOfAll(const QStringList &ids) const;
    // The songs that are here, the latest first.
    Q_INVOKABLE QVariantList songs() const;
    Q_INVOKABLE void keep(const QVariantList &songs);
    Q_INVOKABLE void drop(const QStringList &list);
    Q_INVOKABLE void dropAll();

    // Where a kept song plays from ({url, loudness}) and its lyrics (as
    // Music::lyrics gives them); empty for one that is not here.
    Q_INVOKABLE QVariantMap streamOf(const QString &id) const;
    QVariantMap lyricsOf(const QString &id) const;
    // The links of their covers, every profile's, which stay on the device
    // too. (Any thread.)
    static QStringList covers();
    // Downloads one song into `folder`, on this thread: its record.
    static QVariantMap fetch(const QVariantMap &song, const QString &folder);

signals:
    void changed();
    // Nothing is left to download: how many came, and the reason the last
    // one that did not come gave.
    void settled(int kept, int failed, const QString &reason);

private:
    explicit KeptSongs(QObject *parent = nullptr);
    void read();
    void write();
    void pump();
    void touched();

    QString m_folder;
    // Newest last: {id, song, file, bytes, loudness, at}.
    QVariantList m_kept;
    QHash<QString, int> m_places;
    QVariantList m_waiting;
    QSet<QString> m_due;   // the ids of m_waiting
    QHash<QString, QPointer<Task>> m_running;
    int m_revision = 0;
    int m_came = 0;
    int m_failed = 0;
    QString m_reason;
};

} // namespace sc
