package android.graphics;

import java.util.Locale;

// iPhone and iPad: what an extension sets before it draws or measures text.
// host/compat's own goes through java.desktop, which does not exist there.
public class Paint {
    public static final int ANTI_ALIAS_FLAG = 0x01, FILTER_BITMAP_FLAG = 0x02, DITHER_FLAG = 0x04, UNDERLINE_TEXT_FLAG = 0x08, STRIKE_THRU_TEXT_FLAG = 0x10,
            FAKE_BOLD_TEXT_FLAG = 0x20, LINEAR_TEXT_FLAG = 0x40, SUBPIXEL_TEXT_FLAG = 0x80, DEV_KERN_TEXT_FLAG = 0x100, EMBEDDED_BITMAP_TEXT_FLAG = 0x400;
    public static final int START_HYPHEN_EDIT_NO_EDIT = 0, END_HYPHEN_EDIT_NO_EDIT = 0;

    // host/compat's text classes name these on their methods.
    public @interface StartHyphenEdit {}

    public @interface EndHyphenEdit {}

    public enum Style { FILL, STROKE, FILL_AND_STROKE }

    public enum Cap { BUTT, ROUND, SQUARE }

    public enum Join { MITER, ROUND, BEVEL }

    public enum Align { LEFT, CENTER, RIGHT }

    public static class FontMetrics {
        public float top, ascent, descent, bottom, leading;
    }

    public static class FontMetricsInt {
        public int top, ascent, descent, bottom, leading;
    }

    private int flags;
    private int color = 0xFF000000;
    private Style style = Style.FILL;
    private Cap cap = Cap.BUTT;
    private Join join = Join.MITER;
    private Align align = Align.LEFT;
    private Typeface typeface = Typeface.DEFAULT;
    private Locale locale = Locale.getDefault();
    private float textSize = 12, strokeWidth, strokeMiter = 4, scaleX = 1, skewX, letterSpacing, wordSpacing;
    private Shader shader;
    private ColorFilter colorFilter;
    private Xfermode xfermode;
    private BlendMode blendMode;
    private PathEffect pathEffect;
    private MaskFilter maskFilter;

    public Paint() { this(0); }

    public Paint(int flags) { this.flags = flags; }

    public Paint(Paint paint) { set(paint); }

    public void reset() { set(new Paint()); }

    public void set(Paint from) {
        flags = from.flags;
        color = from.color;
        style = from.style;
        cap = from.cap;
        join = from.join;
        align = from.align;
        typeface = from.typeface;
        locale = from.locale;
        textSize = from.textSize;
        strokeWidth = from.strokeWidth;
        strokeMiter = from.strokeMiter;
        scaleX = from.scaleX;
        skewX = from.skewX;
        letterSpacing = from.letterSpacing;
        wordSpacing = from.wordSpacing;
        shader = from.shader;
        colorFilter = from.colorFilter;
        xfermode = from.xfermode;
        blendMode = from.blendMode;
        pathEffect = from.pathEffect;
        maskFilter = from.maskFilter;
    }

    public int getFlags() { return flags; }

    public void setFlags(int flags) { this.flags = flags; }

    private boolean has(int flag) { return (flags & flag) != 0; }

    private void put(int flag, boolean on) { flags = on ? flags | flag : flags & ~flag; }

    public final boolean isAntiAlias() { return has(ANTI_ALIAS_FLAG); }

    public void setAntiAlias(boolean on) { put(ANTI_ALIAS_FLAG, on); }

    public final boolean isDither() { return has(DITHER_FLAG); }

    public void setDither(boolean on) { put(DITHER_FLAG, on); }

    public final boolean isLinearText() { return has(LINEAR_TEXT_FLAG); }

    public void setLinearText(boolean on) { put(LINEAR_TEXT_FLAG, on); }

    public final boolean isSubpixelText() { return has(SUBPIXEL_TEXT_FLAG); }

    public void setSubpixelText(boolean on) { put(SUBPIXEL_TEXT_FLAG, on); }

    public final boolean isUnderlineText() { return has(UNDERLINE_TEXT_FLAG); }

    public void setUnderlineText(boolean on) { put(UNDERLINE_TEXT_FLAG, on); }

    public float getUnderlinePosition() { return textSize / 9; }

    public float getUnderlineThickness() { return textSize / 18; }

    public final boolean isStrikeThruText() { return has(STRIKE_THRU_TEXT_FLAG); }

    public void setStrikeThruText(boolean on) { put(STRIKE_THRU_TEXT_FLAG, on); }

    public final boolean isFakeBoldText() { return has(FAKE_BOLD_TEXT_FLAG); }

    public void setFakeBoldText(boolean on) { put(FAKE_BOLD_TEXT_FLAG, on); }

    public final boolean isFilterBitmap() { return has(FILTER_BITMAP_FLAG); }

    public void setFilterBitmap(boolean on) { put(FILTER_BITMAP_FLAG, on); }

    public Style getStyle() { return style; }

    public void setStyle(Style style) { this.style = style; }

    public int getColor() { return color; }

    public long getColorLong() { return Color.pack(color); }

    public void setColor(int color) { this.color = color; }

    public void setColor(long color) { this.color = Color.toArgb(color); }

    public int getAlpha() { return color >>> 24; }

    public void setAlpha(int alpha) { color = (color & 0xFFFFFF) | alpha << 24; }

    public void setARGB(int a, int r, int g, int b) { color = a << 24 | r << 16 | g << 8 | b; }

    public float getStrokeWidth() { return strokeWidth; }

    public void setStrokeWidth(float width) { strokeWidth = width; }

    public float getStrokeMiter() { return strokeMiter; }

    public void setStrokeMiter(float miter) { strokeMiter = miter; }

    public Cap getStrokeCap() { return cap; }

    public void setStrokeCap(Cap cap) { this.cap = cap; }

    public Join getStrokeJoin() { return join; }

    public void setStrokeJoin(Join join) { this.join = join; }

    public Shader getShader() { return shader; }

    public Shader setShader(Shader shader) { return this.shader = shader; }

    public ColorFilter getColorFilter() { return colorFilter; }

    public ColorFilter setColorFilter(ColorFilter filter) { return colorFilter = filter; }

    public Xfermode getXfermode() { return xfermode; }

    public Xfermode setXfermode(Xfermode mode) { return xfermode = mode; }

    public BlendMode getBlendMode() { return blendMode; }

    public void setBlendMode(BlendMode mode) { blendMode = mode; }

    public PathEffect getPathEffect() { return pathEffect; }

    public PathEffect setPathEffect(PathEffect effect) { return pathEffect = effect; }

    public MaskFilter getMaskFilter() { return maskFilter; }

    public MaskFilter setMaskFilter(MaskFilter filter) { return maskFilter = filter; }

    public Typeface getTypeface() { return typeface; }

    public Typeface setTypeface(Typeface typeface) { return this.typeface = typeface == null ? Typeface.DEFAULT : typeface; }

    public void setShadowLayer(float radius, float dx, float dy, int color) {}

    public void clearShadowLayer() {}

    public Align getTextAlign() { return align; }

    public void setTextAlign(Align align) { this.align = align; }

    public Locale getTextLocale() { return locale; }

    public void setTextLocale(Locale locale) { this.locale = locale; }

    public boolean isElegantTextHeight() { return false; }

    public void setElegantTextHeight(boolean elegant) {}

    public float getTextSize() { return textSize; }

    public void setTextSize(float size) { if (size > 0) textSize = size; }

    public float getTextScaleX() { return scaleX; }

    public void setTextScaleX(float scale) { scaleX = scale; }

    public float getTextSkewX() { return skewX; }

    public void setTextSkewX(float skew) { skewX = skew; }

    public float getLetterSpacing() { return letterSpacing; }

    public void setLetterSpacing(float spacing) { letterSpacing = spacing; }

    public float getWordSpacing() { return wordSpacing; }

    public void setWordSpacing(float spacing) { wordSpacing = spacing; }

    // Bold by a flag is bold by the font here.
    Typeface drawn() { return isFakeBoldText() && !typeface.isBold() ? Typeface.create(typeface, typeface.style | Typeface.BOLD) : typeface; }

    public float ascent() { return -drawn().metrics(textSize)[0]; }

    public float descent() { return drawn().metrics(textSize)[1]; }

    public float getFontSpacing() { return getFontMetrics(null); }

    public FontMetrics getFontMetrics() {
        final FontMetrics metrics = new FontMetrics();
        getFontMetrics(metrics);
        return metrics;
    }

    public float getFontMetrics(FontMetrics metrics) {
        final float[] m = drawn().metrics(textSize);
        if (metrics != null) {
            metrics.top = metrics.ascent = -m[0];
            metrics.bottom = metrics.descent = m[1];
            metrics.leading = m[2];
        }
        return m[0] + m[1] + m[2];
    }

    public FontMetricsInt getFontMetricsInt() {
        final FontMetricsInt metrics = new FontMetricsInt();
        getFontMetricsInt(metrics);
        return metrics;
    }

    public int getFontMetricsInt(FontMetricsInt metrics) {
        final float[] m = drawn().metrics(textSize);
        if (metrics != null) {
            metrics.top = metrics.ascent = -(int) Math.ceil(m[0]);
            metrics.bottom = metrics.descent = (int) Math.ceil(m[1]);
            metrics.leading = Math.round(m[2]);
        }
        return Math.round(m[0] + m[1] + m[2]);
    }

    public float measureText(String text) { return drawn().width(text, textSize); }

    public float measureText(String text, int start, int end) { return measureText(text.substring(start, end)); }

    public float measureText(CharSequence text, int start, int end) { return measureText(text.subSequence(start, end).toString()); }

    public float measureText(char[] text, int index, int count) { return measureText(new String(text, index, count)); }

    public int getTextWidths(String text, float[] widths) {
        for (int i = 0; i < text.length(); i++) widths[i] = measureText(text.substring(i, i + 1));
        return text.length();
    }

    public int breakText(String text, boolean measureForwards, float maxWidth, float[] measuredWidth) {
        int count = text.length();
        float width = measureText(text);
        while (count > 0 && width > maxWidth) {
            count--;
            width = measureText(measureForwards ? text.substring(0, count) : text.substring(text.length() - count));
        }
        if (measuredWidth != null && measuredWidth.length > 0) measuredWidth[0] = width;
        return count;
    }

    public void getTextBounds(String text, int start, int end, Rect bounds) {
        final FontMetricsInt metrics = getFontMetricsInt();
        bounds.set(0, metrics.ascent, (int) Math.ceil(measureText(text, start, end)), metrics.descent);
    }

    public void getTextBounds(char[] text, int index, int count, Rect bounds) { getTextBounds(new String(text, index, count), 0, count, bounds); }

    public boolean hasGlyph(String string) { return true; }

    public boolean equalsForTextMeasurement(Paint other) {
        return textSize == other.textSize && typeface.family.equals(other.typeface.family) && typeface.style == other.typeface.style && isFakeBoldText() == other.isFakeBoldText();
    }
}
