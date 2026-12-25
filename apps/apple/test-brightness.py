"""Exercise the production brightness session with a deterministic display on Swift hosts."""
import sys
from pathlib import Path
import subprocess
import tempfile

source = (Path(__file__).parent / "WWP" / "MobileSubtitles.swift").read_text()
start = source.index("@MainActor\nfinal class PlaybackBrightness")
end = source.index("private struct BrightnessKey", start)
harness = """
import Foundation
enum ScenePhase { case active, inactive, background }
final class UIScreen {
    var brightness: CGFloat = 0.4 { didSet { writes += 1 } }
    var writes = 0
}
""" + source[start:end] + """
@main struct Check {
    @MainActor static func main() {
        let display = UIScreen()
        let session = PlaybackBrightness()
        var failures = 0
        func check(_ name: String, _ ok: Bool) {
            print(ok ? "PASS" : "FAIL", name)
            if !ok { failures += 1 }
        }
        session.set(0.9, on: display)
        session.handle(.inactive)
        session.handle(.background)
        check("suspend once", display.brightness == 0.4 && display.writes == 2)
        session.handle(.active)
        check("resume without external change", display.brightness == 0.9)
        session.handle(.inactive)
        display.brightness = 0.405
        let count = display.writes
        check("no restore while suspended", !session.canRestore)
        session.handle(.active)
        check("hide restore after external change", !session.canRestore)
        session.finish()
        check("preserve Control Center adjustment", display.brightness == 0.405 && display.writes == count)
        display.brightness = 0.4
        session.set(0.9, on: display)
        display.brightness = 0.895
        session.finish()
        check("preserve external change on exit", display.brightness == 0.895)
        display.brightness = 0.4
        session.set(0.9, on: display)
        display.brightness = 0.895
        session.set(0.7, on: display)
        check("allow late restore", session.canRestore)
        session.finish()
        check("hide after restore", !session.canRestore)
        check("new drag starts a fresh session", display.brightness == 0.895)
        let other = UIScreen()
        display.brightness = 0.4
        session.set(0.7, on: display)
        session.set(0.8, on: other)
        session.finish()
        check("restore each display", display.brightness == 0.4 && other.brightness == 0.4)
        session.set(0.8, on: display)
        session.handle(.inactive)
        let dockWrites = display.writes
        session.set(0.6, on: display)
        check("ignore late drag in mini player", display.writes == dockWrites && display.brightness == 0.4)
        session.handle(.active)
        check("restore original video level after expanding", display.brightness == 0.8)
        session.finish()
        session.handle(.inactive)
        session.set(0.7, on: display)
        check("no first write while inactive", display.brightness == 0.4)
        session.handle(.active)
        check("no deferred write from inactive gesture", display.brightness == 0.4)
        if failures > 0 { exit(1) }
    }
}
"""
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "Brightness.swift"
    path.write_text(harness)
    binary = path.with_suffix(".exe" if sys.platform == "win32" else ".out")
    subprocess.run(["swiftc", "-parse-as-library", str(path), "-o", str(binary)], check=True)
    raise SystemExit(subprocess.run([str(binary)]).returncode)
