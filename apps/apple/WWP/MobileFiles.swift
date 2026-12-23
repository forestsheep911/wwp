#if os(iOS)
import AVFoundation
import CryptoKit
import SwiftUI

// The Files provider grants access only for the lifetime of this import or playback.
final class MovieAccess: Identifiable {
    let film: Film
    var id: String { film.id }
    private let scopedURL: URL?

    init(_ film: Film, url: URL? = nil) {
        var playable = film
        playable.file = url
        self.film = playable
        scopedURL = url?.startAccessingSecurityScopedResource() == true ? url : nil
    }

    deinit { scopedURL?.stopAccessingSecurityScopedResource() }
}

@MainActor
final class MobileFiles: ObservableObject {
    private struct Entry: Codable {
        let id: String
        let name: String
        let format: String
        let duration: Double
        let bookmark: Data
        var subtitleChoice: SubtitleChoice?

        var film: Film {
            Film(id: id, title: name, subtitle: format + "  ·  " + History.clock(duration),
                 synopsis: "来自「文件」 · " + format, duration: duration)
        }
    }

    private static let testing = ProcessInfo.processInfo.arguments.contains("-uiTests")
    private static let directory = URL.applicationSupportDirectory
        .appending(path: testing ? "TestMovies" : "LocalMovies", directoryHint: .isDirectory)
    private static let index = directory.appending(path: "movies.json")
    private static func artwork(_ id: String) -> URL {
        URL.cachesDirectory.appending(path: id + ".jpg")
    }

    private let store = testing ? UserDefaults(suiteName: "wwp.uiTests")! : .standard
    @Published private(set) var favorites = Set<String>()

    func toggleFavorite(_ film: Film) {
        if !favorites.insert(film.id).inserted { favorites.remove(film.id) }
        store.set(Array(favorites), forKey: "local.favorites")
    }

    @Published private var entries: [Entry] = []
    @Published var issue: String?
    @Published private(set) var importing = false
    private var writable = true
    var films: [Film] { entries.map(\.film) }

    init() {
        if Self.testing && ProcessInfo.processInfo.arguments.contains("-resetTestHistory") {
            try? FileManager.default.removeItem(at: Self.index)
            store.removeObject(forKey: "local.favorites")
        }
        favorites = Set(store.stringArray(forKey: "local.favorites") ?? [])
        do {
            entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: Self.index))
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            writable = false
            issue = "无法读取本地片库，本次不会覆盖已有记录。"
        }
    }

    private func commit(_ updated: [Entry]) throws {
        guard writable else { throw CocoaError(.fileWriteNoPermission) }
        try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: Self.index, options: .atomic)
        entries = updated
    }

    func add(_ url: URL) async {
        guard !importing, url.isFileURL else { return }
        importing = true
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
            importing = false
        }
        do {
            let asset = AVURLAsset(url: url)
            let seconds = try await asset.load(.duration).seconds
            guard seconds.isFinite, seconds > 0, try await asset.load(.isPlayable),
                  try await !asset.loadTracks(withMediaType: .video).isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let id = "movie-" + SHA256.hash(data: Data(url.standardizedFileURL.path.utf8))
                .map { String(format: "%02x", $0) }.joined()
            let entry = Entry(id: id, name: url.deletingPathExtension().lastPathComponent,
                              format: url.pathExtension.uppercased(), duration: seconds,
                              bookmark: try url.bookmarkData(options: .minimalBookmark),
                              subtitleChoice: entries.first { $0.id == id }?.subtitleChoice)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 960, height: 960)
            let image = try? await generator.image(at: CMTime(seconds: min(5, seconds / 3), preferredTimescale: 600))
            try Task.checkCancellation()
            try commit([entry] + entries.filter { $0.id != id })
            if let image {
                try? UIImage(cgImage: image.image).jpegData(compressionQuality: 0.82)?
                    .write(to: Self.artwork(id), options: .atomic)
            }
        } catch {
            if !Task.isCancelled { issue = "无法添加影片，请检查文件访问权限、视频格式和可用空间。" }
        }
    }

    func rememberSubtitle(_ tracks: EmbeddedSubtitles, index: Int?, film: Film) {
        guard let row = entries.firstIndex(where: { $0.id == film.id }) else { return }
        var updated = entries
        updated[row].subtitleChoice = SubtitleChoice(asset: film.id, tracks: tracks, index: index)
        do { try commit(updated) }
        catch { issue = "无法保存字幕选择，本次播放仍可使用。" }
    }

    func restoreSubtitle(_ player: AVPlayer, film: Film) async {
        guard let saved = entries.first(where: { $0.id == film.id })?.subtitleChoice,
              saved.asset == film.id else { return }
        await saved.restore(on: player) {
            entries.first(where: { $0.id == film.id })?.subtitleChoice == saved
        }
    }

    func open(_ film: Film) -> MovieAccess? {
        guard let index = entries.firstIndex(where: { $0.id == film.id }) else {
            return Film.library.contains { $0.id == film.id } ? MovieAccess(film) : nil
        }
        do {
            let entry = entries[index]
            var stale = false
            let url = try URL(resolvingBookmarkData: entry.bookmark, options: .withoutUI,
                              relativeTo: nil, bookmarkDataIsStale: &stale)
            let access = MovieAccess(film, url: url)
            if stale, let data = try? url.bookmarkData(options: .minimalBookmark) {
                var updated = entries
                updated[index] = Entry(id: entry.id, name: entry.name, format: entry.format,
                                       duration: entry.duration, bookmark: data, subtitleChoice: entry.subtitleChoice)
                try? commit(updated)
            }
            return access
        } catch {
            return nil
        }
    }

    func remove(_ film: Film, history: History) -> Bool {
        guard entries.contains(where: { $0.id == film.id }) else { return false }
        do {
            try commit(entries.filter { $0.id != film.id })
            if favorites.contains(film.id) { toggleFavorite(film) }
            history.forget(film)
            history.setBookmarks([], for: film)
            try? FileManager.default.removeItem(at: Self.artwork(film.id))
            return true
        } catch {
            issue = "无法保存更改，已保留原记录。"
            return false
        }
    }

    static func poster(_ id: String) async -> UIImage? {
        let file = artwork(id)
        return await Task.detached(priority: .utility) { UIImage(contentsOfFile: file.path) }.value
    }
}

struct MobileArtwork: View {
    let film: Film
    @State private var image: UIImage?

    var body: some View {
        Group {
            if !film.id.hasPrefix("movie-") {
                Image(film.id).resizable().scaledToFill()
            } else if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [.teal.opacity(0.5), .indigo.opacity(0.4)], startPoint: .top, endPoint: .bottom)
                    .overlay { Image(systemName: "film").font(.largeTitle) }
            }
        }
        .task(id: film.id) {
            image = nil
            guard film.id.hasPrefix("movie-") else { return }
            let poster = await MobileFiles.poster(film.id)
            if !Task.isCancelled { image = poster }
        }
    }
}
#endif
