package com.mediumdev.scancore;

import org.qtproject.qt.android.bindings.QtService;

// SCANCORE without a window, for a transfer whose SCANCORE was swiped away:
// Qt runs main() here with --downloads (AndroidManifest.xml), in a process of
// its own. It goes on with the queue and ends when nothing is left.
public class DownloadRunner extends QtService {
    static boolean here;

    @Override
    public void onCreate() {
        here = true;
        super.onCreate();
    }
}
