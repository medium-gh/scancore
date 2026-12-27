// The desktop host for iPhone and iPad, where it runs inside the app with a
// Java made for that (tools/ios/extensions): no java.desktop, no libraries
// compiled for another system. The classes here stand before host/compat's of
// the same name on the class path; hostJars collects everything the app takes
// along.
plugins {
    `java-library`
}

// The plugin runtimes' tasks are used below.
evaluationDependsOn(":cloudstream")
evaluationDependsOn(":echo")

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

// The modules that Java has (tools/ios/extensions/java/source.sh).
val phoneModules = "java.base,java.logging,java.sql,java.transaction.xa,java.xml,jdk.charsets,jdk.localedata,jdk.unsupported,jdk.zipfs"

configurations.runtimeClasspath {
    // The browser, and what pictures and Zstd have instead.
    exclude(group = "org.jetbrains.intellij.deps.jcef")
    exclude(group = "com.twelvemonkeys.imageio")
    exclude(group = "com.twelvemonkeys.common")
    exclude(group = "com.github.usefulness")
    exclude(group = "com.squareup.zstd")
    exclude(module = "okhttp-zstd")
}

dependencies {
    compileOnly(project(":compat"))
    compileOnly(libs.okhttp.core)
    implementation(libs.aircompressor)
    runtimeOnly(project(":desktop"))
}

tasks.withType<JavaCompile>().configureEach {
    options.encoding = "UTF-8"
    options.compilerArgs.addAll(listOf("--limit-modules", phoneModules, "-Xlint:-options"))
}

// A library without the parts the phone has no use for.
fun trimmed(library: String, what: CopySpec.() -> Unit) = tasks.register<Jar>("trimmed-$library") {
    dependsOn(configurations.runtimeClasspath)
    from(configurations.runtimeClasspath.map { files -> files.filter { it.name.startsWith(library) }.map { zipTree(it) } }) {
        exclude("META-INF/MANIFEST.MF")
        what()
    }
    archiveFileName.set("$library.jar")
    destinationDirectory.set(layout.buildDirectory.dir("trimmed"))
}

val trimmedJars =
    listOf(
        // The engine and the database are frameworks (tools/ios/extensions/quickjs.sh, sqlite.sh).
        trimmed("quickjs-jvm") { exclude("jni/**") },
        trimmed("sqlite-jdbc") { exclude("org/sqlite/native/**") },
        // Android's own pictures, layouts and texts.
        trimmed("android") { include("**/*.class") },
        // How to sort, break and rewrite text in every language.
        trimmed("icu4j") { exclude("**/icudata/coll/**", "**/icudata/brkitr/**", "**/icudata/translit/**") },
    )

val hostJars by tasks.registering(Sync::class) {
    into("jars") {
        // Named so that it stands before the others, which are sorted.
        from(tasks.jar) { rename { "0-ios.jar" } }
        from(configurations.runtimeClasspath) { exclude("quickjs-jvm*.jar", "sqlite-jdbc-*.jar", "android.jar", "icu4j-*.jar") }
        from(trimmedJars)
    }
    // CloudStream's and Echo's runtimes, beside the host's jars as on computers.
    into("cloudstream") { from(project(":cloudstream").tasks.named("runtimeJars")) }
    into("echo") { from(project(":echo").tasks.named("runtimeJars")) }
    into(layout.buildDirectory.dir("host"))
    duplicatesStrategy = DuplicatesStrategy.FAIL
}
