"""Run with --browse-check and the emulator fixture APK."""
from android_catalog import adb, screen, tap, key, login, package
from android_stream import capture


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    tap(login(), "电影")
    tap(screen("电影精选", "近期佳片 ▾"), "近期佳片 ▾")
    for name, view in [("豆瓣评分", "doubanRank"), ("IMDb 评分", "imdbRank"), ("烂番茄评分", "rottenRank")]:
        tap(screen(name), name)
        tap(screen("榜单 " + view, name + " ▾"), name + " ▾")
    options = screen("随便看看")
    capture("rankings21")
    tap(options, "随便看看")
    first = screen("发现电影 1", "换一批")
    assert "加载更多" not in first
    tap(first, "换一批")
    second = screen("发现电影 2", "随便看看 ▾")
    assert "发现电影 1" not in second
    capture("random21")
    tap(second, "搜索在线影视库")
    adb("shell", "input", "text", "a+b")
    key(66)
    tap(screen("搜索命中", "返回电影"), "返回电影")
    tap(screen("发现电影 2", "换一批"), "随便看看 ▾")
    tap(screen("评价最高"), "评价最高")
    tap(screen("高分电影", "搜索在线影视库"), "搜索在线影视库")
    adb("shell", "input", "text", "a+b")
    key(66)
    tap(screen("搜索命中", "返回电影"), "返回电影")
    tap(screen("高分电影", "评价最高 ▾", "最近搜索"), "最近搜索")
    menu = screen("本次登录的最近搜索", "a+b", "清空最近搜索")
    capture("recent-searches21")
    tap(menu, "a+b")
    tap(screen("搜索命中", "返回电影"), "返回电影")
    tap(screen("高分电影", "最近搜索"), "最近搜索")
    tap(screen("清空最近搜索"), "清空最近搜索")
    restored = screen("高分电影", "评价最高 ▾")
    assert "最近搜索" not in restored
    tap(restored, "高分电影")
    screen("导演  陈三", "主演  林一、林二", "★  IMDb 8.6", "地区  中国")
    capture("browse-credits21")
    key(4)
    tap(screen("高分电影", "加载更多"), "加载更多")
    refreshed = screen("新版榜单", "加载更多")
    assert "高分电影" not in refreshed
    tap(refreshed, "搜索在线影视库")
    adb("shell", "input", "text", "a+b")
    key(66)
    tap(screen("搜索命中", "返回电影"), "返回电影")
    tap(screen("新版榜单", "加载更多"), "加载更多")
    screen("新版榜单", "更多电影")
    capture("browse-movies21")
    tap(screen("搜索在线影视库"), "搜索在线影视库")
    adb("shell", "input", "text", "a+b")
    key(66)
    tap(screen("搜索命中", "返回电影"), "返回电影")
    returned = screen("新版榜单", "更多电影", "最近搜索", "退出登录")
    assert "加载更多" not in returned
    tap(returned, "退出登录")
    screen("登录")
    assert "最近搜索" not in login()
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Channel, sort, search return, credits, revision reset, next page and logout passed")


if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
