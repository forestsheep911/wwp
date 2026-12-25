#if os(macOS)
  import AVFoundation
  import Foundation

  @main struct MacPlaybackChecks {
    @MainActor static func main() async {
      do { try await verify() } catch {
        print("Playback check failed")
        exit(1)
      }
    }
    @MainActor static func verify() async throws {
      setbuf(stdout, nil)
      precondition([0.8, 1, 1.5, 3].map(MacPlayback.target) == [90, 60, 25, 10])
      guard let line = readLine(), let url = URL(string: line), url.scheme == "https" else {
        exit(64)
      }
      let begin = ContinuousClock.now
      guard let stream = try await MacPlayback.open(AVPlayerItem(url: url)) else { exit(65) }
      defer { stream.close() }
      let item = stream.item
      let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
      item.add(output)
      let player = AVPlayer(playerItem: item)
      player.isMuted = true
      print("probe", begin.duration(to: .now))
      try await stream.prepare(at: 0, since: .now)
      print(
        "ready", begin.duration(to: .now), "ahead",
        StreamDiagnostic.contiguousEnd(at: 0, ranges: item.loadedTimeRanges.map(\.timeRangeValue))
          ?? 0)
      player.play()
      let length = CommandLine.arguments.contains("--long") ? 600.0 : 10.0
      for target in [0.0, 1200, 60] {
        let window = target == 0 ? length : 10.0
        var previous: ContinuousClock.Instant?
        var gaps = 0
        var finished = false
        let start = ContinuousClock.now
        if target > 0 {
          player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero,
            toleranceAfter: .zero
          ) { _ in }
        }
        var frames = 0
        while start.duration(to: .now) < .seconds(window + 60) {
          if item.status == .failed {
            print("failed", item.error.map { ($0 as NSError).code } ?? 0)
            exit(1)
          }
          let t = player.currentTime()
          var pts = CMTime.invalid
          if t.seconds >= target, t.seconds < target + window + 5,
            output.hasNewPixelBuffer(forItemTime: t),
            output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: &pts) != nil,
            pts.seconds >= target - 0.05, abs(pts.seconds - t.seconds) < 0.1
          {
            if let previous, previous.duration(to: .now) > .milliseconds(250) {
              gaps += 1
              print("gap", t.seconds, previous.duration(to: .now))
            }
            previous = .now
            if frames == 0 {
              print("frame", target, start.duration(to: .now), "overall", begin.duration(to: .now))
            }
            frames += 1
            if frames % 1440 == 0 { print("progress", pts.seconds) }
            if pts.seconds >= target + window {
              finished = true
              break
            }
          }
          try await Task.sleep(for: .milliseconds(10))
        }
        print("frames", frames, "gaps", gaps)
        guard finished, frames >= 150 else { exit(2) }
      }
      player.pause()
      print("PASS")
    }
  }
#endif
