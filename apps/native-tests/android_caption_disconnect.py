"""Run with WWPCaptionProbe67.vtt covering the full 24-second fixture film."""
import time

from android_catalog import adb, key, screen, tap
from android_captions import select_vtt
from android_disconnect import disconnect
from android_library_marks import launch
from android_time import position


def exercise():
    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    ui = screen("播放", "字幕")
    for case in ("normal", "cancel", "import"):
        # Rewind between cases so the player cannot finish while opening DocumentsUI.
        key(21)
        key(21)
        key(62)
        time.sleep(1)
        tap(ui, "字幕")
        tap(screen("从文件载入字幕…"), "从文件载入字幕…")
        time.sleep(1)
        focus = next((line for line in adb("shell", "dumpsys", "window").splitlines()
                      if "mCurrentFocus=" in line), "")
        assert ".documentsui" in focus.lower(), focus
        if case == "normal":
            key(4)
            time.sleep(3)
            key(62)
            resumed = position()
            assert 5 <= resumed < 22, resumed
            print("Normal cancel resumed playback", resumed)
            continue
        if case == "import":
            select_vtt(disconnect)
        else:
            disconnect()
            key(4)
        stopped = position()
        assert 0 < stopped < 22, stopped
        time.sleep(2)
        assert position() == stopped
        print("Paused after disconnect", case, stopped)
    key(62)
    time.sleep(2)
    key(62)
    assert position() > stopped
    key(4)
    screen("全部")


if __name__ == "__main__":
    exercise()
