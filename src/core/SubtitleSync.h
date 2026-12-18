#pragma once

#include <QByteArray>
#include <QList>

#include <cstdint>
#include <optional>
#include <utility>
#include <vector>

// Subtitle timing from the audio, on the device: where people speak (by
// loudness, in 10 ms frames) against when the subtitles show, slid until
// they line up. No model and no network; the player decodes the audio.
namespace sc::subsync {

// The cues of an SRT, WebVTT or ASS/SSA file: [start, end] in seconds.
QList<std::pair<double, double>> parseCues(const QByteArray &text);

// Speech (1) or not (-1) for each 10 ms of 16-bit mono samples: by
// speech-band loudness over the last few seconds, and by the rise and fall
// of syllables.
std::vector<int8_t> speechFrames(const int16_t *samples, size_t count, int rate);
std::vector<int8_t> syllableFrames(const int16_t *samples, size_t count, int rate);

struct Match {
    double delay = 0;      // seconds to add to every cue (mpv's sub-delay)
    double speed = 1;      // to multiply cue times by first (mpv's sub-speed)
    double confidence = 0; // how far the best fit stands out (z-score)
};

// The delay (within ±maxShift seconds) and speed that line the cues up
// with the speech heard from `windowStart` on; nothing when no fit stands
// out.
std::optional<Match> align(const std::vector<int8_t> &speech, double windowStart,
                           const QList<std::pair<double, double>> &cues, double maxShift = 20, double minConfidence = 4);

// Both ways of hearing speech, which must agree (or one be beyond doubt).
std::optional<Match> alignSpeech(const int16_t *samples, size_t count, int rate, double windowStart,
                                 const QList<std::pair<double, double>> &cues, double maxShift = 20);

} // namespace sc::subsync
