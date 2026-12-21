#pragma once

#include <QByteArray>
#include <QString>

namespace sc::subs {

// WebVTT, ASS/SSA or SRT as SubRip. Empty when nothing readable is in `body`.
QByteArray toSrt(const QByteArray &body, double offset = 0);

} // namespace sc::subs
