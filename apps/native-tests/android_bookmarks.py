"""Use the isolated fixture package on a disposable emulator, after android_queue or fresh."""
from android_catalog import adb, screen, tap, key, package
from android_stream import capture
import time


def start():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")
    ui = screen("在线影视库    ›")
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    key(21)
    key(21)
    time.sleep(.8)
    return screen("播放", "锁定", "书签", "日落之前    00:00 / 00:24")


def exercise():
    assert adb("shell", "wm", "user-rotation").strip() == "free"
    tap(start(), "锁定")
    key(30)  # B
    assert "书签" not in screen("解锁")
    key(4)
    tap(screen("书签"), "书签")
    tap(screen("这部影片还没有书签", "添加当前位置"), "添加当前位置")
    tap(screen("00:00", "添加当前位置"), "添加当前位置")
    tap(screen("已有书签 · 00:00", "关闭"), "关闭")
    screen("播放", "日落之前    00:00 / 00:24")
    key(22)
    screen("播放", "日落之前    00:10 / 00:24")
    key(30)
    time.sleep(2)
    tap(screen("播放", "书签"), "书签")
    ui = screen("00:00", "00:10", "时间书签")
    capture("bookmarks25")
    try:
        adb("shell", "wm", "user-rotation", "lock", "1")
        time.sleep(1)
        ui = screen("00:00", "00:10", "时间书签")
        capture("bookmarks-landscape25")
        tap(ui, "00:00")
        screen("播放", "日落之前    00:00 / 00:24")
        key(56)  # period
        screen("播放", "日落之前    00:10 / 00:24")
        key(55)  # comma
        screen("播放", "日落之前    00:00 / 00:24")
    finally:
        adb("shell", "wm", "user-rotation", "free")
    print("Touch lock, duplicate, horizontal panel, seek and keyboard checks passed")
    key(4)
    screen("在线影视库    ›")
    tap(start(), "书签")
    tap(screen("00:00", "00:10", "删除"), "删除")
    ui = screen("已删除 · 00:10", "00:00", "关闭")
    assert "00:10" not in ui
    tap(ui, "关闭")
    tap(screen("列表 1/3"), "列表 1/3")
    tap(screen("极夜之湖"), "极夜之湖")
    time.sleep(2)
    key(62)
    ui = screen("播放", "书签")
    assert any(label.startswith("极夜之湖    ") for label in ui)
    tap(ui, "书签")
    screen("这部影片还没有书签")
    key(4)
    screen("播放")
    key(4)
    screen("在线影视库    ›")
    print("Restart, delete and per-film isolation passed")


if __name__ == "__main__":
    exercise()
