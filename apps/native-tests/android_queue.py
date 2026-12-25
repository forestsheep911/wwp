"""Run on a fresh disposable phone emulator with the three built-in samples."""
from android_catalog import adb, screen, tap, key, package
from android_stream import capture
import re
import time


def paused(index, title, speed="1×"):
    time.sleep(2)
    key(62)
    time.sleep(.6)
    ui = screen("播放", f"列表 {index}/3", speed)
    stamp = next(label for label in ui if label.startswith(title) and "/ 00:24" in label)
    print(stamp)
    return int(re.search(r"00:(\d+)", stamp)[1])


def exercise():
    assert adb("shell", "wm", "user-rotation").strip() == "free"
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")
    tap(screen("▶  立即播放"), "▶  立即播放")
    assert paused(1, "日落之前") < 10
    key(22)
    tap(screen("锁定"), "锁定")
    key(42)
    key(40)
    assert "列表 1/3" not in screen("解锁")
    key(4)
    key(72)  # right bracket
    ui = screen("列表 1/3", "1.25×")
    capture("queue-player24")
    tap(ui, "列表 1/3")
    screen("播放列表", "播完自动播放下一部", "极夜之湖")
    capture("queue24")
    try:
        adb("shell", "wm", "user-rotation", "lock", "1")
        time.sleep(1)
        ui = screen("极夜之湖", "播完自动播放下一部")
        capture("queue-landscape24")
        tap(ui, "极夜之湖")
        assert paused(2, "极夜之湖", "1.25×") < 10
        key(44)
        assert paused(1, "日落之前", "1.25×") >= 10
    finally:
        adb("shell", "wm", "user-rotation", "free")
    time.sleep(1)
    key(7)  # normal speed
    key(40)  # L
    ui = screen("播完自动播放下一部", "极夜之湖")
    tap(ui, "播完自动播放下一部")
    tap(ui, "极夜之湖")
    time.sleep(2)
    key(22)
    key(22)
    assert paused(3, "双环星") < 10
    key(62)
    key(22)
    key(22)
    time.sleep(4)
    ui = screen("在线影视库    ›")
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(22)
    key(22)
    time.sleep(4)
    screen("播放", "列表 1/3")
    key(4)
    screen("在线影视库    ›")
    check_recent()
    print("Queue isolation by position, lock, landscape selection, speed, resume, auto advance, end and reset passed")


def check_recent():
    tap(screen("继续观看"), "继续观看")
    ui = screen("日落之前", "清除观看进度")
    assert "双环星" not in ui and "极夜之湖" not in ui
    tap(ui, next(label for label in ui if label.startswith("▶  继续观看")))
    time.sleep(2)
    key(62)
    key(42)
    ui = screen("播放", "锁定")
    assert not any(label.startswith("列表 ") for label in ui)
    assert any(label.startswith("日落之前") for label in ui)
    key(4)
    screen("在线影视库    ›")
    print("Single unfinished title has no queue or next shortcut")


if __name__ == "__main__":
    exercise()
