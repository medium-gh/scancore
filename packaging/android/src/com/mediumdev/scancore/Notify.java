package com.mediumdev.scancore;

import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

// System notifications for SCANCORE's notification area
// (src/app/Notifications.cpp): new chapters, announcements and updates.
// Tapping one opens what it is about; the app's own panel lists them all.
public final class Notify {
    private static final String CHANNEL = "updates";
    private static final String PERMISSION = "android.permission.POST_NOTIFICATIONS";

    private Notify() {}

    // Whether they show: the permission (Android 13 and later), and neither
    // the app's notifications nor their channel switched off in Settings.
    public static boolean allowed(Context context) {
        if (Build.VERSION.SDK_INT >= 33 && context.checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED)
            return false;
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return true;
        if (!manager.areNotificationsEnabled()) return false;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationChannel channel = manager.getNotificationChannel(CHANNEL);
            if (channel != null && channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return false;
        }
        return true;
    }

    // Asks for the permission while Android still shows its prompt (the
    // first time, and once more after a refusal); after that, or when they
    // were switched off in Settings, opens SCANCORE's notification settings.
    public static void ask(Context context) {
        if (allowed(context)) return;
        if (Build.VERSION.SDK_INT >= 33 && context instanceof Activity
                && context.checkSelfPermission(PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            Activity activity = (Activity) context;
            SharedPreferences prefs = context.getSharedPreferences("scancore_notify", Context.MODE_PRIVATE);
            if (!prefs.getBoolean("asked", false) || activity.shouldShowRequestPermissionRationale(PERMISSION)) {
                prefs.edit().putBoolean("asked", true).apply();
                activity.requestPermissions(new String[] {PERMISSION}, 4711);
                return;
            }
        }
        Intent settings;
        if (Build.VERSION.SDK_INT >= 26) {
            settings = new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS);
            settings.putExtra(Settings.EXTRA_APP_PACKAGE, context.getPackageName());
        } else {
            settings = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + context.getPackageName()));
        }
        if (!(context instanceof Activity)) settings.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            context.startActivity(settings);
        } catch (Exception e) {
            // No settings screen for it on this device.
        }
    }

    // `json`: title, body, tag, channel (its name), and link, picture (a file)
    // and buttons ([{label, act}]) when it has them.
    public static void show(Context context, String json) {
        if (!allowed(context)) return;
        NotificationManager manager = (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
        if (manager == null) return;
        JSONObject notice;
        try {
            notice = new JSONObject(json);
        } catch (JSONException e) {
            return;
        }
        if (manager.getNotificationChannel(CHANNEL) == null)
            manager.createNotificationChannel(new NotificationChannel(CHANNEL, notice.optString("channel"), NotificationManager.IMPORTANCE_DEFAULT));
        String tag = notice.optString("tag"), body = notice.optString("body"), link = notice.optString("link"), picture = notice.optString("picture");
        Notification.Builder builder = new Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(notice.optString("title"))
            .setContentText(body)
            .setStyle(new Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true);
        Intent open;
        if (!link.isEmpty()) {
            open = new Intent(Intent.ACTION_VIEW, Uri.parse(link));
            open.setClassName(context, "org.qtproject.qt.android.bindings.QtActivity");
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        } else {
            open = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
            if (open != null) open.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        }
        if (open != null)
            builder.setContentIntent(PendingIntent.getActivity(context, link.isEmpty() ? 0 : link.hashCode(), open,
                                                               PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        if (!picture.isEmpty()) {
            Bitmap cover = BitmapFactory.decodeFile(picture);
            if (cover != null) builder.setLargeIcon(cover);
        }
        JSONArray buttons = notice.optJSONArray("buttons");
        for (int i = 0; buttons != null && i < buttons.length(); ++i) {
            JSONObject button = buttons.optJSONObject(i);
            if (button == null) continue;
            Intent act = new Intent(context, NoticeAction.class).putExtra(NoticeAction.TAG, tag).putExtra(NoticeAction.ACT, button.optString("act"));
            builder.addAction(new Notification.Action.Builder(null, button.optString("label"),
                PendingIntent.getBroadcast(context, (tag + "#" + i).hashCode(), act, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT)).build());
        }
        manager.notify(tag, 0, builder.build());
    }
}
