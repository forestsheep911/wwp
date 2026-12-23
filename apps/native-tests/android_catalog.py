"""Run against the separate fixture APK on an explicitly selected emulator."""
import os
import sys
import re
import subprocess
import time
import xml.etree.ElementTree as ET

serial = os.environ["ANDROID_SERIAL"]
if not re.fullmatch(r"emulator-\d+", serial):
    raise SystemExit("Select an Android emulator using ANDROID_SERIAL")
package = "local.wwp.cinema.fixture"


def adb(*args):
    return subprocess.check_output(["adb", "-s", serial, *args], timeout=25).decode("utf-8")


def screen(*labels):
    for _ in range(4):
        raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        if "</hierarchy>" not in raw:
            continue
        xml = raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")]
        visible = {node.get("text"): node.get("bounds") for node in ET.fromstring(xml).iter("node")
                   if node.get("package") == package}
        if all(label in visible for label in labels):
            return visible
    raise AssertionError(f"Missing fixture elements: {labels}")


def tap(elements, label):
    left, top, right, bottom = map(int, re.findall(r"\d+", elements[label]))
    adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))


def key(code):
    adb("shell", "input", "keyevent", str(code))


def select_login(email, address="viewer@example.test", keyboard=False):
    fields = screen("登录影库", "登录", "邮箱地址", "密码")
    assert not any(word in label for label in fields if label for word in
                   ["通行码", "家庭站", "云端站", "连接设置", "本地片库", "127.0.0.1"])
    address = address if email else "readonly@example.test"
    tap(fields, "邮箱地址")
    adb("shell", "input", "text", address)
    fields = screen(address, "密码")
    if keyboard:
        key(66)
    else:
        tap(fields, "密码")


def login(email=False, paged=True, address="viewer@example.test", title="极夜之湖"):
    select_login(email, address)
    adb("shell", "input", "text", "sample")
    time.sleep(.5)
    if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
        key(4)
    time.sleep(.4)
    tap(screen("登录"), "登录")
    return screen("测试观众", title, "加载更多") if paged else screen("测试观众", title)


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    if "--android-keep" in sys.argv:
        def reopen():
            adb("shell", "am", "force-stop", package)
            adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
        select_login(True)
        adb("shell", "input", "text", "fixture-only")
        if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
            key(4)
        tap(screen("在此设备上保持登录"), "在此设备上保持登录")
        tap(screen("登录"), "登录")
        screen("测试观众", "极夜之湖")
        data = adb("shell", "run-as", package, "cat", "shared_prefs/online-session.xml")
        assert "name=\"data\"" in data
        assert all(s not in data for s in ["fixture-only", "viewer@example.test", "wwpdw_session"])
        reopen()
        retry = screen("重试恢复登录")
        assert "极夜之湖" not in retry
        tap(retry, "重试恢复登录")
        restored = screen("测试观众", "极夜之湖", "专区")
        assert "BL 短剧" not in restored and "成人专区" not in restored
        tap(restored, "专区")
        gate = screen("‹  返回片库")
        assert "选择专区" not in gate and "BL 短剧" not in gate
        assert "解锁专区" in gate or ("设置家长 PIN" in gate and "账号密码" in gate)
        tap(gate, "‹  返回片库")
        tap(screen("测试观众", "极夜之湖", "退出登录"), "退出登录")
        screen("本机和服务器均已退出。")
        reopen()
        fields = screen("登录", "邮箱地址", "密码")
        assert "极夜之湖" not in fields and "重试恢复登录" not in fields
        login(email=True, paged=False)
        key(4)
        adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
        screen("登录", "邮箱地址", "密码")
        print("Android opt-in, retry after 503, logout and default session-only mode passed")
        return
    if "--login-recovery" in sys.argv or "--confirmation-transport" in sys.argv:
        select_login(True)
        adb("shell", "input", "text", "fixture-only")
        if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
            key(4)
        if "--confirmation-transport" in sys.argv:
            tap(screen("登录", "viewer@example.test"), "登录")
            tap(screen("连接失败，请检查网络或站点", "viewer@example.test", "登录"), "登录")
            tap(screen("测试观众", "极夜之湖", "退出登录"), "退出登录")
            screen("登录", "邮箱地址", "密码")
            print("Android confirmation retry and retained credentials passed")
            return
        for reason in ["请检查邮箱和密码格式", "邮箱或密码不正确", "登录请求过于频繁，请稍后再试", "站点未能确认登录状态，请重新登录"]:
            tap(screen("登录", "viewer@example.test"), "登录")
            screen(reason, "viewer@example.test")
        tap(screen("登录"), "登录")
        time.sleep(7)
        assert any("首次启动可能较慢" in label for label in screen())
        if os.environ.get("WWP_CANCEL_LOGIN") == "1":
            tap(screen("取消登录"), "取消登录")
            tap(screen("已取消登录", "viewer@example.test", "登录"), "登录")
            time.sleep(7)
        time.sleep(17)
        tap(screen("测试观众", "极夜之湖", "退出登录"), "退出登录")
        screen("登录", "邮箱地址", "密码")
        print("Login retry, cold start and logout passed")
        return
    tap(login(), "加载更多")
    tap(screen("日落之前", "极夜之湖"), "极夜之湖")
    screen("冬夜的湖面")
    key(4)
    tap(screen("日落之前", "搜索在线影视库"), "搜索在线影视库")
    adb("shell", "input", "text", "a+b")
    key(66)
    tap(screen("搜索命中", "a+b"), "a+b")
    key(123)
    for _ in range(3):
        key(67)
    adb("shell", "input", "text", "expired")
    key(66)
    screen("登录已过期，请重新登录")
    tap(login(email=True), "极夜之湖")
    screen("第一集")
    if "--steps" in sys.argv:
        tap(screen("国际", "下一集"), "国际")
        tap(screen("检查线路与费用"), "检查线路与费用")
        tap(screen("确认扣费并播放", "下一集"), "下一集")
        assert "确认扣费并播放" not in screen("第二集")
        tap(screen("检查线路与费用"), "检查线路与费用")
        tap(screen("预计扣除 7 🍀", "上一集"), "上一集")
        assert "确认扣费并播放" not in screen("第一集")
        print("Adjacent navigation cleared both offers and checked the new episode price")
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录", "邮箱地址", "密码")
    print("Android catalog UI passed: login, pagination, detail, search, expiry, email, variants, logout")


if __name__ == "__main__":
    port = "tcp:18567"
    if port in adb("reverse", "--list"):
        raise SystemExit("Use a test emulator with an unused reverse port 18567")
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
