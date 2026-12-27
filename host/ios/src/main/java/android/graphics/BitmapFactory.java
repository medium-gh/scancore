package android.graphics;

import com.mediumdev.scancore.host.ios.Native;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.util.Arrays;

// iPhone and iPad: pictures read by the system (Bitmap says why).
public class BitmapFactory {
    public static class Options {
        public Bitmap inBitmap;
        public boolean inMutable;
        public boolean inJustDecodeBounds;
        public int inSampleSize;
        public Bitmap.Config inPreferredConfig = Bitmap.Config.ARGB_8888;
        public ColorSpace inPreferredColorSpace;
        public boolean inPremultiplied = true;
        public boolean inDither;
        public int inDensity;
        public int inTargetDensity;
        public int inScreenDensity;
        public boolean inScaled = true;
        public boolean inPurgeable;
        public boolean inInputShareable;
        public boolean inPreferQualityOverSpeed;
        public int outWidth;
        public int outHeight;
        public String outMimeType;
        public Bitmap.Config outConfig;
        public ColorSpace outColorSpace;
        public byte[] inTempStorage;
        public boolean mCancel;

        public void requestCancelDecode() { mCancel = true; }
    }

    private static final String[] KINDS = {null, "image/jpeg", "image/png", "image/webp", "image/gif", "image/avif"};

    public static Bitmap decodeStream(InputStream stream) { return decodeStream(stream, null, null); }

    public static Bitmap decodeStream(InputStream stream, Rect outPadding, Options options) {
        if (stream == null) return null;
        try {
            return decode(stream.readAllBytes(), options);
        } catch (IOException e) {
            throw new RuntimeException(e);
        }
    }

    public static Bitmap decodeByteArray(byte[] data, int offset, int length) { return decodeByteArray(data, offset, length, null); }

    public static Bitmap decodeByteArray(byte[] data, int offset, int length, Options options) {
        return decode(offset == 0 && length == data.length ? data : Arrays.copyOfRange(data, offset, offset + length), options);
    }

    public static Bitmap decodeFile(String path) { return decodeFile(path, null); }

    public static Bitmap decodeFile(String path, Options options) {
        try {
            return decode(Files.readAllBytes(new File(path).toPath()), options);
        } catch (IOException e) {
            return null;
        }
    }

    private static Bitmap decode(byte[] file, Options options) {
        final int[] size = Native.pictureSize(file);
        if (options != null) {
            options.outWidth = size == null ? -1 : size[0];
            options.outHeight = size == null ? -1 : size[1];
            options.outMimeType = size == null ? null : KINDS[size[2]];
            options.outConfig = Bitmap.Config.ARGB_8888;
        }
        if (size == null || (options != null && options.inJustDecodeBounds)) return null;
        // Android halves until the wanted size is reached.
        final int smaller = options == null ? 1 : Math.max(1, Integer.highestOneBit(Math.max(1, options.inSampleSize)));
        final int width = Math.max(1, size[0] / smaller), height = Math.max(1, size[1] / smaller);
        final int[] pixels = new int[Math.multiplyExact(width, height)];
        if (!Native.readPicture(file, pixels, width, height)) return null;
        return new Bitmap(pixels, width, height, Bitmap.Config.ARGB_8888, options != null && options.inMutable);
    }
}
