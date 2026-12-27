package android.graphics;

import com.mediumdev.scancore.host.ios.Native;
import java.io.File;

// iPhone and iPad: a family of the system's fonts and a style. A font an
// extension brings along is not read; the system's stands in.
public class Typeface {
    public static final int NORMAL = 0, BOLD = 1, ITALIC = 2, BOLD_ITALIC = 3, STYLE_MASK = 3;
    public static final String DEFAULT_FAMILY = "sans-serif";
    public static final Typeface DEFAULT = new Typeface(DEFAULT_FAMILY, NORMAL);
    public static final Typeface DEFAULT_BOLD = new Typeface(DEFAULT_FAMILY, BOLD);
    public static final Typeface SANS_SERIF = DEFAULT;
    public static final Typeface SERIF = new Typeface("serif", NORMAL);
    public static final Typeface MONOSPACE = new Typeface("monospace", NORMAL);

    final String family;
    final int style;

    private Typeface(String family, int style) {
        this.family = family;
        this.style = style & STYLE_MASK;
    }

    public static Typeface create(String familyName, int style) {
        final String name = familyName == null ? DEFAULT_FAMILY : familyName;
        return new Typeface(name.startsWith("serif") ? "serif" : name.startsWith("mono") ? "monospace" : DEFAULT_FAMILY, style);
    }

    public static Typeface create(Typeface family, int style) { return new Typeface(family == null ? DEFAULT_FAMILY : family.family, style); }

    public static Typeface create(Typeface family, int weight, boolean italic) {
        return create(family, (weight >= 600 ? BOLD : NORMAL) | (italic ? ITALIC : NORMAL));
    }

    public static Typeface defaultFromStyle(int style) { return new Typeface(DEFAULT_FAMILY, style); }

    public static Typeface createFromFile(File file) { return DEFAULT; }

    public static Typeface createFromFile(String path) { return DEFAULT; }

    public int getStyle() { return style; }

    public int getWeight() { return isBold() ? 700 : 400; }

    public final boolean isBold() { return (style & BOLD) != 0; }

    public final boolean isItalic() { return (style & ITALIC) != 0; }

    float width(String text, float size) { return text.isEmpty() ? 0 : Native.textWidth(text, family, style, size); }

    float[] metrics(float size) { return Native.textMetrics(family, style, size); }

    // For android.text.Lines.
    public int lineEnd(String text, int start, float size, float width) { return Native.lineEnd(text, start, family, style, size, width); }
}
