"""Run WWP shortcut cases on a dedicated iOS simulator, one boot per test."""
import argparse
import json
from pathlib import Path
import platform
import subprocess

ROOT = Path(__file__).resolve().parents[2]
CASES = ("testPlaybackKeys", "testTapEndAuto", "testTapEndManual", "testRepeatKeyboard", "testMergedBoundaryKeys", "testSingleMergedPickerKeys")


def simctl(*args, timeout=60):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("udid", help="Dedicated iPhone or iPad simulator UUID")
    parser.add_argument("--restart", action="store_true", help="Permit restarting an already booted test simulator")
    parser.add_argument("--case", choices=CASES, action="append", dest="cases")
    args = parser.parse_args()
    if platform.system() != "Darwin":
        parser.error("Requires macOS and Xcode")
    devices = json.loads(simctl("list", "devices", "available", "-j"))["devices"]
    device = next((d for runtime, group in devices.items() if ".iOS-" in runtime
                   for d in group if d["udid"] == args.udid), None)
    if not device or device["state"] not in ("Booted", "Shutdown"):
        parser.error("Choose an available iOS simulator in a stable state")
    booted = device["state"] == "Booted"
    if booted and not args.restart:
        parser.error("Use --restart only for a dedicated test simulator")
    running = booted
    try:
        for case in args.cases or CASES:
            print("Fresh simulator boot for", case, flush=True)
            if running:
                simctl("shutdown", args.udid)
                running = False
            simctl("boot", args.udid)
            running = True
            simctl("bootstatus", args.udid, timeout=180)
            subprocess.run(["node", "--import", "tsx", "apps/apple/test-online.mjs",
                            "-destination", "platform=iOS Simulator,id=" + args.udid,
                            "-only-testing:WWPUITests/OnlineTests/" + case], cwd=ROOT, check=True)
    finally:
        if running and not booted:
            simctl("shutdown", args.udid)
        elif booted and not running:
            simctl("boot", args.udid)


if __name__ == "__main__":
    main()
