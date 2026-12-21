// Adapted from darkshadows34391/scancore e89d887 (GPL-3.0).
package com.mediumdev.scancore;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.net.Uri;
import android.os.Bundle;

import java.util.List;
import java.util.Locale;

// Opens a video in another player app (Web Video Caster, MX Player, VLC,
// mpv, Just Player…) through the system's chooser, or straight into Web
// Video Caster's video handler. WVC's WebBrowser activity handles video/*
// and shows the cast dialog; BrowserComponent only handles text/plain pages.
// setDataAndType keeps the MIME type (setType then setData would clear it).
public final class ExternalPlayer {
    public static final String WEB_VIDEO_CASTER = "com.instantbits.cast.webvideo";
    public static final String WEB_VIDEO_CASTER_PLAYER = "com.instantbits.cast.webvideo.WebBrowser";

    private ExternalPlayer() {}

    public static boolean installed(Activity activity, String packageName) {
        try {
            activity.getPackageManager().getPackageInfo(packageName, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        } catch (Exception e) {
            return false;
        }
    }

    static String mimeFor(String url) {
        final String lower = url == null ? "" : url.toLowerCase(Locale.US);
        if (lower.contains(".m3u8") || lower.contains("mpegurl"))
            return "application/x-mpegURL";
        if (lower.contains(".mp4") || lower.contains(".m4v"))
            return "video/mp4";
        return "video/*";
    }

    static boolean browserComponent(String className) {
        if (className == null)
            return false;
        final String cls = className.toLowerCase(Locale.US);
        return cls.contains("browsercomponent") || cls.endsWith(".browseractivity");
    }

    static boolean resolveVideoHandler(Activity activity, Intent intent, String packageName) {
        // The generic action must always let the user choose a recipient.
        if (packageName == null || packageName.isEmpty())
            return false;
        final List<ResolveInfo> found;
        try {
            found = activity.getPackageManager().queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY);
        } catch (RuntimeException e) {
            return false;
        }
        ResolveInfo chosen = null;
        for (ResolveInfo info : found) {
            if (info.activityInfo == null || !info.activityInfo.exported)
                continue;
            if (!packageName.equals(info.activityInfo.packageName))
                continue;
            if (browserComponent(info.activityInfo.name))
                continue;
            chosen = info;
            if (WEB_VIDEO_CASTER_PLAYER.equals(info.activityInfo.name))
                break;
        }
        if (chosen == null)
            return false;
        intent.setComponent(new ComponentName(chosen.activityInfo.packageName, chosen.activityInfo.name));
        return true;
    }

    static Intent videoIntent(String url, String title, String[] headers, int positionMs,
                              String[] subtitles, String[] subtitleNames, String mime) {
        final Intent intent = new Intent(Intent.ACTION_VIEW);
        intent.addCategory(Intent.CATEGORY_DEFAULT);
        // Data and type together. A later setData() would drop the MIME type
        // and Web Video Caster would open its page browser.
        intent.setDataAndType(Uri.parse(url), mime);
        intent.putExtra("title", title);
        intent.putExtra("headers", headers);
        intent.putExtra("position", positionMs);
        intent.putExtra("secure_uri", true);
        final Bundle http = new Bundle();
        if (headers != null) {
            for (int i = 0; i + 1 < headers.length; i += 2)
                http.putString(headers[i], headers[i + 1]);
        }
        intent.putExtra("android.media.intent.extra.HTTP_HEADERS", http);
        if (subtitles != null && subtitles.length > 0) {
            final Uri[] subs = new Uri[subtitles.length];
            for (int i = 0; i < subtitles.length; ++i)
                subs[i] = Uri.parse(subtitles[i]);
            intent.putExtra("subs", subs);
            intent.putExtra("subs.name", subtitleNames);
            intent.putExtra("subtitle", subtitles[0]);
        }
        return intent;
    }

    static boolean start(Activity activity, Intent intent, String title, String packageName) {
        try {
            if (intent.getComponent() != null || (packageName != null && !packageName.isEmpty())) {
                if (intent.getComponent() == null)
                    intent.setPackage(packageName);
                activity.startActivity(intent);
            } else {
                activity.startActivity(Intent.createChooser(intent, title));
            }
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    public static boolean open(Activity activity, String url, String title, String[] headers, int positionMs,
                               String[] subtitles, String[] subtitleNames, String packageName) {
        final boolean wvc = WEB_VIDEO_CASTER.equals(packageName);
        final String[] mimes = new String[] { mimeFor(url), "video/*" };
        for (String mime : mimes) {
            final Intent intent = videoIntent(url, title, headers, positionMs, subtitles, subtitleNames, mime);
            if (wvc) {
                // WVC's video activity otherwise loads the URL as a page and
                // asks whether to stream it.
                intent.putExtra("skip_page_load", true);
                intent.setPackage(WEB_VIDEO_CASTER);
            }
            if (!resolveVideoHandler(activity, intent, packageName) && wvc)
                intent.setClassName(WEB_VIDEO_CASTER, WEB_VIDEO_CASTER_PLAYER);
            if (intent.getComponent() != null || wvc || (packageName != null && !packageName.isEmpty())
                    || mime.equals("video/*")) {
                if (start(activity, intent, title, packageName))
                    return true;
            }
        }
        return false;
    }
}
