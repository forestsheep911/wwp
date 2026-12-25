#if os(iOS)
import AVKit
import CoreImage
import MediaPlayer
import Combine
import SwiftUI
import UniformTypeIdentifiers

extension AVPlayer {
    // AVPlayer also reports a paused state when the item fails or a picker opens.
    static let playbackIntent = Notification.Name("WWP.PlaybackIntent")

    @MainActor func pauseFromControls(showsNotice: Bool = false) {
        #if DEBUG && targetEnvironment(simulator)
        // Simulate a pause from a system transport without the in-app intent notification.
        if ProcessInfo.processInfo.arguments.contains("-externalPause") { pause(); return }
        #endif
        NotificationCenter.default.post(name: Self.playbackIntent, object: self, userInfo: ["paused": true, "showsNotice": showsNotice])
        pause()
    }

    @MainActor func hasBufferedMedia(at seconds: Double, through clock: CMTime? = nil) -> Bool {
        guard seconds.isFinite, let item = currentItem else { return false }
        let point = CMTime(seconds: seconds, preferredTimescale: 600)
        // A pending seek can publish a sub-tick placeholder (observed 1/3000 s)
        // at the destination while the last decoded frame is still on screen.
        var ranges = item.loadedTimeRanges
        #if DEBUG && targetEnvironment(simulator)
        // Simulate one buffered frame followed by a gap, without altering AVPlayer's clock.
        if (2160..<2190).contains(seconds), ProcessInfo.processInfo.arguments.contains("-partialJumpRange") {
            ranges.append(NSValue(timeRange: CMTimeRange(start: point, duration: CMTime(value: 1, timescale: 30))))
        }
        #endif
        return ranges.contains {
            let range = $0.timeRangeValue
            return range.duration >= CMTime(value: 1, timescale: 600)
                && range.containsTime(point) && (clock.map { range.containsTime($0) } ?? true)
        }
    }
}

extension AVPlayer {
    // AVPlayer can advance its clock during a seek before the requested media arrives.
    @MainActor func controlPosition(_ pending: Double?) -> Double {
        let clock = currentTime()
        if let pending, !hasBufferedMedia(at: pending, through: clock) { return pending }
        return clock.seconds
    }

    static let scrubBegan = Notification.Name("WWP.ScrubBegan")

    // A blocked request far ahead can keep play() waiting even after undo.
    // Only bypass that wait on an explicit play action with continuous media
    // at the current position for at least three seconds at the chosen rate.
    @MainActor func resumeFromControls(showsNotice: Bool = false) {
        NotificationCenter.default.post(name: Self.playbackIntent, object: self, userInfo: ["paused": false, "showsNotice": showsNotice])
        let position = currentTime()
        let speed = defaultRate
        // A completed local item stays on its last frame until explicitly rewound.
        if let item = currentItem, item.status == .readyToPlay,
           (item.asset as? AVURLAsset)?.url.isFileURL == true,
           item.duration.isNumeric, item.duration.seconds > 0,
           position.isNumeric, position >= item.duration {
            jumpToTime(0)
            play()
            return
        }
        if let item = currentItem, item.status == .readyToPlay, speed > 0,
           item.loadedTimeRanges.contains(where: { value in
               let range = value.timeRangeValue
               let remaining = CMTimeRangeGetEnd(range).seconds - position.seconds
               return range.containsTime(position) && remaining.isFinite && remaining >= 3 * Double(speed)
           }) {
            playImmediately(atRate: speed)
        } else {
            play()
        }
    }
}

enum PlaybackAudioPause: String {
    case chapter = "本集已结束，继续播放"
    case timer = "定时已到，继续播放"
    case backgrounded = "视频已就绪，点击播放"
    case disconnected = "音频设备已断开，继续播放"
    case interrupted = "播放已中断，继续播放"

    var narrowReason: String {
        switch self {
        case .disconnected: "设备断开"
        case .interrupted: "音频中断"
        case .timer: "定时已到"
        case .chapter: "本集结束"
        case .backgrounded: "已就绪"
        }
    }

    var compactReason: String {
        switch self {
        case .disconnected: "音频设备已断开"
        case .interrupted: "音频中断，已暂停"
        case .timer: "定时已到"
        case .chapter: "本集已结束"
        case .backgrounded: "视频已就绪"
        }
    }
}

// Keep publisher identity stable across progress updates while delivery is
// queued on the main thread. Each view still owns its own subscription.
private let audioPauses: AnyPublisher<PlaybackAudioPause, Never> = {
    let interruptions = NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
        .filter { note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? NSNumber
            return type?.uintValue == AVAudioSession.InterruptionType.began.rawValue
        }
        .map { _ in PlaybackAudioPause.interrupted }
    return NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
        .filter { note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber
            return reason?.uintValue == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        }
        .map { _ in PlaybackAudioPause.disconnected }
        .merge(with: interruptions)
        .receive(on: DispatchQueue.main)
        .eraseToAnyPublisher()
}()

#if DEBUG && targetEnvironment(simulator)
@MainActor func simulateAudioDisconnect() {
    NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification,
        object: AVAudioSession.sharedInstance(),
        userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
}
#endif

private struct ResumeAudioButton: View {
    let player: AVPlayer
    let reason: PlaybackAudioPause
    @Binding var paused: PlaybackAudioPause?
    @State private var attempted = false
    @State private var waiting = false

    let consumeTap: () -> Void

    private func resume() {
        consumeTap()
        #if DEBUG && targetEnvironment(simulator)
        let simulateBusy = !attempted && ProcessInfo.processInfo.arguments.contains("-simulateBusyAudio")
        #endif
        attempted = true
        #if DEBUG && targetEnvironment(simulator)
        if simulateBusy { return }
        #endif
        player.resumeFromControls()
    }

    var body: some View {
        ZStack {
            if !waiting {
                // A button can fire after dragging inside its bounds. Only accept a tap.
                Label(attempted ? "播放未恢复，点此重试" : reason.rawValue, systemImage: "play.fill")
                    .font(.callout.bold()).padding()
                    .foregroundStyle(.white).background(.black.opacity(0.85), in: Capsule())
                    .contentShape(Capsule())
                    .onTapGesture(perform: resume)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { resume() }
                    .accessibilityIdentifier("resumeAudio")
            }
        }
        .onReceive(player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)) { _ in
            // A play request can leave the player paused. Only dismiss after playback starts.
            waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            if player.timeControlStatus == .playing { paused = nil }
        }
    }
}

private struct PlaybackAudioGuard: ViewModifier {
    @EnvironmentObject private var session: PlaybackDisplaySession
    let player: AVPlayer?
    let ready: Bool
    @Binding var paused: PlaybackAudioPause?
    let cancelResume: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(audioPauses.merge(with: session.timerExpired)) { reason in
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-disconnectDuringBoost") {
                    NSLog("Playback audio guard received %@", reason.rawValue)
                }
                #endif
                session.speedPanelOpen = false
                paused = reason
                player?.pause()
                cancelResume()
            }
            .environment(\.audioResumePrompt, ready && !session.speedPanelOpen ? $paused : nil)
    }
}

extension View {
    func pauseOnAudioLoss(_ player: AVPlayer?, ready: Bool, paused: Binding<PlaybackAudioPause?>,
                           cancelResume: @escaping () -> Void) -> some View {
        modifier(PlaybackAudioGuard(player: player, ready: ready, paused: paused, cancelResume: cancelResume))
    }
}

extension EnvironmentValues {
    @Entry fileprivate var audioResumePrompt: Binding<PlaybackAudioPause?>? = nil
    @Entry var repeatCurrentFile: Binding<Bool>? = nil
    @Entry var hasFollowingFile = false
    @Entry var partialRewindChapters: Work.DisplayChapters? = nil
    @Entry var pendingPlaybackJump: Double? = nil
    @Entry fileprivate var playbackLock: Binding<Bool>? = nil
    @Entry fileprivate var playbackHidden: Binding<Bool> = .constant(false)
}

private struct PlaybackIdleMonitor: UIViewRepresentable {
    let player: AVPlayer
    @Binding var hidden: Bool

    final class Monitor: UIView {
        var check: Task<Void, Never>?
        weak var player: AVPlayer?
        var lastActivity = ContinuousClock.now

        var presenting: Bool {
            var responder: UIResponder? = next
            while let current = responder {
                if let controller = current as? UIViewController {
                    return controller.presentedViewController != nil
                }
                responder = current.next
            }
            return false
        }
    }

    func makeUIView(context: Context) -> Monitor {
        let view = Monitor()
        view.isUserInteractionEnabled = false
        view.check = Task { @MainActor [weak view, binding = $hidden] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let view, let player = view.player else { continue }
                if view.window?.windowScene?.activationState != .foregroundActive ||
                    view.presenting || player.timeControlStatus != .playing {
                    view.lastActivity = .now
                    continue
                }
                if !(binding.wrappedValue), view.lastActivity.duration(to: .now) >= .seconds(5) {
                    binding.wrappedValue = true
                }
            }
        }
        return view
    }

    func updateUIView(_ view: Monitor, context: Context) {
        if view.player !== player {
            view.player = player
            view.lastActivity = .now
        }
    }

    static func dismantleUIView(_ view: Monitor, coordinator: ()) {
        view.check?.cancel()
    }
}

@MainActor final class PlaybackDisplaySession: ObservableObject {
    struct Shot: Identifiable {
        let id = UUID()
        let frame: CIImage
        let seconds: Double
        let asset: AVAsset
    }
    @Published var shot: Shot?
    @Published private(set) var sleepDeadline: ContinuousClock.Instant?
    let timerExpired = PassthroughSubject<PlaybackAudioPause, Never>()
    let rewindLimit = PassthroughSubject<(AVPlayer, Double), Never>()
    private var timerTask: Task<Void, Never>?

    @Published private(set) var chapterStop: Range<Double>?
    @Published private var fileStopStart: Double?
    var stopAfterFile: Bool { fileStopStart != nil }
    var episodeStopActive: Bool { stopAfterFile || chapterStop != nil }

    func stopAtFileEnd(from start: Double) {
        setSleepTimer(seconds: nil)
        fileStopStart = start
    }

    func handleEpisodeSeek(to target: Double) {
        if let range = chapterStop, !range.contains(target) { cancelChapterStop() }
        if let start = fileStopStart, target < start { fileStopStart = nil }
    }

    private var chapterObserver: AnyCancellable?

    func cancelChapterStop() {
        guard chapterStop != nil else { return }
        chapterObserver = nil
        chapterStop = nil
    }

    func stopAtChapter(_ range: Range<Double>, player: AVPlayer) {
        let seconds = range.upperBound
        guard let item = player.currentItem, seconds.isFinite, seconds > 0,
              seconds < item.duration.seconds else { return }
        setSleepTimer(seconds: nil)
        chapterStop = range
        let boundary = CMTime(seconds: seconds, preferredTimescale: 600)
        let token = player.addBoundaryTimeObserver(forTimes: [NSValue(time: boundary)], queue: .main) {
            [weak self, weak player, weak item] in
            MainActor.assumeIsolated {
                guard let self, let player, let item, player.currentItem === item,
                      self.chapterStop == range else { return }
                self.cancelChapterStop()
                player.pause()
                self.timerExpired.send(.chapter)
            }
        }
        chapterObserver = AnyCancellable { [weak player] in player?.removeTimeObserver(token) }
    }

    func setSleepTimer(seconds: Int?) {
        if stopAfterFile { fileStopStart = nil }
        cancelChapterStop()
        timerTask?.cancel()
        timerTask = nil
        sleepDeadline = nil
        guard let seconds else { return }
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        sleepDeadline = deadline
        timerTask = Task { [weak self] in
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            guard let self, !Task.isCancelled, sleepDeadline == deadline else { return }
            sleepDeadline = nil
            timerTask = nil
            // Preserve the pause if a new episode is loading between player views.
            if sessionAudioObserver != nil && audioPause == nil { audioPause = .timer }
            timerExpired.send(.timer)
        }
    }

    deinit { timerTask?.cancel() }

    @Published var fill = false
    @Published var windowed = false
    @Published var tabletRotated = false
    @Published var subtitlePanelOpen = false
    @Published var speedPanelOpen = false
    // An episode change replaces StreamPlayer. Keep the audio pause until
    // playback actually resumes or the viewer leaves the playback session.
    @Published var audioPause: PlaybackAudioPause?
    private var sessionAudioObserver: AnyCancellable?

    func beginStreaming() {
        // The outgoing player's guard disappears before the next cover mounts.
        // Keep observing even when there is no AVPlayer to pause yet.
        guard sessionAudioObserver == nil else { return }
        sessionAudioObserver = audioPauses.sink { [weak self] reason in
            guard let self else { return }
            lockNextEpisode = false
            if audioPause != reason { audioPause = reason }
        }
    }

    // An explicit pause follows episode changes, including a new AVPlayer.
    // Only leaving the viewing session clears it without a resume action.
    var pausedByViewer = false
    var lockNextEpisode = false
    @Published var mutedOutput: (outputs: Set<String>, level: Float)?
    weak var scene: UIWindowScene?
    private var original: UIInterfaceOrientationMask?
    private var minimizedOrientation: UIInterfaceOrientationMask?

    // Only undo a rotation requested by the player. Physical rotations and
    // iPad's in-video transform should leave the browsing window untouched.
    func setMinimized(_ minimized: Bool) {
        guard let scene, UIDevice.current.userInterfaceIdiom == .phone else { return }
        let bounds = scene.coordinateSpace.bounds
        let current: UIInterfaceOrientationMask = bounds.width > bounds.height ? .landscape : .portrait
        let target: UIInterfaceOrientationMask
        if minimized {
            guard let original else { return }
            self.original = nil
            guard original != current else { return }
            minimizedOrientation = current
            target = original
        } else {
            guard let minimizedOrientation else { return }
            self.minimizedOrientation = nil
            guard minimizedOrientation != current else { return }
            original = current
            target = minimizedOrientation
        }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: target)) { [weak self] _ in
            self?.rejected = true
        }
    }
    @Published var rejected = false

    func resetTabletRotation() {
        // Avoid presenting the popover while the rotated sheet is dismissing.
        if tabletRotated { subtitlePanelOpen = false }
        tabletRotated = false
    }

    func rotateVideo() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            tabletRotated.toggle()
            return
        }
        guard let scene else { return }
        let bounds = scene.coordinateSpace.bounds
        let landscape = bounds.width > bounds.height
        if original == nil { original = landscape ? .landscape : .portrait }
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .portrait : .landscape)) { [weak self] _ in
            self?.rejected = true
        }
    }

    func restore() {
        fill = false
        windowed = false
        tabletRotated = false
        speedPanelOpen = false
        subtitlePanelOpen = false
        setSleepTimer(seconds: nil)
        sessionAudioObserver = nil
        audioPause = nil
        pausedByViewer = false
        lockNextEpisode = false
        mutedOutput = nil
        rejected = false
        minimizedOrientation = nil
        if let original { scene?.requestGeometryUpdate(.iOS(interfaceOrientations: original)) }
        original = nil
    }
}

private struct PlaybackRotation: UIViewRepresentable {
    final class Anchor: UIView {
        var session: PlaybackDisplaySession?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let scene = window?.windowScene { session?.scene = scene }
        }
    }

    let session: PlaybackDisplaySession
    func makeUIView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.session = session
        anchor.isUserInteractionEnabled = false
        return anchor
    }
    func updateUIView(_ view: Anchor, context: Context) {}
}

private struct PlaybackTouchLock: ViewModifier {
    @Environment(\.minimizedAsset) private var minimizedAsset
    @Binding var hidden: Bool
    let player: AVPlayer?
    @Binding var locked: Bool
    let buffering: Bool
    let ratePreference: Binding<Float>?
    @EnvironmentObject private var display: PlaybackDisplaySession
    @State private var dimmed = false
    @AppStorage("autoHidePlayback") private var autoHide = true
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @GestureState private var touching = false

    func body(content: Content) -> some View {
        content
            .allowsHitTesting(!locked)
            .accessibilityHidden(locked)
            .background { PlaybackRotation(session: display) }
            .alert("无法切换屏幕方向", isPresented: $display.rejected) {
                Button("好", role: .cancel) {}
            } message: {
                Text("请检查系统的竖排方向锁定，再旋转手机。")
            }
            .overlay(alignment: .leading) {
                if player != nil && locked && !display.speedPanelOpen {
                    Button {
                        dimmed = false
                        locked = false
                    } label: {
                        Image(systemName: "lock.fill")
                            .font(.headline).dynamicTypeSize(...DynamicTypeSize.xxxLarge).foregroundStyle(Color.mint)
                            .frame(width: 44, height: 44)
                            .background(.black.opacity(0.7), in: Circle())
                    }
                    .accessibilityLabel("解锁播放控制")
                    .accessibilityIdentifier("unlockPlayback")
                    .opacity(dimmed ? 0.45 : 1)
                    .padding(.leading, 16)
                }
            }
            // Cover the entire player, including the outer episode, rotation and lock controls.
            .disabled(display.speedPanelOpen)
            .allowsHitTesting(!display.speedPanelOpen)
            .accessibilityHidden(display.speedPanelOpen)
            .overlay {
                if display.speedPanelOpen, let player, !display.windowed, !locked, !hidden {
                    PlaybackSpeedPanel(player: player, preference: ratePreference, presented: $display.speedPanelOpen)
                        .transition(.identity)
                }
            }
            .allowsHitTesting(display.shot == nil)
            .accessibilityHidden(display.shot != nil)
            .overlay {
                if let shot = display.shot {
                    FramePreview(frame: shot.frame, seconds: shot.seconds, asset: shot.asset) {
                        hidden = false
                        display.shot = nil
                    }
                        .id(shot.id)
                        .background(Color.black.ignoresSafeArea())
                }
            }
            .onChange(of: player) { display.shot = nil }
            .onDisappear { display.shot = nil }
            // Close on loss of eligibility, never from an older panel's disappearance.
            .onChange(of: player == nil || display.windowed || locked || hidden) { _, blocked in
                if blocked { display.speedPanelOpen = false }
            }
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($touching) { _, state, _ in state = true }, including: autoHide ? .all : .subviews)
            .background {
                if autoHide, display.shot == nil, !buffering, !display.speedPanelOpen, !display.subtitlePanelOpen, !locked, !hidden, !voiceOver, !touching, let player {
                    PlaybackIdleMonitor(player: player, hidden: $hidden)
                }
            }
            .interactiveDismissDisabled(locked)
            .onChange(of: player, initial: true) {
                // Loading and retry controls must remain usable until a new player is ready.
                hidden = false
                dimmed = false
                locked = player != nil && display.lockNextEpisode
                if player != nil { display.lockNextEpisode = false }
            }
            .environment(\.playbackLock, player == nil ? nil : $locked)
            .environment(\.playbackHidden, $hidden)
            .statusBarHidden(hidden && minimizedAsset == nil)
            .persistentSystemOverlays(hidden && minimizedAsset == nil ? .hidden : .automatic)
            .task(id: locked) {
                guard locked else { return }
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-simulateAudioInterruption") {
                    let center = NotificationCenter.default
                    for type in [AVAudioSession.InterruptionType.began, .ended] {
                        center.post(name: AVAudioSession.interruptionNotification, object: AVAudioSession.sharedInstance(),
                                    userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
                    }
                }
                #endif
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                dimmed = true
            }
    }
}

extension View {
    func playbackTouchLock(_ player: AVPlayer?, locked: Binding<Bool>, hidden: Binding<Bool>, buffering: Bool = false,
                           ratePreference: Binding<Float>? = nil) -> some View {
        modifier(PlaybackTouchLock(hidden: hidden, player: player, locked: locked, buffering: buffering, ratePreference: ratePreference))
            .modifier(TabletPlaybackWindow())
    }
}

private func episodeRewindFloor(at current: Double, in episodes: [Work.ShortEpisode], fallback: Work.DisplayChapters?) -> Double {
    let start = episodes.last(where: { $0.start <= current })?.start ?? fallback?.progress(at: current)?.episode.start
    return Work.rewindFloor(start: start, at: current)
}

struct JumpButton: View {
    @EnvironmentObject private var display: PlaybackDisplaySession
    @Environment(\.partialRewindChapters) private var partialChapters
    let episodes: [Work.ShortEpisode]
    @Environment(\.pendingPlaybackJump) private var pendingJump
    let player: AVPlayer
    let forward: Bool
    let onSelect: () -> Void
    var body: some View {
        Button {
            onSelect()
            let seconds = player.controlPosition(pendingJump)
            guard seconds.isFinite, let end = player.currentItem?.duration.seconds, end.isFinite, end > 0 else { return }
            let lower = forward ? 0 : episodeRewindFloor(at: seconds, in: episodes, fallback: partialChapters)
            let target = forward ? min(end, seconds + 10) : max(lower, seconds - 10)
            if target != seconds { player.jumpToTime(target, source: .step) }
            if !forward && target == lower { display.rewindLimit.send((player, lower)) }
        } label: {
            Label(forward ? "快进十秒" : "后退十秒", systemImage: forward ? "goforward.10" : "gobackward.10")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(forward ? "快进十秒" : "后退十秒")
        .accessibilityIdentifier(forward ? "skip" : "rewind")
    }
}

// Render timed text in the same overlay as local files so it remains visible
// above letterboxing and the SwiftUI VideoPlayer controls.
@MainActor
final class MobileSubtitleOutput: NSObject, ObservableObject, AVPlayerItemLegibleOutputPushDelegate {
    @Published private(set) var text = ""
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemLegibleOutput?

    func attach(_ next: AVPlayerItem?) {
        if let next, next === item { return }
        if let output {
            output.setDelegate(nil, queue: nil)
            item?.remove(output)
        }
        item = next
        output = nil
        clear()
        guard let next else { return }
        let sink = AVPlayerItemLegibleOutput()
        sink.suppressesPlayerRendering = true
        sink.setDelegate(self, queue: .main)
        next.add(sink)
        output = sink
    }

    func clear() { text = "" }

    nonisolated func legibleOutput(_ output: AVPlayerItemLegibleOutput,
                                   didOutputAttributedStrings strings: [NSAttributedString],
                                   nativeSampleBuffers: [Any], forItemTime itemTime: CMTime) {
        MainActor.assumeIsolated {
            guard self.output === output, let item, !EmbeddedSubtitles.isMuted(item) else { return }
            text = strings.map(\.string).joined(separator: "\n")
        }
    }
}

private func episodeWindow(at time: Double, in episodes: [Work.ShortEpisode], duration: Double = .infinity)
    -> (number: Int, range: Range<Double>)? {
    guard let part = episodes.last(where: { $0.start <= time }), let number = part.number,
          part.start >= 0, time.isFinite else { return nil }
    let next = episodes.first(where: { $0.start > part.start })?.start ?? duration
    let explicit = part.end.flatMap { $0.isFinite && $0 > part.start ? $0 : nil }
    let end = min(duration, next, explicit ?? duration)
    guard time < end, episodes.count > 1 || part.start > 0 || end < duration else { return nil }
    return (number, part.start..<end)
}

private func crossesEpisode(from origin: Double, to target: Double, in episodes: [Work.ShortEpisode]) -> Bool {
    guard let source = episodeWindow(at: origin, in: episodes),
          let destination = episodeWindow(at: target, in: episodes) else { return false }
    return source.range.lowerBound != destination.range.lowerBound
}

private func episodeTime(at target: Double, in episodes: [Work.ShortEpisode]) -> String? {
    guard let (number, range) = episodeWindow(at: target, in: episodes) else { return nil }
    return "第 \(number) 集 · " + History.clock(target - range.lowerBound)
}

struct RotatedPlaybackSheet<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { bounds in
            content()
                .frame(width: bounds.size.height, height: bounds.size.width)
                .rotationEffect(.degrees(90))
                .position(x: bounds.size.width / 2, y: bounds.size.height / 2)
        }
        .presentationDetents([.large])
    }
}

private struct SleepCountdown: View {
    let deadline: ContinuousClock.Instant

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let remaining = ContinuousClock.now.duration(to: deadline).components
            let seconds = max(0, Int(remaining.seconds) + (remaining.attoseconds > 0 ? 1 : 0))
            Text(String(format: "%02d:%02d", seconds / 60, seconds % 60)).monospacedDigit()
        }
    }
}

private struct MobileTimeJump: View {
    @Environment(\.pendingPlaybackJump) private var pendingJump
    @EnvironmentObject private var display: PlaybackDisplaySession
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.hasFollowingFile) private var hasFollowingFile
    let episodes: [Work.ShortEpisode]
    let player: AVPlayer
    private struct JumpContext: Identifiable {
        let id = UUID()
        let position: Double
        let duration: Double
        let episode: Range<Double>?
    }
    @State private var relative = false
    @State private var context: JumpContext?
    @State private var showingSteps = false
    @State private var timerExpanded = false
    // A retained input action must not keep the previous stream alive after dismissal.
    private final class JumpItem {
        weak var value: AVPlayerItem?
        init(_ item: AVPlayerItem) { value = item }
    }
    @State private var item: JumpItem?
    @State private var resume = false
    @State private var input = ""
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var phase

    private func inputRange(_ snapshot: JumpContext) -> Range<Double> {
        if relative, let episode = snapshot.episode { return episode }
        return 0..<snapshot.duration
    }

    private func targetTime(_ snapshot: JumpContext) -> Double? {
        let range = inputRange(snapshot)
        guard let seconds = PlaybackTime.seconds(input, duration: range.upperBound - range.lowerBound),
              range.contains(range.lowerBound + seconds) else { return nil }
        return range.lowerBound + seconds
    }

    @ViewBuilder private func timeScope(_ snapshot: JumpContext) -> some View {
        if snapshot.episode != nil {
            Picker("时间范围", selection: $relative) {
                Text("整段视频").tag(false)
                Text("本集").tag(true)
            }.pickerStyle(.segmented).accessibilityIdentifier("jumpScope")
        }
    }

    private func submit() {
        guard let item = item?.value, player.currentItem === item, item.status == .readyToPlay,
              let snapshot = context, let target = targetTime(snapshot),
              item.duration.seconds.isFinite, target < item.duration.seconds else { return }
        player.jumpToTime(target, source: .timeEntry(origin: snapshot.position))
        context = nil
    }

    var body: some View {
        Button {
            guard let current = player.currentItem, current.status == .readyToPlay,
                  current.duration.seconds.isFinite, current.duration.seconds > 0 else { return }
            item = JumpItem(current)
            let duration = current.duration.seconds
            input = ""
            resume = player.timeControlStatus != .paused
            player.pause()
            let seconds = player.controlPosition(pendingJump)
            let position = seconds.isFinite ? min(duration, max(0, seconds)) : 0
            relative = false
            let episode = episodeWindow(at: position, in: episodes, duration: duration)?.range
            context = JumpContext(position: position, duration: duration, episode: episode)
        } label: {
            Group {
                if display.episodeStopActive {
                    Image(systemName: "pause.circle.fill").foregroundStyle(.mint)
                } else if let deadline = display.sleepDeadline {
                    VStack(spacing: 1) {
                        Image(systemName: "moon.zzz.fill").font(.system(size: 14))
                        SleepCountdown(deadline: deadline).font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.mint)
                } else {
                    Image(systemName: "clock.arrow.circlepath").foregroundStyle(.white)
                }
            }
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("跳到指定时间或定时停止").accessibilityIdentifier("timeJump")
        .accessibilityValue(display.episodeStopActive ? "本集结束时暂停" : (display.sleepDeadline == nil ? "未开启定时" : "定时已开启"))
        .keyboardShortcut("j", modifiers: .command)
        .accessibilityAction(named: "快进或后退十秒") { showingSteps = true }
        .highPriorityGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            showingSteps = true
        })
        .popover(isPresented: $showingSteps) {
            // The system popover stays in device coordinates when only the video turns.
            let turned = display.tabletRotated && !display.windowed
            let layout = turned ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                JumpButton(episodes: episodes, player: player, forward: false) { showingSteps = false }
                    .rotationEffect(.degrees(turned ? 90 : 0))
                JumpButton(episodes: episodes, player: player, forward: true) { showingSteps = false }
                    .rotationEffect(.degrees(turned ? 90 : 0))
            }
            .labelStyle(.iconOnly)
            .font(.title2)
            .padding(8)
            .presentationCompactAdaptation(.popover)
        }
        .onReceive(audioPauses.merge(with: display.timerExpired)) { _ in resume = false }
        .sheet(item: $context, onDismiss: {
            defer { item = nil; resume = false }
            if resume, phase == .active, let item = item?.value, player.currentItem === item,
               item.status == .readyToPlay { player.play() }
        }) { snapshot in
            Group {
                if display.tabletRotated && !display.windowed {
                    RotatedPlaybackSheet { rotatedEntry(snapshot) }
                } else {
                    standardEntry(snapshot)
                }
            }
            #if DEBUG && targetEnvironment(simulator)
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-simulateAudioDisconnect") else { return }
                simulateAudioDisconnect()
            }
            #endif
        }
    }

    @ViewBuilder private var episodeTimer: some View {
        if let context {
            if let range = context.episode, range.upperBound < context.duration {
                Button("本集结束时暂停") {
                    display.stopAtChapter(range, player: player)
                    self.context = nil
                }
            } else if hasFollowingFile && (context.episode != nil || episodes.isEmpty ||
                (episodes.count == 1 && episodes[0].start == 0 &&
                 !Work.pastEpisodeEnd(start: 0, end: episodes[0].end, at: context.position))) {
                Button("本集结束时暂停") {
                    display.stopAtFileEnd(from: context.episode?.lowerBound ?? 0)
                    self.context = nil
                }
            }
        }
    }

    @ViewBuilder private var minuteTimers: some View {
        ForEach([15, 30, 45, 60], id: \.self) { minutes in
            Button("\(minutes) 分钟") {
                display.setSleepTimer(seconds: minutes * 60)
                context = nil
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-testSleepTimer") {
            Button("6 秒") {
                display.setSleepTimer(seconds: 6)
                context = nil
            }
        }
        #endif
    }

    @ViewBuilder private var cancelTimer: some View {
        if display.sleepDeadline != nil || display.episodeStopActive {
            Button("取消定时", role: .destructive) {
                display.setSleepTimer(seconds: nil)
                timerExpanded = false
            }
        }
    }

    private var timerLabel: some View {
        HStack {
            Label("定时停止", systemImage: "moon.zzz")
            Spacer()
            if display.episodeStopActive { Text("本集结束") }
            else if let deadline = display.sleepDeadline {
                SleepCountdown(deadline: deadline)
            } else { Text("未开启") }
        }.frame(minHeight: 44)
    }

    private var sleepTimer: some View {
        Menu {
            episodeTimer
            minuteTimers
            cancelTimer
        } label: { timerLabel }
            .accessibilityIdentifier("sleepTimer")
    }

    // Read the sheet's text size here. The presenting toolbar caps Dynamic Type.
    private struct MinuteGrid<Content: View>: View {
        @Environment(\.dynamicTypeSize) private var size
        @ViewBuilder let content: () -> Content

        var body: some View {
            let count = size.isAccessibilitySize ? 1 : 2
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), spacing: 10) {
                content()
            }
        }
    }

    private struct TimerOptionStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            let tint: Color = configuration.role == .destructive ? .red : .mint
            configuration.label
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(tint)
                .background(tint.opacity(configuration.isPressed ? 0.32 : 0.12), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }
    }

    private var rotatedTimer: some View {
        VStack(spacing: 8) {
            Button { timerExpanded.toggle() } label: {
                HStack {
                    timerLabel
                    Image(systemName: timerExpanded ? "chevron.up" : "chevron.down")
                }.contentShape(Rectangle())
            }
            .accessibilityIdentifier("sleepTimer")
            .accessibilityHint(timerExpanded ? "收起定时选项" : "展开定时选项")
            if timerExpanded {
                VStack(spacing: 10) {
                    episodeTimer
                    MinuteGrid {
                        minuteTimers
                    }
                    cancelTimer
                }
                .buttonStyle(TimerOptionStyle())
            }
        }.onDisappear { timerExpanded = false }
    }

    private func timeExample(_ duration: Double) -> some View {
        let seconds = duration > 90 ? 90 : duration > 10 ? 10 : duration > 1 ? 1 : 0
        let example = "例如 \(seconds)、" + History.clock(Double(seconds))
        return Text(duration > 3750 ? example + " 或 1:02:30" : example)
            .foregroundStyle(.secondary).accessibilityIdentifier("timeExample")
    }

    @ViewBuilder private func timeFeedback(_ snapshot: JumpContext) -> some View {
        let range = inputRange(snapshot)
        let duration = range.upperBound - range.lowerBound
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
        if text.isEmpty {
            timeExample(duration)
        } else if let target = targetTime(snapshot) {
            let crossing = crossesEpisode(from: snapshot.position, to: target, in: episodes)
            Text((relative ? "整段位置 " : crossing ? "跨集跳到 " : "将跳到 ") + History.clock(target)).monospacedDigit()
                .foregroundStyle(.mint).accessibilityIdentifier("jumpPreview")
            if let episode = episodeTime(at: target, in: episodes) {
                Text(episode).monospacedDigit().accessibilityIdentifier("jumpTargetEpisode")
            }
        } else if PlaybackTime.parse(text) != nil {
            // Whole-second input must stay strictly before the actual media end.
            let latest = max(0, duration.rounded(.up) - 1)
            let clock = History.clock(latest)
            HStack(spacing: 12) {
                Text((relative ? "本集最晚 " : "最晚可跳到 ") + clock)
                    .foregroundStyle(.orange).accessibilityIdentifier("jumpRangeError")
                Button {
                    input = clock
                } label: {
                    Text("填入").bold().fixedSize().frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(.mint)
                .accessibilityLabel("填入 " + clock)
                .accessibilityHint("确认后点跳转")
                .accessibilityIdentifier("fillLatestTime")
            }
        } else if text.hasSuffix(":"), PlaybackTime.parse(text + "0") != nil {
            Text("请继续输入时间").foregroundStyle(.secondary).accessibilityIdentifier("jumpIncomplete")
        } else {
            Text("请输入秒数、分:秒或时:分:秒").foregroundStyle(.orange)
                .accessibilityIdentifier("jumpFormatError")
        }
    }

    private func rotatedEntry(_ snapshot: JumpContext) -> some View {
        let duration = snapshot.duration
        return ScrollView {
            VStack(spacing: 8) {
                HStack {
                    Button("取消") { context = nil }.accessibilityIdentifier("cancelTime")
                    Spacer()
                    Text("跳到指定时间").font(.headline).multilineTextAlignment(.center)
                    Spacer()
                    Button("跳转", action: submit).accessibilityIdentifier("submitTime")
                        .disabled(targetTime(snapshot) == nil)
                }.frame(minHeight: 44)
                Text("当前 " + History.clock(snapshot.position) + " / " + History.clock(duration))
                    .accessibilityIdentifier("jumpPosition")
                rotatedTimer
                if let episode = episodeTime(at: snapshot.position, in: episodes) {
                    let current = Text(episode).accessibilityIdentifier("jumpCurrentEpisode")
                    ViewThatFits(in: .horizontal) {
                        HStack {
                            current.fixedSize()
                            Spacer()
                            timeScope(snapshot).frame(width: 220)
                        }
                        VStack { current; timeScope(snapshot) }
                    }
                }
                HStack {
                    Text(input.isEmpty ? (relative ? "输入本集时间" : episodes.count > 1 ? "输入整段视频的时间" : "秒数、分:秒或时:分:秒") : input)
                        .font(input.isEmpty ? .body : .title).accessibilityIdentifier("timeInput")
                    Spacer()
                    Button { input = "" } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("清空时间").accessibilityIdentifier("clearTime")
                }.padding(.horizontal).background(.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
                ZStack {
                    if episodes.count > 1 {
                        VStack(spacing: 8) {
                            Text("将跳到 00:00")
                            Text("第 1 集 · 00:00")
                        }.hidden().accessibilityHidden(true)
                    }
                    VStack(spacing: 8) {
                        timeFeedback(snapshot)
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(["1","2","3","4","5","6","7","8","9",":","0","退格"], id: \.self) { key in
                        Button {
                            if key == "退格" {
                                if !input.isEmpty { input.removeLast() }
                            } else if input.count < 10 { input += key }
                        } label: {
                            Text(key).font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 48)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("timeKey" + key)
                    }
                }
            }.monospacedDigit().padding(.horizontal).padding(.vertical, 8).frame(maxWidth: 480)
        }
    }

    private func standardEntry(_ snapshot: JumpContext) -> some View {
        let duration = snapshot.duration
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            if let episode = episodeTime(at: snapshot.position, in: episodes) {
                                Text(episode).monospacedDigit().accessibilityIdentifier("jumpCurrentEpisode")
                            }
                            Text("当前 " + History.clock(snapshot.position) + " / " + History.clock(duration))
                                .monospacedDigit()
                                .accessibilityIdentifier("jumpPosition")
                        }
                        Spacer()
                        PlaybackHelpButton(identifier: "timePlaybackHelp", duration: duration, mergedEpisodes: episodes.count > 1)
                    }
                    timeScope(snapshot)
                    HStack(spacing: 4) {
                        TextField(relative ? "输入本集时间" : episodes.count > 1 ? "输入整段视频的时间" : "秒数、分:秒或时:分:秒", text: $input)
                            .textFieldStyle(.roundedBorder).keyboardType(.numbersAndPunctuation)
                            .focused($focused).submitLabel(.go).onSubmit(submit)
                            .accessibilityIdentifier("timeInput")
                        if !input.isEmpty {
                            Button {
                                input = ""
                                focused = true
                            } label: {
                                Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("清空时间").accessibilityIdentifier("clearTime")
                        }
                    }
                    timeFeedback(snapshot)
                    sleepTimer
                }.padding()
            }
            .navigationTitle("跳到指定时间").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { context = nil }.accessibilityIdentifier("cancelTime")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("跳转", action: submit).accessibilityIdentifier("submitTime")
                        .disabled(targetTime(snapshot) == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }
}

// One session spans AVPlayer replacements, including retries and episode changes.
@MainActor
final class PlaybackBrightness {
    private weak var screen: UIScreen?
    private var original: CGFloat = 0
    private var applied: CGFloat = 0
    private var requested: CGFloat = 0
    private var active = true

    func level(on display: UIScreen) -> CGFloat {
        #if targetEnvironment(simulator)
        // Simulator can report a fixed brightness even after a successful slider gesture.
        if screen === display, active, display.brightness == applied {
            return requested
        }
        #endif
        return display.brightness
    }

    func set(_ value: CGFloat, on display: UIScreen) {
        // A drag callback can arrive after minimization, even before the
        // first brightness write. Only a foreground player owns the display.
        guard active else { return }
        if screen !== display || display.brightness != applied {
            finish()
            screen = display
            original = display.brightness
        }
        requested = value
        display.brightness = value
        applied = display.brightness
    }

    func handle(_ phase: ScenePhase) {
        let next = phase == .active
        guard next != active else { return }
        active = next
        guard let display = screen else { return }
        guard display.brightness == applied else {
            screen = nil
            return
        }
        display.brightness = active ? requested : original
        // Compare against the system readback, including any display rounding.
        applied = display.brightness
    }

    var canRestore: Bool {
        guard let screen else { return false }
        return active && screen.brightness == applied
    }

    func finish() {
        if let display = screen, canRestore {
            display.brightness = original
        }
        screen = nil
    }
}

private struct BrightnessKey: EnvironmentKey {
    static let defaultValue: PlaybackBrightness? = nil
}

extension EnvironmentValues {
    @Entry var playbackToolbarHeight: CGFloat = 0

    var playbackBrightness: PlaybackBrightness? {
        get { self[BrightnessKey.self] }
        set { self[BrightnessKey.self] = newValue }
    }
}

private struct PlaybackScreen: UIViewRepresentable {
    @Binding var screen: UIScreen?
    final class Probe: UIView {
        var attached: ((UIScreen) -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let screen = window?.windowScene?.screen { attached?(screen) }
        }
    }
    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.attached = { value in DispatchQueue.main.async { screen = value } }
        return view
    }
    func updateUIView(_ view: Probe, context: Context) {}
}

extension PlaybackDisplaySession {
    @MainActor static var outputMuted: Bool { MediaVolume.currentLevel == 0 }
}

@MainActor
private final class MediaVolume: ObservableObject {
    let view = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 180, height: 40))
    private let session = AVAudioSession.sharedInstance()
    #if targetEnvironment(simulator) && DEBUG
    private let simulatedChanges = PassthroughSubject<Float, Never>()
    private var switched = false
    func simulateExternalVolumeBeforeRestore() {
        if ProcessInfo.processInfo.arguments.contains("-switchOutputBeforeRestore") {
            switched = true
        }
        if ProcessInfo.processInfo.arguments.contains("-externalVolumeBeforeRestore") {
            Self.simulated?.value = 0.5
            simulatedChanges.send(0.5)
        }
    }
    private static let simulated: UISlider? = {
        guard ProcessInfo.processInfo.arguments.contains("-uiTests") ||
            ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"] != nil else { return nil }
        let slider = UISlider()
        slider.isEnabled = !ProcessInfo.processInfo.arguments.contains("-volumeUnavailable")
        slider.value = 1
        return slider
    }()
    #endif

    var outputs: Set<String> {
        #if targetEnvironment(simulator) && DEBUG
        if Self.simulated != nil { return [switched ? "speaker" : "headphones"] }
        #endif
        return Set(session.currentRoute.outputs.map(\.uid))
    }

    var level: Float { Self.currentLevel }

    static var currentLevel: Float {
        #if targetEnvironment(simulator) && DEBUG
        if let simulated { return simulated.value }
        #endif
        return AVAudioSession.sharedInstance().outputVolume
    }

    lazy var changes: AnyPublisher<Float, Never> = {
        #if targetEnvironment(simulator) && DEBUG
        if Self.simulated != nil {
            if ProcessInfo.processInfo.arguments.contains("-lateVolumeEcho") {
                return simulatedChanges
                    .debounce(for: .milliseconds(700), scheduler: RunLoop.main).eraseToAnyPublisher()
            }
            return simulatedChanges.receive(on: RunLoop.main).eraseToAnyPublisher()
        }
        #endif
        return session.publisher(for: \.outputVolume, options: [.new]).receive(on: RunLoop.main).eraseToAnyPublisher()
    }()

    // Only explicit gestures and restore taps may write to the current output route.
    func set(_ value: Float) -> Bool {
        guard view.window != nil else { return false }
        var slider = view.subviews.compactMap { $0 as? UISlider }.first
        #if targetEnvironment(simulator) && DEBUG
        if let simulated = Self.simulated { slider = simulated }
        #endif
        guard let slider, slider.isEnabled, !slider.isHidden else { return false }
        slider.setValue(value, animated: false)
        slider.sendActions(for: .valueChanged)
        #if targetEnvironment(simulator) && DEBUG
        if slider === Self.simulated, ProcessInfo.processInfo.arguments.contains("-lateVolumeEcho") {
            simulatedChanges.send(slider.value)
        }
        // Model the route changing before its notification reaches the main queue.
        if slider === Self.simulated, !switched,
           ProcessInfo.processInfo.arguments.contains("-switchOutputDuringSwipe") {
            switched = true
            slider.value = 0.5
        }
        #endif
        return true
    }
}

private struct VolumeControlHost: UIViewRepresentable {
    let volume: MediaVolume
    func makeUIView(context: Context) -> MPVolumeView { volume.view }
    func updateUIView(_ view: MPVolumeView, context: Context) {}
}

enum PlaybackSwipe {
    static let defaultMinutes = 36
    static let limits = [10, 20, defaultMinutes]
    static func minutes(_ value: Int) -> Int { limits.contains(value) ? value : defaultMinutes }

    static func offset(translation: Double, width: Double, duration: Double, limitMinutes: Int = defaultMinutes) -> Double {
        guard width > 0, duration > 0 else { return 0 }
        let travel = max(0, abs(translation) - 20)
        let fraction = abs(translation) / width * min(1, travel / 12)
        let seconds = travelSeconds(fraction: fraction, duration: duration, limitMinutes: limitMinutes)
        return translation < 0 ? -seconds : seconds
    }

    static func travelSeconds(fraction: Double, duration: Double, limitMinutes: Int) -> Double {
        // Preserve fine control through 10% and the existing scale for short clips.
        let ramp = min(1, fraction * 2)
        let blend = ramp * ramp * (3 - 2 * ramp)
        let full = min(duration, 180)
        let fine = min(full, 45)
        let base = fraction * (fine + (full - fine) * blend)
        // Leave margins for the system edge gestures. At 85% of the touch area
        // a long film reaches the selected limit, shorter episodes scale with their length.
        let span = min(duration * 0.6, Double(minutes(limitMinutes) * 60))
        let acceleration = max(0, (fraction - 0.1) / 0.75)
        let extra = max(0, span - 0.85 * full)
        // The base curve alone can exceed the limit for short episodes.
        return min(span, base + extra * acceleration * acceleration)
    }

    static func distance(_ seconds: Double) -> String {
        guard seconds >= 1 else { return "不到 1 秒" }
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total) 秒" }
        let minutes = "\(total / 60) 分钟"
        return total % 60 == 0 ? minutes : minutes + " \(total % 60) 秒"
    }
}

// Read the already decoded picture without opening another media request.
@MainActor
private final class FrameReader: ObservableObject {
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?

    func attach(_ next: AVPlayerItem?) {
        guard item !== next else { return }
        if let item, let output { item.remove(output) }
        item = next
        output = nil
        guard let next else { return }
        let reader = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        next.add(reader)
        output = reader
    }

    func picture(_ player: AVPlayer) -> PlaybackDisplaySession.Shot? {
        var displayed = CMTime.invalid
        guard let item, item === player.currentItem, item.status == .readyToPlay,
              let buffer = output?.copyPixelBuffer(forItemTime: player.currentTime(), itemTimeForDisplay: &displayed),
              displayed.isNumeric else { return nil }
        return .init(frame: CIImage(cvPixelBuffer: buffer), seconds: displayed.seconds, asset: item.asset)
    }
}

private struct FramePreview: View {
    let frame: CIImage
    let seconds: Double
    let asset: AVAsset
    let close: () -> Void
    @State private var picture: Image?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Text("截图预览").font(.headline).lineLimit(1)
                Text(History.clock(seconds)).font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("frameTime").fixedSize()
                    #if DEBUG && targetEnvironment(simulator)
                    .accessibilityValue(Text(verbatim: "\(Int(frame.extent.width))x\(Int(frame.extent.height))"))
                    #endif
                Spacer()
                if let picture {
                    ShareLink(item: picture, preview: SharePreview("视频截图", image: picture)) {
                        Label("分享截图", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly).frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }.accessibilityIdentifier("shareFrame")
                }
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }.accessibilityLabel("关闭截图预览").accessibilityIdentifier("closeFrame")
            }
            .buttonStyle(.plain).padding(.leading, 20).padding(.trailing, 8)
            Group {
                if let picture {
                    picture.resizable().scaledToFit().accessibilityLabel("视频截图")
                        #if DEBUG && targetEnvironment(simulator)
                        .accessibilityIdentifier("decodedPreview")
                        .accessibilityValue(Text(verbatim: frame.colorSpace?.name as String? ?? "unknown"))
                        #endif
                } else if failed {
                    Text("无法生成截图")
                } else { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(.white)
        .background(Color.black)
        .task {
            let track = try? await asset.loadTracks(withMediaType: .video).first
            let transform = try? await track?.load(.preferredTransform)
            guard !Task.isCancelled else { return }
            // The preview and ShareLink use the same SDR image. Map highlights
            // before rendering, leaving the original player output untouched.
            let source: CIImage
            if #available(iOS 18, *), frame.colorSpace?.isHDR() == true {
                let headroom = frame.contentHeadroom > 1 ? frame.contentHeadroom : 10
                source = frame.applyingFilter("CIToneMapHeadroom", parameters: [
                    "inputSourceHeadroom": headroom, "inputTargetHeadroom": 1.0
                ])
            } else {
                source = frame
            }
            let image = source.transformed(by: transform ?? .identity)
            if let rendered = CIContext().createCGImage(image, from: image.extent) {
                picture = Image(uiImage: UIImage(cgImage: rendered))
            } else { failed = true }
        }
    }
}

private struct PlaybackSwipes: ViewModifier {
    @Environment(\.isEnabled) private var interactive
    @AppStorage("swipeLimitMinutes") private var swipeLimit = PlaybackSwipe.defaultMinutes
    @Binding var fitHint: String?
    @Environment(\.pendingPlaybackJump) private var pendingJump
    @Environment(\.partialRewindChapters) private var partialChapters
    let episodes: [Work.ShortEpisode]
    let player: AVPlayer
    let unlocked: Bool
    private var enabled: Bool { unlocked && interactive }
    @ObservedObject var pip: FloatingPlayback
    @StateObject private var reader = FrameReader()
    // Leave four extra points between the camera and the transport bar.
    private var sideStep: CGFloat {
        guard !playbackDisplay.windowed, pip.allowed, !pip.active, size.height >= 344 else { return 52 }
        return min(52, floor((size.height / 2 - 82) / 2))
    }
    private var cameraY: CGFloat { playbackDisplay.windowed ? sideStep : 2 * sideStep }
    private var showCamera: Bool { pip.allowed && !pip.active && canJump && size.height >= 2 * (cameraY + 78) }

    private func capture() {
        // The player clock can advance before the requested frame is available.
        guard phase == .active, showCamera, pendingJump == nil else { return }
        guard let shot = reader.picture(player) else {
            tapNotice = "暂无画面，请稍后重试"
            tapSequence += 1
            return
        }
        pendingTap?.cancel()
        playbackDisplay.shot = shot
    }
    let sideMenuSize: CGSize
    // Menu taps belong to the button. Horizontal drags still use the whole surface.
    private func onSideMenu(_ point: CGPoint) -> Bool {
        !hidden.wrappedValue && point.x <= size.width && point.x >= size.width - sideMenuSize.width - 16
            && point.y <= sideMenuSize.height + 16
    }

    let canJump: Bool
    @Environment(\.scenePhase) private var phase
    @State private var size = CGSize.zero
    @State private var screen: UIScreen?
    @Environment(\.playbackBrightness) private var brightness
    @State private var mode: Mode?
    @State private var feedback: Feedback?
    @GestureState private var dragging = false
    @State private var pendingTap: Task<Void, Never>?
    @State private var lastDoubleTap = ContinuousClock.now - .seconds(1)
    private struct PlaybackTouch {
        let time: Date
        weak var item: AVPlayerItem?

        func matches(_ current: AVPlayerItem?) -> Bool {
            guard let item else { return false }
            return item === current
        }
    }
    private struct PlaybackBoost {
        let player: AVPlayer
        let touch: PlaybackTouch
        let previous: Float
        let target: Float

        @MainActor func restore() {
            guard touch.matches(player.currentItem), player.rate == target else { return }
            player.rate = previous
        }
    }

    @State private var touchStart: PlaybackTouch?
    @State private var startedOnControl = false

    private func startsOnControl(_ point: CGPoint) -> Bool {
        guard !hidden.wrappedValue else { return false }
        if onSideMenu(point) { return true }
        // Match the leading lock and rotation buttons, including their vertical spacing.
        guard lock != nil, (10...54).contains(point.x) else { return false }
        let y = point.y - size.height / 2
        return (showCamera && abs(y - cameraY) <= 22) || abs(y) <= 22 || (!playbackDisplay.windowed && abs(y - sideStep) <= 22)
            || ((pip.possible || pip.active) && abs(y + sideStep) <= 22)
    }

    private func scheduleSingleTap(_ touch: PlaybackTouch) {
        guard enabled, canJump, phase == .active, touch.matches(player.currentItem),
              lastControlTap.duration(to: .now) > .milliseconds(350),
              lastDoubleTap.duration(to: .now) > .milliseconds(100) else { return }
        pendingTap?.cancel()
        pendingTap = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(320)) } catch { return }
            // A replacement can finish while waiting for a possible second tap.
            guard !Task.isCancelled, touch.matches(player.currentItem),
                  !dragging, !holding, playbackDisplay.shot == nil else { return }
            withAnimation(.easeOut(duration: 0.18)) { hidden.wrappedValue.toggle() }
        }
    }

    @Environment(\.playbackHidden) private var hidden
    @State private var tapNotice: String?
    @State private var tapSequence = 0
    @State private var rewindNoticeSequence: Int?
    @State private var tapDistance = 0
    @GestureState private var holding = false
    @State private var hitWidth: CGFloat = 0
    private var edgeInset: CGFloat { max(0, (hitWidth - size.width) / 2) }
    @State private var pausedHold = false
    @AppStorage("holdPlaybackRate") private var holdRate = 2.0
    @State private var boost: PlaybackBoost?

    @AppStorage("doubleTapSeconds") private var jumpSeconds = 1

    private func insideGestureWidth(_ x: CGFloat) -> Bool {
        x > 12 - edgeInset && x < size.width + edgeInset - 12
    }

    private func doubleTap(_ point: CGPoint) {
        guard !startsOnControl(point), enabled, canJump, phase == .active, !dragging, !holding else { return }
        perform(.toggle)
    }

    private enum Action { case back, toggle, forward }

    private func clearLevelAndSeekFeedback() {
        feedback = nil
        externalLevel = nil
    }

    private func perform(_ action: Action) {
        guard enabled, canJump, phase == .active, !dragging, !holding else { return }
        fitHint = nil
        clearLevelAndSeekFeedback()
        if action == .toggle {
            tapDistance = 0
            if player.rate == 0 {
                player.resumeFromControls(showsNotice: true)
                tapNotice = "继续播放"
            } else {
                player.pauseFromControls(showsNotice: true)
                tapNotice = "已暂停"
            }
        } else {
            let current = player.controlPosition(pendingJump)
            guard current.isFinite, let end = player.currentItem?.duration.seconds,
                  end.isFinite, end > 0 else { return }
            let forward = action == .forward
            let seconds = KeyboardJumpInterval.seconds(jumpSeconds)
            let lower = forward ? 0 : episodeRewindFloor(at: current, in: episodes, fallback: partialChapters)
            let target = min(end, max(lower, current + Double(forward ? seconds : -seconds)))
            // Accumulate only the requested jumps, excluding elapsed playback time.
            if tapNotice == nil || (tapDistance > 0) != forward { tapDistance = 0 }
            tapDistance += forward ? seconds : -seconds
            if target == lower || target == end { tapDistance = 0 }
            let action = target == lower ? (lower > 0 ? "已到本集开头" : "已到片头") : target == end ? "已到片尾" :
                (forward ? "快进" : "后退") + " \(abs(tapDistance)) 秒"
            if target != current { player.jumpToTime(target, source: .tap) }
            tapNotice = action + " · " + History.clock(player.playableJumpTarget(target))
        }
        tapSequence += 1
    }

    private func beginBoost() {
        guard let touchStart, touchStart.matches(player.currentItem), !startedOnControl,
              enabled, canJump, phase == .active, !dragging, boost == nil,
              player.timeControlStatus == .playing, player.rate > 0 else { return }
        let requested = PlaybackSpeed.holdRates.contains(holdRate) ? Float(holdRate) : 2
        let target = player.currentItem?.canPlayFastForward == true ? requested : min(2, requested)
        guard target > player.rate else { return }
        clearLevelAndSeekFeedback()
        tapNotice = nil
        fitHint = nil
        boost = PlaybackBoost(player: player, touch: touchStart, previous: player.rate, target: target)
        player.rate = target
    }

    private func endBoost() {
        guard let active = boost else { return }
        boost = nil
        // Never restart a paused or interrupted player on release.
        active.restore()
    }
    @StateObject private var volume = MediaVolume()
    @EnvironmentObject private var playbackDisplay: PlaybackDisplaySession
    private var beforeMute: Float? {
        get { playbackDisplay.mutedOutput?.level }
        nonmutating set {
            playbackDisplay.mutedOutput = newValue.map { (volumeOutputs, $0) }
        }
    }
    @State private var volumeOutputs = Set<String>()
    @State private var requestedLevel: Float?
    @State private var confirmedLevel: Float?
    @State private var externalLevel: Float?
    @State private var muted = false
    @Environment(\.playbackToolbarHeight) private var toolbarHeight
    @State private var undo: SwipeUndo?
    @State private var adjustment: Adjustment?

    private struct Adjustment {
        let kind: AdjustmentKind
        let expires = ContinuousClock.now.advanced(by: .seconds(5))
    }

    private enum AdjustmentKind: Equatable {
        case brightness
        case volume(Float)
    }

    private struct SwipeUndo {
        let expires = ContinuousClock.now.advanced(by: .seconds(5))
        let id = UUID()
        let item: AVPlayerItem
        let origin: Double
        let target: Double
    }

    private enum Mode {
        case brightness(CGFloat), volume(CGFloat), seek(Double, Double), cancelled
    }
    private func volumeFeedback(_ level: Float) -> Feedback {
        Feedback(icon: level == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                 text: "系统音量 \(Int((level * 100).rounded()))%", fraction: Double(level))
    }

    private func remainingLabel(_ time: String) -> some View {
        Text("剩余 " + time).font(.caption.monospacedDigit()).foregroundStyle(.mint)
            .accessibilityIdentifier("swipeRemaining")
    }

    private struct Feedback: Identifiable {
        let id = UUID()
        let icon: String
        let text: String
        var fraction: Double? = nil
        var target: Double? = nil
        var timeline: String? = nil
        var remaining: String? = nil
        var episode: String? = nil
        var temporary = false
    }

    @Environment(\.audioResumePrompt) private var audioPrompt
    @State private var lastControlTap = ContinuousClock.now - .seconds(1)

    @Environment(\.playbackLock) private var lock

    private func consumeControlTap() {
        pendingTap?.cancel()
        lastControlTap = .now
    }

    private func sideControl(_ symbol: String, _ label: String, _ id: String,
                             action: @escaping () -> Void) -> some View {
        func activate() {
            consumeControlTap()
            action()
        }
        return Image(systemName: symbol)
            .font(.headline).dynamicTypeSize(...DynamicTypeSize.xxxLarge).foregroundStyle(.white)
            .frame(width: 44, height: 44)
            .background(.black.opacity(0.48), in: Circle().inset(by: 4))
            .contentShape(Rectangle())
            .onTapGesture(perform: activate)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { activate() }
    }

    func body(content: Content) -> some View {
        content
            // A tap acts on the control. A drag continues into the same video gestures.
            // Unlock stays outside the disabled surface so it cannot initiate a seek.
            .overlay(alignment: .leading) {
                if enabled, !hidden.wrappedValue, !playbackDisplay.speedPanelOpen, let lock {
                    ZStack {
                        if pip.possible || pip.active {
                            sideControl(pip.active ? "pip.exit" : "pip.enter",
                                pip.active ? "退出画中画" : "进入画中画", "pictureInPicture") { pip.toggle() }
                                .offset(y: -sideStep)
                        }
                        if showCamera {
                            sideControl("camera", "截图预览", "captureFrame", action: capture)
                                .disabled(pendingJump != nil)
                                .opacity(pendingJump == nil ? 1 : 0.4)
                                .offset(y: cameraY)
                        }
                        sideControl("lock.open", "锁定播放控制", "lockPlayback") { lock.wrappedValue = true }
                        if !playbackDisplay.windowed {
                            sideControl("rotate.right", size.width > size.height ? "切到竖屏" : "切到横屏",
                                        "rotateVideo", action: playbackDisplay.rotateVideo)
                                .offset(y: sideStep)
                        }
                    }.padding(.leading, 10)
                }
            }
            .onReceive(player.publisher(for: \.currentItem)) { item in
                reader.attach(pip.allowed ? item : nil)
                if let active = boost, active.player === player, !active.touch.matches(item) {
                    boost = nil
                }
                if case .seek = mode, touchStart?.matches(item) != true {
                    mode = .cancelled
                    feedback = nil
                }
            }
            .onDisappear { reader.attach(nil) }
            .overlay {
                if enabled, let audioPrompt, let reason = audioPrompt.wrappedValue {
                    ResumeAudioButton(player: player, reason: reason, paused: audioPrompt) {
                        consumeControlTap()
                    }
                    .id(ObjectIdentifier(player))
                }
            }
            .background {
                VolumeControlHost(volume: volume).frame(width: 180, height: 40)
                    .opacity(0.01).allowsHitTesting(false).accessibilityHidden(true)
            }
            .background {
                if enabled && canJump && phase == .active && !playbackDisplay.speedPanelOpen && playbackDisplay.shot == nil {
                    HStack {
                        Button("后退") { perform(.back) }.keyboardShortcut("j", modifiers: [])
                        Button("播放或暂停") { perform(.toggle) }.keyboardShortcut("k", modifiers: [])
                        Button("快进") { perform(.forward) }.keyboardShortcut("l", modifiers: [])
                        Button("后退") { perform(.back) }.keyboardShortcut(.leftArrow, modifiers: .command)
                        Button("播放或暂停") { perform(.toggle) }.keyboardShortcut(.space, modifiers: [])
                        Button("快进") { perform(.forward) }.keyboardShortcut(.rightArrow, modifiers: .command)
                    }
                    .frame(width: 0, height: 0).clipped().allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            // Extend only the hit area into landscape letterboxing. Keep video and buttons inset.
            .background {
                Color.clear.contentShape(Rectangle())
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                        hitWidth = width
                    }
                    .ignoresSafeArea(edges: .horizontal)
            }
            .background(PlaybackScreen(screen: $screen))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { resize(to: $0) }
            .simultaneousGesture(SpatialTapGesture(count: 2).onEnded { tap in
                pendingTap?.cancel()
                lastDoubleTap = .now
                guard lastControlTap.duration(to: .now) > .milliseconds(350) else { return }
                doubleTap(tap.location)
            })
            .overlay {
                if let tapNotice, enabled {
                    Text(tapNotice).font(.headline.monospacedDigit()).foregroundStyle(.white)
                        .padding().background(.black.opacity(0.75), in: Capsule())
                        .accessibilityIdentifier("tapNotice").allowsHitTesting(false)
                }
            }
            .onReceive(playbackDisplay.rewindLimit) { source, limit in
                guard source === player, enabled, phase == .active else { return }
                tapDistance = 0
                tapNotice = (limit > 0 ? "已到本集开头" : "已到片头") + " · " + History.clock(limit)
                tapSequence += 1
                rewindNoticeSequence = tapSequence
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayer.playbackIntent, object: player)) { note in
                if note.userInfo?["showsNotice"] as? Bool != true { tapNotice = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayer.scrubBegan, object: player)
                .merge(with: NotificationCenter.default.publisher(for: AVPlayer.manualJump, object: player))) { note in
                let source = note.userInfo?["source"] as? AVPlayer.JumpSource
                if source != .tap { tapNotice = nil }
                // A touch can end on the thumb without committing a seek. Keep
                // the original undo and its deadline until an actual jump.
                guard note.name == AVPlayer.manualJump else { return }
                undo = nil
                if let origin = source?.undoOrigin, enabled, canJump, phase == .active,
                   let target = note.userInfo?["seconds"] as? Double,
                   let item = player.currentItem, abs(target - origin) >= 1 {
                    undo = SwipeUndo(item: item, origin: origin, target: target)
                }
            }
            .task(id: tapSequence) { [sequence = tapSequence] in
                guard tapNotice != nil else { return }
                // Leave time to read a step notice after the popover dismisses.
                let lifetime: Duration = sequence == rewindNoticeSequence ? .seconds(2.5) : .seconds(1.5)
                do { try await Task.sleep(for: lifetime) } catch { return }
                // A second double tap can arrive before SwiftUI cancels the old task.
                guard sequence == tapSequence else { return }
                tapNotice = nil
            }
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.4, maximumDistance: 12)
                .sequenced(before: DragGesture(minimumDistance: 0))
                .updating($holding) { state, pressed, _ in
                    if case .second(true, _) = state { pressed = true }
                })
            // Audio loss owns the pause. Discard the temporary rate without restoring it.
            .onReceive(audioPauses.merge(with: playbackDisplay.timerExpired)) { _ in boost = nil; pausedHold = false }
            .onChange(of: holding) { _, pressed in
                // Decide at recognition time. A playing hold interrupted later must
                // never turn into a seek just because the audio route paused it.
                pausedHold = pressed && enabled && canJump && phase == .active && !dragging
                    && player.timeControlStatus == .paused
                guard pressed else { endBoost(); return }
                beginBoost()
            }
            .overlay {
                if let boost {
                    Label("\(PlaybackSpeed.title(boost.target)) 加速播放", systemImage: "forward.fill")
                        .font(.headline).foregroundStyle(.white).padding()
                        .background(.black.opacity(0.75), in: Capsule())
                        .accessibilityIdentifier("holdSpeed")
                        .allowsHitTesting(false)
                        #if DEBUG && targetEnvironment(simulator)
                        .task {
                            guard ProcessInfo.processInfo.arguments.contains("-disconnectDuringBoost") else { return }
                            do { try await Task.sleep(for: .seconds(1)) } catch { return }
                            NSLog("Posting simulated audio disconnect during boost")
                            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification,
                                object: AVAudioSession.sharedInstance(),
                                userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
                        }
                        #endif
                }
            }
            // Simultaneous AVKit scrubbing can leave iPad playback paused after a long rewind.
            .simultaneousGesture(DragGesture(minimumDistance: 0)
                .updating($dragging) { value, state, _ in
                    if hypot(value.translation.width, value.translation.height) >= 10 { state = true }
                }
                .onChanged { value in
                    if touchStart == nil {
                        touchStart = PlaybackTouch(time: value.time, item: player.currentItem)
                        startedOnControl = startsOnControl(value.startLocation)
                        // iPad can recognize the hold before delivering the first drag location.
                        if holding && !pausedHold { beginBoost() }
                    }
                    if mode != nil || hypot(value.translation.width, value.translation.height) >= 10 {
                        update(value)
                    }
                }
                .onEnded { value in
                    defer { mode = nil; touchStart = nil }
                    if mode == nil, !holding, let touchStart, value.time.timeIntervalSince(touchStart.time) < 0.38,
                       hypot(value.translation.width, value.translation.height) < 10 {
                        if !onSideMenu(value.startLocation) { scheduleSingleTap(touchStart) }
                        return
                    }
                    pendingTap?.cancel()
                    if mode == nil, hypot(value.translation.width, value.translation.height) >= 10 {
                        update(value)
                    }
                    if case .brightness = mode, enabled, phase == .active, brightness != nil {
                        adjustment = Adjustment(kind: .brightness)
                    }
                    if case .volume(let initial) = mode {
                        guard volume.outputs == volumeOutputs else {
                            invalidateVolumeGesture()
                            return
                        }
                        if enabled, phase == .active, !muted, abs((requestedLevel ?? volume.level) - Float(initial)) >= 0.005 {
                            adjustment = Adjustment(kind: .volume(Float(initial)))
                        }
                    }
                    guard enabled, canJump, phase == .active, case .seek(let origin, _) = mode else { return }
                    guard touchStart?.matches(player.currentItem) == true else {
                        feedback = nil
                        return
                    }
                    update(value)
                    if let target = feedback?.target {
                        // Playback continues under the preview. A short forward drag
                        // held past its target must not rewind on release.
                        if target > origin, player.controlPosition(pendingJump) >= target {
                            feedback = Feedback(icon: "play.circle", text: "已播过目标位置")
                            return
                        }
                        // A cancelled preview leaves the previous undo and its deadline intact.
                        adjustment = nil
                        player.jumpToTime(target, source: .swipe(origin: origin))
                    } else if feedback?.timeline == nil {
                        feedback = Feedback(icon: "xmark.circle", text: "已取消跳转")
                    }
                })
            .overlay {
                if let feedback = feedback ?? externalLevel.map(volumeFeedback), enabled {
                    VStack(spacing: 10) {
                        Label(feedback.text, systemImage: feedback.icon)
                            .font(.headline.monospacedDigit())
                            .accessibilityIdentifier("swipeFeedback")
                        if let episode = feedback.episode {
                            Text(episode).font(.headline.monospacedDigit()).foregroundStyle(.mint)
                                .accessibilityIdentifier("swipeEpisode")
                        }
                        if let timeline = feedback.timeline {
                            Text(timeline).font(.subheadline.monospacedDigit())
                                .accessibilityIdentifier("swipeTimeline")
                        }
                        if let fraction = feedback.fraction {
                            if let remaining = feedback.remaining {
                                ViewThatFits(in: .horizontal) {
                                    HStack(spacing: 10) {
                                        ProgressView(value: fraction).tint(.mint).frame(width: 108)
                                        remainingLabel(remaining).fixedSize()
                                    }
                                    VStack(spacing: 6) {
                                        ProgressView(value: fraction).tint(.mint).frame(maxWidth: 170)
                                        remainingLabel(remaining)
                                    }
                                }
                            } else {
                                ProgressView(value: fraction).tint(.mint).frame(width: 170)
                            }
                        }
                    }
                    .foregroundStyle(.white).padding(18)
                    .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 16))
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if enabled && !dragging { swipeActions }
            }
            .task(id: adjustment?.expires) {
                guard let deadline = adjustment?.expires else { return }
                do { try await ContinuousClock().sleep(until: deadline) } catch { return }
                if adjustment?.expires == deadline { adjustment = nil }
            }
            .task(id: undo?.id) {
                guard let pending = undo else { return }
                do { try await ContinuousClock().sleep(until: pending.expires) } catch { return }
                if undo?.id == pending.id { undo = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)) { note in
                guard let undo, note.object as? AVPlayerItem === undo.item else { return }
                if abs(undo.item.currentTime().seconds - undo.target) > 1 { self.undo = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
                if let undo, note.object as? AVPlayerItem === undo.item { self.undo = nil }
            }
            .task(id: dragging) {
                guard !dragging else { return }
                await Task.yield()
                guard !Task.isCancelled, !dragging else { return }
                // SwiftUI can reset GestureState without calling onEnded. Preserve live
                // volume changes and discard any seek preview before the next gesture.
                if mode != nil { cancelSwipe() }
            }
            .task(id: dragging ? nil : feedback?.id) {
                guard !dragging, let notice = feedback else { return }
                do { try await Task.sleep(for: .seconds(notice.temporary ? 2 : 1.5)) } catch { return }
                // A later gesture may already own the preview before SwiftUI cancels this task.
                if !dragging, feedback?.id == notice.id { feedback = nil }
            }
            .onChange(of: player, initial: true) {
                cancelSwipe()
                muted = volume.level == 0
                // A new episode creates fresh controls. Carry only the restore action,
                // never a volume write or an unfinished gesture, across that boundary.
                if let saved = playbackDisplay.mutedOutput {
                    guard muted, !saved.outputs.isEmpty, saved.outputs == volume.outputs else {
                        invalidateVolumeGesture()
                        return
                    }
                    volumeOutputs = saved.outputs
                    confirmedLevel = 0
                }
            }
            .task(id: externalLevel) {
                guard let level = externalLevel else { return }
                do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
                if externalLevel == level { externalLevel = nil }
            }
            .onReceive(volume.changes) { _ in
                if dragging, case .volume = mode { return }
                // A queued volume notification can arrive after confirmation or a newer change.
                let current = volume.level
                if requestedLevel == nil, let confirmedLevel, current == confirmedLevel { return }
                reconcileVolume(current)
                if requestedLevel == nil {
                    confirmedLevel = current
                    guard enabled, phase == .active, !dragging, !holding, tapNotice == nil,
                          feedback == nil || feedback?.text.hasPrefix("系统音量") == true else { return }
                    feedback = nil
                    externalLevel = current
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
                .receive(on: RunLoop.main)) { _ in
                invalidateVolumeGesture()
            }
            .task(id: dragging ? nil : requestedLevel) {
                guard !dragging, let target = requestedLevel else { return }
                do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
                guard !dragging, requestedLevel == target else { return }
                let actual = volume.level
                reconcileVolume(actual)
                confirmedLevel = actual
                if abs(target - actual) > 0.04 { showVolumeFallback() }
                requestedLevel = nil
            }
            // Changing the video bounds can move the original button outside
            // the new menu frame before the parent drag receives its tap end.
            .onChange(of: playbackDisplay.windowed) { consumeControlTap() }
            .onChange(of: playbackDisplay.fill) { consumeControlTap() }
            .onChange(of: canJump) {
                if !canJump {
                    pendingTap?.cancel()
                    undo = nil
                    if case .seek = mode { cancelSwipe() }
                }
            }
            .onChange(of: enabled) { if !enabled { cancelSwipe() } }
            .onChange(of: phase) { if phase != .active { cancelSwipe() } }
            .onDisappear { cancelSwipe() }
    }

    private func recoveryLabel(_ title: String, icon: String, compact: Bool = false) -> some View {
        Group {
            if compact {
                Image(systemName: icon)
            } else {
                ViewThatFits(in: .horizontal) {
                    Label(title, systemImage: icon).fixedSize()
                    Text(title).fixedSize()
                    Text(title).minimumScaleFactor(0.6)
                }
            }
        }
        .font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(.white)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .lineLimit(1)
        .accessibilityLabel(title)
        .padding(.horizontal, 12).frame(minWidth: 44, minHeight: 44)
        .background(.black.opacity(0.8), in: Capsule())
    }

    private var swipeActions: some View {
        let available = undo.flatMap { action in
            enabled && canJump && phase == .active && action.item === player.currentItem
                && ContinuousClock.now < action.expires ? action : nil
        }
        return HStack(spacing: 8) {
            if let available {
                Button {
                    guard enabled, canJump, phase == .active, self.undo?.id == available.id,
                          ContinuousClock.now < available.expires,
                          player.currentItem === available.item else { return }
                    self.undo = nil
                    feedback = nil
                    player.jumpToTime(available.origin, source: .undo)
                } label: {
                    let position = episodeTime(at: available.origin, in: episodes) ?? History.clock(available.origin)
                    recoveryLabel("撤销 · " + position, icon: "arrow.uturn.backward")
                }
                .accessibilityIdentifier("undoPlaybackSwipe")
            }
            if let action = adjustment, action.kind == .brightness, ContinuousClock.now < action.expires {
                Button {
                    guard enabled, phase == .active, adjustment?.expires == action.expires,
                          ContinuousClock.now < action.expires else { return }
                    self.adjustment = nil
                    brightness?.finish()
                    feedback = nil
                } label: {
                    recoveryLabel("恢复原亮度", icon: "sun.max")
                }
                .accessibilityIdentifier("restorePlaybackBrightness")
            }
            if let action = adjustment, case .volume(let previous) = action.kind, ContinuousClock.now < action.expires {
                Button {
                    guard enabled, phase == .active, adjustment?.expires == action.expires,
                          ContinuousClock.now < action.expires else { return }
                    adjustment = nil
                    restoreVolume(previous)
                } label: {
                    let percent = Int((previous * 100).rounded())
                    recoveryLabel(previous == 0 ? "恢复静音" : "恢复音量 · \(percent)%", icon: "arrow.uturn.backward")
                }.accessibilityIdentifier("undoPlaybackVolume")
            }
            if muted, let beforeMute {
                Button {
                    restoreVolume(beforeMute)
                } label: {
                    recoveryLabel("恢复声音", icon: "speaker.slash.fill",
                                  compact: (available != nil || adjustment != nil) && size.width < 520)
                }
                .accessibilityLabel("恢复声音")
                .accessibilityIdentifier("restorePlaybackVolume")
            }
        }
        .padding(.horizontal, 72)
        .padding(.top, max(64, toolbarHeight))
    }

    private func reconcileVolume(_ level: Float) {
        muted = level == 0
        if requestedLevel.map({ abs(level - $0) > 0.04 }) ?? true {
            if case .volume = adjustment?.kind { adjustment = nil }
            beforeMute = nil
        }
        if !muted, adjustment?.kind != .volume(0) { beforeMute = nil }
    }

    private func showVolumeFallback() {
        feedback = Feedback(icon: "speaker.wave.2", text: "请使用设备音量键", temporary: true)
    }

    private func invalidateVolumeGesture() {
        externalLevel = nil
        volumeOutputs.removeAll()
        confirmedLevel = nil
        beforeMute = nil
        requestedLevel = nil
        if case .volume = mode { cancelSwipe() }
        if case .volume = adjustment?.kind { adjustment = nil }
        muted = volume.level == 0
    }

    private func restoreVolume(_ value: Float) {
        #if targetEnvironment(simulator) && DEBUG
        volume.simulateExternalVolumeBeforeRestore()
        #endif
        guard !volumeOutputs.isEmpty, volume.outputs == volumeOutputs else {
            invalidateVolumeGesture()
            feedback = Feedback(icon: "speaker.slash", text: "音频输出已切换，未恢复音量", temporary: true)
            return
        }
        let previous = volume.level
        // A hardware change can precede its KVO notification. Never undo a newer level.
        let expected = requestedLevel ?? confirmedLevel
        let tolerance: Float = requestedLevel == nil ? 0.0001 : 0.04
        guard let expected, (previous == 0) == (expected == 0),
              abs(previous - expected) <= tolerance else {
            invalidateVolumeGesture()
            feedback = nil
            return
        }
        guard phase == .active, volume.set(value) else { showVolumeFallback(); return }
        if value == 0, beforeMute == nil { beforeMute = previous }
        requestedLevel = value
        muted = value == 0
        feedback = nil
    }

    private func resize(to next: CGSize) {
        // Ignore subpixel layout noise, but never reuse a drag across rotation or window resizing.
        if abs(next.width - size.width) >= 1 || abs(next.height - size.height) >= 1 {
            cancelSwipe()
        }
        size = next
    }

    private func cancelSwipe() {
        externalLevel = nil
        touchStart = nil
        pausedHold = false
        pendingTap?.cancel()
        tapNotice = nil
        endBoost()
        // Ignore remaining events from this finger even if playback becomes available again.
        undo = nil
        adjustment = nil
        mode = dragging ? .cancelled : nil
        feedback = nil
    }

    private func update(_ drag: DragGesture.Value) {
        guard enabled, phase == .active, size.width > 0, size.height > 0 else { return }
        if holding {
            guard pausedHold, player.timeControlStatus == .paused, canJump else { return }
            if mode == nil, abs(drag.translation.width) <= abs(drag.translation.height) * 1.2 { return }
        }
        let start = drag.startLocation
        let dx = drag.translation.width, dy = drag.translation.height
        if mode == nil {
            fitHint = nil
            externalLevel = nil
            tapNotice = nil
            let horizontal = abs(dx) > abs(dy) * 1.2
            guard insideGestureWidth(start.x) else { return }
            if hidden.wrappedValue {
                // The picture extends under both hidden bars. Leave the system edges alone.
                guard start.y > 12, start.y < size.height - 12 else { return }
            } else {
                guard start.y > 54 || (horizontal && onSideMenu(start)),
                      start.y < size.height - 64 else { return }
            }
            if horizontal {
                guard canJump, touchStart?.matches(player.currentItem) == true else { return }
                let now = player.controlPosition(pendingJump)
                guard now.isFinite, let duration = player.currentItem?.duration.seconds,
                      duration.isFinite, duration > 0 else { return }
                mode = .seek(now, duration)
            } else if abs(dy) > abs(dx) * 1.2 {
                if start.x < size.width / 2 {
                    guard let screen else { return }
                    mode = .brightness(brightness?.level(on: screen) ?? screen.brightness)
                } else {
                    let outputs = volume.outputs
                    if outputs != volumeOutputs { beforeMute = nil }
                    volumeOutputs = outputs
                    confirmedLevel = nil
                    requestedLevel = nil
                    mode = .volume(CGFloat(volume.level))
                }
                adjustment = nil
                undo = nil
            }
        }
        func level(_ initial: CGFloat) -> CGFloat {
            min(1, max(0, initial - dy / (size.height * 0.65)))
        }
        switch mode {
        case .brightness(let initial):
            guard let screen else { return }
            let value = max(0.03, level(initial))
            brightness?.set(value, on: screen)
            feedback = Feedback(icon: "sun.max.fill", text: "亮度 \(Int((value * 100).rounded()))%", fraction: value)
        case .volume(let initial):
            guard !volumeOutputs.isEmpty, volume.outputs == volumeOutputs else {
                invalidateVolumeGesture()
                return
            }
            let adjusted = level(initial)
            let value = adjusted < 0.005 ? 0 : adjusted
            guard volume.set(Float(value)) else { showVolumeFallback(); return }
            if value == 0 && initial > 0 { beforeMute = Float(initial) }
            muted = value == 0
            requestedLevel = Float(value)
            feedback = volumeFeedback(Float(value))
        case .seek(let initial, let duration):
            // Clear any earlier preview so releasing near the start cannot rewind a playing item.
            let travel = abs(dx) - 20
            if travel <= 0 {
                feedback = Feedback(icon: "xmark.circle", text: "松手取消")
                return
            }
            let offset = PlaybackSwipe.offset(translation: dx, width: max(size.width, hitWidth), duration: duration, limitMinutes: swipeLimit)
            let forward = dx > 0
            let limit = max(0, duration - 0.1)
            let proposed = initial + offset
            // A forward drag in the last tenth of a second must never seek backwards.
            let target = forward ? max(initial, min(limit, proposed)) : max(0, proposed)
            let delta = abs(target - initial)
            let episode = episodeTime(at: target, in: episodes)
            let crossing = episode != nil && crossesEpisode(from: initial, to: target, in: episodes)
            let direction = (crossing ? "跨集" : "") + (forward ? "快进" : "后退")
            let distance = PlaybackSwipe.distance(delta)
            let boundary = forward ? "片尾" : "片头"
            let atEdge = forward ? proposed >= limit : proposed <= 0
            let label = delta == 0 ? "已到\(boundary)" : "\(direction) \(distance)" + (atEdge ? " · \(boundary)" : "")
            // Match the two whole-second clocks above the bar, including at hour boundaries.
            let remaining = episodes.isEmpty && duration >= 3600
                ? History.clock(max(0, duration.rounded(.down) - target.rounded(.down))) : nil
            feedback = Feedback(icon: forward ? "forward.fill" : "backward.fill",
                                text: label,
                                fraction: min(1, target / duration), target: delta > 0 ? target : nil,
                                timeline: "\(History.clock(target)) / \(History.clock(duration))",
                                remaining: remaining, episode: episode)
        case .cancelled, nil: break
        }
    }
}

private struct TabletPlaybackWindow: ViewModifier {
    @Environment(\.minimizedAsset) private var minimizedAsset
    @EnvironmentObject private var display: PlaybackDisplaySession
    private var windowed: Bool { display.windowed }
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            GeometryReader { bounds in
                let width = min(bounds.size.width - 32, bounds.size.width * 0.92, 960)
                let height = min(bounds.size.height * 0.86, max(360, width * 9 / 16))
                let turned = !windowed && display.tabletRotated
                let size = turned ? CGSize(width: bounds.size.height, height: bounds.size.width) : bounds.size
                content
                    .frame(width: windowed ? max(1, width) : size.width,
                           height: windowed ? height : size.height)
                    .clipShape(RoundedRectangle(cornerRadius: windowed ? 18 : 0))
                    // Clipping alone leaves controls outside the window hit-testable.
                    .contentShape(.interaction, RoundedRectangle(cornerRadius: windowed ? 18 : 0))
                    .rotationEffect(.degrees(turned ? 90 : 0))
                    .position(x: bounds.size.width / 2, y: bounds.size.height / 2)
                    .onChange(of: bounds.size.width > bounds.size.height) { display.resetTabletRotation() }
                    .onChange(of: windowed) { display.resetTabletRotation() }
            }
            .background {
                // Give taps outside the window a direct target so nearby controls
                // cannot claim them through their extended touch areas.
                Color.black.opacity(windowed ? 0.38 : 1).ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .allowsHitTesting(windowed)
                    .accessibilityHidden(true)
            }
            .presentationBackground(.clear)
            .statusBarHidden(!windowed && minimizedAsset == nil)
            .persistentSystemOverlays(windowed || minimizedAsset != nil ? .automatic : .hidden)
        } else {
            content
        }
    }
}

private struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = .systemMint
        return view
    }
    func updateUIView(_ view: AVRoutePickerView, context: Context) {}
}

// The button should not wait for the next progress tick after a tap or an external pause.
private struct PlaybackToggle: View {
    let player: AVPlayer
    @State private var paused: Bool?

    var body: some View {
        let isPaused = paused ?? (player.rate == 0)
        Button {
            if player.rate == 0 { player.resumeFromControls() } else { player.pauseFromControls() }
            paused = player.rate == 0
        } label: {
            Image(systemName: isPaused ? "play.fill" : "pause.fill")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("Play/Pause")
        .accessibilityLabel(isPaused ? "播放" : "暂停")
        .onReceive(player.publisher(for: \.rate).map { $0 == 0 }.removeDuplicates()
            .receive(on: DispatchQueue.main)) { _ in
            paused = player.rate == 0
        }
    }
}

// A detached accessibilityRepresentation has no on-screen slider endpoints.
// Keep a real track in the layout while the visible bar handles touch gestures.
private struct PlaybackProgressControl: UIViewRepresentable {
    let position: Double
    let duration: Double
    let describe: (Double) -> String
    let seek: (Double) -> Void

    final class Track: UISlider {
        var describe: ((Double) -> String)?
        var position = 0.0
        var duration = 0.0
        var seek: ((Double) -> Void)?
        override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 44) }
        override func trackRect(forBounds bounds: CGRect) -> CGRect { bounds }
        override func thumbRect(forBounds bounds: CGRect, trackRect rect: CGRect, value: Float) -> CGRect {
            let x = rect.minX + rect.width * CGFloat(value / max(maximumValue, 0.001))
            return CGRect(x: x - 0.5, y: rect.midY - 0.5, width: 1, height: 1)
        }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { false }
        override func accessibilityIncrement() { adjust(1) }
        override func accessibilityDecrement() { adjust(-1) }
        private func adjust(_ direction: Double) {
            let step = min(10, max(1, duration / 100))
            move(to: position + direction * step)
        }
        @objc func changed() { move(to: Double(value)) }
        private func move(to requested: Double) {
            guard let seek else { return }
            let target = min(duration, max(0, requested))
            guard target != position else { return }
            // A second accessibility step can arrive before the next player tick.
            position = target
            value = Float(target)
            accessibilityValue = describe?(target)
            seek(target)
        }
    }

    static func dismantleUIView(_ track: Track, coordinator: ()) {
        track.isAccessibilityElement = false
        track.seek = nil
        track.describe = nil
        track.removeTarget(track, action: #selector(Track.changed), for: .valueChanged)
    }

    func makeUIView(context: Context) -> Track {
        let track = Track()
        track.isAccessibilityElement = true
        track.accessibilityIdentifier = "Current position"
        track.accessibilityLabel = "播放进度"
        let clear = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
        track.setThumbImage(clear, for: .normal)
        track.setMinimumTrackImage(clear, for: .normal)
        track.setMaximumTrackImage(clear, for: .normal)
        track.addTarget(track, action: #selector(Track.changed), for: .valueChanged)
        return track
    }

    func updateUIView(_ track: Track, context: Context) {
        track.duration = duration
        track.position = position
        track.describe = describe
        track.maximumValue = Float(duration)
        track.value = Float(position)
        track.accessibilityValue = describe(position)
        track.seek = seek
    }
}

private struct PlaybackTransport: View {
    let compactWidth: Bool
    @Environment(\.repeatCurrentFile) private var repeatFile
    @EnvironmentObject private var display: PlaybackDisplaySession
    let mediaName: String?
    let player: AVPlayer
    let episodes: [Work.ShortEpisode]
    @Environment(\.pendingPlaybackJump) private var pendingJump
    @Environment(\.dynamicTypeSize) private var typeSize
    private nonisolated static func thumbLeft(progress: CGFloat, width: CGFloat) -> CGFloat {
        max(0, min(width - 14, progress - 7))
    }

    private struct Scrub {
        weak var item: AVPlayerItem?
        let origin: Double
        let seconds: Double
        let x: CGFloat
        let fine: Bool
        let adjusted: Bool
        let onThumb: Bool

        init(_ drag: DragGesture.Value, item: AVPlayerItem, previous: Scrub?, width: CGFloat, duration: Double, current: Double) {
            self.item = item
            origin = previous?.origin ?? current
            x = drag.location.x
            let lift = -drag.translation.height
            fine = lift >= (previous?.fine == true ? 32 : 48)
            adjusted = fine || previous?.adjusted == true
            let normal = duration / width
            let start = drag.startLocation.x
            let progress = origin / normal
            let left = PlaybackTransport.thumbLeft(progress: progress, width: width)
            onThumb = previous?.onThumb ?? (start >= left && start <= left + 14)
            let travel = x - start
            let available = max(0, travel < 0 ? start : width - start)
            // Ignore small finger drift while lifting the thumb. Leave room to
            // reach the edge even when the touch starts very close to it.
            let slack = min(3, available / 4)
            if onThumb && abs(travel) <= slack && (!adjusted || (previous?.seconds ?? origin) == origin) {
                seconds = origin
            } else if let previous, adjusted {
                // Integrate the remaining travel rather than remapping the entire drag.
                let step = fine ? min(normal / 4, 0.1) : normal
                seconds = min(duration, max(0, previous.seconds + (x - previous.x) * step))
            } else if onThumb && available > 0 {
                // Interpolate from the original position to the absolute track
                // coordinate without a jump when leaving the tolerance region.
                let span = min(24, available)
                let fraction = min(1, (abs(travel) - slack) / (span - slack))
                let anchor = start + (travel < 0 ? -span : span)
                let point = fraction < 1 ? progress + (anchor - progress) * fraction : x
                seconds = min(duration, max(0, point * normal))
            } else {
                seconds = min(duration, max(0, x * normal))
            }
        }
    }
    @State private var preview: Scrub?
    @GestureState private var scrubbing = false
    @Environment(\.scenePhase) private var scrubPhase

    // A seek can leave several disconnected ranges. A single path keeps
    // overlapping ranges at the same opacity and preserves unloaded gaps.
    private func bufferedTrack(width: CGFloat, duration: Double) -> some View {
        let ranges = player.currentItem?.loadedTimeRanges ?? []
        return Path { path in
            for value in ranges {
                let range = value.timeRangeValue
                let start = range.start.seconds
                let end = CMTimeRangeGetEnd(range).seconds
                guard start.isFinite, end.isFinite else { continue }
                let left = max(0, start) / duration
                let right = min(duration, end) / duration
                guard right > left else { continue }
                path.addRect(CGRect(x: left * width, y: 0, width: (right - left) * width, height: 4))
            }
        }
        .fill(.white.opacity(0.52))
        .frame(width: width, height: 4)
        .clipShape(Capsule())
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // Episodes are sorted by start time. Coalesce marks that would overlap on narrow tracks.
    private func episodeMarks(width: CGFloat, duration: Double) -> [CGFloat] {
        var marks: [CGFloat] = []
        for episode in episodes.dropFirst() where episode.start > 0 && episode.start < duration {
            let x = width * (episode.start / duration)
            if x >= (marks.last ?? 0) + 7 && width - x >= 7 { marks.append(x) }
        }
        return marks
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let displayedItem = player.currentItem
            let duration = displayedItem?.duration.seconds ?? 0
            let end = duration.isFinite && duration > 0 ? duration : 0
            let current = player.controlPosition(pendingJump)
            let visiblePreview = preview?.item === displayedItem ? preview?.seconds : nil
            let position = min(end, max(0, visiblePreview ?? (current.isFinite ? current : 0)))
            HStack(spacing: compactWidth ? 2 : 8) {
                PlaybackToggle(player: player).font(.body)
                // Reserve the longest timestamp so crossing an hour never moves the drag target.
                if !typeSize.isAccessibilitySize {
                    ZStack(alignment: .trailing) {
                        Text(History.clock(end)).hidden()
                        Text(History.clock(position))
                            .accessibilityIdentifier(mediaName == nil ? "localElapsed" : "elapsed")
                            .accessibilityValue(mediaName ?? "")
                    }
                }
                if end > 0 {
                    GeometryReader { bounds in
                        let width = max(1, bounds.size.width)
                        let progress = width * position / end
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.32)).frame(height: 3)
                            bufferedTrack(width: width, duration: end)
                            Capsule().fill(.white).frame(width: progress, height: 3)
                            ForEach(episodeMarks(width: width, duration: end), id: \.self) { x in
                                Capsule().fill(.white)
                                    .frame(width: 2, height: 10)
                                    .background(.black.opacity(0.8), in: Capsule().inset(by: -1))
                                    .offset(x: x - 1)
                                    .allowsHitTesting(false).accessibilityHidden(true)
                            }
                            Circle().fill(.white).frame(width: 14, height: 14)
                                .offset(x: Self.thumbLeft(progress: progress, width: width))
                        }
                        .frame(width: width, height: 44)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .updating($scrubbing) { _, active, _ in active = true }
                            .onChanged { drag in
                                // Reject expanded hit targets beyond the bar, but allow lifting for fine seeking.
                                guard bounds.size.width > 0, CGRect(origin: .zero, size: bounds.size).contains(drag.startLocation) else { return }
                                guard scrubPhase == .active, let item = displayedItem, item === player.currentItem,
                                      preview == nil || preview?.item === item else { return }
                                if preview == nil {
                                    NotificationCenter.default.post(name: AVPlayer.scrubBegan, object: player)
                                }
                                preview = Scrub(drag, item: item, previous: preview, width: width, duration: end, current: current)
                            }
                            .onEnded { drag in
                                defer { preview = nil }
                                guard scrubPhase == .active, let item = displayedItem, item === player.currentItem,
                                      preview?.item === item,
                                      CGRect(origin: .zero, size: bounds.size).contains(drag.startLocation) else { return }
                                let target = Scrub(drag, item: item, previous: preview, width: width, duration: end, current: current)
                                guard target.seconds != target.origin else { return }
                                // Keep absolute taps and deliberate rewinds. A thumb drag
                                // can be overtaken while the movie keeps playing.
                                if target.onThumb, target.seconds > target.origin,
                                   player.controlPosition(pendingJump) >= target.seconds { return }
                                player.jumpToTime(target.seconds, source: .scrub(origin: target.origin))
                            })
                        .onChange(of: scrubPhase) {
                            if scrubPhase != .active { preview = nil }
                        }
                        .onChange(of: scrubbing) {
                            if !scrubbing { preview = nil }
                        }
                        .background {
                            PlaybackProgressControl(position: position, duration: end,
                                                    describe: { [episodes] time in
                                let clock = History.clock(time)
                                guard let episode = episodeTime(at: time, in: episodes) else { return clock }
                                return episode + "，整段 " + clock
                            }) { [weak player, weak item = player.currentItem] seconds in
                                guard let player, let item, player.currentItem === item else { return }
                                player.jumpToTime(seconds, source: .slider)
                            }.frame(width: width, height: 44)
                        }
                    }.frame(height: 44)
                    if !typeSize.isAccessibilitySize { Text(History.clock(end)) }
                } else { Spacer() }
                AudioTrackMenu(player: player, rotated: display.tabletRotated && !display.windowed)
                if let repeatFile {
                    Button { repeatFile.wrappedValue.toggle() } label: {
                        Image(systemName: repeatFile.wrappedValue ? "repeat.1" : "repeat")
                            .font(.body).foregroundStyle(repeatFile.wrappedValue ? Color.mint : .white)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("循环播放当前视频")
                    .accessibilityValue(repeatFile.wrappedValue ? "已开启" : "已关闭")
                    .accessibilityIdentifier("repeatCurrentFile")
                }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Button { display.windowed.toggle() } label: {
                        Image(systemName: display.windowed ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left")
                            .font(.body).frame(width: 44, height: 44).contentShape(Rectangle())
                    }.accessibilityLabel(display.windowed ? "进入全屏" : "退出全屏")
                        .accessibilityIdentifier("videoFullscreen")
                }
            }
            .buttonStyle(.plain).foregroundStyle(.white)
            .font(.caption.monospacedDigit().weight(.medium))
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -36).allowsHitTesting(false))
            .overlay(alignment: .top) {
                if typeSize.isAccessibilitySize && preview == nil && end > 0 {
                    Text(History.clock(position) + " / " + History.clock(end))
                        .font(.headline.monospacedDigit())
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(.black.opacity(0.8), in: Capsule())
                        .offset(y: -50)
                        .allowsHitTesting(false)
                        .accessibilityIdentifier("transportTimes")
                } else if let preview {
                    VStack(spacing: 3) {
                        if preview.fine {
                            Text("精细定位").font(.caption.bold()).foregroundStyle(.mint)
                        } else if !preview.adjusted {
                            Text("上移后左右微调").font(.caption.weight(.medium))
                                .foregroundStyle(.white.opacity(0.9))
                        }
                        if let episode = episodeTime(at: position, in: episodes) {
                            let crossing = crossesEpisode(from: preview.origin, to: position, in: episodes)
                            Text((crossing ? "跨集 · " : "") + episode)
                                .font(.caption.weight(.medium)).foregroundStyle(.mint)
                                .accessibilityIdentifier("scrubEpisode")
                        }
                        Text(History.clock(position))
                            .font(.title2.monospacedDigit().weight(.semibold))
                            .accessibilityIdentifier("scrubPreview")
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 14))
                    .fixedSize(horizontal: false, vertical: true)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .offset(y: -82)
                    .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, UIDevice.current.userInterfaceIdiom == .pad ? 58 : 12).padding(.bottom, 10)
        }
    }
}

@MainActor
private final class FloatingPlayback: NSObject, ObservableObject, @MainActor AVPictureInPictureControllerDelegate {
    let possible: Bool
    let allowed: Bool

    init(allowed: Bool) {
        self.allowed = allowed
        possible = allowed && AVPictureInPictureController.isPictureInPictureSupported()
        super.init()
    }
    @Published private(set) var active = false
    @Published var failed = false
    private var controller: AVPictureInPictureController?
    private weak var layer: AVPlayerLayer?
    private var startup: Task<Void, Never>?
    private var starting = false

    func attach(_ layer: AVPlayerLayer) { self.layer = layer }

    func toggle() {
        guard possible else { return }
        if let controller {
            if controller.isPictureInPictureActive { controller.stopPictureInPicture() }
            return
        }
        // A retained full-screen controller can automatically reopen PiP on Home.
        // Only create one for a user request and release it as soon as PiP ends.
        guard let layer, let pip = AVPictureInPictureController(playerLayer: layer) else {
            failed = true
            return
        }
        do {
            let audio = AVAudioSession.sharedInstance()
            try audio.setCategory(.playback, mode: .moviePlayback)
            try audio.setActive(true)
        } catch { failed = true; return }
        controller = pip
        pip.canStartPictureInPictureAutomaticallyFromInline = false
        pip.delegate = self
        startup = Task { @MainActor [weak self, weak pip] in
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            for _ in 0..<25 {
                guard let pip, self?.controller === pip, !Task.isCancelled else { return }
                if pip.isPictureInPicturePossible {
                    self?.starting = true
                    pip.startPictureInPicture()
                    return
                }
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            }
            self?.releaseController()
            self?.failed = true
        }
    }

    private func releaseController() {
        startup?.cancel()
        startup = nil
        controller?.delegate = nil
        controller = nil
        starting = false
    }

    func background() {
        guard !starting && !active else { return }
        releaseController()
        layer?.player?.pause()
    }

    func detach(_ old: AVPlayerLayer) {
        guard old === layer else { return }
        controller?.stopPictureInPicture()
        releaseController()
        layer = nil
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        starting = false
        active = true
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        releaseController()
        failed = true
        if UIApplication.shared.applicationState == .background { layer?.player?.pause() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        releaseController()
        active = false
        if UIApplication.shared.applicationState == .background { layer?.player?.pause() }
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(layer?.player != nil)
    }
}

private struct MobileVideoSurface: UIViewRepresentable {
    final class Surface: UIView {
        let video = AVPlayerLayer()
        private var sizes: AnyCancellable?
        private var bottom = false

        func configure(_ player: AVPlayer, fill: Bool, alignBottom: Bool) {
            if video.player !== player {
                video.player = player
                sizes = player.publisher(for: \.currentItem)
                    .map { item -> AnyPublisher<CGSize, Never> in
                        guard let item else { return Just(.zero).eraseToAnyPublisher() }
                        return item.publisher(for: \.presentationSize).eraseToAnyPublisher()
                    }
                    .switchToLatest().receive(on: RunLoop.main)
                    .sink { [weak self] _ in self?.setNeedsLayout() }
            }
            bottom = fill && alignBottom
            video.videoGravity = fill ? .resizeAspectFill : .resizeAspect
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            var frame = bounds
            if bottom, let size = video.player?.currentItem?.presentationSize,
               size.width > 0, size.height > 0 {
                let height = bounds.width * size.height / size.width
                if height.isFinite && height > bounds.height {
                    frame.origin.y = bounds.maxY - height
                    frame.size.height = height
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            video.frame = frame
            CATransaction.commit()
        }
    }

    let pip: FloatingPlayback
    let player: AVPlayer
    let fill: Bool
    let alignBottom: Bool
    func makeCoordinator() -> FloatingPlayback { pip }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.backgroundColor = .black
        view.clipsToBounds = true
        view.layer.addSublayer(view.video)
        view.configure(player, fill: fill, alignBottom: alignBottom)
        pip.attach(view.video)
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.configure(player, fill: fill, alignBottom: alignBottom)
    }

    static func dismantleUIView(_ view: Surface, coordinator: FloatingPlayback) {
        coordinator.detach(view.video)
        view.video.player = nil
    }
}

private struct PlaybackSpeedPanel: View {
    let player: AVPlayer
    let preference: Binding<Float>?
    @Binding var presented: Bool
    @AppStorage("holdPlaybackRate") private var holdRate = 2.0
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.dynamicTypeSize) private var typeSize
    private var compact: Bool { verticalSize == .compact }
    private var portraitPhone: Bool { !compact && UIDevice.current.userInterfaceIdiom == .phone }
    private var dense: Bool { compact || (portraitPhone && typeSize <= .xLarge) }

    private func columns(_ count: Int) -> [GridItem] {
        if typeSize.isAccessibilitySize { return [GridItem(.adaptive(minimum: 132), spacing: 8)] }
        if dense { return Array(repeating: GridItem(.flexible(), spacing: 8), count: count) }
        return [GridItem(.adaptive(minimum: 84), spacing: 8)]
    }

    private func option(_ rate: Float, selected: Bool, hold: Bool = false,
                        action: @escaping () -> Void) -> some View {
        let title = PlaybackSpeed.title(rate)
        return Button {
            action()
            presented = false
        } label: {
            Text(title).font(.body.monospacedDigit().bold())
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Color.black : .white)
                .background(selected ? Color.mint : .white.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(hold ? "长按 " + title : (rate == 1 ? "正常速度" : title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    var body: some View {
        ZStack(alignment: portraitPhone ? .bottom : .center) {
            Color.black.opacity(0.28).onTapGesture { presented = false }
                .accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: dense ? 6 : 12) {
                    HStack {
                        Text("播放速度")
                        Spacer()
                        Button { presented = false } label: {
                            Image(systemName: "xmark").frame(width: 44, height: 44)
                        }.accessibilityLabel("关闭倍速面板")
                        .keyboardShortcut(".", modifiers: .command)
                    }
                    LazyVGrid(columns: columns(5)) {
                        ForEach(PlaybackSpeed.rates.filter { $0 <= 2 || player.currentItem?.canPlayFastForward == true }, id: \.self) { rate in
                            option(rate, selected: player.defaultRate == rate) {
                                PlaybackSpeed.apply(rate, to: player)
                                preference?.wrappedValue = rate
                            }
                        }
                    }
                    Text("长按倍速").padding(.top, dense ? 2 : 8)
                    LazyVGrid(columns: columns(4)) {
                        ForEach(PlaybackSpeed.holdRates, id: \.self) { rate in
                            option(Float(rate), selected: holdRate == rate, hold: true) { holdRate = rate }
                        }
                    }
                }.padding(compact || portraitPhone ? 12 : 20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: compact ? 516 : 500, maxHeight: dense ? 264 : (portraitPhone ? 460 : 340))
            .font(.headline).foregroundStyle(.white).tint(.white)
            .background(.black.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
            .padding(compact ? 8 : 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { presented = false }
    }
}

struct PrivatePlaybackExit: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "rectangle.portrait.and.arrow.right")
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.white)
        .accessibilityLabel("退出专区并上锁")
        .accessibilityIdentifier("exitPrivatePlayback")
    }
}

struct CinemaVideo: View {
    private let exitPrivatePlayback: (() -> Void)?
    @State private var sideMenuSize = CGSize.zero
    @StateObject private var pip: FloatingPlayback
    @Environment(\.playbackHidden) private var hidden
    @EnvironmentObject private var display: PlaybackDisplaySession
    private var fill: Bool { display.fill }
    @AppStorage("alignVideoBottom") private var alignBottom = false
    @AppStorage("raiseOriginalTransport") private var raiseOriginalTransport = false
    @State private var fitHint: String?
    private let cropWarning = "铺满可能裁掉字幕"

    private var offersBottomAlignment: Bool {
        fill && !alignBottom && !hidden.wrappedValue && !controlsLocked && fitHint == cropWarning
    }

    @ViewBuilder private var fitNotice: some View {
        if let fitHint, !controlsLocked {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { noticeContent(fitHint) }
                VStack(spacing: 2) { noticeContent(fitHint) }
            }
            .font(.callout.weight(.medium)).foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, offersBottomAlignment ? 4 : 10)
            .background {
                RoundedRectangle(cornerRadius: 16).fill(.black.opacity(0.78)).allowsHitTesting(false)
            }
            .padding(.horizontal, 64)
        }
    }

    @ViewBuilder private func noticeContent(_ message: String) -> some View {
        Text(message).allowsHitTesting(false)
            .accessibilityIdentifier(fill ? "cropHint" : "restoreFitHint")
        if offersBottomAlignment {
            Button { alignBottom = true } label: {
                Text("保留底部").fontWeight(.bold).foregroundStyle(.mint)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("keepCaptionBottom")
        }
    }
    private var tablet: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    let ratePreference: Binding<Float>?
    let episodes: [Work.ShortEpisode]
    let player: AVPlayer
    let mediaName: String?
    var sampleID: String? = nil
    var controlsLocked = false
    let canJump: Bool
    @State private var track: SubtitleTrack?
    @State private var filename = ""
    @State private var enabled = false
    @State private var delay = 0
    @StateObject private var embedded: MobileSubtitleOutput

    init(player: AVPlayer, sampleID: String? = nil, mediaName: String? = nil, controlsLocked: Bool = false,
         canJump: Bool, output: MobileSubtitleOutput? = nil, ratePreference: Binding<Float>? = nil, episodes: [Work.ShortEpisode] = [],
         allowsPictureInPicture: Bool = true, exitPrivatePlayback: (() -> Void)? = nil) {
        self.exitPrivatePlayback = exitPrivatePlayback
        _pip = StateObject(wrappedValue: FloatingPlayback(allowed: allowsPictureInPicture))
        self.ratePreference = ratePreference
        self.episodes = episodes
        self.player = player
        self.mediaName = mediaName
        self.sampleID = sampleID
        self.controlsLocked = controlsLocked
        self.canJump = canJump
        _embedded = StateObject(wrappedValue: output ?? MobileSubtitleOutput())
    }
    @State private var caption = ""
    @State private var timeObserver: Any?
    @State private var importAfterPanel = false
    @State private var importing = false
    @State private var failed = false
    @State private var previousRate: Float = 0
    @State private var loading: Task<Void, Never>?
    @Environment(\.scenePhase) private var phase

    private var surface: some View {
        MobileVideoSurface(pip: pip, player: player, fill: fill, alignBottom: alignBottom)
            .accessibilityIdentifier(tablet ? "tabletVideo" : "phoneVideo")
            .highPriorityGesture(MagnifyGesture(minimumScaleDelta: 0.06).onEnded { gesture in
                guard !controlsLocked, phase == .active else { return }
                if gesture.magnification >= 1.12 { display.fill = true }
                if gesture.magnification <= 0.88 { display.fill = false }
            })
            .ignoresSafeArea(edges: tablet || fill ? .all : [])
            .overlay { captions }
    }

    private var captions: some View {
        GeometryReader { proxy in
            let line = enabled ? caption : embedded.text
            if !line.isEmpty {
                Text(line)
                    .font(.system(size: min(28, max(16, proxy.size.width / 39)), weight: .semibold))
                    .multilineTextAlignment(.center).foregroundStyle(.white)
                    .padding(.horizontal, 12).padding(.vertical, 5)
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 7))
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, max(72, (proxy.size.height - proxy.size.width * 9 / 16) / 2 - 70))
                    .accessibilityIdentifier("caption")
            }
        }.allowsHitTesting(false)
    }

    private var sideControls: some View {
        HStack(spacing: 0) {
            if let exitPrivatePlayback {
                PrivatePlaybackExit(action: exitPrivatePlayback)
            } else if player.allowsExternalPlayback {
                RoutePicker().frame(width: 44, height: 44)
                    .accessibilityIdentifier("videoRoutePicker")
            }
            Button { display.fill.toggle() } label: {
                Image(systemName: fill ? "rectangle.compress.vertical" : "rectangle.expand.vertical")
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(fill ? "原始比例" : "铺满屏幕")
            .accessibilityIdentifier("videoFit")
            menu
            SpeedMenu(player: player, preference: ratePreference,
                      openPanel: !display.windowed ? { display.speedPanelOpen = true } : nil)
            if canJump { MobileTimeJump(episodes: episodes, player: player).id(player) }
        }.buttonStyle(.plain).foregroundStyle(.white)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { sideMenuSize = $0 }
            .padding(8)
    }

    var body: some View {
        surface
        .overlay(alignment: .top) {
            if !controlsLocked && !hidden.wrappedValue && !display.speedPanelOpen {
                LinearGradient(colors: [.black.opacity(0.68), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: 100).allowsHitTesting(false)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !controlsLocked && !hidden.wrappedValue && !display.speedPanelOpen {
                sideControls
            }
        }
        .modifier(PlaybackSwipes(fitHint: $fitHint, episodes: episodes, player: player, unlocked: !controlsLocked, pip: pip, sideMenuSize: sideMenuSize, canJump: canJump))
        .onChange(of: fill) {
            fitHint = fill ? (alignBottom ? "铺满时保留底部，左右仍可能裁切" : (hidden.wrappedValue ? "铺满可能裁掉字幕，可在字幕菜单保留底部" : cropWarning)) :
                (hidden.wrappedValue ? "已恢复原始比例" : nil)
        }
        .onChange(of: alignBottom) {
            if fill { fitHint = alignBottom ? "已保留画面底部" : "已恢复居中铺满" }
        }
        .onChange(of: hidden.wrappedValue) { fitHint = nil }
        .onChange(of: controlsLocked) { fitHint = nil }
        .task(id: fitHint) {
            guard let hint = fitHint else { return }
            do { try await Task.sleep(for: .seconds(offersBottomAlignment ? 4 : 2)) } catch { return }
            if fitHint == hint { fitHint = nil }
        }
        .overlay { fitNotice }
        .overlay(alignment: .bottom) {
            if canJump && !controlsLocked && !hidden.wrappedValue && !display.speedPanelOpen {
                GeometryReader { bounds in
                    // Leave room for burned-in dialogue and keep the lifted bar clear of side controls.
                    let raised = fill ? alignBottom : raiseOriginalTransport && bounds.size.width > bounds.size.height
                    let narrow = bounds.size.height < 460 && bounds.size.width > 500
                    let inset = raised ? min(220, bounds.size.height * (narrow ? 0.22 : 0.20)) : 0
                    PlaybackTransport(compactWidth: bounds.size.width < 460, mediaName: mediaName,
                                      player: player, episodes: episodes).id(player)
                        .padding(.horizontal, raised && narrow ? (tablet ? 22 : 58) : 0)
                        .padding(.bottom, inset)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .task(id: importing) {
            guard importing, ProcessInfo.processInfo.arguments.contains("-disconnectDuringCaptionPicker") else { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            if importing { simulateAudioDisconnect() }
        }
        #endif
        .onReceive(audioPauses.merge(with: display.timerExpired)) { _ in previousRate = 0 }
        .onChange(of: player) {
            display.speedPanelOpen = false
            display.subtitlePanelOpen = false
            importAfterPanel = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            pip.background()
        }
        .onChange(of: phase) { _, next in
            if next == .background { pip.background() }
        }
        .alert("画中画暂时不可用", isPresented: $pip.failed) {
            Button("好", role: .cancel) {}
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.types, allowsMultipleSelection: false) { result in
            if let url = try? result.get().first { load(url) }
            else { failed = true; restoreRate() }
        } onCancellation: { restoreRate() }
        .alert("无法读取字幕", isPresented: $failed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请选择 UTF-8 或带字节序标记的 UTF-16 字幕文件，支持 SRT 和 WebVTT。")
        }
        .onReceive(player.publisher(for: \.currentItem).removeDuplicates().receive(on: RunLoop.main)) {
            embedded.attach($0)
        }
        .onChange(of: enabled, initial: true) {
            stopObserving()
            guard enabled else { return }
            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(value: 1, timescale: 10), queue: .main
            ) { _ in MainActor.assumeIsolated { updateCaption() } }
        }
        .onDisappear {
            embedded.attach(nil)
            loading?.cancel()
            loading = nil
            previousRate = 0
            stopObserving()
        }
    }

    private func stopObserving() {
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
    }

    private static let types = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.plainText]

    private var menu: some View {
        SubtitlePicker(player: player, external: enabled, delay: delay, useEmbedded: {
            enabled = false
            updateCaption()
        }, didMute: embedded.clear,
        panel: $display.subtitlePanelOpen, rotated: display.tabletRotated && !display.windowed,
        panelDismissed: {
            guard importAfterPanel else { return }
            importAfterPanel = false
            importing = true
        }) {
            Section("画面与字幕") {
                if fill {
                    Button(alignBottom ? "恢复居中铺满" : "保留画面底部") {
                        display.subtitlePanelOpen = false
                        alignBottom.toggle()
                    }
                } else {
                    Button(raiseOriginalTransport ? "恢复横屏进度条位置" : "上移横屏进度条") {
                        display.subtitlePanelOpen = false
                        raiseOriginalTransport.toggle()
                    }
                }
            }
            Button("从文件载入字幕…") {
                previousRate = player.rate
                player.pause()
                if display.subtitlePanelOpen {
                    importAfterPanel = true
                    display.subtitlePanelOpen = false
                } else { importing = true }
            }
            if let sampleID, let url = Bundle.main.url(forResource: sampleID, withExtension: "srt") {
                Button("样片双语字幕") { display.subtitlePanelOpen = false; load(url) }
            }
            if track != nil {
                Section(filename) {
                    Button(enabled ? "关闭字幕" : "显示字幕") {
                        display.subtitlePanelOpen = false
                        enabled.toggle()
                        updateCaption()
                    }
                }
                if enabled {
                    Section(String(format: "字幕偏移 %+.1f 秒", Double(delay) / 10)) {
                        Button("提前 0.5 秒") { shift(delay - 5) }
                        Button("延后 0.5 秒") { shift(delay + 5) }
                        Button("恢复原时间") { shift(0) }
                    }
                }
            }
        } label: { selected in
            Image(systemName: enabled || selected != nil ? "captions.bubble.fill" : "captions.bubble")
                .foregroundStyle(enabled || selected != nil ? Color.mint : .white)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("字幕").accessibilityIdentifier("subtitles")
        .disabled(loading != nil)
    }

    private func shift(_ value: Int) {
        delay = value
        updateCaption()
    }

    private func updateCaption() {
        let text = enabled ? track?.text(at: player.currentTime().seconds - Double(delay) / 10) ?? "" : ""
        if text != caption { caption = text }
    }

    private func restoreRate() {
        if previousRate > 0 && phase == .active { player.rate = previousRate }
        previousRate = 0
    }

    private func load(_ url: URL) {
        loading = Task {
            let parsed = await Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try? SubtitleTrack.read(url)
            }.value
            guard !Task.isCancelled else { return }
            defer { loading = nil; restoreRate() }
            guard let parsed else { failed = true; return }
            track = parsed
            filename = url.lastPathComponent
            enabled = true
            shift(0)
        }
    }
}
#endif
