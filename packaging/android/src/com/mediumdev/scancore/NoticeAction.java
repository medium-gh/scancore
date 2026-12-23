package com.mediumdev.scancore;

import android.app.NotificationManager;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

// A button on a notification about new chapters: read, or download them.
// Noted in a file SCANCORE reads (Notifications::carryOut): at once when it
// runs; a download starts it without a window (DownloadWork) otherwise, and
// marks wait for the next time it runs, a library check included.
public final class NoticeAction extends BroadcastReceiver {
    static final String TAG = "tag", ACT = "act";

    // Answered by the app (Platform.cpp); missing in a process Qt was not
    // started in.
    static native boolean nativeTapped();

    @Override
    public void onReceive(Context context, Intent intent) {
        String act = intent.getStringExtra(ACT);
        if (act == null) return;
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) manager.cancel(intent.getStringExtra(TAG), 0);
        try (FileOutputStream out = new FileOutputStream(new File(context.getFilesDir(), "notice-actions"), true)) {
            out.write((act + "\n").getBytes(StandardCharsets.UTF_8));
        } catch (IOException e) {
            return;
        }
        try {
            if (nativeTapped()) return;
        } catch (UnsatisfiedLinkError e) {
            // Not running.
        }
        if (act.contains("\"do\":\"download\"")) DownloadWork.wake(context.getApplicationContext());
    }
}
