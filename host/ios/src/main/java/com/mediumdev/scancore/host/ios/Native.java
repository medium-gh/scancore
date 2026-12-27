package com.mediumdev.scancore.host.ios;

// What the helper on iPhone and iPad does for Java with the system's own
// libraries (tools/ios/extensions/Helper/Pictures.c). Pixels are Android's:
// ARGB, not premultiplied, row by row.
public final class Native {
    private Native() {}

    // For the check on a Mac; the helper gives this class its functions itself.
    public static void load(String library) { System.load(library); }

    public static final int BOLD = 1, ITALIC = 2;

    // {width, height, kind}: 0 another, 1 JPEG, 2 PNG, 3 WebP, 4 GIF, 5 AVIF or
    // HEIC. Null when it is no picture the system can read.
    public static native int[] pictureSize(byte[] file);

    public static native boolean readPicture(byte[] file, int[] pixels, int width, int height);

    public static native byte[] writePicture(int[] pixels, int width, int height, boolean jpeg, int quality);

    // `family`: "sans-serif", "serif" or "monospace".
    public static native float textWidth(String text, String family, int style, float size);

    // How many characters of `text` from `start` on fit into `width` when a
    // line breaks where a word ends; one at least.
    public static native int lineEnd(String text, int start, String family, int style, float size, float width);

    // {ascent, descent, leading}, all positive.
    public static native float[] textMetrics(String family, int style, float size);

    // `move`: the canvas's transform {a, b, c, d, x, y}. `stroke` above 0 draws
    // the outline that wide in place of the letters.
    public static native void drawText(int[] pixels, int width, int height, String text, float x, float y, String family, int style, float size, int color, float stroke, float[] move);
}
