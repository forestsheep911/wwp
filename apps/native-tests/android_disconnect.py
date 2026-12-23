"""Exercise the player receiver on an isolated fixture emulator."""
import time

from android_catalog import adb, key, package, screen, tap
from android_library_marks import launch
from android_time import position


def disconnect():
    adb("shell", "am", "broadcast", "-a", package + ".DISCONNECT", "-p", package)


def exercise():
    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(3)
    adb("shell", "input", "keycombination", "113", "38")
    screen("跳到指定时间 · 00:24", "关闭")
    disconnect()
    tap(screen("关闭"), "关闭")
    stopped = position()
    assert 0 < stopped < 20, stopped
    time.sleep(2)
    assert position() == stopped
    print("No automatic resume after panel dismissal", stopped)
    key(62)
    time.sleep(1)
    adb("shell", "input", "keycombination", "113", "38")
    tap(screen("跳到指定时间 · 00:24", "关闭"), "关闭")
    time.sleep(3)
    disconnect()
    advanced = position()
    assert advanced >= stopped + 3, (stopped, advanced)
    time.sleep(2)
    assert position() == advanced
    print("Normal panel resume and second disconnect", advanced)
    key(4)
    screen("全部")
    disconnect()
    screen("全部")


if __name__ == "__main__":
    exercise()
