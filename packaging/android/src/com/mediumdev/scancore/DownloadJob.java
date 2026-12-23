package com.mediumdev.scancore;

import android.annotation.TargetApi;
import android.app.job.JobParameters;
import android.app.job.JobService;

// The transfer DownloadWork starts on Android 14 and later: one the person
// asked for, which the system lets run for as long as it takes.
@TargetApi(34)
public final class DownloadJob extends JobService {
    private static DownloadJob running;
    private static JobParameters params;
    private DownloadWork.Hold hold;

    static synchronized boolean running() { return running != null; }

    static synchronized void finish() {
        if (running == null) return;
        DownloadJob job = running;
        JobParameters done = params;
        running = null;
        params = null;
        job.release();
        job.jobFinished(done, false);
    }

    private void release() {
        if (hold != null) hold.release();
        hold = null;
    }

    @Override
    public boolean onStartJob(JobParameters job) {
        synchronized (DownloadJob.class) {
            running = this;
            params = job;
        }
        setNotification(job, DownloadWork.NOTICE, DownloadWork.notice(this), JOB_END_NOTIFICATION_POLICY_REMOVE);
        // Started again by the system after SCANCORE ended with its window.
        if (!DownloadWork.appRuns()) {
            hold = new DownloadWork.Hold(this, DownloadJob::finish);
            if (!hold.begin()) {
                finish();
                return false;
            }
        }
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters job) {
        boolean asked = job.getStopReason() == JobParameters.STOP_REASON_USER;
        synchronized (DownloadJob.class) {
            running = null;
            params = null;
        }
        release();
        // Stopped by the person in Android's own list: paused, not started
        // again. For any other reason the system starts it once it can.
        if (asked) DownloadWork.pause(this);
        return !asked;
    }
}
