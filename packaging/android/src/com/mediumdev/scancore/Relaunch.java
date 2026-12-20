package com.mediumdev.scancore;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.os.Process;

// SCANCORE started again (a profile switched, src/app/Profiles.cpp). This
// activity runs in a process of its own: it ends SCANCORE's process, opens
// SCANCORE anew and ends itself, so the next run reads the other profile.
public final class Relaunch extends Activity {
    private static final String MAIN_PID = "mainPid";

    public static void start(Context context) {
        Intent intent = new Intent(context, Relaunch.class);
        intent.putExtra(MAIN_PID, Process.myPid());
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        context.startActivity(intent);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        int pid = getIntent().getIntExtra(MAIN_PID, -1);
        if (pid > 0)
            Process.killProcess(pid);
        PackageManager packages = getPackageManager();
        // A TV opens apps by their TV entry; a phone by its launcher's.
        Intent open = packages.getLeanbackLaunchIntentForPackage(getPackageName());
        if (open == null)
            open = packages.getLaunchIntentForPackage(getPackageName());
        if (open != null) {
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
            startActivity(open);
        }
        finish();
        Runtime.getRuntime().exit(0);
    }
}
