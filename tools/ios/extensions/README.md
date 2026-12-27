# Extensions on iPhone and iPad

SCANCORE's extensions are written for Android and run in Java. On computers
the app starts the extension host (`host/`) as a program of its own and the
two exchange one JSON object per line. An iPhone app may not start programs,
so there Java is part of the app and runs the same host inside it, with the
same lines. The app stays one process, which every sideloading tool can sign.

| Folder | What it is |
| --- | --- |
| `java/` | Builds Java from [OpenJDK's project for phones](https://github.com/openjdk/mobile): the interpreter only, since iOS runs no code made at run time, with the modules the host needs |
| `Runner/` | The framework that starts Java with the host and passes lines both ways. `Pictures.c` gives Java the system's pictures and text, `Pages.m` the system's browser for extensions that open web pages (`host/desktop/…/AppPage.kt`). `src/extensions/AppleHost.cpp` opens it, `host/desktop/…/Embedded.kt` is the other end |
| `quickjs.sh`, `sqlite.sh` | The JavaScript engine and the database that the host has as libraries for computers |
| `host/`, `check/` | The checks: the host in a computer's Java, pictures and text on a Mac, and everything together in the simulator (`check/app`) |

What the host has in place of java.desktop and of libraries that only computers
have is in `host/ios` (Gradle project `:ios`).

`.github/workflows/ios-extensions.yml` builds and checks it all on GitHub's
Macs, and `ios.yml` puts it into the IPA (`pack.sh`).

Java starts with the first call to an extension, takes a quarter of the memory
the app may still have, and gives back what it does not need once nothing was
asked for a while. It cannot be ended or started again while the app runs.

## Licences

Java's virtual machine is under the GPL version 2, without "or later", and
SCANCORE under version 3 or later: see "Java on iPhone and iPad" in
[NOTICE.md](../../../NOTICE.md). `Runner/` is under GPL-2.0-or-later. The
licences of Java and libffi are in `Java.framework/lib/legal`.
