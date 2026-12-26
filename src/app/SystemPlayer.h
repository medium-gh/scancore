#pragma once

#include <QObject>
#include <QString>
#include <QVariantList>
#include <QVariantMap>

#include <memory>

namespace sc {

// iPhone and iPad have no libmpv: there the system's own player (AVPlayer)
// plays audiobooks. It has what Audiobooks asks of AudioPlayer, under the
// same names, and tells of it in the same order.
class SystemPlayer : public QObject {
    Q_OBJECT

public:
    static SystemPlayer *forBooks();
    ~SystemPlayer() override;

    QString source() const { return m_source; }
    double position() const { return m_position; }
    double duration() const { return m_duration; }
    bool paused() const { return m_paused; }
    bool loading() const { return m_loading; }
    // It played to its end; play() would start it over.
    bool ended() const { return m_ended; }
    // It has to be opened again to go on (it failed).
    bool stale() const { return m_stale; }

    // Opens a file of this device there, playing or not.
    void open(const QString &path, double start, bool paused);
    void play();
    void pause();
    void seek(double seconds);
    void stop();
    // Of AudioPlayer's, only {speed (0.5 to 3)}.
    void setSound(const QVariantMap &sound);
    // How much of the volume it plays at, 0 to 1.
    void setPart(double part);
    void setVolume(double volume);
    void setMuted(bool muted);

signals:
    void sourceChanged();
    void positionChanged();
    void durationChanged();
    void pausedChanged();
    void loadingChanged();
    // [{title, time}]
    void chaptersFound(const QVariantList &chapters);
    void finished();
    void failed();

private:
    struct Private;
    explicit SystemPlayer(QObject *parent);
    void drop();
    void run();
    void ready();
    void over();
    void fail();
    void setPaused(bool paused);
    void applyVolume();

    std::unique_ptr<Private> d;
    QString m_source;
    double m_position = 0;
    double m_duration = 0;
    bool m_paused = true;
    bool m_loading = false;
    bool m_ended = false;
    bool m_stale = false;
    // It is to play, now or once it is open.
    bool m_wanted = false;
    // A call or another app stopped it while it played.
    bool m_interrupted = false;
    double m_speed = 1;
    double m_volume = 100;
    double m_part = 1;
    // Which opening this is: what an earlier one still says is not heard.
    int m_turn = 0;
    // Jumps not there yet.
    int m_jumps = 0;
};

} // namespace sc
