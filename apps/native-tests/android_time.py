"""Time entry on a dedicated Android fixture emulator with the bundled short film."""
import re
import time
from android_catalog import adb, key, screen, tap
from android_library_marks import launch
from android_stream import capture


def position():
    ui = screen("播放", "跳转")
    return next(int(m[1]) for label in ui if (m := re.search(r"00:(\d+) / 00:24", label)))


def open_time():
    tap(screen("跳转"), "跳转")
    return screen("跳到指定时间 · 00:24", "关闭", "跳转")


def exercise():
    assert adb("shell", "wm", "user-rotation").strip() == "free"
    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    initial = position()
    open_time()
    adb("shell", "input", "text", "00:24")
    tap(screen("00:24", "跳转"), "跳转")
    tap(screen("关闭", "请检查格式，时间须早于片尾"), "关闭")
    assert position() == initial
    print("Out of bounds rejected and cancelled at", initial)
    try:
        adb("shell", "wm", "user-rotation", "lock", "1")
        time.sleep(1)
        open_time()
        adb("shell", "input", "text", "0:12")
        screen("0:12")
        capture("jump52-landscape")
        key(66)
        assert position() == 12
        print("Landscape paused jump to 12 passed")
    finally:
        adb("shell", "wm", "user-rotation", "free")
    time.sleep(1)
    key(62)
    adb("shell", "input", "keycombination", "113", "38")
    screen("跳到指定时间 · 00:24", "关闭")
    adb("shell", "input", "text", "3")
    tap(screen("3", "跳转"), "跳转")
    time.sleep(2)
    key(62)
    after = position()
    assert 4 <= after < 10, after
    print("Playing jump resumed at", after)
    key(4)


if __name__ == "__main__":
    exercise()
