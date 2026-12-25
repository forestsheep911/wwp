"""Use a fresh fixture and WWP-Subtitle-Demo.mp4 in the dedicated emulator's Downloads."""
import time
import xml.etree.ElementTree as ET

from android_catalog import adb, key, screen, tap
from android_library_marks import launch, paused
from android_stream import capture, switch_subtitles

title = "WWP-Subtitle-Demo.mp4"


def pick():
    tap(launch(), "添加影片")
    for _ in range(5):
        dump = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        if "</hierarchy>" not in dump:
            continue
        xml = dump[dump.index("<?xml"):dump.index("</hierarchy>") + len("</hierarchy>")]
        for node in ET.fromstring(xml).iter("node"):
            if node.get("package", "").endswith(".documentsui") and node.get("text") == title:
                tap({title: node.get("bounds")}, title)
                return screen(title, "从片库移除")
    raise AssertionError("Expected the bilingual demo in the document picker")


def play(ui):
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    paused(title)


def exercise():
    play(pick())
    switch_subtitles(leave_english=True)
    key(4)
    screen(title, "从片库移除")
    # Force a process restart and reselect the same document without losing its saved preference.
    play(pick())
    screen("字幕 ✓", "English subtitle track")
    capture("memory32-local")
    print("English restored after Android process restart")
    key(4)
    tap(screen("从片库移除"), "从片库移除")
    tap(screen("移除", "取消"), "移除")
    time.sleep(.5)
    play(pick())
    assert "English subtitle track" not in screen("字幕", "播放")
    print("Removing and importing again cleared the subtitle selection and preserved the movie")
    key(4)


if __name__ == "__main__":
    exercise()
