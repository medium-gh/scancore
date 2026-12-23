package com.mediumdev.scancore;

import android.app.Activity;
import android.app.AppOpsManager;
import android.app.PendingIntent;
import android.app.PictureInPictureParams;
import android.app.RemoteAction;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Rect;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.Process;
import android.util.Rational;
import android.view.View;
import java.util.ArrayList;
import java.util.List;

// An episode in a small window over other apps (src/app/Platform.cpp,
// WatchPage.qml). While one plays, leaving SCANCORE shrinks it there by
// itself on Android 12 and later; a button does it on all. The page shows
// only its video then. Android gives an app one window for this, so all of
// SCANCORE is in it.
public final class Pip extends BroadcastReceiver {
    private static final String WHAT = "what";
    private static boolean shown, watched;

    // Answered by the app (Platform.cpp).
    static native void nativeShown(boolean on);
    static native void nativePressed(int seconds);

    // The device can, and the person has not turned it off for SCANCORE.
    public static boolean allowed(Context context) {
        if (!context.getPackageManager().hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return false;
        AppOpsManager ops = context.getSystemService(AppOpsManager.class);
        if (ops == null) return true;
        int mode = Build.VERSION.SDK_INT >= 29
            ? ops.unsafeCheckOpNoThrow(AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), context.getPackageName())
            : ops.checkOpNoThrow(AppOpsManager.OPSTR_PICTURE_IN_PICTURE, Process.myUid(), context.getPackageName());
        return mode == AppOpsManager.MODE_ALLOWED;
    }

    // What the small window would show: `left`… the video's place in the
    // window now (it grows out of there), and the buttons' names. `by itself`:
    // when SCANCORE is left. `enter`: now.
    public static void set(final Activity activity, final boolean byItself, final boolean enter, final boolean playing, final double aspect,
                           final int left, final int top, final int right, final int bottom, final String back, final String play, final String forward) {
        activity.runOnUiThread(() -> {
            watch(activity);
            // Android's limits, just inside.
            double shape = Math.max(0.42, Math.min(2.38, aspect));
            List<RemoteAction> buttons = new ArrayList<>();
            buttons.add(button(activity, -10, android.R.drawable.ic_media_rew, back));
            buttons.add(button(activity, 0, playing ? android.R.drawable.ic_media_pause : android.R.drawable.ic_media_play, play));
            buttons.add(button(activity, 10, android.R.drawable.ic_media_ff, forward));
            PictureInPictureParams.Builder params = new PictureInPictureParams.Builder()
                .setAspectRatio(new Rational((int) Math.round(shape * 1000), 1000))
                .setActions(buttons);
            if (right > left && bottom > top) params.setSourceRectHint(new Rect(left, top, right, bottom));
            if (Build.VERSION.SDK_INT >= 31) params.setAutoEnterEnabled(byItself);
            try {
                if (enter) activity.enterPictureInPictureMode(params.build());
                else activity.setPictureInPictureParams(params.build());
            } catch (RuntimeException e) {
                // Not from here, or not on this device: it stays as it is.
            }
            if (enter && !activity.isInPictureInPictureMode()) activity.getWindow().getDecorView().postDelayed(() -> look(activity, true), 600);
        });
    }

    private static RemoteAction button(Context context, int seconds, int icon, String name) {
        Intent intent = new Intent(context, Pip.class).putExtra(WHAT, seconds);
        return new RemoteAction(Icon.createWithResource(context, icon), name, name,
            PendingIntent.getBroadcast(context, 4740 + seconds, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
    }

    // QtActivity has no hook of ours for it: the window changes size as it
    // becomes the small one and as it comes back. Android may say which it is
    // only a moment after, so it is asked again then.
    private static void watch(final Activity activity) {
        if (watched) return;
        watched = true;
        activity.getWindow().getDecorView().addOnLayoutChangeListener(
            (View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) -> soon(activity));
    }

    static void soon(final Activity activity) {
        look(activity, false);
        View view = activity.getWindow().getDecorView();
        for (int delay : new int[]{60, 250, 800}) view.postDelayed(() -> look(activity, false), delay);
    }

    // `say`: also when nothing changed (it did not become one).
    static void look(Activity activity, boolean say) {
        boolean now = activity.isInPictureInPictureMode();
        if (now == shown && !say) return;
        shown = now;
        try {
            nativeShown(now);
        } catch (UnsatisfiedLinkError e) {
            // Ending.
        }
    }

    // A button on the small window.
    @Override
    public void onReceive(Context context, Intent intent) {
        try {
            nativePressed(intent.getIntExtra(WHAT, 0));
        } catch (UnsatisfiedLinkError e) {
            // Ending.
        }
    }
}
