package com.mediumdev.scancore;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.os.Binder;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.IInterface;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.SystemClock;

// The status on Discord (src/app/Presence.cpp), told to the Discord app on
// this phone. It takes the messages the one on a computer does, through a
// service of its own (since August 2026) instead of a socket: one call opens
// the line for an application, one sends a message, one closes it, and
// Discord answers through a callback. No sign-in, nothing over the network.
public final class DiscordLink {
    private DiscordLink() {}

    // A message of Discord's, or (null) that the line is gone.
    static native void nativeSaid(String message);

    private static final String[] APPS = {"com.discord", "com.discord.canary", "com.discord.ptb"};
    private static final String SERVICE = "com.discord.socialsdk.rpc.IDiscordRpcService";
    private static final String LINE = "com.discord.socialsdk.rpc.IDiscordRpcConnection";
    private static final String CALLBACK = "com.discord.socialsdk.rpc.IDiscordRpcCallback";
    private static final int FIRST = IBinder.FIRST_CALL_TRANSACTION;
    private static final int SECOND = FIRST + 1;

    // On a thread of its own: Discord may be asleep, and a call waits for it.
    private static Handler own;
    private static Line line;

    private static synchronized void run(Runnable work) {
        if (own == null) {
            final HandlerThread thread = new HandlerThread("discord");
            thread.start();
            own = new Handler(thread.getLooper());
        }
        own.post(work);
    }

    // Whether a Discord app is on this phone.
    public static boolean installed(Context context) {
        for (String app : APPS) {
            try {
                context.getPackageManager().getPackageInfo(app, 0);
                return true;
            } catch (PackageManager.NameNotFoundException e) {
                // The next one.
            }
        }
        return false;
    }

    public static void open(final Context context, final long application) {
        run(() -> {
            // (One given up meanwhile.)
            if (line != null) line.end(false);
            line = new Line(context.getApplicationContext(), application);
            line.open();
        });
    }

    public static void send(final String message) {
        run(() -> {
            if (line != null) line.send(message);
        });
    }

    // Discord takes the status off with it.
    public static void close() {
        run(() -> {
            if (line != null) line.end(false);
        });
    }

    // The same in a while (0: not after all). An alarm, since Android stops the
    // clocks of an app soon after it left the screen.
    public static void closeLater(Context context, long milliseconds) {
        final AlarmManager alarms = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
        final PendingIntent off = PendingIntent.getBroadcast(context, 0, new Intent(context, Off.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        alarms.cancel(off);
        if (milliseconds > 0)
            alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, SystemClock.elapsedRealtime() + milliseconds, off);
    }

    public static final class Off extends BroadcastReceiver {
        @Override
        public void onReceive(Context context, Intent intent) {
            // (Only that line is let go of, and SCANCORE hears of it.)
            run(() -> {
                if (line != null) line.end(true);
            });
        }
    }

    private interface Written {
        void into(Parcel data);
    }

    private static IBinder call(IBinder to, String name, int code, Written written, boolean answer) throws RemoteException {
        final Parcel data = Parcel.obtain(), reply = Parcel.obtain();
        try {
            data.writeInterfaceToken(name);
            if (written != null) written.into(data);
            if (!to.transact(code, data, reply, 0)) throw new RemoteException("not known there");
            reply.readException();
            return answer ? reply.readStrongBinder() : null;
        } finally {
            data.recycle();
            reply.recycle();
        }
    }

    private static final class Line implements ServiceConnection {
        private final Context context;
        private final long application;
        private int discord = -1;
        private boolean bound;
        private IBinder there;

        Line(Context context, long application) {
            this.context = context;
            this.application = application;
        }

        void open() {
            for (String app : APPS) {
                final Intent intent = new Intent(SERVICE).setPackage(app);
                final ResolveInfo found = context.getPackageManager().resolveService(intent, 0);
                if (found == null || found.serviceInfo == null || !found.serviceInfo.exported) continue;
                discord = found.serviceInfo.applicationInfo.uid;
                intent.setComponent(new ComponentName(found.serviceInfo.packageName, found.serviceInfo.name));
                try {
                    // (To be let go of also when it says no.)
                    bound = true;
                    if (context.bindService(intent, this, Context.BIND_AUTO_CREATE)) return;
                } catch (SecurityException e) {
                    // The next one.
                }
                letGo();
            }
            end(true);
        }

        void send(String message) {
            if (there == null) return;
            try {
                call(there, LINE, FIRST, data -> data.writeString(message), false);
            } catch (RemoteException | RuntimeException e) {
                end(true);
            }
        }

        // `tell`: SCANCORE did not ask for it.
        void end(boolean tell) {
            if (line != this) return;
            line = null;
            if (there != null) {
                try {
                    call(there, LINE, SECOND, null, false);
                } catch (RemoteException | RuntimeException e) {
                    // It is gone already.
                }
                there = null;
            }
            letGo();
            if (tell) nativeSaid(null);
        }

        private void letGo() {
            if (!bound) return;
            bound = false;
            try {
                context.unbindService(this);
            } catch (IllegalArgumentException e) {
                // It was never there.
            }
        }

        @Override
        public void onServiceConnected(ComponentName name, IBinder service) {
            run(() -> connected(service));
        }

        private void connected(IBinder service) {
            if (line != this) return;
            try {
                final Answers answers = new Answers(this, discord);
                there = call(service, SERVICE, FIRST, data -> {
                    data.writeLong(application);
                    data.writeString("1");
                    data.writeStrongBinder(answers);
                }, true);
            } catch (RemoteException | RuntimeException e) {
                there = null;
            }
            if (there == null) end(true);
        }

        @Override
        public void onServiceDisconnected(ComponentName name) {
            run(() -> end(true));
        }

        @Override
        public void onBindingDied(ComponentName name) {
            run(() -> end(true));
        }

        @Override
        public void onNullBinding(ComponentName name) {
            run(() -> end(true));
        }
    }

    // What Discord calls: a message (1), or that it closed the line (2).
    private static final class Answers extends Binder implements IInterface {
        private final Line mine;
        private final int discord;

        Answers(Line mine, int discord) {
            this.mine = mine;
            this.discord = discord;
            attachInterface(this, CALLBACK);
        }

        @Override
        public IBinder asBinder() {
            return this;
        }

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code != FIRST && code != SECOND) return super.onTransact(code, data, reply, flags);
            if (Binder.getCallingUid() != discord) throw new SecurityException("not Discord");
            data.enforceInterface(CALLBACK);
            final String message = code == FIRST ? data.readString() : null;
            run(() -> {
                if (line != mine) return;
                if (code == SECOND) mine.end(true);
                else if (message != null) nativeSaid(message);
            });
            if (reply != null) reply.writeNoException();
            return true;
        }
    }
}
