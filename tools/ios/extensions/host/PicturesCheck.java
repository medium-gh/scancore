import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.Typeface;
import android.text.Layout;
import android.text.StaticLayout;
import android.text.TextPaint;
import java.io.ByteArrayOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;

// What sources do with pictures, through the classes the iPhone gets and the
// system's functions behind them (host/pictures.sh runs it on a Mac,
// Carrier/Check.swift in the simulator).
public class PicturesCheck {
    private static int failed;

    private static void check(String what, boolean good, Object seen) {
        if (!good) failed++;
        System.err.println((good ? "ok   " : "WRONG ") + what + ": " + seen);
    }

    private static byte[] written(Bitmap picture, Bitmap.CompressFormat format, int quality) {
        final ByteArrayOutputStream out = new ByteArrayOutputStream();
        return picture.compress(format, quality, out) ? out.toByteArray() : new byte[0];
    }

    private static int marks(Bitmap picture, int left, int top, int right, int bottom) {
        int count = 0;
        for (int y = top; y < bottom; y++) for (int x = left; x < right; x++) if ((picture.getPixel(x, y) & 0xFF) < 128) count++;
        return count;
    }

    // Returns how many checks went wrong. `out` (may be null) gets the picture.
    public static int run(Path out) throws Exception {
        failed = 0;
        // A page of four coloured pieces, each with a mark of its own.
        final int[] colors = {0xFFD02010, 0xFF20A040, 0xFF1040C0, 0xFFE0C020};
        final Bitmap page = Bitmap.createBitmap(400, 600, Bitmap.Config.ARGB_8888);
        for (int y = 0; y < 600; y++) for (int x = 0; x < 400; x++) page.setPixel(x, y, colors[(y / 300) * 2 + x / 200] ^ (x % 7 == 0 ? 0x101010 : 0));

        final byte[] png = written(page, Bitmap.CompressFormat.PNG, 100);
        final BitmapFactory.Options size = new BitmapFactory.Options();
        size.inJustDecodeBounds = true;
        BitmapFactory.decodeByteArray(png, 0, png.length, size);
        check("size of a PNG", size.outWidth == 400 && size.outHeight == 600 && "image/png".equals(size.outMimeType), size.outWidth + "x" + size.outHeight + " " + size.outMimeType);
        final Bitmap read = BitmapFactory.decodeByteArray(png, 0, png.length);
        int different = 0;
        for (int y = 0; read != null && y < 600; y++) for (int x = 0; x < 400; x++) if (read.getPixel(x, y) != page.getPixel(x, y)) different++;
        check("a PNG comes back the same", read != null && different == 0, different + " pixels differ");

        final byte[] jpeg = written(page, Bitmap.CompressFormat.JPEG, 90);
        final Bitmap back = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.length);
        final int seen = back == null ? 0 : back.getPixel(100, 100);
        check("a JPEG comes back alike", back != null && Math.abs(Color.red(seen) - 0xD0) < 12 && Math.abs(Color.blue(seen) - 0x10) < 24, Integer.toHexString(seen) + ", " + jpeg.length + " bytes");
        check("no picture", BitmapFactory.decodeByteArray(new byte[] {1, 2, 3}, 0, 3) == null, "null");

        // Half see-through stays what it was.
        final Bitmap glass = Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888);
        glass.eraseColor(0x80FF8000);
        final byte[] glassFile = written(glass, Bitmap.CompressFormat.PNG, 100);
        final int pane = BitmapFactory.decodeByteArray(glassFile, 0, glassFile.length).getPixel(1, 1);
        check("half see-through", Color.alpha(pane) == 0x80 && Color.red(pane) > 0xFC && Math.abs(Color.green(pane) - 0x80) < 3 && Color.blue(pane) < 3, Integer.toHexString(pane));

        // Pieces changed round, as sources put scrambled pages right.
        final Bitmap whole = Bitmap.createBitmap(400, 600, Bitmap.Config.ARGB_8888);
        final Canvas canvas = new Canvas(whole);
        canvas.drawBitmap(page, new Rect(0, 0, 200, 300), new Rect(200, 300, 400, 600), null);
        canvas.drawBitmap(page, new Rect(200, 300, 400, 600), new Rect(0, 0, 200, 300), null);
        check("pieces change places", whole.getPixel(101, 101) == page.getPixel(301, 401) && whole.getPixel(301, 401) == page.getPixel(101, 101), Integer.toHexString(whole.getPixel(101, 101)));

        // Text beneath a page, broken into lines.
        final Bitmap note = Bitmap.createBitmap(500, 400, Bitmap.Config.ARGB_8888);
        final Canvas on = new Canvas(note);
        on.drawColor(Color.WHITE);
        final TextPaint pen = new TextPaint();
        pen.setColor(Color.BLACK);
        pen.setTextSize(36);
        pen.setAntiAlias(true);
        final float wide = pen.measureText("Extensions");
        check("width of a word", wide > 120 && wide < 260, wide);
        final String text = "The author says: a longer note that does not fit into one line.\nSecond part 日本語 😀";
        final StaticLayout layout = new StaticLayout(text, pen, 460, Layout.Alignment.ALIGN_NORMAL, 1, 0, false);
        check("lines of a note", layout.getLineCount() >= 3 && layout.getLineCount() <= 6 && layout.getHeight() > 100, layout.getLineCount() + " lines, " + layout.getHeight() + " high");
        on.save();
        on.translate(20, 20);
        layout.draw(on);
        on.restore();
        check("the note is drawn", marks(note, 20, 20, 480, 20 + layout.getHeight()) > 1500, marks(note, 0, 0, 500, 400) + " dark pixels");
        check("nothing beside it", marks(note, 0, 0, 500, 18) == 0, marks(note, 0, 0, 500, 18));
        pen.setTypeface(Typeface.DEFAULT_BOLD);
        check("bold is wider", pen.measureText("Extensions") > wide, pen.measureText("Extensions"));
        pen.setStyle(Paint.Style.STROKE);
        pen.setStrokeWidth(2);
        on.drawText("Outline", 20, 380, pen);
        check("an outline", marks(note, 20, 340, 300, 390) > 100, marks(note, 20, 340, 300, 390));

        if (out != null) {
            Files.write(out.resolveSibling("note.png"), written(note, Bitmap.CompressFormat.PNG, 100));
            Files.write(out, written(whole, Bitmap.CompressFormat.PNG, 100));
        }
        System.err.println(failed == 0 ? "pictures: all right" : "pictures: " + failed + " went wrong");
        return failed;
    }

    public static void main(String[] args) throws Exception {
        if (System.getProperty("scancore.pictures") != null) Class.forName("com.mediumdev.scancore.host.ios.Native").getMethod("load", String.class).invoke(null, System.getProperty("scancore.pictures"));
        // (The helper starts it like the host: "--root <folder> …".)
        System.exit(run(args.length > 1 ? Path.of(args[1], "page.png") : null) == 0 ? 0 : 1);
    }
}
