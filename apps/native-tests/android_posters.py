"""Poster list and session checks for the fixture APK and --poster-check server."""
from android_catalog import adb, screen, tap, key, login, package
from android_stream import capture
import time

def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    tap(login(), "加载更多")
    screen("日落之前 1", "极夜之湖", "双环星 2")
    capture("poster-grid")
    tap(screen("极夜之湖"), "极夜之湖")
    screen("冬夜的湖面")
    key(4)
    screen("日落之前 1")
    width, height = map(int, adb("shell", "wm", "size").strip().split()[-1].split("x"))
    for _ in range(4):
        adb("shell", "input", "swipe", str(width//2), str(height*8//10), str(width//2), str(height//5), "310")
        time.sleep(.6)
    bottom = screen("极夜之湖 15")
    capture("poster-bottom")
    tap(bottom, "极夜之湖 15")
    screen("冬夜的湖面")
    key(4)
    screen("极夜之湖 15")
    for _ in range(5):
        adb("shell", "input", "swipe", str(width//2), str(height//5), str(width//2), str(height*8//10), "310")
        time.sleep(.6)
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Poster grid passed: pagination, scrolling, detail, scroll restoration and logout")

if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
