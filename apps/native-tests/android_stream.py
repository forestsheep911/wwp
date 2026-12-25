"""Online playback smoke test for the fixture build and --stream-check service."""
from android_catalog import adb, screen, tap, key, login, package, serial
from pathlib import Path
import subprocess
import re
import sys
import time
import xml.etree.ElementTree as ET


def transfer_rate(ui):
    assert not any(label.startswith(("正在定位播放进度", "缓冲较慢", "正在缓冲", "正在载入")) for label in ui)
    return next((label for label in ui if re.fullmatch(r"影片 ↓ [0-9]+[.]\d [KM]B/s", label)), None)


def capture(name):
    if "--capture" not in sys.argv:
        return
    directory = Path(__file__).resolve().parents[2] / ".local-data" / "android"
    directory.mkdir(parents=True, exist_ok=True)
    png = subprocess.check_output(["adb", "-s", serial, "exec-out", "screencap", "-p"], timeout=15)
    assert png.startswith(b"\x89PNG")
    (directory / (name + ".png")).write_bytes(png)


def pause():
    # A playing time label continuously invalidates UiAutomator's idle snapshot.
    key(62)  # Space works across screen sizes and navigation insets.
    time.sleep(.5)


def check_short_steps(previous, following):
    raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
    nodes = ET.fromstring(raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")])
    for name, number in [("上一集", previous), ("下一集", following)]:
        button = next(n for n in nodes.iter("node") if n.get("text") == name)
        assert button.get("enabled") == ("true" if number else "false")
        if number:
            assert f"第 {number} 集" in button.get("content-desc", "")
    print("Short detail steps", previous, following, flush=True)


def verify_playing(minimum, limit=25):
    for _ in range(4):
        ui = screen("播放", "+10 秒")
        for label in ui:
            match = re.search(r"00:(\d+) / 00:24", label)
            if match and minimum <= int(match[1]) < limit:
                print("Playback at", match[1], flush=True)
                return ui
    raise AssertionError("Expected playback progress")


def swipe_distances(detail):
    short = "--short-swipe" in sys.argv
    duration = "01:40" if short else "1:00:24"
    width, height = map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])

    def position():
        ui = screen("播放", "+10 秒")
        stamp = next(m[1] for text in ui if (m := re.search(r"(\d+:\d+) / " + duration, text)))
        minutes, seconds = map(int, stamp.split(":"))
        return minutes * 60 + seconds

    def swipe(start, end):
        y = str(int(height * .44))
        adb("shell", "input", "swipe", str(int(width * start)), y, str(int(width * end)), y, "500")
        time.sleep(.7)
        return position()

    tap(detail, "立即播放")
    time.sleep(4)
    pause()
    initial = position()
    def limit(previous, selected):
        tap(screen("1×"), "1×")
        entry = f"横滑上限 · {previous} 分钟"
        tap(screen("播放速度", entry), entry)
        tap(screen("单次横滑上限", "10 分钟", "20 分钟", "36 分钟"), f"{selected} 分钟")
        screen("播放", "+10 秒")

    edge = "--edge" in sys.argv
    forward = swipe(.06, .94) if edge else swipe(.074, .926)
    print("Swipe", duration, initial, forward)
    assert forward - initial == (60 if short else 2160)
    if edge:
        assert swipe(.94, .06) == initial
        assert swipe(.06, .94) == forward
        print("Both edge seeks passed")
    back = swipe(.75, .25)
    print("Half swipe back", forward, back)
    assert abs(forward - back - (50 if short else 661)) <= (1 if short else 3)
    if "--limits" in sys.argv:
        for previous, selected in [(36, 10), (10, 20)]:
            limit(previous, selected)
            target = swipe(.06, .94)
            print("Swipe limit", selected, back, target)
            assert target - back == selected * 60
            assert swipe(.94, .06) == back
    if edge:
        y = str(int(height * .24))
        adb("shell", "input", "swipe", str(int(width * .02)), y, str(width // 2), y, "350")
    else:
        key(4)
    resume = f"继续观看 · {back // 60:02d}:{back % 60:02d}"
    tap(screen(resume), resume)
    time.sleep(4)
    pause()
    restored = position()
    print("Swipe resume", back, restored)
    assert 0 < restored - back < 8
    if "--limits" in sys.argv:
        assert swipe(.06, .94) - restored == 1200
        limit(20, 36)
        print("Restored 20 minute limit, reset to 36")
    if edge:
        y = str(int(height * .76))
        adb("shell", "input", "swipe", str(int(width * .02)), y, str(width // 2), y, "350")
    else:
        key(4)
    screen("从头播放")
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")


def hour_playback(detail):
    tap(detail, "开启自动同步")
    tap(screen("开启并同步"), "开启并同步")
    resume = "继续观看 · 59:58"
    previous = -1
    for attempt in range(2):
        tap(screen(resume), resume)
        if attempt == 1 and "--retry-player" in sys.argv:
            retry = "从 " + resume.split(" · ")[-1] + " 重试"
            message = "播放服务暂不可用，请稍后重试"
            if "--stalled" in sys.argv:
                time.sleep(10)
                waiting = screen("暂停")
                assert transfer_rate(waiting), list(waiting)
                message = "定位播放进度超时，请检查网络后重试"
                deadline = time.monotonic() + 30
                while message not in screen():
                    assert time.monotonic() < deadline, "Missing seek timeout"
                print("Seek timeout retained", retry)
            tap(screen(message, retry, "返回详情"), retry)
        time.sleep(6)
        pause()
        ui = screen("播放", "+10 秒")
        second = next(int(m[1]) for text in ui if (m := re.search(r"1:00:(\d+) / 1:00:24", text)))
        assert second > previous
        if attempt == 0 and "--jump" in sys.argv:
            tap(ui, "跳转")
            screen("跳到指定时间 · 1:00:24", "关闭")
            adb("shell", "input", "text", "1:00:10")
            tap(screen("1:00:10", "跳转"), "跳转")
            ui = screen("播放", "跳转")
            assert any("1:00:10 / 1:00:24" in label for label in ui)
            second = 10
            capture("jump52-online")
        print("Long playback at", 3600 + second, flush=True)
        previous = second
        if attempt == 0:
            key(4)
            detail = screen("从头播放")
            resume = next(label for label in detail if label.startswith("继续观看 · 1:00:"))
            if "--jump" in sys.argv:
                assert resume.endswith("1:00:10"), resume
        else:
            tap(ui, "播放")
            time.sleep(25 - second)
    assert "从头播放" not in screen("立即播放", "关闭自动同步")
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")


def quote(resuming=False, choose=False):
    tap(screen("检查线路与费用"), "检查线路与费用")
    ui = screen("预计扣除 2 🍀", "当前余额 19.75 🍀 · 预计剩余 17.75 🍀")
    if "--lost-grant" in sys.argv:
        capture("balance37-offer")
    expected = "确认扣费并继续观看" if resuming else "确认扣费并播放"
    if resuming:
        assert "确认扣费并从头播放" in ui and any(label.startswith(expected) for label in ui)
        if "--restart" in sys.argv:
            expected = "确认扣费并从头播放"
    play = next(label for label in ui if label.startswith(expected))
    if choose:
        picker = "从章节开始  ▾"
        tap(ui, picker)
        menu = screen("选择起播位置", "00:11    湖心", "00:19    第 3 集")
        assert not any("越界" in label or "重复" in label for label in menu if label)
        tap(menu, "00:11    湖心")
        chapter = "确认扣费并播放 · 00:11    湖心"
        ui = screen(chapter, picker)
        assert "取消播放" not in ui
        if resuming:
            tap(ui, picker)
            earlier = play.removeprefix("确认扣费并")
            tap(screen(earlier), earlier)
            ui = screen(play)
        else:
            capture("chapter-start16")
            play = chapter
    tap(ui, play)


def switch_subtitles(leave_english=False):
    ui = screen("播放", "字幕")
    clock = next(label for label in ui if "/ 00:24" in label)
    for index, line in [(1, "测试片内中文字幕"), (2, "English subtitle track")]:
        tap(ui, "字幕" if index == 1 else "字幕 ✓")
        menu = screen("从文件载入字幕…")
        if index == 1:
            capture("memory32-menu" if "--memory" in sys.argv else "embedded-menu")
        choices = [label for label in menu if label.startswith(f"字幕轨 {index} ·")]
        assert len(choices) == 1, list(menu)
        tap(menu, choices[0])
        ui = screen("播放", clock, "字幕 ✓", line)
        capture(f"memory32-track{index}" if "--memory" in sys.argv else f"embedded-track{index}")
    if leave_english:
        print("Leaving English active at", clock, flush=True)
        return
    tap(ui, "字幕 ✓")
    tap(screen("关闭片内字幕"), "关闭片内字幕")
    ui = screen(clock, "播放", "字幕")
    assert line not in ui and "测试片内中文字幕" not in ui
    print("Embedded Mandarin and English switched and disabled at", clock, flush=True)


def switch_audio():
    def open_menu():
        ui = verify_playing(10)
        clock = next(label for label in ui if " / 00:24" in label)
        tap(ui, "音轨")
        menu = screen("恢复自动选择", "取消")
        names = [label for label in menu if label.startswith("音轨 ")]
        assert len(names) == 2 and "英语" in names[0] and "日语" in names[1], names
        raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
        xml = ET.fromstring(raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")])
        selected = [node.get("text") for node in xml.iter("node") if node.get("checked") == "true"]
        assert len(selected) == 1 and selected[0] in names, selected
        return clock, menu, names, selected[0]

    clock, menu, names, initial = open_menu()
    target = next(name for name in names if name != initial)
    tap(menu, target)
    after, menu, _, active = open_menu()
    assert after == clock and active == target, (after, clock, active)
    capture("audio-menu17")
    tap(menu, "恢复自动选择")
    restored, menu, _, active = open_menu()
    assert restored == clock and active == initial
    tap(menu, "取消")
    print("Audio switched while paused and restored", initial, target, clock)


def check_speed():
    def seconds(ui):
        return next(int(found[1]) for label in ui if (found := re.search(r"00:(\d+) / 00:24", label)))

    ui = verify_playing(1)
    initial = seconds(ui)
    tap(ui, "1×")
    tap(screen("播放速度", "正常速度", "2×"), "2×")
    ui = screen("播放", "2×")
    assert seconds(ui) == initial
    tap(ui, "2×")
    menu = screen("播放速度", "正常速度", "取消")
    capture("speed-menu18")
    tap(menu, "取消")
    ui = screen("播放", "2×")
    # Time both taps inside the emulator, excluding host adb startup and screen discovery.
    left, top, right, bottom = map(int, re.findall(r"\d+", ui["播放"]))
    touch = f"input tap {(left + right) // 2} {(top + bottom) // 2}"
    stamps = adb("shell", f"{touch} && cat /proc/uptime && sleep 3 && {touch} && cat /proc/uptime")
    started, stopped = (float(line.split()[0]) for line in stamps.splitlines())
    elapsed = stopped - started
    time.sleep(.6)
    ui = screen("播放", "2×")
    delta = seconds(ui) - initial
    assert abs(delta - elapsed * 2) < 1.8, (delta, elapsed)
    tap(ui, "−10 秒")
    screen("播放", "2×")
    key(71)  # left bracket
    screen("播放", "1.75×")
    key(7)  # zero
    screen("播放", "1×")
    print("Double speed advanced", delta, "seconds in", round(elapsed, 2), "seconds, seek and reset passed")


def exercise():
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/local.wwp.cinema.CatalogActivity")
    if "--bl" in sys.argv:
        from android_pin import save, click, fill

        def public(ui):
            for label in ui:
                assert not any(word in label for word in ("极夜之湖", "BL 短剧", "限定成人片", "成人专区", "湖心"))
            return ui

        ui = public(login(email=True, paged=False, address="bl@example.test", title="普通短剧"))
        tap(ui, "专区")
        gate = public(screen("‹  返回片库"))
        if "设置家长 PIN" in gate:
            save("120456", "bl@example.test")
        else:
            fill("6 位家长 PIN", "120456")
            click("解锁")
        picker = screen("选择专区", "BL 短剧")
        assert "成人专区" not in picker
        tap(picker, "BL 短剧")
        ui = screen("搜索短剧", "极夜之湖")
        assert "普通短剧" not in ui and "限定成人片" not in ui
        print("PIN protected short catalog verified", flush=True)
        tap(ui, "搜索短剧")
        adb("shell", "input", "text", "lake")
        key(66)
        tap(screen("返回短剧", "极夜之湖"), "极夜之湖")
        time.sleep(1)
        detail = screen("全部剧集 · 4 集")
        if "--detail-short" in sys.argv:
            check_short_steps(None, 26)
        if "--auto-short" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(3)
            pause()
            initial = verify_playing(1, limit=8)
            assert any("第 1 集" in title for title in initial)
            key(4)
            detail = screen("全部剧集 · 4 集")
        tap(detail, "全部剧集 · 4 集")
        tap(screen("输入集号或标题", "第 1 集", "第 29 集"), "输入集号或标题")
        adb("shell", "input", "text", "7")
        screen("没有匹配的剧集")
        key(67)
        screen("第 1 集", "第 29 集", "4 / 4 项")
        # Quote the leading hash for the device shell. Episode 27 is row 3.
        adb("shell", "input", "text", "'#027'")
        target = screen("第 27 集 · 湖心", "1 / 4 项")
        tap(target, "第 27 集 · 湖心")
        time.sleep(4)
        pause()
        current = verify_playing(12, limit=20)
        if "--switch-shorts" in sys.argv:
            tap(current, "选集")
            tap(screen("第 26 集"), "第 26 集")
            current = verify_playing(0, limit=2)
            assert any("第 26 集" in title for title in current)
            if "--next-short" in sys.argv:
                tap(current, "下一集")
                current = verify_playing(11, limit=13)
                assert any("第 27 集 · 湖心" in title for title in current)
            for label, minimum in [("第 1 集", 1), ("第 27 集 · 湖心", 12)]:
                tap(current, "选集")
                tap(screen(label), label)
                time.sleep(4)
                pause()
                current = verify_playing(minimum, limit=minimum + 8)
                assert any(label in title for title in current)
        key(4)
        if "--resume-short" in sys.argv:
            detail = screen("上次看到 · 第 27 集 · 湖心", "重播本集")
            if "--detail-short" in sys.argv:
                check_short_steps(26, 29)
            action = next(label for label in detail if label.startswith("继续观看"))
            saved = int(action.split(":")[-1])
            assert 12 <= saved < 20
            tap(detail, action)
            time.sleep(3)
            pause()
            resumed = verify_playing(saved + 1, limit=saved + 7)
            assert any("第 27 集 · 湖心" in title for title in resumed)
            if "--next-short" in sys.argv:
                tap(resumed, "下一集")
                time.sleep(4)
                pause()
                last = verify_playing(1, limit=9)
                assert any("第 29 集" in title for title in last)
                assert "下一集" not in last
            key(4)
            if "--detail-short" in sys.argv:
                detail = screen("上一集", "重播本集")
                check_short_steps(27, None)
                tap(detail, "上一集")
                time.sleep(6 if "--replay-short" in sys.argv else 3)
                pause()
                previous = verify_playing(16, limit=20) if "--replay-short" in sys.argv else verify_playing(12, limit=17)
                assert any("第 27 集 · 湖心" in title for title in previous)
                key(4)
        detail = screen("重播本集")
        if "--replay-short" in sys.argv:
            tap(detail, "重播本集")
            time.sleep(2)
            pause()
            restarted = verify_playing(11, limit=15)
            assert any("第 27 集 · 湖心" in title for title in restarted)
            key(4)
            screen("重播本集")
        if "--auto-short" in sys.argv:
            tap(screen("自动播放下一集"), "自动播放下一集")
            tap(screen("全部剧集 · 4 集"), "全部剧集 · 4 集")
            tap(screen("第 1 集"), "第 1 集")
            time.sleep(28)
            pause()
            following = verify_playing(1, limit=9)
            assert any("第 26 集" in title for title in following)
            print("Short autoplay started at episode 26 despite reordered files and old progress")
            key(4)
            screen("重播本集")
        key(4)
        tap(screen("退出登录"), "退出登录")
        screen("本机和服务器均已退出。", "邮箱地址", "密码")
        ui = public(login(email=True, paged=False, address="mixed@example.test", title="普通短剧"))
        assert "短剧" in ui
        tap(ui, "搜索在线影视库")
        adb("shell", "input", "text", "lake")
        key(66)
        tap(public(screen("返回推荐", "普通短剧")), "返回推荐")
        tap(screen("短剧"), "短剧")
        shorts = public(screen("搜索短剧", "普通短剧", "退出登录"))
        tap(shorts, "退出登录")
        ui = public(login(paged=False, title="普通影片"))
        assert "短剧" not in ui and "专区" not in ui and "搜索在线影视库" in ui
        tap(ui, "退出登录")
        screen("登录")
        return
    tap(login(email=True), "极夜之湖")
    if "--refresh" in sys.argv:
        for notice in ["当前账号仅可浏览", "刷新失败，请稍后重试", "尚未获得观看权限"]:
            ui = screen(notice, "刷新观看权限")
            assert "立即播放" not in ui
            tap(ui, "刷新观看权限")
    if "--access" in sys.argv:
        failures = ["当前账号没有这部影片的观看权限", "该影片已下架或不可访问",
                    "影片地址暂不可用，请稍后重试", "影片地址暂不可用，请稍后重试",
                    "播放服务暂不可用，请稍后重试", "请求过于频繁，请稍后重试"]
        for index, failure in enumerate(failures):
            tap(screen("立即播放"), "立即播放")
            choices = screen(failure, "返回详情")
            assert ("重试播放" in choices) == (index in (2, 3, 4))
            if index == 5:
                assert any(label.endswith("秒后可重试") for label in choices)
                deadline = time.monotonic() + 14
                while "重试播放" not in (choices := screen("返回详情")):
                    assert time.monotonic() < deadline
                    time.sleep(.5)
            if index == 4:
                key(4)
            else:
                tap(choices, "返回详情")
            if index == 0:
                screen("立即播放")
                key(4)
                tap(screen("极夜之湖", "退出登录"), "极夜之湖")
        tap(screen("立即播放"), "立即播放")
        screen("登录", "登录已过期，请重新登录")
        return
    if "--direct" in sys.argv:
        detail = screen("立即播放")
        assert not any(term in label for label in detail for term in ("国际", "国内", "扣费", "余额", "检查线路"))
        if "--uhd-series" in sys.argv:
            tap(screen("搜索选集"), "搜索选集")
            hint = "搜索版本、规格或序号（如 #2）"
            tap(screen(hint), hint)
            seasons = "--seasons" in sys.argv
            first, following = ("第2季 · 第1集", "第2季 · 第2集") if seasons else ("第1集", "第2集")
            adb("shell", "input", "text", "S2%s4K" if seasons else "4K")
            matches = screen("2 / 6 项" if seasons else "2 / 4 项")
            high = next(label for label in matches if label.startswith("#4  " if seasons else "#2  ") and "2160p" in label)
            assert any(label.startswith("#5  " if seasons else "#4  ") and "2160" in label for label in matches)
            tap(matches, high)
            tap(screen(first, "2160p", "下一集"), "下一集")
            tap(screen(following, "2160", "上一集"), "上一集")
            tap(screen(first, "2160p", "自动播放下一集"), "自动播放下一集")
            tap(screen("立即播放"), "立即播放")
            time.sleep(29)
            pause()
            second = verify_playing(1, 15)
            assert any(("S02E02" if seasons else "UHD 2") in label for label in second), list(second)
            assert "下一集" not in second
            key(4)
            screen(following, "2160")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            print("UHD version search, forward, back and natural autoplay passed")
            return
        if "--rewind-zero" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(4)
            pause()
            verify_playing(2, 6)
            key(4)
            detail = screen("从头播放")
            resume = next(label for label in detail if label.startswith("继续观看"))
            tap(detail, resume)
            time.sleep(2)
            pause()
            ui = verify_playing(3, 10)
            tap(ui, "−10 秒")
            verify_playing(0, 1)
            key(4)
            detail = screen("立即播放")
            assert not any(label.startswith("继续观看") for label in detail)
            print("Rewind cleared", resume)
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if {"--hold-seconds", "--hold-date", "--hold-missing"}.intersection(sys.argv):
            tap(detail, "立即播放")
            time.sleep(4)
            pause()
            verify_playing(2)
            key(4)
            detail = screen("从头播放")
            resume = next(label for label in detail if label.startswith("继续观看"))
            retry = "从 " + resume.split(" · ")[-1] + " 重试"
            tap(detail, resume)
            def remaining():
                ui = screen("返回详情")
                assert retry not in ui
                return int(next(label for label in ui if label.endswith("秒后可重试")).split()[0])
            first = remaining()
            key(4)
            tap(screen(resume), resume)
            second = remaining()
            assert 0 < second < first <= 19, (first, second)
            print("Hold retained across detail", first, second)
            deadline = time.monotonic() + 24
            while retry not in (ui := screen("返回详情")):
                assert time.monotonic() < deadline
                time.sleep(.5)
            tap(ui, retry)
            time.sleep(4)
            pause()
            saved = int(resume[-2:])
            verify_playing(saved + 1, saved + 7)
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if "--grant-disconnect" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(4)
            pause()
            verify_playing(2)
            key(4)
            detail = screen("从头播放")
            resume = next(label for label in detail if label.startswith("继续观看"))
            saved = int(resume[-2:])
            tap(detail, resume)
            if "--repeat-disconnect" in sys.argv:
                retry = f"从 00:{saved:02d} 重试"
                screen(retry)
                time.sleep(3)
                tap(screen(retry), retry)
                print("Stopped after two interruptions", retry)
            time.sleep(5)
            pause()
            verify_playing(saved + 1, saved + 7)
            print("Recovered interrupted grant", resume)
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if "--slow-grant" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(6)
            ui = screen("取消播放")
            assert any("正在等待站点响应" in label for label in ui)
            tap(ui, "取消播放")
            tap(screen("立即播放"), "立即播放")
            time.sleep(28)
            pause()
            verify_playing(2)
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if "--logout-delay" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(4)
            pause()
            verify_playing(2)
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("搜索在线影视库"), "搜索在线影视库")
            adb("shell", "input", "text", "a+b")
            key(66)
            ui = screen("搜索命中")
            tap(ui, next(text for text in ui if text.startswith("返回")))
            ui = screen("最近搜索", "退出登录")
            start = time.monotonic()
            tap(ui, "退出登录")
            signed_out = screen("登录", "本机已退出，正在等待服务器确认…")
            elapsed = time.monotonic() - start
            assert elapsed < 6 and "最近搜索" not in signed_out and "极夜之湖" not in signed_out
            print("Local logout observed in", round(elapsed, 2))
            second = login(email=True, address="second@example.test")
            assert "最近搜索" not in second
            time.sleep(10)
            ui = screen("测试观众", "极夜之湖")
            assert "最近搜索" not in ui and "本机已退出，服务器未确认" not in ui
            tap(ui, "极夜之湖")
            detail = screen("立即播放")
            assert "从头播放" not in detail and not any(label.startswith("继续观看") for label in detail)
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录", "本机已退出，服务器未确认")
            print("Delayed response isolated, clean account and server warning passed")
            return
        if "--buffer" in sys.argv:
            tap(detail, "立即播放")
            startup = screen("暂停")
            assert transfer_rate(startup), list(startup)
            print("Startup", transfer_rate(startup))
            pausing = "--pause-buffer" in sys.argv
            capture("reel95-pause-start" if pausing else "reel95-buffer-start")
            time.sleep(10)
            def position(ui):
                return next(int(m[1]) for label in ui if (m := re.search(r"00:(\d+) / 01:36", label)))
            stopped = position(screen("暂停"))
            assert stopped > 0
            print("Stalled at", stopped)
            if pausing:
                tap(screen("暂停"), "暂停")
                paused = screen("播放")
                assert transfer_rate(paused) is None
                time.sleep(32)
                paused = screen("播放", "+10 秒")
                assert position(paused) == stopped and transfer_rate(paused) is None
                capture("reel95-pause-paused")
                print("Still paused after 32 seconds")
                tap(paused, "播放")
                assert position(screen("暂停")) == stopped
            time.sleep(6)
            slow = screen("暂停")
            assert position(slow) == stopped
            if "--limited-transfer" in sys.argv:
                rate = transfer_rate(slow)
                assert rate and rate.endswith("KB/s") and 0 < float(rate.split()[2]) < 20, list(slow)
            else:
                assert transfer_rate(slow) == "影片 ↓ 0.0 KB/s", list(slow)
            left, _, right, _ = map(int, re.findall(r"\d+", slow[transfer_rate(slow)]))
            density = int(re.findall(r"\d+", adb("shell", "wm", "density"))[-1]) / 160
            assert right - left > 100 * density, "Transfer text clipped to reel width"
            print("Stalled transfer", transfer_rate(slow))
            capture("reel95-pause-slow" if pausing else "reel95-buffer-slow")
            time.sleep(16 if pausing else 8)
            pause()
            ui = screen("播放", "+10 秒")
            assert position(ui) > stopped and transfer_rate(ui) is None
            print("Recovered at", position(ui))
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if "--stalled-jump" in sys.argv:
            tap(detail, "立即播放")
            time.sleep(6)
            pause()
            ui = screen("播放", "跳转")
            assert any(re.search(r"00:0[1-9] / 1:00:24", label) for label in ui)
            tap(ui, "跳转")
            screen("跳到指定时间 · 1:00:24", "关闭")
            adb("shell", "input", "text", "1:00:10")
            tap(screen("1:00:10", "跳转"), "跳转")
            tap(screen("播放"), "播放")
            time.sleep(10)
            assert transfer_rate(screen("暂停"))
            retry = "从 1:00:10 重试"
            deadline = time.monotonic() + 30
            while retry not in screen():
                assert time.monotonic() < deadline, "Missing manual seek retry"
            tap(screen(retry, "定位播放进度超时，请检查网络后重试"), retry)
            time.sleep(4)
            pause()
            time.sleep(1)
            paused = screen("播放", "+10 秒")
            assert any(re.search(r"1:00:1[1-9] / 1:00:24", label) for label in paused), list(paused)
            print("Manual jump retained 1:00:10 and advanced after retry")
            key(4)
            screen("从头播放")
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        if "--long-swipe" in sys.argv or "--short-swipe" in sys.argv:
            return swipe_distances(detail)
        if "--hour" in sys.argv:
            return hour_playback(detail)
        automatic = "--automatic-next" in sys.argv
        player_toggle = "--player-toggle" in sys.argv
        if automatic and not player_toggle:
            tap(screen("自动播放下一集"), "自动播放下一集")
        capture("direct40-detail")
        if "--auto" in sys.argv:
            tap(detail, "开启自动同步")
            tap(screen("开启并同步"), "开启并同步")
            resume = "继续观看 · 00:02"
            tap(screen("关闭自动同步", resume), resume)
        else:
            tap(detail, "立即播放")
        time.sleep(5)
        pause()
        first = verify_playing(5 if "--auto" in sys.argv else 2)
        seconds = next(int(m[1]) for label in first if (m := re.search(r"00:(\d+) / 00:24", label)))
        if "--swipe" in sys.argv:
            width, height = map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])
            for x in (width * 4 // 5, width // 5):
                command = f"input tap {x} {height // 2}"
                adb("shell", command + " && sleep 0.07 && " + command)
                time.sleep(1.2)
            first = verify_playing(seconds + 1, seconds + 4)
            seconds = next(int(m[1]) for label in first if (m := re.search(r"00:(\d+) / 00:24", label)))
            print("Double tap resume/pause", seconds)
            y = str(int(height * .44))
            adb("shell", "input", "swipe", str(width // 4), y, str(width // 2), y, "350")
            moved = verify_playing(seconds + 5, seconds + 8)
            seconds = next(int(m[1]) for label in moved if (m := re.search(r"00:(\d+) / 00:24", label)))
            x = str(int(width * .75))
            adb("shell", "input", "swipe", x, str(int(height * .18)), x, str(int(height * .88)), "350")
            screen("恢复声音")
        if player_toggle:
            tap(first, "连播")
        edge = "--paused-end" in sys.argv
        if edge:
            key(22)
            middle = verify_playing(seconds + 9)
            seconds = next(int(m[1]) for label in middle if (m := re.search(r"00:(\d+) / 00:24", label)))
            time.sleep(1.5)
            key(22)
            time.sleep(1.5)
            assert any("第一集" in title for title in verify_playing(23))
        key(4)
        detail = screen("从头播放")
        resume = next(label for label in detail if label.startswith("继续观看"))
        if "--swipe" in sys.argv:
            assert resume.endswith(f"00:{seconds:02d}"), resume
            print("Swipe resume", resume, flush=True)
        if edge:
            assert resume.endswith(f"00:{seconds:02d}"), resume
            print("Paused at end, preserved", resume, flush=True)
        if player_toggle:
            raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
            nodes = ET.fromstring(raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")])
            assert any(n.get("text") == "自动播放下一集" and n.get("checked") == "true" for n in nodes.iter("node"))
            print("Player setting propagated to detail", flush=True)
        capture("direct40-resume")
        tap(detail, resume)
        time.sleep(4)
        pause()
        resumed = verify_playing(seconds + 1)
        if "--swipe" in sys.argv:
            tap(resumed, "恢复声音")
            assert "恢复声音" not in screen("播放")
            print("Muted across online resume, unmute passed", flush=True)
        if "--skip-next" in sys.argv:
            pick = "--pick-episode" in sys.argv
            if pick:
                tap(resumed, "选集")
                hint = "搜索版本、规格或序号（如 #2）"
                tap(screen(hint, "关闭"), "关闭")
                tap(verify_playing(seconds + 1), "选集")
                tap(screen(hint), hint)
                adb("shell", "input", "text", "'#999'")
                locate = "定位当前 #1"
                tap(screen("没有匹配的版本或剧集", locate), locate)
                tap(screen(hint, "3 / 3 项", "#1  第一集"), hint)
                adb("shell", "input", "text", "'#3'")
                tap(screen("#3  第二集", "1 / 3 项"), "#3  第二集")
            else:
                tap(resumed, "下一集")
            time.sleep(4)
            pause()
            second = verify_playing(13)
            assert any("第二集" in label for label in second)
            assert "下一集" not in second and "连播" not in second
            tap(second, "播放")
            time.sleep(12)
            tap(screen("立即播放", "第二集"), "上一集")
            if pick:
                assert "选集" in second
                tap(screen("特别篇", "上一集"), "上一集")
            first = screen("第一集", "从头播放")
            retained = next(label for label in first if label.startswith("继续观看"))
            assert int(retained.split(":")[-1]) > seconds
            raw = adb("exec-out", "uiautomator", "dump", "/dev/tty")
            nodes = ET.fromstring(raw[raw.index("<?xml"):raw.index("</hierarchy>") + len("</hierarchy>")])
            assert any(n.get("text") == "自动播放下一集" and n.get("checked") == "false" for n in nodes.iter("node"))
            print("Skip retained", retained, "with automatic playback off", flush=True)
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            return
        tap(resumed, "播放")
        if automatic:
            # Snapshot only while paused. The running clock prevents UiAutomator idle.
            time.sleep(24 - seconds)
            pause()
            seeded = "--next-resume" in sys.argv
            second = verify_playing(13 if seeded else 1)
            assert any("第二集" in title for title in second)
            assert "连播" not in second
            tap(second, "播放")
            time.sleep(12 if seeded else 24)
            detail = screen("立即播放", "第二集")
            if "--auto" in sys.argv:
                tap(detail, "关闭自动同步")
                screen("开启自动同步")
            assert not any(label.startswith("播放下一集") for label in detail)
            key(4)
            tap(screen("退出登录"), "退出登录")
            screen("登录")
            print("Automatic next episode and final stop passed", flush=True)
            return
        time.sleep(18)
        detail = screen("立即播放")
        assert "从头播放" not in detail
        if "--review-next" in sys.argv:
            seeded = "--next-resume" in sys.argv
            label = "播放下一集 · 第二集" + (" · 00:13" if seeded else "")
            tap(screen(label), label)
            time.sleep(4)
            pause()
            playing = verify_playing(13 if seeded else 1)
            assert any("第二集" in text for text in playing)
            key(4)
            detail = screen("第二集", "从头播放")
            assert label not in detail
        if "--auto" in sys.argv:
            tap(detail, "关闭自动同步")
            screen("开启自动同步")
        key(4)
        tap(screen("退出登录"), "退出登录")
        screen("登录")
        return
    auto = "--auto" in sys.argv or "--retry" in sys.argv
    if auto:
        tap(screen("开启自动同步"), "开启自动同步")
        tap(screen("开启并同步"), "开启并同步")
        screen("关闭自动同步", "第一集")
    else:
        tap(screen("第一集", "国际"), "国际")
    if "--replay" in sys.argv:
        tap(screen("检查线路与费用"), "检查线路与费用")
        ui = screen("立即播放")
        assert any(label.startswith("本线路免费重播至 ") for label in ui)
        assert "确认扣费并播放" not in ui
        if "--idle-replay" in sys.argv:
            time.sleep(5)
            expired = screen("免费重播时间已到，请重新检查线路与费用。")
            assert "立即播放" not in expired and "确认扣费并播放" not in expired
            capture("idle39-expired")
        else:
            capture("replay38-offer")
            tap(ui, "立即播放")
            tap(screen("费用或余额已变化，请重新确认", "返回详情"), "返回详情")
        tap(screen("检查线路与费用"), "检查线路与费用")
        paid = screen("确认扣费并播放", "预计扣除 2 🍀")
        assert "立即播放" not in paid
        key(4)
        tap(screen("退出登录"), "退出登录")
        screen("登录")
        return
    if "--lost-grant" in sys.argv:
        quote()
        warning = screen("未收到有效的开播结果。请先核对扣费记录，避免重复扣费。", "返回详情")
        if "--usage" in sys.argv:
            tap(warning, "查看扣费记录")
            usage = screen("余额 17.75 🍀", "极夜之湖 · 第一集", "−2 🍀", "旧时光", "−0.25 🍀")
            assert any(label.startswith("播放 · 国际 · ") for label in usage)
            assert any(label.startswith("缓存 · ") for label in usage)
            capture("usage36-entries")
            tap(usage, "刷新记录")
            mismatch = screen("无法读取扣费记录，请稍后刷新。")
            assert "余额 17.75 🍀" not in mismatch and "旧时光" not in mismatch
            tap(mismatch, "刷新记录")
            tap(screen("暂无扣费记录"), "关闭")
            warning = screen("返回详情")
        else:
            capture("lost35-warning")
        tap(warning, "返回详情")
        assert "确认扣费并播放" not in screen("检查线路与费用")
        key(4)
        if "--usage" in sys.argv:
            tap(screen("扣费记录"), "扣费记录")
            tap(screen("余额 17.75 🍀", "旧时光"), "关闭")
        tap(screen("退出登录"), "退出登录")
        screen("登录")
        print("Interrupted paid playback returned to detail without resubmission")
        return
    quote(auto)
    tap(screen("排队中 · 第 1 位", "取消播放"), "取消播放")
    print("Queue cancelled", flush=True)
    quote(auto)
    tap(screen("费用或余额已变化，请重新确认", "返回详情"), "返回详情")
    print("Fee change blocked", flush=True)
    choose = "--chapter-start" in sys.argv
    quote(auto, choose)
    time.sleep(6)
    pause()
    if "--lock" in sys.argv:
        before = verify_playing(1)
        assert "书签" not in before
        clock = next(label for label in before if "/ 00:24" in label)
        tap(before, "锁定")
        locked = screen("解锁")
        assert not {"‹  返回", "章节", "字幕", "音轨", "+10 秒", "播放"}.intersection(locked)
        key(4)
        screen(clock, "锁定", "播放")
        print("Online Back unlocked playback in place")
    if "--speed" in sys.argv:
        check_speed()
    if choose:
        tap(verify_playing(12), "章节")
        tap(screen("00:00    序幕"), "00:00    序幕")
        assert any("00:00 / 00:24" in label for label in verify_playing(0))
    if choose or "--chapters" in sys.argv:
        tap(verify_playing(0 if choose else 1), "章节")
        menu = screen("章节", "取消")
        labels = [label for label in menu if label.startswith("00:")]
        assert labels == ["00:00    序幕", "00:11    湖心", "00:19    第 3 集"], labels
        capture("chapter-menu16" if choose else "chapters-menu")
        tap(menu, labels[1])
        assert any("00:11 / 00:24" in label for label in verify_playing(11))
    else:
        tap(verify_playing(0 if "--speed" in sys.argv else 1), "+10 秒")
    verify_playing(10)
    if "--embedded" in sys.argv:
        switch_subtitles(leave_english="--memory" in sys.argv)
    if "--audio" in sys.argv:
        switch_audio()
    if "--captions" in sys.argv:
        from android_captions import import_vtt
        import_vtt()
        verify_playing(10)
    if "--picker-timeout" in sys.argv:
        from android_captions import choose as select_caption
        select_caption("从文件载入字幕…")
        time.sleep(2)
        assert ".documentsui" in adb("exec-out", "uiautomator", "dump", "/dev/tty")
        print("Waiting for the 90 second picker lease", flush=True)
        time.sleep(93)
        key(4)
        screen("检查线路与费用", "选择字幕超过 90 秒，已结束本次播放。请重新检查线路与费用。")
        print("Picker timed out and returned to detail", flush=True)
    else:
        time.sleep(18)
        key(4)
    review = "查看下一集费用 · 第二集"
    if "--review-next" in sys.argv:
        assert review not in screen("检查线路与费用")
    if "--retry" in sys.argv:
        screen("同步未完成，已保留本机记录。再次打开详情时重试")
        tap(screen("比较本集进度"), "比较本集进度")
        comparison = screen("上传本机进度", "采用站点进度")
        local_time = next(matches[0] for label in comparison
                          if (matches := re.findall(r"本机  (00:1\d).*?站点  00:02", label, re.S)))
        capture("sync-interrupted")
        tap(comparison, "取消")
        screen("‹  返回列表")
        print("Failed upload preserved independent local and site positions", flush=True)
    if "--picker-timeout" not in sys.argv:
        tap(screen("‹  返回列表"), "‹  返回列表")
        tap(screen("加载更多", "极夜之湖"), "极夜之湖")
        screen("第一集", "国际")
    if "--retry" in sys.argv:
        tap(screen("比较本集进度"), "比较本集进度")
        retried = screen("上传本机进度", "采用站点进度")
        assert any("本机  " + local_time in label and "站点  " + local_time in label for label in retried)
        capture("sync-restored")
        tap(retried, "取消")
        screen("比较本集进度")
        capture("sync-detail")
        print("Reopened detail and verified server restored position", flush=True)
    if "--sync" in sys.argv:
        tap(screen("比较本集进度"), "比较本集进度")
        tap(screen("上传本机进度"), "上传本机进度")
        print("Selected local position for upload", flush=True)
    quote(True, choose)
    time.sleep(2.5)
    pause()
    if "--memory" in sys.argv:
        ui = screen("播放", "字幕 ✓", "English subtitle track")
        capture("memory32-english")
        tap(ui, "字幕 ✓")
        tap(screen("关闭片内字幕"), "关闭片内字幕")
        ui = screen("播放", "字幕")
        assert "English subtitle track" not in ui
        key(4)
        quote(True)
        time.sleep(2)
        pause()
        ui = screen("播放", "字幕")
        assert "English subtitle track" not in ui and "测试片内中文字幕" not in ui
        capture("memory32-off")
        print("Restored English, then reopened with subtitles off", flush=True)
    if "--restart" in sys.argv:
        ui = verify_playing(0)
        assert any(re.search(r"00:0[0-9] / 00:24", label) for label in ui)
        tap(ui, "播放")
        time.sleep(25)
    else:
        tap(verify_playing(10), "播放")
        time.sleep(12)
    if "--review-next" in sys.argv:
        detail = screen(review)
        assert not any(label.startswith("已看 ") for label in detail)
        capture("next34-finished")
        tap(detail, review)
        second = screen("预计扣除 7 🍀", "确认扣费并播放")
        assert review not in second and "取消播放" not in second
        capture("next34-quote")
        tap(screen("上一集"), "上一集")
        assert "确认扣费并播放" not in screen("第一集")
        print("Completed episode, previewed next price and invalidated offer on return")
    tap(screen("检查线路与费用"), "检查线路与费用")
    screen("确认扣费并播放")
    if auto:
        tap(screen("关闭自动同步"), "关闭自动同步")
        screen("开启自动同步")
    if "--sync" in sys.argv:
        tap(screen("比较本集进度"), "比较本集进度")
        remote = screen("采用站点进度")
        assert "上传本机进度" not in remote
        tap(remote, "采用站点进度")
        tap(screen("检查线路与费用"), "检查线路与费用")
        restored = screen("确认扣费并从头播放")
        assert any(label.startswith("确认扣费并继续观看 · 00:1") for label in restored)
        print("Restored server position and rechecked the quote", flush=True)
    key(4)
    tap(screen("退出登录"), "退出登录")
    screen("登录")
    print("Playback, seek, heartbeat, completion passed with", "restart" if "--restart" in sys.argv else "resume")


if __name__ == "__main__":
    port = "tcp:18567"
    adb("reverse", "--no-rebind", port, port)
    try:
        exercise()
    finally:
        adb("reverse", "--remove", port)
