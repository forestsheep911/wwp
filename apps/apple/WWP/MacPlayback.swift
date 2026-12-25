#if os(macOS)
  import AVFoundation
  import Foundation
  import UniformTypeIdentifiers
  // Keep AVFoundation's overlapping ranges separate from the read-ahead cursor.
  // Only the local, session-scoped helper is queried here.
  @MainActor
  private final class MacAssetFeed: NSObject, @preconcurrency AVAssetResourceLoaderDelegate {
    let endpoint: URL
    let total: Int64
    let session: URLSession
    private var pending: [ObjectIdentifier: Task<Void, Never>] = [:]
    private let cache = NSCache<NSNumber, NSData>()
    init(endpoint: URL, total: Int64) {
      self.endpoint = endpoint
      self.total = total
      let config = URLSessionConfiguration.ephemeral
      config.urlCache = nil
      config.timeoutIntervalForRequest = 45
      self.session = URLSession(configuration: config)
      super.init()
      cache.totalCostLimit = 16 * 1024 * 1024
    }
    func resourceLoader(
      _ loader: AVAssetResourceLoader,
      shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest
    ) -> Bool {
      if let info = request.contentInformationRequest {
        info.contentType = UTType.mpeg4Movie.identifier
        info.contentLength = total
        info.isByteRangeAccessSupported = true
        request.finishLoading()
        return true
      }
      guard let data = request.dataRequest else { return false }
      let id = ObjectIdentifier(request)
      pending[id] = Task { [weak self] in
        guard let self else { return }
        defer { pending[id] = nil }
        do {
          let end =
            data.requestsAllDataToEndOfResource
            ? total : min(total, data.requestedOffset + Int64(data.requestedLength))
          let unit: Int64 = 262144
          while data.currentOffset < end {
            try Task.checkCancellation()
            let pos = data.currentOffset
            let start = pos / unit * unit
            let stop = min(start + unit, total)
            let key = NSNumber(value: start)
            let bytes: Data
            if let cached = cache.object(forKey: key) {
              bytes = cached as Data
            } else {
              var query = URLRequest(url: endpoint)
              query.setValue("bytes=\(start)-\(stop-1)", forHTTPHeaderField: "Range")
              let (chunk, response) = try await session.data(for: query)
              try Task.checkCancellation()
              guard let http = response as? HTTPURLResponse, http.statusCode == 206,
                http.value(forHTTPHeaderField: "Content-Range")
                  == "bytes \(start)-\(stop-1)/\(total)",
                chunk.count == Int(stop - start)
              else { throw PlaybackIssue.invalidMedia }
              bytes = chunk
              cache.setObject(chunk as NSData, forKey: key, cost: chunk.count)
            }
            guard !request.isCancelled else { return }
            data.respond(with: bytes.subdata(in: Int(pos - start)..<Int(min(stop, end) - start)))
            await Task.yield()
          }
          if !request.isCancelled { request.finishLoading() }
        } catch {
          if !request.isCancelled { request.finishLoading(with: error) }
        }
      }
      return true
    }
    func resourceLoader(
      _ loader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest
    ) {
      pending.removeValue(forKey: ObjectIdentifier(request))?.cancel()
    }
    func stop() {
      for task in pending.values { task.cancel() }
      session.invalidateAndCancel()
    }
  }

  // Session lifetime follows the playback task, including cancellation during startup.
  final class MacPlayback {
    private let helper: Process
    private let input: Pipe
    private let output: Pipe
    let item: AVPlayerItem
    private let feed: MacAssetFeed
    let bytes: Double

    private init(
      helper: Process, input: Pipe, output: Pipe, item: AVPlayerItem, feed: MacAssetFeed,
      bytes: Double
    ) {
      self.helper = helper
      self.input = input
      self.output = output
      self.item = item
      self.feed = feed
      self.bytes = bytes
    }

    @MainActor static func open(_ original: AVPlayerItem, cacheIdentity: [String]? = nil)
      async throws -> MacPlayback?
    {
      guard let url = (original.asset as? AVURLAsset)?.url, url.scheme == "https",
        let host = url.host?.lowercased(),
        host == "file.notion.so" || host.hasSuffix(".notion.so")
          || host.hasSuffix(".amazonaws.com"),
        let module = Bundle.main.url(forResource: "playback", withExtension: "mjs")
      else { return nil }
      let runtime = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MediaRuntime")
      guard FileManager.default.isExecutableFile(atPath: runtime.path) else { return nil }
      let helper = Process()
      let input = Pipe()
      let output = Pipe()
      helper.executableURL = runtime
      helper.arguments = [module.path]
      helper.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
      var grant = ["url": url.absoluteString]
      if let cacheIdentity,
        let key = await Task.detached(priority: .utility, operation: { MacMediaCache.key() }).value
      {
        grant["identity"] = try MacMediaCache.identity(cacheIdentity)
        grant["key"] = key.base64EncodedString()
        helper.environment?["MEDIA_CACHE_ROOT"] = MacMediaCache.root
        helper.environment?["MEDIA_SAVED_ROOT"] = MacMediaCache.savedRoot
      }
      try Task.checkCancellation()
      helper.standardInput = input
      helper.standardOutput = output
      helper.standardError = FileHandle.nullDevice
      do { try helper.run() } catch { return nil }
      var connected = false
      defer { if !connected { try? input.fileHandleForWriting.close() } }
      try input.fileHandleForWriting.write(contentsOf: JSONEncoder().encode(grant) + Data([10]))
      return try await withTaskCancellationHandler {
        for try await line in output.fileHandleForReading.bytes.lines {
          try Task.checkCancellation()
          let fields = line.split(separator: " ", maxSplits: 1)
          guard fields.count == 2, let bytes = Double(fields[0]), bytes > 0,
            let local = URL(string: String(fields[1])), local.scheme == "http",
            local.host == "127.0.0.1",
            local.port != nil
          else { break }
          let feed = MacAssetFeed(endpoint: local, total: Int64(bytes))
          let asset = AVURLAsset(url: URL(string: "wwpstream://media/film.mp4")!)
          asset.resourceLoader.setDelegate(feed, queue: .main)
          let item = AVPlayerItem(asset: asset)
          item.preferredForwardBufferDuration = 180
          connected = true
          return MacPlayback(
            helper: helper, input: input, output: output, item: item, feed: feed, bytes: bytes)
        }
        throw PlaybackIssue.failed
      } onCancel: {
        try? input.fileHandleForWriting.close()
      }
    }

    static func target(coverageRate: Double) -> Double {
      if coverageRate >= 3 { return 10 }
      if coverageRate >= 1.5 { return 25 }
      if coverageRate >= 1 { return 60 }
      return 90
    }

    @MainActor func prepare(at position: Double, since start: ContinuousClock.Instant) async throws
    {
      let clock = ContinuousClock()
      var previous = 0.0
      var lastGrowth = clock.now
      var nextSample = clock.now
      var reserve = 0.0
      while clock.now < start + .seconds(60) {
        try Task.checkCancellation()
        guard helper.isRunning, item.status != .failed else { throw PlaybackIssue.failed }
        let end =
          StreamDiagnostic.contiguousEnd(
            at: position, ranges: item.loadedTimeRanges.map(\.timeRangeValue)) ?? position
        let ahead = end - position
        if ahead >= previous + 0.25 {
          previous = ahead
          lastGrowth = clock.now
        }
        let elapsed = start.duration(to: clock.now).components
        let seconds = Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        let rate = ahead / max(1, seconds)
        let duration = item.duration.seconds
        let highRate = duration.isFinite && duration > 0 && bytes * 8 / duration >= 4_000_000
        if highRate && position == 0 && clock.now >= nextSample {
          nextSample = clock.now + .seconds(1)
          var query = URLRequest(url: feed.endpoint, timeoutInterval: 1)
          query.httpMethod = "HEAD"
          if let result = try? await feed.session.data(for: query),
            let response = result.1 as? HTTPURLResponse,
            let value = response.value(forHTTPHeaderField: "X-Contiguous-Bytes"),
            let prefix = Double(value)
          {
            reserve = prefix / bytes * duration
          }
        }
        // Byte-derived coverage is only an estimate for variable-rate video.
        // Require actual, continuously playable samples as well.
        if highRate && position == 0 && reserve >= 80 && ahead >= 15 { return }
        let target = max(Self.target(coverageRate: rate), highRate ? 80 : 0)
        if !highRate && seconds >= 30 { return }
        if ahead >= target || end >= item.duration.seconds - 0.1 { return }
        // Some paused AVPlayer items stop prefetching before the requested target.
        if !highRate || position > 0, clock.now >= lastGrowth + .seconds(3),
          item.status == .readyToPlay
        {
          return
        }
        try await Task.sleep(for: .milliseconds(150))
      }
    }

    @MainActor func close() {
      feed.stop()
      try? input.fileHandleForWriting.close()
    }
    deinit { try? input.fileHandleForWriting.close() }
  }
#endif

#if os(macOS)
  import SwiftUI
  import CryptoKit
  import Security

  enum MacMediaCache {
    struct Usage: Decodable, Sendable {
      let used, quota, effective, maxGiB, free: Int64
      let lowSpace: Bool
    }
    static let root = URL.cachesDirectory.appending(path: "com.boccaro.wwp/playback-v1").path
    static let savedRoot = URL.applicationSupportDirectory.appending(
      path: "com.boccaro.wwp/downloads-v1"
    ).path
    static func identity(_ components: [String]) throws -> String {
      Data(SHA256.hash(data: try JSONEncoder().encode(components))).base64EncodedString()
    }
    static func key() -> Data? {
      let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.boccaro.wwp.media-cache.v1",
        kSecAttrAccount as String: "local",
      ]
      var value: CFTypeRef?
      let status = SecItemCopyMatching(
        query.merging([kSecReturnData as String: true]) { _, v in v } as CFDictionary, &value)
      if status == errSecSuccess { return value as? Data }
      guard status == errSecItemNotFound else { return nil }
      let secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
      let add = query.merging([kSecValueData as String: secret]) { _, v in v }
      return SecItemAdd(add as CFDictionary, nil) == errSecSuccess ? secret : nil
    }
    static func read(_ operation: String) async throws -> Usage {
      try await run(["--cache", operation], as: Usage.self)
    }
    static func run<T: Decodable & Sendable>(_ arguments: [String], as type: T.Type) async throws
      -> T
    {
      try await Task.detached(priority: .utility) {
        guard let script = Bundle.main.url(forResource: "playback", withExtension: "mjs") else {
          throw PlaybackIssue.unavailable
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent(
          "Contents/Helpers/MediaRuntime")
        process.arguments = [script.path] + arguments
        process.environment = [
          "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
          "MEDIA_SAVED_ROOT": savedRoot, "MEDIA_CACHE_ROOT": root,
        ]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw PlaybackIssue.failed }
        return try JSONDecoder().decode(type, from: data)
      }.value
    }
  }

  struct MacStorageSettings: View {
    var body: some View {
      TabView {
        MacCacheSettings().tabItem { Label("播放缓存", systemImage: "internaldrive") }
        MacSavedSettings().tabItem { Label("本地下载", systemImage: "arrow.down.circle") }
      }.frame(width: 540, height: 610)
    }
  }
  struct MacCacheSettings: View {
    @State private var usage: MacMediaCache.Usage?
    @State private var busy = false
    @State private var message = ""
    @State private var confirmation = false
    @State private var action = "clear"
    @AppStorage("wwp.cache.lastGiB") private var lastGiB = 20
    @State private var draft = "20"
    private let gib: Int64 = 1 << 30
    private var maxGiB: Int64 { usage?.maxGiB ?? 0 }
    private var limit: Int64? {
      guard let n = Int64(draft), n >= 5, n <= maxGiB else { return nil }
      return n * gib
    }
    private func size(_ count: Int64) -> String {
      if count == 0 { return "0 MiB" }
      if count < 1 << 20 { return "< 1 MiB" }
      if count < gib { return String(format: "%.1f MiB", Double(count) / 1_048_576) }
      return String(format: "%.2f GiB", Double(count) / Double(gib))
    }
    private func change(_ bytes: Int64) {
      let operation = String(bytes)
      if bytes == 0 || (bytes > 0 && bytes < (usage?.quota ?? 0)) {
        action = operation
        confirmation = true
      } else {
        Task { await update(operation) }
      }
    }
    @MainActor private func update(_ operation: String) async {
      guard !busy else { return }
      busy = true
      defer { busy = false }
      do {
        let value = try await MacMediaCache.read(operation)
        if value.quota > 0 { lastGiB = Int(value.quota / gib) }
        if usage == nil || operation != "status" || usage?.quota != value.quota {
          draft = String(min(Int(value.maxGiB), lastGiB))
        }
        usage = value
        message = operation == "clear" ? "已清除磁盘缓存" : ""
      } catch {
        usage = try? await MacMediaCache.read("status")
        message = "操作未完成，请检查可用空间。"
      }
    }
    var body: some View {
      Form {
        Section {
          LabeledContent("已缓存") {
            Text(usage.map { size($0.used) } ?? "—").monospacedDigit()
            Button {
              Task { await update("status") }
            } label: {
              Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless).help("刷新占用")
          }
          if let usage {
            if usage.effective > 0 {
              ProgressView(value: min(Double(usage.used) / Double(usage.effective), 1)).tint(.mint)
            }
            Toggle(
              "保留播放缓存",
              isOn: Binding(
                get: { usage.quota > 0 },
                set: { enabled in
                  change(enabled ? Int64(min(Int(maxGiB), max(5, lastGiB))) * gib : 0)
                })
            ).toggleStyle(.switch).disabled(maxGiB < 5 && usage.quota == 0)
            Text("磁盘可用 " + size(usage.free) + " · 为系统预留 10 GiB").foregroundStyle(.secondary)
            if usage.quota > 0 && maxGiB >= 5 {
              LabeledContent("容量上限") {
                TextField("5–\(maxGiB)", text: $draft).frame(width: 72).multilineTextAlignment(
                  .trailing
                )
                .textFieldStyle(.roundedBorder).accessibilityLabel("缓存上限")
                Text("GiB")
                Button("应用") { if let limit { change(limit) } }
                  .disabled(limit == nil || limit == usage.quota)
              }
              if maxGiB > 5 {
                HStack {
                  Text("5")
                  Slider(
                    value: Binding(
                      get: { Double((limit ?? usage.effective) / gib) },
                      set: { draft = String(Int($0.rounded())) }), in: 5...Double(maxGiB)
                  )
                  .accessibilityLabel("缓存容量")
                  Text(String(maxGiB))
                }
              }
              if limit == nil {
                Text("请输入 5 至 \(maxGiB) 之间的整数。").foregroundStyle(.orange)
              } else {
                Text("当前有效上限 \(usage.effective/gib) GiB，按需使用空间。").foregroundStyle(.secondary)
              }
            }
            if usage.lowSpace { Text("磁盘空间不足，已暂停新增缓存。已保存的片段仍可复用。").foregroundStyle(.orange) }
          }
        } header: {
          Label("播放缓存", systemImage: "internaldrive")
        } footer: {
          Text("保留已播放和预加载的片段，再次观看时优先使用。达到上限后自动清理最久未使用的片段。播放仍需联网验证权限。")
        }
        Section {
          HStack {
            Text(message).foregroundStyle(.secondary)
            Spacer()
            if busy { ProgressView().controlSize(.small) }
            Button("清除播放缓存", role: .destructive) {
              action = "clear"
              confirmation = true
            }
            .disabled((usage?.used ?? 0) == 0)
          }
        } footer: {
          Text("清理范围包括此 Mac 当前系统用户下的所有 WWP 账号，不影响登录、片单和观看进度。")
        }
      }
      .formStyle(.grouped).frame(width: 510, height: 550).disabled(busy)
      .task { await update("status") }
      .alert(
        action == "clear" ? "清除全部播放缓存？" : action == "0" ? "关闭并清除播放缓存？" : "降低缓存上限？",
        isPresented: $confirmation
      ) {
        Button("取消", role: .cancel) {}
        Button("确认", role: .destructive) {
          let operation = action
          Task { await update(operation) }
        }
      } message: {
        Text(
          action == "clear" || action == "0"
            ? "将移除此 Mac 上所有账号的磁盘片段。当前播放可以继续，下次观看时需要重新加载。" : "如果已用空间超过新上限，将优先移除最久未使用的片段。")
      }
    }
  }
#endif

#if os(macOS)
  @MainActor final class MacDownloads: ObservableObject {
    static let shared = MacDownloads()
    struct Entry: Decodable, Identifiable, Sendable {
      let id, identity: String
      let total, saved, stamp: Int64
      let complete: Int
      var label: String {
        let when = Date(timeIntervalSince1970: Double(stamp) / 1000).formatted(
          date: .abbreviated, time: .shortened)
        return when + " · " + String(id.prefix(6))
      }
    }
    struct Progress: Decodable {
      let received, total, promoted, retained: Int64?
      let complete, space: Bool?
    }
    @Published var entries: [Entry] = []
    @Published var active: String?
    @Published var message = ""
    @Published var fraction = 0.0
    private var writer: FileHandle?
    private var job: Task<Void, Never>?
    private var revision = UUID()
    private var runID = UUID()
    func refresh(removing id: String? = nil) async {
      let version = UUID()
      revision = version
      do {
        let result = try await MacMediaCache.run(
          ["--saved"] + (id.map { [$0] } ?? []), as: [Entry].self)
        if revision == version { entries = result }
      } catch { message = "无法管理本地下载，请稍后重试。" }
    }
    func pause() {
      guard active != nil else { return }
      runID = UUID()
      job?.cancel()
      try? writer?.close()
      writer = nil
      active = nil
      message = "已暂停，在影片详情中可继续下载。"
      Task {
        try? await Task.sleep(for: .milliseconds(500))
        await refresh()
      }
    }
    func start(
      account: Account, work: Work, viewer: Viewer, service: Service, key: String, identity: String
    ) {
      guard active == nil, account.permits(work), account.service === service else { return }
      let token = UUID()
      runID = token
      active = identity
      message = "正在核对文件和磁盘空间…"
      fraction = 0
      job = Task {
        defer {
          if runID == token {
            active = nil
            writer = nil
            Task { await refresh() }
          }
        }
        do {
          let item = try await service.directItem(key, viewer: viewer)
          guard let url = (item.asset as? AVURLAsset)?.url, url.scheme == "https",
            let script = Bundle.main.url(forResource: "playback", withExtension: "mjs"),
            let secret = await Task.detached(priority: .utility, operation: { MacMediaCache.key() })
              .value
          else { throw PlaybackIssue.unavailable }
          try Task.checkCancellation()
          guard account.service === service, account.permits(work), runID == token else { return }
          let process = Process()
          let input = Pipe()
          let output = Pipe()
          process.executableURL = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Helpers/MediaRuntime")
          process.arguments = [script.path]
          process.environment = [
            "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "MEDIA_CACHE_ROOT": MacMediaCache.root, "MEDIA_SAVED_ROOT": MacMediaCache.savedRoot,
          ]
          process.standardInput = input
          process.standardOutput = output
          process.standardError = FileHandle.nullDevice
          let data = try JSONSerialization.data(withJSONObject: [
            "url": url.absoluteString, "key": secret.base64EncodedString(), "identity": identity,
            "pin": true,
          ])
          try process.run()
          writer = input.fileHandleForWriting
          defer {
            try? input.fileHandleForWriting.close()
            withExtendedLifetime(process) {}
          }
          try input.fileHandleForWriting.write(contentsOf: data + Data([10]))
          for try await line in output.fileHandleForReading.bytes.lines {
            guard token == runID else { return }
            let info = try JSONDecoder().decode(Progress.self, from: Data(line.utf8))
            if info.space == true {
              message = "磁盘空间不足，下载需额外保留 10 GiB。"
              return
            }
            if let total = info.total, let received = info.received, total > 0 {
              fraction = Double(received) / Double(total)
              let reused = (info.promoted ?? 0) + (info.retained ?? 0)
              let detail =
                "已复用 " + ByteCountFormatter.string(fromByteCount: reused, countStyle: .file)
              if info.complete == true {
                message = "下载完成 · " + detail
                return
              }
              message = "正在下载 " + String(Int(fraction * 100)) + "% · " + detail
            }
          }
          throw PlaybackIssue.failed
        } catch {
          if runID == token { message = "下载未完成。已保存的片段可在重试时复用。" }
        }
      }
    }
  }

  struct MacDownloadControl: View {
    @ObservedObject var account: Account
    let work: Work
    let choice: Selection
    let viewer: Viewer
    let service: Service
    @ObservedObject private var downloads = MacDownloads.shared
    @State private var remove: MacDownloads.Entry?
    @State private var confirm = false
    private var identity: String {
      (try? MacMediaCache.identity([
        service.origin.absoluteString, viewer.role, viewer.member?.id ?? "admin", choice.key,
      ])) ?? ""
    }
    var body: some View {
      let row = downloads.entries.first { $0.identity == identity }
      VStack(alignment: .leading, spacing: 6) {
        if downloads.active == identity {
          ProgressView(value: downloads.fraction)
          Button("暂停下载") { downloads.pause() }
        } else {
          HStack {
            Button {
              confirm = true
            } label: {
              Label(
                row == nil ? "下载到本机" : row?.complete == 1 ? "检查下载" : "继续下载",
                systemImage: "arrow.down.circle")
            }.disabled(downloads.active != nil || identity.isEmpty)
            if let row {
              Text(row.complete == 1 ? "已下载" : "已暂停")
              Button("删除下载", role: .destructive) { remove = row }
            }
          }
        }
        if !downloads.message.isEmpty {
          Text(downloads.message).font(.caption).foregroundStyle(.secondary)
        }
      }
      .task { await downloads.refresh() }
      .alert("下载当前版本到本机？", isPresented: $confirm) {
        Button("取消", role: .cancel) {}
        Button("下载") {
          downloads.start(
            account: account, work: work, viewer: viewer, service: service, key: choice.key,
            identity: identity)
        }
      } message: {
        Text("将复用已有缓存，下载其余片段。下载不占缓存额度，保留至手动删除。播放时仍需联网验证权限。")
      }
      .alert(item: $remove) { entry in
        Alert(
          title: Text("删除本机下载？"), message: Text("观看进度不会被删除。"),
          primaryButton: .destructive(Text("删除")) {
            Task { await downloads.refresh(removing: entry.id) }
          }, secondaryButton: .cancel())
      }
    }
  }

  struct MacSavedSettings: View {
    @ObservedObject private var downloads = MacDownloads.shared
    @State private var remove: MacDownloads.Entry?
    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("本地下载").font(.title2.bold())
        Text("已下载和暂停的文件单独保留。清理播放缓存不会影响这些文件。为保护隐私，此处仅显示日期与编号。").foregroundStyle(.secondary)
        if downloads.active != nil {
          ProgressView(value: downloads.fraction)
          Button("暂停下载") { downloads.pause() }
        }
        Text(downloads.message).font(.callout)
        List(downloads.entries) { entry in
          HStack {
            VStack(alignment: .leading) {
              Text(entry.label)
              Text(
                entry.complete == 1
                  ? "已下载" : downloads.active == entry.identity ? "正在下载" : "未完成 · 从影片详情继续"
              ).foregroundStyle(.secondary)
            }
            Spacer()
            Text(ByteCountFormatter.string(fromByteCount: entry.saved, countStyle: .file))
            Button("删除", role: .destructive) { remove = entry }.disabled(
              downloads.active == entry.identity)
          }
        }
        HStack {
          Text(
            "合计 "
              + ByteCountFormatter.string(
                fromByteCount: downloads.entries.reduce(0) { $0 + $1.saved }, countStyle: .file))
          Spacer()
          Button("刷新") { Task { await downloads.refresh() } }
        }
      }.padding(20).task { await downloads.refresh() }
        .alert(item: $remove) { entry in
          Alert(
            title: Text("删除下载？"), message: Text(entry.label),
            primaryButton: .destructive(Text("删除")) {
              Task { await downloads.refresh(removing: entry.id) }
            }, secondaryButton: .cancel())
        }
    }
  }
#endif
