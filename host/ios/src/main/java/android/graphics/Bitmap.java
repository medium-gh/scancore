package android.graphics;

import com.mediumdev.scancore.host.ios.Native;
import java.io.IOException;
import java.io.OutputStream;
import java.util.Arrays;

// iPhone and iPad: a picture as its pixels, for the sources that put
// scrambled pages together again. Java's own pictures (java.desktop, which
// host/compat uses on computers) do not exist there.
public final class Bitmap {
    final int[] pixels;
    private final int width, height;
    private final Config config;
    private final boolean mutable;
    private boolean recycled;

    public enum CompressFormat { JPEG, PNG, WEBP, WEBP_LOSSY, WEBP_LOSSLESS }

    public enum Config { ALPHA_8, RGB_565, ARGB_4444, ARGB_8888, RGBA_F16, HARDWARE, RGBA_1010102 }

    Bitmap(int[] pixels, int width, int height, Config config, boolean mutable) {
        this.pixels = pixels;
        this.width = width;
        this.height = height;
        this.config = config == null ? Config.ARGB_8888 : config;
        this.mutable = mutable;
    }

    public static Bitmap createBitmap(int width, int height, Config config) {
        if (width <= 0 || height <= 0) throw new IllegalArgumentException("width and height must be > 0");
        final int[] pixels = new int[Math.multiplyExact(width, height)];
        // Without an alpha channel an empty picture is black.
        if (config == Config.RGB_565) Arrays.fill(pixels, 0xFF000000);
        return new Bitmap(pixels, width, height, config, true);
    }

    public static Bitmap createBitmap(int[] colors, int width, int height, Config config) {
        final Bitmap made = createBitmap(width, height, config);
        System.arraycopy(colors, 0, made.pixels, 0, width * height);
        return made;
    }

    public static Bitmap createBitmap(Bitmap source) { return createBitmap(source, 0, 0, source.width, source.height); }

    public static Bitmap createBitmap(Bitmap source, int x, int y, int width, int height) {
        source.check(x, y, width, height);
        final Bitmap made = createBitmap(width, height, source.config);
        for (int row = 0; row < height; row++) System.arraycopy(source.pixels, (y + row) * source.width + x, made.pixels, row * width, width);
        return made;
    }

    public static Bitmap createScaledBitmap(Bitmap source, int width, int height, boolean filter) {
        final Bitmap made = createBitmap(width, height, source.config);
        new Canvas(made).drawBitmap(source, null, new Rect(0, 0, width, height), null);
        return made;
    }

    private void check(int x, int y, int w, int h) {
        if (x < 0 || y < 0) throw new IllegalArgumentException("x and y must be >= 0");
        if (w < 0 || h < 0) throw new IllegalArgumentException("width and height must be >= 0");
        if (x + w > width) throw new IllegalArgumentException("x + width must be <= bitmap.width()");
        if (y + h > height) throw new IllegalArgumentException("y + height must be <= bitmap.height()");
    }

    public int getWidth() { return width; }

    public int getHeight() { return height; }

    public Config getConfig() { return config; }

    public boolean isMutable() { return mutable; }

    public boolean isRecycled() { return recycled; }

    public void recycle() { recycled = true; }

    public int getRowBytes() { return width * 4; }

    public int getByteCount() { return width * height * 4; }

    public int getAllocationByteCount() { return getByteCount(); }

    public boolean hasAlpha() { return config != Config.RGB_565; }

    public void setHasAlpha(boolean alpha) {}

    public int getDensity() { return 0; }

    public void setDensity(int density) {}

    public Bitmap copy(Config config, boolean isMutable) { return new Bitmap(pixels.clone(), width, height, config, isMutable); }

    // Android writes WebP; the system here reads it only. A page is a page in
    // either of the others, and SCANCORE looks at what a file is, not at its
    // name.
    public boolean compress(CompressFormat format, int quality, OutputStream stream) {
        if (stream == null) throw new NullPointerException();
        if (quality < 0 || quality > 100) throw new IllegalArgumentException("quality must be 0..100");
        final boolean jpeg = format == CompressFormat.JPEG || ((format == CompressFormat.WEBP || format == CompressFormat.WEBP_LOSSY) && opaque());
        final byte[] file = Native.writePicture(pixels, width, height, jpeg, quality);
        if (file == null) return false;
        try {
            stream.write(file);
        } catch (IOException e) {
            throw new RuntimeException(e);
        }
        return true;
    }

    private boolean opaque() {
        for (int pixel : pixels) if (pixel >>> 24 != 255) return false;
        return true;
    }

    public int getPixel(int x, int y) {
        check(x, y, 1, 1);
        return pixels[y * width + x];
    }

    public void setPixel(int x, int y, int color) {
        check(x, y, 1, 1);
        pixels[y * width + x] = kept(color);
    }

    private int kept(int color) { return config == Config.RGB_565 ? color | 0xFF000000 : color; }

    public void getPixels(int[] into, int offset, int stride, int x, int y, int width, int height) {
        check(x, y, width, height);
        for (int row = 0; row < height; row++) System.arraycopy(pixels, (y + row) * this.width + x, into, offset + row * stride, width);
    }

    public void setPixels(int[] from, int offset, int stride, int x, int y, int width, int height) {
        check(x, y, width, height);
        for (int row = 0; row < height; row++) {
            for (int column = 0; column < width; column++) pixels[(y + row) * this.width + x + column] = kept(from[offset + row * stride + column]);
        }
    }

    public void eraseColor(int color) { Arrays.fill(pixels, kept(color)); }
}
