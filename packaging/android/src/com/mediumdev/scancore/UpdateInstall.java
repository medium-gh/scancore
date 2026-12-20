package com.mediumdev.scancore;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.content.pm.Signature;
import android.net.Uri;
import android.provider.Settings;
import java.util.Arrays;
import java.util.HashSet;

public final class UpdateInstall {
    private UpdateInstall() {}

    // PackageInstaller remains the authority on signing lineage and version constraints.
    public static boolean compatible(Context context, String file) {
        try {
            PackageManager pm = context.getPackageManager();
            PackageInfo installed = pm.getPackageInfo(context.getPackageName(), PackageManager.GET_SIGNING_CERTIFICATES);
            PackageInfo update = pm.getPackageArchiveInfo(file, PackageManager.GET_SIGNING_CERTIFICATES);
            if (update == null || !installed.packageName.equals(update.packageName)
                    || installed.signingInfo == null || update.signingInfo == null) return false;
            Signature[] current = installed.signingInfo.getApkContentsSigners();
            if (current == null || current.length == 0) return false;
            if (installed.signingInfo.hasMultipleSigners() || update.signingInfo.hasMultipleSigners())
                return new HashSet<>(Arrays.asList(current)).equals(
                        new HashSet<>(Arrays.asList(update.signingInfo.getApkContentsSigners())));
            return Arrays.asList(update.signingInfo.getSigningCertificateHistory()).contains(current[0]);
        } catch (Exception ignored) {
            return false;
        }
    }

    public static boolean allowed(Context context) {
        try {
            return context.getPackageManager().canRequestPackageInstalls();
        } catch (RuntimeException ignored) {
            return false;
        }
    }

    public static boolean settings(Context context) {
        try {
            Intent intent = new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.fromParts("package", context.getPackageName(), null));
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            return true;
        } catch (RuntimeException ignored) {
            return false;
        }
    }
}
