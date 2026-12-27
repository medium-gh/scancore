# Extensions on iPhone and iPad

SCANCORE's extensions are written for Android and run in Java. On computers
the app starts the extension host (`host/`) as a program of its own and the
two exchange one JSON object per line. An iPhone app may not start programs,
but since iOS 26 it may start an app extension of its own as a separate
process (ExtensionKit). Here is what makes that work: the same host, in such a
helper.

| Folder | What it is |
| --- | --- |
| `java/` | Builds Java from [OpenJDK's project for phones](https://github.com/openjdk/mobile): the interpreter only, since iOS runs no code made at run time, with the five modules the host needs |
| `Helper/` | The helper process. Starts Java with the host, passes lines both ways, keeps the extensions' files. `Pictures.c` gives Java the system's pictures and text |
| `Link/` | The framework the app finds and starts the helper through. `src/extensions/AppleHost.cpp` opens it on iOS 26 and later, where it is there |
| `Carrier/` | An app that only carries the two, so that Xcode builds them. In the simulator it runs the checks |
| `host/`, `check/` | The checks: the host in a computer's Java, pictures and text on a Mac, and everything together in the simulator |

What the host has in place of java.desktop and of libraries that only computers
have is in `host/ios` (Gradle project `:ios`).

`.github/workflows/ios-extensions.yml` builds and checks it all, on GitHub's
Macs; `ios.yml` puts it into a second IPA (`pack.sh`). The normal IPA stays as
it was, for two reasons: the helper needs iOS 26, and not every sideloading
tool can sign an app with a helper of this kind yet. A tool that gives the app
another id has to rename the helper's extension point too, on both sides
(`Extensions/*.appexpt` in the app, `EXExtensionPointIdentifier` in the
helper), or iOS does not let the app start it.

Not there: the browser some sources read pages with, and SQLite.

## Licences

Java's virtual machine is under the GPL version 2, without "or later", and the
app is under version 3. They are kept apart like on computers: Java and the
helper's own code (GPL-2.0-or-later) are one program, the app another, and only
lines of text go between them. The licences of Java and libffi are in
`Java.framework/lib/legal`.
