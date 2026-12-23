"""Run with --showcase-check and a dedicated emulator."""
from android_catalog import adb, screen, tap, key, login, package
from android_stream import capture
import time


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    login(paged=False)
    page = screen("综合 83", "综合 87", "极夜之湖", "日落之前，我们沿着海岸线走了很久")
    capture("showcase-top")
    tap(page, "极夜之湖")
    screen("综合 83 / 100", "★  Douban 9.2  ·  IMDb 8.0  ·  RT 86%  ·  Metacritic 79")
    capture("showcase-sources")
    key(4)
    screen("综合 83")
    width, height = map(int, adb("shell", "wm", "size").strip().split()[-1].split("x"))
    def swipe(up):
        a, b = height * 8 // 10, height * 5 // 10
        if not up:
            a, b = b, a
        adb("shell", "input", "swipe", str(width//2), str(a), str(width//2), str(b), "610")
        time.sleep(.7)
    swipe(True)
    page = screen("远方来信", "综合 79")
    capture("showcase-middle")
    tap(page, "远方来信")
    assert not any(label.startswith("综合 ") for label in screen("当前账号仅可浏览"))
    key(4)
    screen("远方来信")
    for _ in range(5):
        swipe(True)
    bottom = screen("漫长的夏天", "综合 93")
    assert "综合 83" not in bottom and "综合 87" not in bottom
    capture("showcase-bottom")
    for _ in range(6):
        swipe(False)
    tap(screen("综合 83", "综合 87", "退出登录"), "退出登录")
    screen("登录")
    print("Scores, source priority, missing cover, long title, recycling and logout passed")


if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
