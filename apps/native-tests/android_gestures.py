"""Run against the fixture APK on a dedicated phone simulator in portrait."""
import re
import time
from android_catalog import adb, key, screen, tap
from android_library_marks import launch
from android_volume import media_level


def exercise():
    width, height = map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])
    assert width < height and adb("shell", "wm", "user-rotation").strip() == "free"

    def double(fraction):
        cmd = f"input tap {int(width * fraction)} {height // 2}"
        adb("shell", cmd + " && sleep 0.07 && " + cmd)

    def paused():
        ui = screen("播放", "锁定")
        return int(next(re.search(r"00:(\d+) / 00:24", label)[1] for label in ui if "/ 00:24" in label))

    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    def toggle_pair(start, stop):
        initial = paused()
        double(start)
        time.sleep(1.2)
        double(stop)
        current = paused()
        assert 0 < current - initial <= 4, (initial, current)
        print("Double tap", start, stop, initial, current)

    toggle_pair(.8, .2)
    toggle_pair(.2, .8)
    toggle_pair(.5, .5)
    key(21)
    assert paused() == 0
    def swipe(x, y, end_x, end_y):
        adb("shell", "input", "swipe", str(int(width*x)), str(int(height*y)),
            str(int(width*end_x)), str(int(height*end_y)), "350")

    def brightness():
        return re.search(r"mWindowManagerBrightnessOverride=(\S+)", adb("shell", "dumpsys", "display"))[1]

    original = brightness()
    swipe(.25, .54, .25, .38)
    time.sleep(.3)
    high = float(brightness())
    swipe(.25, .38, .25, .54)
    time.sleep(.3)
    low = float(brightness())
    assert high > low, (high, low)
    original_level, _ = media_level()
    assert original_level >= 5
    swipe(.75, .38, .75, .54)
    down = next(k for k in screen() if k and k.startswith("音量 "))
    assert media_level()[0] < original_level
    swipe(.75, .54, .75, .38)
    up = next(k for k in screen() if k and k.startswith("音量 "))
    assert down != up and media_level()[0] == original_level, (down, up)
    swipe(.25, .44, .65, .44)
    moved = paused()
    assert 8 <= moved <= 11, moved
    swipe(.65, .44, .20, .44)
    assert paused() == 0
    print("Swipes", high, low, down, up, moved)
    def single():
        adb("shell", "input", "tap", str(width // 2), str(height // 2))
        time.sleep(.6)

    single()
    assert "播放" not in screen()
    double(.8)
    time.sleep(1.2)
    double(.2)
    assert "播放" not in screen()
    single()
    assert 0 < paused() <= 4
    key(21)
    assert paused() == 0
    tap(screen("锁定"), "锁定")
    screen("解锁")
    double(.8)
    swipe(.25, .44, .65, .44)
    swipe(.25, .54, .25, .38)
    swipe(.75, .38, .75, .54)
    assert media_level()[0] == original_level
    assert float(brightness()) == low
    tap(screen("解锁"), "解锁")
    assert paused() == 0
    print("Center toggle, single tap and lock passed")
    try:
        adb("shell", "wm", "user-rotation", "lock", "1")
        width, height = height, width
        time.sleep(1)
        toggle_pair(.8, .2)
        toggle_pair(.2, .8)
        print("Landscape playback toggle passed")
    finally:
        adb("shell", "wm", "user-rotation", "free")
        key(4)
        time.sleep(.6)
        assert brightness() == original, brightness()


if __name__ == "__main__":
    exercise()
