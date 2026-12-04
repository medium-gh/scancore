#pragma once

#include <QList>
#include <QRectF>
#include <QString>

namespace sc::translation {

// A line of text found on a page, in the picture's pixels.
struct TextLine {
    QRectF box;
    QString text;
    // How sure the reader is (0 to 1), where it says.
    double score = 1;
};

// Lines that belong together (a speech bubble, a caption): what is
// translated as one and drawn over as one.
struct TextBlock {
    QRectF box;
    QString text;
    // Written top to bottom in columns (Japanese and Chinese manga).
    bool vertical = false;
    // How tall the original's letters are (a column's width when vertical);
    // 0 when not known.
    double size = 0;
    // Where the translation can go: the open space around the text that
    // is the colour behind it (the bubble's inside), and that colour and
    // the text's own ("#rrggbb"); empty when not known (app/Bubbles).
    QRectF room;
    QString fill, ink;
};

// Whether a line read off a page is worth translating: it has letters (not
// a page number, an arrow or dots) and the reader is fairly sure of it
// (stray marks of the drawing read as text score low).
bool worthTranslating(const QString &text, double score);

// Groups lines into blocks: horizontal lines one under the other and
// overlapping sideways, or vertical columns side by side and overlapping
// up and down. Text is joined in reading order: lines top to bottom, columns
// right to left; with spaces unless the language writes without them (zh,
// ja). Blocks come in reading order (top to bottom; right to left for
// vertical writing).
QList<TextBlock> groupLines(const QList<TextLine> &lines, const QString &language);

// Whether a language writes words without spaces between them.
bool writesWithoutSpaces(const QString &language);

} // namespace sc::translation
