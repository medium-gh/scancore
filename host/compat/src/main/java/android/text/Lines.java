package android.text;

import android.graphics.Paint;
import java.awt.RenderingHints;
import java.awt.font.FontRenderContext;
import java.awt.font.LineBreakMeasurer;
import java.awt.font.TextLayout;
import java.awt.font.TextMeasurer;
import java.text.AttributedString;

/**
 * Where a text breaks into lines and how wide it is, asked of Java's own text
 * layout. In a class of its own because Java on an iPhone has no java.awt:
 * host/ios has another one that asks the system.
 */
final class Lines {
    // Of the line next() went over.
    float ascent, descent, leading;

    private final LineBreakMeasurer measurer;

    Lines(String text, Paint paint) {
        measurer = new LineBreakMeasurer(paint.getTypeface().createWithFallback(text).getIterator(), context());
    }

    int position() { return measurer.getPosition(); }

    void next(float width) {
        TextLayout line = measurer.nextLayout(width);
        ascent = line.getAscent();
        descent = line.getDescent();
        leading = line.getLeading();
    }

    static float width(String text, int start, int end, Paint paint) {
        AttributedString styled = paint.getTypeface().createWithFallback(text);
        return (float) new TextMeasurer(styled.getIterator(), context()).getLayout(start, end).getBounds().getWidth();
    }

    private static FontRenderContext context() {
        return new FontRenderContext(null, RenderingHints.VALUE_TEXT_ANTIALIAS_DEFAULT, RenderingHints.VALUE_FRACTIONALMETRICS_DEFAULT);
    }
}
