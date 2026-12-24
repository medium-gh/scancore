package com.mediumdev.scancore;

import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.ActivityInfo;
import android.content.pm.PackageManager;
import android.os.Build;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

// The icon SCANCORE has on the home screen (Settings → Theme → App icon).
// Each is an alias of Main in the manifest ("IconRed": red; the one with the
// old screen's name: black), and only the chosen one is on. Android closes an
// app when the entry it was opened by goes off, so a choice waits until the
// reader leaves SCANCORE (Main.onStop): it is there on the home screen, and
// the app opens afresh from it.
public final class AppIcon {
    private static final String NAMES = "com.mediumdev.scancore.Icon";

    private static String key(ActivityInfo alias) {
        return alias.name.startsWith(NAMES) ? alias.name.substring(NAMES.length()).toLowerCase(Locale.ROOT) : "black";
    }

    private static List<ActivityInfo> aliases(Context context) throws PackageManager.NameNotFoundException {
        List<ActivityInfo> aliases = new ArrayList<>();
        for (ActivityInfo screen : context.getPackageManager().getPackageInfo(context.getPackageName(),
                PackageManager.GET_ACTIVITIES | PackageManager.MATCH_DISABLED_COMPONENTS).activities)
            if (Main.class.getName().equals(screen.targetActivity)) aliases.add(screen);
        return aliases;
    }

    private static boolean on(PackageManager packages, ActivityInfo alias) {
        int state = packages.getComponentEnabledSetting(new ComponentName(alias.packageName, alias.name));
        return state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT ? alias.enabled : state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED;
    }

    private static SharedPreferences chosen(Context context) {
        return context.getSharedPreferences("scancore_icon", Context.MODE_PRIVATE);
    }

    // The one chosen, also while it waits.
    public static String current(Context context) {
        String waiting = chosen(context).getString("key", "");
        return waiting.isEmpty() ? now(context) : waiting;
    }

    private static String now(Context context) {
        try {
            for (ActivityInfo alias : aliases(context))
                if (on(context.getPackageManager(), alias)) return key(alias);
        } catch (Exception e) {
            // Not known: the one it is installed with.
        }
        return "black";
    }

    public static boolean use(Context context, String key) {
        try {
            for (ActivityInfo alias : aliases(context))
                if (key(alias).equals(key)) {
                    chosen(context).edit().putString("key", key.equals(now(context)) ? "" : key).commit();
                    return true;
                }
        } catch (Exception e) {
            // As it was.
        }
        return false;
    }

    // The reader has left: the chosen one goes on the home screen.
    static void left(Context context) {
        String key = chosen(context).getString("key", "");
        if (key.isEmpty()) return;
        chosen(context).edit().remove("key").commit();
        put(context, key);
    }

    // The new one goes on before the others go off, so there is always one.
    private static void put(Context context, String key) {
        try {
            PackageManager packages = context.getPackageManager();
            ActivityInfo chosen = null;
            List<ActivityInfo> off = new ArrayList<>();
            for (ActivityInfo alias : aliases(context)) {
                if (key(alias).equals(key)) chosen = alias;
                else if (on(packages, alias)) off.add(alias);
            }
            if (chosen == null) return;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                // As one change: home screens swap it in its place.
                List<PackageManager.ComponentEnabledSetting> all = new ArrayList<>();
                all.add(new PackageManager.ComponentEnabledSetting(name(chosen), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP));
                for (ActivityInfo alias : off)
                    all.add(new PackageManager.ComponentEnabledSetting(name(alias), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP));
                packages.setComponentEnabledSettings(all);
            } else {
                packages.setComponentEnabledSetting(name(chosen), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP);
                for (ActivityInfo alias : off)
                    packages.setComponentEnabledSetting(name(alias), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
            }
        } catch (Exception e) {
            // The icon stays as it was.
        }
    }

    private static ComponentName name(ActivityInfo alias) {
        return new ComponentName(alias.packageName, alias.name);
    }
}
