package com.mediumdev.scancore;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.media.AudioAttributes;
import android.media.AudioFocusRequest;
import android.media.AudioManager;
import android.os.Handler;
import android.os.Looper;

// Songs, episodes and the reading voice among the phone's other sounds
// (src/app/SoundFocus.cpp): they wait for a call or an alarm, stop for
// another app that plays, and pause when headphones are pulled out, a
// Bluetooth speaker goes or a TV is switched off. Lowering them under a
// short notice is left to Android, which does it by itself.
public final class Sound {
    private static AudioFocusRequest held;
    private static BroadcastReceiver unplugged;

    private Sound() {}

    // 0: another app plays from now on, 1: for a moment, 2: ours again,
    // 3: the headphones are gone, or a TV is off or shows something else.
    static native void nativeTaken(int what);

    // SCANCORE left on a TV, where nothing outside it could stop a song.
    static synchronized void left() {
        if (unplugged != null) nativeTaken(3);
    }

    public static synchronized void want(Context context, boolean on) {
        final Context app = context.getApplicationContext();
        final AudioManager audio = (AudioManager) app.getSystemService(Context.AUDIO_SERVICE);
        if (audio == null) return;
        try {
            if (!on) {
                if (held != null) audio.abandonAudioFocusRequest(held);
                held = null;
                if (unplugged != null) app.unregisterReceiver(unplugged);
                unplugged = null;
                return;
            }
            if (unplugged == null) {
                unplugged = new BroadcastReceiver() {
                    @Override public void onReceive(Context c, Intent intent) { nativeTaken(3); }
                };
                final IntentFilter when = new IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY);
                // A TV switched off: Android itself goes on for a while.
                if (Screen.isTv(app)) when.addAction(Intent.ACTION_SCREEN_OFF);
                app.registerReceiver(unplugged, when);
            }
            if (held != null) return;
            held = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(new AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build())
                .setOnAudioFocusChangeListener(Sound::changed, new Handler(Looper.getMainLooper()))
                .build();
            if (audio.requestAudioFocus(held) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) held = null;
        } catch (RuntimeException e) {
            // Without it songs play on as they did.
            held = null;
        }
    }

    private static void changed(int change) {
        if (change == AudioManager.AUDIOFOCUS_LOSS) {
            synchronized (Sound.class) { held = null; }
            nativeTaken(0);
        } else if (change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT) {
            nativeTaken(1);
        } else if (change == AudioManager.AUDIOFOCUS_GAIN) {
            nativeTaken(2);
        }
    }
}
