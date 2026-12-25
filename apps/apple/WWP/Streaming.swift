import AVKit
#if os(iOS) || os(macOS)
import Darwin
#endif
import SwiftUI

#if os(macOS) && WWP_LOCAL_TESTS
struct PlaybackButtonFrames: PreferenceKey {
  static let defaultValue: [String: CGRect] = [:]
  static var retry: CGRect?
  static var cooling = false
  static var buffer: Int?
  static var transfer: String?
  static var picker: [String: CGRect] = [:]
  static let hover = Notification.Name("WWP.TestPlaybackHover")
  static var barVisible = false
  static var bar: [String: CGRect] = [:]
  static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
    value.merge(nextValue(), uniquingKeysWith: { _, latest in latest })
  }
}

extension View {
  func reportPlaybackFrame(_ id: String) -> some View {
    background(GeometryReader { proxy in
      Color.clear.preference(key: PlaybackButtonFrames.self, value: [id: proxy.frame(in: .named("playbackTest"))])
    }.allowsHitTesting(false))
  }
}
#endif

// The player can switch before the first resumable second, or after a rewind.
// Keep this return point in the current session only.
struct VersionReturnPoint: Equatable {
  let id: String
  let seconds: Double
  let checkpoint: OnlineResume?
}

private struct EpisodeStart {
  let key: String
  let seconds: Double
}

private struct ShortPlaybackTarget {
  let id: String
  let key: String
  let start: Double

  init(_ episode: Work.ShortEpisode, at position: Double? = nil) {
    id = episode.id
    key = episode.key
    start = position ?? episode.start
  }
}

#if !os(tvOS)
struct StreamNextButton: View {
  #if os(macOS) && WWP_LOCAL_TESTS
  static var testFrame: CGRect?
  #endif
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: "forward.end.fill").frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .accessibilityLabel("播放下一集").accessibilityIdentifier("streamNext")
    .help("播放下一集，保留本集进度")
    #if os(macOS) && WWP_LOCAL_TESTS
    .background(GeometryReader { proxy in
      Color.clear.onAppear { Self.testFrame = proxy.frame(in: .global) }
        .onChange(of: proxy.frame(in: .global)) { _, frame in Self.testFrame = frame }
        .onDisappear { Self.testFrame = nil }
    })
    #endif
  }
}

struct StreamAutoplayButton: View {
  #if os(macOS) && WWP_LOCAL_TESTS
  static var testFrame: CGRect?
  #endif
  @Binding var enabled: Bool

  var body: some View {
    Button { enabled.toggle() } label: {
      Image(systemName: enabled ? "play.rectangle.on.rectangle.fill" : "play.rectangle.on.rectangle")
        .foregroundStyle(enabled ? Color.mint : Color.white)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .accessibilityLabel("自动播放下一集")
    .accessibilityValue(enabled ? "已开启" : "已关闭")
    .accessibilityIdentifier("streamAutoplay")
    #if os(macOS) && WWP_LOCAL_TESTS
    .background(GeometryReader { proxy in
      Color.clear.onAppear { Self.testFrame = proxy.frame(in: .global) }
        .onChange(of: proxy.frame(in: .global)) { _, frame in Self.testFrame = frame }
        .onDisappear { Self.testFrame = nil }
    })
    #endif
    .help(enabled ? "本集结束后停止" : "自动播放下一集")
  }
}

struct ChapterMenu: View {
  let player: AVPlayer
  let chapters: [Work.Variant.Chapter]
  let elapsed: Double

  var body: some View {
    if !chapters.isEmpty {
      let current = chapters.last { $0.start <= elapsed + 0.35 }?.id
      Menu {
        ForEach(chapters) { chapter in
          Button {
            guard let item = player.currentItem, chapter.start < item.duration.seconds else { return }
            player.jumpToTime(chapter.start)
          } label: {
            Text("\(History.clock(chapter.start))   \(chapter.title)")
            if current == chapter.id { Image(systemName: "checkmark") }
          }
        }
      } label: {
        Image(systemName: "list.number").frame(width: 44, height: 44).contentShape(Rectangle())
      }.contentShape(.accessibility, Rectangle()).accessibilityLabel("章节").accessibilityIdentifier("chapters")
    }
  }
}

private struct ChapterPicker: View {
  let chapters: [Work.Variant.Chapter]
  @Binding var selection: Work.Variant.Chapter?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("从章节开始", systemImage: "list.number").font(.subheadline.bold())
        Spacer()
        if selection != nil {
          Button("取消选择") { selection = nil }
            .buttonStyle(.plain).foregroundStyle(.mint).accessibilityIdentifier("clearChapter")
        }
      }
      ScrollView(.horizontal, showsIndicators: false) {
        LazyHStack(spacing: 8) {
          ForEach(chapters) { chapter in
            let active = selection?.id == chapter.id
            Button { selection = active ? nil : chapter } label: {
              VStack(alignment: .leading, spacing: 4) {
                Text(chapter.title).font(.subheadline.bold()).lineLimit(1)
                Text(History.clock(chapter.start)).font(.caption.monospacedDigit())
                  .opacity(active ? 0.8 : 0.65)
              }.padding(.horizontal, 12).padding(.vertical, 9)
                .frame(minWidth: 98, maxWidth: 180, alignment: .leading)
                .foregroundStyle(active ? Color.black : Color.primary)
                .background(active ? Color.mint : Color.primary.opacity(0.08),
                  in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("startChapter-\(chapter.id)")
              .accessibilityAddTraits(active ? .isSelected : [])
              .help(chapter.title)
          }
        }
      }.fixedSize(horizontal: false, vertical: true)
    }
  }
}

#if os(iOS)
private struct EpisodeNumberRowKey: EnvironmentKey {
  static let defaultValue = false
}

private extension EnvironmentValues {
  var showsEpisodeNumbers: Bool {
    get { self[EpisodeNumberRowKey.self] }
    set { self[EpisodeNumberRowKey.self] = newValue }
  }
}

private struct EpisodeKeyboardDismiss: View {
  let focus: FocusState<Bool>.Binding

  var body: some View {
    if focus.wrappedValue {
      Button {
        focus.wrappedValue = false
      } label: {
        Image(systemName: "keyboard.chevron.compact.down").frame(width: 44, height: 44)
      }.buttonStyle(.plain).accessibilityLabel("收起键盘").accessibilityIdentifier("hideEpisodeKeyboard")
    }
  }
}

// Keep number entry aligned with the rotated player. The text field still
// accepts arbitrary titles and version metadata through the system keyboard.
private struct EpisodeNumberRow: View {
  @Binding var query: String
  let prefix: String
  let focus: FocusState<Bool>.Binding

  private var digits: String {
    guard query.hasPrefix(prefix) else { return "" }
    let suffix = query.dropFirst(prefix.count)
    return suffix.allSatisfy(\.isNumber) ? String(suffix) : ""
  }

  private var keys: some View {
    HStack(spacing: 4) {
      ForEach([1,2,3,4,5,6,7,8,9,0], id: \.self) { number in
        Button {
          focus.wrappedValue = false
          if digits.count < 8 { query = prefix + digits + String(number) }
        } label: {
          Text(String(number)).font(.headline.monospacedDigit())
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
            .background(.secondary.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
        }.accessibilityIdentifier("episodeDigit\(number)")
      }
      Button {
        focus.wrappedValue = false
        query = digits.count > 1 ? prefix + String(digits.dropLast()) : ""
      } label: {
        Image(systemName: "delete.left").frame(width: 44, height: 44)
      }
      .accessibilityLabel(digits.isEmpty ? "清空搜索" : "退格")
      .accessibilityIdentifier("episodeBackspace")
      .disabled(query.isEmpty)
    }.buttonStyle(.plain)
  }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      keys
      ScrollView(.horizontal) { keys }
    }.fixedSize(horizontal: false, vertical: true)
  }
}
#endif

private extension Work {
  var hasEpisodePicker: Bool {
    guard let variants else { return false }
    if variants.count > 1 { return true }
    #if os(iOS)
    return episodic && metadata?.catalogSection != "extras" && variants.first?.mergedEpisodes.isEmpty == false
    #else
    return false
    #endif
  }
}

private struct EpisodePicker: View {
  var movie = false
  var episodeTotal: Int? = nil
  let versions: [Work.Variant]
  var measured: [String: Double] = [:]
  var recovering = false
  let recent: [OnlineResume]
  @Binding var selection: String?
  @Binding var episodeStart: EpisodeStart?
  @State private var expanded: String?
  @Environment(\.dismiss) private var dismiss
  #if os(iOS)
  @Environment(\.showsEpisodeNumbers) private var numberRow
  #endif
  @State private var query = ""
  @State private var locate = 0
  @FocusState private var searching: Bool

  var body: some View {
    let current = versions.firstIndex { $0.id == selection } ?? versions.startIndex
    let shortened = !measured.isEmpty && versions.contains { file in
      guard let duration = measured[file.id] else { return false }
      return file.mergedEpisodes.contains { $0.start >= duration }
    }
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches = Work.Variant.matchingIndices(versions, query: term)
    let prompt = versions.contains { $0.seriesSeason != nil }
      ? "搜索季集、规格或序号（如 S2E3）" : "搜索版本、规格或序号（如 #2）"
    VStack(spacing: 12) {
      HStack {
        Text(movie ? "影片版本" : shortened ? "选集" : (episodeTotal.map { "已收录 \($0) 集" } ?? "版本与剧集")).font(.title2.bold())
        Spacer()
        Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      if shortened {
        Text("已隐藏超出实际片长的集数").font(.footnote).foregroundStyle(.secondary)
          .accessibilityIdentifier("shortenedEpisodeNotice")
      }
      #if os(iOS)
      HStack {
        TextField(prompt, text: $query).textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("episodeQuery").focused($searching)
          .submitLabel(.done).onSubmit { searching = false }
        EpisodeKeyboardDismiss(focus: $searching)
      }.frame(minHeight: 44)
      #else
      TextField(prompt, text: $query).textFieldStyle(.roundedBorder)
        .accessibilityIdentifier("episodeQuery").focused($searching)
      #endif
      #if os(iOS)
      if numberRow { EpisodeNumberRow(query: $query, prefix: "#", focus: $searching) }
      #endif
      HStack {
        Text("\(matches.count) / \(versions.count) 项").foregroundStyle(.secondary)
          .accessibilityIdentifier("episodeCount")
        Spacer()
        if versions.indices.contains(current) {
          Button {
            searching = false
            query = ""
            locate += 1
          } label: {
            Label("定位当前 #\(current + 1)", systemImage: "scope")
              .frame(minHeight: 36)
          }.accessibilityIdentifier("locateEpisode")
        }
      }.font(.subheadline)
      if matches.isEmpty {
        ContentUnavailableView.search(text: term)
      } else {
        ScrollViewReader { reader in
          List(matches, id: \.self) { index in
            let version = versions[index]
            let selected = version.id == (selection ?? versions.first?.id)
            Button {
              if recovering { episodeStart = EpisodeStart(key: version.id, seconds: 0) }
              else { selection = version.id }
              dismiss()
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 6) {
                  Text("#\(index + 1)  \(version.heading)").foregroundStyle(.primary)
                  if !version.summary.isEmpty {
                    Text(version.summary).font(.subheadline).foregroundStyle(.secondary)
                      .fixedSize(horizontal: false, vertical: true)
                  }
                  if version.heading != version.label {
                    Text(version.label).font(.caption).foregroundStyle(.secondary)
                  }
                  if let entry = recent.first(where: { $0.id == version.id }) {
                    Text("已看 " + History.clock(entry.seconds) + " / " + History.clock(entry.duration))
                      .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    ProgressView(value: entry.seconds / entry.duration).tint(.mint)
                      .accessibilityHidden(true)
                  }
                }
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint) }
              }.padding(.vertical, 8).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("episode-" + version.id)
              .accessibilityAddTraits(selected ? .isSelected : [])
              #if os(macOS) && WWP_LOCAL_TESTS
              .reportPlaybackFrame(version.id)
              #endif
            #if os(iOS)
            let chapters = version.mergedEpisodes.filter { $0.start < (measured[version.id] ?? .infinity) }
            if !chapters.isEmpty {
              Button {
                searching = false
                expanded = expanded == version.id ? nil : version.id
              } label: {
                Label("分集播放", systemImage: expanded == version.id ? "chevron.up" : "chevron.down")
                  .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
              }.buttonStyle(.plain).foregroundStyle(.mint)
                .accessibilityIdentifier("expandEpisodes-" + version.id)
              if expanded == version.id {
                ForEach(chapters) { chapter in
                  Button {
                    episodeStart = EpisodeStart(key: version.id, seconds: chapter.start)
                    dismiss()
                  } label: {
                    HStack {
                      Image(systemName: "play.fill")
                      Text("第 \(chapter.id) 集")
                      Spacer()
                      Text(History.clock(chapter.start)).monospacedDigit()
                    }.frame(minHeight: 44).contentShape(Rectangle())
                  }.buttonStyle(.plain)
                    .accessibilityIdentifier("startEpisode-\(version.id)-\(chapter.id)")
                }
              }
            }
            #endif
          }.listStyle(.plain)
            .onAppear {
              if matches.contains(current) { reader.scrollTo(current, anchor: .center) }
            }
            .onChange(of: term) { _, term in
              if term.isEmpty { reader.scrollTo(current, anchor: .center) }
              else if let first = matches.first { reader.scrollTo(first, anchor: .top) }
            }
        }.id(locate)
      }
    }.padding()
    #if os(macOS)
      .frame(width: 460, height: 480)
    #endif
  }
}

private struct ShortEpisodePicker: View {
  let episodes: [Work.ShortEpisode]
  @Binding var selected: ShortPlaybackTarget?
  var current: Work.ShortEpisode? = nil
  var inPlayer = false
  var paused = false
  var resumePosition: Double? = nil
  var episodeDuration: Double? = nil
  var anchorID: String? = nil
  var resume: (Work.ShortEpisode) -> Double = { $0.start }
  @Environment(\.dismiss) private var dismiss
  #if os(iOS)
  @Environment(\.showsEpisodeNumbers) private var numberRow
  @FocusState private var searching: Bool
  #endif
  @State private var query = ""

  var body: some View {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let matches = Work.ShortEpisode.matching(term, in: episodes)
    VStack(spacing: 14) {
      HStack {
        Text("全部剧集").font(.title2.bold())
        Text("\(matches.count) / \(episodes.count)").font(.caption.monospacedDigit())
          .foregroundStyle(.secondary).accessibilityIdentifier("shortEpisodeCount")
        Spacer()
        Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack {
        TextField("输入集号或标题", text: $query).textFieldStyle(.roundedBorder)
          .accessibilityIdentifier("shortEpisodeQuery")
          #if os(iOS)
          .focused($searching).submitLabel(.done).onSubmit { searching = false }
          #endif
        #if os(iOS)
        EpisodeKeyboardDismiss(focus: $searching)
        #endif
        if !query.isEmpty {
          Button {
            query = ""
            #if os(iOS)
            searching = false
            #endif
          } label: {
            Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
          }.buttonStyle(.plain).accessibilityLabel("清空搜索").accessibilityIdentifier("clearShortEpisodeQuery")
        }
      }.frame(minHeight: 44)
      #if os(iOS)
      if numberRow { EpisodeNumberRow(query: $query, prefix: "", focus: $searching) }
      #endif
      if matches.isEmpty {
        ContentUnavailableView("没有匹配的剧集", systemImage: "magnifyingglass")
      } else {
        ScrollViewReader { proxy in
          ScrollView {
            LazyVStack(spacing: 8) {
              ForEach(matches) { episode in
                let highlighted = current?.id == episode.id
                let saved = highlighted ? episode.start : resume(episode)
                HStack(spacing: 8) {
                  Button {
                    selected = highlighted && inPlayer ? nil : ShortPlaybackTarget(episode)
                    dismiss()
                  } label: {
                    HStack {
                      Image(systemName: highlighted ? "waveform" : "play.fill").foregroundStyle(.mint)
                        .accessibilityHidden(true)
                      Text(episode.label).font(.headline).lineLimit(2)
                      Spacer()
                      if highlighted {
                        VStack(alignment: .trailing, spacing: 2) {
                          Text(inPlayer ? (paused ? "已暂停" : "正在播放") : "上次看到").font(.caption.bold())
                          if let resumePosition {
                            Text(History.clock(resumePosition) + (episodeDuration.map { " / " + History.clock($0) } ?? ""))
                              .font(.caption.monospacedDigit())
                          }
                        }.foregroundStyle(.mint).fixedSize()
                      } else if saved == episode.start && episode.start > 0 {
                        Text(History.clock(episode.start)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                      }
                    }.padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
                      .overlay(RoundedRectangle(cornerRadius: 12).stroke(highlighted ? Color.mint : .clear))
                  }.buttonStyle(.plain).accessibilityIdentifier("shortEpisode-" + episode.id)
                    .accessibilityAddTraits(highlighted ? .isSelected : [])
                    .accessibilityHint(highlighted ? (inPlayer ? "返回播放器，保留当前位置" : "从上次观看位置继续") : "从本集开头播放")
                  if saved - episode.start >= 1 {
                    let elapsed = History.clock(saved - episode.start)
                    Button {
                      selected = ShortPlaybackTarget(episode, at: saved)
                      dismiss()
                    } label: {
                      VStack(spacing: 2) {
                        Text("继续").font(.caption.bold())
                        Text(elapsed).font(.caption.monospacedDigit())
                      }.frame(minWidth: 60, minHeight: 44).foregroundStyle(.mint)
                        .background(.mint.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
                    }.buttonStyle(.plain)
                      .accessibilityLabel("继续" + episode.label + " · " + elapsed)
                      .accessibilityIdentifier("continueShort-" + episode.id)
                  }
                }.id(episode.id)
              }
            }
          }.scrollDismissesKeyboard(.interactively)
            .onChange(of: term, initial: true) { _, query in
              if query.isEmpty, let id = current?.id ?? anchorID {
                proxy.scrollTo(id, anchor: .center)
              } else if let first = matches.first {
                proxy.scrollTo(first.id, anchor: .top)
              }
            }
        }
      }
      #if os(iOS)
      if inPlayer, let current, term.isEmpty {
        Button {
          selected = ShortPlaybackTarget(current)
          dismiss()
        } label: {
          Label("重播本集", systemImage: "arrow.counterclockwise")
            .frame(maxWidth: .infinity, minHeight: 44)
        }.buttonStyle(.bordered).tint(.mint).accessibilityIdentifier("restartCurrentShort")
      }
      #endif
    }.padding()
    #if os(macOS)
    .frame(width: 460, height: 480)
    #endif
  }
}
#endif

private extension Work.Variant {
  func mergedStart(in work: Work, history: [OnlineResume]) -> Double? {
    let saved = history.first { $0.id == id && $0.assetKey == work.assetKey }
    return mergedContinuation(seconds: saved?.seconds, duration: saved?.duration)
  }
}

private extension Work.ShortEpisode {
  func continuation(in work: Work, history: [OnlineResume]) -> Double {
    #if os(iOS)
    // A saved position is per file. Never skip the requested chapter to resume a later one.
    if let saved = history.first(where: { $0.id == key && $0.assetKey == work.assetKey }),
       saved.seconds > start, saved.seconds < saved.duration,
       let chapter = work.shortEpisode(at: saved.seconds, in: key),
       chapter.id == id, chapter.start == start {
      return saved.seconds
    }
    #endif
    return start
  }
}

#if os(iOS)
private struct DockSpeed: PreferenceKey {
  static var defaultValue: String? { nil }
  static func reduce(value: inout String?, nextValue: () -> String?) {
    value = nextValue() ?? value
  }
}

// The signed-in window owns the player. Detail pages can be popped while the
// same AVPlayer is running, without transferring a grant or reopening a file.
@MainActor final class PlaybackDock: ObservableObject {
  struct Request: Identifiable {
    let id = UUID()
    let work: Work
    let key: String
    let position: Double
    let initialDurations: [String: Double]
    let selection: (String) -> Void
    let completion: (String?) -> Void
    let reference: (UUID, Int, [String]) -> Void
  }

  struct StoppedSeries {
    let request: Request
    let key: String
    let reason: String
    let service: Service
  }

  @Published private(set) var stopped: StoppedSeries?
  @Published var choosingAfterStop = false
  @Published var request: Request?
  @Published var minimized = false
  @Published var transportReady = false {
    didSet {
      if transportReady {
        pendingAutoplay = nil
        if pausePending {
          displaySession?.pausedByViewer = true
          pausePending = false
        }
      }
    }
  }
  @Published private(set) var pausePending = false
  weak var displaySession: PlaybackDisplaySession?

  // Only a player that has finished seeking and passed the audio checks
  // can be resumed by undoing a loading pause.
  private weak var pendingAutoplay: AVPlayer?

  func startWhenPrepared(_ prepared: AVPlayer) {
    pendingAutoplay = transportReady ? nil : prepared
    if !pausePending { prepared.play() }
  }

  func setLoadingPause(_ paused: Bool, fromMini: Bool) {
    guard minimized == fromMini, paused != pausePending, !transportReady, !interrupted,
          let displaySession, displaySession.audioPause == nil else { return }
    pausePending = paused
    guard let player, pendingAutoplay === player else { return }
    if pausePending {
      player.pause()
    } else if displaySession.audioPause == nil && !displaySession.pausedByViewer {
      player.play()
    }
  }

  @Published var speed: String?
  @Published var canReconnect = false
  @Published var pendingGrant: Date?
  @Published var requestedSeconds: Double = 0
  static let reconnectNotification = Notification.Name("WWP.DockReconnect")

  func reconnect() {
    guard minimized, canReconnect, !interrupted, let player else { return }
    NotificationCenter.default.post(name: Self.reconnectNotification, object: player)
  }
  enum RecoveryAction: Equatable { case retry, previousVersion }
  enum Recovery: Equatable {
    case details, waiting(Int, position: String?), retry(String, previous: String?), requested(RecoveryAction)
  }

  var requestedAction: RecoveryAction? {
    if case let .requested(action) = recovery { return action }
    return nil
  }

  var previousVersionTitle: String? {
    if case let .retry(_, previous) = recovery { return previous }
    return nil
  }

  @Published var recovery: Recovery?
  var interrupted: Bool { recovery != nil }
  var retryDelay: Int? {
    if case let .waiting(seconds, _) = recovery { return seconds }
    return nil
  }

  var retryCountdown: String? {
    guard case let .waiting(seconds, position) = recovery else { return nil }
    let countdown = "\(seconds) 秒后可重试"
    return position.map { countdown + " · " + $0 } ?? countdown
  }

  var retryTitle: String? {
    switch recovery {
    case .retry(let title, _): return title
    case .requested(.retry): return "正在重试"
    case .requested(.previousVersion): return "正在返回原版本"
    default: return nil
    }
  }

  func requestRecovery(_ action: RecoveryAction) {
    guard minimized, case .retry = recovery else { return }
    guard action == .retry || previousVersionTitle != nil else { return }
    recovery = .requested(action)
  }
  @Published var pauseReason: PlaybackAudioPause?
  @Published var currentKey: String?
  weak var player: AVPlayer?

  func currentTime(for work: Work, key: String) -> (seconds: Double, duration: Double)? {
    guard minimized, transportReady, !interrupted, request?.work.id == work.id, currentKey == key,
          let item = player?.currentItem, item.status == .readyToPlay else { return nil }
    let seconds = item.currentTime().seconds
    let duration = item.duration.seconds
    guard seconds.isFinite, seconds >= 0, duration.isFinite, duration > 0 else { return nil }
    return (min(seconds, duration), duration)
  }

  func start(_ next: Request) {
    stopped = nil
    choosingAfterStop = false
    player?.pause()
    player = nil
    transportReady = false
    minimized = false
    speed = nil
    displaySession = nil
    pendingAutoplay = nil
    pausePending = false
    canReconnect = false
    pendingGrant = nil
    recovery = nil
    pauseReason = nil
    requestedSeconds = next.position
    currentKey = next.key
    request = next
  }

  func close(notice: StoppedSeries? = nil) {
    choosingAfterStop = false
    stopped = notice
    player?.pause()
    player = nil
    transportReady = false
    request = nil
    speed = nil
    displaySession = nil
    pendingAutoplay = nil
    pausePending = false
    canReconnect = false
    pendingGrant = nil
    recovery = nil
    pauseReason = nil
    requestedSeconds = 0
    currentKey = nil
    minimized = false
  }

  func toggle() {
    guard transportReady, !interrupted, let player, player.currentItem?.status == .readyToPlay else { return }
    if player.timeControlStatus == .paused { player.resumeFromControls() }
    else { player.pauseFromControls() }
  }
}

private struct PlaybackDockKey: EnvironmentKey {
  static let defaultValue: PlaybackDock? = nil
}

extension EnvironmentValues {
  @Entry var minimizedAsset: String? = nil
  var playbackDock: PlaybackDock? {
    get { self[PlaybackDockKey.self] }
    set { self[PlaybackDockKey.self] = newValue }
  }
}

struct StoppedSeriesBar: View {
  @ObservedObject var dock: PlaybackDock
  @ObservedObject var account: Account
  let notice: PlaybackDock.StoppedSeries
  @Environment(\.scenePhase) private var phase
  @State private var target: EpisodeStart?

  var body: some View {
    let request = notice.request
    let work = request.work
    HStack(spacing: 8) {
      Button {
        target = nil
        dock.choosingAfterStop = true
      } label: {
        HStack {
          VStack(alignment: .leading, spacing: 3) {
            Text(work.name).font(.subheadline.bold()).lineLimit(1)
            Text(notice.reason + "，播放已停止。").font(.caption).foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 0)
          Text("手动选集").font(.subheadline.bold()).foregroundStyle(.mint).fixedSize()
        }.frame(minHeight: 48).contentShape(Rectangle())
      }.accessibilityIdentifier("dockChooseAfterGap")
      Button { dock.close() } label: {
        Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
      }.accessibilityLabel("关闭停播提示").accessibilityIdentifier("dismissDockGap")
    }
    .buttonStyle(.plain).padding(.horizontal, 12).padding(.vertical, 5).background(.regularMaterial)
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .sheet(isPresented: $dock.choosingAfterStop, onDismiss: {
      defer { target = nil }
      guard let target, phase == .active, dock.request == nil,
            dock.stopped?.request.id == request.id, account.service === notice.service,
            !account.requiresParentPIN, account.permits(work), account.viewer?.canPlay(work) == true,
            work.variants?.contains(where: { $0.id == target.key && !$0.id.isEmpty }) == true else { return }
      request.selection(target.key)
      request.completion(nil)
      dock.start(.init(work: work, key: target.key, position: target.seconds,
        initialDurations: account.correctedDurations(for: work), selection: request.selection,
        completion: request.completion, reference: request.reference))
    }) {
      EpisodePicker(episodeTotal: work.catalogEpisodeCount, versions: work.variants ?? [],
        measured: account.correctedDurations(for: work), recovering: true, recent: account.recent,
        selection: .constant(notice.key), episodeStart: $target)
    }
  }
}

struct MobilePlayerStage: View {
  @ObservedObject var dock: PlaybackDock
  @ObservedObject var account: Account
  let viewer: Viewer
  let request: PlaybackDock.Request
  @State private var current: String?
  @State private var position: Double?
  @State private var completed: String?
  @State private var picked: (String, Double?, VersionReturnPoint?)?
  @State private var replacing: VersionReturnPoint?
  @State private var measured: [String: Double]
  @State private var brightness = PlaybackBrightness()
  @State private var language = PlaybackAudioLanguage()
  @StateObject private var display = PlaybackDisplaySession()
  @Environment(\.scenePhase) private var phase

  init(dock: PlaybackDock, account: Account, viewer: Viewer, request: PlaybackDock.Request) {
    self.dock = dock
    self.account = account
    self.viewer = viewer
    self.request = request
    // The stage owns all file measurements across episode changes within one request.
    _measured = State(initialValue: request.initialDurations)
  }

  var body: some View {
    let work = request.work
    let key = current ?? request.key
    let choice = Selection(key: key, history: account.recent, resume: nil)
    let service = account.service
    let episodes = work.availableShorts(measured)
    let nextPart = episodes.lastIndex(where: { $0.key == key }).flatMap { index in
      episodes.dropFirst(index + 1).first { episodes[index].number == nil || $0.number != episodes[index].number }
    }
    let short = work.metadata?.catalogSection == "extras"
    let next = short ? work.variants?.first { $0.id == nextPart?.key } : work.nextSeriesFile(after: key, measured: measured)
    let automatic = Binding(get: { account.autoplayWorks.contains(work.id) },
                            set: { account.setAutoplay($0, for: work.id, from: service) })
    StreamPlayer(work: work, service: service, viewer: viewer, choice: choice, account: account,
      startSeconds: position ?? request.position, completedKey: $completed,
      playbackSpeed: account.playbackRate(for: work.id, from: service),
      automaticNext: next == nil ? nil : automatic, measuredDurations: $measured,
      replacing: replacing, onEpisode: { picked = ($0, $1, $2) },
      onExpiry: { if account.service === service { account.expireSession() } },
      onReference: request.reference,
      dockRequestID: request.id, dockMinimized: dock.minimized, dockPausePending: dock.pausePending, dockAction: dock.requestedAction,
      onPlayerClose: {
        guard dock.request?.id == request.id else { return }
        request.completion(completed)
        let explicit = picked
        picked = nil
        let advance = automatic.wrappedValue && completed == key && !display.stopAfterFile
        if explicit == nil, advance, dock.minimized, account.service === service,
           !account.requiresParentPIN, account.permits(work), account.viewer?.canPlay(work) == true,
           let gap = work.episodeGap(after: key, measured: measured) {
          dock.close(notice: .init(request: request, key: key, reason: gap.reason, service: service))
          return
        }
        guard phase == .active, account.service === service, account.permits(work),
              let target = explicit?.0 ?? (advance ? next?.id : nil), target != key,
              work.variants?.contains(where: { $0.id == target }) == true else {
          dock.close()
          return
        }
        if display.stopAfterFile { display.setSleepTimer(seconds: nil) }
        let follow = short ? nextPart?.continuation(in: work, history: account.recent)
          : next?.mergedStart(in: work, history: account.recent)
        position = (explicit == nil ? follow : explicit?.1) ?? account.recent.first { $0.id == target }?.seconds ?? 0
        completed = nil
        replacing = explicit?.2
        current = target
        dock.player = nil
        dock.transportReady = false
        dock.speed = nil
        dock.canReconnect = false
        dock.pendingGrant = nil
        dock.requestedSeconds = position ?? 0
        dock.currentKey = target
        request.selection(target)
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-disconnectBetweenEpisodes") {
          NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        }
        #endif
      })
      .onPreferenceChange(DockSpeed.self) { speed in
        guard dock.request?.id == request.id, dock.currentKey == key else { return }
        dock.speed = speed
      }
      .id(key)
      .environment(\.playbackBrightness, brightness)
      .environmentObject(display)
      .environment(\.playbackAudioLanguage, language)
      .onAppear {
        dock.displaySession = display
        display.beginStreaming()
      }
      .onChange(of: phase, initial: true) { brightness.handle(dock.minimized ? .inactive : phase) }
      .onChange(of: display.audioPause, initial: true) {
        guard dock.request?.id == request.id else { return }
        dock.pauseReason = display.audioPause
      }
      #if DEBUG && targetEnvironment(simulator)
      .task(id: dock.minimized) {
        let args = ProcessInfo.processInfo.arguments
        guard dock.minimized, args.contains("-disconnectInDock") || args.contains("-interruptInDock") else { return }
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        guard dock.minimized, dock.request?.id == request.id else { return }
        if args.contains("-disconnectInDock") {
          simulateAudioDisconnect()
        } else {
          for type in [AVAudioSession.InterruptionType.began, .ended] {
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification,
              object: AVAudioSession.sharedInstance(), userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
          }
        }
      }
      #endif
      .onChange(of: dock.minimized) {
        guard dock.request?.id == request.id else { return }
        display.setMinimized(dock.minimized)
        brightness.handle(dock.minimized ? .inactive : phase)
      }
      .onDisappear { brightness.finish(); display.restore() }
  }
}
#endif

struct PlaybackOptions: View {
  let work: Work
  let service: Service
  let viewer: Viewer
  @ObservedObject var account: Account
  @State private var variant: String?
  private let initialResume: OnlineResume?
  @Binding private var startRequested: Bool
  @State private var measuredDurations: [String: Double] = [:]
  @State private var showingShorts = false
  @State private var pickedShort: ShortPlaybackTarget?
  @State private var episodeStart: EpisodeStart?
  @State private var picking = false
  @State private var completedKey: String?
  #if os(iOS)
  @Environment(\.playbackDock) private var dock
  @State private var confirmingCompletionReset = false
  private struct LastFailure {
    let key: String
    let session: UUID
    let attempt: Int
    let failures: [String]
    let deadline = ContinuousClock.now.advanced(by: .seconds(600))
  }
  @State private var lastFailure: LastFailure?
  private var automaticNext: Bool {
    get { account.autoplayWorks.contains(work.id) }
    nonmutating set { account.setAutoplay(newValue, for: work.id, from: service) }
  }
  private var autoplayBinding: Binding<Bool> {
    Binding(get: { automaticNext }, set: { automaticNext = $0 })
  }
  private var rateBinding: Binding<Float> { account.playbackRate(for: work.id, from: service) }
  #else
  @State private var automaticNext = false
  private var autoplayBinding: Binding<Bool> { $automaticNext }
  @State private var playbackSpeed: Float = 1
  private var rateBinding: Binding<Float> { $playbackSpeed }
  #endif
  @State private var requestedEpisode: (key: String, start: Double?, previous: VersionReturnPoint?)?
  @State private var replacing: VersionReturnPoint?
  #if os(iOS)
  @Environment(\.scenePhase) private var phase
  @State private var brightness = PlaybackBrightness()
  @StateObject private var playbackDisplay = PlaybackDisplaySession()
  @State private var audioLanguage = PlaybackAudioLanguage()
  #endif
  @State private var showing = false
  @State private var startSeconds = 0.0
  @State private var sessionExpired = false

  private func play(_ key: String, from position: Double, previous: VersionReturnPoint? = nil) {
    guard !showing, account.service === service, account.viewer != nil else { return }
    #if os(iOS)
    lastFailure = nil
    if let dock, !account.requiresParentPIN {
      guard account.permits(work), viewer.canPlay(work) else { return }
      variant = key
      completedKey = nil
      dock.start(.init(work: work, key: key, position: position,
        initialDurations: account.correctedDurations(for: work), selection: { variant = $0 },
        completion: { completedKey = $0 },
        reference: { session, attempt, failures in
          guard account.service === service, !account.requiresParentPIN, account.permits(work) else { return }
          lastFailure = LastFailure(key: variant ?? key, session: session, attempt: attempt, failures: failures)
        }))
      return
    }
    playbackDisplay.beginStreaming()
    #endif
    completedKey = nil
    variant = key
    replacing = previous
    startSeconds = position
    showing = true
  }

  private func playShort(_ target: Work.ShortEpisode?, forward: Bool) -> some View {
    Button {
      if let target {
        play(target.key, from: forward ? target.continuation(in: work, history: account.recent) : target.start)
      }
    } label: {
      Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
        .frame(width: 44, height: 48)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }.buttonStyle(.plain).disabled(target == nil)
      .accessibilityIdentifier(forward ? "nextShort" : "previousShort")
      .accessibilityLabel((forward ? "播放下一集" : "播放上一集") + (target.map { " · " + $0.label } ?? ""))
      .help(target.map { "播放 · " + $0.label } ?? (forward ? "已是末集" : "已是首集"))
  }

  private func step(from key: String, forward: Bool, measured: [String: Double]) -> some View {
    let adjacent = work.seriesNeighbor(of: key, forward: forward)
    let target = adjacent.flatMap { work.hasEpisodeGap(after: forward ? key : $0.id, measured: measured) ? nil : $0 }
    let title = forward ? (work.episodic ? "下一集" : "后一项") : (work.episodic ? "上一集" : "前一项")
    return Button {
      variant = target?.id
    } label: {
      Image(systemName: forward ? "chevron.right" : "chevron.left")
        .font(.headline).frame(width: 44, height: 48)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }.buttonStyle(.plain).disabled(target == nil)
      .opacity(target == nil ? 0.35 : 1)
      .accessibilityLabel(title).accessibilityIdentifier(forward ? "nextVersion" : "previousVersion")
      .help(title + (target.map { " · " + $0.label } ?? ""))
  }

  init(work: Work, service: Service, viewer: Viewer, account: Account, resume: OnlineResume?,
       startRequested: Binding<Bool> = .constant(false)) {
    _startRequested = startRequested
    self.work = work
    self.service = service
    self.viewer = viewer
    self.account = account
    #if !os(tvOS)
    let keys = Set(work.variants?.map(\.id) ?? [])
    let resume = resume ?? account.recent.first { keys.isEmpty ? $0.id == work.assetKey : keys.contains($0.id) }
    #endif
    let match = work.variants?.first { $0.id == resume?.id }
    var initialKey = match?.id ?? work.shortEpisodes.first?.key
    #if !os(tvOS)
    // Keep initialResume unchanged so quick resume cannot autoplay a replacement cut.
    if match == nil, work.isMovie, let resume, resume.assetKey == work.assetKey,
       let available = account.visibleRecent.first(where: {
         $0.assetKey == work.assetKey && keys.contains($0.id)
       }) {
      initialKey = available.id
    }
    #endif
    #if os(iOS)
    let measured = account.correctedDurations(for: work)
    _measuredDurations = State(initialValue: measured)
    if work.metadata?.catalogSection == "extras",
       let completed = account.completedShortKey(for: work, durations: measured), keys.contains(completed),
       let index = work.shortEpisodes.lastIndex(where: { $0.key == completed }) {
      if resume == nil {
        initialKey = completed
        _completedKey = State(initialValue: completed)
      } else if let match, let prior = work.shortEpisodes.lastIndex(where: { $0.key == match.id }),
                prior < index {
        // Keep the unfinished episode selected without losing the later completion.
        _completedKey = State(initialValue: completed)
      }
    }
    #endif
    _variant = State(initialValue: initialKey)
    initialResume = resume
  }

  #if os(iOS)
  @Environment(\.dynamicTypeSize) private var optionSize
  #endif

  var body: some View {
    let requestedStart = startSeconds
    let versions = work.variants ?? []
    let choice = Selection(key: variant ?? versions.first?.assetKey ?? work.assetKey,
                           history: account.recent, resume: initialResume)
    #if os(iOS)
    let measured = dock != nil && !account.requiresParentPIN ? account.correctedDurations(for: work) : measuredDurations
    #else
    let measured = measuredDurations
    #endif
    let episodes = work.availableShorts(measured)
    let isShort = work.metadata?.catalogSection == "extras"
    let following: (String) -> Work.ShortEpisode? = { key in
      guard let last = episodes.lastIndex(where: { $0.key == key }) else { return nil }
      return episodes.dropFirst(last + 1).first { episodes[last].number == nil || $0.number != episodes[last].number }
    }
    let nextPart = following(choice.key)
    let next = isShort ? versions.first { $0.id == nextPart?.key } : work.nextSeriesFile(after: choice.key, measured: measured)
    let mergedFirst = isShort ? nil : next?.mergedFirst
    let mergedStart = isShort ? nil : next?.mergedStart(in: work, history: account.recent)
    #if os(iOS)
    let playFirst = optionSize.isAccessibilitySize && work.hasEpisodePicker
    #else
    let playFirst = false
    #endif
    let controls = PlayControls(work: work, service: service, viewer: viewer, choice: choice, account: account,
        play: { play(choice.key, from: $0) })
        .id(choice)
        .onChange(of: choice.key) { _, _ in completedKey = nil }
    VStack(alignment: .leading, spacing: 14) {
      if let first = versions.first {
        #if !os(tvOS)
        if episodes.count > 1 {
          let saved = account.recent.first { $0.id == choice.key }
          #if os(iOS)
          let finished = completedKey == choice.key ? episodes.last { $0.key == choice.key } : nil
          let position = saved?.seconds ?? finished?.start ?? 0
          let last = saved != nil && position > 0 ? work.shortEpisode(at: position, in: choice.key) : nil
          #else
          let position = saved?.seconds ?? 0
          #endif
          HStack {
            playShort(Work.adjacentShort(in: episodes, key: choice.key, at: position, forward: false), forward: false)
            Spacer(minLength: 0)
            Button { showingShorts = true } label: {
              Label("全部剧集 · \(episodes.count) 集", systemImage: "list.number")
                .font(.headline).foregroundStyle(.mint).frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityIdentifier("allShortEpisodes")
              .sheet(isPresented: $showingShorts, onDismiss: {
                guard let target = pickedShort else { return }
                pickedShort = nil
                #if os(iOS)
                play(target.key, from: target.id == last?.id ? position : target.start)
                #else
                play(target.key, from: target.start)
                #endif
              }) {
                #if os(iOS)
                let part = work.shortProgress(in: choice.key, at: position, duration: saved?.duration ?? 0)
                ShortEpisodePicker(episodes: episodes, selected: $pickedShort, current: last,
                  resumePosition: part?.elapsed ?? position, anchorID: finished == nil ? nil : (nextPart ?? finished)?.id,
                  resume: { $0.continuation(in: work, history: account.recent) })
                #else
                ShortEpisodePicker(episodes: episodes, selected: $pickedShort)
                #endif
              }
            Spacer(minLength: 0)
            playShort(Work.adjacentShort(in: episodes, key: choice.key, at: position, forward: true), forward: true)
          }
        }
        let selected = versions.first { $0.id == choice.key } ?? first
        #if os(iOS)
        let moviePicker = work.isMovie && versions.count > 1 && episodes.count <= 1
        let resolution = selected.metadata?.resolution?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let showResolution = !resolution.isEmpty && !selected.heading.localizedCaseInsensitiveContains(resolution)
        let specs = selected.metadata?.summary(includingResolution: !moviePicker) ?? ""
        #else
        let specs = selected.summary
        #endif
        if work.hasEpisodePicker {
          if episodes.count <= 1 {
            HStack(spacing: 8) {
              step(from: choice.key, forward: false, measured: measured)
              Button { picking = true } label: {
                HStack(spacing: 10) {
                  #if os(iOS)
                  let phone = UIDevice.current.userInterfaceIdiom == .phone
                  if !playFirst && !phone { Image(systemName: "list.bullet") }
                  #else
                  Image(systemName: "list.bullet")
                  #endif
                  VStack(alignment: .leading, spacing: 2) {
                    Text(selected.heading)
                      .font(.headline).lineLimit(2)
                    let number = (versions.firstIndex { $0.id == choice.key } ?? 0) + 1
                    let subtitle = work.episodic ? work.seriesSummary(at: number - 1) : "版本 · \(number) / \(versions.count)"
                    #if os(iOS)
                    if moviePicker && showResolution {
                      (Text(resolution).bold().foregroundColor(.mint) + Text("  ·  " + subtitle).foregroundColor(.secondary))
                        .font(.caption.monospacedDigit()).fixedSize(horizontal: false, vertical: true)
                    } else {
                      Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    #else
                    Text(subtitle).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    #endif
                  }
                  Spacer(minLength: 0)
                  #if os(iOS)
                  if !moviePicker && showResolution {
                    ViewThatFits(in: .horizontal) {
                      Text(resolution)
                        .font(.caption.bold().monospacedDigit()).foregroundStyle(.mint)
                        .padding(.horizontal, phone ? 5 : 9).padding(.vertical, 3)
                        .background(.mint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                        .fixedSize()
                      Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                    }.layoutPriority(-1)
                  }
                  #endif
                  Image(systemName: "chevron.down").font(.caption).imageScale(.small)
                }.padding(.horizontal, 12).frame(minHeight: 48)
                  .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
              }.buttonStyle(.plain).accessibilityIdentifier("versions")
                .sheet(isPresented: $picking, onDismiss: {
                  guard let target = episodeStart else { return }
                  episodeStart = nil
                  #if os(iOS)
                  guard phase == .active else { return }
                  #endif
                  play(target.key, from: target.seconds)
                }) {
                  #if os(iOS)
                  let corrections = account.correctedDurations(for: work)
                  #else
                  let corrections = measuredDurations
                  #endif
                  EpisodePicker(movie: work.isMovie, episodeTotal: work.catalogEpisodeCount, versions: versions, measured: corrections, recent: account.recent, selection: $variant, episodeStart: $episodeStart)
                }
              step(from: choice.key, forward: true, measured: measured)
            }
          }
          if playFirst { controls }
          if work.episodic || isShort {
            Button { automaticNext.toggle() } label: {
              Label("自动播放下一集", systemImage: automaticNext ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(automaticNext ? Color.mint : Color.secondary)
                .frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityIdentifier("automaticNext")
              .accessibilityValue(automaticNext ? "已开启" : "已关闭")
              #if os(macOS) && WWP_LOCAL_TESTS
              .reportPlaybackFrame("automaticNext")
              #endif
          }
          if let gap = work.episodeGap(after: choice.key, measured: measured) {
            let stopped = completedKey == choice.key
            let note = stopped ? "，播放已停止。" : "，播完当前文件后将停止。"
            Label(gap.reason + note, systemImage: "info.circle")
              .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("seriesGap")
            #if os(iOS)
            if stopped && episodes.count <= 1 {
              Button { picking = true } label: {
                Label("手动选集", systemImage: "list.number")
                  .font(.headline).foregroundStyle(.mint).frame(minHeight: 44)
              }.buttonStyle(.plain).accessibilityIdentifier("chooseAfterGap")
            }
            #endif
          }
          #if os(iOS)
          if let completedKey, completedKey != choice.key,
             let finished = episodes.last(where: { $0.key == completedKey }),
             let following = following(completedKey), following.key != choice.key {
            let position = following.continuation(in: work, history: account.recent)
            let action = position > following.start ? "继续" : "播放"
            Button { play(following.key, from: position) } label: {
              Label("已看完" + finished.label + " · " + action + following.label,
                    systemImage: "forward.end.fill")
                .font(.headline).foregroundStyle(.mint).lineLimit(2).frame(minHeight: 44)
            }.buttonStyle(.plain).accessibilityIdentifier("reviewNext")
          }
          #endif
          if completedKey == choice.key, let next, !next.id.isEmpty, next.id != choice.key {
            let resume = mergedStart ?? nextPart?.continuation(in: work, history: account.recent)
              ?? account.recent.first { $0.id == next.id }?.seconds ?? 0
            let offset = resume - (mergedFirst?.start ?? nextPart?.start ?? 0)
            let title = mergedFirst.map { "第 " + String($0.id) + " 集" } ?? nextPart?.label ?? next.label
            Button { play(next.id, from: resume) } label: {
              Label("播放下一集 · " + title + (offset > 0 ? " · " + History.clock(offset) : ""), systemImage: "forward.end.fill")
                .font(.headline).foregroundStyle(.mint).lineLimit(2)
            }.buttonStyle(.plain).accessibilityIdentifier("reviewNext")
          #if os(macOS) && WWP_LOCAL_TESTS
          .reportPlaybackFrame("reviewNext")
          #endif
          }
        } else { Text(first.heading).font(.headline) }
        if !specs.isEmpty {
          Text(specs).font(.subheadline).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("selectedSpecs")
        }
        #else
        Picker("版本与剧集", selection: Binding(get: { variant ?? first.id }, set: { variant = $0 })) {
          ForEach(versions) { version in Text(version.label).tag(version.id) }
        }.pickerStyle(.menu).accessibilityIdentifier("versions")
        #endif
      }
      if !playFirst { controls }
      #if os(iOS)
      if let record = lastFailure, record.key == choice.key, !showing,
         !account.requiresParentPIN, phase == .active, ContinuousClock.now < record.deadline {
        StreamPlayer.PlaybackReference(session: record.session, attempt: record.attempt,
          failures: record.failures, previous: true)
          .id(record.session)
          .task {
            do { try await ContinuousClock().sleep(until: record.deadline) } catch { return }
            if lastFailure?.session == record.session { lastFailure = nil }
          }
      }
      if isShort, let key = completedKey, let finished = episodes.last(where: { $0.key == key }) {
        Button {
          confirmingCompletionReset = true
        } label: {
          Label("清除完播记录", systemImage: "arrow.counterclockwise")
            .font(.subheadline).frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary)
        .accessibilityIdentifier("clearShortCompletion")
        .alert("清除本机的完播记录？", isPresented: $confirmingCompletionReset) {
          Button("取消", role: .cancel) {}
          Button("清除", role: .destructive) {
            guard !showing, account.clearShortCompletion(work, key: key, from: service) else { return }
            completedKey = nil
            let keys = Set(episodes.map(\.key))
            let unfinished = account.recent.first { $0.assetKey == work.assetKey && keys.contains($0.id) }
            variant = unfinished?.id ?? episodes.first?.key
          }
        } message: {
          Text("将移除「" + finished.label + "」的完播标记。未看完的进度会保留，没有进度时回到首集。")
        }
      }
      #endif
    }
    #if os(iOS)
    .task {
      guard startRequested else { return }
      try? await Task.sleep(for: .milliseconds(400))
      guard !Task.isCancelled, startRequested else { return }
      startRequested = false
      guard phase == .active, let entry = initialResume, choice.key == entry.id,
            account.viewer?.canPlay(work) == true,
            account.recent.contains(where: {
              $0.assetKey == work.assetKey && $0.id == entry.id && $0.seconds == entry.seconds
            }) else { return }
      play(entry.id, from: entry.seconds)
    }
    .onChange(of: work.id) { audioLanguage = PlaybackAudioLanguage(); lastFailure = nil }
    .onChange(of: choice.key) { lastFailure = nil }
    .onChange(of: phase) { if phase == .background { lastFailure = nil } }
    #endif
    .playbackCover(isPresented: $showing, onDismiss: {
      #if os(iOS)
      // An episode transition replaces the cover but continues the same viewing session.
      defer {
        if !showing {
          brightness.finish()
          playbackDisplay.restore()
        }
      }
      #endif
      let requested = requestedEpisode
      requestedEpisode = nil
      // Keep the presenter alive until the player has finished dismissing.
      if sessionExpired {
        sessionExpired = false
        if account.service === service { account.expireSession() }
        return
      }
      #if !os(tvOS)
      #if os(iOS)
      guard phase == .active else { return }
      // Suppress only this automatic transition. Explicit episode selection still wins.
      if playbackDisplay.stopAfterFile {
        playbackDisplay.setSleepTimer(seconds: nil)
        if requested == nil { return }
      }
      #endif
      let target = requested?.key ?? (automaticNext && completedKey == choice.key
        ? next?.id : nil)
      guard let target, let next = work.variants?.first(where: { $0.id == target }),
        !next.id.isEmpty, next.id != choice.key else { return }
      let start = requested == nil ? (mergedStart ?? nextPart?.continuation(in: work, history: account.recent)) : requested?.start
      #if os(iOS) && DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-disconnectBetweenEpisodes") {
        NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification,
          object: AVAudioSession.sharedInstance(),
          userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
      }
      #endif
      play(next.id, from: start ?? account.recent.first { $0.id == next.id }?.seconds ?? 0, previous: requested?.previous)
      #endif
    }) {
      StreamPlayer(work: work, service: service, viewer: viewer, choice: choice,
        account: account, startSeconds: requestedStart, completedKey: $completedKey, playbackSpeed: rateBinding,
        automaticNext: next != nil
          ? autoplayBinding : nil,
        measuredDurations: $measuredDurations,
        replacing: replacing, onEpisode: { requestedEpisode = ($0, $1, $2) },
        onExpiry: { sessionExpired = true },
        onReference: { session, attempt, failures in
          #if os(iOS)
          guard phase == .active, account.service === service, !account.requiresParentPIN,
                account.permits(work) else { return }
          lastFailure = LastFailure(key: choice.key, session: session, attempt: attempt, failures: failures)
          #endif
        })
        #if os(iOS)
        .environment(\.playbackBrightness, brightness)
        .environmentObject(playbackDisplay)
        .environment(\.playbackAudioLanguage, audioLanguage)
        .onChange(of: phase, initial: true) { brightness.handle(phase) }
        #endif
    }
  }
}

private struct PlayControls: View {
  let work: Work
  let service: Service
  let viewer: Viewer
  let choice: Selection
  @ObservedObject var account: Account
  let play: (Double) -> Void
  #if os(iOS)
  @Environment(\.minimizedAsset) private var minimizedAsset
  @Environment(\.playbackDock) private var dock
  #endif
  @Environment(\.dynamicTypeSize) private var typeSize
  private var progressLayout: AnyLayout {
    typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout())
  }

  @State private var restart = false
  @State private var chapter: Work.Variant.Chapter?

  #if !os(tvOS)
  @ViewBuilder private func chapterOptions(duration: Double?) -> some View {
    if let version = work.variants?.first(where: { $0.id == choice.key }) {
      let chapters = version.chapters(duration: duration ?? version.metadata?.durationSeconds ?? 0)
      if !chapters.isEmpty {
        ChapterPicker(chapters: chapters, selection: $chapter)
          .onChange(of: chapter?.id) { _, id in if id != nil { restart = false } }
      }
    }
  }
  #endif

  var body: some View {
    let saved = account.recent.first { $0.id == choice.key }.map { (seconds: $0.seconds, duration: $0.duration) }
    #if os(iOS)
    if minimizedAsset == choice.key, let dock, dock.request?.work.id == work.id {
      TimelineView(.periodic(from: .now, by: 0.5)) { _ in
        let active = dock.currentTime(for: work, key: choice.key)
        let state = dock.player?.timeControlStatus == .paused ? "已暂停" : "正在播放"
        controls(entry: active ?? saved, episodeState: active == nil ? "上次看到" : state)
      }
    } else {
      controls(entry: saved)
    }
    #else
    controls(entry: saved)
    #endif
  }

  private func controls(entry: (seconds: Double, duration: Double)?, episodeState: String = "上次看到") -> some View {
    Group {
        let start = chapter?.start ?? (restart ? 0 : entry?.seconds ?? 0)
        #if os(iOS)
        let merged = entry.flatMap { work.displayChapters(in: choice.key, duration: $0.duration)?.progress(at: $0.seconds) }
        #elseif os(macOS)
        let merged: Work.MergedProgress? = nil
        #endif
        #if !os(tvOS)
        let part = merged?.time ?? entry.flatMap { work.shortProgress(in: choice.key, at: $0.seconds, duration: $0.duration) }
        #else
        let part: (elapsed: Double, duration: Double)? = nil
        #endif
        #if !os(tvOS)
        #if os(iOS)
        let chaptersBelow = typeSize.isAccessibilitySize
        #else
        let chaptersBelow = false
        #endif
        if !chaptersBelow { chapterOptions(duration: entry?.duration) }
        if let entry {
          let current = merged?.episode ?? work.shortEpisode(at: entry.seconds, in: choice.key)
          VStack(alignment: .leading, spacing: 6) {
            if let current {
              Text(episodeState + " · " + current.label).font(.subheadline.bold()).lineLimit(2)
                .accessibilityIdentifier("lastShortEpisode")
            }
            progressLayout {
              Text((part == nil ? "已看 " : "本集已看 ") + History.clock(part?.elapsed ?? entry.seconds) + " / " + History.clock(part?.duration ?? entry.duration))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .accessibilityIdentifier("savedPlaybackTime")
              if !typeSize.isAccessibilitySize { Spacer() }
              #if os(iOS)
              let replay = current.flatMap { $0.start < entry.duration ? $0 : nil }
              Button {
                chapter = nil
                play(replay?.start ?? 0)
              } label: {
                Label(replay == nil ? "从头播放" : "重播本集", systemImage: "arrow.counterclockwise")
                  .font(.subheadline.bold()).frame(minHeight: 44).contentShape(Rectangle())
              }.buttonStyle(.plain).foregroundStyle(.mint)
                .accessibilityIdentifier(replay == nil ? "restartStream" : "replayShort")
                .accessibilityHint(replay.map { "从头播放 · " + $0.label } ?? "从影片开头播放")
              #else
              if let current, current.start < entry.duration {
                Button("重播本集") {
                  chapter = nil
                  play(current.start)
                }.buttonStyle(.plain).foregroundStyle(.mint).frame(minHeight: 44)
                  .accessibilityIdentifier("replayShort")
                  .help("从头播放 · " + current.label)
              } else {
                Toggle("从头播放", isOn: $restart).toggleStyle(.switch).fixedSize()
                  .accessibilityIdentifier("restartStream")
                  .onChange(of: restart) { _, enabled in if enabled { chapter = nil } }
              }
              #endif
            }
            #if os(iOS)
            if merged != nil {
              progressLayout {
                Text("整段 " + History.clock(entry.seconds) + " / " + History.clock(entry.duration))
                  .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                  .accessibilityIdentifier("savedFileTime")
                if !typeSize.isAccessibilitySize { Spacer() }
                Button {
                  chapter = nil
                  play(0)
                } label: {
                  Label("从片头播放", systemImage: "backward.end").font(.subheadline.bold()).frame(minHeight: 44)
                }.buttonStyle(.plain).foregroundStyle(.mint).accessibilityIdentifier("restartStream")
              }
            }
            #endif
            ProgressView(value: (part?.elapsed ?? entry.seconds) / (part?.duration ?? entry.duration)).tint(.mint)
          }
        }
        #endif
        #if os(iOS)
        let returning = !restart && chapter == nil && minimizedAsset == choice.key && dock?.request?.work.id == work.id
        #else
        let returning = false
        #endif
        Button {
          #if os(iOS)
          if returning, let dock, dock.currentKey == choice.key, dock.minimized {
            dock.minimized = false
            return
          }
          #endif
          play(start)
          restart = false
          chapter = nil
        } label: {
          Label(returning ? "返回播放" : chapter.map { "播放 · " + $0.title } ?? (start > 0 ? "继续观看 · " + History.clock(part?.elapsed ?? start) : "立即播放"), systemImage: "play.fill")
          .lineLimit(2)
          .frame(maxWidth: .infinity)
          #if os(macOS)
          .font(.headline).foregroundStyle(.black)
          .padding(.vertical, 12).background(Color.mint, in: Capsule()).contentShape(Capsule())
          #endif
        }
          #if os(macOS)
          .buttonStyle(.plain)
          #else
          .buttonStyle(.borderedProminent).foregroundStyle(.black)
          #endif
          .accessibilityIdentifier("stream")
          #if os(macOS) && WWP_LOCAL_TESTS
          .reportPlaybackFrame("stream")
          #endif
        #if os(macOS)
        if viewer.member?.canPlay != false, account.permits(work) {
          MacDownloadControl(account:account,work:work,choice:choice,viewer:viewer,service:service)
        }
        #endif
        #if os(iOS)
        if chaptersBelow { chapterOptions(duration: entry?.duration) }
        #endif

    }
  }
}

extension Work {
  func availableShorts(_ durations: [String: Double]) -> [ShortEpisode] {
    shortEpisodes.filter { row in
      guard let duration = durations[row.key] else { return true }
      return row.start < duration
    }
  }
}

#if os(iOS) || os(macOS)
// Rotate the cut-outs under stationary reflections so the metal catches the light.
struct FilmReel: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.scenePhase) private var phase

  private struct Spool: Shape {
    let angle: Double

    func path(in rect: CGRect) -> Path {
      let radius = min(rect.width, rect.height) / 2
      var path = Path(ellipseIn: rect)
      for i in 0..<5 {
        let theta = angle + Double(i) * 2 * .pi / 5
        let x = rect.midX + cos(theta) * radius * 0.59
        let y = rect.midY + sin(theta) * radius * 0.59
        let hole = radius * 0.245
        path.addEllipse(in: CGRect(x: x - hole, y: y - hole, width: 2 * hole, height: 2 * hole))
      }
      return path
    }
  }

  private let steel = AngularGradient(colors: [
    Color(white: 0.52), .white, Color(white: 0.58), Color(white: 0.91),
    Color(white: 0.43), Color(white: 0.95), Color(white: 0.52)
  ], center: .center, angle: .degrees(-35))

  var body: some View {
    let still = reduceMotion || phase != .active
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { frame in
      let turn = still ? 0 : frame.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
      let disc = Spool(angle: turn * 2 * .pi)
      ZStack {
        Circle().fill(Color(white: 0.075))
        disc.fill(steel, style: FillStyle(eoFill: true))
        disc.stroke(LinearGradient(colors: [.white, .black.opacity(0.56), .white.opacity(0.9)],
          startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.85)
        Circle().stroke(Color.black.opacity(0.4), lineWidth: 1).padding(2.5)
        Circle().trim(from: 0.01, to: 0.19).stroke(.mint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
          .rotationEffect(.degrees(turn * 360)).padding(1)
        Circle().fill(Color(white: 0.13)).frame(width: 17, height: 17)
        Circle().stroke(steel, lineWidth: 1.5).frame(width: 13, height: 13)
        Circle().fill(.mint).frame(width: 5, height: 5)
      }
    }.frame(width: 60, height: 60).shadow(color: .black.opacity(0.5), radius: 4, y: 2)
      .accessibilityHidden(true)
  }
}

// Progressive MP4 access logs can be stale during a stall. Device counters are
// labelled separately and sampled only while the reel is visible.
struct TransferSample {
  static let lifetime = Duration.seconds(4)
  let time: ContinuousClock.Instant
  private var mediaTime: ContinuousClock.Instant
  let media: Int64?
  let received: [String: UInt32]

  init(time: ContinuousClock.Instant, media: Int64?, received: [String: UInt32]) {
    self.time = time
    self.mediaTime = time
    self.media = media
    self.received = received
  }

  init(_ item: AVPlayerItem?) async {
    let log: AVPlayerItemAccessLog?
    #if compiler(>=6.4)
    if #available(iOS 27, macOS 27, *) {
      log = await item?.accessLog
    } else {
      log = item?.accessLog()
    }
    #else
    log = item?.accessLog()
    #endif
    let media: Int64?
    if let events = log?.events, !events.isEmpty,
       events.allSatisfy({ $0.numberOfBytesTransferred >= 0 }) {
      media = events.reduce(0) { $0 + $1.numberOfBytesTransferred }
    } else { media = nil }
    self.init(time: .now, media: media, received: Self.interfaceBytes())
  }

  private static func interfaceBytes() -> [String: UInt32] {
    var head: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&head) == 0, let head else { return [:] }
    defer { freeifaddrs(head) }
    var result = [String: UInt32]()
    for pointer in sequence(first: head, next: { $0.pointee.ifa_next }) {
      let interface = pointer.pointee
      guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
            let data = interface.ifa_data, let name = interface.ifa_name else { continue }
      let key = String(cString: name)
      // Exclude tunnels so VPN traffic is counted only once.
      let physical = key.hasPrefix("en") || key.hasPrefix("pdp_ip")
      #if (DEBUG && targetEnvironment(simulator)) || (os(macOS) && WWP_LOCAL_TESTS)
      let local = ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"] != nil
      guard local ? key == "lo0" : physical else { continue }
      #else
      guard physical else { continue }
      #endif
      result[key] = data.assumingMemoryBound(to: if_data.self).pointee.ifi_ibytes
    }
    return result
  }

  mutating func rate(since previous: Self) -> String? {
    func interval(from start: ContinuousClock.Instant) -> Double {
      let delta = start.duration(to: time).components
      return Double(delta.seconds) + Double(delta.attoseconds) / 1e18
    }
    var seconds = interval(from: previous.time)
    guard seconds > 0 && previous.time.duration(to: time) < Self.lifetime else { return nil }
    let mediaInterval = interval(from: previous.mediaTime)
    let prefix: String
    let bytes: Double
    if let media, let old = previous.media, media > old, previous.mediaTime.duration(to: time) < Self.lifetime {
      // Access logs may deliver several seconds of bytes in one update.
      // Device counters still use only the immediately preceding interval.
      seconds = mediaInterval
      prefix = "影片 ↓ "
      bytes = Double(media - old)
    } else {
      // A late batch after a long stall is historical. Keep the device rate
      // for this tick and use the new media count as the next baseline.
      if media != nil && media == previous.media { mediaTime = previous.mediaTime }
      guard !received.isEmpty, received.keys == previous.received.keys else { return nil }
      var total = 0.0
      for (key, value) in received {
        guard let old = previous.received[key], value >= old else { return nil }
        total += Double(value - old)
      }
      prefix = "设备 ↓ "
      bytes = total
    }
    let speed = bytes / seconds
    return prefix + (speed >= 1_000_000 ? String(format: "%.1f MB/s", speed / 1_000_000)
      : String(format: "%.1f KB/s", speed / 1_000))
  }
}

// Retry once on loss of an established rate, including a radio handoff.
// Unavailable counters must not keep the player polling four times a second.
struct TransferCadence {
  private(set) var interval = Duration.milliseconds(250)
  private var hadRate = false

  mutating func record(_ rate: String?) {
    interval = hadRate && rate == nil ? .milliseconds(250) : .seconds(1)
    hadRate = rate != nil
  }
}

private struct TransferSpeed: View {
  let player: AVPlayer?
  @State private var reading: (key: SamplingKey, value: String, expires: ContinuousClock.Instant)?
  @Environment(\.scenePhase) private var phase

  private struct SamplingKey: Equatable {
    let item: AVPlayerItem?
    let active: Bool
  }

  private var sampling: SamplingKey {
    #if os(iOS)
    SamplingKey(item: player?.currentItem, active: phase == .active)
    #else
    SamplingKey(item: player?.currentItem, active: true)
    #endif
  }

  var body: some View {
    let key = sampling
    let speed = key.active && reading?.key == key ? reading?.value : nil
    VStack(spacing: 12) {
      FilmReel()
      // Reserve a stable width in the actual font, constrained by the player.
      Text("设备 ↓ 0000.0 MB/s").hidden()
        .overlay { Text(speed ?? "— KB/s").foregroundStyle(.white) }
        .contentShape(.accessibility, Rectangle())
        .font(.subheadline.monospacedDigit().weight(.medium))
        .lineLimit(1).minimumScaleFactor(0.45)
        #if os(iOS)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        #endif
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(speed ?? "— KB/s")
        .accessibilityAddTraits(.isStaticText)
        #if os(iOS)
        .preference(key: DockSpeed.self, value: speed ?? "— KB/s")
        #endif
        .accessibilityIdentifier(player == nil ? "streamStatus" : "streamWaiting")
        #if os(macOS) && WWP_LOCAL_TESTS
        .onChange(of: speed, initial: true) { _, value in PlaybackButtonFrames.transfer = value }
        .onDisappear { PlaybackButtonFrames.transfer = nil }
        #endif
    }
    // A slow access-log read must not keep a stale number on screen.
    .task(id: reading?.expires) {
      guard let deadline = reading?.expires else { return }
      do { try await ContinuousClock().sleep(until: deadline) } catch { return }
      if reading?.expires == deadline { reading = nil }
    }
    .task(id: key) {
      // A suspended interval includes unrelated traffic. Always sample afresh on return.
      reading = nil
      guard key.active else { return }
      let item = key.item
      var previous = await TransferSample(item)
      guard !Task.isCancelled, player?.currentItem === item else { return }
      // Give short stalls a real first reading, then settle to a one-second cadence.
      var cadence = TransferCadence()
      #if DEBUG && targetEnvironment(simulator)
      var delaySample = item != nil && ProcessInfo.processInfo.arguments.contains("-delayTransferSample")
      #endif
      while !Task.isCancelled {
        do { try await Task.sleep(for: cadence.interval) } catch { return }
        guard !Task.isCancelled, player?.currentItem === item else { return }
        var sample = await TransferSample(item)
        // The player may have advanced to another episode during the fetch.
        guard !Task.isCancelled, player?.currentItem === item else { return }
        let rate = sample.rate(since: previous)
        cadence.record(rate)
        reading = rate.map { (key, $0, sample.time.advanced(by: TransferSample.lifetime)) }
        previous = sample
        #if DEBUG && targetEnvironment(simulator)
        if delaySample && rate != nil {
          delaySample = false
          do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
        #endif
      }
    }
  }
}
#endif

struct StreamPlayer: View {
  private var showConnectionText: Bool {
    #if os(iOS) || os(macOS)
    false
    #else
    true
    #endif
  }
  #if os(iOS)
  @StateObject private var subtitles = MobileSubtitleOutput()
  // StreamPlayer survives URL replacement but is discarded on episode selection.
  @State private var pendingChapterStop: Range<Double>?
  @EnvironmentObject private var display: PlaybackDisplaySession
  @State private var controlsHidden = false
  @State private var controlsLocked = false
  @State private var toolbarHeight: CGFloat = 0
  @Environment(\.playbackAudioLanguage) private var audioLanguage
  @State private var backgrounded = false
  #endif
  let work: Work
  let service: Service
  let viewer: Viewer
  let choice: Selection
  @ObservedObject var account: Account
  let startSeconds: Double
  @Binding var completedKey: String?
  var playbackSpeed: Binding<Float> = .constant(1)
  #if DEBUG && os(iOS) && targetEnvironment(simulator)
  @MainActor private static var limitFirstRestore = ProcessInfo.processInfo.arguments.contains("-limitFirstRateRestore")
  #endif
  var automaticNext: Binding<Bool>? = nil
  @Binding var measuredDurations: [String: Double]
  var replacing: VersionReturnPoint? = nil
  @State private var loadedVersion = false
  var onEpisode: ((String, Double?, VersionReturnPoint?) -> Void)? = nil
  @State private var shortSelection: ShortPlaybackTarget?
  @State private var shortRows: [Work.ShortEpisode] = []
  @State private var pickingEpisode = false
  @State private var episodeStart: EpisodeStart?
  @State private var pickedEpisode: String?
  @State private var previousRate: Float = 0
  var onExpiry: (() -> Void)? = nil
  var onFinished: (() -> Void)? = nil
  var onReference: ((UUID, Int, [String]) -> Void)? = nil
  @State private var expired = false
  #if os(iOS)
  @Environment(\.playbackDock) private var dock
  var dockRequestID: UUID? = nil
  // Replaying the same file creates a new request even when the asset key is unchanged.
  private var ownsDock: Bool {
    guard let dockRequestID, let dock else { return false }
    return dock.request?.id == dockRequestID && dock.currentKey == choice.key
  }

  var dockMinimized = false
  var dockPausePending = false
  var dockAction: PlaybackDock.RecoveryAction?
  var onPlayerClose: (() -> Void)? = nil

  private var canPauseLoading: Bool {
    engine == nil && !failed && !dockMinimized && !controlsLocked && phase == .active &&
      display.audioPause == nil && ownsDock &&
      (dockPausePending || (attemptKind != nil && !retryPaused && !display.pausedByViewer))
  }

  private func toggleLoadingPause() {
    guard canPauseLoading else { return }
    dock?.setLoadingPause(!dockPausePending, fromMini: false)
  }

  private var dockCanReconnect: Bool {
    dockMinimized && engine != nil && waiting != nil && bufferSeconds >= 8 &&
      !failed && !controlsLocked && phase == .active
  }

  private var dockRecovery: PlaybackDock.Recovery? {
    guard failed else { return nil }
    guard let retryPosition, !restartRequired else { return .details }
    if remainingDelay > 0 {
      return .waiting(remainingDelay, position: retryPosition > 0 ? playbackPosition(retryPosition) : nil)
    }
    return .retry(retryTitle(at: retryPosition), previous: previousVersion.map(returnTitle))
  }
  #endif
  @Environment(\.dismiss) private var dismissPresentation
  private func dismiss() {
    #if os(iOS)
    if let onPlayerClose { onPlayerClose(); return }
    #endif
    dismissPresentation()
  }
  @Environment(\.scenePhase) private var phase
  @State private var status = "正在获取影片地址"
  @State private var grantStarted: Date?
  @State private var failed = false
  @State private var retryPosition: Double?
  @State private var retryPaused = false
  #if !os(tvOS)
  @State private var remainingDelay = 0

  #endif
  #if os(iOS)
  // Keep only bounded, explicitly allowed fields. Never copy URLs, titles or system error text.
  @State private var recentFailures: [String] = []
  @State private var attemptKind: StreamDiagnostic.RetryKind?

  fileprivate struct PlaybackReference: View {
    let session: UUID
    let attempt: Int
    let failures: [String]
    var compact = false
    var previous = false
    @State private var copied = false

    var body: some View {
      let header = PlaybackBuild.label + " · " + session.uuidString.lowercased() + " · " + String(attempt)
      let code = ([header] + failures).joined(separator: "\n")
      Button {
        UIPasteboard.general.setItems([["public.utf8-plain-text": code]],
          options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        copied = true
      } label: {
        Label(copied ? "已复制排查码" : (previous ? "复制上次播放排查码" : "复制排查码"), systemImage: copied ? "checkmark" : "doc.on.doc")
          .font(.subheadline).frame(minWidth: compact ? 44 : nil, minHeight: 44).foregroundStyle(previous ? Color.primary : .white)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .contentShape(.accessibility, Rectangle())
      .accessibilityIdentifier(previous ? "copyPreviousReference" : "copyPlaybackReference")
      .accessibilityValue(copied ? code : "")
      .accessibilityHint(PlaybackBuild.referenceInfo)
      .task(id: copied) {
        guard copied else { return }
        do { try await Task.sleep(for: .seconds(4)) } catch { return }
        copied = false
      }
    }
  }
  #endif
  @State private var restartRequired = false
  @State private var missingMerged = false
  @State private var missingShort: Work.ShortEpisode?
  @State private var playbackTask: Task<Void, Never>?
  @State private var engine: AVPlayer?
  @State private var playbackSessionId = UUID()
  @State private var playbackAttempt = 0
  @State private var ready = false
  #if os(iOS)
  @State private var advancingPolls = 0
  #endif
  @State private var elapsed = 0.0
  #if os(iOS)
  private struct PausedCheckpoint {
    weak var item: AVPlayerItem?
    let seconds: Double
  }
  @State private var pausedCheckpoint: PausedCheckpoint?
  @State private var lastCheckpoint: ContinuousClock.Instant?
  @State private var jumpOrigin = 0.0
  @State private var jumpPaused = false
  @State private var fallbackOrigin: Double?
  @State private var jumpMethod = "other"
  #if DEBUG && targetEnvironment(simulator)
  @State private var ignoredEarlyEnd = false
  #endif
  #endif
  @State private var jumpTarget: Double?
  @State private var jumpStarted = ContinuousClock.now
  @State private var waiting: String?
  @State private var bufferSeconds = 0

  #if os(iOS) || os(macOS)
  @ViewBuilder private var failureActions: some View {
    Button {
      cancelPlayback()
      dismiss()
    } label: {
      Label("返回详情", systemImage: "chevron.backward")
        .font(.headline).padding(.horizontal, 18).frame(minHeight: 44)
        .foregroundStyle(.white).background(Color.white.opacity(0.16), in: Capsule())
    }.buttonStyle(.plain).accessibilityIdentifier("returnToDetail")
    #if os(iOS)
    if playbackAttempt > 0 {
      PlaybackReference(session: playbackSessionId, attempt: playbackAttempt, failures: recentFailures)
    }
    #endif
  }
  #endif

  private func retryPlayback(at position: Double) {
    guard failed, account.service === service, account.viewer != nil else { return }
    failed = false
    retryPosition = nil
    restartRequired = false
    status = "正在重新连接…"
    let keepPaused = retryPaused
    playbackTask = Task { await run(from: position, retryKind: .manual, keepPaused: keepPaused) }
  }

  private func retryTitle(at position: Double) -> String {
    if restartRequired { return "从头播放" }
    #if os(iOS)
    if retryPaused || dockPausePending {
      return position > 0 ? "重试并保持暂停 · " + playbackPosition(position) : "重试并保持暂停"
    }
    #endif
    return position > 0 ? "从 " + playbackPosition(position) + " 重试" : "重试播放"
  }

  #if os(iOS) || os(macOS)
  private var previousVersion: VersionReturnPoint? {
    guard failed, retryPosition != nil, remainingDelay == 0, service.playbackDelay == 0,
          !loadedVersion, let prior = replacing,
          account.recent.first(where: { $0.id == prior.id }) == prior.checkpoint,
          account.service === service, account.permits(work), account.viewer?.canPlay(work) == true,
          work.variants?.contains(where: { $0.id == prior.id }) == true,
          work.isMovie || work.alternateStart(from: prior.id, to: choice.key, at: prior.seconds) != nil else { return nil }
    return prior
  }

  private func returnToVersion(_ prior: VersionReturnPoint) {
    guard phase == .active, previousVersion == prior, let onEpisode else { return }
    #if os(iOS)
    guard dockRequestID == nil || ownsDock else { return }
    #endif
    failed = false
    cancelPlayback()
    onEpisode(prior.id, prior.seconds, nil)
    dismiss()
  }

  private func returnTitle(_ prior: VersionReturnPoint) -> String {
    let metadata = work.variants?.first { $0.id == prior.id }?.metadata
    let quality = [work.isMovie ? metadata?.edition : nil, metadata?.resolution]
      .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    let title = quality.isEmpty ? "返回原版本" : "返回 " + quality
    return title + " · " + History.clock(prior.seconds)
  }

  @ViewBuilder private var versionRecovery: some View {
    if let prior = previousVersion {
      Button { returnToVersion(prior) } label: {
        Label(returnTitle(prior), systemImage: "arrow.uturn.backward")
          .font(.headline).foregroundStyle(.white).frame(minHeight: 44)
      }.buttonStyle(.plain).accessibilityIdentifier("returnToVersion")
    }
  }
  #endif

  private func retryButton(_ position: Double) -> some View {
    Button {
      retryPlayback(at: position)
    } label: {
      Label(retryTitle(at: position),
        systemImage: "arrow.clockwise")
        .font(.headline).padding(.horizontal, 18).frame(minHeight: 44)
        .foregroundStyle(.black).background(Color.mint, in: Capsule())
    }.buttonStyle(.plain).accessibilityIdentifier("retryStream")
    #if os(macOS) && WWP_LOCAL_TESTS
    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { PlaybackButtonFrames.retry = $0 }
    .onDisappear { PlaybackButtonFrames.retry = nil }
    #endif
  }

  private func playbackPosition(_ seconds: Double) -> String {
    #if os(iOS)
    let chapter = work.shortEpisode(at: seconds, in: choice.key)
      ?? work.displayChapters(in: choice.key, duration: measuredDurations[choice.key])?.progress(at: seconds)?.episode
    if let chapter,
       let number = chapter.number, seconds >= chapter.start {
      return "第 \(number) 集 · " + History.clock(seconds - chapter.start)
    }
    #endif
    return History.clock(seconds)
  }

  #if os(macOS) || os(iOS)
  @ViewBuilder private var episodeSelection: some View {
    if shortRows.count > 1 || missingShort != nil {
      #if os(iOS)
      let position = presentationPosition
      let current = missingShort == nil ? work.shortEpisode(at: position, in: choice.key) : nil
      let duration = engine?.currentItem?.duration.seconds ?? 0
      let part = work.shortProgress(in: choice.key, at: position, duration: duration)
      let singleFile = current?.start == 0 && shortRows.filter { $0.key == choice.key }.count == 1
      ShortEpisodePicker(episodes: shortRows, selected: $shortSelection,
        current: current, inPlayer: true, paused: previousRate == 0,
        resumePosition: part?.elapsed ?? current.map { max(0, position - $0.start) },
        episodeDuration: part?.duration ?? (singleFile && duration.isFinite && duration > 0 ? duration : nil),
        anchorID: recoveryAnchor,
        resume: { $0.continuation(in: work, history: account.recent) })
      #else
      ShortEpisodePicker(episodes: shortRows, selected: $shortSelection)
      #endif
    } else {
      EpisodePicker(movie: work.isMovie, episodeTotal: work.catalogEpisodeCount, versions: work.variants ?? [], measured: measuredDurations, recovering: missingMerged, recent: account.recent, selection: $pickedEpisode, episodeStart: $episodeStart)
      #if os(macOS) && WWP_LOCAL_TESTS
      .coordinateSpace(name: "playbackTest")
      .onPreferenceChange(PlaybackButtonFrames.self) { PlaybackButtonFrames.picker = $0 }
      #endif
    }
  }
  #endif

  #if os(iOS) || os(macOS)
  @State private var repeatFile = false

  private var canRepeatFile: Bool {
    #if os(iOS)
    if display.episodeStopActive { return false }
    #endif
    return ready && shortRows.isEmpty && automaticNext?.wrappedValue != true &&
      work.mergedTimeline(in: choice.key, duration: engine?.currentItem?.duration.seconds ?? 0).isEmpty
  }

  #endif

  #if os(iOS) || os(macOS)
  private func exitPrivatePlayback() {
    guard account.requiresParentPIN else { return }
    #if os(iOS)
    guard !controlsLocked else { return }
    #endif
    cancelPlayback()
    account.lockParentGate()
    #if os(macOS)
    dismiss()
    #endif
  }
  #endif

  #if os(iOS)

  private func mobileVideo(_ engine: AVPlayer) -> some View {
    let chapters = shortRows.isEmpty
      ? work.mergedTimeline(in: choice.key, duration: engine.currentItem?.duration.seconds ?? 0)
      : shortRows.filter { $0.key == choice.key }.sorted { $0.start < $1.start }
    return CinemaVideo(player: engine, mediaName: work.variants?.first(where: { $0.id == choice.key })?.label ?? work.name,
      controlsLocked: controlsLocked, canJump: ready, output: subtitles, ratePreference: playbackSpeed,
      episodes: chapters, allowsPictureInPicture: !account.requiresParentPIN,
      exitPrivatePlayback: account.requiresParentPIN ? exitPrivatePlayback : nil)
      // Partial chapter data bounds manual rewind only, never automatic navigation.
      .environment(\.partialRewindChapters, chapters.isEmpty
        ? work.displayChapters(in: choice.key, duration: engine.currentItem?.duration.seconds) : nil)
      .environment(\.playbackToolbarHeight, toolbarHeight)
      .environment(\.hasFollowingFile, automaticNext != nil)
      .environment(\.repeatCurrentFile, canRepeatFile ? $repeatFile : nil)
      .onChange(of: automaticNext?.wrappedValue) { if automaticNext?.wrappedValue == true { repeatFile = false } }
      .onChange(of: display.episodeStopActive) { if display.episodeStopActive { repeatFile = false } }
  }
  #endif

  #if os(iOS)
  @Environment(\.dynamicTypeSize) private var playbackTypeSize
  @State private var shortViewport = false
  #endif

  private var bufferLayout: AnyLayout {
    #if os(iOS)
    // Accessibility sizes put the time capsule above the scrubber.
    if shortViewport && playbackTypeSize.isAccessibilitySize {
      return AnyLayout(HStackLayout(spacing: 14))
    }
    #endif
    return AnyLayout(VStackLayout(spacing: 14))
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.black.ignoresSafeArea()
      if let engine {
        #if os(iOS)
        mobileVideo(engine)
          .onGeometryChange(for: Bool.self) { $0.size.height < 480 && $0.size.width > $0.size.height }
            action: { shortViewport = $0 }
        #elseif os(macOS)
        CinemaVideo(rewind: MacEpisodeRewind(work: work, key: choice.key), player: engine)
        #else
        CinemaVideo(player: engine)
        #endif
        if let waiting {
          bufferLayout {
            Group {
              #if os(iOS) || os(macOS)
              TransferSpeed(player: engine).id(jumpStarted)
                #if os(macOS) && WWP_LOCAL_TESTS
                .onChange(of: bufferSeconds, initial: true) { _, value in
                  PlaybackButtonFrames.buffer = value >= 8 ? value : nil
                }
                .onDisappear { PlaybackButtonFrames.buffer = nil }
                #endif
              #else
              HStack(spacing: 12) {
                ProgressView().tint(.mint).controlSize(.small)
                VStack(spacing: 4) {
                  Text(waiting).font(.callout.weight(.medium)).foregroundStyle(.white)
                    .accessibilityIdentifier("streamWaiting")
                  if bufferSeconds >= 8 {
                    Text("已等 \(bufferSeconds) 秒")
                      .font(.caption.monospacedDigit()).foregroundStyle(.mint)
                      .accessibilityIdentifier("bufferSeconds")
                  }
                }
              }
              #endif
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 22))
            .allowsHitTesting(false)
            #if os(iOS)
            if bufferSeconds >= 8, !controlsLocked {
              Button { reconnect(engine) } label: {
                Label("立即重连", systemImage: "arrow.clockwise")
                  .lineLimit(1).minimumScaleFactor(0.6)
                  .font(.callout.bold()).padding(.horizontal, 16).frame(minHeight: 44)
                  .foregroundStyle(.black).background(.mint, in: Capsule())
              }.buttonStyle(.plain)
                .contentShape(.accessibility, Rectangle())
                .accessibilityIdentifier("reconnectStream")
            }
            #endif
          }
          #if os(iOS)
          .padding(.horizontal, 68)
          #endif
          .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      } else {
        #if os(iOS)
        if canPauseLoading {
          // Keep the gesture behind the controls so tapping them never seeks or toggles twice.
          Color.clear.ignoresSafeArea().contentShape(Rectangle())
            .onTapGesture(count: 2, perform: toggleLoadingPause)
            .accessibilityHidden(true)
        }
        #endif
        let panel = VStack(spacing: 16) {
          #if os(iOS) || os(macOS)
          if !failed { TransferSpeed(player: nil).id(grantStarted).allowsHitTesting(false) }
          #else
          if !failed { ProgressView() }
          #endif
          #if os(iOS)
          if canPauseLoading {
            Button(action: toggleLoadingPause) {
              Label(dockPausePending ? "撤销暂停" : "暂停", systemImage: dockPausePending ? "play.fill" : "pause.fill")
                .font(.callout.bold()).padding(.horizontal, 16).frame(minHeight: 44)
                .foregroundStyle(.black).background(.mint, in: Capsule())
            }.buttonStyle(.plain).accessibilityIdentifier(dockPausePending ? "undoLoadingPause" : "pauseLoading")
          }
          #endif
          #if !os(macOS)
          if !failed, let grantStarted {
            TimelineView(.periodic(from: grantStarted, by: 1)) { tick in
              let seconds = Int(tick.date.timeIntervalSince(grantStarted))
              #if !os(iOS)
              if seconds >= 5 {
                Text("正在等待站点响应，已等 \(seconds) 秒")
                  .font(.callout.monospacedDigit()).foregroundStyle(.mint)
                  .accessibilityIdentifier("grantWaiting")
              }
              #endif
              #if os(iOS)
              if seconds >= 8 {
                Button {
                  guard self.grantStarted == grantStarted, engine == nil else { return }
                  restartPlayback(from: elapsed)
                } label: {
                  Label(elapsed > 0 ? "从 " + playbackPosition(elapsed) + " 重新获取地址" : "重新获取地址",
                        systemImage: "arrow.clockwise")
                }.buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                  .accessibilityIdentifier("renewAddress")
              }
              #endif
            }
          }
          #endif
          if failed || showConnectionText {
          Text(status).foregroundStyle(.white).multilineTextAlignment(.center)
            .accessibilityIdentifier("streamStatus")
            .frame(maxWidth: failed ? 640 : 420).padding(.horizontal, 24)
          }
          #if os(iOS) || os(macOS)
          if failed {
            #if os(iOS)
            if missingMerged || (missingShort != nil && !shortRows.isEmpty) {
              Button {
                episodeStart = nil
                pickedEpisode = choice.key
                shortSelection = nil
                pickingEpisode = true
              } label: {
                Label("重新选集", systemImage: "list.number")
                  .font(.headline).padding(.horizontal, 18).frame(minHeight: 44)
                  .foregroundStyle(.black).background(Color.mint, in: Capsule())
              }.buttonStyle(.plain).accessibilityIdentifier(missingMerged ? "reselectMerged" : "reselectShort")
            }
            #endif
            if let position = retryPosition {
              #if !os(tvOS)
              if remainingDelay > 0 {
                if position > 0 && !restartRequired {
                  Text("续播位置 · " + playbackPosition(position))
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("cooldownPosition")
                }
                Text("\(remainingDelay) 秒后可重试")
                  .font(.headline.monospacedDigit()).foregroundStyle(.mint)
                  .frame(minHeight: 44).accessibilityIdentifier("playbackCooldown")
                  #if os(macOS) && WWP_LOCAL_TESTS
                  .onAppear { PlaybackButtonFrames.cooling = true }
                  .onDisappear { PlaybackButtonFrames.cooling = false }
                  #endif
                  .task {
                    while !Task.isCancelled {
                      remainingDelay = service.playbackDelay
                      if remainingDelay == 0 { return }
                      do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    }
                  }
              } else {
                retryButton(position)
                versionRecovery
                #if os(iOS)
                if !restartRequired, let origin = fallbackOrigin, abs(position - origin) >= 1 {
                  Button {
                    retryPlayback(at: origin)
                  } label: {
                    Label("回到跳转前 · " + playbackPosition(origin), systemImage: "arrow.uturn.backward")
                      .font(.headline).foregroundStyle(.white).frame(minHeight: 44)
                  }.buttonStyle(.plain).accessibilityIdentifier("retryBeforeJump")
                }
                #endif
              }
              #else
              retryButton(position)
              #endif
            }
            ViewThatFits(in: .horizontal) {
              HStack(spacing: 16) { failureActions }
              VStack(spacing: 10) { failureActions }
            }.padding(.horizontal, 12)
          }
          #endif
        }
        #if os(iOS)
        if failed {
          GeometryReader { bounds in
            ScrollView {
              panel
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
          }
          .padding(.top, max(60, toolbarHeight))
        } else {
          panel.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        #else
        panel.frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
      }
      #if !os(tvOS)
      #if os(macOS)
      let canSkip = ready && (shortRows.isEmpty ? automaticNext != nil : nextShort != nil)
      #endif
      let canPick = ready && onEpisode != nil && (shortRows.count > 1 || ((work.episodic || work.isMovie) && work.hasEpisodePicker))
      let version = work.variants?.first { $0.id == choice.key }
      let chapters = ready ? version?.chapters(duration: engine?.currentItem?.duration.seconds ?? 0) ?? [] : []
      #endif
      #if os(macOS)
      let episode = work.shortEpisode(at: elapsed, in: choice.key)?.label ?? version?.label
      MacPlaybackBar(rewind: MacEpisodeRewind(work: work, key: choice.key), title: [work.name, episode].compactMap { $0 }.joined(separator: " · "), player: engine, chapters: chapters, elapsed: elapsed, automaticNext: automaticNext, exitPrivateArea: account.requiresParentPIN ? exitPrivatePlayback : nil, repeatCurrent: canRepeatFile ? $repeatFile : nil, nextEpisode: canSkip ? skipEpisode : nil, pickEpisode: canPick ? openEpisodes : nil, pickerTitle: work.isMovie ? "切换版本" : "选集") {
        cancelPlayback()
        dismiss()
      }
      .onChange(of: automaticNext?.wrappedValue) {
        if automaticNext?.wrappedValue == true { repeatFile = false }
      }
      #if os(macOS) && WWP_LOCAL_TESTS
      .coordinateSpace(name: "playbackTest")
      .onPreferenceChange(PlaybackButtonFrames.self) { PlaybackButtonFrames.bar = $0 }
      #endif
      #elseif !os(tvOS)
      if !dockMinimized && !controlsLocked && !controlsHidden && !display.speedPanelOpen {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
          let position = presentationPosition
          let merged = version.flatMap {
            work.mergedNavigation(for: $0, at: position, duration: engine?.currentItem?.duration.seconds ?? 0, measured: measuredDurations)
          }
          let previous = merged?.previous ?? Work.adjacentShort(in: shortRows, key: choice.key, at: position, forward: false)
            ?? (merged == nil && shortRows.isEmpty ? version.flatMap { work.previousSeriesEpisode(before: $0, measured: measuredDurations) } : nil)
          let canSkip = ready && merged == nil && (shortRows.isEmpty ? automaticNext != nil :
            Work.adjacentShort(in: shortRows, key: choice.key, at: position, forward: true) != nil)
          let transport = HStack(spacing: 4) {
            Button {
              cancelPlayback()
              dismiss()
            } label: {
              Image(systemName: "arrow.left").frame(width: 44, height: 44).contentShape(Rectangle())
            }.contentShape(.accessibility, Rectangle()).accessibilityLabel("退出播放").accessibilityIdentifier("closeStream")
            .accessibilityHint("结束当前播放")
            #if DEBUG && targetEnvironment(simulator)
            .accessibilityValue(ignoredEarlyEnd ? "ignoredEarlyEnd" : "")
            #endif
            if let dock, ownsDock, !account.requiresParentPIN,
               failed ? retryPosition != nil : (ready || grantStarted != nil || engine != nil) {
              Button {
                guard ownsDock, phase == .active, account.service === service,
                      !account.requiresParentPIN, account.permits(work), account.viewer?.canPlay(work) == true else { return }
                if failed {
                  guard retryPosition != nil, let recovery = dockRecovery else { return }
                  dock.recovery = recovery
                } else {
                  guard ready || grantStarted != nil || engine != nil else { return }
                  if ready { save() }
                  dock.player = engine
                }
                dock.minimized = true
              } label: {
                Image(systemName: "chevron.down").frame(width: 44, height: 44).contentShape(Rectangle())
              }.contentShape(.accessibility, Rectangle()).accessibilityLabel("收起播放器").accessibilityIdentifier("minimizeStream")
                .accessibilityHint("保留当前播放状态，点底部的正在播放即可返回")
            }
          }
          let titleBlock = VStack(alignment: .leading, spacing: 1) {
            Text(work.name).font(.subheadline.weight(.medium)).lineLimit(1)
              .truncationMode(.middle).accessibilityIdentifier("playingTitle")
            if let engine, ready {
              let duration = engine.currentItem?.duration.seconds ?? 0
              let gap = chapters.last(where: { $0.start <= position }).map {
                Work.pastEpisodeEnd(start: $0.start, end: $0.end, at: position)
              } ?? false
              if !gap {
                // A single episode can start after a file intro. Match the clock on its resume card.
                let progress = chapters.count > 1 || (chapters.first?.start ?? 0) > 0
                  ? work.shortProgress(in: choice.key, at: position, duration: duration)
                    ?? work.displayChapters(in: choice.key, duration: duration)?.progress(at: position)?.time
                  : nil
                HStack(spacing: 5) {
                  if let number = merged?.current ?? work.shortEpisode(at: position, in: choice.key)?.number {
                    Text("第 \(number) 集").accessibilityIdentifier("currentShortEpisode")
                  }
                  if let progress {
                    Text(History.clock(progress.elapsed) + " / " + History.clock(progress.duration))
                      .monospacedDigit().accessibilityIdentifier("shortElapsed")
                  }
                }.font(.caption).lineLimit(1).minimumScaleFactor(0.75)
              }
            }
          }.allowsHitTesting(false)
          let episodes = HStack(spacing: 2) {
            if let engine, ready {
              #if os(iOS)
              if !recentFailures.isEmpty {
                PlaybackReference(session: playbackSessionId, attempt: playbackAttempt, failures: recentFailures, compact: true)
                  .labelStyle(.iconOnly)
              }
              #endif
              ChapterMenu(player: engine, chapters: chapters, elapsed: position)
              if canPick {
                Button(action: openEpisodes) {
                  Image(systemName: "rectangle.stack").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel(work.isMovie ? "切换版本" : "选集").accessibilityIdentifier("streamEpisodes")
              }
              if let previous {
                Button { playShort(previous) } label: {
                  Image(systemName: "backward.end.fill").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("播放上一集").accessibilityValue(previous.label)
                  .accessibilityIdentifier("streamPrevious")
              }
              if let next = merged?.next {
                StreamNextButton { playShort(next) }.accessibilityValue(next.label)
              } else if canSkip { StreamNextButton(action: skipEpisode) }
              if let automaticNext {
                StreamAutoplayButton(enabled: automaticNext)
              }
            }
          }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
              transport.fixedSize()
              titleBlock.frame(minWidth: 132, alignment: .leading)
              episodes.fixedSize()
            }.padding(.trailing, 232)
            VStack(alignment: .leading, spacing: 0) {
              transport.fixedSize()
              HStack(spacing: 6) {
                titleBlock.frame(maxWidth: .infinity, alignment: .leading)
                episodes.fixedSize()
              }.padding(.leading, 8).frame(minHeight: 44)
            }
          }.buttonStyle(.plain).foregroundStyle(.white).shadow(radius: 2)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { toolbarHeight = $0 }
        }
      }
      #endif
    }
    #if os(macOS) || os(iOS)
    .sheet(isPresented: $pickingEpisode, onDismiss: finishPicking) {
      #if os(iOS)
      if display.tabletRotated && !display.windowed {
        RotatedPlaybackSheet { episodeSelection.environment(\.showsEpisodeNumbers, true) }
      } else {
        episodeSelection
      }
      #else
      episodeSelection
      #endif
    }
    .environment(\.subtitleChoiceHandler, { tracks, index in
      guard engine?.currentItem === tracks.item else { return }
      account.rememberSubtitle(tracks, index: index, choice: choice, source: service)
    })
    #endif
    #if os(iOS)
    .overlay(alignment: .topTrailing) {
      // Before a grant or after a failure there is no CinemaVideo toolbar.
      if engine == nil && account.requiresParentPIN && !controlsLocked {
        PrivatePlaybackExit(action: exitPrivatePlayback).padding(8)
      }
    }
    .onChange(of: engine, initial: true) {
      if ownsDock { dock?.player = engine }
    }
    .onChange(of: ready, initial: true) {
      if ownsDock { dock?.transportReady = ready }
    }
    .onChange(of: dockMinimized) {
      if !dockMinimized { controlsHidden = false }
    }
    .environment(\.pendingPlaybackJump, jumpTarget)
    .playbackTouchLock(ready ? engine : nil, locked: $controlsLocked, hidden: dockMinimized ? .constant(true) : $controlsHidden, buffering: waiting != nil,
                       ratePreference: playbackSpeed)
    #if DEBUG && targetEnvironment(simulator)
    .onChange(of: controlsLocked) {
      if controlsLocked && ProcessInfo.processInfo.arguments.contains("-simulatePrivateCapture") {
        simulatePrivateCapture(true)
      }
    }
    #endif
    .onChange(of: waiting != nil) { _, visible in
      if visible && !controlsLocked { controlsHidden = false }
    }
    .onChange(of: bufferSeconds >= 8) { _, slow in
      if slow && !controlsLocked { controlsHidden = false }
    }
    .onChange(of: grantStarted, initial: true) {
      if ownsDock { dock?.pendingGrant = grantStarted }
    }
    .onChange(of: dockCanReconnect, initial: true) {
      if ownsDock { dock?.canReconnect = dockCanReconnect }
    }
    .onReceive(NotificationCenter.default.publisher(for: PlaybackDock.reconnectNotification)) { note in
      guard ownsDock, dockMinimized, !account.requiresParentPIN,
            account.permits(work), account.viewer?.canPlay(work) == true else { return }
      if let started = note.object as? Date {
        guard engine == nil, grantStarted == started, Date().timeIntervalSince(started) >= 8 else { return }
        restartPlayback(from: elapsed)
        return
      }
      guard dockCanReconnect, let source = note.object as? AVPlayer, source === engine else { return }
      reconnect(source)
    }
    .onChange(of: dockRecovery, initial: true) {
      if ownsDock { dock?.recovery = dockRecovery }
    }
    .onChange(of: dockAction) {
      guard let dockAction, ownsDock, let dock, dock.requestedAction == dockAction else { return }
      guard case .retry = dockRecovery, let position = retryPosition, phase == .active,
            account.service === service, account.permits(work), account.viewer?.canPlay(work) == true else {
        dock.recovery = dockRecovery
        return
      }
      switch dockAction {
      case .retry:
        dock.recovery = nil
        retryPlayback(at: position)
      case .previousVersion:
        guard !account.requiresParentPIN, let prior = previousVersion, onEpisode != nil else {
          dock.recovery = dockRecovery
          return
        }
        dock.recovery = nil
        returnToVersion(prior)
      }
    }
    .onChange(of: failed, initial: true) {
      if failed {
        display.lockNextEpisode = false
        controlsHidden = false
      }
    }
    .onChange(of: display.audioPause) { if display.audioPause != nil { display.lockNextEpisode = false } }
    .pauseOnAudioLoss(engine, ready: ready && !failed, paused: $display.audioPause) {
      controlsHidden = false
      controlsLocked = false
      previousRate = 0
      save()
    }
    #elseif os(tvOS)
    .ignoresSafeArea().onExitCommand { cancelPlayback(); dismiss() }
    #endif
    .onAppear {
      guard playbackTask == nil else { return }
      shortRows = work.availableShorts(measuredDurations)
      playbackTask = Task { await run(from: startSeconds) }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVPlayer.manualJump)) { note in
      guard ready, let source = note.object as? AVPlayer, source === engine,
            let target = note.userInfo?["seconds"] as? Double else { return }
      #if os(iOS)
      pausedCheckpoint = nil
      display.handleEpisodeSeek(to: target)
      lastCheckpoint = nil
      // Repeated scrubs can update elapsed with an unbuffered destination.
      let method = note.userInfo?["source"] as? AVPlayer.JumpSource
      if jumpTarget == nil { jumpOrigin = method?.undoOrigin ?? elapsed }
      jumpPaused = source.timeControlStatus == .paused
      jumpMethod = method?.diagnosticLabel ?? "other"
      #endif
      #if os(iOS) || os(macOS)
      // Subsecond positions are not persisted. An explicit rewind must supersede the old resume point.
      if target >= 0, target < 1, account.service === service, account.viewer != nil {
        account.removePosition(choice.key)
      }
      #endif
      jumpTarget = target
      jumpStarted = .now
      waiting = nil
      bufferSeconds = 0
    }
    #if os(iOS)
    .onReceive(NotificationCenter.default.publisher(for: AVPlayer.playbackIntent)) { note in
      guard let source = note.object as? AVPlayer, source === engine,
            let paused = note.userInfo?["paused"] as? Bool else { return }
      pausedCheckpoint = nil
      display.pausedByViewer = paused
      if jumpTarget != nil { jumpPaused = paused }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)
      .receive(on: RunLoop.main)) { note in
      // A paused seek can finish without the player clock advancing past its target.
      // Release the override before a subsequent AVKit scrub changes the position.
      guard ready, let engine, let item = note.object as? AVPlayerItem,
            item === engine.currentItem else { return }
      finishPausedJump(engine)
    }
    #endif
    .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)
      .receive(on: RunLoop.main)) { note in
      guard let item = note.object as? AVPlayerItem, item === engine?.currentItem,
        playbackTask?.isCancelled == false, account.service === service, account.viewer != nil
      else { return }
      #if os(macOS)
      guard item.atFileEnd else { return }
      if repeatFile, canRepeatFile, account.permits(work), let engine {
        engine.jumpToTime(0)
        engine.play()
        return
      }
      #endif
      #if os(iOS)
      // The same item can already be playing earlier media when a queued
      // completion arrives, even after the new seek has been confirmed.
      if let engine, !engine.atPlaybackEnd(item: item, pausedByViewer: display.pausedByViewer, jumpTarget: jumpTarget) {
        #if DEBUG && targetEnvironment(simulator)
        ignoredEarlyEnd = true
        #endif
        return
      }
      if repeatFile, canRepeatFile, phase == .active, display.audioPause == nil,
         !display.pausedByViewer, account.permits(work), let engine {
        engine.jumpToTime(0)
        engine.play()
        return
      }
      display.lockNextEpisode = controlsLocked && automaticNext?.wrappedValue == true && phase == .active
      controlsLocked = false
      #endif
      // Stop polling before dismissal can rewind the system player.
      ready = false
      playbackTask?.cancel()
      account.removePosition(choice.key)
      completedKey = choice.key
      #if os(iOS)
      account.finishedShort(work, key: choice.key)
      #endif
      dismiss()
    }
    .onChange(of: phase, initial: true) { _, value in
      #if os(iOS)
      backgrounded = value == .background
      if value != .active && account.requiresParentPIN {
        save()
        cancelPlayback()
        account.finishProgressWrites()
        return
      }
      // AVFoundation can reset a paused clock to zero while the app is away.
      if backgrounded, ready, display.pausedByViewer, jumpTarget == nil,
         let engine, engine.timeControlStatus == .paused, let item = engine.currentItem,
         item.status == .readyToPlay, engine.currentTime().seconds >= 1 {
        pausedCheckpoint = PausedCheckpoint(item: item, seconds: engine.currentTime().seconds)
      } else if value == .active {
        let saved = pausedCheckpoint
        pausedCheckpoint = nil
        if let saved, let item = saved.item, let engine, engine.currentItem === item,
           ready, display.pausedByViewer, jumpTarget == nil, item.status == .readyToPlay,
           engine.timeControlStatus == .paused, engine.currentTime().seconds == 0 {
          engine.jumpToTime(saved.seconds)
        }
      }
      // A delayed grant must not turn a background transition into an implicit play tap.
      if backgrounded, !failed, !ready || engine?.timeControlStatus == .waitingToPlayAtSpecifiedRate {
        engine?.pause()
        controlsLocked = false
        previousRate = 0
        display.audioPause = display.audioPause ?? .backgrounded
      }
      #endif
      if value != .active {
        save()
        #if os(iOS)
        account.finishProgressWrites()
        #endif
      }
    }
    .onDisappear {
      // A macOS sheet can notify its presenter before the final position is saved.
      cancelPlayback()
      guard !expired else { return }
      #if os(iOS)
      if !recentFailures.isEmpty { onReference?(playbackSessionId, playbackAttempt, recentFailures) }
      #endif
      Task { @MainActor in
        guard account.service === service else { return }
        #if !os(tvOS)
        await account.syncProgress()
        #endif
        onFinished?()
      }
    }
  }

  // Keep the chapter, episode controls and both clocks on the same sample.
  private var presentationPosition: Double {
    if let jumpTarget { return jumpTarget }
    #if os(iOS)
    if let current = engine?.currentTime().seconds, current.isFinite, current >= 0 { return current }
    #endif
    return elapsed
  }

  private func openEpisodes() {
    guard let engine, ready, !pickingEpisode else { return }
    previousRate = engine.rate
    engine.pause()
    save()
    shortSelection = nil
    episodeStart = nil
    pickedEpisode = choice.key
    pickingEpisode = true
  }

  private var recoveryAnchor: String? {
    guard let number = missingShort?.number else { return nil }
    return (shortRows.first { ($0.number ?? 0) >= number } ?? shortRows.last)?.id
  }

  private func finishPicking() {
    #if os(iOS)
    if missingShort != nil || missingMerged {
      let picked = episodeStart ?? shortSelection.map { EpisodeStart(key: $0.key, seconds: $0.start) }
      guard let target = picked, phase == .active,
            account.service === service, account.viewer != nil else { return }
      shortSelection = nil
      episodeStart = nil
      if target.key == choice.key {
        missingMerged = false
        missingShort = nil
        failed = false
        status = "正在获取影片地址…"
        playbackTask = Task { await run(from: target.seconds, retryKind: .manual) }
      } else if let onEpisode {
        cancelPlayback()
        onEpisode(target.key, target.seconds, nil)
        dismiss()
      }
      return
    }
    #endif
    guard ready, playbackTask?.isCancelled == false else { return }
    if let target = shortSelection {
      shortSelection = nil
      if target.key != choice.key {
        switchEpisode(target.key, from: target.start)
        return
      }
      if let engine, let item = engine.currentItem, target.start < item.duration.seconds {
        engine.jumpToTime(target.start)
      }
    }
    if let target = episodeStart {
      episodeStart = nil
      guard phase == .active, account.service === service, account.viewer != nil else { return }
      if target.key != choice.key {
        switchEpisode(target.key, from: target.seconds)
        return
      }
      if let engine, let item = engine.currentItem, target.seconds < item.duration.seconds {
        engine.jumpToTime(target.seconds)
      }
    }
    if let key = pickedEpisode, !key.isEmpty, key != choice.key {
      let position = presentationPosition
      let start = work.alternateStart(from: choice.key, to: key, at: position)
      // Different cuts have independent timelines but can still return on failure.
      switchEpisode(key, from: start, returnPosition: work.isMovie ? position : start)
    } else if previousRate > 0 && phase == .active {
      engine?.rate = previousRate
    }
  }

  private var nextShort: Work.ShortEpisode? {
    Work.adjacentShort(in: shortRows, key: choice.key, at: presentationPosition, forward: true)
  }

  private func playShort(_ target: Work.ShortEpisode, forward: Bool = false) {
    if target.key != choice.key {
      let position = forward ? target.continuation(in: work, history: account.recent) : target.start
      switchEpisode(target.key, from: position)
    } else if let engine, let item = engine.currentItem, target.start < item.duration.seconds {
      engine.jumpToTime(target.start)
    }
  }

  private func skipEpisode() {
    if !shortRows.isEmpty {
      if let nextShort { playShort(nextShort, forward: true) }
      return
    }
    if let next = work.nextSeriesFile(after: choice.key, measured: measuredDurations) {
      switchEpisode(next.id, from: next.mergedStart(in: work, history: account.recent))
    }
  }

  private func switchEpisode(_ key: String, from start: Double? = nil, returnPosition: Double? = nil) {
    guard ready, playbackTask?.isCancelled == false, let onEpisode,
      key != choice.key, !key.isEmpty else { return }
    cancelPlayback()
    let prior = returnPosition.flatMap { seconds -> VersionReturnPoint? in
      let saved = account.recent.first { $0.id == choice.key }
      guard let saved else {
        return seconds < 1 ? VersionReturnPoint(id: choice.key, seconds: seconds, checkpoint: nil) : nil
      }
      guard saved.assetKey == work.assetKey, saved.seconds == seconds else { return nil }
      return VersionReturnPoint(id: choice.key, seconds: seconds, checkpoint: saved)
    }
    onEpisode(key, start, prior)
    dismiss()
  }

  #if os(iOS)
  private func timestamp(_ seconds: Double) -> String {
    seconds.isFinite && seconds >= 0 && seconds < 1e10 ? History.clock(seconds) : "-"
  }

  // A copied reference can outlive the PIN session and the current route.
  private var includeReferencePosition: Bool {
    !account.requiresParentPIN && account.permits(work)
  }

  private func referenceLine(position: Double, reason: String) -> String {
    let kind = attemptKind?.rawValue ?? "start"
    var line = "#\(playbackAttempt) \(kind) \(reason)"
    guard includeReferencePosition else { return line }
    let target = timestamp(position)
    line += " @" + target
    if target != "-" {
      let visible = playbackPosition(position)
      if visible != target { line += " (" + visible + ")" }
    }
    return line
  }

  // The player clock can already show a seek target with no media available there.
  @MainActor
  private func seekReference() -> String? {
    guard let jumpTarget, let engine else { return nil }
    var line = includeReferencePosition
      ? " from=" + timestamp(jumpOrigin) + " clock=" + timestamp(engine.currentTime().seconds)
      : ""
    line += " buffered=" + (engine.hasBufferedMedia(at: jumpTarget) ? "yes" : "no")
    let state: String
    switch engine.timeControlStatus {
    case .paused: state = "paused"
    case .playing: state = "playing"
    case .waitingToPlayAtSpecifiedRate: state = "waiting"
    @unknown default: state = "unknown"
    }
    let age = max(0, jumpStarted.duration(to: .now).components.seconds)
    line += " via=\(jumpMethod) state=\(state) age=\(age)s"
    return line
  }

  @MainActor
  private func reconnect(_ stalled: AVPlayer) {
    guard engine === stalled, bufferSeconds >= 8 else { return }
    restartPlayback(from: jumpTarget ?? elapsed)
  }

  @MainActor
  private func restartPlayback(from position: Double) {
    guard !controlsLocked, !failed, phase == .active, service === account.service,
          account.viewer != nil, let previous = playbackTask, !previous.isCancelled else { return }
    // A manual retry cancels the old task before it can report a timeout.
    // Record the interruption locally without fabricating a server error.
    let cause = grantStarted != nil ? "grant" : jumpTarget != nil ? "seek" : ready ? "buffer" : "load"
    let wait = grantStarted.map { Int(max(0, Date().timeIntervalSince($0))) } ?? bufferSeconds
    let details = seekReference() ?? " via=\(cause) age=\(wait)s"
    let line = referenceLine(position: position, reason: "manualReconnect") + details
    recentFailures = Array((recentFailures + [line]).suffix(3))
    // A second reconnect can arrive while the replacement is still fetching
    // its URL or media. Its temporary AVPlayer state says nothing about intent.
    let keepPaused = ready ? engine?.timeControlStatus == .paused : retryPaused
    status = "正在重新连接…"
    if ready, jumpTarget != nil { fallbackOrigin = jumpOrigin }
    previous.cancel()
    stop()
    ready = false
    playbackTask = Task {
      // Let the cancelled polling loop finish its cleanup before attaching the new player.
      await previous.value
      guard !Task.isCancelled, service === account.service, account.viewer != nil else { return }
      await run(from: position, retryKind: .manual, keepPaused: keepPaused)
    }
  }
  #endif

  private func cancelPlayback() {
    playbackTask?.cancel()
    playbackTask = nil
    stop()
  }

  #if os(iOS) || os(macOS)
  @MainActor
  private func waitForGrantRetry() async throws -> Bool {
    try await Task.sleep(for: .seconds(1))
    #if os(iOS)
    while backgrounded || phase == .background {
      try await Task.sleep(for: .milliseconds(250))
    }
    #endif
    try Task.checkCancellation()
    return service === account.service && account.viewer != nil && account.permits(work)
  }
  #endif

  @MainActor
  private func pauseForReplacement(_ issue: PlaybackIssue?) -> Bool {
    guard jumpTarget != nil else { return false }
    if issue == .seekTimeout { return engine?.timeControlStatus == .paused }
    #if os(iOS)
    // AVFoundation itself pauses a failed item. Use the last healthy observation.
    return jumpPaused
    #else
    return false
    #endif
  }

  @MainActor
  private func run(from initial: Double, retryKind: StreamDiagnostic.RetryKind? = nil, keepPaused: Bool = false) async {
    #if os(macOS)
    guard account.permits(work) else { return }
    #endif
    #if os(iOS)
    guard account.permits(work), !account.requiresParentPIN || phase != .background else { return }
    #endif
    #if !os(tvOS)
    // Reopening a held title does not start a grant attempt or send diagnostics.
    remainingDelay = service.playbackDelay
    if remainingDelay > 0 {
      status = service.playbackDelayIssue?.errorDescription ?? "请稍后重试。"
      retryPaused = keepPaused
      retryPosition = initial
      failed = true
      return
    }
    #endif
    var position = initial
    var timeoutReason: String?
    var preservePause = keepPaused
    do {
      var attemptKind = retryKind
      var awaitingSeekReplacement = false
      #if os(iOS)
      var retriedLaterStream = false
      #endif
      while true {
        do {
          try await play(from: position, retryKind: attemptKind, keepPaused: preservePause)
          return
        } catch let error as URLError where error.code == .networkConnectionLost &&
          (attemptKind != .automatic || awaitingSeekReplacement) {
          #if os(iOS) || os(macOS)
          // Only replay an interrupted grant, never an established stream or a server refusal.
          try Task.checkCancellation()
          guard grantStarted != nil, engine == nil else { throw error }
          // Consume the same final attempt as a replacement media timeout.
          awaitingSeekReplacement = false
          reportPlayback(.error, position: position, failure: error)
          grantStarted = nil
          guard try await waitForGrantRetry() else { return }
          attemptKind = .automatic
          #else
          throw error
          #endif
        } catch let issue as PlaybackIssue where issue == .failed || issue == .expiredAddress || issue.timeoutReason != nil {
          #if os(iOS)
          // Either the header or the requested range may stall on the replacement.
          // A later failed media range and a buffer timeout share one recovery budget.
          let newSeek = ready && jumpTarget != nil
          if newSeek { fallbackOrigin = jumpOrigin }
          let retryLoad = awaitingSeekReplacement && !ready && (issue == .loadTimeout || issue == .seekTimeout)
          if attemptKind == .automatic && !newSeek && !retryLoad {
            guard issue == .bufferTimeout || issue == .failed,
                  ready, advancingPolls >= 30, !retriedLaterStream else { throw issue }
            retriedLaterStream = true
          }
          awaitingSeekReplacement = newSeek && issue == .seekTimeout
          #else
          if attemptKind == .automatic { throw issue }
          #endif
          if ready {
            preservePause = pauseForReplacement(issue)
          }
          timeoutReason = issue.timeoutReason
          // A signed URL can fail on a later range request. Keep the last good
          // position even if AVFoundation has already invalidated the item.
          if ready { position = jumpTarget ?? elapsed }
          if !Task.isCancelled { reportPlayback(.error, position: position, failure: issue) }
          ready = false
          stop()
          try Task.checkCancellation()
          guard service === account.service, account.viewer != nil else { return }
          #if os(iOS)
          if retryLoad {
            guard try await waitForGrantRetry() else { return }
          }
          #endif
          status = timeoutReason.map { $0 + "，正在重新连接…" } ?? "正在刷新影片地址…"
          attemptKind = .automatic
        }
      }
    } catch {
      if ready {
        position = jumpTarget ?? elapsed
        // A successful replacement may have resumed before a later failure.
        preservePause = pauseForReplacement(error as? PlaybackIssue)
      }
      if !Task.isCancelled { reportPlayback(.error, position: position, failure: error) }
      ready = false
      stop()
      guard !Task.isCancelled else { return }
      if error as? ServiceError == .expired, service === account.service {
        expired = true
        if let onExpiry { onExpiry() } else { account.expireSession() }
        dismiss()
      } else {
        let issue = error as? PlaybackIssue
        var retryable = error is URLError || error as? ServiceError == .unavailable ||
          issue == .failed || issue == .expiredAddress || issue == .serviceUnavailable || issue == .unavailable || issue?.timeoutReason != nil
        #if !os(tvOS)
        if issue == .throttled || issue == .serviceUnavailable {
          remainingDelay = service.playbackDelay
          if remainingDelay > 0 { retryable = true }
        }
        #endif
        #if os(iOS)
        if ownsDock { dock?.requestedSeconds = position }
        if issue == .positionUnavailable,
           let duration = measuredDurations[choice.key],
           let part = work.displayChapters(in: choice.key, duration: nil)?.progress(at: position),
           part.episode.start >= duration, let number = part.episode.number {
          retryPosition = nil
          missingMerged = true
          status = "当前片源不含第 \(number) 集。"
          failed = true
          return
        }
        if issue == .positionUnavailable,
           let episode = work.shortEpisode(at: position, in: choice.key),
           let duration = measuredDurations[choice.key], episode.start >= duration {
          restartRequired = false
          retryPosition = nil
          missingShort = episode
          status = "当前片源不含" + episode.label + "。"
          failed = true
          return
        }
        #endif
        restartRequired = issue == .positionUnavailable
        // A system transport can pause without sending our playbackIntent.
        // Carry the last seek's pause through failed replacements, never infer
        // it from the automatically paused state of a failed item.
        retryPaused = retryable && !restartRequired && preservePause
        retryPosition = restartRequired ? 0 : (retryable ? position : nil)
        failed = true
        if let network = error as? URLError {
          switch network.code {
          case .timedOut:
            status = "获取影片地址超时，请稍后重试。"
          case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            status = "当前网络不可用，请连接 Wi-Fi 或检查蜂窝数据后重试。"
          case .networkConnectionLost:
            status = "获取影片地址时连接中断，请在网络恢复后重试。"
          case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost:
            status = "暂时无法连接播放站点，请检查网络或稍后重试。"
          default:
            status = "获取影片地址失败，请稍后重试。"
          }
        } else if let timeoutReason, issue == .serviceUnavailable {
          status = timeoutReason + "，播放服务暂不可用，请稍后重试。"
        } else {
          status = (error as? LocalizedError)?.errorDescription ?? "连接中断，请稍后重试。"
        }
      }
    }
  }

  // A stalled range request may delay AVFoundation's completion even after cancellation.
  // End the wait independently and ignore any late result from the old item.
  @MainActor
  private func seek(_ player: AVPlayer, to target: CMTime, until limit: ContinuousClock.Instant) async throws {
    let (results, continuation) = AsyncStream<Bool>.makeStream()
    let deadline = Task {
      try await Task.sleep(until: limit, clock: .continuous)
      continuation.finish()
    }
    defer { deadline.cancel() }
    player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
      continuation.yield(finished)
      continuation.finish()
    }
    var iterator = results.makeAsyncIterator()
    let positioned = await iterator.next()
    try Task.checkCancellation()
    if positioned == nil { throw PlaybackIssue.seekTimeout }
    guard positioned == true else { throw PlaybackIssue.failed }
  }

  @MainActor
  private func reportPlayback(_ event: StreamDiagnostic.Event, position: Double,
    retryKind: StreamDiagnostic.RetryKind? = nil, failure: Error? = nil) {
    let diagnostic = StreamDiagnostic(key: choice.key, session: playbackSessionId, attempt: playbackAttempt,
      event: event, retryKind: retryKind, player: engine, position: position, failure: failure)
    #if os(iOS)
    if event == .error {
      let reason = diagnostic.failureReason ?? (failure as? ServiceError == .unavailable ? "serviceUnavailable" : "unknown")
      let target = timestamp(position)
      var line = referenceLine(position: position, reason: reason)
      if failure as? PlaybackIssue == .seekTimeout, target != "-", let details = seekReference() {
        line += details
      }
      if let network = failure as? URLError {
        // NSError descriptions and userInfo can include the signed media URL.
        let stage = grantStarted != nil ? "grant" : (jumpTarget != nil ? "seek" : (ready ? "buffer" : "load"))
        line += " via=\(stage) urlError=\(network.code.rawValue)"
      }
      if let status = diagnostic.sourceHttpStatus { line += " HTTP \(status)" }
      recentFailures = Array((recentFailures + [line]).suffix(3))
    }
    #endif
    Task { await service.reportStreamDiagnostic(diagnostic, viewer: viewer) }
  }

  @MainActor
  private func play(from position: Double, retryKind: StreamDiagnostic.RetryKind?, keepPaused: Bool) async throws {
    try Task.checkCancellation()
    #if os(iOS)
    advancingPolls = 0
    #endif
    playbackAttempt += 1
    #if os(iOS)
    attemptKind = retryKind
    retryPaused = keepPaused
    #endif
    if let retryKind, playbackAttempt > 1 { reportPlayback(.retry, position: position, retryKind: retryKind) }
    // Manual retry may happen while waiting for either the address or the first frame.
    elapsed = position
    grantStarted = Date()
    #if os(iOS)
    if ownsDock { dock?.requestedSeconds = position }
    #endif
    #if os(iOS) && DEBUG && targetEnvironment(simulator)
    if retryKind == .manual, ProcessInfo.processInfo.arguments.contains("-disconnectDuringReconnect") {
      simulateAudioDisconnect()
    }
    #endif
    #if os(iOS)
    guard dockRequestID == nil || ownsDock, account.permits(work),
          !account.requiresParentPIN || phase != .background else { throw CancellationError() }
    #elseif os(macOS)
    guard account.permits(work) else { throw CancellationError() }
    #endif
    let grantedItem = try await service.directItem(choice.key, viewer: viewer,
      playbackSessionId: playbackSessionId, attempt: playbackAttempt)
    #if os(macOS)
    MacDownloads.shared.pause()
    let owner = viewer.member?.id ?? (viewer.role == "admin" ? "admin" : "")
    let stream = try await MacPlayback.open(grantedItem, cacheIdentity: owner.isEmpty ? nil :
      [service.origin.absoluteString, viewer.role, owner, choice.key])
    defer { stream?.close() }
    let item = stream?.item ?? grantedItem
    #else
    let item = grantedItem
    #endif
    grantStarted = nil
    try Task.checkCancellation()
    #if os(iOS)
    guard dockRequestID == nil || ownsDock, account.permits(work),
          !account.requiresParentPIN || phase != .background else { throw CancellationError() }
    #elseif os(macOS)
    guard account.permits(work) else { throw CancellationError() }
    #endif
    #if os(iOS)
    item.preferredForwardBufferDuration = 180
    #endif
    let player = AVPlayer(playerItem: item)
    #if os(macOS) || os(iOS)
    if account.requiresParentPIN { player.allowsExternalPlayback = false }
    #endif
    #if os(iOS)
    // Stop private video at the system background transition even if SwiftUI
    // has not yet delivered its phase change and detached the item.
    if account.requiresParentPIN { player.audiovisualBackgroundPlaybackPolicy = .pauses }
    let preferredRate = playbackSpeed.wrappedValue
    if preferredRate <= 2 { PlaybackSpeed.apply(preferredRate, to: player) }
    // Install the text sink before the first seek can consume a long cue.
    subtitles.attach(item)
    #endif
    engine = player
    reportPlayback(.loadstart, position: position)
    let loadingSince = ContinuousClock.now
    // Slow metadata and initial seeks can precede the player's waiting state.
    let startup = Task { @MainActor in
      try await Task.sleep(for: .milliseconds(800))
      guard engine === player, !ready, player.timeControlStatus != .playing else { return }
      waiting = position > 0 ? "正在载入 " + playbackPosition(position) : "正在载入影片…"
      try await Task.sleep(for: .milliseconds(7200))
      #if os(iOS)
      while engine === player, !ready, player.timeControlStatus != .playing {
        bufferSeconds = Int(loadingSince.duration(to: .now).components.seconds)
        waiting = position > 0 ? "载入较慢，正在定位到 " + playbackPosition(position) : "缓冲较慢，正在等待数据…"
        try await Task.sleep(for: .seconds(1))
      }
      #else
      guard position > 0, engine === player, !ready, player.timeControlStatus != .playing else { return }
      waiting = "载入较慢，正在定位到 " + playbackPosition(position)
      #endif
    }
    defer { startup.cancel() }
    #if os(macOS) || os(iOS)
    await account.restoreSubtitle(player, choice: choice, source: service)
    try Task.checkCancellation()
    #endif
    var needsReadyItem = position > 0
    #if os(iOS)
    // At zero there is no initial seek and a paused player has no advancing
    // clock to trigger the buffering watchdog. Bound replacement loading here.
    needsReadyItem = needsReadyItem || preferredRate > 2 || keepPaused || (ownsDock && dock?.pausePending == true) || display.pausedByViewer || display.audioPause != nil
    #endif
    if needsReadyItem {
      // Fast-forward capability is reliable only after the new item becomes ready.
      let deadline = ContinuousClock.now + .seconds(15)
      while item.status == .unknown && ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(50))
      }
      if item.status == .unknown { throw PlaybackIssue.loadTimeout }
      guard item.status == .readyToPlay else { throw PlaybackIssue.failed }
    }
    #if os(iOS)
    if preferredRate > 2 {
      var supported = item.canPlayFastForward
      #if DEBUG && targetEnvironment(simulator)
      if Self.limitFirstRestore {
        Self.limitFirstRestore = false
        supported = false
      }
      #endif
      PlaybackSpeed.apply(supported ? preferredRate : 2, to: player)
    }
    #endif
    if position > 0 {
      let outside = position >= item.duration.seconds
      #if os(iOS)
      if outside {
        recordEpisodeDuration(item)
        throw PlaybackIssue.positionUnavailable
      }
      #else
      if outside && retryKind == .automatic { throw PlaybackIssue.failed }
      #endif
      let target = CMTime(seconds: outside ? 0 : position, preferredTimescale: 600)
      var deadline = loadingSince + .seconds(30)
      #if os(iOS)
      // Resume and reconnect share the same range deadline. A successful
      // seek can leave just a placeholder while AVPlayer advances its clock.
      deadline = min(deadline, ContinuousClock.now + .seconds(15))
      #endif
      try await seek(player, to: target, until: deadline)
      #if os(iOS)
      while !player.hasBufferedMedia(at: position) {
        guard item.status != .failed, player.status != .failed else { throw PlaybackIssue.failed }
        guard ContinuousClock.now < deadline else { throw PlaybackIssue.seekTimeout }
        try await Task.sleep(for: .milliseconds(100))
      }
      #endif
    }
    try Task.checkCancellation()
    #if os(iOS)
    try await audioLanguage?.restore(on: player, until: loadingSince + .seconds(15))
    try Task.checkCancellation()
    // Allow a growing contiguous range to build up on first open only.
    // Paused AVPlayer items may stop fetching, so release on lack of progress.
    if playbackAttempt == 1 && !keepPaused {
      let deadline = min(loadingSince + .seconds(15), ContinuousClock.now + .seconds(12))
      var lastGrowth = ContinuousClock.now
      var previous = 0.0
      while ContinuousClock.now < deadline, engine === player, player.currentItem === item,
            player.timeControlStatus == .paused, !backgrounded, !display.pausedByViewer,
            display.audioPause == nil, dock?.pausePending != true, dockRequestID == nil || ownsDock {
        guard item.status != .failed, player.status != .failed else { throw PlaybackIssue.failed }
        let end = StreamDiagnostic.contiguousEnd(at: position, ranges: item.loadedTimeRanges.map(\.timeRangeValue)) ?? position
        let ahead = end - position
        if ahead >= previous + 0.25 {
          previous = ahead
          lastGrowth = .now
        }
        if ahead >= 60 || end >= item.duration.seconds - 0.1 ||
           ContinuousClock.now >= lastGrowth + .seconds(2) { break }
        try await Task.sleep(for: .milliseconds(200))
      }
      try Task.checkCancellation()
    }
    if let stop = pendingChapterStop {
      pendingChapterStop = nil
      if stop.contains(position), stop.upperBound < item.duration.seconds {
        display.stopAtChapter(stop, player: player)
      }
    }
    guard dockRequestID == nil || ownsDock else { throw CancellationError() }
    if backgrounded { display.audioPause = display.audioPause ?? .backgrounded }
    if !keepPaused && !display.pausedByViewer && display.audioPause == nil {
      if ownsDock, let dock { dock.startWhenPrepared(player) }
      else { player.play() }
    }
    #elseif os(macOS)
    if let stream, retryKind == nil {
      try await stream.prepare(at: position, since: loadingSince)
      try Task.checkCancellation()
      guard account.permits(work), engine === player else { throw CancellationError() }
    }
    player.play()
    #else
    player.play()
    #endif
    // Positioning and initial buffering share one budget until playback starts.
    var stalled = loadingSince
    #if os(macOS)
    if stream != nil { stalled = .now }
    #endif
    // AVPlayer can finish seeking before it has media to start at the target.
    var started = false
    var reportedStall = false
    #if os(iOS) && DEBUG && targetEnvironment(simulator)
    var simulatePausedEnd = ProcessInfo.processInfo.arguments.contains("-lateEndWhilePaused")
    var simulateRewindEnd = ProcessInfo.processInfo.arguments.contains("-lateEndAfterRewind")
    var simulateDelayedEnd = ProcessInfo.processInfo.arguments.contains("-delayedEndDuringSeek")
    #endif
    while true {
      try await Task.sleep(for: .seconds(1))
      if item.status == .failed || player.status == .failed { throw PlaybackIssue.failed }
      #if os(iOS) && DEBUG && targetEnvironment(simulator)
      if retryKind == .automatic, bufferSeconds >= 10,
         ProcessInfo.processInfo.arguments.contains("-failReplacementMedia") {
        throw PlaybackIssue.failed
      }
      if simulatePausedEnd, jumpTarget == nil, player.timeControlStatus == .paused,
         (0.05...0.2).contains(item.duration.seconds - player.currentTime().seconds) {
        simulatePausedEnd = false
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
      }
      if simulateRewindEnd, jumpOrigin >= 4, jumpTarget == nil, player.timeControlStatus == .playing,
         player.currentTime().seconds < jumpOrigin {
        simulateRewindEnd = false
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
      }
      if simulateDelayedEnd, jumpTarget != nil, bufferSeconds >= 8 {
        simulateDelayedEnd = false
        NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
      }
      if retryKind == nil, jumpTarget == 0, ProcessInfo.processInfo.arguments.contains("-stallZeroSeek") {
        throw PlaybackIssue.seekTimeout
      }
      if retryKind == nil, jumpTarget != nil, bufferSeconds >= 9, player.timeControlStatus == .paused,
         ProcessInfo.processInfo.arguments.contains("-expirePausedSeek") {
        throw PlaybackIssue.expiredAddress
      }
      if retryKind == nil, display.chapterStop != nil, player.timeControlStatus == .playing,
         ProcessInfo.processInfo.arguments.contains("-expireDuringChapterStop") {
        throw PlaybackIssue.expiredAddress
      }
      #endif
      // AVPlayer can report playing while a new range is still blocked.
      let clock = player.currentTime()
      let current = clock.seconds
      var frozen = player.timeControlStatus == .playing && current == (jumpTarget ?? elapsed)
      #if os(iOS)
      if let target = jumpTarget, player.timeControlStatus == .playing,
         !confirmedAdvance(player, from: target, through: clock) { frozen = true }
      // A system transport can change intent without a playbackIntent notification.
      if jumpTarget != nil { jumpPaused = player.timeControlStatus == .paused }
      finishPausedJump(player)
      let pausedSeek = player.timeControlStatus == .paused && jumpTarget != nil
      #else
      let pausedSeek = false
      #endif
      if player.timeControlStatus == .waitingToPlayAtSpecifiedRate || frozen || pausedSeek {
        // A paused player may never report a rejected range as a failed item.
        // Count from the latest jump even if the viewer resumes during the wait.
        let delay = max(stalled, jumpStarted).duration(to: .now)
        if delay >= .seconds(2), !reportedStall {
          reportedStall = true
          reportPlayback(.stalled, position: jumpTarget ?? current)
        }
        let target = jumpTarget ?? (!started && position > 0 ? position : nil)
        // A stalled interactive seek can leave the player clock running without
        // frames. Refresh once before the full startup recovery budget expires.
        if jumpTarget != nil && delay >= .seconds(15) { throw PlaybackIssue.seekTimeout }
        if !pausedSeek && delay > .seconds(30) {
          if target != nil { throw PlaybackIssue.seekTimeout }
          if started { throw PlaybackIssue.bufferTimeout }
          throw PlaybackIssue.loadTimeout
        }
        if delay > .seconds(8) {
          bufferSeconds = Int(delay.components.seconds)
          waiting = target.map { "载入较慢，正在定位到 " + playbackPosition($0) } ?? "缓冲较慢，正在等待数据…"
        } else if delay > .seconds(1), ready {
          waiting = target.map { "正在定位到 " + playbackPosition($0) } ?? "正在缓冲…"
        }
      } else {
        if player.timeControlStatus == .playing {
          #if os(iOS)
          if advancingPolls < 30, current > elapsed, jumpTarget == nil { advancingPolls += 1 }
          // PiP or an external transport can resume without a tap in our controls.
          if pausedCheckpoint != nil { pausedCheckpoint = nil }
          if display.pausedByViewer { display.pausedByViewer = false }
          #endif
          if reportedStall || (!started && retryKind != nil) {
            reportPlayback(.recovered, position: current)
          } else if !started {
            reportPlayback(.playing, position: current)
          }
          reportedStall = false
          started = true
        }
        stalled = .now
        bufferSeconds = 0
        waiting = nil
      }
      #if os(iOS)
      if !ready, item.status == .readyToPlay {
        recordEpisodeDuration(item)
        // Only carry the original position across failed replacement attempts.
        fallbackOrigin = nil
      }
      #endif
      ready = item.status == .readyToPlay
      if ready && replacing != nil && !loadedVersion { loadedVersion = true }
      save(periodic: true)
    }
  }

  #if os(iOS)
  private func recordEpisodeDuration(_ item: AVPlayerItem) {
    let short = work.metadata?.catalogSection == "extras"
    guard short || (work.episodic && work.variants?.first(where: { $0.id == choice.key })?.mergedEpisodes.isEmpty == false) else { return }
    let duration = item.duration.seconds
    guard duration.isFinite, duration > 0 else { return }
    measuredDurations[choice.key] = duration
    if account.service === service { account.measureShort(work, key: choice.key, duration: duration) }
    shortRows = work.availableShorts(measuredDurations)
  }
  #endif

  private func stop() {
    // AVFoundation can change the reported item time during teardown, even
    // when paused. Capture the visible position before pausing or removing outputs.
    save()
    grantStarted = nil
    bufferSeconds = 0
    waiting = nil
    engine?.pause()
    #if os(iOS)
    if let stop = display.chapterStop {
      pendingChapterStop = stop
      display.cancelChapterStop()
    }
    // Only explicit menu choices update the preference, never a temporary rate cap.
    subtitles.attach(nil)
    #endif
    #if os(iOS)
    pausedCheckpoint = nil
    lastCheckpoint = nil
    account.finishProgressWrites()
    #endif
    jumpTarget = nil
    engine?.currentItem?.cancelPendingSeeks()
    engine?.currentItem?.asset.cancelLoading()
    engine?.replaceCurrentItem(with: nil)
    engine = nil
  }

  #if os(iOS)
  private func finishPausedJump(_ player: AVPlayer) {
    // Time entry temporarily pauses playback. The clock can reach the destination
    // before its bytes arrive, so retain the retry target through that gap.
    guard let target = jumpTarget, player.timeControlStatus == .paused,
          player.currentItem != nil else { return }
    #if DEBUG && targetEnvironment(simulator)
    if target == 0, ProcessInfo.processInfo.arguments.contains("-stallZeroSeek") { return }
    #endif
    let clock = player.currentTime()
    let current = clock.seconds
    // Playback can advance between the seek and a pause before the next poll.
    // Only trust an advanced clock within the same buffered range as the target.
    let landed = abs(current - target) < 0.05
    guard landed || plausibleAdvance(player, by: current - target),
          player.hasBufferedMedia(at: target, through: landed ? nil : clock) else { return }
    elapsed = landed ? target : current
    jumpTarget = nil
  }
  #endif

  private func confirmedAdvance(_ player: AVPlayer, from target: Double, through clock: CMTime) -> Bool {
    guard plausibleAdvance(player, by: clock.seconds - target) else { return false }
    #if os(iOS)
    // One buffered frame at the target cannot validate a clock beyond a gap.
    return player.hasBufferedMedia(at: target, through: clock)
    #else
    return true
    #endif
  }

  private func plausibleAdvance(_ player: AVPlayer, by delta: Double) -> Bool {
    // Allow fast playback after landing, while rejecting a stale pre-rewind clock.
    let window = Double(jumpStarted.duration(to: .now).components.seconds + 1)
    let rate = max(2, Double(player.rate), Double(player.defaultRate))
    return delta > 0 && delta <= window * rate + 1
  }

  private func save(periodic: Bool = false) {
    #if os(iOS)
    // Closing or switching titles still saves the final position. A replacement
    // of the same file owns its position as soon as the new request starts.
    if dockRequestID != nil, dock?.currentKey == choice.key, !ownsDock { return }
    #endif
    guard ready, let engine, let duration = engine.currentItem?.duration.seconds, duration.isFinite,
      duration > 0
    else { return }
    let clock = engine.currentTime()
    let current = clock.seconds
    #if os(iOS)
    if let saved = pausedCheckpoint, let item = saved.item, engine.currentItem === item,
       current == 0, jumpTarget == nil, engine.timeControlStatus == .paused { return }
    // Loading may finish after the single time-jump notification.
    finishPausedJump(engine)
    #endif
    if let target = jumpTarget, engine.timeControlStatus == .playing,
       confirmedAdvance(engine, from: target, through: clock) {
      jumpTarget = nil
    }
    let time = jumpTarget ?? current
    guard time.isFinite, time >= 0 else { return }
    #if os(iOS) || os(macOS)
    // AVKit's own scrubber bypasses manualJump. Discard an earlier saved point
    // only when an active session actually moves back into the first second.
    // During teardown AVPlayer may already report zero for a partially played item.
    if playbackTask?.isCancelled == false, time < 1, elapsed >= 1, jumpTarget == nil, !failed,
       engine.currentItem?.status == .readyToPlay, engine.timeControlStatus != .waitingToPlayAtSpecifiedRate,
       account.service === service, account.viewer != nil {
      account.removePosition(choice.key)
    }
    #endif
    elapsed = time
    // Only the end notification may clear the last resumable position.
    guard time < duration - 0.5 else { return }
    #if os(iOS)
    // Keep the UI clock live. Only coalesce uninterrupted playback within one chapter.
    let now = ContinuousClock.now
    if periodic, engine.timeControlStatus == .playing, jumpTarget == nil, duration - time > 3,
       let lastCheckpoint, lastCheckpoint.duration(to: now) < .seconds(3),
       let saved = account.recent.first, saved.id == choice.key, saved.line == choice.line,
       saved.duration == duration, time >= saved.seconds, time - saved.seconds < 3,
       work.shortEpisode(at: time, in: choice.key)?.start == work.shortEpisode(at: saved.seconds, in: choice.key)?.start {
      return
    }
    lastCheckpoint = time >= 1 ? now : nil
    #endif
    account.save(work, choice: choice, seconds: time, duration: duration, source: service, replacing: replacing?.checkpoint)
  }
}

extension View {
  func playbackCover<Content: View>(isPresented: Binding<Bool>, onDismiss: @escaping () -> Void,
    @ViewBuilder content: @escaping () -> Content) -> some View {
    #if os(macOS)
    sheet(isPresented: isPresented, onDismiss: onDismiss) {
      content().macPlaybackSize().onExitCommand { isPresented.wrappedValue = false }
    }
    #else
    fullScreenCover(isPresented: isPresented, onDismiss: onDismiss, content: content)
    #endif
  }
}
