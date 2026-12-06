package com.lagradost.cloudstream3.plugins

import android.content.Context
import android.content.res.Resources

// SCANCORE: CloudStream's Android plugin class, which most plugins extend.
// Settings screens (openSettings) are Android views, which SCANCORE does not
// show; resources are not loaded.
abstract class Plugin : BasePlugin() {
    companion object {
        // Compose's unstable class flag in the upstream Android build. Plugins
        // compiled against it may read the field directly in their initializer.
        @JvmField
        val `$stable`: Int = 8
    }

    /**
     * Called when your Plugin is loaded
     * @param context Context
     */
    @Throws(Throwable::class)
    open fun load(context: Context) {
        // If not overridden by an extension then try the cross-platform load()
        load()
    }

    /**
     * This will contain your resources if you specified requiresResources in gradle
     */
    var resources: Resources? = null

    /**
     * This will add a button in the settings allowing you to add custom settings
     */
    var openSettings: ((context: Context) -> Unit)? = null
}
