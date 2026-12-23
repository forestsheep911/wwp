import AVKit
import Combine
import SwiftUI

extension AVPlayer {
    static let manualJump = Notification.Name("WWP.ManualPlaybackJump")

    enum JumpSource: Equatable {
        case other, tap, swipe(origin: Double), scrub(origin: Double), miniRewind(origin: Double), step, timeEntry(origin: Double?), undo, slider

        var undoOrigin: Double? {
            switch self {
            case .swipe(let origin), .scrub(let origin), .timeEntry(.some(let origin)):
                return origin.isFinite && origin >= 0 ? origin : nil
            default:
                return nil
            }
        }

        // Only fixed labels can enter a copied diagnostic.
        var diagnosticLabel: String {
            switch self {
            case .other: "other"
            case .tap: "key"
            case .swipe: "swipe"
            case .scrub: "scrub"
            case .step, .miniRewind: "step"
            case .timeEntry: "time"
            case .undo: "undo"
            case .slider: "slider"
            }
        }
    }

    #if os(iOS)
    @MainActor func atPlaybackEnd(item: AVPlayerItem, pausedByViewer: Bool, jumpTarget: Double? = nil) -> Bool {
        let end = item.duration.seconds
        guard end.isFinite, end > 0 else { return true }
        // A paused seek parks just inside the last frame. The wider tolerance
        // used for natural completion must not consume that pause on a late event.
        if pausedByViewer, timeControlStatus == .paused {
            guard currentTime().seconds >= end - 1.0 / 600 else { return false }
            if let target = jumpTarget, target < end - 1.0 / 600 { return false }
        }
        if let target = jumpTarget, target >= end - 0.05 { return true }
        guard currentTime().seconds >= end - 0.25 else { return false }
        guard let target = jumpTarget else { return true }
        let tail = CMTime(seconds: max(target, end - 0.25), preferredTimescale: 600)
        return hasBufferedMedia(at: target, through: tail)
    }

    @MainActor func playableJumpTarget(_ requested: Double) -> Double {
        // A paused seek to the exclusive range end has no frame to buffer.
        // Keep playing seeks intact so they can still trigger automatic next.
        guard timeControlStatus == .paused, let end = currentItem?.duration.seconds,
              end.isFinite, end > 0, requested >= end else { return requested }
        return max(0, end - 0.1)
    }
    #endif

    @MainActor func jumpToTime(_ requested: Double, source: JumpSource = .other) {
        #if os(iOS)
        let target = playableJumpTarget(requested)
        #else
        let target = requested
        #endif
        NotificationCenter.default.post(name: Self.manualJump, object: self, userInfo: ["seconds": target, "source": source])
        seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

#if os(macOS) || os(iOS)
enum PlaybackSpeed {
    #if os(iOS)
    static let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4, 8]
    static let holdRates = [1.5, 2.0, 3.0, 4.0]
    #else
    static let rates: [Float] = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    #endif

    static func title(_ rate: Float) -> String {
        rate.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))) + "×"
    }

    @MainActor static func apply(_ speed: Float, to player: AVPlayer) {
        guard rates.contains(speed) else { return }
        player.defaultRate = speed
        if player.rate > 0 { player.rate = speed }
    }
}

struct SpeedMenu: View {
    let player: AVPlayer
    var preference: Binding<Float>? = nil
    @State private var selected: Float = 1
    @State private var fastForward = false
    #if os(iOS)
    @AppStorage("holdPlaybackRate") private var holdRate = 2.0
    @Environment(\.verticalSizeClass) private var verticalSize
    #endif

    private func choices(_ rates: [Float]) -> some View {
        ForEach(rates, id: \.self) { rate in
            Button {
                PlaybackSpeed.apply(rate, to: player)
                preference?.wrappedValue = rate
            } label: {
                Text(rate == 1 ? "正常速度" : PlaybackSpeed.title(rate))
                if selected == rate { Image(systemName: "checkmark") }
            }
        }
    }

    var openPanel: (() -> Void)? = nil

    private var speedLabel: some View {
        Text(PlaybackSpeed.title(selected))
            .font(.system(size: 13, weight: .semibold).monospacedDigit())
            .foregroundStyle(selected == 1 ? Color.white : .mint)
            #if os(iOS)
            .frame(width: 46, height: 26)
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(.white.opacity(0.8), lineWidth: 1))
            .frame(width: 48, height: 44).contentShape(Rectangle())
            #else
            .frame(width: 44, height: 36)
            #endif
    }

    private var systemMenu: some View {
        Menu {
            let rates = PlaybackSpeed.rates.filter { $0 <= 2 || fastForward }
            #if os(iOS)
            if verticalSize == .compact {
                let common: [Float] = [1, 1.25, 1.5, 2]
                choices(common)
                Menu("更多倍速") { choices(rates.filter { !common.contains($0) }) }
            }
            Menu {
                ForEach(PlaybackSpeed.holdRates, id: \.self) { rate in
                    Button { holdRate = rate } label: {
                        Text("长按 " + PlaybackSpeed.title(Float(rate)))
                        if holdRate == rate { Image(systemName: "checkmark") }
                    }
                }
            } label: {
                Label("长按倍速 · " + PlaybackSpeed.title(Float(holdRate)), systemImage: "hand.tap")
            }
            .accessibilityIdentifier("holdSpeedMenu")
            if verticalSize != .compact {
                Divider()
                choices(rates)
            }
            #else
            choices(rates)
            #endif
        } label: { speedLabel }
    }

    var body: some View {
        Group {
            if let openPanel {
                Button(action: openPanel) { speedLabel }.buttonStyle(.plain)
            } else {
                systemMenu
            }
        }
        .accessibilityLabel("播放速度")
        .accessibilityIdentifier("playbackSpeed")
        .accessibilityValue(PlaybackSpeed.title(selected))
        .help("播放速度")
        #if os(iOS)
        .onReceive(player.publisher(for: \.currentItem)
            .map { item in
                item?.publisher(for: \.canPlayFastForward).eraseToAnyPublisher()
                    ?? Just(false).eraseToAnyPublisher()
            }
            .switchToLatest().removeDuplicates().receive(on: RunLoop.main)) { fastForward = $0 }
        #endif
        .onReceive(player.publisher(for: \.defaultRate).removeDuplicates().receive(on: RunLoop.main)) {
            if selected != $0 { selected = $0 }
        }
    }
}

@MainActor
struct AudioTracks {
    let item: AVPlayerItem
    let group: AVMediaSelectionGroup
    let options: [AVMediaSelectionOption]

    static func load(_ item: AVPlayerItem) async -> AudioTracks? {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .audible),
              !Task.isCancelled else { return nil }
        let options = group.options.filter { $0.isPlayable }
        guard options.count > 1 else { return nil }
        return AudioTracks(item: item, group: group, options: options)
    }

    var current: Int? {
        guard let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return nil }
        return options.firstIndex(of: option)
    }

    func select(_ index: Int?, on player: AVPlayer) {
        guard player.currentItem === item else { return }
        if let index {
            guard options.indices.contains(index) else { return }
            item.select(options[index], in: group)
        } else {
            item.selectMediaOptionAutomatically(in: group)
        }
    }

    func name(_ index: Int) -> String {
        let option = options[index]
        let label = option.displayName(with: Locale(identifier: "zh-Hans"))
        return "音轨 \(index + 1) · " + label
    }
}

// AVKit can reselect a preferred subtitle after a nil selection. Keep suppression
// on this item only, without changing automatic language selection for audio.
private final class MutedSubtitles: AVPlayerItemLegibleOutput, @unchecked Sendable {}

struct EmbeddedSubtitles {
    let item: AVPlayerItem
    let group: AVMediaSelectionGroup
    let options: [AVMediaSelectionOption]

    static func load(_ item: AVPlayerItem) async -> Self? {
        guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible),
              !Task.isCancelled else { return nil }
        let playable = group.options.filter { $0.isPlayable }
        let full = playable.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
        let options = full + playable.filter { $0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
        return options.isEmpty ? nil : Self(item: item, group: group, options: options)
    }

    static func isMuted(_ item: AVPlayerItem) -> Bool { item.outputs.contains { $0 is MutedSubtitles } }

    private var mute: MutedSubtitles? {
        item.outputs.first { $0 is MutedSubtitles } as? MutedSubtitles
    }

    var current: Int? {
        guard mute == nil else { return nil }
        guard let option = item.currentMediaSelection.selectedMediaOption(in: group) else { return nil }
        return options.firstIndex(of: option)
    }

    func name(_ index: Int) -> String {
        let option = options[index]
        let prefix = option.hasMediaCharacteristic(.containsOnlyForcedSubtitles) ? "仅强制字幕" : "字幕轨"
        return "\(prefix) \(index + 1) · " + option.displayName(with: Locale(identifier: "zh-Hans"))
    }

    func select(_ index: Int?, on player: AVPlayer, redeliver: Bool = true) {
        guard player.currentItem === item else { return }
        if let index {
            guard options.indices.contains(index) else { return }
            let wasMuted = mute != nil
            guard wasMuted || current != index else { return }
            if let mute { item.remove(mute) }
            item.select(options[index], in: group)
            #if os(iOS)
            // Redeliver the active cue even when the switch falls inside a long sample.
            let time = item.currentTime()
            if redeliver && time.isNumeric && item.status == .readyToPlay {
                item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
            }
            #endif
        } else {
            if mute == nil {
                let output = MutedSubtitles()
                output.suppressesPlayerRendering = true
                item.add(output)
            }
            if group.allowsEmptySelection { item.select(nil, in: group) }
        }
    }
}

struct SubtitleChoice: Codable, Equatable {
  let asset: String
  let language: String?
  let forced: Bool
  let ordinal: Int
  let count: Int

  private static func matching(_ options: [AVMediaSelectionOption], language: String, forced: Bool) -> [Int] {
    options.indices.filter {
      (options[$0].extendedLanguageTag ?? "").lowercased() == language &&
        options[$0].hasMediaCharacteristic(.containsOnlyForcedSubtitles) == forced
    }
  }

  init(asset: String, tracks: EmbeddedSubtitles, index: Int?) {
    self.asset = asset
    if let index {
      let option = tracks.options[index]
      let tag = (option.extendedLanguageTag ?? "").lowercased()
      let onlyForced = option.hasMediaCharacteristic(.containsOnlyForcedSubtitles)
      let matches = Self.matching(tracks.options, language: tag, forced: onlyForced)
      language = tag
      forced = onlyForced
      ordinal = matches.firstIndex(of: index) ?? -1
      count = matches.count
    } else {
      language = nil
      forced = false
      ordinal = 0
      count = 0
    }
  }

  @MainActor
  func restore(on player: AVPlayer, stillCurrent: () -> Bool) async {
    guard let item = player.currentItem else { return }
    // Let AVKit finish its initial language selection before seeking to the resume position.
    for _ in 0..<80 where item.status == .unknown {
      guard !Task.isCancelled, player.currentItem === item else { return }
      try? await Task.sleep(for: .milliseconds(50))
    }
    // A manual choice made while the asset was loading takes priority.
    guard item.status == .readyToPlay, let tracks = await EmbeddedSubtitles.load(item),
      !Task.isCancelled, player.currentItem === item,
      stillCurrent() else { return }
    guard let language else { tracks.select(nil, on: player); return }
    let matches = Self.matching(tracks.options, language: language, forced: forced)
    guard matches.count == count, matches.indices.contains(ordinal) else { return }
    tracks.select(matches[ordinal], on: player, redeliver: false)
  }
}

private enum SubtitleChoiceHandler: EnvironmentKey {
    static let defaultValue: @MainActor (EmbeddedSubtitles, Int?) -> Void = { _, _ in }
}

extension EnvironmentValues {
    var subtitleChoiceHandler: @MainActor (EmbeddedSubtitles, Int?) -> Void {
        get { self[SubtitleChoiceHandler.self] }
        set { self[SubtitleChoiceHandler.self] = newValue }
    }
}

struct SubtitlePicker<Content: View, Label: View>: View {
    let player: AVPlayer
    let external: Bool
    let delay: Int
    let useEmbedded: () -> Void
    var didMute: () -> Void = {}
    @Environment(\.subtitleChoiceHandler) private var saveChoice
    var didChoose: (EmbeddedSubtitles, Int?) -> Void = { _, _ in }
    #if os(iOS)
    @Environment(\.dynamicTypeSize) private var panelTypeSize
    var panel: Binding<Bool>
    var rotated: Bool
    var panelDismissed: () -> Void = {}
    #endif

    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: (String?) -> Label
    @State private var item: AVPlayerItem?
    @State private var tracks: EmbeddedSubtitles?
    @State private var selected: Int?

    private func closePanel() {
        #if os(iOS)
        panel.wrappedValue = false
        #endif
    }

    @ViewBuilder private var options: some View {
        if let tracks, tracks.item === item {
            Section("片内字幕") {
                ForEach(tracks.options.indices, id: \.self) { index in
                    Button {
                        guard player.currentItem === tracks.item else { return }
                        useEmbedded()
                        tracks.select(index, on: player)
                        didChoose(tracks, index)
                        saveChoice(tracks, index)
                        selected = tracks.current
                        closePanel()
                    } label: {
                        Text(tracks.name(index))
                        if selected == index { Image(systemName: "checkmark") }
                    }
                }
                Button("关闭片内字幕") {
                    guard player.currentItem === tracks.item else { return }
                    tracks.select(nil, on: player)
                    if !external {
                        didChoose(tracks, nil)
                        saveChoice(tracks, nil)
                    }
                    didMute()
                    selected = nil
                    closePanel()
                }
            }
        }
        content()
    }

    private var icon: some View { label(selected.flatMap { tracks?.name($0) }) }

    var body: some View {
        Group {
            #if os(iOS)
            if rotated {
                Button { panel.wrappedValue = true } label: { icon }
                    .buttonStyle(.plain)
                    .sheet(isPresented: panel, onDismiss: panelDismissed) {
                        RotatedPlaybackSheet {
                            VStack {
                                HStack {
                                    Text("字幕").font(.title2.bold())
                                    Spacer()
                                    Button("关闭", action: closePanel).accessibilityIdentifier("closeSubtitlePanel")
                                }.padding()
                                List { options }
                            }
                        }
                    }
            } else {
                Button { panel.wrappedValue = true } label: { icon }
                    .buttonStyle(.plain)
                    .popover(isPresented: panel, arrowEdge: .top) {
                        List { options }
                            .listStyle(.plain)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: panelTypeSize >= .xxLarge ? 310 : 280,
                                   height: tracks == nil && !external ? (panelTypeSize >= .xxLarge ? 225 : 160) : 270)
                            .presentationCompactAdaptation(.popover)
                            .onDisappear(perform: panelDismissed)
                    }
            }
            #else
            Menu { options } label: { icon }
            #endif
        }
        .accessibilityValue(selected.flatMap { tracks?.name($0) } ??
            (external ? String(format: "%+.1f 秒", Double(delay) / 10) : "关闭"))
        .onReceive(player.publisher(for: \.currentItem).removeDuplicates().receive(on: RunLoop.main)) { value in
            if item !== value { item = value }
        }
        .task(id: item) {
            tracks = nil
            selected = nil
            guard let item, let loaded = await EmbeddedSubtitles.load(item),
                  player.currentItem === item, !Task.isCancelled else { return }
            tracks = loaded
            if external { loaded.select(nil, on: player) }
            selected = loaded.current
        }
        .onChange(of: external) {
            if external {
                tracks?.select(nil, on: player)
                didMute()
                selected = nil
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.mediaSelectionDidChangeNotification)
            .receive(on: RunLoop.main)) { note in
            guard let tracks, note.object as? AVPlayerItem === tracks.item,
                  player.currentItem === tracks.item else { return }
            selected = tracks.current
            if selected != nil && external { useEmbedded() }
        }
    }
}

#if os(iOS)
@MainActor
final class PlaybackAudioLanguage {
    private var language: String?

    func remember(_ index: Int?, in tracks: AudioTracks) {
        language = nil
        guard let index, let tag = tracks.options[index].extendedLanguageTag?.lowercased(),
              !tag.isEmpty, tag != "und", uniqueIndex(tag, in: tracks) != nil else { return }
        language = tag
    }

    private func uniqueIndex(_ tag: String, in tracks: AudioTracks) -> Int? {
        let matches = tracks.options.indices.filter {
            tracks.options[$0].extendedLanguageTag?.lowercased() == tag
        }
        return matches.count == 1 ? matches.first : nil
    }

    func restore(on player: AVPlayer, until deadline: ContinuousClock.Instant) async throws {
        guard let tag = language, let item = player.currentItem else { return }
        // Don't hold a playable movie indefinitely for optional track metadata.
        // AVFoundation's async load may outlive cancellation, so only the caller selects.
        var loaded: AudioTracks?
        var finished = false
        let lookup = Task { @MainActor in
            loaded = await AudioTracks.load(item)
            #if DEBUG && targetEnvironment(simulator)
            // Simulate a metadata provider that replies even after cancellation.
            if ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"] != nil,
               ProcessInfo.processInfo.arguments.contains("-delayAudioLookup") {
                await withCheckedContinuation { continuation in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 12) { continuation.resume() }
                }
            }
            #endif
            finished = true
        }
        defer { lookup.cancel() }
        var readyLimit: ContinuousClock.Instant?
        while !finished {
            try Task.checkCancellation()
            guard player.currentItem === item, language == tag else { return }
            if item.status == .failed || player.status == .failed { throw PlaybackIssue.failed }
            if item.status == .readyToPlay {
                if readyLimit == nil { readyLimit = .now + .milliseconds(500) }
                if let readyLimit, ContinuousClock.now >= readyLimit { return }
            } else if ContinuousClock.now >= deadline {
                throw PlaybackIssue.loadTimeout
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        try Task.checkCancellation()
        guard let tracks = loaded, language == tag, let index = uniqueIndex(tag, in: tracks) else { return }
        tracks.select(index, on: player)
    }
}

extension EnvironmentValues {
    @Entry var playbackAudioLanguage: PlaybackAudioLanguage? = nil
}
#endif

struct AudioTrackMenu: View {
    #if os(iOS)
    @Environment(\.playbackAudioLanguage) private var audioLanguage
    #endif

    private func choose(_ index: Int?, in tracks: AudioTracks) {
        guard tracks.item === player.currentItem else { return }
        #if os(iOS)
        audioLanguage?.remember(index, in: tracks)
        #endif
        tracks.select(index, on: player)
    }

    let player: AVPlayer
    @State private var item: AVPlayerItem?
    @State private var tracks: AudioTracks?
    @State private var selected: Int?

    var rotated = false
    @State private var showingTracks = false

    private var icon: some View {
        Image(systemName: "waveform")
            .foregroundStyle(.white)
            #if os(iOS)
            .frame(width: 44, height: 44).background(.black.opacity(0.7), in: Circle())
            #else
            .frame(width: 36, height: 36)
            #endif
    }

    private func standardMenu(_ tracks: AudioTracks) -> some View {
        Menu {
            ForEach(tracks.options.indices, id: \.self) { index in
                Button {
                    choose(index, in: tracks)
                } label: {
                    Text(tracks.name(index))
                    if selected == index { Image(systemName: "checkmark") }
                }
            }
            Divider()
            Button("恢复自动选择") { choose(nil, in: tracks) }
        } label: { icon }
    }

    #if os(iOS)
    private func rotatedMenu(_ tracks: AudioTracks) -> some View {
        Button { showingTracks = true } label: { icon }
            .buttonStyle(.plain)
            .sheet(isPresented: $showingTracks) {
                RotatedPlaybackSheet {
                    VStack {
                        HStack {
                            Text("音轨").font(.title2.bold())
                            Spacer()
                            Button("关闭") { showingTracks = false }
                        }.padding()
                        List {
                            ForEach(tracks.options.indices, id: \.self) { index in
                                Button {
                                    choose(index, in: tracks)
                                    showingTracks = false
                                } label: {
                                    HStack {
                                        Text(tracks.name(index))
                                        Spacer()
                                        if selected == index { Image(systemName: "checkmark") }
                                    }.frame(minHeight: 44).contentShape(Rectangle())
                                }
                                .accessibilityLabel(tracks.name(index))
                                .accessibilityAddTraits(selected == index ? .isSelected : [])
                            }
                            Button("恢复自动选择") {
                                choose(nil, in: tracks)
                                showingTracks = false
                            }
                        }
                    }
                }
            }
    }
    #endif

    var body: some View {
        ZStack {
            if let tracks, tracks.item === item {
                Group {
                    #if os(iOS)
                    if rotated { rotatedMenu(tracks) } else { standardMenu(tracks) }
                    #else
                    standardMenu(tracks)
                    #endif
                }
                .onDisappear { showingTracks = false }
                .accessibilityLabel("音轨")
                .accessibilityValue(selected.map { tracks.name($0) } ?? "自动")
                .accessibilityIdentifier("audioTracks")
                #if os(macOS)
                .help("切换音轨（A）")
                #else
                .help("切换音轨")
                #endif
                .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.mediaSelectionDidChangeNotification,
                                                               object: tracks.item).receive(on: RunLoop.main)) { _ in
                    if player.currentItem === tracks.item { selected = tracks.current }
                }
            }
        }
        .onReceive(player.publisher(for: \.currentItem).removeDuplicates().receive(on: RunLoop.main)) { value in
            if item !== value { item = value }
        }
        .task(id: item) {
            tracks = nil
            selected = nil
            guard let item, let loaded = await AudioTracks.load(item), player.currentItem === item,
                  !Task.isCancelled else { return }
            selected = loaded.current
            tracks = loaded
        }
    }
}
#endif

final class History: ObservableObject {
    private let store: UserDefaults
    private let key = "local.samples.progress"
    @Published private var positions: [String: Double]

    init(store: UserDefaults = ProcessInfo.processInfo.arguments.contains("-uiTests") ? UserDefaults(suiteName: "wwp.uiTests")! : .standard) {
        self.store = store
        if ProcessInfo.processInfo.arguments.contains("-resetTestHistory") && ProcessInfo.processInfo.arguments.contains("-uiTests") {
            store.removeObject(forKey: key)
            #if os(iOS)
            for name in store.dictionaryRepresentation().keys where name.hasPrefix(bookmarkPrefix) {
                store.removeObject(forKey: name)
            }
            #endif
        }
        positions = store.dictionary(forKey: key) as? [String: Double] ?? [:]
    }

    var latest: Film? {
        Film.library.filter { seconds($0) > 0 }.max {
            positions[$0.id + ".timestamp", default: 0] < positions[$1.id + ".timestamp", default: 0]
        }
    }

    func seconds(_ film: Film) -> Double { positions[film.id, default: 0] }

    func lastPlayed(_ film: Film) -> Double { positions[film.id + ".timestamp", default: 0] }

    #if os(macOS)
    private let bookmarkPrefix = "mac.bookmarks."
    #elseif os(iOS)
    private let bookmarkPrefix = "local.bookmarks."
    #endif

    #if os(macOS) || os(iOS)
    func bookmarks(_ film: Film) -> [Int] {
        store.array(forKey: bookmarkPrefix + film.id) as? [Int] ?? []
    }

    func setBookmarks(_ times: [Int], for film: Film) {
        objectWillChange.send()
        let key = bookmarkPrefix + film.id
        if times.isEmpty { store.removeObject(forKey: key) }
        else { store.set(times, forKey: key) }
    }

    #endif

    #if os(macOS)
    func relink(_ film: Film, to replacement: Film) {
        guard film.id != replacement.id else { return }
        setBookmarks(bookmarks(film), for: replacement)
        setBookmarks([], for: film)
        for suffix in ["", ".timestamp"] {
            positions[replacement.id + suffix] = positions.removeValue(forKey: film.id + suffix)
        }
        store.set(positions, forKey: key)
    }
    #endif

    func forget(_ film: Film) {
        positions.removeValue(forKey: film.id)
        positions.removeValue(forKey: film.id + ".timestamp")
        store.set(positions, forKey: key)
    }

    static func clock(_ value: Double) -> String {
        let t = Int(value)
        return t >= 3600 ? String(format: "%d:%02d:%02d", t/3600, t/60%60, t%60) : String(format: "%02d:%02d", t/60, t%60)
    }

    func caption(_ film: Film) -> String {
        seconds(film) > 0 ? Self.clock(seconds(film)) : (film.file == nil ? "24 秒" : Self.clock(film.duration))
    }

    func save(_ film: Film, time: Double, duration: Double) {
        guard time.isFinite, duration.isFinite, duration > 0 else { return }
        let value = time >= duration - 0.5 || time < 1 ? 0 : time
        guard positions[film.id] != value else { return }
        positions[film.id] = value
        positions[film.id + ".timestamp"] = Date().timeIntervalSince1970
        store.set(positions, forKey: key)
    }
}

#if !os(macOS)
struct Player: View {
    #if os(iOS)
    @State private var controlsHidden = false
    @State private var controlsLocked = false
    @State private var brightness = PlaybackBrightness()
    @StateObject private var playbackDisplay = PlaybackDisplaySession()
    let queue: MobileQueue
    let files: MobileFiles
    @State private var access: MovieAccess?
    @State private var localOutput: MobileSubtitleOutput?
    @State private var index: Int
    @State private var origin: MobileQueue.Origin
    @State private var invalidBookmark = false
    @State private var automatic = false
    @State private var repeatFile = false
    private var canRepeatFile: Bool {
        ready && !failed && !automatic && !playbackDisplay.episodeStopActive
    }
    private enum Panel { case queue, bookmarks }
    @State private var panel: Panel?
    @State private var resumeAfterPanel = false
    @State private var audioPause: PlaybackAudioPause?
    @State private var speed: Float = 1
    private var film: Film { queue.films[index] }

    init(queue: MobileQueue, files: MobileFiles, history: History) {
        self.queue = queue
        self.files = files
        self.history = history
        _index = State(initialValue: queue.start)
        _origin = State(initialValue: queue.origin)
    }

    private func select(_ target: Int) {
        panel = nil
        if target == index {
            if resumeAfterPanel && phase == .active { player?.play() }
            resumeAfterPanel = false
            return
        }
        resumeAfterPanel = false
        repeatFile = false
        if playbackDisplay.stopAfterFile { playbackDisplay.setSleepTimer(seconds: nil) }
        speed = player?.defaultRate ?? speed
        stop()
        origin = .resume
        invalidBookmark = false
        playbackDisplay.fill = false
        index = target
    }

    private func present(_ choice: Panel) {
        resumeAfterPanel = (player?.rate ?? 0) > 0
        player?.pause()
        save()
        panel = choice
    }

    private var queueButton: some View {
        Button {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-localPausedTail"),
               let item = player?.currentItem, player?.timeControlStatus == .paused {
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                return
            }
            if ProcessInfo.processInfo.arguments.contains("-localLateEnd"), let item = player?.currentItem {
                player?.pause()
                Task { @MainActor in
                    let target = CMTime(seconds: 6, preferredTimescale: 600)
                    if await item.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) {
                        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                    }
                }
                return
            }
            #endif
            present(.queue)
        } label: {
            Label("\(index + 1)/\(queue.films.count)", systemImage: "list.bullet")
                .font(.subheadline.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(automatic ? Color.mint : .white)
                .frame(maxWidth: 78, minHeight: 44)
        }
        .accessibilityLabel("播放列表")
        .accessibilityValue(film.title)
        .accessibilityIdentifier("localQueue")
    }
    #else
    let film: Film
    #endif
    let history: History
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var ready = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if failed {
                #if os(iOS)
                if invalidBookmark {
                    ContentUnavailableView {
                        Label("这个书签已不可用", systemImage: "bookmark.slash")
                    } actions: {
                        Button("按原进度播放") {
                            invalidBookmark = false
                            failed = false
                            origin = .resume
                        }
                    }
                } else {
                    ContentUnavailableView("无法播放影片", systemImage: "film", description: Text("请检查文件是否仍可访问，或选择系统支持的格式。"))
                }
                #else
                ContentUnavailableView("无法播放影片", systemImage: "film", description: Text("请检查文件是否仍可访问，或选择系统支持的格式。"))
                #endif
            } else if let player {
                #if os(iOS)
                CinemaVideo(player: player, sampleID: access?.film.file == nil ? film.id : nil,
                            controlsLocked: controlsLocked, canJump: ready, output: localOutput)
                    .environment(\.subtitleChoiceHandler, { tracks, index in
                        guard player.currentItem === tracks.item, access?.id == film.id else { return }
                        files.rememberSubtitle(tracks, index: index, film: film)
                    })
                    .id(player)
                #else
                CinemaVideo(player: player)
                #endif
            }
            #if !os(tvOS)
            if !controlsLocked && !controlsHidden && !playbackDisplay.speedPanelOpen {
              HStack(spacing: 0) {
                  Button { dismiss() } label: {
                      Image(systemName: "arrow.left").frame(width: 44, height: 44)
                  }.accessibilityLabel("返回片库").accessibilityIdentifier("close")
                  if let player, ready, !failed {
                      Text(film.title).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
                      Button { present(.bookmarks) } label: {
                          Image(systemName: history.bookmarks(film).isEmpty ? "bookmark" : "bookmark.fill")
                              .frame(width: 44, height: 44)
                      }.accessibilityLabel("时间书签").accessibilityIdentifier("localBookmarks")
                  }
                  if queue.films.count > 1 && (ready || failed) { queueButton }
              }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).foregroundStyle(.white).shadow(radius: 2).padding(8).padding(.trailing, 232)
            }
            #endif
        }
        #if os(iOS)
        .playbackTouchLock(ready && !failed ? player : nil, locked: $controlsLocked, hidden: $controlsHidden)
        .onChange(of: failed) { if failed { playbackDisplay.lockNextEpisode = false } }
        .onChange(of: audioPause) { if audioPause != nil { playbackDisplay.lockNextEpisode = false } }
        .pauseOnAudioLoss(player, ready: ready && !failed, paused: $audioPause) {
            controlsHidden = false
            controlsLocked = false
            resumeAfterPanel = false
            save()
        }
        .environment(\.playbackBrightness, brightness)
        .environmentObject(playbackDisplay)
        .environment(\.hasFollowingFile, index + 1 < queue.films.count || repeatFile)
        .environment(\.repeatCurrentFile, canRepeatFile ? $repeatFile : nil)
        .onChange(of: automatic) { if automatic { repeatFile = false } }
        .onChange(of: playbackDisplay.episodeStopActive) {
            if playbackDisplay.episodeStopActive { repeatFile = false }
        }
        .onDisappear {
            brightness.finish()
            playbackDisplay.restore()
        }
        .allowsHitTesting(panel == nil)
        .accessibilityHidden(panel != nil)
        .overlay {
            if let panel {
                ZStack {
                    Color.black.opacity(0.55).ignoresSafeArea().onTapGesture { select(index) }
                    if panel == .queue {
                        MobileQueuePanel(films: queue.films, index: index, history: history,
                                         automatic: $automatic, select: select)
                    } else if let player {
                        MobileBookmarks(player: player, film: film, history: history) { select(index) }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayer.playbackIntent)) { note in
            guard let source = note.object as? AVPlayer, source === player,
                  let paused = note.userInfo?["paused"] as? Bool else { return }
            playbackDisplay.pausedByViewer = paused
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let player, let item = note.object as? AVPlayerItem, item === player.currentItem,
                  player.atPlaybackEnd(item: item, pausedByViewer: playbackDisplay.pausedByViewer) else { return }
            history.forget(film)
            if playbackDisplay.stopAfterFile {
                playbackDisplay.setSleepTimer(seconds: nil)
                playbackDisplay.lockNextEpisode = false
                controlsLocked = false
                player.pause()
                return
            }
            if repeatFile, canRepeatFile, phase == .active, panel == nil, audioPause == nil {
                player.jumpToTime(0)
                player.play()
                return
            }
            playbackDisplay.lockNextEpisode = controlsLocked && automatic && phase == .active &&
                panel == nil && index + 1 < queue.films.count
            controlsLocked = false
            guard automatic, phase == .active, panel == nil else { return }
            if index + 1 < queue.films.count { select(index + 1) }
            else { dismiss() }
        }
        #elseif os(tvOS)
        .ignoresSafeArea().onExitCommand { dismiss() }
        #endif
        .task(id: playbackID) {
            #if os(iOS)
            access = files.open(film)
            let source = access?.film.mediaURL
            #else
            let source = film.mediaURL
            #endif
            guard let url = source else {
                failed = true
                return
            }
            let engine = AVPlayer(url: url)
            var seconds = history.seconds(film)
            #if os(iOS)
            switch origin {
            case .resume: break
            case .beginning: seconds = 0
            case .bookmark(let initialBookmark):
                let duration = try? await engine.currentItem?.asset.load(.duration).seconds
                guard !Task.isCancelled else { return }
                guard let duration, duration.isFinite, initialBookmark >= 0, Double(initialBookmark) < duration,
                      history.bookmarks(film).contains(initialBookmark) else {
                    invalidBookmark = true
                    failed = true
                    return
                }
                seconds = Double(initialBookmark)
            }
            let output = MobileSubtitleOutput()
            output.attach(engine.currentItem)
            localOutput = output
            #endif
            player = engine
            #if os(iOS)
            await files.restoreSubtitle(engine, film: film)
            guard !Task.isCancelled, engine === player else { return }
            #endif
            let start = CMTime(seconds: seconds, preferredTimescale: 600)
            let positioned = await engine.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero)
            guard !Task.isCancelled, engine === player else { return }
            #if os(iOS)
            guard positioned else { failed = true; return }
            #endif
            ready = true
            #if os(iOS)
            playbackDisplay.pausedByViewer = false
            PlaybackSpeed.apply(speed, to: engine)
            if audioPause == nil { engine.play() }
            #else
            engine.play()
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                if engine.currentItem?.status == .failed { failed = true; break }
                save()
            }
        }
        .onChange(of: phase) { _, value in
            if value != .active { save() }
            #if os(iOS)
            brightness.handle(value)
            if value == .background { resumeAfterPanel = false }
            #endif
        }
        .onDisappear { stop() }
    }

    private var playbackID: String {
        #if os(iOS)
        return film.id + "@\(origin)"
        #else
        return film.id
        #endif
    }

    private func stop() {
        player?.pause()
        save()
        ready = false
        failed = false
        player?.replaceCurrentItem(with: nil)
        player = nil
        #if os(iOS)
        localOutput?.attach(nil)
        localOutput = nil
        access = nil
        #endif
    }

    private func save() {
        guard ready, let player, let item = player.currentItem, item.status == .readyToPlay else { return }
        history.save(film, time: player.currentTime().seconds, duration: item.duration.seconds)
    }
}

#endif

#if os(macOS) || os(iOS)
enum PlaybackTime {
    static func seconds(_ text: String, duration: Double) -> Double? {
        guard duration.isFinite, let total = parse(text), total < duration else { return nil }
        return total
    }

    static func parse(_ text: String) -> Double? {
        let fields = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(fields.count) else { return nil }
        var total = 0.0
        for (index, field) in fields.enumerated() {
            guard !field.isEmpty, field.utf8.allSatisfy({ (48...57).contains($0) }),
                  let value = Int(field), index == 0 || (field.count <= 2 && value < 60) else { return nil }
            total = total * 60 + Double(value)
        }
        return total
    }

    @MainActor
    static func jump(_ text: String, player: AVPlayer, item: AVPlayerItem, origin: Double? = nil) -> Bool {
        guard player.currentItem === item, item.status == .readyToPlay,
              let target = seconds(text, duration: item.duration.seconds) else { return false }
        player.jumpToTime(target, source: .timeEntry(origin: origin))
        return true
    }
}

#endif

#if os(macOS)
struct MacEpisodeRewind {
    let work: Work
    let key: String

    func target(at seconds: Double, duration: Double) -> Double {
        work.rewindTarget(in: key, at: seconds, duration: duration)
    }
}

struct CinemaVideo: NSViewRepresentable {
    var rewind: MacEpisodeRewind? = nil
    let player: AVPlayer

    var queue: MacQueue? = nil
    @EnvironmentObject private var captions: MacSubtitles
    @Environment(\.subtitleChoiceHandler) private var saveChoice
    func makeCoordinator() -> PlaybackKeys {
        let keys = PlaybackKeys()
        keys.saveChoice = saveChoice
        keys.captions = captions
        keys.queue = queue
        keys.rewind = rewind
        return keys
    }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.showsFullScreenToggleButton = true
        attachPlayer(to: view)
        context.coordinator.attach(view)
        return view
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: PlaybackKeys) {
        view.delegate = nil
        coordinator.detach()
        view.player = nil
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        context.coordinator.saveChoice = saveChoice
        context.coordinator.rewind = rewind
        if view.player !== player { attachPlayer(to: view) }
    }

    private func attachPlayer(to view: AVPlayerView) {
        // AVPlayer owns the sleep assertion for the duration of active playback.
        player.preventsDisplaySleepDuringVideoPlayback = true
        view.player = player
        if let overlay = view.contentOverlayView { captions.attach(to: overlay, player: player) }
    }
}
private struct MacPlaybackSize: ViewModifier {
    @StateObject private var captions = MacSubtitles()
    @State private var large = false
    func body(content: Content) -> some View {
        let screen = NSApp.keyWindow?.screen ?? NSScreen.main
        let bounds = screen?.visibleFrame.size ?? CGSize(width: 1280, height: 720)
        let limit = min(bounds.width - 40, max(315, bounds.height - 110) * 16 / 9)
        let width = min(large ? 1280 : 832, limit)
        content.frame(width: width, height: width * 9 / 16)
            .environment(\.cinemaLarge, $large)
            .environmentObject(captions)
            .onDisappear { captions.stop() }
            .preferredColorScheme(.dark)
    }
}

private enum CinemaLargeKey: EnvironmentKey {
    static let defaultValue: Binding<Bool> = .constant(false)
}

private extension EnvironmentValues {
    var cinemaLarge: Binding<Bool> {
        get { self[CinemaLargeKey.self] }
        set { self[CinemaLargeKey.self] = newValue }
    }
}

extension View {
    func macPlaybackSize() -> some View { modifier(MacPlaybackSize()) }
}

private struct TimeJumpPanel: View {
    let player: AVPlayer
    let item: AVPlayerItem
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @State private var input = ""
    @State private var duration = 0.0
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("跳到指定时间").font(.headline)
            Text(duration > 0 ? "影片时长  " + History.clock(duration) : "正在读取影片时长…").monospacedDigit()
            TextField("秒数、分:秒或时:分:秒", text: $input)
                .textFieldStyle(.roundedBorder).focused($focused)
                .accessibilityLabel("目标时间").onSubmit(submit)
                .onChange(of: input) { failed = false }
            if failed {
                Text("影片已切换或暂时无法跳转。").foregroundStyle(.red)
            } else if duration > 0 && !input.isEmpty && PlaybackTime.seconds(input, duration: duration) == nil {
                Text("请检查格式，时间须早于片尾。").foregroundStyle(.orange)
            } else {
                Text("例如 90、1:30 或 1:02:30").foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("跳转", action: submit).buttonStyle(.borderedProminent)
                    .disabled(PlaybackTime.seconds(input, duration: duration) == nil)
            }
        }
        .buttonStyle(.bordered).foregroundStyle(.primary).padding(18).frame(width: 280)
        .onAppear { focused = true }
        .task(id: ObjectIdentifier(item)) {
            while !Task.isCancelled && player.currentItem === item && item.status != .failed {
                let seconds = item.duration.seconds
                if item.status == .readyToPlay && seconds.isFinite && seconds > 0 {
                    duration = seconds
                    return
                }
                do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            }
            if !Task.isCancelled { dismiss() }
        }
    }

    private func submit() {
        guard PlaybackTime.seconds(input, duration: duration) != nil else { return }
        if PlaybackTime.jump(input, player: player, item: item) { dismiss() }
        else { failed = true }
    }
}

struct MacPlaybackBar: View {
    var rewind: MacEpisodeRewind? = nil
    let title: String
    let player: AVPlayer?
    var queue: MacQueue? = nil
    var chapters: [Work.Variant.Chapter] = []
    var elapsed = 0.0
    var automaticNext: Binding<Bool>? = nil
    var exitPrivateArea: (() -> Void)? = nil
    var repeatCurrent: Binding<Bool>? = nil
    var nextEpisode: (() -> Void)? = nil
    var pickEpisode: (() -> Void)? = nil
    var pickerTitle = "选集"
    let close: () -> Void
    @Environment(\.cinemaLarge) private var large
    @State private var visible = true
    @State private var showingQueue = false
    @State private var showingBookmarks = false
    @State private var showingKeys = false
    @State private var jumpItem: AVPlayerItem?
    @State private var hide: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            HStack(spacing: 12) {
                Button(action: close) {
                    Image(systemName: "chevron.down").frame(width: 36, height: 36)
                }.accessibilityLabel("返回片库").accessibilityIdentifier("close")
                if let exitPrivateArea {
                    Button(action: exitPrivateArea) {
                        Image(systemName: "lock.fill").frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .help("退出专区并上锁").accessibilityLabel("退出专区并上锁")
                    .accessibilityIdentifier("exitPrivatePlayback")
                    #if WWP_LOCAL_TESTS
                    .reportPlaybackFrame("exitPrivatePlayback")
                    #endif
                }
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                if let pickEpisode {
                    Button(action: pickEpisode) {
                        Image(systemName: "rectangle.stack").frame(width: 36, height: 36)
                    }.accessibilityLabel(pickerTitle).accessibilityIdentifier("streamEpisodes").help(pickerTitle)
                    #if WWP_LOCAL_TESTS
                    .reportPlaybackFrame("streamEpisodes")
                    #endif
                }
                if let nextEpisode { StreamNextButton(action: nextEpisode) }
                if let automaticNext { StreamAutoplayButton(enabled: automaticNext) }
                if let queue, queue.films.count > 1 { QueueControls(queue: queue, showing: $showingQueue) }
                if let repeatCurrent {
                    let active = repeatCurrent.wrappedValue
                    Button { repeatCurrent.wrappedValue.toggle() } label: {
                        Image(systemName: active ? "repeat.1" : "repeat")
                            .foregroundStyle(active ? Color.mint : .white)
                            .frame(width: 36, height: 36).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("repeatCurrentFile")
                    .accessibilityLabel("循环播放当前视频")
                    .accessibilityValue(active ? "已开启" : "已关闭")
                    .help(active ? "关闭单片循环" : "循环播放当前视频")
                    #if WWP_LOCAL_TESTS
                    .reportPlaybackFrame(active ? "repeatOn" : "repeatOff")
                    #endif
                }
                if let queue {
                    BookmarkControls(queue: queue, history: queue.history, showing: $showingBookmarks)
                }
                if let player {
                    Button { PlaybackKeys.jump(player, by: -10, rewind: rewind) } label: {
                        Image(systemName: "gobackward.10").frame(width: 36, height: 36)
                    }.accessibilityLabel("后退十秒")
                    Button { PlaybackKeys.jump(player, by: 10) } label: {
                        Image(systemName: "goforward.10").frame(width: 36, height: 36)
                    }.accessibilityLabel("快进十秒")
                    Button {
                        guard let item = player.currentItem else { return }
                        jumpItem = item
                    } label: {
                        Image(systemName: "clock.arrow.circlepath").frame(width: 32, height: 36)
                    }
                    .accessibilityLabel("跳到指定时间").help("跳到指定时间（⌘J）")
                    .keyboardShortcut("j", modifiers: .command)
                    .popover(isPresented: Binding(get: { jumpItem != nil }, set: { if !$0 { jumpItem = nil } })) {
                        if let jumpItem { TimeJumpPanel(player: player, item: jumpItem) }
                    }
                    ChapterMenu(player: player, chapters: chapters, elapsed: elapsed)
                    SpeedMenu(player: player)
                    AudioTrackMenu(player: player)
                    SubtitleMenu(player: player, sampleID: queue?.film.file == nil ? queue?.film.id : nil)
                    Button { large.wrappedValue.toggle(); reveal() } label: {
                        Image(systemName: large.wrappedValue ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                            .frame(width: 36, height: 36)
                    }.help(large.wrappedValue ? "恢复窗口大小" : "放大窗口")
                        .accessibilityLabel(large.wrappedValue ? "恢复窗口大小" : "放大窗口")
                        .keyboardShortcut("w", modifiers: [])
                    Button { showingKeys.toggle() } label: {
                        Image(systemName: "keyboard").frame(width: 32, height: 36)
                    }
                    .accessibilityLabel("播放快捷键").help("播放快捷键")
                    .popover(isPresented: $showingKeys) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("播放快捷键").font(.headline)
                            Grid(horizontalSpacing: 24, verticalSpacing: 10) {
                                keyRow("空格 / K", "播放或暂停")
                                keyRow("←  → / J  L", "后退或快进 10 秒")
                                keyRow("Shift + ←  →", "后退或快进 1 秒")
                                keyRow("1 – 9", "跳到全片的 10% – 90%")
                                keyRow(queue == nil ? ",  ." : "Shift + ,  .", "暂停时上一帧或下一帧")
                                keyRow("⌘J", "跳到指定时间")
                                keyRow("Home", "回到开头")
                                Divider()
                                keyRow("[  ]", "减速或加速")
                                keyRow("0", "恢复正常速度")
                                keyRow("↑  ↓", "调节播放器音量")
                                keyRow("M", "静音或恢复声音")
                                keyRow("A", "切换音轨")
                                keyRow("S", "切换字幕或关闭")
                                keyRow("Z  X", "外挂字幕提前或延后 0.5 秒")
                                keyRow("W", "放大或恢复窗口")
                                if queue != nil {
                                    keyRow("B", "添加时间书签")
                                    keyRow(",  .", "上一个或下一个书签")
                                }
                                if let queue, queue.films.count > 1 { keyRow("P  N", "上一部或下一部") }
                            }
                        }.foregroundStyle(.primary).padding(20)
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .buttonStyle(.plain).foregroundStyle(.white)
            .background(.black.opacity(0.65), in: Capsule()).padding(14)
            .padding(.leading, 40) // Leave room for AVKit’s full-screen control.
            .opacity(visible || showingQueue || showingBookmarks || showingKeys || jumpItem != nil || player == nil ? 1 : 0)
            .allowsHitTesting(visible || showingQueue || showingBookmarks || showingKeys || jumpItem != nil || player == nil)
        }
        #if WWP_LOCAL_TESTS
        .onChange(of: visible, initial: true) { PlaybackButtonFrames.barVisible = visible }
        .onReceive(NotificationCenter.default.publisher(for: PlaybackButtonFrames.hover)) { event in
            guard let source = event.object as? AVPlayer, source === player,
                  let point = event.userInfo?["point"] as? CGPoint else { return }
            hover(.active(point))
        }
        #endif
        .onContinuousHover(perform: hover)
        .onChange(of: showingKeys) { reveal() }
        .onChange(of: showingBookmarks) { reveal() }
        .onChange(of: showingQueue) { reveal() }
        .onChange(of: jumpItem) { reveal() }
        .onChange(of: title) { jumpItem = nil; reveal() }
        .onChange(of: player, initial: true) { jumpItem = nil; reveal() }
        .onDisappear { hide?.cancel() }
    }

    private func keyRow(_ keys: String, _ action: String) -> some View {
        GridRow {
            Text(keys).font(.system(.body, design: .monospaced).weight(.semibold))
                .gridCellAnchor(.trailing)
            Text(action).gridCellAnchor(.leading)
        }
    }

    private func hover(_ phase: HoverPhase) {
        reveal()
        if case .active(let point) = phase, point.y < 64 { hide?.cancel() }
    }

    private func reveal() {
        visible = true
        hide?.cancel()
        hide = Task {
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            withAnimation(.easeOut(duration: 0.18)) { visible = false }
        }
    }
}

@MainActor
final class PlaybackKeys: NSObject, @preconcurrency AVPlayerViewDelegate {
    weak var captions: MacSubtitles?
    var rewind: MacEpisodeRewind?
    weak var queue: MacQueue?
    private weak var cinemaWindow: NSWindow?

    func playerViewDidEnterFullScreen(_ playerView: AVPlayerView) {
        cinemaWindow = NSApp.keyWindow
    }

    func playerViewWillExitFullScreen(_ playerView: AVPlayerView) {
        cinemaWindow = nil
    }

    var saveChoice: @MainActor (EmbeddedSubtitles, Int?) -> Void = { _, _ in }
    private var audioTask: Task<Void, Never>?
    private var subtitleTask: Task<Void, Never>?
    private var monitor: Any?
    private var fade: Task<Void, Never>?
    private let notice = NSTextField(labelWithString: "")

    func attach(_ view: AVPlayerView) {
        view.delegate = self
        if let overlay = view.contentOverlayView {
            notice.translatesAutoresizingMaskIntoConstraints = false
            notice.isHidden = true
            notice.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
            notice.textColor = .white
            notice.drawsBackground = true
            notice.backgroundColor = NSColor.black.withAlphaComponent(0.7)
            overlay.addSubview(notice)
            NSLayoutConstraint.activate([
                notice.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
                notice.centerYAnchor.constraint(equalTo: overlay.centerYAnchor)
            ])
        }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak view] event in
            guard let self, let window = event.window, window.isKeyWindow,
                  window === view?.window || window === self.cinemaWindow,
                  !(window.firstResponder is NSTextView), let player = view?.player else { return event }
            if self.trackShortcut(event, player: player) { return nil }
            guard let label = Self.handle(event, player: player, queue: self.queue, rewind: self.rewind) else { return event }
            self.show(label)
            return nil
        }
    }

    @discardableResult
    func trackShortcut(_ event: NSEvent, player: AVPlayer) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let item = player.currentItem, item.status == .readyToPlay,
              let key = event.charactersIgnoringModifiers?.lowercased(),
              ["a", "s", "z", "x"].contains(key) else { return false }
        if event.isARepeat { return true }
        switch key {
        case "a":
            audioTask?.cancel()
            audioTask = Task { [weak self] in
                let tracks = await AudioTracks.load(item)
                guard !Task.isCancelled, player.currentItem === item, let self else { return }
                guard let tracks else { show("没有其他音轨"); return }
                let next = ((tracks.current ?? -1) + 1) % tracks.options.count
                tracks.select(next, on: player)
                show(tracks.name(next))
            }
        case "s":
            subtitleTask?.cancel()
            subtitleTask = Task { [weak self] in
                let tracks = await EmbeddedSubtitles.load(item)
                guard !Task.isCancelled, player.currentItem === item, let self, let captions else { return }
                let message = captions.cycle(tracks, on: player, saveChoice: saveChoice)
                show(message)
            }
        default:
            guard let captions, captions.enabled else { show("未启用外挂字幕"); return true }
            captions.shift(captions.delay + (key == "z" ? -5 : 5))
            show(String(format: "字幕偏移 %+.1f 秒", Double(captions.delay) / 10))
        }
        return true
    }

    func detach() {
        audioTask?.cancel()
        subtitleTask?.cancel()
        saveChoice = { _, _ in }
        captions?.detach()
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        fade?.cancel()
        notice.removeFromSuperview()
    }

    private func show(_ label: String) {
        notice.stringValue = "  " + label + "  "
        notice.isHidden = false
        fade?.cancel()
        fade = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
            self?.notice.isHidden = true
        }
    }

    @discardableResult
    static func jump(_ player: AVPlayer, by delta: Double, rewind: MacEpisodeRewind? = nil) -> Double? {
        let now = player.currentTime().seconds
        if delta == -10, let rewind, let duration = player.currentItem?.duration.seconds,
           now.isFinite, now >= 0, duration.isFinite, duration > 0 {
            return seek(player, to: rewind.target(at: now, duration: duration))
        }
        return seek(player, to: now + delta)
    }

    static func seek(_ player: AVPlayer, to seconds: Double) -> Double? {
        guard let duration = player.currentItem?.duration.seconds, duration.isFinite, duration > 0,
              seconds.isFinite else { return nil }
        let target = min(duration, max(0, seconds))
        player.jumpToTime(target)
        return target
    }

    private static func frameDirection(_ event: NSEvent) -> Bool? {
        switch event.charactersIgnoringModifiers {
        case ",", "，", "<": return false
        case ".", "。", ">": return true
        case "", nil: return event.keyCode == 47 ? true : event.keyCode == 43 ? false : nil
        default: return nil
        }
    }

    static func handle(_ event: NSEvent, player: AVPlayer, queue: MacQueue? = nil, rewind: MacEpisodeRewind? = nil) -> String? {
        if let label = queue?.shortcut(event) { return label }
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              let item = player.currentItem, item.status == .readyToPlay else { return nil }
        if event.keyCode == 123 || event.keyCode == 124 {
            let step = event.modifierFlags.contains(.shift) ? 1.0 : 10.0
            return jump(player, by: event.keyCode == 123 ? -step : step, rewind: rewind).map(History.clock)
        }
        // Local queues reserve plain punctuation for bookmarks, including key repeats.
        if let forward = frameDirection(event), event.modifierFlags.contains(.shift) == (queue != nil) {
            guard player.timeControlStatus == .paused else { return nil }
            guard forward ? item.canStepForward : item.canStepBackward else {
                return "当前视频不支持此方向逐帧播放"
            }
            item.step(byCount: forward ? 1 : -1)
            return forward ? "下一帧" : "上一帧"
        }
        guard !event.modifierFlags.contains(.shift) else { return nil }
        if event.keyCode == 115 { return seek(player, to: 0).map(History.clock) }
        if let text = event.charactersIgnoringModifiers, let digit = Int(text), (1...9).contains(digit) {
            return seek(player, to: item.duration.seconds * Double(digit) / 10)
                .map { "\(digit * 10)%  ·  " + History.clock($0) }
        }
        let letter = event.charactersIgnoringModifiers?.lowercased()
        if letter == "j" || letter == "l" {
            return jump(player, by: letter == "j" ? -10 : 10, rewind: rewind).map(History.clock)
        }
        if event.keyCode == 49 || letter == "k" {
            if !event.isARepeat {
                if player.timeControlStatus == .paused {
                    if let duration = player.currentItem?.duration.seconds,
                       player.currentTime().seconds >= duration { player.seek(to: .zero) }
                    player.play()
                } else { player.pause() }
            }
            return player.timeControlStatus == .paused ? "暂停" : "播放"
        }
        switch event.keyCode {
        case 125, 126:
            player.isMuted = false
            player.volume = min(1, max(0, player.volume + (event.keyCode == 125 ? -0.1 : 0.1)))
            return "音量 " + String(Int((player.volume * 100).rounded())) + "%"
        default:
            switch letter {
            case "m":
                if !event.isARepeat { player.isMuted.toggle() }
                return player.isMuted ? "静音" : "已恢复声音"
            case "[", "]", "0":
                let rate: Float
                switch event.charactersIgnoringModifiers {
                case "[": rate = PlaybackSpeed.rates.last { $0 < player.defaultRate } ?? 0.5
                case "]": rate = PlaybackSpeed.rates.first { $0 > player.defaultRate } ?? 2
                default: rate = 1
                }
                PlaybackSpeed.apply(rate, to: player)
                return PlaybackSpeed.title(rate)
            default: return nil
            }
        }
    }
}
#elseif os(tvOS)
typealias CinemaVideo = TVPlayer
#endif
