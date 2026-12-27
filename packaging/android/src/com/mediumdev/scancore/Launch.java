package com.mediumdev.scancore;

import android.app.Activity;
import android.app.Application;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.graphics.PorterDuff;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.SurfaceHolder;
import org.qtproject.qt.android.bindings.QtActivity;
import org.qtproject.qt.android.bindings.QtApplication;

// Qt draws in a surface of its own, behind the activity's window. Android
// draws that window too, always empty, and gives it three or four pictures
// the size of the screen to do so: 30 to 40 MB on a phone. Taking its surface
// (as a game does) stops that: it gets one clear picture, and no more. (Not a
// smaller one: its scale would reach Qt's surface as well.)
// It cannot do without that one: a window that shows nothing has no size,
// and no touch reaches it.
//
// Nothing else in the window is seen then, so web views, the only Android
// views SCANCORE shows, get a window of their own (WebPane).
public class Launch extends QtApplication {
    // Android closed SCANCORE while it was in the background, and it is being
    // opened where it was (App::keptPlace). Not set when it was swiped away.
    public static boolean restored;

    // Android 9 has no hook before the activity is made: left as it is. So is
    // Android 12: it shows the keyboard only with the window's next picture, and
    // as that never came, the keyboard was open but unseen (#74).
    static final boolean TAKES = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        && Build.VERSION.SDK_INT != Build.VERSION_CODES.S && Build.VERSION.SDK_INT != Build.VERSION_CODES.S_V2;

    @Override
    public void onCreate() {
        registerActivityLifecycleCallbacks(new Windows());
        super.onCreate();
    }

    private static final class Windows implements Application.ActivityLifecycleCallbacks {
        @Override
        public void onActivityPreCreated(Activity activity, Bundle state) {
            if (TAKES && activity instanceof QtActivity) activity.getWindow().takeSurface(new Clear());
        }

        @Override
        public void onActivityCreated(Activity activity, Bundle state) {
            if (!(activity instanceof QtActivity)) return;
            restored = state != null;
            if (!TAKES) return;
            WebPane.watch(activity);
        }

        // After Qt's own onResume.
        @Override
        public void onActivityPostResumed(Activity activity) {
            if (activity instanceof QtActivity && Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) BackSwipe.watch(activity);
        }

        @Override public void onActivityStarted(Activity activity) {}

        @Override
        public void onActivityResumed(Activity activity) {
            if (!(activity instanceof QtActivity)) return;
            DownloadWork.back(activity.getApplicationContext());
            Pip.soon(activity);
        }

        // Before it is out of sight: from then on Android starts nothing.
        @Override
        public void onActivityPaused(Activity activity) {
            if (activity instanceof QtActivity) Pip.soon(activity);
            if (activity instanceof QtActivity && !activity.isFinishing()) DownloadWork.leaving(activity.getApplicationContext());
        }

        @Override public void onActivityStopped(Activity activity) {}
        @Override public void onActivitySaveInstanceState(Activity activity, Bundle state) {}

        @Override
        public void onActivityDestroyed(Activity activity) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) BackSwipe.forget(activity);
        }
    }

    private static final class Clear implements SurfaceHolder.Callback2 {
        private boolean made;

        @Override
        public void surfaceCreated(SurfaceHolder holder) {
            made = true;
            holder.setFormat(PixelFormat.TRANSLUCENT);
        }

        // Another size (the phone was turned, a video went full screen or
        // left its small window): up to Android 13, Qt's surface is cut to it
        // only with the window's next picture, and this one comes too early.
        // Without another, everything is cut to the size before.
        @Override
        public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {
            clear(holder);
            if (!made && Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
                new Handler(Looper.getMainLooper()).post(() -> clear(holder));
            made = false;
        }

        @Override
        public void surfaceRedrawNeeded(SurfaceHolder holder) {}

        @Override
        public void surfaceDestroyed(SurfaceHolder holder) {}

        private static void clear(SurfaceHolder holder) {
            try {
                Canvas canvas = holder.getSurface().lockCanvas(null);
                if (canvas == null) return;
                canvas.drawColor(Color.TRANSPARENT, PorterDuff.Mode.CLEAR);
                holder.getSurface().unlockCanvasAndPost(canvas);
            } catch (RuntimeException ignored) {
                // Gone again already: the next one is cleared.
            }
        }
    }
}
