// SCANCORE's extension host: runs Mihon (and, later, Aniyomi) extensions
// for the app. Built by CMake (target scancore_host) or on its own with
// ./gradlew build.
rootProject.name = "scancore-host"

pluginManagement {
    repositories {
        // The Android Gradle plugin straight from Google, not looked for
        // (and missed when a repository hiccups) on the plugin portal.
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        gradlePluginPortal()
        mavenCentral()
    }
}

dependencyResolutionManagement {
    repositories {
        mavenCentral()
        google()
        // Only for QuickJS on Android (the fork Mihon uses).
        maven("https://jitpack.io") {
            content {
                includeGroup("com.github.zhanghai.quickjs-java")
                // NiceHttp, CloudStream's HTTP library.
                includeGroup("com.github.Blatzar")
            }
        }
        // JetBrains' JCEF (the web view extensions open on computers, as in
        // Suwayomi); its native part comes with JetBrains Runtime, downloaded
        // on first use.
        maven("https://packages.jetbrains.team/maven/p/ij/intellij-dependencies") {
            content { includeGroup("org.jetbrains.intellij.deps.jcef") }
        }
    }
}

include(":api", ":compat", ":core", ":cloudstream", ":echo", ":desktop", ":ios", ":testext")

// The Android host (an AAR for the app's APK) needs an Android SDK.
val androidSdk =
    listOfNotNull(System.getenv("ANDROID_SDK_ROOT"), System.getenv("ANDROID_HOME"), System.getProperty("user.home") + "/Android/Sdk")
        .map(::File)
        .firstOrNull { File(it, "platforms").isDirectory }
if (androidSdk != null) {
    include(":android")
    if (!File(rootDir, "local.properties").exists()) File(rootDir, "local.properties").writeText("sdk.dir=${androidSdk.path.replace("\\", "/")}\n")
}
