#if os(macOS)
  import SwiftUI

  @main
  struct MacCinema: App {
    #if WWP_RANGE_TRIAL
    @NSApplicationDelegateAdaptor(TrialDelegate.self) var delegate
    #endif
    var body: some Scene {
      #if WWP_RANGE_TRIAL
      Settings { EmptyView() }
      #else
      catalog
      Settings { MacStorageSettings() }
      #endif
    }

    private var catalog: some Scene {
      Window("WWP", id: "cinema") {
        DesktopCatalog()
          .frame(minWidth: 860, minHeight: 610)
          .preferredColorScheme(.dark)
          .tint(.mint)
      }
      .defaultSize(width: 1120, height: 760)
      .windowResizability(.contentMinSize)
    }
  }

  struct DesktopCatalog: View {
    @StateObject private var account = Account()

    var body: some View {
      OnlineLibrary(account: account)
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NotificationCenter.default.publisher(for: NSWindow.willMiniaturizeNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)) { _ in
        account.lockParentGate()
      }
      .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.screensDidSleepNotification)) { _ in
        account.lockParentGate()
      }
      .onDisappear {
        account.lockParentGate()
      }
    }
  }
#endif

#if os(macOS) && WWP_RANGE_TRIAL
  import AVKit
  import UniformTypeIdentifiers
  @MainActor final class RangeTrialFeed: NSObject, @preconcurrency AVAssetResourceLoaderDelegate {
    let root = CommandLine.arguments[1]
    let total = Int(CommandLine.arguments[2])!
    let size = Int(CommandLine.arguments[3])!
    var waiting = [AVAssetResourceLoadingRequest]()
    var last = -1
    var bytes = Data()
    func resourceLoader(
      _ l: AVAssetResourceLoader,
      shouldWaitForLoadingOfRequestedResource r: AVAssetResourceLoadingRequest
    ) -> Bool {
      if let i = r.contentInformationRequest {
        i.contentType = UTType.mpeg4Movie.identifier
        i.contentLength = Int64(total)
        i.isByteRangeAccessSupported = true
        r.finishLoading()
      } else {
        waiting.append(r)
      }
      return true
    }
    func pump() {
      waiting.removeAll { $0.isCancelled || $0.isFinished }
      for r in waiting {
        guard let d = r.dataRequest else { continue }
        let pos = Int(d.currentOffset)
        let end =
          d.requestsAllDataToEndOfResource
          ? total : min(total, Int(d.requestedOffset) + d.requestedLength)
        if pos >= end {
          r.finishLoading()
          continue
        }
        let step = pos < 8_388_608 ? 262144 : size
        let start = pos / step * step
        let file = URL(fileURLWithPath: root + "/\(start).part")
        let unit = 262144
        let offset = pos / unit * unit
        if last != offset {
          guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
          defer { try? handle.close() }
          let need = min(unit, total - offset)
          guard (try? handle.seek(toOffset: UInt64(offset - start))) != nil,
            let b = try? handle.read(upToCount: need), b.count == need
          else { continue }
          bytes = b
          last = offset
        }
        d.respond(with: bytes.subdata(in: pos - offset..<min(bytes.count, end - offset)))
        if offset + bytes.count >= end { r.finishLoading() }
      }
    }
  }
  @MainActor final class TrialDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    func applicationDidFinishLaunching(_ note: Notification) {
      setbuf(stdout, nil)
      print("trial", CommandLine.arguments.count)
      guard CommandLine.arguments.count == 4 else { exit(64) }
      guard let total = Int(CommandLine.arguments[2]), total >= 8388608,
            CommandLine.arguments[3] == "4194304" else { exit(64) }
      let player = AVPlayer()
      let video = CinemaVideo(player: player).environmentObject(MacSubtitles())
      let window = NSWindow(contentViewController: NSHostingController(rootView: video))
      window.setContentSize(NSSize(width: 860,height: 500))
      window.title = "WWP · 8 路播放测试"
      window.center()
      window.orderFront(nil)
      self.window = window
      Task {
        do { try await play(player) } catch { exit(3) }
      }
    }
    @MainActor func play(_ p: AVPlayer) async throws {
      let feed = RangeTrialFeed()
      let a = AVURLAsset(url: URL(string: "wwplab://localhost/test.mp4")!)
      a.resourceLoader.setDelegate(feed, queue: .main)
      let i = AVPlayerItem(asset: a)
      let o = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
      i.add(o)
      p.replaceCurrentItem(with: i)
      p.isMuted = true
      p.automaticallyWaitsToMinimizeStalling = false
      func now() -> Double { ProcessInfo.processInfo.systemUptime }
      let t = now()
      let seekTest = ProcessInfo.processInfo.environment["WWP_TRIAL_SEEK"] == "1"
      var targets = [300.0, 60.0, 540.0]
      var seeking: (target: Double, start: Double)?
      var nextJump = t+2
      var frameTime = 0.0
      var report = 0.0
      var prev = 0.0
      var advanced = 0.0
      var minute = 0
      var started = false
      var first = 0.0
      var last = 0.0
      var gaps = 0
      var delay = 0.0
      var frames = 0
      let ended = NotificationCenter.default.notifications(
        named: AVPlayerItem.didPlayToEndTimeNotification, object: i)
      let monitor = Task { @MainActor in
        for await _ in NotificationCenter.default.notifications(
          named: AVPlayerItem.playbackStalledNotification, object: i)
        { print("stall", i.currentTime().seconds, now() - t) }
      }
      let done = Task { @MainActor in
        for await _ in ended {
          print(
            "END", i.currentTime().seconds, i.duration.seconds, "frames", frames, "first", first,
            "gaps", gaps, "gapSeconds", delay, "elapsed", now() - t)
          exit(0)
        }
      }
      defer { withExtendedLifetime(feed) {} }
      while now() - t < (seekTest ? 45 : 900) {
        guard getppid() != 1 else { exit(4) }
        feed.pump()
        if i.status == .failed {
          print("failed")
          exit(1)
        }
        if !started
          && (now() - t >= 45 && i.status == .readyToPlay
            || FileManager.default.fileExists(atPath: feed.root + ".ready"))
        {
          started = true
          print("play", now() - t)
          p.play()
        }
        if started && p.rate == 0 && i.status == .readyToPlay && !i.isPlaybackBufferEmpty
          && i.currentTime().seconds < i.duration.seconds - 0.1
        {
          p.play()
        }
        if seekTest, first > 0, seeking == nil, now() >= nextJump {
          guard !targets.isEmpty else { p.pause(); exit(0) }
          let target = targets.removeFirst()
          seeking = (target,now())
          p.seek(to: CMTime(seconds: target,preferredTimescale: 600), toleranceBefore: .zero,toleranceAfter: .zero) { _ in }
        }
        let time = i.currentTime()
        if now() - report > 0.5 {
          report = now()
          print("position", time.seconds)
        }
        if started && time.seconds > prev {
          if advanced > 0 && now() - advanced > 0.25 {
            print(
              "clockStop", prev, now() - advanced, "lost", now() - advanced - (time.seconds - prev))
          }
          prev = time.seconds
          advanced = now()
        }
        if time.seconds > Double(minute + 1) * 60 {
          minute += 1
          print("minute", minute, "elapsed", now() - t, "gaps", gaps, "delay", delay)
        }
        if started && o.hasNewPixelBuffer(forItemTime: time),
          o.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil
        {
          let tick = now()
          if let jump = seeking, time.seconds >= jump.target, time.seconds < jump.target+1 {
            print("seek", jump.target, "firstDecodedSeconds", tick-jump.start)
            seeking = nil
            nextJump = tick+1
          }
          frames += 1
          if last == 0 {
            first = tick - t
            print("first", first, "duration", i.duration.seconds)
          } else if tick - last > 0.25 {
            gaps += 1
            delay += tick - last
            print("gap", time.seconds, tick - last, "clock", time.seconds - frameTime)
          }
          frameTime = time.seconds
          last = tick
          if time.seconds >= 600 {
            print(
              "END", time.seconds, "elapsed", tick - t, "first", first, "frames", frames, "gaps",
              gaps, "excess", tick - t - first - time.seconds)
            p.pause()
            exit(0)
          }
        }
        try await Task.sleep(for: .milliseconds(10))
      }
      monitor.cancel()
      done.cancel()
      exit(2)
    }
  }

#endif
