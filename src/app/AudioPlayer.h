#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QQmlEngine>
#include <QString>
#include <QTimer>

#include <memory>

namespace sc {

struct AudioCore;

// Music: mpv with no picture, one per app, so a song keeps playing while
// pages change (MusicQueue in QML says what plays next). Every mpv call is
// asynchronous; events arrive on the interface thread. A second mpv opens
// the next song when one is to fade into the other (setFade). Songs can
// also play on a speaker or TV (playOn): everything here, and so every
// player and the system's controls, is then about that device. Audiobooks
// have a player of their own (forBooks), which nothing of music hears of.
class AudioPlayer : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool available READ available CONSTANT)
    Q_PROPERTY(QString source READ source NOTIFY sourceChanged)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged)
    // Playing and not waiting for the network.
    Q_PROPERTY(bool playing READ playing NOTIFY pausedChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY volumeChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    // How long one song fades into the next, in seconds; 0: not at all.
    Q_PROPERTY(double fade READ fade WRITE setFade NOTIFY fadeChanged)
    // The speaker or TV songs play on (Cast.speakers), and its name; empty
    // for this device.
    Q_PROPERTY(QString device READ device NOTIFY deviceChanged)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY deviceChanged)

public:
    static AudioPlayer *instance();
    static AudioPlayer *create(QQmlEngine *, QJSEngine *) { return instance(); }
    // The one audiobooks play in, made when the first is opened (Audiobooks
    // alone uses it): no speakers, none of the system's controls, and a file
    // tells its chapters.
    static AudioPlayer *forBooks();
    ~AudioPlayer() override;

    bool available() const;
    QString source() const { return m_source; }
    bool paused() const { return m_paused; }
    bool playing() const { return !m_source.isEmpty() && !m_paused && !m_loading; }
    bool loading() const { return m_loading; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    double volume() const { return m_volume; }
    bool muted() const { return m_muted; }
    QString error() const { return m_error; }
    double fade() const { return m_fade; }
    void setFade(double seconds);
    // It played to its end; play() would start it over.
    bool ended() const { return m_ended; }
    // It has to be opened again to go on (it failed).
    bool stale() const { return m_stale; }
    // Opens a file of a book there, playing or not.
    void open(const QString &url, double start, bool paused) { play({url, {}, {}, 0}, start, paused); }
    // Tells the system's controls of the song again, if they are its to
    // have (after something else had them).
    void updateControls();
    // How much of the volume it plays at, 0 to 1 (the last seconds before a
    // sleep timer stops it).
    void setPart(double part);
    QString device() const { return m_device; }
    QString deviceName() const { return m_deviceName; }

    // Plays `url` from `start` seconds.
    // `headers` are the ones a music plugin asks for (User-Agent, Referer,
    // others), for this song only; `gain` (dB) brings it to the same
    // loudness as the rest. `plain`: the same song in a format more speakers
    // and TVs know, when there is one.
    Q_INVOKABLE void load(const QString &url, double start = 0, const QVariantMap &headers = {}, double gain = 0, const QString &plain = {});
    // The song after this one: opened as this one ends and played without a
    // gap, or as this one fades (advanced() says so). None with an empty
    // address.
    Q_INVOKABLE void lineUp(const QString &url, const QVariantMap &headers = {}, double gain = 0, const QString &plain = {});
    // The gain of the song playing, and whether a file's own ReplayGain
    // counts.
    Q_INVOKABLE void setGain(double gain);
    Q_INVOKABLE void setEven(bool even);
    // How songs sound here (a speaker or TV has its own say): {speed (0.5 to
    // 2, a book 3), pitch (half tones), bands (ten, in dB: 31 Hz to 16 kHz), lessVoice,
    // skipSilence}. What is left out is as recorded.
    Q_INVOKABLE void setSound(const QVariantMap &sound);
    // mpv's filters for it; "" for none.
    static QString filtersFor(const QVariantMap &sound);
    Q_INVOKABLE void play();
    Q_INVOKABLE void pause();
    Q_INVOKABLE void toggle();
    Q_INVOKABLE void seek(double seconds);
    // Nothing is here yet, but where the queue's song will go on is shown
    // (and moved by seek) until Play asks for it (wanted).
    Q_INVOKABLE void waitAt(double seconds, double duration);
    // Quiet until the next load(), which is on its way with `more` (said as
    // loading); a speaker or TV stays the one it plays on.
    Q_INVOKABLE void stop(bool more = false);
    void setVolume(double volume);
    void setMuted(bool muted);
    // Songs play on this speaker or TV from now on, or on this device again
    // (empty). The one playing goes on from the same moment.
    Q_INVOKABLE void playOn(const QString &device, const QString &name = {});
    // The system's controls (lock screen, media controls, MPRIS, Windows'
    // and macOS' now playing) for the song playing: its title, artists,
    // cover and album (or anime), with the time and seeking; none once
    // `title` is empty.
    Q_INVOKABLE void showControls(const QString &title, const QString &subtitle, const QString &cover,
                                  const QString &album = QString());

signals:
    void sourceChanged();
    void pausedChanged();
    void loadingChanged();
    void positionChanged();
    void durationChanged();
    void volumeChanged();
    void errorChanged();
    void fadeChanged();
    void deviceChanged();
    // The song played to its end.
    void finished();
    // It could not be played, or not to its end (`started`).
    void failed(bool started);
    // It ended (or fades) and the one lined up plays now.
    void advanced();
    // The speaker or TV went away: the song waits here. Or it does not play
    // this one.
    void deviceLost(const QString &name);
    void deviceRefused(const QString &name);
    // Play was asked for with nothing here to play: the queue's song again.
    void wanted();
    // What the file open says of its chapters: [{title, time}] (forBooks).
    void chaptersFound(const QVariantList &chapters);
    // The system's next and previous buttons (the queue answers them).
    void nextRequested();
    void previousRequested();

private:
    struct Song {
        QString url, plain;
        QVariantMap headers;
        double gain = 0;
    };
    explicit AudioPlayer(QObject *parent = nullptr, bool books = false);
    static QString playable(const QString &url, const QVariantMap &headers);
    std::shared_ptr<AudioCore> makeCore();
    void play(const Song &song, double start, bool paused);
    // The song as it starts, before its first sound.
    void begin(const Song &song, double start, bool paused);
    void open(AudioCore &core, const Song &song, double start, bool paused);
    void applyVolume(AudioCore &core);
    void applySound(AudioCore &core);
    // Silence in the song goes by quickly.
    void hurry(AudioCore &core, bool on);
    void drainEvents();
    void drain(const std::shared_ptr<AudioCore> &core);
    void setError(const QString &error);
    // The song ran out here: its end, or its connection was cut.
    void ranOut();
    // The next song takes over from this one within so many seconds.
    void crossOver(double seconds);
    void fadeOn();
    // Ends a fade, or lets go of the song opened ahead.
    void quietOther();
    void sendToDevice(double start);
    void hereNow(bool paused);
    void deviceState();
    void devicePosition();
    void countOn();
    void leaveDevice(bool goOn);
    void tellFocus();

    const bool m_books;
    std::shared_ptr<AudioCore> m_core;  // the song playing
    std::shared_ptr<AudioCore> m_other; // the next one, or the one fading out
    QString m_source;
    Song m_song;
    Song m_next; // the one lined up; no address when there is none
    bool m_nextApart = false; // in the other mpv, to fade in
    bool m_wentOn = false;    // the player moved on, no sound of it yet
    bool m_paused = true;
    bool m_loading = false;
    bool m_heard = false; // a sound of it has come
    bool m_ended = false;
    bool m_stale = false; // it has to be opened again to go on
    bool m_waited = false; // while a failure is told: it was paused before
    bool m_shown = false;  // a place without a song (waitAt)
    double m_position = 0;
    double m_cutAt = -1; // where it ran out too early last
    double m_reported = -1;
    double m_duration = 0;
    double m_volume = 100;
    bool m_muted = false;
    bool m_even = false;
    double m_speed = 1, m_pitch = 1;
    QString m_filters;
    double m_toldAt = 0; // the system's controls, last
    QString m_error;

    double m_fade = 0;
    double m_fadeLength = 0, m_fadeDone = 0;
    QTimer m_fadeStep;
    QElapsedTimer m_fadeClock;

    QString m_device, m_deviceName;
    bool m_handed = false;      // the device has been given a song
    bool m_pauseWanted = false; // asked for before it played there
    int m_sent = 0;
    double m_base = 0; // where it was said to be last, and when
    QElapsedTimer m_since;
    QElapsedTimer m_moved; // sent to another moment
    QTimer m_count;
    QTimer m_settle; // asked for something, it may still say how it was

    QString m_title, m_subtitle, m_cover, m_album;
};

} // namespace sc
