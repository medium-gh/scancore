#include "AudioPlayer.h"

#ifdef Q_OS_ANDROID
#include <QObject>
#include <QCoreApplication>
#include <QJniObject>
#endif

#include "Cast.h"
#include "MediaControls.h"
#include "core/Http.h"
#include "core/StreamRelay.h"
#include "MpvPlayer.h"
#include "Refusals.h"
#include "SoundFocus.h"

#include <QCoreApplication>
#include <QList>
#include <QMetaObject>
#include <QPointer>

#include <algorithm>
#include <clocale>
#include <cmath>
#include <numbers>
#include <utility>

#ifdef SCANCORE_HAVE_MPV
#include <mpv/client.h>
#endif

namespace sc {

struct AudioCore {
#ifdef SCANCORE_HAVE_MPV
    mpv_handle *mpv = nullptr;
    ~AudioCore() {
        if (mpv)
            mpv_terminate_destroy(mpv);
    }
#endif
    // How much of the volume it plays at, while one song fades into another.
    double part = 1;
    // Its song is open: it can start at once.
    bool open = false;
    // Going through a silence, and the last one heard of (its start and end).
    bool quick = false;
    double quietFrom = -1, quietTo = -1;
};

namespace {

constexpr uint64_t kLineUp = 100; // the reply to lineUp()
enum Property : uint64_t { TimePos = 1, Duration, Pause, PausedForCache, IdleActive, Quiet, Chapters };
constexpr double kHurry = 4; // how much faster a silence goes

#ifdef SCANCORE_HAVE_MPV
void command(mpv_handle *mpv, const QStringList &args) {
    QList<QByteArray> utf8;
    for (const auto &a : args)
        utf8.append(a.toUtf8());
    QList<const char *> argv;
    for (const auto &a : utf8)
        argv.append(a.constData());
    argv.append(nullptr);
    mpv_command_async(mpv, 0, argv.data());
}

// A file to play, with options of its own. By name: mpv 0.38 has one more
// argument before the options, and the ones before it refuse that.
void loadFile(mpv_handle *mpv, uint64_t reply, const QString &url, const char *how, const QList<std::pair<const char *, QByteArray>> &options = {}) {
    const auto text = [](const char *words) {
        mpv_node node{};
        node.format = MPV_FORMAT_STRING;
        node.u.string = const_cast<char *>(words);
        return node;
    };
    const auto map = [](mpv_node_list *list) {
        mpv_node node{};
        node.format = MPV_FORMAT_NODE_MAP;
        node.u.list = list;
        return node;
    };
    const auto address = url.toUtf8();
    QList<mpv_node> values;
    QList<char *> names;
    for (const auto &[name, value] : options) {
        names.append(const_cast<char *>(name));
        values.append(text(value.constData()));
    }
    mpv_node_list own{int(values.size()), values.data(), names.data()};
    mpv_node args[] = {text("loadfile"), text(address.constData()), text(how), map(&own)};
    const char *keys[] = {"name", "url", "flags", "options"};
    mpv_node_list list{options.isEmpty() ? 3 : 4, args, const_cast<char **>(keys)};
    auto node = map(&list);
    mpv_command_node_async(mpv, reply, &node);
}

void setFlag(mpv_handle *mpv, const char *name, bool on) {
    int value = on ? 1 : 0;
    mpv_set_property_async(mpv, 0, name, MPV_FORMAT_FLAG, &value);
}

// A song's headers as mpv's options.
struct Fetch {
    QByteArray agent, referer, fields;
    bool operator==(const Fetch &) const = default;
};
Fetch fetchOf(const QVariantMap &headers) {
    Fetch out{Http::userAgent(), {}, {}};
    QStringList fields;
    for (auto it = headers.begin(); it != headers.end(); ++it) {
        const auto name = it.key().toLower();
        if (name == QLatin1String("user-agent"))
            out.agent = it.value().toString().toUtf8();
        else if (name == QLatin1String("referer"))
            out.referer = it.value().toString().toUtf8();
        else
            fields.append(it.key() + QStringLiteral(": ") + it.value().toString());
    }
    out.fields = fields.join(QLatin1Char(',')).toUtf8();
    return out;
}
#endif

} // namespace

AudioPlayer::AudioPlayer(QObject *parent, bool books) : QObject(parent), m_books(books) {
    m_core = makeCore();
    m_fadeStep.setInterval(40);
    connect(&m_fadeStep, &QTimer::timeout, this, &AudioPlayer::fadeOn);
    if (m_books)
        return;

    // The speaker or TV, when songs play on one. It says where it is about
    // once a second: counted on in between.
    m_count.setInterval(250);
    connect(&m_count, &QTimer::timeout, this, &AudioPlayer::countOn);
    m_settle.setSingleShot(true);
    m_settle.setInterval(2500);
    connect(&m_settle, &QTimer::timeout, this, &AudioPlayer::deviceState);
    connect(Cast::instance(), &Cast::stateChanged, this, &AudioPlayer::deviceState);
    connect(Cast::instance(), &Cast::positionChanged, this, &AudioPlayer::devicePosition);

    // The system's buttons, while a song is ours to answer for.
    auto *controls = MediaControls::instance();
    const auto ours = [this, controls] {
        return !m_title.isEmpty() && controls->current().kind == QLatin1String("music");
    };
    connect(controls, &MediaControls::playRequested, this, [this, ours] { if (ours()) play(); });
    connect(controls, &MediaControls::pauseRequested, this, [this, ours] { if (ours()) pause(); });
    connect(controls, &MediaControls::toggleRequested, this, [this, ours] { if (ours()) toggle(); });
    connect(controls, &MediaControls::nextRequested, this, [this, ours] { if (ours()) emit nextRequested(); });
    connect(controls, &MediaControls::previousRequested, this, [this, ours] { if (ours()) emit previousRequested(); });
    connect(controls, &MediaControls::stopRequested, this, [this, ours] {
        if (!ours())
            return;
        leaveDevice(false);
        stop();
        showControls({}, {}, {});
    });
    connect(controls, &MediaControls::seekRequested, this, [this, ours](double seconds) { if (ours()) seek(seconds); });
    // Playing or paused, the length once known and seeks show on the
    // controls (they move the time on by themselves in between).
    connect(this, &AudioPlayer::pausedChanged, this, &AudioPlayer::updateControls);
    connect(this, &AudioPlayer::durationChanged, this, &AudioPlayer::updateControls);
    connect(this, &AudioPlayer::loadingChanged, this, &AudioPlayer::updateControls);
    for (const auto signal : {&AudioPlayer::pausedChanged, &AudioPlayer::sourceChanged, &AudioPlayer::deviceChanged})
        connect(this, signal, this, &AudioPlayer::tellFocus);
}

std::shared_ptr<AudioCore> AudioPlayer::makeCore() {
    auto core = std::make_shared<AudioCore>();
#ifdef SCANCORE_HAVE_MPV
    std::setlocale(LC_NUMERIC, "C");
    MpvPlayer::prepareAndroid();
    auto *mpv = mpv_create();
    if (!mpv)
        return core;
    const auto option = [mpv](const char *name, const char *value) { mpv_set_option_string(mpv, name, value); };
    option("vo", "null");
    option("vid", "no");
    option("config", "no");
    option("load-scripts", "no");
    option("ytdl", "no");
    option("terminal", "no");
    option("idle", "yes");
    option("audio-client-name", "SCANCORE");
    option("gapless-audio", "weak");
    option("replaygain-clip", "no");
    option("replaygain", m_even ? "track" : "no");
    option("cache", "yes");
    // (A book is a file of this device: nothing to keep ready.)
    option("demuxer-max-bytes", m_books ? "4MiB" : "32MiB");
    if (m_books)
        option("demuxer-max-back-bytes", "1MiB");
    option("network-timeout", "30");
    // Tests: more options as "name=value;name=value".
    for (const auto &pair : qEnvironmentVariable("SCANCORE_AUDIO_OPTIONS").split(QLatin1Char(';'), Qt::SkipEmptyParts))
        option(pair.section(QLatin1Char('='), 0, 0).toUtf8().constData(), pair.section(QLatin1Char('='), 1).toUtf8().constData());
    if (mpv_initialize(mpv) < 0) {
        mpv_terminate_destroy(mpv);
        return core;
    }
    core->mpv = mpv;
    mpv_request_log_messages(mpv, "warn");
    mpv_observe_property(mpv, TimePos, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Duration, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(mpv, Pause, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, PausedForCache, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, IdleActive, "idle-active", MPV_FORMAT_FLAG);
    mpv_observe_property(mpv, Quiet, "af-metadata/quiet", MPV_FORMAT_NODE);
    setFlag(mpv, "mute", m_muted);
    applyVolume(*core);
    applySound(*core);
    // mpv's thread says there are events; they are read on this one.
    mpv_set_wakeup_callback(
        mpv,
        [](void *self) {
            QMetaObject::invokeMethod(static_cast<AudioPlayer *>(self), &AudioPlayer::drainEvents, Qt::QueuedConnection);
        },
        this);
#endif
    return core;
}

void AudioPlayer::showControls(const QString &title, const QString &subtitle, const QString &cover, const QString &album) {
    m_title = title;
    m_subtitle = subtitle;
    m_cover = cover;
    m_album = album;
    updateControls();
}

void AudioPlayer::updateControls() {
    if (m_books)
        return;
    // An episode on a TV has them now.
    if (Cast::instance()->active() && !Cast::instance()->music())
        return;
    NowPlaying now;
    now.active = !m_title.isEmpty();
    now.playing = playing() || m_loading;
    now.kind = QStringLiteral("music");
    now.title = m_title;
    now.artist = m_subtitle;
    now.album = m_album;
    now.cover = m_cover;
    now.duration = duration();
    now.position = position();
    now.seekable = duration() > 0;
    // A song that waits does not take them from the book that plays.
    if (const auto &shown = MediaControls::instance()->current(); shown.active && shown.kind == QLatin1String("audiobook") && !now.playing)
        return;
    MediaControls::instance()->show(now);
}

void AudioPlayer::tellFocus() {
    SoundFocus::instance()->set(this, SoundFocus::Song, m_device.isEmpty() && (!m_source.isEmpty() || m_loading) && !m_paused,
                                [this] { pause(); }, [this] { play(); });
}

AudioPlayer::~AudioPlayer() {
#ifdef SCANCORE_HAVE_MPV
    for (const auto &core : {m_core, m_other})
        if (core && core->mpv)
            mpv_set_wakeup_callback(core->mpv, nullptr, nullptr);
#endif
}

AudioPlayer *AudioPlayer::instance() {
    static auto *player = new AudioPlayer(QCoreApplication::instance());
    return player;
}

AudioPlayer *AudioPlayer::forBooks() {
    static auto *player = new AudioPlayer(QCoreApplication::instance(), true);
    return player;
}

bool AudioPlayer::available() const {
#ifdef SCANCORE_HAVE_MPV
    return m_core->mpv != nullptr;
#else
    return false;
#endif
}

// Android: a file in a folder chosen there is a content:// address, which
// mpv reads through a descriptor the system opens for it. A song on
// YouTube's servers comes through SCANCORE's relay.
QString AudioPlayer::playable(const QString &url, const QVariantMap &headers) {
    if (const QUrl address(url); video::StreamRelay::song(address)) {
        Headers list;
        for (auto it = headers.cbegin(); it != headers.cend(); ++it)
            list.append({it.key().toLatin1(), it.value().toString().toUtf8()});
        return video::StreamRelay::wrap(address, list).toString(QUrl::FullyEncoded);
    }
#ifdef Q_OS_ANDROID
    if (url.startsWith(QLatin1String("content:"))) {
        const jint fd = QJniObject::callStaticMethod<jint>("com/mediumdev/scancore/Folders", "openFd",
                                                           "(Landroid/content/Context;Ljava/lang/String;)I",
                                                           QNativeInterface::QAndroidApplication::context().object(),
                                                           QJniObject::fromString(url).object<jstring>());
        if (fd >= 0)
            return QStringLiteral("fdclose://%1").arg(fd);
    }
#endif
    return url;
}

void AudioPlayer::begin(const Song &song, double start, bool paused) {
    m_song = song;
    m_next = {};
    m_wentOn = false;
    m_ended = false;
    m_heard = false;
    m_stale = false;
    m_pauseWanted = false;
    m_paused = paused;
    m_position = start;
    m_shown = false;
    m_cutAt = -1;
    m_reported = start;
    m_duration = 0;
    m_loading = true;
    m_source = song.url;
    setError({});
    emit sourceChanged();
    emit positionChanged();
    emit durationChanged();
    emit loadingChanged();
    emit pausedChanged();
}

void AudioPlayer::load(const QString &url, double start, const QVariantMap &headers, double gain, const QString &plain) {
    // Paused while its address was still asked for: it waits.
    play({url, plain, headers, gain}, start, m_loading && m_source.isEmpty() && m_paused);
}

void AudioPlayer::play(const Song &song, double start, bool paused) {
    if (!m_device.isEmpty()) {
        begin(song, start, paused);
        m_pauseWanted = paused;
        sendToDevice(start);
        return;
    }
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return setError(QStringLiteral("Songs cannot play here."));
    quietOther();
    begin(song, start, paused);
    open(*m_core, song, start, paused);
#endif
}

void AudioPlayer::open(AudioCore &core, const Song &song, double start, bool paused) {
#ifdef SCANCORE_HAVE_MPV
    core.open = false;
    setFlag(core.mpv, "pause", paused);
    // Each song with its own headers; the last one's go back to defaults.
    const auto fetch = fetchOf(song.headers);
    mpv_set_property_string(core.mpv, "user-agent", fetch.agent.constData());
    mpv_set_property_string(core.mpv, "referrer", fetch.referer.constData());
    mpv_set_property_string(core.mpv, "http-header-fields", fetch.fields.constData());
    double gain = song.gain;
    mpv_set_property_async(core.mpv, 0, "volume-gain", MPV_FORMAT_DOUBLE, &gain);
    if (start > 0)
        loadFile(core.mpv, 0, playable(song.url, song.headers), "replace", {{"start", QByteArray::number(start, 'f', 3)}});
    else
        loadFile(core.mpv, 0, playable(song.url, song.headers), "replace");
#else
    Q_UNUSED(core)
    Q_UNUSED(song)
    Q_UNUSED(start)
    Q_UNUSED(paused)
#endif
}

void AudioPlayer::lineUp(const QString &url, const QVariantMap &headers, double gain, const QString &plain) {
#ifdef SCANCORE_HAVE_MPV
    // A speaker or TV is given it when its turn comes.
    if (!m_device.isEmpty() || !m_core->mpv || m_source.isEmpty() || (url.isEmpty() && m_next.url.isEmpty()))
        return;
    // All but the one playing.
    command(m_core->mpv, {QStringLiteral("playlist-clear")});
    if (m_nextApart)
        quietOther();
    m_next = {url, plain, headers, gain};
    if (url.isEmpty())
        return;
    // To fade in, it waits in the other mpv, open and quiet.
    if (m_fade > 0) {
        if (m_fadeStep.isActive())
            quietOther();
        if (!m_other)
            m_other = makeCore();
        if (m_other->mpv) {
            m_nextApart = true;
            m_other->part = 0;
            applyVolume(*m_other);
            open(*m_other, m_next, 0, true);
            return;
        }
    }
    // mpv opens the next one ahead with the headers of the one playing, so
    // only when they are the same.
    const auto fetch = fetchOf(headers);
    setFlag(m_core->mpv, "prefetch-playlist", fetch == fetchOf(m_song.headers));
    // Its options are its own.
    loadFile(m_core->mpv, kLineUp, playable(url, headers), "append",
         {{"user-agent", fetch.agent}, {"referrer", fetch.referer}, {"http-header-fields", fetch.fields}, {"volume-gain", QByteArray::number(gain, 'f', 2)}});
#else
    Q_UNUSED(url)
    Q_UNUSED(headers)
    Q_UNUSED(gain)
    Q_UNUSED(plain)
#endif
}

// ------------------------------------------------------------------ fading

void AudioPlayer::setFade(double seconds) {
    seconds = std::clamp(seconds, 0.0, 12.0);
    if (qFuzzyCompare(seconds + 1, m_fade + 1))
        return;
    m_fade = seconds;
    emit fadeChanged();
#ifdef SCANCORE_HAVE_MPV
    if (m_fade > 0 || !m_other)
        return;
    // Not needed any more. The song opened ahead is asked for at the end.
    if (m_nextApart)
        m_next = {};
    quietOther();
    auto core = std::exchange(m_other, nullptr);
    if (core->mpv)
        mpv_set_wakeup_callback(core->mpv, nullptr, nullptr);
    // Closing mpv waits for its threads: not on the interface's thread.
    runInBackground([core = std::move(core)]() mutable { core.reset(); });
#endif
}

// mpv's volume is the cube root of how loud it is.
void AudioPlayer::applyVolume(AudioCore &core) {
#ifdef SCANCORE_HAVE_MPV
    if (!core.mpv)
        return;
    double level = m_volume * std::cbrt(core.part);
    mpv_set_property_async(core.mpv, 0, "volume", MPV_FORMAT_DOUBLE, &level);
#else
    Q_UNUSED(core)
#endif
}

void AudioPlayer::setPart(double part) {
    part = std::clamp(part, 0.0, 1.0);
    if (qFuzzyCompare(part + 1, m_core->part + 1))
        return;
    m_core->part = part;
    applyVolume(*m_core);
}

void AudioPlayer::crossOver(double seconds) {
#ifdef SCANCORE_HAVE_MPV
    std::swap(m_core, m_other);
    m_nextApart = false;
    m_song = std::exchange(m_next, {});
    m_source = m_song.url;
    m_position = 0;
    m_cutAt = -1;
    m_reported = -1;
    m_duration = 0;
    m_ended = false;
    m_heard = false;
    m_loading = !m_core->open;
    m_fadeLength = seconds;
    m_fadeDone = 0;
    m_core->part = seconds > 0 ? 0 : 1;
    applyVolume(*m_core);
    setFlag(m_core->mpv, "pause", false);
    mpv_get_property_async(m_core->mpv, Duration, "duration", MPV_FORMAT_DOUBLE);
    if (seconds > 0) {
        m_fadeClock.start();
        m_fadeStep.start();
    } else {
        quietOther();
    }
    emit sourceChanged();
    emit positionChanged();
    emit durationChanged();
    emit loadingChanged();
    emit advanced();
#else
    Q_UNUSED(seconds)
#endif
}

void AudioPlayer::fadeOn() {
    // Paused, both wait.
    const double passed = m_fadeClock.restart() / 1000.0;
    if (m_paused || !m_other)
        return;
    m_fadeDone += passed;
    const double t = m_fadeLength > 0 ? std::min(1.0, m_fadeDone / m_fadeLength) : 1;
    // Equally loud all the way through.
    m_core->part = std::sin(t * std::numbers::pi / 2);
    m_other->part = std::cos(t * std::numbers::pi / 2);
    applyVolume(*m_core);
    applyVolume(*m_other);
    if (t >= 1)
        quietOther();
}

void AudioPlayer::quietOther() {
    m_fadeStep.stop();
    m_nextApart = false;
#ifdef SCANCORE_HAVE_MPV
    if (m_other && m_other->mpv) {
        command(m_other->mpv, {QStringLiteral("stop")});
        m_other->open = false;
    }
    if (m_core->part < 1) {
        m_core->part = 1;
        applyVolume(*m_core);
    }
#endif
}

// ------------------------------------------------------------ the controls

void AudioPlayer::setGain(double gain) {
    m_song.gain = gain;
#ifdef SCANCORE_HAVE_MPV
    if (m_core->mpv)
        mpv_set_property_async(m_core->mpv, 0, "volume-gain", MPV_FORMAT_DOUBLE, &gain);
#endif
}

void AudioPlayer::setEven(bool even) {
    m_even = even;
#ifdef SCANCORE_HAVE_MPV
    for (const auto &core : {m_core, m_other})
        if (core && core->mpv)
            mpv_set_property_string(core->mpv, "replaygain", even ? "track" : "no");
#endif
}

QString AudioPlayer::filtersFor(const QVariantMap &sound) {
    QStringList out;
    if (sound.value("lessVoice").toBool()) {
        // A voice is what both sides share; the bass, shared as well, stays.
        out.append(QStringLiteral("@voice:lavfi=[asplit[a][b];[a]lowpass=f=160[low];[b]highpass=f=160,stereotools=mlev=0.04[high];"
                                  "[low][high]amix=inputs=2:normalize=0]"));
    }
    static constexpr int centres[]{31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};
    const auto bands = sound.value("bands").toList();
    QStringList turned;
    double most = 0;
    for (qsizetype i = 0; i < std::min<qsizetype>(bands.size(), std::size(centres)); ++i) {
        const double gain = std::clamp(bands.at(i).toDouble(), -12.0, 12.0);
        if (std::abs(gain) < 0.05)
            continue;
        most = std::max(most, gain);
        turned.append(QStringLiteral("equalizer=f=%1:t=o:w=1:g=%2").arg(centres[i]).arg(gain, 0, 'f', 1));
    }
    if (!turned.isEmpty()) {
        // Room for what is turned up, and nothing past the top.
        if (most > 0)
            turned.prepend(QStringLiteral("volume=%1dB").arg(-most / 2, 0, 'f', 1));
        turned.append(QStringLiteral("alimiter=limit=0.97:level=disabled"));
        out.append(QStringLiteral("@bands:lavfi=[%1]").arg(turned.join(QLatin1Char(','))));
    }
    if (sound.value("skipSilence").toBool())
        out.append(QStringLiteral("@quiet:lavfi=[silencedetect=n=-48dB:d=1]"));
    return out.join(QLatin1Char(','));
}

void AudioPlayer::setSound(const QVariantMap &sound) {
    const auto filters = filtersFor(sound);
    const double speed = std::clamp(sound.value("speed", 1).toDouble(), 0.5, m_books ? 3.0 : 2.0);
    const double pitch = std::pow(2.0, std::clamp(sound.value("pitch", 0).toDouble(), -12.0, 12.0) / 12);
    if (filters == m_filters && qFuzzyCompare(speed, m_speed) && qFuzzyCompare(pitch, m_pitch))
        return;
    m_filters = filters;
    m_speed = speed;
    m_pitch = pitch;
    for (const auto &core : {m_core, m_other})
        if (core)
            applySound(*core);
    updateControls();
}

void AudioPlayer::applySound(AudioCore &core) {
#ifdef SCANCORE_HAVE_MPV
    if (!core.mpv)
        return;
    const auto filters = m_filters.toUtf8();
    const char *chain = filters.constData();
    mpv_set_property_async(core.mpv, 0, "af", MPV_FORMAT_STRING, &chain);
    mpv_set_property_async(core.mpv, 0, "pitch", MPV_FORMAT_DOUBLE, &m_pitch);
    core.quick = false;
    mpv_set_property_async(core.mpv, 0, "speed", MPV_FORMAT_DOUBLE, &m_speed);
#else
    Q_UNUSED(core)
#endif
}

void AudioPlayer::hurry(AudioCore &core, bool on) {
#ifdef SCANCORE_HAVE_MPV
    if (!core.mpv || core.quick == on)
        return;
    core.quick = on;
    double speed = on ? m_speed * kHurry : m_speed;
    mpv_set_property_async(core.mpv, 0, "speed", MPV_FORMAT_DOUBLE, &speed);
#else
    Q_UNUSED(core)
    Q_UNUSED(on)
#endif
}

void AudioPlayer::play() {
    if (m_source.isEmpty()) {
        if (!m_loading)
            return emit wanted();
        m_paused = false;
        return emit pausedChanged();
    }
    // At the end: from the start again. After a failure, and for a speaker
    // that went away meanwhile: opened again, from the same moment.
    if (m_ended || m_stale)
        return play(m_song, m_ended ? 0 : m_position, false);
    if (!m_device.isEmpty()) {
        m_pauseWanted = false;
        if (m_paused && !m_loading)
            hereNow(false);
        return Cast::instance()->resume();
    }
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    setFlag(m_core->mpv, "pause", false);
    if (m_fadeStep.isActive())
        setFlag(m_other->mpv, "pause", false);
#endif
}

void AudioPlayer::pause() {
    if (m_source.isEmpty()) {
        if (m_paused)
            return;
        m_paused = true;
        return emit pausedChanged();
    }
    if (!m_device.isEmpty()) {
        if (m_ended)
            return;
        // Before it plays there is nothing to pause: as soon as it does.
        m_pauseWanted = m_loading;
        if (!m_paused)
            hereNow(true);
        return Cast::instance()->pause();
    }
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    setFlag(m_core->mpv, "pause", true);
    if (m_fadeStep.isActive())
        setFlag(m_other->mpv, "pause", true);
#endif
}

void AudioPlayer::toggle() { m_paused ? play() : pause(); }

void AudioPlayer::waitAt(double seconds, double duration) {
    if (!m_source.isEmpty() || m_loading)
        return;
    m_shown = true;
    m_duration = std::max(0.0, duration);
    m_position = std::max(0.0, seconds);
    emit durationChanged();
    emit positionChanged();
}

void AudioPlayer::seek(double seconds) {
    if (m_source.isEmpty() && !m_shown)
        return;
    m_position = std::max(0.0, seconds);
    m_reported = m_position;
    emit positionChanged();
    if (m_source.isEmpty())
        return;
    if (!m_device.isEmpty()) {
        m_base = m_position;
        m_since.start();
        m_moved.start();
        if (!m_ended && !m_stale)
            Cast::instance()->seek(m_position);
        updateControls();
        return;
    }
#ifdef SCANCORE_HAVE_MPV
    if (!m_core->mpv)
        return;
    if (m_fadeStep.isActive())
        quietOther();
    hurry(*m_core, false);
    command(m_core->mpv, {QStringLiteral("seek"), QString::number(m_position), QStringLiteral("absolute")});
#endif
    updateControls();
}

void AudioPlayer::stop(bool more) {
    if (!m_device.isEmpty()) {
        ++m_sent;
        m_count.stop();
        if (!m_source.isEmpty() && !m_paused)
            Cast::instance()->pause();
    }
#ifdef SCANCORE_HAVE_MPV
    quietOther();
    if (m_core->mpv)
        command(m_core->mpv, {QStringLiteral("stop")});
#endif
    m_source.clear();
    m_song = {};
    m_next = {};
    m_ended = false;
    m_stale = false;
    m_shown = false;
    m_loading = more;
    // The next one plays once its address is here, whatever became of the one
    // before (its end leaves the player paused); only Pause pressed until
    // then, or a song that failed while it was paused, keeps it waiting.
    m_paused = !more || m_waited;
    emit sourceChanged();
    emit loadingChanged();
    emit pausedChanged();
}

void AudioPlayer::setVolume(double volume) {
    volume = std::clamp(volume, 0.0, 100.0);
    if (qFuzzyCompare(volume + 1, m_volume + 1))
        return;
    m_volume = volume;
    for (const auto &core : {m_core, m_other})
        if (core)
            applyVolume(*core);
    emit volumeChanged();
}

void AudioPlayer::setMuted(bool muted) {
    if (muted == m_muted)
        return;
    m_muted = muted;
#ifdef SCANCORE_HAVE_MPV
    for (const auto &core : {m_core, m_other})
        if (core && core->mpv)
            setFlag(core->mpv, "mute", muted);
#endif
    emit volumeChanged();
}

void AudioPlayer::setError(const QString &error) {
    if (error == m_error)
        return;
    m_error = error;
    emit errorChanged();
}

// ------------------------------------------------------- a speaker or a TV

void AudioPlayer::playOn(const QString &device, const QString &name) {
    if (device == m_device)
        return;
    if (device.isEmpty())
        return leaveDevice(true);
#ifdef SCANCORE_HAVE_MPV
    if (m_device.isEmpty()) {
        quietOther();
        if (m_core->mpv)
            command(m_core->mpv, {QStringLiteral("stop")});
    }
#endif
    m_device = device;
    m_deviceName = name;
    m_handed = false;
    emit deviceChanged();
    if (!m_source.isEmpty())
        play(m_song, m_ended ? 0 : m_position, false);
}

void AudioPlayer::leaveDevice(bool goOn) {
    if (m_device.isEmpty())
        return;
    const bool played = !m_paused || (m_loading && !m_pauseWanted);
    const double at = m_ended ? 0 : m_position;
    m_device.clear();
    m_deviceName.clear();
    m_handed = false;
    m_count.stop();
    m_settle.stop();
    ++m_sent;
    if (Cast::instance()->music())
        Cast::instance()->stop();
    emit deviceChanged();
    if (!m_source.isEmpty())
        play(m_song, at, !(goOn && played));
}

void AudioPlayer::sendToDevice(double start) {
    m_base = start;
    m_since.invalidate();
    // From the middle: it may first say it is at the start.
    start > 1 ? m_moved.start() : m_moved.invalidate();
    m_settle.stop();
    // Its name and cover are told right after (showControls).
    QTimer::singleShot(0, this, [this, start, turn = ++m_sent] {
        if (turn != m_sent || m_device.isEmpty() || m_source.isEmpty())
            return;
        m_handed = true;
        Cast::instance()->playSong(m_device, {m_song.plain.isEmpty() ? m_song.url : m_song.plain, m_song.headers, m_title, m_subtitle, m_album, m_cover},
                                   start);
    });
}

// As if it did at once what it was asked; what it says of before is not
// listened to for a moment.
void AudioPlayer::hereNow(bool paused) {
    m_base = m_position;
    m_since.start();
    m_paused = paused;
    m_settle.start();
    paused ? m_count.stop() : m_count.start();
    emit pausedChanged();
}

void AudioPlayer::deviceState() {
    auto *cast = Cast::instance();
    if (m_device.isEmpty()) {
        // An episode had the system's controls: the song's again.
        if (!cast->active() && !m_title.isEmpty())
            updateControls();
        return;
    }
    // An episode plays there now, or it was ended from elsewhere.
    if (!cast->music() && m_handed)
        return leaveDevice(false);
    if (m_source.isEmpty())
        return;
    const auto state = cast->state();
    const bool wasQuiet = m_paused && !m_loading;
    if (state == QLatin1String("playing")) {
        if (m_settle.isActive() && m_paused && !m_loading)
            return;
        m_ended = false;
        m_loading = false;
        m_base = m_position;
        m_since.start();
        if (m_pauseWanted) {
            m_pauseWanted = false;
            m_paused = true;
            m_settle.start();
            cast->pause();
        } else {
            m_paused = false;
            m_count.start();
        }
    } else if (state == QLatin1String("paused")) {
        if (m_settle.isActive() && !m_paused && !m_loading)
            return;
        m_loading = false;
        m_paused = true;
        m_count.stop();
    } else if (state == QLatin1String("connecting") || state == QLatin1String("buffering")) {
        m_loading = true;
        m_count.stop();
        m_base = m_position;
    } else if (state == QLatin1String("ended")) {
        m_loading = false;
        m_paused = true;
        m_ended = true;
        m_count.stop();
        emit loadingChanged();
        emit pausedChanged();
        emit finished();
        return;
    } else if (state == QLatin1String("error")) {
        m_loading = false;
        m_paused = true;
        m_stale = true;
        m_count.stop();
        emit loadingChanged();
        emit pausedChanged();
        const auto name = m_deviceName;
        if (!cast->lost()) {
            m_waited = wasQuiet;
            emit deviceRefused(name);
            m_waited = false;
            return;
        }
        // Nobody was listening: it is found again when they do.
        if (wasQuiet)
            return;
        leaveDevice(false);
        return emit deviceLost(name);
    }
    emit loadingChanged();
    emit pausedChanged();
}

void AudioPlayer::devicePosition() {
    auto *cast = Cast::instance();
    if (m_device.isEmpty() || m_source.isEmpty() || !cast->music() || m_loading)
        return;
    if (cast->duration() > 0 && !qFuzzyCompare(cast->duration(), m_duration)) {
        m_duration = cast->duration();
        emit durationChanged();
    }
    const double said = cast->position();
    const double here = m_base + (m_paused || !m_since.isValid() ? 0 : m_since.elapsed() / 1000.0);
    // It has not got to where it was sent yet.
    if (m_moved.isValid() && m_moved.elapsed() < 3000 && std::abs(said - here) > 1.2)
        return;
    // Whole seconds only: it is somewhere within that one.
    const double there = cast->exact() ? said : std::clamp(here, said, said + 1);
    if (cast->exact() || there != here) {
        m_base = there;
        m_since.start();
    }
    countOn();
}

void AudioPlayer::countOn() {
    double at = m_base + (m_paused || !m_since.isValid() ? 0 : m_since.elapsed() / 1000.0);
    if (m_duration > 0)
        at = std::min(at, m_duration);
    if (std::abs(at - m_position) < 0.05)
        return;
    m_position = at;
    emit positionChanged();
}

// ------------------------------------------------------------- mpv's events

void AudioPlayer::ranOut() {
#ifdef SCANCORE_HAVE_MPV
    // Well before its end: a connection that was cut ends a song as if it
    // were over. Once more from there; one that stops at the same place
    // again is only shorter than it says.
    if (m_song.url.startsWith(QLatin1String("http")) && m_heard && m_duration > 0 && m_position < m_duration - 8 &&
        (m_cutAt < 0 || std::abs(m_cutAt - m_position) > 8)) {
        const double at = m_position;
        play(m_song, at, m_paused);
        m_cutAt = at;
        return;
    }
    // mpv is on to the one lined up.
    if (!m_next.url.isEmpty() && !m_nextApart) {
        m_song = std::exchange(m_next, {});
        m_source = m_song.url;
        m_position = 0;
        m_cutAt = -1;
        m_reported = -1;
        m_duration = 0;
        m_loading = true;
        m_heard = false;
        m_wentOn = true;
        emit sourceChanged();
        emit positionChanged();
        emit durationChanged();
        emit loadingChanged();
        emit advanced();
        return;
    }
    // The next was not open in time to fade in.
    if (m_nextApart)
        return crossOver(0);
    const bool heard = m_heard;
    m_ended = true;
    m_paused = true;
    m_loading = false;
    emit loadingChanged();
    emit pausedChanged();
    // One with no sound in it is not a song that played.
    heard ? emit finished() : emit failed(false);
#endif
}

void AudioPlayer::drainEvents() {
#ifdef SCANCORE_HAVE_MPV
    for (const auto &core : {m_core, m_other})
        if (core && core->mpv)
            drain(core);
#endif
}

void AudioPlayer::drain(const std::shared_ptr<AudioCore> &core) {
#ifdef SCANCORE_HAVE_MPV
    auto *mpv = core->mpv;
    while (true) {
        auto *event = mpv_wait_event(mpv, 0);
        if (event->event_id == MPV_EVENT_NONE)
            break;
        // Only the one playing here says how it goes.
        const bool current = core == m_core && m_device.isEmpty();
        switch (event->event_id) {
        case MPV_EVENT_FILE_LOADED:
            core->open = true;
            hurry(*core, false);
            // One as long as the last changes nothing to tell of: asked.
            if (current)
                mpv_get_property_async(mpv, Duration, "duration", MPV_FORMAT_DOUBLE);
            if (current && m_books)
                mpv_get_property_async(mpv, Chapters, "chapter-list", MPV_FORMAT_NODE);
            break;
        case MPV_EVENT_GET_PROPERTY_REPLY:
            if (event->error < 0)
                break;
            [[fallthrough]];
        case MPV_EVENT_PROPERTY_CHANGE: {
            if (!current)
                break;
            const auto *p = static_cast<mpv_event_property *>(event->data);
            const bool has = p->format != MPV_FORMAT_NONE && p->data;
            const double number = has && p->format == MPV_FORMAT_DOUBLE ? *static_cast<double *>(p->data) : 0.0;
            const bool flag = has && p->format == MPV_FORMAT_FLAG && *static_cast<int *>(p->data) != 0;
            switch (event->reply_userdata) {
            case Quiet: {
                // The filter names a silence when it starts and when it is over.
                double from = core->quietFrom, to = core->quietTo;
                if (has && p->format == MPV_FORMAT_NODE) {
                    const auto *node = static_cast<mpv_node *>(p->data);
                    if (node->format == MPV_FORMAT_NODE_MAP)
                        for (int i = 0; i < node->u.list->num; ++i) {
                            const auto &value = node->u.list->values[i];
                            if (value.format != MPV_FORMAT_STRING)
                                continue;
                            const auto key = QByteArrayView(node->u.list->keys[i]);
                            if (key == "lavfi.silence_start")
                                from = QByteArray(value.u.string).toDouble();
                            else if (key == "lavfi.silence_end")
                                to = QByteArray(value.u.string).toDouble();
                        }
                }
                const bool started = from != core->quietFrom, ended = to != core->quietTo;
                core->quietFrom = from;
                core->quietTo = to;
                if (started || ended)
                    hurry(*core, started && !(ended && to > from));
                break;
            }
            case Chapters: {
                QVariantList found;
                if (has && p->format == MPV_FORMAT_NODE)
                    if (const auto *list = static_cast<mpv_node *>(p->data); list->format == MPV_FORMAT_NODE_ARRAY)
                        for (int i = 0; i < list->u.list->num; ++i) {
                            const auto &entry = list->u.list->values[i];
                            if (entry.format != MPV_FORMAT_NODE_MAP)
                                continue;
                            QVariantMap chapter;
                            for (int k = 0; k < entry.u.list->num; ++k) {
                                const auto key = QByteArrayView(entry.u.list->keys[k]);
                                const auto &value = entry.u.list->values[k];
                                if (key == "title" && value.format == MPV_FORMAT_STRING)
                                    chapter.insert(QStringLiteral("title"), QString::fromUtf8(value.u.string));
                                else if (key == "time" && value.format == MPV_FORMAT_DOUBLE)
                                    chapter.insert(QStringLiteral("time"), value.u.double_);
                            }
                            found.append(chapter);
                        }
                if (!m_source.isEmpty())
                    emit chaptersFound(found);
                break;
            }
            case TimePos: {
                if (!has || m_source.isEmpty())
                    break;
                m_position = number;
                // A few times a second is enough for the scrubber and lyrics.
                if (std::abs(m_position - m_reported) >= 0.1) {
                    m_reported = m_position;
                    emit positionChanged();
                }
                // The system counts at the usual speed: put right now and then.
                if (m_speed != 1 && std::abs(m_position - m_toldAt) > 4) {
                    m_toldAt = m_position;
                    updateControls();
                }
                m_wentOn = false;
                m_heard = true;
                if (m_loading) {
                    m_loading = false;
                    emit loadingChanged();
                    emit pausedChanged();
                }
                // Near its end, with the next one open: they fade. A short
                // song is not faded away.
                const double left = m_duration - m_position;
                if (m_nextApart && m_duration > 0 && !m_paused && m_other->open && left <= std::min(m_fade, m_duration / 4))
                    crossOver(std::max(0.3, left));
                break;
            }
            case Duration:
                // (None as the file closes: the song still has its length.)
                if (!has)
                    break;
                m_duration = number;
                emit durationChanged();
                break;
            case Pause:
                // (With nothing open it only says how it starts.)
                if (m_ended || m_stale || m_source.isEmpty() || m_paused == flag)
                    break;
                m_paused = flag;
                emit pausedChanged();
                break;
            case PausedForCache:
                // Waiting for the network mid-song; the start is the
                // first position (TimePos) that arrives.
                if (!m_source.isEmpty() && m_heard && flag != m_loading) {
                    m_loading = flag;
                    emit loadingChanged();
                    emit pausedChanged();
                }
                break;
            case IdleActive:
                // Nothing came of the one lined up: the usual way.
                if (flag && m_wentOn) {
                    play(m_song, 0, false);
                    break;
                }
                break;
            }
            break;
        }
        case MPV_EVENT_END_FILE: {
            const auto *end = static_cast<mpv_event_end_file *>(event->data);
            if (!current) {
                // The one opened ahead does not open: asked for again when
                // its turn comes.
                if (core == m_other && m_nextApart && end->reason == MPV_END_FILE_REASON_ERROR) {
                    m_nextApart = false;
                    m_next = {};
                }
                break;
            }
            if (end->reason == MPV_END_FILE_REASON_ERROR) {
                const bool waited = m_paused && !m_ended;
                m_loading = false;
                m_paused = true;
                m_stale = true;
                // One lined up would start by itself: the queue says what
                // comes after a song that failed.
                if (!m_next.url.isEmpty())
                    lineUp({});
                emit loadingChanged();
                emit pausedChanged();
                setError(QObject::tr("This song could not be played (%1).").arg(QString::fromUtf8(mpv_error_string(end->error))));
                m_waited = waited;
                emit failed(m_heard);
                m_waited = false;
            } else if (end->reason == MPV_END_FILE_REASON_EOF && !m_source.isEmpty() && !m_ended) {
                ranOut();
            }
            break;
        }
        case MPV_EVENT_COMMAND_REPLY:
            // An mpv that will not take it: the queue loads it at the end.
            if (current && event->reply_userdata == kLineUp && event->error < 0 && !m_nextApart)
                m_next = {};
            break;
        case MPV_EVENT_LOG_MESSAGE: {
            const auto *log = static_cast<mpv_event_log_message *>(event->data);
            refusals::hear(log->text);
            qWarning("mpv audio [%s] %s", log->prefix, QByteArray(log->text).trimmed().constData());
            break;
        }
        default: break;
        }
    }
#else
    Q_UNUSED(core)
#endif
}

} // namespace sc
