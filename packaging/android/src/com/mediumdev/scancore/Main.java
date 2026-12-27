package com.mediumdev.scancore;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.PowerManager;
import android.view.MotionEvent;
import android.view.VelocityTracker;

import org.qtproject.qt.android.bindings.QtActivity;

// SCANCORE's screen. The icons on the home screen are aliases of it in the
// manifest, one of them on at a time (AppIcon.java); the first carries the
// name this screen had before, so shortcuts made then still open it.
public final class Main extends QtActivity {
    // Opens the app whichever icon is on: a notice or a widget can be older
    // than the last change of it.
    static Intent open(Context context) {
        return new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setClass(context, Main.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
    }

    @Override
    public void onCreate(Bundle savedInstanceState) {
        // Qt does not load its libraries for a screen started by an alias'
        // name, and the app would end there: it is given this one.
        Intent intent = getIntent();
        if (intent != null && intent.getComponent() != null)
            setIntent(new Intent(intent).setComponent(new ComponentName(this, Main.class)));
        super.onCreate(savedInstanceState);
    }

    // How fast the finger was as it left the screen, as Android's own lists
    // reckon it (src/app/Touch.cpp).
    private VelocityTracker tracker;
    private static volatile float acrossSpeed, downSpeed;

    @Override
    public boolean dispatchTouchEvent(MotionEvent event) {
        final int what = event.getActionMasked();
        if (what == MotionEvent.ACTION_DOWN) {
            if (tracker == null) tracker = VelocityTracker.obtain();
            else tracker.clear();
        }
        if (tracker != null) {
            tracker.addMovement(event);
            if (what == MotionEvent.ACTION_UP) {
                tracker.computeCurrentVelocity(1000);
                acrossSpeed = tracker.getXVelocity();
                downSpeed = tracker.getYVelocity();
            }
        }
        return super.dispatchTouchEvent(event);
    }

    // {across, down}, in pixels a second. (Any thread.)
    public static float[] fingerSpeed() {
        return new float[] {acrossSpeed, downSpeed};
    }

    // Another screen was opened from here (a picker, the browser to sign in):
    // the reader is coming back.
    private boolean out;

    @Override
    public void startActivityForResult(Intent intent, int code, Bundle options) {
        out = true;
        super.startActivityForResult(intent, code, options);
    }

    @Override
    protected void onResume() {
        out = false;
        super.onResume();
    }

    // The home key, not a screensaver.
    @Override
    protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        if (Screen.isTv(this)) Sound.left();
    }

    @Override
    protected void onStart() {
        super.onStart();
        WebPlayer.screen(this, true);
    }

    @Override
    protected void onStop() {
        super.onStop();
        WebPlayer.screen(this, false);
        PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
        if (!out && !isChangingConfigurations() && power != null && power.isInteractive()) AppIcon.left(getApplicationContext());
    }

    // Swiped away while music plays or a book is read aloud, only the screen
    // goes: the app carries on. Qt would wait here for its loop to end, which
    // it does not (background_running in the manifest), and the app did not
    // open again until Android ended it. Told that the screen comes back, Qt
    // leaves the loop alone, and the next screen starts the app afresh.
    @Override
    protected void onDestroy() {
        onRetainNonConfigurationInstance();
        super.onDestroy();
    }
}
