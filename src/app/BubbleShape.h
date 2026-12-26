#pragma once

#include <QImage>
#include <QPoint>
#include <QRect>

#include <optional>

namespace sc::bubbles {

// A speech bubble as it stands on a picture of the page.
struct Shape {
    QRect box;   // the bubble with its outline
    QRect frame; // with room around it for a shadow (may leave the picture)
    // As large as `frame`: red is the bubble with a soft edge, green its shadow.
    QImage mask;
};

// The speech bubble or caption under `at`: a plain patch of one colour with
// an outline (or other colours) around it and lettering inside. `page` is
// where the page lies on the picture; a patch that reaches its edge is the
// gutter, and one cut off by the picture's edge is not whole. `most` is the
// largest share of the page one may take. Method after Foldchiyomi's
// (written anew here; its papers may be of any colour, not only white).
std::optional<Shape> find(const QImage &picture, QPoint at, const QRect &page, double most = 0.12);

} // namespace sc::bubbles
