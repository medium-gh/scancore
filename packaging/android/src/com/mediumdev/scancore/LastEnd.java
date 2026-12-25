package com.mediumdev.scancore;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.os.Build;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.List;

// Android's own record of a crash of SCANCORE (Android 12 and later), for
// the crash report of that run (src/app/CrashLog.cpp): it also sees into
// Android's code, where SCANCORE's report cannot.
public final class LastEnd {
    private LastEnd() {}

    // The record of the run with this process id, or null.
    public static byte[] crash(Context context, int process) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null;
        try {
            final ActivityManager manager = context.getSystemService(ActivityManager.class);
            final List<ApplicationExitInfo> ends = manager.getHistoricalProcessExitReasons(null, process, 4);
            for (ApplicationExitInfo end : ends) {
                if (end.getReason() != ApplicationExitInfo.REASON_CRASH_NATIVE) continue;
                try (InputStream in = end.getTraceInputStream()) {
                    if (in == null) continue;
                    final ByteArrayOutputStream out = new ByteArrayOutputStream();
                    final byte[] block = new byte[64 * 1024];
                    for (int n; out.size() < 16 * 1024 * 1024 && (n = in.read(block)) > 0; ) out.write(block, 0, n);
                    return out.toByteArray();
                }
            }
        } catch (Exception | LinkageError e) {
            // The report stays as SCANCORE wrote it.
        }
        return null;
    }
}
