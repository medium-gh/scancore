package android.app;

import java.lang.management.ManagementFactory;

/**
 * SCANCORE: ActivityManager for the desktop host, enough for extensions that
 * size their work to the device (memory and the low-RAM flag).
 */
public class ActivityManager {
    public static final ActivityManager INSTANCE = new ActivityManager();

    public static class MemoryInfo {
        public long availMem;
        public long totalMem;
        public long threshold;
        public boolean lowMemory;

        public MemoryInfo() {}
    }

    public void getMemoryInfo(MemoryInfo outInfo) {
        long total = 0;
        long free = 0;
        try {
            java.lang.management.OperatingSystemMXBean bean = ManagementFactory.getOperatingSystemMXBean();
            if (bean instanceof com.sun.management.OperatingSystemMXBean os) {
                total = os.getTotalMemorySize();
                free = os.getFreeMemorySize();
            }
        } catch (Throwable ignored) {
        }
        if (total <= 0) total = Runtime.getRuntime().maxMemory();
        if (free <= 0) free = Runtime.getRuntime().freeMemory();
        outInfo.totalMem = total;
        outInfo.availMem = free;
        outInfo.threshold = total / 10;
        outInfo.lowMemory = free < outInfo.threshold;
    }

    public boolean isLowRamDevice() {
        return false;
    }

    public int getMemoryClass() {
        return (int) Math.min(512, Runtime.getRuntime().maxMemory() / (1024 * 1024));
    }

    public int getLargeMemoryClass() {
        return getMemoryClass();
    }
}
