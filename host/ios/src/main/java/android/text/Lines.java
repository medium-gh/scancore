package android.text;

import android.graphics.Paint;
import android.graphics.Typeface;

// iPhone and iPad: where a text breaks into lines, asked of the system in
// place of java.awt (host/compat has that one).
final class Lines {
    float ascent, descent, leading;

    private final String text;
    private final Typeface typeface;
    private final float size;
    private int at;

    Lines(String text, Paint paint) {
        this.text = text;
        typeface = paint.getTypeface() == null ? Typeface.DEFAULT : paint.getTypeface();
        size = paint.getTextSize();
        final Paint.FontMetrics metrics = paint.getFontMetrics();
        ascent = -metrics.ascent;
        descent = metrics.descent;
        leading = metrics.leading;
    }

    int position() { return at; }

    void next(float width) { at = Math.min(text.length(), Math.max(at + 1, typeface.lineEnd(text, at, size, width))); }

    static float width(String text, int start, int end, Paint paint) { return paint.measureText(text, start, end); }
}
