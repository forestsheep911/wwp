"""Exercise the isolated membership API through the Android fixture UI."""
import os
import signal
import sys
import time

from android_catalog import adb, key, package, screen, tap, select_login
from android_stream import pause, verify_playing


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    keyboard = "--keyboard" in sys.argv
    select_login(True, keyboard=keyboard)
    password = os.environ.pop("WWP_TEST_PASSWORD")
    time.sleep(.5)
    adb("shell", "input", "text", password)
    time.sleep(1.7)
    assert "•" * len(password) in screen("登录"), "Incomplete masked credential"
    if keyboard:
        adb("shell", "input", "keyevent", "--longpress", "66")
    else:
        if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
            key(4)
        tap(screen("登录"), "登录")
    search = "搜索在线影视库"
    tap(screen("Viewer", search), search)
    adb("shell", "input", "text", "Membership%sfixture%sfilm")
    key(66)
    title = "Membership fixture film"
    tap(screen(title), title)
    detail = screen("当前账号仅可浏览", "刷新观看权限")
    assert "立即播放" not in detail
    print("BROWSE_ONLY", flush=True)
    assert input() == "ready"
    tap(detail, "刷新观看权限")
    tap(screen("立即播放"), "立即播放")
    time.sleep(5)
    pause()
    verify_playing(2)
    key(4)
    detail = screen("从头播放")
    if "--local-only" in sys.argv or "--sync" in sys.argv:
        resume = next(label for label in detail if label.startswith("继续观看 · "))
        tap(detail, "开启自动同步")
        tap(screen("开启并同步"), "开启并同步")
        if "--local-only" in sys.argv:
            detail = screen("该站点暂不支持进度同步", "开启自动同步", resume)
            assert "关闭自动同步" not in detail
        else:
            detail = screen("关闭自动同步", resume)
        tap(detail, resume)
        time.sleep(4)
        pause()
        verify_playing(int(resume.split(":")[-1]) + 1)
        key(4)
        screen("从头播放", "开启自动同步" if "--local-only" in sys.argv else "关闭自动同步")
    if "--clear" in sys.argv:
        action = "清除本集进度"
        ui = screen(action)
        previous = next(label for label in ui if label.startswith("继续观看 · "))
        tap(ui, action)
        dialog = screen("清除观看进度？", "取消", "清除")
        scope = "只清除本机" if "--local-only" in sys.argv else "其他设备同步后也会移除"
        assert any(scope in text for text in dialog if text)
        tap(dialog, "取消")
        tap(screen(action, previous), action)
        tap(screen("清除"), "清除")
        assert action not in screen("立即播放")
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("MEDIA_OK", flush=True)


if __name__ == "__main__":
    def interrupted(*_):
        raise SystemExit(1)

    signal.signal(signal.SIGTERM, interrupted)
    port = "tcp:18567"
    assert os.environ["WWP_FIXTURE_PORT"] == "18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
