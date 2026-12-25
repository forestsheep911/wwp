"""Exercise the app's clock arithmetic on macOS without changing the host clock."""
from pathlib import Path
import subprocess

source = (Path(__file__).parent / "WWP" / "OnlineLibrary.swift").read_text()
start = source.index("private enum ParentDelay {")
end = source.index("private actor ParentPIN {", start)
checks = """
let origin = Date(timeIntervalSinceReferenceDate: 10000)
func left(_ start: Double?, _ time: Double, _ wall: Double, failures: Int = 5) -> Double {
    ParentDelay.remaining(failures: failures, started: start, elapsed: time,
                          retry: origin.addingTimeInterval(30), now: origin.addingTimeInterval(wall))
}
precondition(ParentDelay.elapsed > 0)
precondition(left(100, 110, 9999) == 20)
precondition(left(100, 110, -9999) == 20)
precondition(left(100, 130, -9999) == 0)
precondition(left(nil, 10, 13) == 17)
precondition(left(nil, 10, 31) == 0)
precondition(left(100, 2, 22) == 8)
precondition(left(100, 2, -9999) == 30)
precondition(left(100, 101, 1, failures: 4) == 0)
precondition(left(100, 101, 1, failures: 6) == 59)
precondition(left(100, 101, 1, failures: 10) == 959)
print("Parent delay clock checks passed")
"""
subprocess.run(["xcrun", "swift", "-"], input="import Foundation\n" + source[start:end] + checks,
               text=True, check=True)
