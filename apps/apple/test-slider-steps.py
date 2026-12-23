"""Run the iOS progress control's UIKit actions directly in a booted simulator."""
import argparse
import json
from pathlib import Path
import platform
import subprocess
import tempfile

apple = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("udid")
args = parser.parse_args()
if platform.system() != "Darwin":
    parser.error("Requires macOS and Xcode")
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "booted", "-j"]))["devices"]
if not any(d["udid"] == args.udid for runtime, group in devices.items() if ".iOS-" in runtime for d in group):
    parser.error("Select a booted iOS simulator")
source = (apple / "WWP/MobileSubtitles.swift").read_text()
start = source.index("private struct PlaybackProgressControl:")
end = source.index("\n}", start) + 2
callback_start = source.index("{ [weak player, weak item = player.currentItem]", end)
callback_end = source.index("}.frame(width: width", callback_start) + 1
drag_start = source.index(".onChanged { drag in", source.index(".updating($scrubbing)"))
drag_end = source.index(".onChange(of:", drag_start)
changed, ended = source[drag_start:drag_end].split(".onEnded ")
touch_start = source.index("    private struct PlaybackTouch {")
touch_end = source.index("    @State private var touchStart:", touch_start)
tap_start = source.index("    private func scheduleSingleTap(")
tap_end = source.index("\n    }", tap_start) + 6
checks = "\n" + source[touch_start:touch_end] + """
@MainActor private func checkDelayedTap() async {
    let player = AVPlayer(playerItem: AVPlayerItem(asset: AVMutableComposition()))
    let enabled = true, canJump = true, phase = ScenePhase.active
    let lastControlTap = ContinuousClock.now - .seconds(1), lastDoubleTap = lastControlTap
    let dragging = false, holding = false
    struct Display { var shot: UIImage? }
    let playbackDisplay = Display()
    var pendingTap: Task<Void, Never>?
    var toggled = false
    let hidden = Binding(get: { toggled }, set: { toggled = $0 })
""" + source[tap_start:tap_end].replace("private func", "func") + """
    let old = PlaybackTouch(time: Date(), item: player.currentItem)
    scheduleSingleTap(old)
    let first = pendingTap!
    player.replaceCurrentItem(with: AVPlayerItem(asset: AVMutableComposition()))
    await first.value
    precondition(!toggled)
    let fresh = PlaybackTouch(time: Date(), item: player.currentItem)
    scheduleSingleTap(fresh)
    await pendingTap!.value
    precondition(toggled)
    scheduleSingleTap(fresh)
    pendingTap?.cancel()
    await pendingTap!.value
    precondition(toggled)
    print("Delayed tap ignored after replacement or cancellation, accepted on same item")
}
@MainActor private func checkTouch() {
    let first = AVPlayerItem(asset: AVMutableComposition())
    let second = AVPlayerItem(asset: AVMutableComposition())
    let player = AVPlayer(playerItem: first)
    let touch = PlaybackTouch(time: Date(), item: player.currentItem)
    precondition(touch.matches(player.currentItem))
    let boost = PlaybackBoost(player: player, touch: touch, previous: 1.5, target: 2)
    player.rate = 2
    precondition(player.rate == 2)
    boost.restore()
    precondition(player.rate == 1.5)
    player.pause()
    boost.restore()
    precondition(player.rate == 0)
    player.rate = 1.25
    boost.restore()
    precondition(player.rate == 1.25)
    player.replaceCurrentItem(with: second)
    precondition(!touch.matches(player.currentItem))
    player.rate = 2
    boost.restore()
    precondition(player.rate == 2)
    player.pause()
    print("Boost release respects pause, speed changes and replacement at same rate")
    let fresh = PlaybackTouch(time: Date(), item: player.currentItem)
    precondition(fresh.matches(second))
    player.replaceCurrentItem(with: nil)
    precondition(!fresh.matches(player.currentItem))
    print("Touch follows original AVPlayerItem only")
}

private struct DragProbe {
    let startLocation = CGPoint(x: 20, y: 10)
}
private struct Scrub {
    weak var item: NSObject?
    let origin = 0.0, seconds = 5.0, onThumb = false
    init(_ drag: DragProbe, item: NSObject, previous: Scrub?, width: Double, duration: Double, current: Double) {
        self.item = item
    }
}
private extension AVPlayer { static let scrubBegan = Notification.Name("probe") }
@MainActor private func checkDragReplacement() {
    var scrubPhase = ScenePhase.active
    let player = PlayerProbe()
    let bounds = CGRect(x: 0, y: 0, width: 100, height: 44)
    let width = 100.0, end = 25.0, current = 0.0, pendingJump = 0.0
    var preview: Scrub?
    func callbacks(_ displayedItem: NSObject?) -> ((DragProbe) -> Void, (DragProbe) -> Void) {
        let change: (DragProbe) -> Void = """ + changed.removeprefix(".onChanged ") + """
        let finish: (DragProbe) -> Void = """ + ended.rstrip().removesuffix(")") + """
        return (change, finish)
    }
    let drag = DragProbe()
    let old = callbacks(player.currentItem)
    old.0(drag)
    precondition(preview != nil)
    player.currentItem = NSObject()
    let new = callbacks(player.currentItem)
    new.0(drag)
    new.1(drag)
    old.1(drag)
    precondition(player.targets.isEmpty && preview == nil)
    new.0(drag)
    scrubPhase = .inactive
    new.1(drag)
    precondition(player.targets.isEmpty && preview == nil)
    scrubPhase = .background
    new.0(drag)
    precondition(preview == nil)
    scrubPhase = .active
    new.0(drag)
    new.1(drag)
    precondition(player.targets == [5] && preview == nil)
    print("Rejected interrupted drag and accepted fresh drag")
}

private final class PlayerProbe {
    enum Source { case slider, scrub(origin: Double) }
    func controlPosition(_ pending: Double) -> Double { 0 }
    var currentItem: NSObject? = NSObject()
    var targets: [Double] = []
    func jumpToTime(_ seconds: Double, source: Source) { targets.append(seconds) }
}
@MainActor private func checkReplacement() {
    let player = PlayerProbe()
    let old = player.currentItem!
    let seek: (Double) -> Void = """ + source[callback_start:callback_end] + """
    seek(9)
    player.currentItem = NSObject()
    withExtendedLifetime(old) { seek(15) }
    player.currentItem = nil
    seek(20)
    precondition(player.targets == [9])
    print("Only original item accepted seek")
}

@MainActor func exercise(duration: Double, origin: Double, expected: [Double]) {
    let track = PlaybackProgressControl.Track()
    track.maximumValue = Float(duration)
    track.duration = duration
    track.position = origin
    track.value = Float(origin)
    var seeks: [Double] = []
    track.seek = { seeks.append($0) }
    track.describe = { String($0) }
    track.accessibilityIncrement()
    track.accessibilityIncrement()
    track.accessibilityDecrement()
    track.accessibilityDecrement()
    precondition(seeks == expected)
    precondition(track.accessibilityValue == String(expected.last!))
    precondition(track.value == Float(expected.last!))
    track.isAccessibilityElement = true
    PlaybackProgressControl.dismantleUIView(track, coordinator: ())
    track.accessibilityIncrement()
    track.accessibilityDecrement()
    track.changed()
    precondition(!track.isAccessibilityElement && track.seek == nil && track.describe == nil)
    precondition(seeks == expected && track.position == expected.last!)
    print("Duration", duration, "start", origin, "targets", seeks)
}
await checkDelayedTap()
await MainActor.run {
    checkTouch()
    checkReplacement()
    checkDragReplacement()
    exercise(duration: 24, origin: 9, expected: [10, 11, 10, 9])
    exercise(duration: 24, origin: 23.5, expected: [24, 23, 22])
    exercise(duration: 2.5, origin: 2, expected: [2.5, 1.5, 0.5])
    exercise(duration: 0.5, origin: 0, expected: [0.5, 0])
    exercise(duration: 250, origin: 0, expected: [2.5, 5, 2.5, 0])
    exercise(duration: 7200, origin: 11.5, expected: [21.5, 31.5, 21.5, 11.5])
}
"""
with tempfile.TemporaryDirectory(prefix="wwp-slider-") as temp:
    main = Path(temp) / "main.swift"
    main.write_text("import SwiftUI\nimport AVFoundation\n" + source[start:end] + checks)
    binary = Path(temp) / "check"
    subprocess.run(["xcrun", "--sdk", "iphonesimulator", "swiftc", "-target",
                    f"{platform.machine()}-apple-ios17.0-simulator", str(main), "-o", str(binary)],
                   check=True, timeout=120)
    subprocess.run(["xcrun", "simctl", "spawn", args.udid, str(binary)], check=True, timeout=30)
