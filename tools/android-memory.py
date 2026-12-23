r"""Compare foreground PSS and tab presentation on a dedicated Android test device.

Requires adb. Start with empty, onboarded test profiles and a fixed start tab.
Pass --serial explicitly, with physical screen coordinates for the current
theme. This stops and relaunches the selected app without clearing its data.
--frames needs Android 12+, Perfetto FrameTimeline and pip install perfetto.
Screenshots and traces may contain profile data. Keep the output local.

Example at 850x1350, starting from SCANCORE Home
  python tools/android-memory.py --serial emulator-5592 --out build/home \
      --tabs 510,1155 110,1155 --loops 5 --frames --max-mib 143
"""

import argparse
import json
import math
from pathlib import Path
import re
import subprocess
import time

PACKAGES = {
    "scancore": "com.mediumdev.scancore",
    "mihon": "app.mihon",
}


def percentile(values, fraction):
    if not values:
        return None
    return round(sorted(values)[math.ceil(len(values) * fraction) - 1], 2)


def frame_report(trace, taps):
    from perfetto.trace_processor import TraceProcessor
    with TraceProcessor(trace=str(trace)) as tp:
        # Compose emits app slices, but Qt's SurfaceView can emit only
        # display frames. Compare the same display timeline on a quiet device.
        rows = list(tp.query("""
            select ts, ts + dur as present
            from actual_frame_timeline_slice
            where dur > 0 and layer_name is null
            order by present"""))
    results = []
    for tap in taps:
        start = tap["before_ns"]
        stop = tap["after_ns"] + 500_000_000
        window = [r for r in rows if start <= r.ts < stop]
        ends = sorted(set(r.present for r in window))
        gaps = [(b - a) / 1e6 for a, b in zip(ends, ends[1:])]
        results.append(dict(tap, frames=len(ends), gaps_ms=[round(g, 2) for g in gaps],
                            p95_ms=percentile(gaps, .95), worst_ms=percentile(gaps, 1),
                            first_display_ms=round((ends[0] - start) / 1e6, 2) if ends else None))
    if not results or any(r["frames"] < 2 for r in results):
        raise RuntimeError("Insufficient transition frames. Check tab targets, animations and trace duration.")
    return {"layer": "display", "switches": results}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--app", choices=PACKAGES, default="scancore")
    parser.add_argument("--tabs", nargs="+", default=[], help="Alternating x,y taps starting outside the selected tab")
    parser.add_argument("--loops", type=int, default=3)
    parser.add_argument("--settle", type=int, default=24)
    parser.add_argument("--frames", action="store_true")
    parser.add_argument("--max-gap-ms", type=float, help="Fail on a longer display gap within a tab switch")
    parser.add_argument("--max-mib", type=float, help="Fail above this settled PSS")
    parser.add_argument("--reference", type=Path, help="Same device and screen, previous result.json")
    parser.add_argument("--max-ratio", type=float, help="Fail above this PSS multiple of --reference")
    args = parser.parse_args()
    if args.max_ratio is not None and not args.reference:
        parser.error("--max-ratio needs --reference")
    if args.max_gap_ms is not None and not args.frames:
        parser.error("--max-gap-ms needs --frames")
    if args.frames and not args.tabs:
        parser.error("--frames needs --tabs")
    if args.loops < 1 or args.settle < 1 or any(not re.fullmatch(r"\d+,\d+", p) for p in args.tabs):
        parser.error("Use positive loops and settle time and x,y tap coordinates")
    out = args.out
    out.mkdir(parents=True, exist_ok=True)
    package = PACKAGES[args.app]

    def adb(*cmd, data=None):
        return subprocess.check_output(["adb", "-s", args.serial, *cmd], input=data, timeout=45)

    def shell(*cmd):
        return adb("shell", *cmd).decode().strip()

    def check():
        if package + "/" not in next((line for line in shell("dumpsys", "window").splitlines()
                                      if "mCurrentFocus=" in line), ""):
            raise RuntimeError("Target app lost focus. Stopping before any more taps.")
        if shell("pidof", package) != str(pid):
            raise RuntimeError("App restarted during measurement")

    def measure(label):
        check()
        raw = shell("dumpsys", "meminfo", str(pid))
        (out / (label + ".txt")).write_text(raw, encoding="utf8")
        pss = int(re.search(r"TOTAL PSS:\s+(\d+)", raw)[1]) / 1024
        (out / (label + ".png")).write_bytes(adb("exec-out", "screencap", "-p"))
        return round(pss, 2)

    package_info = shell("dumpsys", "package", package)
    abi = re.search(r"primaryCpuAbi=(\S+)", package_info)
    component = shell("cmd", "package", "resolve-activity", "--brief", package).splitlines()[-1]
    if not component.startswith(package + "/"):
        raise RuntimeError("No launcher activity for " + package)
    shell("am", "start", "-S", "-n", component)
    time.sleep(args.settle)
    pid = int(shell("pidof", package))
    result = {"package": package, "size": shell("wm", "size"), "density": shell("wm", "density"),
              "device_abi": shell("getprop", "ro.product.cpu.abi"),
              "package_abi": abi[1] if abi else None,
              "settle_seconds": args.settle, "settled_mib": measure("settled")}
    if args.frames:
        duration = 7 + 3 * len(args.tabs) * args.loops
        config = ('buffers: { size_kb: 16384 fill_policy: RING_BUFFER }\n'
                  'data_sources: { config { name: "android.surfaceflinger.frametimeline" } }\n'
                  f'duration_ms: {duration * 1000}\n')
        remote = f"/data/misc/perfetto-traces/scancore-tabs-{pid}.pftrace"
        adb("shell", "perfetto", "--txt", "-c", "-", "--background-wait", "-o", remote, data=config.encode())
        deadline = time.monotonic() + duration + 1
    taps = []
    if args.tabs:
        for i in range(args.loops):
            for j, point in enumerate(args.tabs):
                check()
                x, y = point.split(",")
                times = shell(f"cat /proc/uptime; input tap {x} {y}; cat /proc/uptime").splitlines()
                before, after = [int(float(line.split()[0]) * 1e9) for line in times]
                taps.append(dict(point=point, before_ns=before, after_ns=after))
                time.sleep(1.1)
                if i == 0:
                    (out / f"tab-{j}.png").write_bytes(adb("exec-out", "screencap", "-p"))
        result["after_mib"] = measure("after")
    if args.frames:
        # Keep the raw observation even when the trace ends prematurely.
        (out / "taps.json").write_text(json.dumps(taps, indent=2), encoding="utf8")
        time.sleep(max(0, deadline - time.monotonic()))
        trace = out / "tabs.pftrace"
        adb("pull", remote, str(trace))
        shell("rm", "-f", remote)
        result.update(frame_report(trace, taps))
    if args.reference:
        ref = json.loads(args.reference.read_text(encoding="utf8"))
        for key in ("size", "density", "settle_seconds"):
            if result[key] != ref[key]:
                parser.error("Reference differs in " + key)
        result["ratio"] = result["settled_mib"] / ref["settled_mib"]
    (out / "result.json").write_text(json.dumps(result, indent=2), encoding="utf8")
    print({k: v for k, v in result.items() if k != "switches"})
    if args.max_gap_ms is not None and any(r["worst_ms"] > args.max_gap_ms for r in result["switches"]):
        raise SystemExit("Display gap budget exceeded")
    if args.max_mib is not None and result["settled_mib"] > args.max_mib:
        raise SystemExit("PSS budget exceeded")
    if args.max_ratio is not None and result["ratio"] > args.max_ratio:
        raise SystemExit("Relative PSS budget exceeded")


if __name__ == "__main__":
    main()

