package com.mediumdev.scancore;

import android.app.Activity;
import android.content.Context;
import android.content.pm.ActivityInfo;
import android.media.AudioManager;
import android.provider.Settings;
import android.os.Build;
import android.view.Display;
import android.view.HapticFeedbackConstants;
import android.view.OrientationEventListener;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.WindowManager;
import android.view.WindowInsetsController;

// Turning the phone for the anime player's full screen (src/app/Platform.cpp,
// WatchPage.qml), keeping the screen on, the bars' icons, and the player's
// brightness and volume swipes.
public final class Screen {
    private Screen() {}

    private static OrientationEventListener release;

    // Under the finger, where a swipe takes hold. Android keeps it still for
    // those who turned touch vibration off.
    public static void tick(final Activity activity) {
        activity.runOnUiThread(() -> activity.getWindow().getDecorView().performHapticFeedback(
            Build.VERSION.SDK_INT >= 34 ? HapticFeedbackConstants.GESTURE_THRESHOLD_ACTIVATE : HapticFeedbackConstants.CLOCK_TICK));
    }

    // The screen stays on while a video plays (src/app/KeepAwake.cpp).
    public static void keepOn(final Activity activity, final boolean on) {
        activity.runOnUiThread(() -> {
            if (on) activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
            else activity.getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        });
    }

    // The screen's fastest refresh rate (90, 120, 144 Hz) at its current
    // resolution, or the phone's own choice. Some phones (vivo's OriginOS,
    // OnePlus) keep apps drawn into a SurfaceView, as Qt's are, at 60 Hz
    // unless they ask; scrolling then looks laggy next to other apps (#22).
    public static void fastestRefresh(final Activity activity, final boolean on) {
        if (Build.VERSION.SDK_INT < 23) return;
        fastest = on;
        activity.runOnUiThread(() -> {
            Window window = activity.getWindow();
            Display display = Build.VERSION.SDK_INT >= 30 ? activity.getDisplay() : activity.getWindowManager().getDefaultDisplay();
            if (window == null || display == null) return;
            int id = 0;
            Display.Mode match = matching(display, video);
            if (match != null) id = match.getModeId();
            else if (on) {
                Display.Mode current = display.getMode();
                Display.Mode best = current;
                for (Display.Mode mode : display.getSupportedModes())
                    if (mode.getPhysicalWidth() == current.getPhysicalWidth() && mode.getPhysicalHeight() == current.getPhysicalHeight()
                            && mode.getRefreshRate() > best.getRefreshRate() + 0.5f)
                        best = mode;
                id = best.getModeId();
            }
            WindowManager.LayoutParams params = window.getAttributes();
            // Pages and players draw beside a punch hole or notch too, not
            // under a black bar (readers hide the status bar, and Android's
            // default then leaves the cutout's strip black; they pad their
            // controls by the safe area themselves).
            int cutout = Build.VERSION.SDK_INT >= 30 ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                       : Build.VERSION.SDK_INT >= 28 ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES : -1;
            boolean changed = false;
            if (cutout >= 0 && params.layoutInDisplayCutoutMode != cutout) {
                params.layoutInDisplayCutoutMode = cutout;
                changed = true;
            }
            if (params.preferredDisplayModeId != id) {
                params.preferredDisplayModeId = id;
                changed = true;
            }
            if (changed) window.setAttributes(params);
            // Android 11 and later also go by what each surface asks for:
            // ColorOS and others hold a SurfaceView (Qt's) at 60 Hz unless it
            // votes for more, whatever the window prefers.
            boolean ask = on || match != null;
            rate = ask ? display.getMode().getRefreshRate() : 0f;
            for (Display.Mode mode : display.getSupportedModes())
                if (ask && mode.getModeId() == id) rate = mode.getRefreshRate();
            voteOnSurfaces(window.getDecorView());
        });
    }

    private static float rate = 0f;
    private static boolean fastest = false;
    private static float video = 0f;

    // A TV at the video's own rate (24 frames a second on 60 Hz show some of
    // them longer than others); 0 puts it back. Whether the TV changes for
    // it: its picture is gone for a moment then.
    public static boolean matchVideo(final Activity activity, final float fps) {
        if (Build.VERSION.SDK_INT < 23 || fps == video) return false;
        Display display = Build.VERSION.SDK_INT >= 30 ? activity.getDisplay() : activity.getWindowManager().getDefaultDisplay();
        if (display == null) return false;
        video = fps;
        Display.Mode mode = matching(display, fps);
        boolean changes = mode != null && mode.getModeId() != display.getMode().getModeId();
        fastestRefresh(activity, fastest);
        return changes;
    }

    // More than one rate at this size, for the setting to be of any use.
    public static boolean hasRates(final Activity activity) {
        if (Build.VERSION.SDK_INT < 23) return false;
        Display display = Build.VERSION.SDK_INT >= 30 ? activity.getDisplay() : activity.getWindowManager().getDefaultDisplay();
        if (display == null) return false;
        Display.Mode current = display.getMode();
        for (Display.Mode mode : display.getSupportedModes())
            if (mode.getPhysicalWidth() == current.getPhysicalWidth() && mode.getPhysicalHeight() == current.getPhysicalHeight()
                    && Math.abs(mode.getRefreshRate() - current.getRefreshRate()) > 0.01f) return true;
        return false;
    }

    // The mode of the same size whose rate shows each frame equally long:
    // the fastest of those that fit exactly (23.976 on 23.976 or 119.88), or
    // the closest within a frame every several seconds (23.976 on 24).
    private static Display.Mode matching(Display display, float fps) {
        if (fps < 10f || fps > 125f) return null;
        Display.Mode current = display.getMode(), best = null;
        double bestOff = 0.003;
        for (Display.Mode mode : display.getSupportedModes()) {
            if (mode.getPhysicalWidth() != current.getPhysicalWidth() || mode.getPhysicalHeight() != current.getPhysicalHeight()) continue;
            double times = Math.rint(mode.getRefreshRate() / fps);
            if (times < 1) continue;
            double off = Math.abs(mode.getRefreshRate() / (times * fps) - 1);
            if (off < 0.0004) off = 0;
            if (off < bestOff || (best != null && off == bestOff && mode.getRefreshRate() > best.getRefreshRate())) {
                best = mode;
                bestOff = off;
            }
        }
        return best;
    }

    private static void vote(SurfaceHolder holder) {
        if (Build.VERSION.SDK_INT < 30 || holder == null || holder.getSurface() == null || !holder.getSurface().isValid()) return;
        try {
            holder.getSurface().setFrameRate(rate, android.view.Surface.FRAME_RATE_COMPATIBILITY_DEFAULT);
        } catch (Exception ignored) {
        }
    }

    // Every SurfaceView in the window, now and whenever its surface is
    // made again (the app coming back, a turn of the phone).
    private static final java.util.WeakHashMap<SurfaceView, Boolean> watched = new java.util.WeakHashMap<>();

    private static void voteOnSurfaces(View view) {
        if (view instanceof SurfaceView) {
            SurfaceView surface = (SurfaceView) view;
            vote(surface.getHolder());
            if (!watched.containsKey(surface)) {
                watched.put(surface, true);
                surface.getHolder().addCallback(new SurfaceHolder.Callback() {
                    @Override public void surfaceCreated(SurfaceHolder holder) { vote(holder); }
                    @Override public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) { vote(holder); }
                    @Override public void surfaceDestroyed(SurfaceHolder holder) {}
                });
            }
        }
        if (view instanceof ViewGroup) {
            ViewGroup group = (ViewGroup) view;
            for (int i = 0; i < group.getChildCount(); i++) voteOnSurfaces(group.getChildAt(i));
        }
    }

    // The window's brightness, 0 to 1, for the player's swipe; below 0 gives
    // it back to the system. Only this window: the phone's setting stays.
    public static void setBrightness(final Activity activity, final float level) {
        activity.runOnUiThread(() -> {
            WindowManager.LayoutParams params = activity.getWindow().getAttributes();
            params.screenBrightness = level < 0 ? WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE : Math.max(0.01f, Math.min(1f, level));
            activity.getWindow().setAttributes(params);
        });
    }

    // The brightness the window shows at: its own, else the system's.
    public static float brightness(Activity activity) {
        float own = activity.getWindow().getAttributes().screenBrightness;
        if (own >= 0) return own;
        try {
            return Settings.System.getInt(activity.getContentResolver(), Settings.System.SCREEN_BRIGHTNESS) / 255f;
        } catch (Exception e) {
            return 0.5f;
        }
    }

    // Media volume, 0 to 1 (the phone's own, as its volume keys set it).
    public static float mediaVolume(Activity activity) {
        AudioManager audio = (AudioManager) activity.getSystemService(Context.AUDIO_SERVICE);
        int max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        return max > 0 ? audio.getStreamVolume(AudioManager.STREAM_MUSIC) / (float) max : 0;
    }

    public static void setMediaVolume(Activity activity, float level) {
        AudioManager audio = (AudioManager) activity.getSystemService(Context.AUDIO_SERVICE);
        int max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC);
        audio.setStreamVolume(AudioManager.STREAM_MUSIC, Math.round(Math.max(0f, Math.min(1f, level)) * max), 0);
    }

    // Status and navigation bar icons for the screen under them: light icons
    // on SCANCORE's dark screens, dark icons on light ones, whatever the
    // phone's own light/dark mode is (src/qml/Main.qml, Theme.dark).
    public static void barIcons(final Activity activity, final boolean darkScreen) {
        activity.runOnUiThread(() -> {
            View decor = activity.getWindow().getDecorView();
            if (Build.VERSION.SDK_INT >= 30) {
                WindowInsetsController c = decor.getWindowInsetsController();
                if (c == null) return;
                int mask = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                c.setSystemBarsAppearance(darkScreen ? 0 : mask, mask);
            } else if (Build.VERSION.SDK_INT >= 23) {
                int flags = decor.getSystemUiVisibility();
                int light = View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
                if (Build.VERSION.SDK_INT >= 26) light |= View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
                decor.setSystemUiVisibility(darkScreen ? flags & ~light : flags | light);
            }
        });
    }

    // A television (Android TV, Google TV): the remote's D-pad drives the app.
    public static boolean isTv(Context context) {
        android.app.UiModeManager ui = (android.app.UiModeManager) context.getSystemService(Context.UI_MODE_SERVICE);
        return (ui != null && ui.getCurrentModeType() == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION)
            || context.getPackageManager().hasSystemFeature("android.software.leanback");
    }

    // A TV lays SCANCORE out about 1280 wide, as a computer at 150 %: at
    // Android TV's own 960 dp everything came out twice the size it has
    // on a 1080p computer screen. The factor for QT_SCALE_FACTOR; 1 on
    // anything that is not a TV or is already that wide.
    public static float tvScale(Context context) {
        if (!isTv(context)) return 1f;
        android.util.DisplayMetrics m = context.getResources().getDisplayMetrics();
        if (m.density <= 0) return 1f;
        float wide = Math.max(m.widthPixels, m.heightPixels) / m.density;
        return wide > 0 && wide < 1280f ? wide / 1280f : 1f;
    }

    // Readers on full screen (as Mihon's): the status and navigation bars
    // hidden while the reader's own controls are, a swipe from the edge
    // shows them for a moment; shown again with the controls. Qt puts them
    // back whenever its window gets the focus (back from another app, a
    // system dialog), so they are hidden again then.
    private static boolean barsHidden;
    private static View barsWatched;

    public static void systemBars(final Activity activity, final boolean show) {
        activity.runOnUiThread(() -> {
            final View decor = activity.getWindow().getDecorView();
            barsHidden = !show;
            if (barsHidden && barsWatched != decor) {
                barsWatched = decor;
                decor.getViewTreeObserver().addOnWindowFocusChangeListener(focused -> {
                    // After Qt's turn; once more for a slow phone.
                    if (focused && barsHidden) for (int wait : new int[]{60, 400})
                        decor.postDelayed(() -> { if (barsHidden) systemBars(activity, false); }, wait);
                });
            }
            if (Build.VERSION.SDK_INT >= 30) {
                WindowInsetsController c = decor.getWindowInsetsController();
                if (c == null) return;
                if (show) {
                    c.show(android.view.WindowInsets.Type.systemBars());
                } else {
                    c.setSystemBarsBehavior(WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
                    c.hide(android.view.WindowInsets.Type.systemBars());
                }
            } else {
                int immersive = View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION;
                int flags = decor.getSystemUiVisibility();
                decor.setSystemUiVisibility(show ? flags & ~immersive : flags | immersive);
            }
        });
    }

    // "landscape": landscape whichever way the phone is held, even with
    // auto-rotate off. "portrait": portrait until the phone is held upright,
    // then free again, so turning it later still goes full screen. Anything
    // else: free (the system's rotation setting decides).
    public static void orient(final Activity activity, final String mode) {
        activity.runOnUiThread(() -> {
            if (release != null) {
                release.disable();
                release = null;
            }
            if ("landscape".equals(mode)) {
                activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE);
                return;
            }
            if (!"portrait".equals(mode)) {
                activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
                return;
            }
            activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_PORTRAIT);
            OrientationEventListener listener = new OrientationEventListener(activity) {
                @Override
                public void onOrientationChanged(int degrees) {
                    if (degrees == ORIENTATION_UNKNOWN || (degrees > 20 && degrees < 340)) return;
                    disable();
                    if (release == this) release = null;
                    activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
                }
            };
            if (listener.canDetectOrientation()) {
                release = listener;
                listener.enable();
            } else {
                activity.setRequestedOrientation(ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED);
            }
        });
    }
}
