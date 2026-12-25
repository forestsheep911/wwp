"""Run with test-online.mjs --direct-check --android-devices on an isolated fixture emulator."""
from android_catalog import adb, key, select_login, package, screen, tap

adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
select_login(True)
adb("shell", "input", "text", "sample")
if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
    key(4)
tap(screen("登录"), "登录")
choices = screen("取消登录")
chosen = next(label for label in choices if label and "old001" in label)
tap(choices, chosen)
tap(screen("退出并登录"), "退出并登录")
tap(screen("设备"), "设备")
current = "Android App #aaaaaa · 当前设备"
other = "网页 · Safari #bbbbbb · 已登录"
tap(screen(current, other), current)
assert "退出此设备" not in screen("返回")
tap(screen("返回"), "返回")
for action in ("取消", "确认退出"):
    tap(screen(current, other), other)
    tap(screen("退出此设备"), "退出此设备")
    tap(screen(action), action)
tap(screen(current, "网页 · Safari #bbbbbb · 已退出或失效", "关闭"), "关闭")
tap(screen("退出登录"), "退出登录")
screen("登录影库")
print("PASS Android device history, cancellation, remote logout and refresh")
