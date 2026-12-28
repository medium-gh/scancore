#pragma once

#include <QElapsedTimer>
#include <QQuickFramebufferObject>
#include <QVariantList>
#include <QVariantMap>

#include "core/LiveLines.h"
#include "core/Task.h"

#include <QPointer>

#include <functional>
#include <memory>
#include <utility>

class QTimer;

namespace sc {

struct MpvCore;

// The native video player: libmpv drawing through its render API straight
// into the Qt Quick scene (OpenGL; no frame ever goes through the CPU),
// with hardware decoding where the system has it. It plays one address
// with the headers its source needs, adds external subtitle and audio
// tracks, and reports where it is for resume, skips and auto-next.
// Without OpenGL mpv draws with the processor instead (PlainPictures).
// Builds without libmpv have the type but no player (available is false).
class MpvPlayer : public QQuickFramebufferObject {
    Q_OBJECT
    QML_ELEMENT
    // Built with libmpv and able to draw here.
    Q_PROPERTY(bool available READ available CONSTANT)
    // What to play: an http(s) address, the headers to send with it
    // ({name: value}; User-Agent and Referer included), and options the
    // video's source asked for ({name: value}; only safe ones are used).
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QVariantMap headers READ headers WRITE setHeaders NOTIFY headersChanged)
    Q_PROPERTY(QVariantMap options READ options WRITE setOptions NOTIFY optionsChanged)
    // External tracks: [{url, lang}].
    Q_PROPERTY(QVariantList subtitles READ subtitles WRITE setSubtitles NOTIFY subtitlesChanged)
    Q_PROPERTY(QVariantList audio READ audio WRITE setAudio NOTIFY audioChanged)
    // Where the next source starts, in seconds.
    Q_PROPERTY(double startAt READ startAt WRITE setStartAt NOTIFY startAtChanged)
    // The picture height a stream with several (HLS variants) starts at:
    // the tallest at or under it, else the shortest; 0 for the best.
    Q_PROPERTY(int preferredHeight READ preferredHeight WRITE setPreferredHeight NOTIFY preferredHeightChanged)
    // Audio languages to pick first, as mpv's alang ("eng,en"); empty for
    // the stream's own default.
    Q_PROPERTY(QString audioLanguages READ audioLanguages WRITE setAudioLanguages NOTIFY audioLanguagesChanged)
    // The subtitles the viewer picked last, by name ("English [CC]"), or
    // "off": each episode starts with the track that fits it best, the same
    // name, else the same language, whatever order the source lists them in.
    // Empty: the system's language, else English, else the first.
    Q_PROPERTY(QString subtitleChoice READ subtitleChoice WRITE setSubtitleChoice NOTIFY subtitleChoiceChanged)
    // The viewer's own subtitle file (subtitleFile()), shown before the
    // source's; "" for none.
    Q_PROPERTY(QString ownSubtitle READ ownSubtitle WRITE setOwnSubtitle NOTIFY ownSubtitleChanged)
    // A second language shown with the first, at the top of the picture, by
    // name or code like subtitleChoice; "" for none. Kept for the next file.
    Q_PROPERTY(QString secondSubtitle READ secondSubtitle WRITE setSecondSubtitle NOTIFY secondSubtitleChanged)
    // How far down the second line starts, in % of the height.
    Q_PROPERTY(int secondPosition READ secondPosition WRITE setSecondPosition NOTIFY secondPositionChanged)

    Q_PROPERTY(double position READ position NOTIFY positionChanged)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged)
    // Seconds ahead of the position that are already downloaded.
    Q_PROPERTY(double buffered READ buffered NOTIFY bufferedChanged)
    Q_PROPERTY(bool paused READ paused WRITE setPaused NOTIFY pausedChanged)
    // Waiting for the network (before the first frame or while playing).
    Q_PROPERTY(bool buffering READ buffering NOTIFY bufferingChanged)
    Q_PROPERTY(bool loaded READ loaded NOTIFY loadedChanged)
    Q_PROPERTY(bool ended READ ended NOTIFY endedChanged)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged)
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged)
    // Where subtitles sit, in % of the height from the top (100: their
    // usual place); raised while controls cover the bottom.
    Q_PROPERTY(int subtitlePosition READ subtitlePosition WRITE setSubtitlePosition NOTIFY subtitlePositionChanged)
    // How subtitles and the picture look (Settings → Anime): {subtitleScale,
    // subtitleOutline, subtitleColor, subtitleBox, sharpen: off|fast|hq,
    // fit: fit|crop|stretch|original, evenVolume: quiet parts louder, voices:
    // speech clearer, boost: so many times as loud, smooth: no bands in dark
    // scenes, shaders: the viewer's own files (sharpen: own)}.
    // Subtitles with their own styling (ASS) keep it, apart from the size.
    Q_PROPERTY(QVariantMap look READ look WRITE setLook NOTIFY lookChanged)
    // The subtitles in the viewer's language: read some seconds ahead, put
    // into it by the interpreter, and drawn over the picture instead of
    // their own. Those not translated yet show as they are.
    Q_PROPERTY(bool translateSubtitles READ translateSubtitles WRITE setTranslateSubtitles NOTIFY translateSubtitlesChanged)
    // Why these are shown as they are ("" while nothing is wrong).
    Q_PROPERTY(QString translateProblem READ translateProblem NOTIFY translateProblemChanged)
    // [{id, type: video|audio|sub, title, lang, selected, second (the second
    // subtitles), external, height (video), bitrate (an HLS variant's)}]
    Q_PROPERTY(QVariantList tracks READ tracks NOTIFY tracksChanged)
    // The file's own chapters: [{title, start}], start in seconds.
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged)
    // The picture's width over its height; 0 before there is one.
    Q_PROPERTY(double pictureAspect READ aspect NOTIFY aspectChanged)
    // The hardware decoder in use ("vaapi", "d3d11va", …), empty when the
    // video is decoded in software.
    Q_PROPERTY(QString hwdec READ hwdec NOTIFY hwdecChanged)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)
    // Whose that is: "source" (its server, or what that sent), "device" (it
    // cannot decode or show this video), "" when nobody can tell.
    Q_PROPERTY(QString fault READ fault NOTIFY errorChanged)
    // What `buffering` waits for: "connecting" (to the video's server),
    // "again" (the same after it was lost), "decoder" (another way to decode
    // it, as no picture came), "seeking" or "network"; "" while it plays.
    Q_PROPERTY(QString waiting READ waiting NOTIFY waitingChanged)
    // Meanwhile: bytes a second coming in, 0 once nothing has come for a few
    // seconds.
    Q_PROPERTY(double arriving READ arriving NOTIFY arrivingChanged)
    // On a connection too slow for it a video goes on in a lower picture
    // height by itself, unless its viewer picked one (slowed() says so).
    Q_PROPERTY(bool adapts READ adapts WRITE setAdapts NOTIFY adaptsChanged)
    // What is playing, as mpv knows it, once askFacts() was called: {width,
    // height, codec, hdr, fps, dropped, late, bitrate, audio, rate, channels,
    // audioBitrate}, those that are known.
    Q_PROPERTY(QVariantMap facts READ facts NOTIFY factsChanged)

public:
    explicit MpvPlayer(QQuickItem *parent = nullptr);
    ~MpvPlayer() override;

    // Whether this build plays through libmpv, and the scene can show it.
    // main() says so once it knows the graphics API, and whether that is
    // OpenGL: without it mpv draws the pictures with the processor.
    static bool supported();
    // Straight into the scene, copied back, or in software.
    enum class Decoding { Direct, Copy, Software };
    // What to start with: the setting's choice, and what a TV that never got
    // a picture last time was trying (mpv's name for it, "" for none).
    static Decoding firstDecoding(const QString &choice, bool tv, const QByteArray &interrupted);
    static void setSceneSupported(bool supported);
    static void setSceneOpenGL(bool openGL);
    // Android: FFmpeg and mpv reach Java through the VM, once per process
    // (also for AudioPlayer). Returns mpv's config folder; "" elsewhere.
    static QString prepareAndroid();

    Renderer *createRenderer() const override;

    bool available() const { return supported(); }
    QString source() const { return m_source; }
    void setSource(const QString &source);
    QVariantMap headers() const { return m_headers; }
    void setHeaders(const QVariantMap &headers);
    QVariantMap options() const { return m_options; }
    void setOptions(const QVariantMap &options);
    QVariantList subtitles() const { return m_subtitles; }
    void setSubtitles(const QVariantList &subtitles);
    QVariantList audio() const { return m_audio; }
    void setAudio(const QVariantList &audio);
    double startAt() const { return m_startAt; }
    void setStartAt(double seconds);
    int preferredHeight() const { return m_preferredHeight; }
    void setPreferredHeight(int height);
    QString audioLanguages() const { return m_audioLanguages; }
    void setAudioLanguages(const QString &languages);
    QString subtitleChoice() const { return m_subtitleChoice; }
    void setSubtitleChoice(const QString &choice);
    QString ownSubtitle() const { return m_ownSubtitle; }
    void setOwnSubtitle(const QString &file);
    QString secondSubtitle() const { return m_secondSubtitle; }
    void setSecondSubtitle(const QString &choice);
    int secondPosition() const { return m_secondPosition; }
    void setSecondPosition(int position);
    // A chosen subtitle file as a path mpv can read; "" when it cannot be.
    Q_INVOKABLE QString subtitleFile(const QUrl &url) const;

    double position() const { return m_position; }
    double duration() const { return m_duration; }
    double buffered() const { return m_buffered; }
    bool paused() const { return m_paused; }
    void setPaused(bool paused);
    bool buffering() const { return m_buffering; }
    bool loaded() const { return m_loaded; }
    bool ended() const { return m_ended; }
    double volume() const { return m_volume; }
    void setVolume(double volume);
    bool muted() const { return m_muted; }
    void setMuted(bool muted);
    double speed() const { return m_speed; }
    void setSpeed(double speed);
    int subtitlePosition() const { return m_subtitlePosition; }
    void setSubtitlePosition(int position);
    QVariantMap look() const { return m_look; }
    void setLook(const QVariantMap &look);
    QVariantList tracks() const { return m_tracks; }
    QString hwdec() const { return m_hwdec; }
    QString error() const { return m_error; }
    QString fault() const { return m_fault; }
    QString waiting() const { return m_waiting; }
    double arriving() const { return m_arriving; }
    bool adapts() const { return m_adapts; }
    void setAdapts(bool adapts);
    QVariantMap facts() const { return m_facts; }
    Q_INVOKABLE void askFacts();
    // Why a video was given up, and whose fault that is: mpv's error, the
    // last HTTP error its server answered with (0 for none), what the video
    // is ("HEVC 2160p", "" when nothing of it was read) and whether it is a
    // file on this device.
    static std::pair<QString, QString> reasonOf(int error, int status, const QString &video, bool local);
    bool translateSubtitles() const { return m_translate; }
    void setTranslateSubtitles(bool translate);
    QString translateProblem() const { return m_translateProblem; }
    // Who translates subtitles (App says so): whether those in a language
    // ("" when it is not known) are to be, and the lines, in order.
    struct Interpreter {
        std::function<bool(const QString &language)> wanted;
        std::function<Task *(const QStringList &lines, const QString &language)> translate;
    };
    inline static Interpreter interpreter;
    // The line it draws now (tests).
    QString lineShown() const { return m_lineShown; }

    // Seconds without anything coming in until its server is asked anew
    // (tests are less patient).
    inline static int lostAfter = 20;

    // To an absolute position, or by an offset (both in seconds).
    Q_INVOKABLE void seek(double seconds);
    Q_INVOKABLE void seekBy(double seconds);
    Q_INVOKABLE void togglePause();
    Q_INVOKABLE double aspect() const { return m_aspect; }
    QVariantList chapters() const { return m_chapters; }
    // The picture at `scale` times how it fits, moved by so many of its own
    // widths and heights.
    Q_INVOKABLE void setZoom(double scale, double panX, double panY);
    Q_INVOKABLE void setAudioDelay(int milliseconds);
    // One picture on or back; pauses.
    Q_INVOKABLE void frameStep(bool forward);
    Q_INVOKABLE void adjustSubtitleDelay(int milliseconds);
    // mpv's sub-speed: cue times multiplied (a 25 against 23.976 fps file).
    Q_INVOKABLE void setSubtitleSpeed(double speed);
    // Times the shown subtitle file by the speech in the audio around
    // here (SubtitleSync.h): {delayMs, speed, confidence}. Downloaded
    // subtitle files only.
    Q_INVOKABLE sc::Task *syncSubtitles();
    // Picks a track of a type ("audio", "sub", "second", "video"); id 0
    // turns subtitles off.
    Q_INVOKABLE void setTrack(const QString &type, int id);
    Q_INVOKABLE void stop();

    // From the renderer: it has its mpv render context, so videos can open.
    void rendererReady();
    void rendererGone();
    void rendererFailed();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *data) override;

signals:
    void sourceChanged();
    void headersChanged();
    void optionsChanged();
    void subtitlesChanged();
    void audioChanged();
    void startAtChanged();
    void preferredHeightChanged();
    void audioLanguagesChanged();
    void subtitleChoiceChanged();
    void ownSubtitleChanged();
    void secondSubtitleChanged();
    void secondPositionChanged();
    void positionChanged();
    void durationChanged();
    void bufferedChanged();
    void pausedChanged();
    void bufferingChanged();
    void loadedChanged();
    void endedChanged();
    void volumeChanged();
    void mutedChanged();
    void speedChanged();
    void subtitlePositionChanged();
    void lookChanged();
    void translateSubtitlesChanged();
    void translateProblemChanged();
    void tracksChanged();
    void chaptersChanged();
    void aspectChanged();
    void hwdecChanged();
    void errorChanged();
    void waitingChanged();
    void arrivingChanged();
    void adaptsChanged();
    void factsChanged();
    // It plays on at this height now, as too little came in (0: it has no
    // lower one of its own).
    void slowed(int height);
    // The video ran to its end.
    void finished();

private:
    void load();
    void drainEvents();
    // Whether it can be heard, for the song that plays meanwhile and, on a
    // phone, for other apps.
    void tellFocus();
    bool checkTvPicture(double time);
    // The same on a phone, until its first picture.
    void checkFirstPicture(double time);
    // The same video once more from where it is: decoded one step down, or
    // after its server was lost.
    void openAgain(const QString &why);
    void stepDown();
    void tellFailure(int error);
    // Every second while it waits: whether anything still comes in.
    void watchWait();
    void tellWaiting();
    // The stream ended well before the video does.
    bool cutShort() const;
    void videoTrackLost();
    QString videoName() const;
    // SCANCORE left the screen, or is back on it (phones and TVs): nothing
    // plays on unseen.
    void followScreen();
    bool m_away = false;
    bool m_playsWhenBack = false;
    // Paused as far as anyone here asked (mpv tells m_paused a little later).
    bool m_pauseAsked = false;
    void markTvStartup(bool pending);
    bool m_tv = false;
    // How a TV decodes now: one step down when no picture comes
    // (checkTvPicture).
    Decoding m_decoding = Decoding::Copy;
    static const char *hwdecOf(Decoding decoding);
    bool m_software = false;
    bool m_startupMarked = false;
    double m_lastSample = -1;
    double m_withoutPicture = 0;
    double m_withPicture = 0;
    void fileLoaded();
    void selectExternalAudio(const QVariantList &tracks);
    // Anime4K's shaders for the look's "sharpen".
    void applySharpen(bool fresh = false);
    void sharpenMore();
    QString m_sharpen;
    QStringList m_ownShaders;
    int m_sharpenPasses = 0;
    int m_sharpenTotal = 0;
    int m_sharpenStep = 2;
    QElapsedTimer m_sharpenSince;
    QTimer *m_sharpenTimer = nullptr;
    void setError(const QString &error, const QString &fault = {});
    // The variant for preferredHeight, once a new file's tracks are known.
    void pickVariant();
    void showVariant(int id);
    // It stood still for the network. Twice within two minutes, or once for
    // ten seconds, is a connection too slow for this height.
    void stalled();
    void goLower();
    bool m_adapts = false;
    bool m_variantByHand = false;
    QElapsedTimer m_calm; // since it began, jumped or changed its height
    QElapsedTimer m_stalledAt;
    int m_stalledFor = 0;
    int m_loweredTo = 0;
    QElapsedTimer m_loweredAt;
    void heardFact(int which, const QVariant &value);
    QVariantMap m_facts;
    QVariantMap m_factsComing;
    // The file's own subtitle tracks for subtitleChoice, once they are known.
    void pickSubtitle();
    void addLateSubtitles();
    void pickSecondSubtitle();
    void addOwnSubtitle();
    // Subtitles translated as they play: on or off for the track that shows
    // now; the next seconds of it read (heardAhead gets them, a look at a
    // time) and handed to the interpreter; the line that is on now drawn.
    void interpret();
    void stopInterpreting();
    void readAhead();
    void heardAhead(quint64 reply, const QVariant &value);
    void askInterpreter();
    void showLine();
    void applySubtitleDelay();
    double subtitleTime(double position) const { return (position - m_subtitleDelay) / m_subtitleSpeed; }
    void setTranslateProblem(const QString &problem);
    bool m_translate = false;
    QString m_translateProblem;
    bool m_interpreting = false;
    // The track it is on for, its language and whether it is a file of its
    // own; the one that was given up.
    int m_spokenTrack = 0;
    QString m_spokenLanguage;
    bool m_spokenFile = false;
    int m_givenUp = 0;
    int m_misses = 0;
    LiveLines m_lines;
    QTimer *m_aheadTimer = nullptr;
    quint64 m_aheadRun = 0;
    bool m_aheadBusy = false;
    double m_aheadFrom = 0;
    int m_aheadLooks = 0;
    // Where the picture was meanwhile, and what each look has told.
    double m_aheadAt = 0;
    struct Look {
        QString text;
        double start = -1, end = -1;
    };
    QList<Look> m_aheadSeen;
    QPointer<Task> m_interpreterTask;
    QString m_lineShown;
    QString m_lineDrawn;
    double m_subtitleDelay = 0;
    double m_subtitleSpeed = 1;
    // Which of a video's subtitle files fits subtitleChoice (-1: off).
    int subtitleIndex() const;

    std::shared_ptr<MpvCore> m_core;
    QString m_source;
    QVariantMap m_headers;
    QVariantMap m_options;
    QVariantList m_subtitles;
    QVariantList m_audio;
    QStringList m_audioTargets;
    double m_startAt = 0;
    int m_preferredHeight = 0;
    QString m_audioLanguages;
    bool m_variantPending = false;
    QString m_subtitleChoice;
    bool m_subtitlePending = false;
    // The add-ons' subtitles this video has, and whether the viewer picked.
    QStringList m_lateSubtitles;
    bool m_subtitleByHand = false;
    QString m_ownSubtitle;
    QString m_secondSubtitle;
    bool m_secondPending = false;
    int m_secondPosition = 0;
    double m_position = 0;
    double m_reportedPosition = -1;
    double m_duration = 0;
    double m_buffered = 0;
    // Little of a video from the internet is here yet: downloads slow down.
    bool m_needsRoom = false;
    void leaveRoom(bool gone = false);
    bool m_paused = false;
    bool m_buffering = false;
    bool m_cachePause = false;
    bool m_seeking = false;
    QString m_fault;
    QString m_waiting;
    QString m_openingAgain; // why, until it is loaded
    double m_arriving = 0;
    double m_speedNow = 0;
    // While it waits: how much was ahead at the last look, and for how many
    // seconds that has not grown.
    double m_aheadThen = -1;
    int m_nothingFor = 0;
    QTimer *m_waitTimer = nullptr;
    // Where it was opened again after its server was lost, last.
    double m_cutAt = -1;
    qint64 m_openedAt = 0; // for what its server answered since (Refusals.h)
    int m_failedWith = 0; // mpv's error, told once its log is read
    // The video track that was shown, and its codec and height.
    bool m_hadVideo = false;
    QString m_videoName;
    QElapsedTimer m_pictureBack;
    bool m_loaded = false;
    quint64 m_loadRequest = 100;
    qint64 m_requestedEntry = 0;
    qint64 m_startedEntry = 0;
    bool m_fileReady = false;
    int m_pendingAudioAdds = 0;
    bool m_allowAudioFallback = false;
    bool m_audioOff = false;
    QString m_manualAudioLanguage;
    bool m_ended = false;
    double m_volume = 100;
    bool m_muted = false;
    double m_speed = 1;
    int m_subtitlePosition = 100;
    QVariantMap m_look;
    QVariantList m_tracks;
    QVariantList m_chapters;
    double m_aspect = 0;
    // …before it is turned, and whether it lies on its side.
    double m_uprightAspect = 0;
    bool m_onSide = false;
    int m_turn = 0;
    void setShape(double upright, bool onSide);
    QString m_soundFilter;
    bool m_smooth = false;
    bool m_voices = false;
    // A TV changing its rate for this video (tvMatchRefresh): held still
    // until its picture is back.
    void matchScreen(double framesPerSecond);
    bool m_heldForScreen = false;
    bool m_passthrough = false;
    bool m_matchedScreen = false;
    double m_frameRate = 0;
    QString m_hwdec;
    QString m_error;
    bool m_loadQueued = false;
    bool m_rendererReady = false;
    // For when the scene is thrown away and the picture with it: the track
    // that is shown, where it was, and whether mpv gave up the whole file.
    qint64 m_videoTrack = 0;
    double m_lostAt = 0;
    bool m_reopen = false;
    // Playing from a server in the extension host (ext::holdHost).
    bool m_holdsHost = false;
    bool m_loadWaiting = false;
};

} // namespace sc
