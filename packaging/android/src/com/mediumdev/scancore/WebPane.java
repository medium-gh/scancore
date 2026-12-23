package com.mediumdev.scancore;

import android.app.Activity;
import android.graphics.PixelFormat;
import android.os.Build;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.webkit.WebView;
import android.widget.FrameLayout;
import java.util.ArrayList;
import java.util.List;

// A web view in a window of its own over the activity's, which is not drawn
// (Launch). Qt puts the web view into the activity as ever; it is taken from
// there at once, and an empty view stays in its place to say where the page
// has it and whether it shows.
final class WebPane {
    private static final List<WebPane> panes = new ArrayList<>();

    private final Activity activity;
    private final WebView web;
    private final View place;
    private final FrameLayout frame;
    private final WindowManager.LayoutParams at;
    private View cover;
    private boolean closed;

    // Called on the UI thread, as everything here.
    static void watch(final Activity activity) {
        final View decor = activity.getWindow().getDecorView();
        decor.getViewTreeObserver().addOnGlobalLayoutListener(() -> {
            if (decor.getWindowToken() == null) return;
            adopt(activity, decor);
            for (WebPane pane : new ArrayList<>(panes))
                if (pane.activity == activity) pane.follow();
        });
    }

    // The web views on screen (WebPlayer prepares the player's).
    static List<WebView> views(Activity activity) {
        List<WebView> out = new ArrayList<>();
        for (WebPane pane : panes)
            if (pane.activity == activity) out.add(pane.web);
        return out;
    }

    // A page's full screen (a video): over everything, in the web view's own
    // window. False when that web view is not in one.
    static boolean cover(WebView web, View view) {
        for (WebPane pane : panes) {
            if (pane.web != web || pane.closed) continue;
            pane.cover = view;
            pane.frame.addView(view, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            pane.follow();
            return true;
        }
        return false;
    }

    static boolean uncover(View view) {
        for (WebPane pane : panes) {
            if (pane.cover != view) continue;
            pane.cover = null;
            pane.frame.removeView(view);
            pane.follow();
            return true;
        }
        return false;
    }

    private static void adopt(Activity activity, View view) {
        if (view instanceof WebView) {
            if (view.getParent() instanceof ViewGroup) panes.add(new WebPane(activity, (WebView) view));
            return;
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) adopt(activity, group.getChildAt(i));
        }
    }

    private WebPane(final Activity activity, WebView web) {
        this.activity = activity;
        this.web = web;
        ViewGroup parent = (ViewGroup) web.getParent();
        int index = parent.indexOfChild(web);
        ViewGroup.LayoutParams params = web.getLayoutParams();
        parent.removeView(web);
        place = new View(activity);
        parent.addView(place, index, params);

        frame = new FrameLayout(activity) {
            // Back is the app's, wherever the focus is.
            @Override
            public boolean dispatchKeyEvent(KeyEvent event) {
                if (event.getKeyCode() == KeyEvent.KEYCODE_BACK && cover == null) return activity.dispatchKeyEvent(event);
                return super.dispatchKeyEvent(event);
            }
        };
        frame.addView(web, new FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        at = new WindowManager.LayoutParams(1, 1, WindowManager.LayoutParams.TYPE_APPLICATION_PANEL,
            WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL | WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED
                | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
            PixelFormat.TRANSLUCENT);
        // A TV's remote works the page's own controls, never the web view.
        if (Screen.isTv(activity)) at.flags |= WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE;
        at.token = activity.getWindow().getDecorView().getWindowToken();
        at.gravity = Gravity.TOP | Gravity.LEFT;
        at.softInputMode = WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING;
        if (Build.VERSION.SDK_INT >= 30) at.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS;
        else if (Build.VERSION.SDK_INT >= 28) at.layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        measure();
        activity.getWindowManager().addView(frame, at);

        // Qt took the web view's place out of the window: the page is gone.
        place.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            @Override public void onViewAttachedToWindow(View view) {}
            @Override public void onViewDetachedFromWindow(View view) { close(); }
        });
    }

    // Where the page has it, or the whole screen for a video. True on a change.
    private boolean measure() {
        int x = 0, y = 0;
        int width = WindowManager.LayoutParams.MATCH_PARENT, height = WindowManager.LayoutParams.MATCH_PARENT;
        if (cover == null) {
            int[] spot = new int[2];
            place.getLocationInWindow(spot);
            x = spot[0];
            y = spot[1];
            width = Math.max(1, place.getWidth());
            height = Math.max(1, place.getHeight());
        }
        if (at.x == x && at.y == y && at.width == width && at.height == height) return false;
        at.x = x;
        at.y = y;
        at.width = width;
        at.height = height;
        return true;
    }

    private void follow() {
        if (closed) return;
        int shown = cover != null || (place.isShown() && place.getWidth() > 1) ? View.VISIBLE : View.GONE;
        if (frame.getVisibility() != shown) frame.setVisibility(shown);
        if (measure()) activity.getWindowManager().updateViewLayout(frame, at);
    }

    private void close() {
        if (closed) return;
        closed = true;
        panes.remove(this);
        frame.removeAllViews();
        try {
            activity.getWindowManager().removeViewImmediate(frame);
        } catch (RuntimeException ignored) {
            // The activity took its windows with it.
        }
    }
}
