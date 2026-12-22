package com.mediumdev.scancore;

import android.app.ActivityManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.job.JobInfo;
import android.app.job.JobScheduler;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.SharedPreferences;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.IBinder;
import android.os.Process;
import java.util.List;

// Downloads that go on once SCANCORE leaves the screen (src/app/Downloads.cpp).
// Android ends an app soon after that unless it says what it is doing: while
// chapters or episodes are left, leaving SCANCORE starts a transfer the
// system knows of (DownloadJob on Android 14 and later, DownloadService
// before), with one notification that shows how far it is and can pause it.
// Coming back ends it; the app shows its own list. Swiped away, SCANCORE ends
// with its window: the system starts the transfer again, and DownloadRunner
// goes on with the queue in a process of its own.
public final class DownloadWork extends BroadcastReceiver {
    static final int NOTICE = 4730;
    static final int JOB = 4731;
    private static final String CHANNEL = "downloads";
    private static final String PAUSE = "com.mediumdev.scancore.PAUSE_DOWNLOADS";

    private static String title = "", text = "", channelName = "Downloads", pauseLabel = "Pause";
    private static int left, progress = -1;
    // SCANCORE's window is not in front.
    private static boolean away;

    // Answered by the app (Platform.cpp); missing (UnsatisfiedLinkError) in a
    // process Qt was not started in.
    static native boolean nativeRunning();
    static native void nativePause();

    static boolean appRuns() {
        try {
            return nativeRunning();
        } catch (UnsatisfiedLinkError e) {
            return false;
        }
    }

    // From the app, whenever the queue moved: how many are left (0: none, or
    // paused), what is coming down and how far it is (0 to 1000, below 0
    // unknown).
    public static synchronized void state(Context context, int count, String what, String detail, int permille, String channel, String pause) {
        left = count;
        title = what;
        text = detail;
        progress = permille;
        channelName = channel;
        pauseLabel = pause;
        if (!away && !inRunner()) return;
        if (left == 0) {
            if (!inRunner()) stop(context);
        } else if (inRunner() || DownloadJob.running() || DownloadService.running()) {
            NotificationManager manager = context.getSystemService(NotificationManager.class);
            if (manager != null) manager.notify(NOTICE, notice(context));
        } else {
            start(context);
        }
    }

    private static boolean inRunner() { return DownloadRunner.here; }

    // The window left the screen: said while it can still be seen, as a
    // transfer may only be started from the screen.
    static synchronized void leaving(Context context) {
        away = true;
        if (left > 0) start(context);
    }

    static synchronized void back(Context context) {
        away = false;
        stop(context);
    }

    private static void start(Context context) {
        try {
            if (Build.VERSION.SDK_INT >= 34) {
                JobScheduler scheduler = context.getSystemService(JobScheduler.class);
                if (scheduler == null || DownloadJob.running() || scheduler.getPendingJob(JOB) != null) return;
                // Which network is SCANCORE's own setting: its queue waits
                // for the right one.
                scheduler.schedule(new JobInfo.Builder(JOB, new ComponentName(context, DownloadJob.class))
                    .setUserInitiated(true)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setEstimatedNetworkBytes(20L * 1024 * 1024, 0)
                    .build());
            } else {
                context.startForegroundService(new Intent(context, DownloadService.class));
            }
        } catch (RuntimeException e) {
            // Refused (not from the screen, say): the queue goes on for as
            // long as Android leaves SCANCORE running.
        }
    }

    // Asked for on a notification while SCANCORE is closed: the runner goes on
    // with it. Android may refuse a transfer from there, but not a short job.
    static synchronized void wake(Context context) {
        if (DownloadJob.running() || DownloadService.running()) return;
        start(context);
        if (Build.VERSION.SDK_INT < 34) return;
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (scheduler == null || DownloadJob.running() || scheduler.getPendingJob(JOB) != null) return;
        try {
            scheduler.schedule(new JobInfo.Builder(JOB, new ComponentName(context, DownloadJob.class))
                .setExpedited(true)
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build());
        } catch (RuntimeException e) {
            // SCANCORE starts it when it is next opened.
        }
    }

    private static void stop(Context context) {
        if (Build.VERSION.SDK_INT >= 34) {
            JobScheduler scheduler = context.getSystemService(JobScheduler.class);
            DownloadJob.finish();
            if (scheduler != null) scheduler.cancel(JOB);
        }
        DownloadService.finish();
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) manager.cancel(NOTICE);
    }

    static Notification notice(Context context) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        if (manager != null) {
            NotificationChannel channel = new NotificationChannel(CHANNEL, channelName, NotificationManager.IMPORTANCE_LOW);
            channel.setShowBadge(false);
            manager.createNotificationChannel(channel);
        }
        Notification.Builder builder = new Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(title.isEmpty() ? channelName : title)
            .setContentText(text)
            .setCategory(Notification.CATEGORY_PROGRESS)
            .setProgress(1000, Math.max(0, progress), progress < 0)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setShowWhen(false);
        Intent open = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        if (open != null) {
            open.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            builder.setContentIntent(PendingIntent.getActivity(context, 1, open, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        }
        PendingIntent pause = PendingIntent.getBroadcast(context, 0, new Intent(PAUSE).setClass(context, DownloadWork.class), PendingIntent.FLAG_IMMUTABLE);
        builder.addAction(new Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_notification), pauseLabel, pause).build());
        if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        return builder.build();
    }

    // Pause, tapped on the notification.
    @Override
    public void onReceive(Context context, Intent intent) {
        if (!PAUSE.equals(intent.getAction())) return;
        pause(context);
    }

    static void pause(Context context) {
        if (appRuns()) {
            nativePause();
        } else {
            // The runner's process, or none: told by the next SCANCORE.
            prefs(context).edit().putBoolean("paused", true).commit();
            end(context, ":downloads");
        }
        synchronized (DownloadWork.class) {
            left = 0;
            stop(context.getApplicationContext());
        }
    }

    private static SharedPreferences prefs(Context context) { return context.getSharedPreferences("scancore_downloads", Context.MODE_PRIVATE); }

    // From the app as it starts: the runner ends (one queue, one SCANCORE),
    // and whether the downloads were paused while it ran.
    public static boolean takeOver(Context context, boolean check) {
        end(context, ":downloads");
        if (check) end(context, ":check");
        SharedPreferences prefs = prefs(context);
        boolean paused = prefs.getBoolean("paused", false);
        if (paused) prefs.edit().remove("paused").apply();
        return paused;
    }

    private static void end(Context context, String process) {
        ActivityManager manager = context.getSystemService(ActivityManager.class);
        List<ActivityManager.RunningAppProcessInfo> all = manager != null ? manager.getRunningAppProcesses() : null;
        if (all == null) return;
        for (ActivityManager.RunningAppProcessInfo p : all)
            if (p.pid != Process.myPid() && p.processName.endsWith(process)) Process.killProcess(p.pid);
    }

    // The runner, held from the transfer for as long as it works.
    static final class Hold implements ServiceConnection {
        private final Context context;
        private final Runnable over;
        private boolean bound;

        Hold(Context context, Runnable over) {
            this.context = context;
            this.over = over;
        }

        boolean begin() {
            try {
                bound = context.bindService(new Intent(context, DownloadRunner.class), this, Context.BIND_AUTO_CREATE | Context.BIND_IMPORTANT);
            } catch (SecurityException e) {
                bound = false;
            }
            return bound;
        }

        void release() {
            if (!bound) return;
            bound = false;
            try {
                context.unbindService(this);
            } catch (IllegalArgumentException e) {
                // Already unbound.
            }
        }

        private void ended() {
            if (!bound) return;
            // Unbound first, so Android does not start it again.
            release();
            over.run();
        }

        @Override public void onServiceConnected(ComponentName name, IBinder service) {}
        @Override public void onServiceDisconnected(ComponentName name) { ended(); }
        @Override public void onBindingDied(ComponentName name) { ended(); }
        @Override public void onNullBinding(ComponentName name) {}
    }
}
