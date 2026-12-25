"""Run iOS simulator gesture interruption checks on a dedicated booted simulator."""
import os
from pathlib import Path
import subprocess
import sys
import time
from uuid import UUID


def main():
    hold_only = sys.argv[2:] == ["--hold-only"]
    if sys.platform != "darwin" or (len(sys.argv) != 2 and not hold_only):
        raise SystemExit("Requires macOS and Xcode. Pass a booted simulator UUID.")
    device = str(UUID(sys.argv[1])).upper()
    root = Path(__file__).resolve().parents[2]
    tests = ["testInterruptedHold"]
    if not hold_only:
        tests += ["testInterruptedBrightness", "testInterruptedScrub", "testInterruptedSeek",
                  "testInterruptedVolume", "testVideoSwipes"]
    for test in tests:
        run_test(root, device, test)
    print(f"PASS: {len(tests)} online gesture checks")


def run_test(root, device, test):
    command = ["node", "--import", "tsx", "apps/apple/test-online.mjs",
               "-destination", f"platform=iOS Simulator,id={device}",
               f"-only-testing:WWPUITests/OnlineTests/{test}"]
    interruptions = 0
    passed = False
    with subprocess.Popen(command, cwd=root, env=dict(os.environ, TEST_RUNNER_WWP_INTERRUPT="1"),
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as build:
        try:
            for line in build.stdout:
                print(line, end="", flush=True)
                if line.strip() == "WWP holding swipe":
                    # Five-second press. Allow the initial movement to finish before switching apps.
                    time.sleep(1.5)
                    if test == "testInterruptedHold" and os.environ.get("WWP_CAPTURE_HOLD") == "1":
                        capture = root / ".local-data/apple" / f"hold-{device}.png"
                        subprocess.run(["xcrun", "simctl", "io", device, "screenshot", str(capture)],
                                       check=True, timeout=5)
                    subprocess.run(["xcrun", "simctl", "launch", device, "com.apple.Preferences"],
                                   check=True, timeout=10)
                    interruptions += 1
                if f"OnlineTests {test}]' passed" in line:
                    passed = True
        finally:
            if build.poll() is None and sys.exc_info()[0] is not None:
                build.terminate()
                try:
                    build.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    build.kill()
    expected = {"testInterruptedScrub": 2, "testVideoSwipes": 0}.get(test, 1)
    if build.returncode or interruptions != expected or not passed:
        raise SystemExit(f"{test} failed: {interruptions} switches, passed={passed}")
    print(f"PASS: {test}", flush=True)


if __name__ == "__main__":
    main()
