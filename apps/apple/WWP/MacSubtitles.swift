#if os(macOS)
import AVKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class MacSubtitles: ObservableObject {
    @Published private(set) var name: String?
    @Published private(set) var enabled = false
    @Published private(set) var delay = 0
    @Published var failed = false
    private var track: SubtitleTrack?
    private var loading: Task<Void, Never>?
    private var player: AVPlayer?
    private var observer: Any?
    private let backdrop = NSView()
    private let label = NSTextField(wrappingLabelWithString: "")

    func attach(to overlay: NSView, player: AVPlayer) {
        detach()
        self.player = player
        label.translatesAutoresizingMaskIntoConstraints = false
        label.alignment = .center
        label.textColor = .white
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.70).cgColor
        backdrop.layer?.cornerRadius = 7
        label.isSelectable = false
        backdrop.isHidden = true
        overlay.addSubview(backdrop)
        backdrop.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor, constant: -5),
            backdrop.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            label.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, multiplier: 0.88),
            backdrop.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -72)
        ])
        render()
    }

    func detach() {
        if let observer { player?.removeTimeObserver(observer) }
        observer = nil
        player = nil
        label.removeFromSuperview()
        backdrop.removeFromSuperview()
    }

    private let store: UserDefaults
    private var key: String?
    private var restoring = false

    init(store: UserDefaults = .standard) { self.store = store }

    static func preferenceKey(_ film: Film) -> String { "mac.subtitles." + film.id }

    func remember(_ tracks: EmbeddedSubtitles, index: Int?) {
        guard let key else { return }
        restoring = false
        if let index {
            let option = tracks.options[index]
            store.set(["option": option.propertyList(), "language": option.extendedLanguageTag ?? "",
                       "forced": option.hasMediaCharacteristic(.containsOnlyForcedSubtitles)], forKey: key)
        } else {
            store.set(["off": true], forKey: key)
        }
    }

    func restore(on player: AVPlayer, item: AVPlayerItem) async {
        guard restoring, let key, let saved = store.dictionary(forKey: key) else { return }
        let tracks = await EmbeddedSubtitles.load(item)
        guard !Task.isCancelled, player.currentItem === item, self.key == key, restoring else { return }
        restoring = false
        if saved["off"] as? Bool == true {
            tracks?.select(nil, on: player)
        } else if let tracks, let value = saved["option"],
                  let option = tracks.group.mediaSelectionOption(withPropertyList: value),
                  let index = tracks.options.firstIndex(of: option),
                  saved["language"] as? String == (option.extendedLanguageTag ?? ""),
                  saved["forced"] as? Bool == option.hasMediaCharacteristic(.containsOnlyForcedSubtitles) {
            tracks.select(index, on: player)
        } else {
            store.removeObject(forKey: key)
            if track != nil { enabled = true; render() }
        }
    }

    func reset(for film: Film) {
        let file = film.file
        key = file == nil ? nil : Self.preferenceKey(film)
        restoring = key.flatMap { store.dictionary(forKey: $0) } != nil
        loading?.cancel()
        track = nil
        enabled = false
        name = nil
        failed = false
        delay = 0
        render()
        if let file { load(file, automatic: true) }
    }

    func stop() {
        loading?.cancel()
        loading = nil
        detach()
    }

    func load(_ url: URL, automatic: Bool = false) {
        loading?.cancel()
        loading = Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (URL, SubtitleTrack?)? in
                guard let file = automatic ? SubtitleTrack.adjacent(to: url) : url else { return nil }
                return (file, try? SubtitleTrack.read(file))
            }.value
            guard !Task.isCancelled, let (file, parsed) = result else { return }
            guard let parsed else { failed = true; return }
            if !automatic {
                restoring = false
                if let key { store.removeObject(forKey: key) }
            }
            track = parsed
            name = file.lastPathComponent
            delay = 0
            enabled = !automatic || key.flatMap { store.dictionary(forKey: $0) } == nil
            render()
        }
    }

    func choose() {
        let rate = player?.rate ?? 0
        player?.pause()
        defer { if rate > 0 { player?.rate = rate } }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "载入字幕"
        if panel.runModal() == .OK, let file = panel.url { load(file) }
    }

    func useEmbedded() {
        loading?.cancel()
        enabled = false
        render()
    }

    func cycle(_ tracks: EmbeddedSubtitles?, on player: AVPlayer,
               saveChoice: (EmbeddedSubtitles, Int?) -> Void) -> String {
        if enabled {
            toggle()
            if let tracks {
                tracks.select(nil, on: player)
                saveChoice(tracks, nil)
            }
            return "字幕已关闭"
        }
        if let tracks {
            // AVKit may synthesize forced-only variants of the full subtitle tracks.
            let full = tracks.options.indices.filter {
                !tracks.options[$0].hasMediaCharacteristic(.containsOnlyForcedSubtitles)
            }
            let choices = full.isEmpty ? Array(tracks.options.indices) : full
            let next = (tracks.current.flatMap { choices.firstIndex(of: $0) } ?? -1) + 1
            if choices.indices.contains(next) {
                let index = choices[next]
                useEmbedded()
                tracks.select(index, on: player)
                remember(tracks, index: index)
                saveChoice(tracks, index)
                return tracks.name(index)
            }
            tracks.select(nil, on: player)
            if name == nil {
                remember(tracks, index: nil)
                saveChoice(tracks, nil)
                return "字幕已关闭"
            }
        }
        guard name != nil else { return "没有可用字幕" }
        toggle()
        return "外挂字幕"
    }

    func toggle() {
        restoring = false
        enabled.toggle()
        if let key {
            if enabled { store.removeObject(forKey: key) }
            else { store.set(["off": true], forKey: key) }
        }
        render()
    }
    func shift(_ tenths: Int) { delay = tenths; render() }

    private func render() {
        guard let player else { return }
        if enabled && observer == nil {
            observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) {
                [weak self] _ in MainActor.assumeIsolated { self?.updateText() }
            }
        } else if !enabled, let observer {
            player.removeTimeObserver(observer)
            self.observer = nil
        }
        updateText()
    }

    private func updateText() {
        guard let player, let overlay = backdrop.superview else { return }
        let text = enabled ? track?.text(at: player.currentTime().seconds - Double(delay) / 10) ?? "" : ""
        let size = min(40, max(18, (overlay.bounds.width / 39).rounded()))
        if label.font?.pointSize != size { label.font = .systemFont(ofSize: size, weight: .semibold) }
        if label.stringValue != text { label.stringValue = text }
        backdrop.isHidden = text.isEmpty
    }
}

struct SubtitleMenu: View {
    let player: AVPlayer
    let sampleID: String?
    @EnvironmentObject private var captions: MacSubtitles
    var body: some View {
        SubtitlePicker(player: player, external: captions.enabled, delay: captions.delay, useEmbedded: captions.useEmbedded,
                       didChoose: captions.remember) {
            if let sampleID, let url = Bundle.main.url(forResource: sampleID, withExtension: "srt") {
                Button("样片双语字幕") { captions.load(url) }
            }
            Button("载入外挂字幕…") { captions.choose() }
            if let name = captions.name {
                Divider()
                Text(name)
                Button(captions.enabled ? "关闭外挂字幕" : "显示外挂字幕") { captions.toggle() }
                if captions.enabled {
                    Divider()
                    Text(String(format: "字幕偏移 %+.1f 秒", Double(captions.delay) / 10))
                    Button("提前 0.5 秒") { captions.shift(captions.delay - 5) }
                    Button("延后 0.5 秒") { captions.shift(captions.delay + 5) }
                    Button("恢复原时间") { captions.shift(0) }
                }
            }
        } label: { selected in
            Image(systemName: captions.enabled || selected != nil ? "captions.bubble.fill" : "captions.bubble").frame(width: 36, height: 36)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("字幕").help("切换字幕（S） · 外挂 SRT / WebVTT 提前或延后（Z / X）")
        .alert("无法读取字幕", isPresented: $captions.failed) {
            Button("好", role: .cancel) {}
        } message: { Text("请检查文件是否可读，使用 UTF-8 或带字节序标记的 UTF-16 编码，以及正确的 SRT 或 WebVTT 时间轴。") }
    }
}
#endif
