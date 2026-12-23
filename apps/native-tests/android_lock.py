"""Run on the disposable portrait phone emulator with rotation initially free."""
from android_catalog import adb, screen, tap, key, package
from android_stream import capture
import time


def check_locked():
    ui = screen("解锁")
    assert not {"‹  返回", "播放", "暂停", "字幕", "锁定", "+10 秒", "1×"}.intersection(ui)


def exercise():
    assert adb("shell", "wm", "user-rotation").strip() == "free"
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")
    ui = screen("在线影视库    ›")
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    original = screen("锁定", "播放", "‹  返回", "+10 秒")
    clock = next(label for label in original if "/ 00:24" in label)
    tap(original, "锁定")
    check_locked()
    tap(original, "‹  返回")
    tap(original, "+10 秒")
    tap(original, "播放")
    check_locked()
    try:
        adb("shell", "wm", "user-rotation", "lock", "1")
        time.sleep(1)
        check_locked()
        capture("locked-landscape22")
        key(4)
        ui = screen("播放", "锁定", clock)
        capture("unlocked-landscape22")
        tap(ui, "锁定")
        tap(screen("解锁"), "解锁")
        screen("播放", clock)
    finally:
        adb("shell", "wm", "user-rotation", "free")
    key(4)
    screen("在线影视库    ›")
    print("Lock, accidental touches, rotation, Back, on-screen unlock and paused time passed")


if __name__ == "__main__":
    exercise()
