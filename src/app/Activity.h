#pragma once

#include "core/Task.h"

#include <QHash>
#include <QImage>
#include <QUrl>
#include <QJsonArray>
#include <QJsonObject>
#include <QObject>
#include <QQmlEngine>
#include <QTimer>

namespace sc {

// Time spent in SCANCORE and chapters or episodes finished, per day and
// media ("comic", "novel", "anime", or "app" for the rest of the app). Each
// device keeps its own rows, which sync copies to the others, so the
// Activity page adds up every device. Time counts while the app is in use:
// in the foreground with recent input, or while an episode plays.
class Activity : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    static Activity *instance();
    static Activity *create(QQmlEngine *, QJSEngine *) { return instance(); }

    int revision() const { return m_revision; }

    // This installation, as sync names it.
    static QString deviceId();
    static QString deviceName();

    // What is open: "comic", "novel", "anime", or "" for the rest of the
    // app; and the series, whose own time it also is.
    Q_INVOKABLE void setMedia(const QString &media, const QString &seriesId = QString());
    // The player calls this while an episode plays.
    Q_INVOKABLE void playing();
    // Music calls this while a song plays: `seconds` more of `song`
    // ({id, title, artists, cover}), now at `position` seconds, for Wrapped.
    Q_INVOKABLE void listened(const QVariantMap &song, int seconds, double position = -1);

    // A "week", "month" or "year", the one with `day` in it ("yyyy-MM-dd";
    // "" for now), or a "day" of its own: {span, start, end, now, earlier,
    // days: [{key, comic: {seconds, units}, novel, anime, music, app}],
    // total: the same added up, with days: how many had something; before:
    // the span before it (as far as this one has come), titles: [{id, title,
    // cover, media, sourceUrl, extra, seconds, units}], songs: [{song, title,
    // artist, cover, seconds, plays}], ever: {streak, longest, since,
    // seconds, units}}. A day has no `days` and no `before`.
    Q_INVOKABLE sc::Task *look(const QString &span, const QString &day = QString());
    // A year in review: totals, top series (overall and per media), genres,
    // the author read most, the first series finished, busiest month and
    // weekday, longest streak. Wrapped and the year card show it.
    Q_INVOKABLE sc::Task *year(int year);
    // Saves a picture of the year (grabToImage) as a PNG, for sharing.
    Q_INVOKABLE bool saveImage(const QImage &image, const QUrl &file) const;
    // A series' time on every device, and what its chapters or episodes
    // usually take: {seconds, finished, perUnit} (perUnit 0 until there is
    // enough to go on).
    Q_INVOKABLE sc::Task *seriesTime(const QString &seriesId);

    // A chapter or episode was finished by reading or watching it (Library).
    static void unitFinished(const QString &seriesId);
    // A series put on a list, moved to another, or taken off ("" for none),
    // by hand (Library).
    static void listMoved(const QString &seriesId, const QString &from, const QString &to);
    // History taken out, up to `at`: "*", "<media>:*" or one series (Library).
    static void clear(const QString &scope, qint64 at);
    // This device's rows, and rows from another device (sync). `own`: this
    // device's own, back after signing out.
    static QJsonArray rowsForSync();
    static void mergeRows(const QString &device, const QJsonArray &rows, bool own = false);
    // The same for this year's sittings, list moves and songs: {sittings:
    // [[series, start, end, seconds, units, offset]], lists: [[series, at,
    // from, to]], songs: [[key, title, artist, cover]], plays: [[day, index
    // into songs, seconds, plays]]}.
    static QJsonObject yearForSync();
    static void mergeYear(const QString &device, const QJsonObject &year);
    // This device's time per series ({series id: seconds}), and another's.
    static QJsonObject seriesForSync();
    static void mergeSeries(const QString &device, const QJsonObject &seconds);

    // Writes the time counted since the last write.
    void flush();

signals:
    void changed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    explicit Activity(QObject *parent = nullptr);
    void tick();
    void backfill();
    void notify();
    // The stretch with `seriesId` going on now, a new one after half an hour
    // away or with another series.
    void sit(const QString &seriesId, qint64 ms, int units);
    void saveSitting();

    QString m_media;
    QString m_series;
    qint64 m_lastInput = 0;
    qint64 m_lastPlaying = 0;
    qint64 m_lastTick = 0;
    // Seconds not yet written, by media.
    QHash<QString, int> m_pending;
    // The same, by series.
    QHash<QString, int> m_seriesPending;
    struct Sitting {
        QString series;
        qint64 startedAt = 0; // unix seconds
        qint64 lastAt = 0;
        qint64 ms = 0;
        int units = 0;
        int offset = 0; // minutes from UTC
        bool changed = false;
    };
    Sitting m_sitting;
    // The song going on: a play once half a minute of it was heard.
    QString m_song;
    int m_songSeconds = 0;
    bool m_songCounted = false;
    QTimer m_timer;
    int m_ticks = 0;
    int m_revision = 0;
};

} // namespace sc
