#pragma once

#include "Platform.h"

#include <functional>

namespace sc::desktopnotices {

// New chapters and announcements among the computer's own notifications,
// with a cover and buttons as phones have them: Windows' toasts, and the
// freedesktop.org ones on Linux desktops. macOS, and a session without that
// service, keep the tray's message (show answers false).
//
// `tapped` gets the link of what was tapped (Notice::link, or a button's),
// empty for a notification without one; on the GUI thread. Called once, when
// the interface is up.
void start(std::function<void(const QString &link)> tapped);
// On the GUI thread. One of several in a row pops up, the rest wait quietly
// in the system's list.
bool show(const platform::Notice &notice);

} // namespace sc::desktopnotices
