#pragma once

#include <functional>

class QGuiApplication;
class QObject;

namespace sc::touch {

// Touches as the phone's own lists take them, for every list in the app:
// - a finger that has moved is scrolling, not tapping, and scrolls the way
//   it moves (a row of covers does not take a swipe up the page);
// - a list thrown glides on as Android's (or iOS's) own lists do.
void install(QGuiApplication *app);

// Settings → Interface → Fling glide: 0.015 is Android's own friction. 0
// leaves flings to Qt (Reduce motion, e-ink).
void setFriction(double friction);

// More than one finger on the glass (Android and iOS).
struct Fingers {
    // Another came down since the first one did: none of them taps. True
    // until all are up and a new one comes down.
    bool several = false;
    // It only rests beside one that has scrolled, as the hand around the
    // phone does, and is no pinch either: until it moves as one.
    bool idle = false;
};
Fingers fingers();
// Called as either changes, for as long as `owner` is there.
void whenFingersChange(QObject *owner, std::function<void()> then);

} // namespace sc::touch
