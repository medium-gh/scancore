#pragma once

#include "core/translation/Layout.h"

#include <QImage>
#include <QList>

namespace sc::translation {

// How each block's translation can sit on the page as if it were drawn
// there: the colour behind the text (a bubble's white, a caption's black,
// a tinted panel's tone), the text's own colour, and the open space of that
// colour around it, where the translation has room. Fills each block's
// fill, ink and room (in the picture's pixels).
void fitToPage(const QImage &image, QList<TextBlock> &blocks);

} // namespace sc::translation
