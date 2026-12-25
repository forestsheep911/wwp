"""Check display wake ownership on an isolated Android fixture emulator."""
import time
from android_catalog import adb, key, package, tap
from android_library_marks import launch


def check(expected, stage, timeout=4):
    deadline = time.monotonic() + timeout
    while True:
        lines = adb("shell", "dumpsys", "window").splitlines()
        holders = [line for line in lines if "mHoldScreenWindow=" in line]
        assert holders, "Window manager did not report screen ownership"
        if any(package + "/" in line for line in holders) == expected:
            print(stage, "keeping display awake" if expected else "released")
            return
        assert time.monotonic() < deadline, stage
        time.sleep(.3)


if __name__ == "__main__":
    ui = launch()
    check(False, "library")
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    check(True, "playing")
    key(62)
    check(False, "paused")
    key(62)
    check(True, "resumed")
    key(4)
    check(False, "exit")
    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    check(True, "reopened")
    check(False, "finished", timeout=32)
