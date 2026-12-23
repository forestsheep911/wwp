"""Run on a fresh, dedicated portrait emulator with the fixture package."""
from android_catalog import adb, screen, tap, key, package
from android_stream import capture
import time


def start():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CinemaActivity")


def exercise():
    start()
    tap(screen("继续观看", "日落之前"), "继续观看")
    tap(screen("没有未看完的影片", "全部"), "全部")
    tap(screen("☆", "▶  立即播放"), "☆")
    tap(screen("★", "▶  立即播放"), "▶  立即播放")
    time.sleep(3)
    key(62)
    screen("播放", "+10 秒")
    key(22)
    time.sleep(1)
    key(4)
    screen("清除观看进度")
    start()
    tap(screen("收藏"), "收藏")
    ui = screen("日落之前", "★", "清除观看进度", "我的收藏")
    assert "极夜之湖" not in ui and any(label.startswith("▶  继续观看") for label in ui)
    capture("favorites23")
    tap(ui, "继续观看")
    tap(screen("清除观看进度", "★"), "清除观看进度")
    tap(screen("取消", "确认清除"), "取消")
    tap(screen("清除观看进度", "★"), "清除观看进度")
    tap(screen("确认清除"), "确认清除")
    tap(screen("没有未看完的影片", "收藏"), "收藏")
    tap(screen("★", "▶  立即播放", "日落之前"), "★")
    screen("点影片旁的星标，加入收藏。")
    start()
    tap(screen("收藏", "☆"), "收藏")
    tap(screen("点影片旁的星标，加入收藏。", "继续观看"), "继续观看")
    screen("没有未看完的影片")
    print("Local favorites, resume, restart, cancel, clear progress, unstar and empty states passed")


if __name__ == "__main__":
    exercise()
