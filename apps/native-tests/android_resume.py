"""Use the dedicated --resume-check fixture with a fresh test installation."""
from android_catalog import adb, screen, tap, key, login, package
from android_stream import capture, pause, verify_playing
import time


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    tap(login(email=True), "站点续播")
    entry = "#1  极夜之湖 · 第二集\n00:13 / 00:24"
    retired = "#2  极夜之湖 · 已下架\n1:03:00 / 2:00:00"
    changed = "#3  极夜之湖 · 第一集\n00:04 / 00:24"
    rows = screen(entry, retired, changed)
    hint = "搜索片名、集名或 #序号"
    capture("resume-site30")
    tap(rows, hint)
    adb("shell", "input", "text", "'#30'")
    assert changed not in screen("没有匹配的续播记录")
    key(67)
    adb("shell", "input", "text", "'%s04'")
    rows = screen(changed, "1 / 3 项")
    assert entry not in rows and retired not in rows
    capture("resume-filter30")
    tap(rows, changed)
    tap(screen("采用并查看详情"), "采用并查看详情")
    tap(screen("站点进度已更新，请重新打开站点续播", "刷新记录"), "刷新记录")
    tap(screen("#3  极夜之湖 · 第一集\n00:08 / 00:24", retired), retired)
    tap(screen("采用并查看详情"), "采用并查看详情")
    tap(screen("原片源已不可用，请在片库重新选集", "刷新记录"), "刷新记录")
    tap(screen(entry), entry)
    tap(screen("采用站点进度？", "取消"), "取消")
    tap(screen("站点续播"), "站点续播")
    tap(screen(entry, retired), entry)
    confirmation = screen("采用并查看详情")
    assert any("本机  暂无记录" in value for value in confirmation)
    tap(confirmation, "采用并查看详情")
    resume = "继续观看 · 00:13"
    detail = screen("第二集", "已看 00:13 / 00:24", resume, "开启自动同步")
    assert "检查线路与费用" not in detail
    capture("resume-direct43")
    tap(detail, resume)
    time.sleep(3)
    pause()
    verify_playing(13)
    key(4)
    screen("从头播放")
    key(4)
    tap(screen("退出登录"), "退出登录")
    tap(login(email=True), "站点续播")
    empty = screen("当前账号在此站点没有未看完的影片。", "关闭")
    assert entry not in empty and retired not in empty
    tap(empty, "关闭")
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Site history, concurrent update, unavailable source, cancel, exact second episode, direct playback and separate member passed")


if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
