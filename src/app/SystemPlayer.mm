// AVPlayer for SystemPlayer (iPhone and iPad). Built with ARC
// (src/CMakeLists.txt). Everything here runs on the main thread; what the
// system says on another one is sent there first.

#import <AVFoundation/AVFoundation.h>
#import <UIKit/UIKit.h>

#include "SystemPlayer.h"

#include <QCoreApplication>
#include <QFile>

#include <algorithm>
#include <cmath>
#include <utility>

// Hears that an item can play, or that it never will.
@interface ScItemWatcher : NSObject
@property(nonatomic, copy) void (^told)(void);
@end

@implementation ScItemWatcher
- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    void (^told)(void) = self.told;
    if (told)
        dispatch_async(dispatch_get_main_queue(), told);
}
@end

namespace sc {

namespace {

CMTime timeOf(double seconds) { return CMTimeMakeWithSeconds(seconds, 1000); }

// [{title, time}], as AudioPlayer tells them.
QVariantList chaptersOf(AVAsset *asset) {
    QVariantList out;
    for (AVTimedMetadataGroup *group in [asset chapterMetadataGroupsBestMatchingPreferredLanguages:[NSLocale preferredLanguages]]) {
        const double at = CMTimeGetSeconds(group.timeRange.start);
        if (!std::isfinite(at))
            continue;
        AVMetadataItem *title = [AVMetadataItem metadataItemsFromArray:group.items
                                                  filteredByIdentifier:AVMetadataCommonIdentifierTitle].firstObject;
        out.append(QVariantMap{{QStringLiteral("title"), QString::fromNSString(title.stringValue ?: @"")}, {QStringLiteral("time"), at}});
    }
    return out;
}

} // namespace

struct SystemPlayer::Private {
    SystemPlayer *q;
    AVPlayer *player = nil;
    AVPlayerItem *item = nil;
    id clock = nil; // (it runs while it is held)
    ScItemWatcher *watcher = nil;
    NSMutableArray *tokens = nil;
    // Open for as long as it plays: a folder chosen in Files can be read only
    // while the app holds a file of it (Qt asks the system for it).
    QFile file;
    // From one file to the next there is no sound, and an app without any is
    // put to sleep when the screen is off.
    UIBackgroundTaskIdentifier awake = UIBackgroundTaskInvalid;
    bool opened = false;

    void stayAwake(bool on) {
        UIApplication *app = [UIApplication sharedApplication];
        if (awake != UIBackgroundTaskInvalid)
            [app endBackgroundTask:std::exchange(awake, UIBackgroundTaskInvalid)];
        if (on)
            awake = [app beginBackgroundTaskWithExpirationHandler:^{ stayAwake(false); }];
    }

    void take(AVURLAsset *asset) {
        if (!asset.playable)
            return q->fail();
        const int turn = q->m_turn;
        item = [AVPlayerItem playerItemWithAsset:asset];
        // Made for voices, at any speed.
        item.audioTimePitchAlgorithm = AVAudioTimePitchAlgorithmTimeDomain;
        watcher = [[ScItemWatcher alloc] init];
        watcher.told = ^{
            if (turn == q->m_turn)
                hear(asset);
        };
        [item addObserver:watcher forKeyPath:@"status" options:NSKeyValueObservingOptionInitial | NSKeyValueObservingOptionNew context:nullptr];
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        tokens = [NSMutableArray array];
        [tokens addObject:[center addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                              object:item
                                               queue:[NSOperationQueue mainQueue]
                                          usingBlock:^(NSNotification *) {
                                              if (turn == q->m_turn)
                                                  q->over();
                                          }]];
        [tokens addObject:[center addObserverForName:AVPlayerItemFailedToPlayToEndTimeNotification
                                              object:item
                                               queue:[NSOperationQueue mainQueue]
                                          usingBlock:^(NSNotification *) {
                                              if (turn == q->m_turn)
                                                  q->fail();
                                          }]];
        [player replaceCurrentItemWithPlayerItem:item];
    }

    void hear(AVURLAsset *asset) {
        if (item.status == AVPlayerItemStatusFailed)
            return q->fail();
        if (item.status != AVPlayerItemStatusReadyToPlay || opened)
            return;
        opened = true;
        const int turn = q->m_turn;
        if (const double length = CMTimeGetSeconds(asset.duration); std::isfinite(length) && length > 0) {
            q->m_duration = length;
            emit q->durationChanged();
        }
        if (turn == q->m_turn)
            emit q->chaptersFound(chaptersOf(asset));
        if (turn == q->m_turn)
            goToStart();
    }

    // To where it was to begin; it may have been sent elsewhere meanwhile.
    void goToStart() {
        const int turn = q->m_turn;
        const double start = q->m_position;
        if (start <= 0)
            return q->ready();
        [player seekToTime:timeOf(start)
              toleranceBefore:kCMTimeZero
               toleranceAfter:kCMTimeZero
            completionHandler:^(BOOL) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (turn == q->m_turn)
                        q->m_position == start ? q->ready() : goToStart();
                });
            }];
    }
};

SystemPlayer *SystemPlayer::forBooks() {
    static auto *player = new SystemPlayer(QCoreApplication::instance());
    return player;
}

SystemPlayer::SystemPlayer(QObject *parent) : QObject(parent), d(std::make_unique<Private>()) {
    d->q = this;
    d->player = [[AVPlayer alloc] init];
    // A file of this device: nothing to wait for.
    d->player.automaticallyWaitsToMinimizeStalling = NO;
    d->clock = [d->player addPeriodicTimeObserverForInterval:CMTimeMake(1, 5)
                                                       queue:dispatch_get_main_queue()
                                                  usingBlock:^(CMTime time) {
                                           const double at = CMTimeGetSeconds(time);
                                           if (m_source.isEmpty() || m_loading || m_ended || m_stale || m_jumps > 0 || !std::isfinite(at))
                                               return;
                                           m_position = std::max(0.0, at);
                                           emit positionChanged();
                                       }];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    // A call: it waits, and goes on when the system says so.
    [center addObserverForName:AVAudioSessionInterruptionNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
                        const auto type = [note.userInfo[AVAudioSessionInterruptionTypeKey] unsignedIntegerValue];
                        const auto options = [note.userInfo[AVAudioSessionInterruptionOptionKey] unsignedIntegerValue];
                        if (type == AVAudioSessionInterruptionTypeBegan) {
                            const bool played = m_wanted;
                            if (played)
                                pause();
                            m_interrupted = played;
                        } else if (std::exchange(m_interrupted, false) && (options & AVAudioSessionInterruptionOptionShouldResume)) {
                            play();
                        }
                    }];
    // Headphones pulled out: never on through the speaker.
    [center addObserverForName:AVAudioSessionRouteChangeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
                        const auto reason = [note.userInfo[AVAudioSessionRouteChangeReasonKey] unsignedIntegerValue];
                        if (reason == AVAudioSessionRouteChangeReasonOldDeviceUnavailable && m_wanted)
                            pause();
                    }];
}

SystemPlayer::~SystemPlayer() { drop(); }

void SystemPlayer::drop() {
    ++m_turn;
    m_jumps = 0;
    [d->player pause];
    if (d->item)
        [d->item removeObserver:d->watcher forKeyPath:@"status"];
    for (id token in d->tokens)
        [[NSNotificationCenter defaultCenter] removeObserver:token];
    d->tokens = nil;
    d->watcher = nil;
    d->item = nil;
    d->opened = false;
    [d->player replaceCurrentItemWithPlayerItem:nil];
    d->file.close();
}

void SystemPlayer::open(const QString &path, double start, bool paused) {
    drop();
    const int turn = m_turn;
    m_source = path;
    m_position = std::max(0.0, start);
    m_duration = 0;
    m_loading = true;
    m_ended = false;
    m_stale = false;
    m_interrupted = false;
    m_wanted = !paused;
    m_paused = paused;
    d->stayAwake(true);
    emit sourceChanged();
    emit positionChanged();
    emit durationChanged();
    emit loadingChanged();
    emit pausedChanged();
    if (turn != m_turn)
        return;
    d->file.setFileName(path);
    if (!d->file.open(QIODevice::ReadOnly)) {
        QMetaObject::invokeMethod(this, [this, turn] { if (turn == m_turn) fail(); }, Qt::QueuedConnection);
        return;
    }
    // Jumps land where they should, in an mp3 too.
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path.toNSString()]
                                            options:@{AVURLAssetPreferPreciseDurationAndTimingKey : @YES}];
    [asset loadValuesAsynchronouslyForKeys:@[ @"playable", @"duration", @"availableChapterLocales" ]
                         completionHandler:^{
                             dispatch_async(dispatch_get_main_queue(), ^{
                                 if (turn == m_turn)
                                     d->take(asset);
                             });
                         }];
}

void SystemPlayer::ready() {
    const int turn = m_turn;
    m_loading = false;
    emit loadingChanged();
    emit pausedChanged();
    emit positionChanged();
    if (turn != m_turn)
        return;
    if (m_wanted)
        run();
    d->stayAwake(false);
}

void SystemPlayer::run() {
    // With the screen off and the switch at the side on silent as well. (It
    // is not given back: a voice reading aloud may have it by then.)
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeSpokenAudio options:0 error:nil];
    // (Not during a call.)
    if (![session setActive:YES error:nil])
        return pause();
    applyVolume();
    [d->player playImmediatelyAtRate:float(m_speed)];
}

void SystemPlayer::over() {
    m_ended = true;
    m_wanted = false;
    m_paused = true;
    if (m_duration > 0)
        m_position = m_duration;
    // The next file is opened from here.
    d->stayAwake(true);
    emit pausedChanged();
    emit finished();
    if (!m_loading)
        d->stayAwake(false);
}

void SystemPlayer::fail() {
    [d->player pause];
    m_loading = false;
    m_wanted = false;
    m_paused = true;
    m_stale = true;
    d->stayAwake(false);
    emit loadingChanged();
    emit pausedChanged();
    emit failed();
}

// Said a moment later, as AudioPlayer does.
void SystemPlayer::setPaused(bool paused) {
    QMetaObject::invokeMethod(this, [this, paused, turn = m_turn] {
        if (turn != m_turn || m_ended || m_stale || m_paused == paused || m_wanted == paused)
            return;
        m_paused = paused;
        emit pausedChanged();
    }, Qt::QueuedConnection);
}

void SystemPlayer::play() {
    if (m_source.isEmpty())
        return;
    if (m_ended || m_stale)
        return open(m_source, m_ended ? 0 : m_position, false);
    m_interrupted = false;
    m_wanted = true;
    if (!m_loading)
        run();
    setPaused(false);
}

void SystemPlayer::pause() {
    if (m_source.isEmpty() || m_ended || m_stale)
        return;
    m_interrupted = false;
    m_wanted = false;
    [d->player pause];
    setPaused(true);
}

void SystemPlayer::seek(double seconds) {
    if (m_source.isEmpty())
        return;
    m_position = std::max(0.0, seconds);
    emit positionChanged();
    if (m_loading || m_ended || m_stale)
        return;
    ++m_jumps;
    [d->player seekToTime:timeOf(m_position)
          toleranceBefore:kCMTimeZero
           toleranceAfter:kCMTimeZero
        completionHandler:^(BOOL) {
            dispatch_async(dispatch_get_main_queue(), ^{ m_jumps = std::max(0, m_jumps - 1); });
        }];
}

void SystemPlayer::stop() {
    drop();
    d->stayAwake(false);
    m_source.clear();
    m_position = 0;
    m_duration = 0;
    m_loading = false;
    m_ended = false;
    m_stale = false;
    m_interrupted = false;
    m_wanted = false;
    m_paused = true;
    emit sourceChanged();
    emit loadingChanged();
    emit pausedChanged();
}

void SystemPlayer::setSound(const QVariantMap &sound) {
    m_speed = std::clamp(sound.value(QStringLiteral("speed"), 1).toDouble(), 0.5, 3.0);
    if (m_wanted && !m_loading)
        d->player.rate = float(m_speed);
}

void SystemPlayer::setPart(double part) {
    m_part = std::clamp(part, 0.0, 1.0);
    applyVolume();
}

void SystemPlayer::setVolume(double volume) {
    m_volume = std::clamp(volume, 0.0, 100.0);
    applyVolume();
}

void SystemPlayer::setMuted(bool muted) { d->player.muted = muted; }

// As loud as mpv is at the same number: its cube.
void SystemPlayer::applyVolume() { d->player.volume = float(std::pow(m_volume / 100, 3) * m_part); }

} // namespace sc
