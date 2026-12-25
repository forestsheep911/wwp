"""Verify system media volume across player replacements on the portrait phone emulator."""
import re
import time

from android_catalog import adb, key, screen, tap
from android_library_marks import launch


def media_level():
    output = adb("shell", "cmd", "media_session", "volume", "--stream", "3", "--get")
    match = re.search(r"volume is (\d+) in range \[0\.\.(\d+)\]", output)
    assert match, output
    return tuple(map(int, match.groups()))


def exercise(initial):
    width, height = map(int, re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))[-1])
    assert height > width

    def adjust(start, end):
        x = str(int(width * .75))
        adb("shell", "input", "swipe", x, str(int(start * height)), x, str(int(end * height)), "350")
        ui = screen()
        shown = int(next(label[3:-1] for label in ui if label.startswith("音量 ") and label.endswith("%")))
        current, maximum = media_level()
        print("System media", current, maximum, "HUD", shown)
        assert abs(current * 100 / maximum - shown) <= 0.51
        return shown

    ui = launch()
    tap(ui, next(label for label in ui if label.startswith("▶  ")))
    time.sleep(2)
    key(62)
    screen("播放", "列表 1/3")
    assert adjust(.81, .12) == 100
    lowered = adjust(.38, .54)
    assert 65 < lowered < 80, lowered
    before, maximum = media_level()
    key(25)
    time.sleep(.6)
    assert media_level()[0] == before - 1
    time.sleep(3)
    assert abs(adjust(.54, .50) - lowered) <= 1
    assert adjust(.23, .81) == 0
    tap(screen("恢复声音", "锁定"), "锁定")
    assert "恢复声音" not in screen("解锁")
    key(4)
    screen("恢复声音", "列表 1/3")
    key(42)
    time.sleep(2)
    key(62)
    tap(screen("恢复声音", "列表 2/3", "播放"), "恢复声音")
    assert "恢复声音" not in screen("播放")
    restored = adjust(.54, .50)
    assert 4 <= restored - lowered <= 9, (lowered, restored)
    key(44)
    time.sleep(2)
    key(62)
    screen("播放", "列表 1/3")
    returned = adjust(.50, .54)
    assert abs(returned - lowered) <= 1, (lowered, returned)
    print("Volume before mute, after restore + swipe, after previous + reverse", lowered, restored, returned)
    assert adjust(.20, .90) == 0
    screen("恢复声音")
    key(24)
    time.sleep(1)
    assert media_level()[0] > 0
    assert "恢复声音" not in screen("播放")
    current, _ = media_level()
    for _ in range(abs(initial - current)):
        key(24 if current < initial else 25)
    time.sleep(.5)
    assert media_level()[0] == initial
    key(4)


if __name__ == "__main__":
    initial, _ = media_level()
    try:
        exercise(initial)
    finally:
        if media_level()[0] != initial:
            adb("shell", "cmd", "media_session", "volume", "--stream", "3", "--set", str(initial))
            if media_level()[0] != initial:
                print("Discard the read-only emulator after this failed test")
