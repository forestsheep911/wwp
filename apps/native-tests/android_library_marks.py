"""Run with a fresh fixture package on the dedicated phone emulator."""
from android_catalog import adb, key, package, screen, tap
from android_stream import capture
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as ET
import time


def launch():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")
    return screen("时间书签", "全部", "在线影视库    ›")


def paused(title):
    time.sleep(2.5)
    key(62)
    time.sleep(.7)
    ui = screen("播放", "书签")
    stamp = next(label for label in ui if label.startswith(title) and "/ 00:24" in label)
    print(stamp)
    return ui, int(re.search(r"00:(\d+)", stamp)[1])


def exercise():
    tap(launch(), "时间书签")
    tap(screen("还没有时间书签。播放本地影片时点「书签」添加当前位置。", "全部"), "全部")
    tap(screen("▶  立即播放"), "▶  立即播放")
    paused("日落之前")
    key(21)
    screen("日落之前    00:00 / 00:24")
    key(22)
    tap(screen("日落之前    00:10 / 00:24", "书签"), "书签")
    tap(screen("添加当前位置"), "添加当前位置")
    tap(screen("00:10", "关闭"), "关闭")
    screen("播放")
    key(4)
    ui = screen("清除观看进度", "▶  00:10", "↺")
    capture("restart27")
    tap(ui, "清除观看进度")
    tap(screen("取消"), "取消")
    tap(screen("↺", "▶  00:10", "▶  继续观看 · 00:10"), "↺")
    ui, seconds = paused("日落之前")
    assert seconds < 8 and "列表 1/3" in ui
    key(4)
    tap(screen("清除观看进度", "▶  00:10"), "清除观看进度")
    tap(screen("确认清除"), "确认清除")
    screen("▶  立即播放", "▶  00:10")
    tap(launch(), "时间书签")
    ui = screen("有书签的影片", "日落之前", "▶  立即播放", "▶  00:10")
    assert "极夜之湖" not in ui and "清除观看进度" not in ui
    assert "↺" not in ui
    capture("library-marks27")
    tap(ui, "▶  立即播放")
    ui, seconds = paused("日落之前")
    assert seconds < 8 and not any(label.startswith("列表 ") for label in ui)
    key(4)
    tap(screen("▶  00:10"), "▶  00:10")
    ui, seconds = paused("日落之前")
    assert 10 <= seconds < 18 and not any(label.startswith("列表 ") for label in ui)
    key(4)
    tap(screen("全部"), "全部")
    tap(screen("▶  00:10"), "▶  00:10")
    ui, seconds = paused("日落之前")
    assert 10 <= seconds < 18 and "列表 1/3" in ui
    key(42)
    _, seconds = paused("极夜之湖")
    assert seconds < 8
    key(22)
    time.sleep(.5)
    key(4)
    tap(screen("↺", f"▶  继续观看 · 00:{seconds + 10:02d}"), "↺")
    _, restarted = paused("极夜之湖")
    assert restarted < 8
    key(42)
    ui, seconds = paused("日落之前")
    assert seconds >= 10
    tap(ui, "书签")
    tap(screen("00:10", "删除"), "删除")
    tap(screen("这部影片还没有书签", "关闭"), "关闭")
    screen("播放")
    key(4)
    tap(screen("时间书签"), "时间书签")
    screen("还没有时间书签。播放本地影片时点「书签」添加当前位置。")
    print("Bookmark shelf, clear progress, restart, normal vs marked start, queue isolation and final deletion passed")


def unavailable():
    # Only the dedicated fixture package on an emulator supports this test.
    path = "shared_prefs/cinema.xml"
    adb("shell", "am", "force-stop", package)
    original = adb("exec-out", "run-as", package, "cat", path).encode()
    prefs = ET.fromstring(original)
    if prefs.find("string[@name='files']") is not None:
        raise RuntimeError("Use a fresh fixture without imported movies")
    uri = "file:///data/user/0/" + package + "/files/WWPMissing27.mp4"
    ET.SubElement(prefs, "string", name="files").text = json.dumps({uri: "WWPMissing27"})
    ET.SubElement(prefs, "long", name="progress:" + uri, value="13000")
    ET.SubElement(prefs, "long", name="last:" + uri, value="9999999999999")

    def write(data):
        result = subprocess.run(["adb", "shell", "-T", "run-as", package, "tee", path],
                                input=data, stdout=subprocess.PIPE, check=True, timeout=15)
        assert result.stdout == data

    try:
        write(ET.tostring(prefs))
        launch()
        labels = ("WWPMissing27", "▶  继续观看 · 00:13")
        tap(screen(*labels, "↺"), "↺")
        screen("无法播放，请检查文件或编码格式")
        key(4)
        screen(*labels)
        launch()
        screen(*labels)
        print("Missing file: failed restart preserved 13 seconds after relaunch")
    finally:
        adb("shell", "am", "force-stop", package)
        write(original)
        assert adb("exec-out", "run-as", package, "cat", path).encode() == original


if __name__ == "__main__":
    exercise()
    if "--missing" in sys.argv:
        unavailable()
