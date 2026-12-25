#pragma once

class QGuiApplication;

namespace sc::touch {

// Touches as the phone's own lists take them, for every list in the app:
// - a finger that has moved is scrolling, not tapping, and scrolls the way
//   it moves (a row of covers does not take a swipe up the page);
// - a list thrown glides on as Android's (or iOS's) own lists do.
void install(QGuiApplication *app);

// Settings → Interface → Fling glide: 0.015 is Android's own friction. 0
// leaves flings to Qt (Reduce motion, e-ink).
void setFriction(double friction);

} // namespace sc::touch
