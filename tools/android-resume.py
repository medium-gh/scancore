"""Check a populated SCANCORE screen across sleep/wake on a test emulator.

Requires adb and Pillow. Start on an unlocked, onboarded emulator with a
non-sensitive test profile. Set ANDROID_SERIAL and run with --cycles 50 for
the release check. Screenshots are kept locally for inspection.
"""

import argparse
import io
import json
import os
from pathlib import Path
import re
import subprocess
import time

from PIL import Image


PACKAGE = "com.mediumdev.scancore"


def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=30)


def shell(*args):
    return adb("shell", *args).decode().strip()


def capture(path):
    png = adb("exec-out", "screencap", "-p")
    path.write_bytes(png)
    with Image.open(io.BytesIO(png)) as screen:
        width, height = screen.size
        # Ignore system bars and app navigation, which survive a lost surface.
        content = screen.crop((0, height // 12, width, height * 7 // 8))
        counts = content.convert("L").histogram()
        return 1 - max(counts) / sum(counts)


def check_foreground():
    focus = next((line for line in shell("dumpsys", "window").splitlines()
                  if "mCurrentFocus=" in line), "")
    if PACKAGE not in focus:
        raise SystemExit("SCANCORE is no longer in the foreground")


def sample(path, cycle, pid, started, content):
    # Only store aggregate counters and allowlisted lifecycle events. Raw
    # logcat and dumpsys may include private URLs, paths or screen text.
    stats = shell("dumpsys", "gfxinfo", PACKAGE)
    counters = {}
    for line in stats.splitlines():
        match = re.fullmatch(r"\s*(Total frames rendered|Janky frames|\d+th percentile):\s*(\d+).*", line)
        if match:
            counters[match[1]] = int(match[2])
    mem = re.search(r"TOTAL PSS:\s*(\d+)", shell("dumpsys", "meminfo", PACKAGE))
    row = dict(cycle=cycle, pid=pid, visible_fraction=content,
               elapsed_seconds=round(time.monotonic() - started, 3),
               pss_kib=int(mem[1]) if mem else None, gfxinfo=counters)
    with (path / "samples.jsonl").open("a", encoding="utf-8") as out:
        print(json.dumps(row), file=out)
    lines = shell("logcat", "-d", "--pid=" + pid, "-t", "1500", "-v", "threadtime")
    events = re.findall(r"Android (?:surface|exposure|application) [\w:()]+ generation \d+", lines)
    (path / "lifecycle.txt").write_text("\n".join(events), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cycles", type=int, default=3)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--accessibility", action="store_true")
    parser.add_argument("--sleep-seconds", type=float, default=1)
    args = parser.parse_args()
    if args.cycles < 1 or args.sleep_seconds <= 0:
        parser.error("--cycles and --sleep-seconds must be positive")
    if not os.environ.get("ANDROID_SERIAL") or shell("getprop", "ro.kernel.qemu") != "1":
        parser.error("Set ANDROID_SERIAL to a test emulator")
    args.output.mkdir(parents=True, exist_ok=False)
    version = next(line.strip() for line in shell("dumpsys", "package", PACKAGE).splitlines()
                   if "versionName=" in line)
    pid = shell("pidof", PACKAGE)
    if not pid.isdigit():
        raise SystemExit("Start one SCANCORE process before running the check")
    metadata = dict(version=version, pid=pid, model=shell("getprop", "ro.product.model"),
                    sdk=shell("getprop", "ro.build.version.sdk"), accessibility=args.accessibility,
                    sleep_seconds=args.sleep_seconds, cycles=args.cycles)
    (args.output / "run.json").write_text(json.dumps(metadata, indent=2), encoding="utf-8")
    print(version, "Android", shell("getprop", "ro.build.version.release"), "PID", pid, flush=True)
    check_foreground()
    if capture(args.output / "before.png") < 0.005:
        raise SystemExit("Start on a populated screen")

    for cycle in range(1, args.cycles + 1):
        started = time.monotonic()
        inspection = None
        if args.accessibility:
            inspection = subprocess.Popen(["adb", "shell", "uiautomator", "dump", "/dev/null"],
                                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            time.sleep(0.7)
        try:
            shell("input", "keyevent", "KEYCODE_SLEEP")
            time.sleep(args.sleep_seconds)
        finally:
            shell("input", "keyevent", "KEYCODE_WAKEUP")
            shell("wm", "dismiss-keyguard")
        if inspection:
            try:
                result, _ = inspection.communicate(timeout=15)
                if inspection.returncode or b"dumped to" not in result:
                    raise SystemExit(f"Accessibility inspection incomplete during cycle {cycle}")
            finally:
                if inspection.poll() is None:
                    inspection.kill()
                    inspection.wait()
        time.sleep(2)
        if shell("pidof", PACKAGE) != pid:
            raise SystemExit(f"Process changed during cycle {cycle}")
        check_foreground()
        content = capture(args.output / f"wake-{cycle}.png")
        sample(args.output, cycle, pid, started, content)
        if content < 0.005:
            time.sleep(3)
            if capture(args.output / f"retry-{cycle}.png") < 0.005:
                raise SystemExit(f"Blank content after cycle {cycle}, PID {pid} still running")
        print(f"Cycle {cycle} passed", flush=True)


if __name__ == "__main__":
    main()
