package com.mediumdev.scancore;

import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.IBinder;
import android.os.PowerManager;

// The transfer DownloadWork starts up to Android 13.
public final class DownloadService extends Service {
    private static DownloadService running;
    private DownloadWork.Hold hold;
    private PowerManager.WakeLock awake;

    static synchronized boolean running() { return running != null; }

    static synchronized void finish() {
        if (running == null) return;
        DownloadService service = running;
        running = null;
        service.end();
    }

    private void end() {
        if (hold != null) hold.release();
        hold = null;
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (Build.VERSION.SDK_INT >= 29) startForeground(DownloadWork.NOTICE, DownloadWork.notice(this), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
        else startForeground(DownloadWork.NOTICE, DownloadWork.notice(this));
        synchronized (DownloadService.class) {
            running = this;
        }
        if (awake == null) {
            PowerManager power = (PowerManager) getSystemService(Context.POWER_SERVICE);
            awake = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "scancore:downloads");
            awake.acquire(6 * 3600_000L);
        }
        // Started again by the system after SCANCORE ended with its window.
        if (hold == null && !DownloadWork.appRuns()) {
            hold = new DownloadWork.Hold(this, DownloadService::finish);
            if (!hold.begin()) finish();
        }
        return START_STICKY;
    }

    @Override
    public IBinder onBind(Intent intent) { return null; }

    @Override
    public void onDestroy() {
        if (awake != null && awake.isHeld()) awake.release();
        if (hold != null) hold.release();
        hold = null;
        synchronized (DownloadService.class) {
            if (running == this) running = null;
        }
        super.onDestroy();
    }
}
