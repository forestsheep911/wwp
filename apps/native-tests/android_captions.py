"""Caption UI checks on a dedicated portrait emulator with WWPCaptionProbe67.vtt in Downloads."""
from android_catalog import adb, screen, tap, key, package
import time
import xml.etree.ElementTree as ET


def choose(action):
    ui = screen()
    tap(ui, "字幕 ✓" if "字幕 ✓" in ui else "字幕")
    time.sleep(.5)
    tap(screen(action), action)


def import_vtt():
    choose("从文件载入字幕…")
    select_vtt()


def select_vtt(before_select=None):
    for _ in range(4):
        raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        if "</hierarchy>" not in raw:
            continue
        tree = ET.fromstring(raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")])
        for node in tree.iter("node"):
            if node.get("package", "").endswith(".documentsui") and node.get("text") == "WWPCaptionProbe67.vtt":
                if before_select:
                    before_select()
                tap({"file": node.get("bounds")}, "file")
                screen("播放", "字幕 ✓", "WWP subtitle import verified")
                print("WebVTT selected through DocumentsUI, player remained paused", flush=True)
                return
    raise AssertionError("Place WWPCaptionProbe67.vtt in emulator Downloads before running")


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")
    ui = screen("在线影视库    ›")
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    screen("播放", "字幕")
    key(21)
    key(21)
    time.sleep(.8)
    choose("样片双语字幕")
    first = "日落之前，山脊还留着光。\nLight lingers on the ridge."
    second = "湖面接住了最后一抹橙色。\nThe lake catches the last orange glow."
    screen(first, "字幕 ✓")
    choose("延后 0.5 秒")
    assert first not in screen("字幕 ✓")
    choose("恢复原时间")
    tap(screen(first, "+10 秒"), "+10 秒")
    screen(second)
    choose("关闭字幕")
    assert second not in screen("字幕")
    choose("显示字幕")
    screen(second)
    choose("从文件载入字幕…")
    time.sleep(1)
    key(4)
    screen(second, "播放")
    import_vtt()
    key(4)
    screen("在线影视库    ›")
    print("Sample SRT, seek, offset, toggle, picker cancel and external WebVTT passed")


if __name__ == "__main__":
    exercise()
