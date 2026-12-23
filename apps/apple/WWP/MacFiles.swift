#if os(macOS)
  import AVFoundation
  import CryptoKit
  import SwiftUI
  import UniformTypeIdentifiers

  extension Film {
    var folderLabel: String? {
      guard let folder = file?.deletingLastPathComponent() else { return nil }
      return folder.lastPathComponent
    }

    func matchesLibrarySearch(_ terms: [String]) -> Bool {
      guard !terms.isEmpty else { return true }
      var text = title + " " + subtitle
      if let folder = file?.deletingLastPathComponent() {
        text += " " + folder.deletingLastPathComponent().lastPathComponent + " " + folder.lastPathComponent
      }
      return terms.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }
  }

  struct LocalFile: Codable, Identifiable {
    let url: URL
    let duration: Double
    let resolution: String
    var id: String {
      SHA256.hash(data: Data(url.path.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    var film: Film {
      Film(
        id: id, title: url.deletingPathExtension().lastPathComponent,
        subtitle: [url.pathExtension.uppercased(), resolution, History.clock(duration)].joined(
          separator: "  ·  "),
        synopsis: url.deletingLastPathComponent().lastPathComponent, file: url, duration: duration)
    }

    static func inspect(_ url: URL) async throws -> LocalFile {
      guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
      let asset = AVURLAsset(url: url)
      let time = try await asset.load(.duration).seconds
      guard time.isFinite, time > 0, try await asset.load(.isPlayable),
        let video = try await asset.loadTracks(withMediaType: .video).first
      else {
        throw CocoaError(.fileReadCorruptFile)
      }
      let size = try await video.load(.naturalSize).applying(video.load(.preferredTransform))
      return LocalFile(
        url: url, duration: time, resolution: "\(Int(abs(size.width))) × \(Int(abs(size.height)))")
    }
  }

  @MainActor
  final class MacFiles: ObservableObject {
    private let store: UserDefaults
    @Published private(set) var files: [LocalFile]
    @Published private(set) var favorites: Set<String>
    @Published private(set) var progress: String?
    var importing: Bool { progress != nil }
    @Published var issue: String?

    init(store: UserDefaults = .standard) {
      self.store = store
      files =
        (try? JSONDecoder().decode(
          [LocalFile].self, from: store.data(forKey: "mac.library") ?? Data())) ?? []
      favorites = Set(store.stringArray(forKey: "mac.favorites") ?? [])
    }

    func toggle(_ film: Film) {
      if !favorites.insert(film.id).inserted { favorites.remove(film.id) }
      store.set(Array(favorites), forKey: "mac.favorites")
    }

    func remove(_ film: Film, history: History) {
      guard film.file != nil, files.contains(where: { $0.id == film.id }) else { return }
      history.forget(film)
      store.removeObject(forKey: MacSubtitles.preferenceKey(film))
      history.setBookmarks([], for: film)
      files.removeAll { $0.id == film.id }
      if favorites.contains(film.id) { toggle(film) }
      persist()
    }

    func relink(_ film: Film, to url: URL, history: History) async -> Film? {
      guard !importing, film.file != nil, url.isFileURL else { return nil }
      progress = "正在检查新位置…"
      issue = nil
      defer { progress = nil }
      let replacement: LocalFile
      do {
        replacement = try await LocalFile.inspect(url.standardizedFileURL)
      } catch {
        if !Task.isCancelled { issue = "无法播放所选文件，已保留原来的位置和观看记录。" }
        return nil
      }
      guard !Task.isCancelled, let index = files.firstIndex(where: { $0.id == film.id }) else { return nil }
      let next = replacement.film
      if next.id != film.id && files.contains(where: { $0.id == next.id }) {
        issue = "所选文件已在片库中，请选择其他文件。两部影片的记录均已保留。"
        return nil
      }
      guard history.seconds(film) < replacement.duration - 0.5 || history.seconds(film) == 0 else {
        issue = "所选影片短于原续播位置，请检查是否选中了同一部影片。"
        return nil
      }
      if let last = history.bookmarks(film).last, Double(last) >= replacement.duration {
        issue = "所选影片短于已有书签位置，请检查是否选中了同一部影片。"
        return nil
      }
      files[index] = replacement
      if favorites.remove(film.id) != nil {
        favorites.insert(next.id)
        store.set(Array(favorites), forKey: "mac.favorites")
      }
      if next.id != film.id {
        let old = MacSubtitles.preferenceKey(film)
        store.set(store.dictionary(forKey: old), forKey: MacSubtitles.preferenceKey(next))
        store.removeObject(forKey: old)
      }
      history.relink(film, to: next)
      persist()
      return next
    }

    private func persist() {
      if let data = try? JSONEncoder().encode(files) { store.set(data, forKey: "mac.library") }
    }

    private struct Scan {
      var urls = [URL]()
      var failed = [String]()
    }

    // Keep filesystem enumeration off the main actor, including on mounted shares.
    private nonisolated static func scan(_ roots: [URL]) async -> Scan {
      var result = Scan()
      var seen = Set<String>()
      var visited = Set<String>()
      func append(_ url: URL) {
        let path = url.standardizedFileURL
        if seen.insert(path.path).inserted { result.urls.append(path) }
      }
      let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey]
      func visit(_ folder: URL) {
        guard !Task.isCancelled, visited.insert(folder.standardizedFileURL.path).inserted else { return }
        do {
          let entries = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
          for child in entries.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
            if Task.isCancelled { return }
            do {
              let info = try child.resourceValues(forKeys: keys)
              if info.isSymbolicLink == true || info.isPackage == true { continue }
              if info.isDirectory == true {
                visit(child)
              } else if info.isRegularFile == true,
                UTType(filenameExtension: child.pathExtension)?.conforms(to: .movie) == true {
                append(child)
              }
            } catch { result.failed.append(child.lastPathComponent) }
          }
        } catch { result.failed.append(folder.lastPathComponent) }
      }
      for root in roots where root.isFileURL {
        if Task.isCancelled { break }
        do {
          if try root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            visit(root)
          } else { append(root) }
        } catch { result.failed.append(root.lastPathComponent) }
      }
      return result
    }

    func add(_ urls: [URL]) async -> Film? {
      guard !importing else { return nil }
      progress = "正在查找影片…"
      issue = nil
      defer { progress = nil }
      let scan = await Self.scan(urls)
      var failed = scan.failed
      var added = [LocalFile]()
      for (index, url) in scan.urls.enumerated() {
        guard !Task.isCancelled else { return nil }
        progress = "正在读取影片  \(index + 1) / \(scan.urls.count)"
        do {
          added.append(try await LocalFile.inspect(url))
        } catch { failed.append(url.lastPathComponent) }
      }
      guard !Task.isCancelled else { return nil }
      if !failed.isEmpty {
        issue = "有 \(failed.count) 项无法读取或不支持播放。\n" + failed.prefix(5).joined(separator: "、")
      } else if added.isEmpty {
        issue = "没有找到影片，请选择包含视频文件的文件夹。"
      }
      guard let first = added.first else { return nil }
      let ids = Set(added.map(\.id))
      files = added + files.filter { !ids.contains($0.id) }
      persist()
      return first.film
    }
  }

  struct LocalArtwork: View {
    let film: Film
    @State private var frame: NSImage?
    private static let cache: NSCache<NSString, NSImage> = {
      let cache = NSCache<NSString, NSImage>()
      cache.totalCostLimit = 48 * 1024 * 1024
      return cache
    }()

    var body: some View {
      Group {
        if film.file == nil {
          Image(film.id).resizable().scaledToFill()
        } else if let frame {
          Image(nsImage: frame).resizable().scaledToFill()
        } else {
          LinearGradient(
            colors: [.teal.opacity(0.6), .indigo.opacity(0.35)], startPoint: .top,
            endPoint: .bottomTrailing
          )
          .overlay { Image(systemName: "film").font(.largeTitle) }
        }
      }
      .task(id: film.id) {
        frame = nil
        guard let url = film.file else { return }
        let key = film.id as NSString
        if let cached = Self.cache.object(forKey: key) {
          frame = cached
          return
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 720)
        let time = CMTime(seconds: min(90, film.duration * 0.25), preferredTimescale: 600)
        guard let result = try? await generator.image(at: time), !Task.isCancelled else { return }
        let image = NSImage(cgImage: result.image, size: .zero)
        Self.cache.setObject(
          image, forKey: key, cost: result.image.bytesPerRow * result.image.height)
        frame = image
      }
    }
  }
#endif
