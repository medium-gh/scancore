package com.mediumdev.scancore;

import android.app.Activity;
import android.graphics.Rect;
import android.os.Build;
import android.view.View;
import android.view.WindowInsets;

// The keyboard's place, for src/app/Platform.cpp. The window does not pan or
// resize for it (adjustNothing), so Qt does not measure it: SCANCORE moves
// what it covers itself.
public final class Keyboard {
    private Keyboard() {}

    // [top of the keyboard in the window's own pixels, its height], or
    // [0, 0] while it is down.
    public static int[] measure(Activity activity) {
        try {
            View content = activity.findViewById(android.R.id.content);
            if (content == null) return new int[] {0, 0};
            int[] at = new int[2];
            content.getLocationOnScreen(at);
            View decor = activity.getWindow().getDecorView();
            int[] decorAt = new int[2];
            decor.getLocationOnScreen(decorAt);
            int screenBottom = decorAt[1] + decor.getHeight();
            int height = 0;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                WindowInsets insets = decor.getRootWindowInsets();
                if (insets != null && insets.isVisible(WindowInsets.Type.ime()))
                    height = insets.getInsets(WindowInsets.Type.ime()).bottom;
            } else {
                // Android 9 and 10: what the keyboard takes from the visible frame,
                // beyond the navigation bar's share.
                Rect frame = new Rect();
                decor.getWindowVisibleDisplayFrame(frame);
                WindowInsets insets = decor.getRootWindowInsets();
                int stable = insets != null ? insets.getStableInsetBottom() : 0;
                int taken = screenBottom - frame.bottom;
                if (taken > stable + 40) height = taken;
            }
            if (height <= 0) return new int[] {0, 0};
            return new int[] {screenBottom - height - at[1], height};
        } catch (RuntimeException e) {
            return new int[] {0, 0};
        }
    }
}
