package android.graphics;

import com.mediumdev.scancore.host.ios.Native;
import java.util.ArrayList;

// iPhone and iPad: draws onto a Bitmap's pixels. Made for what sources do
// with pages: pieces moved, turned or mirrored, a colour, a text beneath.
public class Canvas {
    private Bitmap bitmap;
    private int[] pixels;
    private int width, height;
    // {a, b, c, d, x, y}: x' = a x + c y + tx, y' = b x + d y + ty.
    private float[] move = {1, 0, 0, 1, 0, 0};
    private int[] clip;
    private final ArrayList<Object[]> kept = new ArrayList<>();

    public Canvas() {}

    public Canvas(Bitmap bitmap) { setBitmap(bitmap); }

    public void setBitmap(Bitmap bitmap) {
        this.bitmap = bitmap;
        pixels = bitmap.pixels;
        width = bitmap.getWidth();
        height = bitmap.getHeight();
        clip = new int[] {0, 0, width, height};
        move = new float[] {1, 0, 0, 1, 0, 0};
        kept.clear();
    }

    public int getWidth() { return width; }

    public int getHeight() { return height; }

    public void drawBitmap(Bitmap source, float left, float top, Paint paint) {
        draw(source, 0, 0, source.getWidth(), source.getHeight(), left, top, left + source.getWidth(), top + source.getHeight(), paint);
    }

    public void drawBitmap(Bitmap source, Rect from, Rect to, Paint paint) {
        if (from == null) draw(source, 0, 0, source.getWidth(), source.getHeight(), to.left, to.top, to.right, to.bottom, paint);
        else draw(source, from.left, from.top, from.right, from.bottom, to.left, to.top, to.right, to.bottom, paint);
    }

    public void drawBitmap(Bitmap source, Rect from, RectF to, Paint paint) {
        if (from == null) draw(source, 0, 0, source.getWidth(), source.getHeight(), to.left, to.top, to.right, to.bottom, paint);
        else draw(source, from.left, from.top, from.right, from.bottom, to.left, to.top, to.right, to.bottom, paint);
    }

    private void draw(Bitmap source, int l, int t, int r, int b, float left, float top, float right, float bottom, Paint paint) {
        if (r <= l || b <= t || right == left || bottom == top) return;
        final int alpha = paint == null ? 255 : paint.getAlpha();
        final boolean copies = paint == null || paint.getXfermode() == null;
        final float w = right - left, h = bottom - top;
        final int sw = source.getWidth(), sh = source.getHeight();
        // The usual case, a piece of the page put elsewhere: whole rows.
        if (move[0] == 1 && move[1] == 0 && move[2] == 0 && move[3] == 1 && w == r - l && h == b - t && copies) {
            final int dx = Math.round(left + move[4]), dy = Math.round(top + move[5]);
            final int x0 = Math.max(clip[0], Math.max(dx, dx - l)), x1 = Math.min(clip[2], Math.min(dx + r - l, dx + sw - l));
            for (int y = Math.max(clip[1], Math.max(dy, dy - t)), end = Math.min(clip[3], Math.min(dy + b - t, dy + sh - t)); y < end; y++) {
                int from = (y - dy + t) * sw + x0 - dx + l;
                for (int x = x0, at = y * width + x0; x < x1; x++, at++, from++) put(at, source.pixels[from], alpha);
            }
            return;
        }
        final float[] back = inverse(move);
        if (back == null) return;
        final float[] xs = {left, right, left, right}, ys = {top, top, bottom, bottom};
        float minX = Float.MAX_VALUE, minY = Float.MAX_VALUE, maxX = -Float.MAX_VALUE, maxY = -Float.MAX_VALUE;
        for (int i = 0; i < 4; i++) {
            final float x = move[0] * xs[i] + move[2] * ys[i] + move[4], y = move[1] * xs[i] + move[3] * ys[i] + move[5];
            minX = Math.min(minX, x);
            maxX = Math.max(maxX, x);
            minY = Math.min(minY, y);
            maxY = Math.max(maxY, y);
        }
        final float scaleX = (r - l) / w, scaleY = (b - t) / h;
        final boolean smooth = paint == null || paint.isFilterBitmap() || Math.abs(scaleX * back[0]) > 1.01f || Math.abs(scaleY * back[3]) > 1.01f;
        for (int y = Math.max(clip[1], Math.round(minY)), lastY = Math.min(clip[3], Math.round(maxY)); y < lastY; y++) {
            for (int x = Math.max(clip[0], Math.round(minX)), lastX = Math.min(clip[2], Math.round(maxX)); x < lastX; x++) {
                final float cx = x + 0.5f, cy = y + 0.5f;
                final float u = (back[0] * cx + back[2] * cy + back[4] - left) * scaleX + l, v = (back[1] * cx + back[3] * cy + back[5] - top) * scaleY + t;
                if (u < l || u >= r || v < t || v >= b || u < 0 || v < 0 || u >= sw || v >= sh) continue;
                put(y * width + x, smooth ? between(source.pixels, sw, u - 0.5f, v - 0.5f, l, t, Math.min(r, sw), Math.min(b, sh)) : source.pixels[(int) v * sw + (int) u], alpha);
            }
        }
    }

    // Between the four nearest pixels, those of the piece only.
    private static int between(int[] from, int stride, float u, float v, int l, int t, int r, int b) {
        final int x = (int) Math.floor(u), y = (int) Math.floor(v);
        final float fx = u - x, fy = v - y;
        float a = 0, red = 0, green = 0, blue = 0;
        for (int i = 0; i < 4; i++) {
            final int px = Math.max(Math.max(l, 0), Math.min(r - 1, x + (i & 1))), py = Math.max(Math.max(t, 0), Math.min(b - 1, y + (i >> 1)));
            final int pixel = from[py * stride + px];
            final float share = ((i & 1) == 0 ? 1 - fx : fx) * ((i >> 1) == 0 ? 1 - fy : fy) * (pixel >>> 24);
            a += share;
            red += share * (pixel >> 16 & 255);
            green += share * (pixel >> 8 & 255);
            blue += share * (pixel & 255);
        }
        return a < 0.5f ? 0 : Math.round(a) << 24 | Math.round(red / a) << 16 | Math.round(green / a) << 8 | Math.round(blue / a);
    }

    private void put(int at, int color, int alpha) {
        final int a = alpha == 255 ? color >>> 24 : (color >>> 24) * alpha / 255;
        if (a == 0) return;
        if (a == 255) {
            pixels[at] = color;
            return;
        }
        final int under = pixels[at], ua = (under >>> 24) * (255 - a) / 255, sum = a + ua;
        pixels[at] = sum << 24 | mixed(color >> 16, under >> 16, a, ua, sum) << 16 | mixed(color >> 8, under >> 8, a, ua, sum) << 8 | mixed(color, under, a, ua, sum);
    }

    private static int mixed(int over, int under, int a, int ua, int sum) { return ((over & 255) * a + (under & 255) * ua) / sum; }

    private static float[] inverse(float[] m) {
        final float det = m[0] * m[3] - m[1] * m[2];
        if (det == 0) return null;
        final float a = m[3] / det, b = -m[1] / det, c = -m[2] / det, d = m[0] / det;
        return new float[] {a, b, c, d, -(a * m[4] + c * m[5]), -(b * m[4] + d * m[5])};
    }

    private void then(float a, float b, float c, float d, float x, float y) {
        final float[] m = move;
        move = new float[] {m[0] * a + m[2] * b, m[1] * a + m[3] * b, m[0] * c + m[2] * d, m[1] * c + m[3] * d, m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]};
    }

    public void translate(float dx, float dy) { then(1, 0, 0, 1, dx, dy); }

    public void scale(float sx, float sy) { then(sx, 0, 0, sy, 0, 0); }

    public final void scale(float sx, float sy, float px, float py) {
        translate(px, py);
        scale(sx, sy);
        translate(-px, -py);
    }

    public void rotate(float degrees) {
        // (Quarter turns stay exact.)
        final double turn = Math.toRadians(degrees);
        final float sin = degrees % 180 == 0 ? 0 : (float) Math.sin(turn), cos = Math.abs(degrees % 180) == 90 ? 0 : (float) Math.cos(turn);
        then(cos, sin, -sin, cos, 0, 0);
    }

    public final void rotate(float degrees, float px, float py) {
        translate(px, py);
        rotate(degrees);
        translate(-px, -py);
    }

    public int save() {
        kept.add(new Object[] {move.clone(), clip.clone()});
        return kept.size();
    }

    public int getSaveCount() { return kept.size() + 1; }

    public void restore() {
        if (kept.isEmpty()) throw new IllegalStateException("Underflow in restore - more restores than saves");
        final Object[] last = kept.remove(kept.size() - 1);
        move = (float[]) last[0];
        clip = (int[]) last[1];
    }

    public void restoreToCount(int count) {
        if (count < 1) throw new IllegalArgumentException("Underflow in restoreToCount - more restores than saves");
        while (kept.size() >= count) restore();
    }

    public boolean clipRect(int left, int top, int right, int bottom) { return clipRect((float) left, top, right, bottom); }

    public boolean clipRect(Rect rect) { return clipRect((float) rect.left, rect.top, rect.right, rect.bottom); }

    public boolean clipRect(float left, float top, float right, float bottom) {
        final float x0 = move[0] * left + move[2] * top + move[4], y0 = move[1] * left + move[3] * top + move[5];
        final float x1 = move[0] * right + move[2] * bottom + move[4], y1 = move[1] * right + move[3] * bottom + move[5];
        clip = new int[] {Math.max(clip[0], Math.round(Math.min(x0, x1))), Math.max(clip[1], Math.round(Math.min(y0, y1))),
                Math.min(clip[2], Math.round(Math.max(x0, x1))), Math.min(clip[3], Math.round(Math.max(y0, y1)))};
        return clip[0] < clip[2] && clip[1] < clip[3];
    }

    public boolean getClipBounds(Rect bounds) {
        final float[] back = inverse(move);
        if (back == null) return false;
        final float x0 = back[0] * clip[0] + back[2] * clip[1] + back[4], y0 = back[1] * clip[0] + back[3] * clip[1] + back[5];
        final float x1 = back[0] * clip[2] + back[2] * clip[3] + back[4], y1 = back[1] * clip[2] + back[3] * clip[3] + back[5];
        bounds.set((int) Math.floor(Math.min(x0, x1)), (int) Math.floor(Math.min(y0, y1)), (int) Math.ceil(Math.max(x0, x1)), (int) Math.ceil(Math.max(y0, y1)));
        return clip[0] < clip[2] && clip[1] < clip[3];
    }

    public final Rect getClipBounds() {
        final Rect bounds = new Rect();
        getClipBounds(bounds);
        return bounds;
    }

    public void drawColor(int color) {
        for (int y = clip[1]; y < clip[3]; y++) for (int x = clip[0]; x < clip[2]; x++) put(y * width + x, color, 255);
    }

    public void drawColor(long color) { drawColor(Color.toArgb(color)); }

    public void drawARGB(int a, int r, int g, int b) { drawColor(a << 24 | r << 16 | g << 8 | b); }

    public void drawRect(Rect rect, Paint paint) { drawRect(rect.left, rect.top, rect.right, rect.bottom, paint); }

    public void drawRect(RectF rect, Paint paint) { drawRect(rect.left, rect.top, rect.right, rect.bottom, paint); }

    public void drawRect(float left, float top, float right, float bottom, Paint paint) {
        if (paint.getStyle() == Paint.Style.FILL) {
            fill(left, top, right, bottom, paint.getColor());
            return;
        }
        final float half = Math.max(1, paint.getStrokeWidth()) / 2;
        fill(left - half, top - half, right + half, top + half, paint.getColor());
        fill(left - half, bottom - half, right + half, bottom + half, paint.getColor());
        fill(left - half, top + half, left + half, bottom - half, paint.getColor());
        fill(right - half, top + half, right + half, bottom - half, paint.getColor());
    }

    private void fill(float left, float top, float right, float bottom, int color) {
        final int[] before = clip;
        clipRect(left, top, right, bottom);
        drawColor(color);
        clip = before;
    }

    public void drawPoint(float x, float y, Paint paint) {
        final float half = Math.max(1, paint.getStrokeWidth()) / 2;
        fill(x - half, y - half, x + half, y + half, paint.getColor());
    }

    public void drawText(String text, float x, float y, Paint paint) {
        if (text.isEmpty()) return;
        final Typeface face = paint.drawn();
        final float wide = paint.getTextAlign() == Paint.Align.LEFT ? 0 : paint.measureText(text);
        final float start = paint.getTextAlign() == Paint.Align.CENTER ? x - wide / 2 : x - wide;
        if (paint.getStyle() != Paint.Style.STROKE)
            Native.drawText(pixels, width, height, text, start, y, face.family, face.style, paint.getTextSize(), paint.getColor(), 0, move);
        if (paint.getStyle() != Paint.Style.FILL)
            Native.drawText(pixels, width, height, text, start, y, face.family, face.style, paint.getTextSize(), paint.getColor(), Math.max(1, paint.getStrokeWidth()), move);
    }

    public void drawText(char[] text, int index, int count, float x, float y, Paint paint) { drawText(new String(text, index, count), x, y, paint); }

    public void drawText(String text, int start, int end, float x, float y, Paint paint) { drawText(text.substring(start, end), x, y, paint); }

    public void drawText(CharSequence text, int start, int end, float x, float y, Paint paint) { drawText(text.subSequence(start, end).toString(), x, y, paint); }
}
