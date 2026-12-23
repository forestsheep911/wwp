"""Use the fixture APK on a dedicated emulator with test-online.mjs --shelf-check."""
from android_catalog import adb, screen, tap, key, login, package


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    tap(login(), "加载更多")
    tap(screen("日落之前", "极夜之湖"), "极夜之湖")
    tap(screen("标记观看状态", "当前账号仅可浏览"), "标记观看状态")
    tap(screen("想看", "在看", "看过"), "想看")
    tap(screen("✓ 想看", "看过"), "看过")
    screen("片单已在其他设备更新，请核对后重新选择。", "✓ 在看")
    key(4)
    tap(screen("在线片单", "日落之前"), "在线片单")
    tap(screen("极夜之湖", "共 1 部", "看过"), "看过")
    tap(screen("没有匹配的影片", "全部"), "全部")
    tap(screen("极夜之湖", "搜索片单"), "搜索片单")
    adb("shell", "input", "text", "missing")
    key(66)
    tap(screen("没有匹配的影片", "missing"), "missing")
    key(123)
    for _ in "missing":
        key(67)
    key(66)
    tap(screen("极夜之湖", "刷新"), "刷新")
    tap(screen("极夜之湖", "共 1 部"), "极夜之湖")
    tap(screen("✓ 在看", "看过"), "看过")
    tap(screen("✓ 看过"), "✓ 看过")
    tap(screen("看过", "‹  返回片单"), "‹  返回片单")
    screen("片单为空，在影片详情中标记想看或看过")
    key(4)
    tap(screen("日落之前", "退出登录"), "退出登录")
    screen("登录", "邮箱地址", "密码")
    tap(login(), "极夜之湖")
    screen("标记观看状态")
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Shelf passed: add, remote change, filter, search, refresh, update, remove, pagination, logout isolation")


if __name__ == "__main__":
    port = "tcp:18567"
    if port in adb("reverse", "--list"):
        raise SystemExit("Use a test emulator with an unused reverse port 18567")
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
