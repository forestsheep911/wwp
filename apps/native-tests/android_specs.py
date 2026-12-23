"""Film version selection against a dedicated --specs-check server."""
from android_catalog import adb, screen, tap, key, login, package
from android_stream import capture


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    tap(login(), "极夜之湖")
    standard = "1080p · HEVC · 音轨 普通话 · 字幕 简中、英语 · 约 2.46 GB"
    extended = "2160p · HDR10 · 音轨 英语 · 字幕 无 · 4.74 GB"
    tap(screen("院线版", standard, "国际"), "国际")
    tap(screen("检查线路与费用"), "检查线路与费用")
    tap(screen("预计扣除 2 🍀", "院线版", "搜索版本"), "搜索版本")
    row = "#2  导演剪辑版\n" + extended + "\n原始版本 B"
    hint = "搜索版本、规格或序号（如 #2）"
    menu = screen(row, "#3  幕后花絮", hint)
    capture("versions-menu28")
    tap(menu, hint)
    adb("shell", "input", "text", "notfound")
    empty = screen("没有匹配的版本或剧集", "关闭")
    assert row not in empty
    tap(empty, "关闭")
    tap(screen("预计扣除 2 🍀", "院线版"), "院线版")
    tap(screen(row, hint), hint)
    adb("shell", "input", "text", "'#2%shdr%s2160%sB'")
    menu = screen(row, "1 / 3 项")
    assert "#3  幕后花絮" not in menu
    capture("versions-filtered28")
    tap(menu, row)
    current = screen(extended, "导演剪辑版")
    assert "确认扣费并播放" not in current and standard not in current
    capture("versions-selected28")
    tap(current, "检查线路与费用")
    tap(screen("预计扣除 7 🍀", "后一项"), "后一项")
    extra = screen("幕后花絮")
    assert extended not in extra and "确认扣费并播放" not in extra
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Film specs, variant picker, cleared quote, new quote and legacy labels passed")


if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
