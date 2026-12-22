package com.mediumdev.scancore;

import android.app.Activity;
import android.os.Build;
import android.view.KeyEvent;
import android.window.BackEvent;
import android.window.OnBackAnimationCallback;
import android.window.OnBackInvokedDispatcher;

import androidx.annotation.RequiresApi;

// Android 14 says how far a back swipe has come, so the page can follow the
// finger (src/qml/components/PageStack.qml). Asking for that (the manifest)
// stops the Back key coming to the app by itself: it is sent on from here,
// and everything that closes on Back works as before. Older systems send the
// key themselves.
@RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
final class BackSwipe implements OnBackAnimationCallback {
    static native void nativeMoved(int state, float progress, boolean fromRight);

    private static final int STARTED = 0, MOVED = 1, CANCELLED = 2, LET_GO = 3;
    // The app's side registers its half when it starts; a swipe before that
    // is only a key.
    static volatile boolean ready;

    private final Activity activity;
    private boolean fromRight;
    private boolean swiping;

    private BackSwipe(Activity activity) { this.activity = activity; }

    private static BackSwipe current;

    // Each time the activity is resumed: Qt adds one of its own then, which
    // says nothing of the swipe on its way, and the last added is asked.
    // The keyboard's comes later still and closes it first, as it should.
    static void watch(Activity activity) {
        OnBackInvokedDispatcher backs = activity.getOnBackInvokedDispatcher();
        if (current != null && current.activity == activity) backs.unregisterOnBackInvokedCallback(current);
        else current = new BackSwipe(activity);
        backs.registerOnBackInvokedCallback(OnBackInvokedDispatcher.PRIORITY_DEFAULT, current);
    }

    static void forget(Activity activity) {
        if (current != null && current.activity == activity) current = null;
    }

    public static void setReady() { ready = true; }

    @Override
    public void onBackStarted(BackEvent event) {
        swiping = ready;
        fromRight = event.getSwipeEdge() == BackEvent.EDGE_RIGHT;
        if (swiping) nativeMoved(STARTED, 0, fromRight);
    }

    @Override
    public void onBackProgressed(BackEvent event) {
        if (swiping) nativeMoved(MOVED, event.getProgress(), fromRight);
    }

    @Override
    public void onBackCancelled() {
        if (swiping) nativeMoved(CANCELLED, 0, fromRight);
        swiping = false;
    }

    @Override
    public void onBackInvoked() {
        if (swiping) nativeMoved(LET_GO, 1, fromRight);
        swiping = false;
        final long now = android.os.SystemClock.uptimeMillis();
        activity.dispatchKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK, 0));
        activity.dispatchKeyEvent(new KeyEvent(now, now, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK, 0));
    }
}
