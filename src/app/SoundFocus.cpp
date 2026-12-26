#include "SoundFocus.h"

#ifdef Q_OS_ANDROID
#include "Platform.h"
#endif

#include <QCoreApplication>
#include <QList>

#include <algorithm>
#include <utility>

namespace sc {

namespace {
// After a longer video the song stays paused: it would come out of nowhere.
constexpr qint64 kShort = 5 * 60 * 1000;

void wantSound(bool on) {
#ifdef Q_OS_ANDROID
    platform::wantSound(on);
#else
    Q_UNUSED(on)
#endif
}
} // namespace

SoundFocus *SoundFocus::instance() {
    static auto *focus = new SoundFocus(QCoreApplication::instance());
    return focus;
}

SoundFocus::SoundFocus(QObject *parent) : QObject(parent) {
#ifdef Q_OS_ANDROID
    platform::setSoundTaken([this](int what) { taken(Taken(what)); });
#endif
    // Kept through the moment between two songs.
    m_letGo.setSingleShot(true);
    m_letGo.setInterval(1500);
    connect(&m_letGo, &QTimer::timeout, this, [this] {
        m_held = false;
        wantSound(false);
    });
}

void SoundFocus::set(QObject *who, Kind kind, bool on, std::function<void()> pause, std::function<void()> resume) {
    auto &player = m_players[who];
    if (player.pause && player.on == on)
        return;
    player.kind = kind;
    player.on = on;
    player.pause = std::move(pause);
    player.resume = std::move(resume);
    if (on) {
        player.waitsFor = nullptr;
        player.waitsForSystem = false;
        QList<std::function<void()>> quiet;
        for (auto it = m_players.begin(); it != m_players.end(); ++it) {
            if (it.key() == who || it->kind == Video || !it->on)
                continue;
            if (kind == Video) {
                it->waitsFor = who;
                it->since.start();
            } else if (kind != Book && it->kind != Book) {
                continue;
            }
            quiet.append(it->pause);
        }
        for (const auto &hush : quiet)
            hush();
    }
    ask();
}

void SoundFocus::gone(QObject *who) {
    m_players.remove(who);
    QList<std::function<void()>> again;
    for (auto &player : m_players) {
        if (player.waitsFor != who)
            continue;
        player.waitsFor = nullptr;
        if (!player.on && player.since.elapsed() < kShort)
            again.append(player.resume);
    }
    for (const auto &resume : again)
        resume();
    ask();
}

void SoundFocus::ask() {
    const bool any = std::any_of(m_players.cbegin(), m_players.cend(), [](const Player &p) { return p.on; });
    if (any) {
        m_letGo.stop();
        if (!m_held) {
            m_held = true;
            wantSound(true);
        }
    } else if (m_held && !m_letGo.isActive()) {
        // One that waits for a call to end keeps its place.
        if (std::none_of(m_players.cbegin(), m_players.cend(), [](const Player &p) { return p.waitsForSystem; }))
            m_letGo.start();
    }
}

void SoundFocus::taken(Taken what) {
    QList<std::function<void()>> calls;
    if (what == Back) {
        for (auto &player : m_players)
            if (std::exchange(player.waitsForSystem, false) && !player.on)
                calls.append(player.resume);
    } else {
        for (auto &player : m_players) {
            if (what != LostForNow) {
                player.waitsFor = nullptr;
                player.waitsForSystem = false;
            }
            if (!player.on)
                continue;
            player.waitsForSystem = what == LostForNow;
            calls.append(player.pause);
        }
        // Another app's from now on: asked for again by the next play.
        if (what == Lost)
            m_held = false;
    }
    for (const auto &call : calls)
        call();
    ask();
}

} // namespace sc
