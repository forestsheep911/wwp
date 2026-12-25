#if os(macOS)
import AVKit
import SwiftUI

extension AVPlayerItem {
    // A notification posted before a rewind can arrive after the same item
    // has already resumed elsewhere. Keep AVKit's signal for unknown durations.
    @MainActor var atFileEnd: Bool {
        let end = duration.seconds
        return !end.isFinite || end <= 0 || currentTime().seconds >= end - 0.25
    }
}

extension History {
    func bookmarkedFilms(_ films: [Film], matching terms: [String]) -> [Film] {
        films.filter { $0.matchesLibrarySearch(terms) && !bookmarks($0).isEmpty }
    }
}

@MainActor
final class MacQueue: ObservableObject, Identifiable {
    enum Start { case resume, beginning, bookmark(Int) }
    private let initialStart: Start
    @Published private(set) var invalidBookmark = false
    let id = UUID()
    let films: [Film]
    let player = AVPlayer()
    let history: History
    @Published private(set) var index: Int
    @Published private(set) var failed = false
    @Published var automatic = false {
        didSet { if automatic { repeatFile = false } }
    }
    @Published private(set) var repeatFile = false

    var repeatBinding: Binding<Bool>? {
        guard ready, !failed, !automatic else { return nil }
        return Binding(get: { self.repeatFile }, set: { if $0 != self.repeatFile { self.toggleRepeat() } })
    }

    func toggleRepeat() {
        guard ready, !failed, !automatic else { return }
        repeatFile.toggle()
    }
    @Published private(set) var ready = false
    private var loading: Task<Void, Never>?
    private var finished: NSObjectProtocol?
    private weak var captions: MacSubtitles?

    var film: Film { films[index] }
    var hasNext: Bool { index + 1 < films.count }

    init(_ films: [Film], starting selected: Film, history: History, from start: Start = .resume) {
        initialStart = start
        // History updates can reorder the recent list while playback is in progress.
        let group = films.filter { ($0.file == nil) == (selected.file == nil) }
        let position = group.firstIndex { $0.id == selected.id }
        self.films = position == nil ? [selected] : group
        index = position ?? 0
        self.history = history
    }

    func start(captions: MacSubtitles) {
        self.captions = captions
        select(index, from: initialStart)
    }

    func select(_ target: Int, from start: Start = .resume) {
        guard films.indices.contains(target) else { return }
        stop()
        index = target
        invalidBookmark = false
        failed = false
        captions?.reset(for: film)
        guard let url = film.mediaURL, url.isFileURL else { failed = true; return }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        finished = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main
        ) { [weak self, weak item] _ in
            MainActor.assumeIsolated {
                guard let self, let item, self.player.currentItem === item, item.atFileEnd else { return }
                self.history.forget(self.film)
                if self.repeatFile && self.ready && !self.failed && !self.automatic {
                    self.player.jumpToTime(0)
                    self.player.play()
                } else if self.automatic && self.hasNext { self.select(self.index + 1) }
            }
        }
        let resume = history.seconds(film)
        loading = Task { [weak self] in
            do {
                let duration = try await item.asset.load(.duration).seconds
                guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
                guard !Task.isCancelled, self?.player.currentItem === item else { return }
                let seconds: Double
                switch start {
                case .beginning: seconds = 0
                case .resume: seconds = resume < duration - 0.5 ? resume : 0
                case .bookmark(let mark):
                    guard let self, self.history.bookmarks(self.film).contains(mark),
                          mark >= 0, Double(mark) < duration else {
                        self?.invalidBookmark = true
                        self?.failed = true
                        return
                    }
                    seconds = Double(mark)
                }
                if seconds > 0 {
                    guard await item.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                                          toleranceBefore: .zero, toleranceAfter: .zero)
                    else { throw CocoaError(.fileReadUnknown) }
                }
                guard !Task.isCancelled, let self, self.player.currentItem === item else { return }
                await self.captions?.restore(on: self.player, item: item)
                guard !Task.isCancelled, self.player.currentItem === item else { return }
                self.ready = true
                self.player.play()
            } catch {
                guard !Task.isCancelled, let self, self.player.currentItem === item else { return }
                self.failed = true
            }
        }
    }

    func save() {
        guard let item = player.currentItem else { return }
        if item.status == .failed { failed = true; return }
        guard ready, item.status == .readyToPlay else { return }
        history.save(film, time: player.currentTime().seconds, duration: item.duration.seconds)
    }

    func stop() {
        repeatFile = false
        loading?.cancel()
        loading = nil
        if let finished { NotificationCenter.default.removeObserver(finished) }
        finished = nil
        player.pause()
        save()
        ready = false
        player.replaceCurrentItem(with: nil)
    }

    @discardableResult
    func addBookmark() -> String {
        let time = player.currentTime().seconds
        guard ready, let item = player.currentItem, item.status == .readyToPlay,
              time.isFinite, time >= 0, time < item.duration.seconds else { return "当前无法添加书签" }
        let second = Int(time)
        let times = history.bookmarks(film)
        if times.contains(second) { return "已有书签 · " + History.clock(time) }
        history.setBookmarks((times + [second]).sorted(), for: film)
        return "已添加书签 · " + History.clock(time)
    }

    func goToBookmark(_ second: Int) -> String? {
        guard ready, !failed, history.bookmarks(film).contains(second),
              let duration = player.currentItem?.duration.seconds, Double(second) < duration,
              let target = PlaybackKeys.seek(player, to: Double(second)) else { return nil }
        return "书签 · " + History.clock(target)
    }

    func shortcut(_ event: NSEvent) -> String? {
        guard !event.isARepeat, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else { return nil }
        let target: Int
        // Some input sources translate punctuation before the local event monitor runs.
        let key = event.charactersIgnoringModifiers?.lowercased()
        let punctuation = [",", ".", "，", "。"]
        if punctuation.contains(key ?? "") || event.keyCode == 43 || event.keyCode == 47 {
            let forward = punctuation.contains(key ?? "") ? (key == "." || key == "。") : event.keyCode == 47
            let time = player.currentTime().seconds
            let times = history.bookmarks(film)
            let mark = forward ? times.first { Double($0) > time } : times.last { Double($0 + 1) <= time }
            guard let mark else { return forward ? "没有下一个书签" : "没有上一个书签" }
            return goToBookmark(mark)
        }
        switch key {
        case "b": return addBookmark()
        case "n": target = index + 1
        case "p": target = index - 1
        default: return nil
        }
        guard films.indices.contains(target) else { return target < 0 ? "已是第一部" : "已是最后一部" }
        select(target)
        return film.title
    }
}

struct MacQueuePlayer: View {
    @ObservedObject var queue: MacQueue
    var locate: ((Film) -> Void)? = nil
    @EnvironmentObject private var captions: MacSubtitles
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.black
            CinemaVideo(player: queue.player, queue: queue)
            if queue.failed {
                ContentUnavailableView {
                    Label("无法播放这部影片", systemImage: "film")
                } description: {
                    if queue.invalidBookmark {
                        Text("这个书签已不可用。可以按原进度播放，再检查书签。")
                    } else if let file = queue.film.file {
                        Text("请连接原磁盘，或为「" + file.lastPathComponent + "」选择新位置。")
                            .lineLimit(3).truncationMode(.middle)
                    } else {
                        Text("请检查影片格式，也可以从播放列表选择其他影片。")
                    }
                } actions: {
                    Button(queue.invalidBookmark ? "按原进度播放" : "重新载入") { queue.select(queue.index) }
                    if queue.film.file != nil, let locate {
                        Button("重新定位文件…") {
                            locate(queue.film)
                            dismiss()
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
            }
            MacPlaybackBar(title: queue.film.title, player: queue.player, queue: queue, repeatCurrent: queue.repeatBinding) { dismiss() }
        }
        .onAppear { queue.start(captions: captions) }
        .onChange(of: phase) { if phase != .active { queue.save() } }
        .onDisappear { queue.stop() }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                queue.save()
            }
        }
    }
}

struct BookmarkControls: View {
    @ObservedObject var queue: MacQueue
    @ObservedObject var history: History
    @Binding var showing: Bool
    @State private var message: String?
    @State private var resumeItem: AVPlayerItem?

    var body: some View {
        let film = queue.film
        let times = history.bookmarks(film)
        Button {
            message = nil
            resumeItem = queue.player.rate > 0 ? queue.player.currentItem : nil
            queue.player.pause()
            showing = true
        } label: {
            Image(systemName: times.isEmpty ? "bookmark" : "bookmark.fill")
                .foregroundStyle(times.isEmpty ? Color.white : .mint)
                .frame(width: 32, height: 36)
        }
        .disabled(!queue.ready || queue.failed)
        .accessibilityLabel("时间书签").help("时间书签 · 按 B 添加")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("时间书签").font(.headline)
                    Spacer()
                    Button("添加当前位置") { message = queue.addBookmark() }
                        .buttonStyle(.borderedProminent).tint(.mint).foregroundStyle(.black)
                }
                Text(message ?? "按 B 添加书签，按逗号或句号前后跳转")
                    .font(.caption).foregroundStyle(.secondary)
                if times.isEmpty {
                    Text("这部影片还没有书签").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 54)
                } else {
                    Divider()
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(times, id: \.self) { second in
                                let stamp = History.clock(Double(second))
                                HStack {
                                    Button {
                                        if queue.goToBookmark(second) != nil { showing = false }
                                        else { message = "无法跳转到这个书签" }
                                    } label: {
                                        HStack {
                                            Image(systemName: "bookmark.fill").foregroundStyle(.mint)
                                            Text(stamp).monospacedDigit()
                                            Spacer()
                                        }.padding(8).contentShape(Rectangle())
                                    }.accessibilityLabel("跳到 " + stamp)
                                    Button {
                                        history.setBookmarks(times.filter { $0 != second }, for: film)
                                        message = "已删除书签 · " + stamp
                                    } label: {
                                        Image(systemName: "trash").frame(width: 30, height: 30)
                                    }.accessibilityLabel("删除书签 " + stamp).help("删除书签")
                                }
                            }
                        }
                    }.frame(height: min(234, CGFloat(times.count) * 39))
                }
            }.padding(16).frame(width: 310)
                .background(Color.black.opacity(0.55)).preferredColorScheme(.dark)
        }
        .onChange(of: showing) {
            guard !showing else { return }
            if let resumeItem, resumeItem === queue.player.currentItem { queue.player.play() }
            resumeItem = nil
        }
        .onChange(of: film.id) { showing = false }
    }
}

struct QueueControls: View {
    @ObservedObject var queue: MacQueue
    @Binding var showing: Bool

    var body: some View {
        Button { queue.select(queue.index - 1) } label: {
            Image(systemName: "backward.end.fill").frame(width: 28, height: 36)
        }.disabled(queue.index == 0).help("上一部 · P").accessibilityLabel("上一部")
        Button { showing.toggle() } label: {
            Label("\(queue.index + 1)/\(queue.films.count)", systemImage: "list.bullet")
                .monospacedDigit().foregroundStyle(queue.automatic ? Color.mint : Color.white)
        }
        .accessibilityLabel("播放列表")
        .help("播放列表和自动连播")
        .popover(isPresented: $showing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("播放列表").font(.headline)
                    Spacer()
                    Toggle("自动连播", isOn: $queue.automatic).toggleStyle(.switch)
                }
                Divider()
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(queue.films.indices, id: \.self) { i in
                                let film = queue.films[i]
                                let current = i == queue.index
                                Button {
                                    showing = false
                                    if !current { queue.select(i) }
                                } label: {
                                    HStack(spacing: 10) {
                                        if current {
                                            Image(systemName: "play.fill").frame(width: 24)
                                        } else { Text("\(i + 1)").frame(width: 24) }
                                        Text(film.title).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        Text((queue.history.seconds(film) > 0 ? "已看 " : "") + queue.history.caption(film)).font(.caption.monospacedDigit())
                                    }
                                    .foregroundStyle(current ? Color.mint : Color.primary)
                                    .padding(10).contentShape(Rectangle())
                                    .background(current ? Color.mint.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain).id(i).help(film.title)
                            }
                        }
                    }
                    .frame(height: min(270, CGFloat(queue.films.count) * 42))
                    .onAppear { reader.scrollTo(queue.index, anchor: .center) }
                }
                Text("P 上一部   ·   N 下一部   ·   仅本次播放").font(.caption).foregroundStyle(.secondary)
            }.padding(16).frame(width: 362).preferredColorScheme(.dark)
        }
        Button { queue.select(queue.index + 1) } label: {
            Image(systemName: "forward.end.fill").frame(width: 28, height: 36)
        }.disabled(!queue.hasNext).help("下一部 · N").accessibilityLabel("下一部")
    }
}
#endif
