#pragma once

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QTimer>

#include <functional>

namespace sc {

// Who makes sound on this device, so that they do not all at once. An
// episode or a trailer with sound quiets the song, the audiobook and the
// reading voice; a short one gives them back when it closes. An audiobook
// takes turns with the song and the voice: the one started last is heard. On a phone they also wait for a
// call or for another app's sound, and pause when headphones are pulled out
// (Sound.java). Interface thread only.
class SoundFocus : public QObject {
    Q_OBJECT

public:
    static SoundFocus *instance();

    enum Kind { Song, Voice, Book, Video };
    // `who` plays here now, or no longer; `pause` and `resume` are how to
    // ask it to.
    void set(QObject *who, Kind kind, bool on, std::function<void()> pause, std::function<void()> resume);
    // It is closed for good.
    void gone(QObject *who);

    // From the system.
    enum Taken { Lost, LostForNow, Back, Unplugged };
    void taken(Taken what);

private:
    explicit SoundFocus(QObject *parent = nullptr);
    struct Player {
        Kind kind = Song;
        bool on = false;
        std::function<void()> pause, resume;
        // Paused for this one, or for the system; none when it was the
        // listener who paused it.
        QObject *waitsFor = nullptr;
        bool waitsForSystem = false;
        QElapsedTimer since;
    };
    void ask();
    QHash<QObject *, Player> m_players;
    QTimer m_letGo;
    bool m_held = false;
};

} // namespace sc
