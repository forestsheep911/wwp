import SwiftUI
import CryptoKit
import AVFoundation

@MainActor
final class Account: ObservableObject {
  #if !os(tvOS)
    @Published var shelf: ShelfSnapshot?
    @Published var shelfBusy = false
    @Published var shelfMessage: String?
  #endif
  #if os(iOS)
  // Per-title playback preferences live only for this signed-in session.
  @Published private(set) var autoplayWorks: Set<String> = []

  private var titleRates: [String: Float] = [:]

  func playbackRate(for id: String, from source: Service) -> Binding<Float> {
    Binding(get: { [weak self] in
      guard let self, source === self.service else { return 1 }
      return self.titleRates[id] ?? 1
    }, set: { [weak self] rate in
      guard let self, source === self.service, self.viewer != nil,
            !id.isEmpty, PlaybackSpeed.rates.contains(rate) else { return }
      self.titleRates[id] = rate == 1 ? nil : rate
    })
  }

  func setAutoplay(_ enabled: Bool, for id: String, from source: Service) {
    guard source === service, viewer != nil, !id.isEmpty else { return }
    if enabled { autoplayWorks.insert(id) }
    else { autoplayWorks.remove(id) }
  }

  // Keep completion separate from playable positions and the site sync baseline.
  private struct ShortCompletion: Codable {
    let asset: Data
    let file: Data
    let number: Int?
    let start: Double
    let declared: Double?
    let bytes: Double?

    static func digest(_ value: String) -> Data {
      Data(SHA256.hash(data: Data(value.utf8)))
    }
  }
  private var finishedShorts: [ShortCompletion] = []

  func completedShortKey(for work: Work, durations: [String: Double]) -> String? {
    guard !finishedShorts.isEmpty, permits(work) else { return nil }
    let asset = ShortCompletion.digest(work.id)
    guard let marker = finishedShorts.first(where: { $0.asset == asset }) else { return nil }
    let episodes = work.availableShorts(durations)
    // Check the last chapter and file metadata before suggesting the following file.
    guard let last = episodes.last(where: { $0.number == marker.number &&
      $0.start == marker.start && ShortCompletion.digest($0.key) == marker.file }),
      episodes.last(where: { $0.key == last.key })?.id == last.id,
      let variant = work.variants?.first(where: { $0.id == last.key }),
      marker.declared == variant.metadata?.durationSeconds,
      marker.bytes == variant.metadata?.exactByteSize else { return nil }
    return last.key
  }

  func clearShortCompletion(_ work: Work, key: String, from source: Service) -> Bool {
    guard source === service, permits(work), work.metadata?.catalogSection == "extras" else { return false }
    let asset = ShortCompletion.digest(work.id)
    let file = ShortCompletion.digest(key)
    guard let index = finishedShorts.firstIndex(where: { $0.asset == asset && $0.file == file }) else {
      return false
    }
    finishedShorts.remove(at: index)
    persist()
    finishProgressWrites()
    return true
  }

  func finishedShort(_ work: Work, key: String) {
    guard work.metadata?.catalogSection == "extras", permits(work),
      let last = work.availableShorts(correctedDurations(for: work)).last(where: { $0.key == key }) else { return }
    let asset = ShortCompletion.digest(work.id)
    finishedShorts.removeAll { $0.asset == asset }
    let specs = work.variants?.first(where: { $0.id == key })?.metadata
    finishedShorts.insert(ShortCompletion(asset: asset, file: ShortCompletion.digest(key),
      number: last.number, start: last.start, declared: specs?.durationSeconds,
      bytes: specs?.exactByteSize), at: 0)
    if finishedShorts.count > 50 { finishedShorts.removeLast() }
    persist()
    finishProgressWrites()
  }

  // Only retain measurements that excluded an impossible chapter. A refreshed
  // catalog with different chapter boundaries or file metadata takes precedence.
  private struct ShortCorrection: Codable, Equatable {
    let asset: Data
    let file: Data
    let duration: Double
    let declared: Double?
    let bytes: Double?
    let starts: [Double]
    let numbers: [Int]

    func matches(_ variant: Work.Variant) -> Bool {
      guard let specs = variant.metadata, let chapters = specs.chapters?.entries else { return false }
      return duration.isFinite && duration > 0 && starts.contains(where: { $0 >= duration })
        && specs.durationSeconds == declared && specs.exactByteSize == bytes
        && chapters.map(\.start) == starts && chapters.map(\.id) == numbers
    }
  }
  private var shortCorrections: [ShortCorrection] = []

  func correctedDurations(for work: Work) -> [String: Double] {
    guard !shortCorrections.isEmpty, permits(work) else { return [:] }
    let asset = ShortCompletion.digest(work.id)
    let records = shortCorrections.filter { $0.asset == asset }
    guard !records.isEmpty else { return [:] }
    var durations: [String: Double] = [:]
    for variant in work.variants ?? [] where variant.metadata?.chapters != nil {
      let file = ShortCompletion.digest(variant.id)
      if let record = records.first(where: { $0.file == file }), record.matches(variant) {
        durations[variant.id] = record.duration
      }
    }
    return durations
  }

  func measureShort(_ work: Work, key: String, duration: Double) {
    guard duration.isFinite, duration > 0, permits(work) else { return }
    let asset = ShortCompletion.digest(work.id)
    let file = ShortCompletion.digest(key)
    let index = shortCorrections.firstIndex { $0.asset == asset && $0.file == file }
    if let specs = work.variants?.first(where: { $0.id == key })?.metadata,
       let chapters = specs.chapters?.entries, chapters.contains(where: { $0.start >= duration }) {
      let correction = ShortCorrection(asset: asset, file: file, duration: duration,
        declared: specs.durationSeconds, bytes: specs.exactByteSize,
        starts: chapters.map(\.start), numbers: chapters.map(\.id))
      if let index {
        guard shortCorrections[index] != correction else { return }
        shortCorrections.remove(at: index)
      }
      shortCorrections.insert(correction, at: 0)
      if shortCorrections.count > 50 { shortCorrections.removeLast() }
    } else if let index {
      shortCorrections.remove(at: index)
    } else { return }
    persist()
  }

  private var signedInEmail: String?
  private var expiredEmail: String?

  func takeExpiredEmail() -> String? {
    defer { expiredEmail = nil }
    return expiredEmail
  }
  #endif
  #if !os(tvOS)
  fileprivate private(set) var setupDeadline: ContinuousClock.Instant?
  private var setupWindow = UUID()

  fileprivate func revokeSetupWindow() {
    // A login started before the interruption may still complete afterwards.
    setupWindow = UUID()
    setupDeadline = nil
  }

  private var verifyHistory = false
  private func protectHistory(_ viewer: Viewer) {
    verifyHistory = viewer.needsParentPIN
    guard let historyKey else { return }
    let key = historyKey + ".verifyGroups"
    if verifyHistory { store.set(true, forKey: key) }
    verifyHistory = store.bool(forKey: key)
  }
  @Published fileprivate private(set) var route: ZoneRoute = .library
  @Published private(set) var lockID = UUID()
  private var classifications: [String: ZoneRoute] = [:]
  // A stored restriction can only hide a card. It never grants access to a private area.
  private var restrictedDigests = Set<Data>()
  private var rechecked = Set<String>()
  private func digest(_ key: String) -> Data { Data(SHA256.hash(data: Data(key.utf8))) }
  private var restrictionKey: String {
    "wwp.restricted.v1." + digest(service.origin.absoluteString).base64EncodedString()
  }
  private func previouslyRestricted(_ key: String) -> Bool {
    !restrictedDigests.isEmpty && restrictedDigests.contains(digest(key))
  }

  fileprivate func needsPublicCheck(_ work: Work) -> Bool {
    route == .library && work.destination == .library && classifications[work.assetKey] == nil &&
      !unrecognized.contains(work.assetKey) && previouslyRestricted(work.assetKey)
  }

  private var publicCheck: Task<Void, Never>?
  private var pendingChecks: [Work] = []
  private var checkingKey: String?

  private func cancelPublicCheck() {
    publicCheck?.cancel()
    publicCheck = nil
    pendingChecks.removeAll()
    if let checkingKey { rechecked.remove(checkingKey) }
    checkingKey = nil
  }

  // Channel changes replace queued work, but do not restart the same in-flight request.
  fileprivate func schedulePublicChecks(_ works: [Work], from source: Service) {
    guard route == .library, source === service, !restrictedDigests.isEmpty else { return }
    pendingChecks = Array(works.lazy.filter {
      !self.rechecked.contains($0.assetKey) && self.needsPublicCheck($0)
    }.prefix(max(0, 3 - rechecked.count)))
    guard publicCheck == nil, !pendingChecks.isEmpty else { return }
    let generation = lockID
    publicCheck = Task { [weak self] in
      await self?.confirmPublicChanges(from: source, generation: generation)
    }
  }

  private func confirmPublicChanges(from source: Service, generation: UUID) async {
    defer {
      if generation == lockID {
        publicCheck = nil
        checkingKey = nil
        pendingChecks.removeAll()
      }
    }
    while !pendingChecks.isEmpty && rechecked.count < 3 {
      guard source === service, generation == lockID, !Task.isCancelled else { return }
      let work = pendingChecks.removeFirst()
      let key = work.assetKey
      guard needsPublicCheck(work), rechecked.insert(key).inserted else { continue }
      checkingKey = key
      do {
        let detail = try await source.detail(work)
        guard generation == lockID, source === service, !Task.isCancelled else { return }
        checkingKey = nil
        guard detail.assetKey == key, classifications[key] == nil, !unrecognized.contains(key),
          detail.metadata?.accessGroups != nil, detail.destination == .library,
          viewer?.canBrowseExtras == true || detail.metadata?.catalogSection != "extras" else { continue }
        restrictedDigests.remove(digest(key))
        store.set(Array(restrictedDigests), forKey: restrictionKey)
        classify([detail])
      } catch {
        guard source === service, generation == lockID, !Task.isCancelled else { return }
        if error as? ServiceError == .expired { expireSession() }
        return
      }
    }
  }
  private var unrecognized = Set<String>()
  var requiresParentPIN: Bool { route != .library }
  var parentLocked: Bool { route == .challenge }
  fileprivate var zone: PrivateArea? {
    if case .area(let value) = route { return value }
    return nil
  }
  fileprivate func openGate() {
    guard viewer?.needsParentPIN == true else { return }
    cancelPublicCheck()
    lockID = UUID()
    route = .challenge
  }
  fileprivate func unlockParentGate(_ id: UUID) {
    guard id == lockID, parentLocked else { return }
    setupDeadline = nil
    route = .picker
  }
  fileprivate func select(_ area: PrivateArea) {
    guard route == .picker, viewer?.areas.contains(area) == true else { return }
    route = .area(area)
  }
  func lockParentGate(cancel: Bool = false) {
    #if os(macOS)
    if requiresParentPIN { MacDownloads.shared.pause() }
    #endif
    cancelPublicCheck()
    lockID = UUID()
    if !cancel { setupDeadline = nil }
    route = .library
  }
  func permits(_ work: Work) -> Bool {
    guard let viewer, work.destination == route, permitsCachedTitle(work.assetKey) else { return false }
    if let zone { return viewer.areas.contains(zone) }
    return route == .library && (work.metadata?.catalogSection != "extras" || viewer.canBrowseExtras)
  }
  func permitsCachedTitle(_ key: String) -> Bool {
    guard !unrecognized.contains(key), (classifications[key] ?? route) == route else { return false }
    return route != .library || (!previouslyRestricted(key) && (!knownShorts.contains(key) || viewer?.canBrowseExtras == true))
  }

  func reconcileShelf(_ snapshot: ShelfSnapshot) {
    // An old collection entry must never downgrade a restriction learned from the catalog.
    classify(snapshot.entries.compactMap { entry in
      guard entry.assetKey == entry.result.assetKey, entry.result.metadata != nil,
        entry.result.destination != .library else { return nil }
      return entry.result
    })
  }

  // Hints only decide which details may be fetched. Never display a card from a hint.
  private var ordinaryShorts = Set<String>()
  private var knownShorts = Set<String>()
  private var attemptedHistory: [Bool: Set<String>] = [:]

  fileprivate func restoreRecentCards(from source: Service) async {
    let destination = route
    let isPrivate = zone != nil
    guard verifyHistory, isPrivate || destination == .library, source === service, viewer != nil else { return }
    let marked = Set(chapterPositions.values.map(\.asset))
    let generation = lockID
    for entry in recent {
      guard (attemptedHistory[isPrivate]?.count ?? 0) < 5, !Task.isCancelled, generation == lockID,
        source === service, route == destination else { return }
      let key = entry.assetKey
      // Older saves distinguish short dramas but do not identify the private area.
      // Only probe unlabelled shorts after the parent has selected an area.
      let needsUnlock = marked.contains(key) && !ordinaryShorts.contains(key)
      guard needsUnlock == isPrivate, classifications[key] == nil, !unrecognized.contains(key),
        attemptedHistory[isPrivate, default: []].insert(key).inserted else { continue }
      do {
        let film = try await source.detail(entry.work)
        guard !Task.isCancelled, generation == lockID, source === service, route == destination else { return }
        if film.assetKey == key, film.metadata != nil, classifications[key] == nil,
          (!isPrivate || film.destination != .library),
          !unrecognized.contains(key), recent.contains(entry),
          (film.variants?.map(\.id) ?? [key]).contains(entry.id) {
          classify([film])
        }
      } catch ServiceError.expired {
        if !Task.isCancelled, source === service, generation == lockID { expireSession() }
        return
      } catch ServiceError.missing, ServiceError.detailDenied {
        // An inaccessible title must not prevent later cards from loading.
      } catch {
        if Task.isCancelled && source === service { attemptedHistory[isPrivate]?.remove(key) }
        return
      }
      do { try await Task.sleep(for: .seconds(1)) } catch { return }
    }
  }

  #if os(macOS) && WWP_LOCAL_TESTS
  func exerciseBLGate(_ title: Work) {
    classify([title])
    precondition(title.destination == .area(.bl) && !permits(title) && visibleRecent.isEmpty)
    openGate()
    let cancelled = lockID
    lockParentGate()
    openGate()
    unlockParentGate(cancelled)
    precondition(parentLocked && !permits(title))
    unlockParentGate(lockID)
    select(.adult)
    precondition(route == .picker && !permits(title))
    select(.bl)
    precondition(permits(title) && visibleRecent == recent)
    lockParentGate()
    precondition(!permits(title) && visibleRecent.isEmpty)
    openGate()
    unlockParentGate(lockID)
    select(.bl)
  }
  #endif

  fileprivate func classify(_ works: [Work]) {
    guard !works.isEmpty else { return }
    objectWillChange.send()
    var changed = false
    defer { if changed { store.set(Array(restrictedDigests), forKey: restrictionKey) } }
    for work in works {
      // Catalog, shelf and detail snapshots have no common revision. A late
      // public response cannot clear a restriction during the same login.
      let key = work.assetKey
      if work.metadata?.catalogSection == "extras" { knownShorts.insert(key) }
      guard !unrecognized.contains(key) else { continue }
      var destination = work.destination
      if destination == .library && previouslyRestricted(key) { continue }
      if destination != .library && restrictedDigests.insert(digest(key)).inserted { changed = true }
      if let known = classifications[key], known != .library {
        if destination == .library { continue }
        // Conflicting private areas must not grant access to either audience.
        if destination != known { destination = nil }
      }
      classifications[key] = destination
      if destination != .library { ordinaryShorts.remove(key) }
      if destination == nil { unrecognized.insert(key) }
    }
  }
  #endif
  @Published var deviceLimit: DeviceLimit?
  #if os(tvOS) && DEBUG && targetEnvironment(simulator)
  var startedDeviceFixture = false
  #endif
  @Published private(set) var viewer: Viewer?
  @Published private(set) var busy = false
  @Published private(set) var confirmingLogin = false
  @Published var message: String? {
    didSet { credentialError = false }
  }
  private var credentialError = false

  func editedCredentials() {
    if credentialError && !busy { message = nil }
  }
  private(set) var service = Service()
  @Published private(set) var site: LibrarySite = .initial

  @Published private(set) var recent: [OnlineResume] = []
  private let store: UserDefaults
  private var historyKey: String?

  #if !os(tvOS)
  @Published private var loginHolds: [LibrarySite: ContinuousClock.Instant] = [:]
  var loginDeadline: ContinuousClock.Instant? { loginHolds[site] }

  func finishLoginWait(_ deadline: ContinuousClock.Instant) {
    guard loginDeadline == deadline, deadline <= .now else { return }
    loginHolds[site] = nil
    store.removeObject(forKey: loginWaitKey(site))
    if message == LoginIssue.throttled.errorDescription { message = nil }
  }

  #endif

  #if !os(tvOS)
  // Keep chapter-relative display values out of the shared playback history payload.
  private struct ChapterPosition: Codable, Equatable {
    let asset: String
    let position, length, elapsed, duration: Double
    var episode: String? = nil

    // A cold launch restores the last episode clock before the detail page.
    // Only an interior sample identifies the start: both ends may be clamped.
    func relocating(to entry: OnlineResume) -> ChapterPosition? {
      guard asset == entry.assetKey, length == entry.duration, length.isFinite,
        let episode, !episode.isEmpty, episode == entry.episode,
        elapsed > 0, elapsed < duration, duration < length else { return nil }
      let start = position - elapsed
      let offset = entry.seconds - start
      guard start >= 0, start + duration <= length, offset >= 0, offset < duration else { return nil }
      return ChapterPosition(asset: asset, position: entry.seconds, length: length,
        elapsed: offset, duration: duration, episode: episode)
    }

    func matches(_ entry: OnlineResume) -> Bool {
      asset == entry.assetKey && position == entry.seconds && length == entry.duration
        && duration > 0 && duration <= length && elapsed >= 0 && elapsed <= duration
    }
  }
  private var chapterPositions: [String: ChapterPosition] = [:]
  // Keep only chapter boundaries for locally known files, scoped to this login.
  private var chapterMaps: [String: (asset: String, length: Double, rows: [Work.Variant.Chapter])] = [:]

  private func rememberChapters(_ work: Work, for entry: OnlineResume) {
    let chapters = work.variants?.first { $0.id == entry.id }?.chapters(duration: entry.duration) ?? []
    // Even one episode can have an intro or credits outside its boundaries.
    chapterMaps[entry.id] = chapters.isEmpty ? nil : (entry.assetKey, entry.duration, chapters)
  }

  private func measuredPosition(_ entry: OnlineResume) -> ChapterPosition? {
    guard let known = chapterMaps[entry.id] else {
      return chapterPositions[entry.id]?.relocating(to: entry)
    }
    guard known.asset == entry.assetKey,
      known.length == entry.duration,
      let chapter = known.rows.last(where: { $0.start <= entry.seconds }),
      let part = Work.chapterProgress(known.rows, at: entry.seconds, duration: entry.duration),
      entry.seconds < chapter.start + part.duration else { return nil }
    let label = Work.ShortEpisode(key: entry.id, number: chapter.id, title: chapter.title, start: chapter.start).label
    guard entry.episode == nil || entry.episode == label else { return nil }
    return ChapterPosition(asset: entry.assetKey, position: entry.seconds, length: entry.duration,
      elapsed: part.elapsed, duration: part.duration, episode: label)
  }

  #endif

  #if os(iOS)
  // chapterPositions also marks restricted titles. Ordinary series must stay separate.
  private var seriesPositions: [String: ChapterPosition] = [:]

  private struct SeriesMap {
    let asset: String
    let label: String
    let duration: Double
    let chapters: Work.DisplayChapters

    func position(_ entry: OnlineResume, fromSite: Bool) -> ChapterPosition? {
      guard entry.assetKey == asset, entry.duration == duration,
            let progress = chapters.progress(at: entry.seconds) else { return nil }
      let chapter = progress.episode
      let time = progress.time
      if fromSite, let remote = entry.episode, remote != label && remote != chapter.label { return nil }
      return ChapterPosition(asset: asset, position: entry.seconds, length: duration,
        elapsed: time.elapsed, duration: time.duration, episode: chapter.label)
    }
  }
  private var seriesMaps: [String: SeriesMap] = [:]

  private func seriesPosition(_ work: Work, for entry: OnlineResume) -> ChapterPosition? {
    guard work.assetKey == entry.assetKey,
          let chapters = work.displayChapters(in: entry.id, duration: entry.duration),
          let file = work.variants?.first(where: { $0.id == entry.id }) else {
      seriesMaps[entry.id] = nil
      return nil
    }
    let map = SeriesMap(asset: entry.assetKey, label: file.label, duration: entry.duration,
      chapters: chapters)
    seriesMaps[entry.id] = map
    return map.position(entry, fromSite: false)
  }

  // UserDefaults may still have a previous position on disk when the process exits.
  // Store the bounded list and chapter measurements in one atomic replacement.
  private struct ProgressMetadata: Codable {
    let enabled: Bool
    let baseline: Data?
    let removals: [String]
    let awaitingReadback: Data?
  }
  // Local optional records are independent. Keep the original JSON array
  // format so older builds can still read newly saved progress.
  private struct ShortRecords<Record: Codable>: Codable {
    let values: [Record]

    init?(_ records: [Record]) {
      guard !records.isEmpty else { return nil }
      values = records
    }

    init(from decoder: Decoder) throws {
      var valid: [Record] = []
      if var rows = try? decoder.unkeyedContainer() {
        while !rows.isAtEnd && valid.count < 50 {
          // Consume one slot even when its contents do not decode.
          guard let row = try? rows.superDecoder() else { break }
          if let record = try? Record(from: row) { valid.append(record) }
        }
      }
      values = valid
    }

    func encode(to encoder: Encoder) throws {
      try values.encode(to: encoder)
    }
  }

  private struct ProgressFile: Codable {
    let sync: ProgressMetadata?
    let entries: Data
    let chapters: [String: ChapterPosition]
    let series: [String: ChapterPosition]?
    var publicShortKeys: [String]? = nil
    var completedShorts: ShortRecords<ShortCompletion>? = nil
    var corrections: ShortRecords<ShortCorrection>? = nil
  }
  private static let progressIO = DispatchQueue(label: "wwp.progress.files", qos: .utility)

  private func progressData(_ url: URL) throws -> Data {
    let data = try Data(contentsOf: url)
    #if DEBUG && targetEnvironment(simulator)
    // Mutate only the in-memory copy of a loopback fixture after relaunch.
    if service.origin.host == "127.0.0.1", ProcessInfo.processInfo.arguments.contains("-testDamagedShortRecords") {
      guard var file = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return data }
      for key in ["completedShorts", "corrections"] {
        file[key] = [NSNull(), ["asset": 42, "start": "invalid"]] + (file[key] as? [Any] ?? [])
      }
      return try JSONSerialization.data(withJSONObject: file)
    }
    #endif
    return data
  }

  private func progressURL(_ key: String) -> URL? {
    guard store === UserDefaults.standard else { return nil }
    return URL.applicationSupportDirectory.appendingPathComponent("PlaybackProgress", isDirectory: true)
      .appendingPathComponent(key.replacingOccurrences(of: "/", with: "_") + ".json")
  }

  func finishProgressWrites() {
    Self.progressIO.sync {}
  }

  private func writeProgress(_ key: String, entries: Data) {
    guard let url = progressURL(key) else { return }
    let metadata = ProgressMetadata(enabled: store.bool(forKey: key + ".enabled"),
      baseline: store.data(forKey: key + ".baseline"),
      removals: store.stringArray(forKey: key + ".pendingRemovals") ?? [],
      awaitingReadback: unconfirmedProgress.flatMap { pending in
        pending.local == recent ? try? JSONEncoder().encode(pending.entries) : nil
      })
    ordinaryShorts.formIntersection(recent.map(\.assetKey))
    let snapshot = ProgressFile(sync: metadata, entries: entries, chapters: chapterPositions,
      series: seriesPositions, publicShortKeys: ordinaryShorts.isEmpty ? nil : ordinaryShorts.sorted(),
      completedShorts: ShortRecords(finishedShorts),
      corrections: ShortRecords(shortCorrections))
    Self.progressIO.async {
      do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      } catch {
        // Never prefer an outdated snapshot over the compatibility copy after a failed write.
        try? FileManager.default.removeItem(at: url)
      }
    }
  }
  #endif

  // Keep the full history for synchronization and restored subscriptions.
  var visibleRecent: [OnlineResume] { visibleHistory(recent) }

  func visibleHistory(_ entries: [OnlineResume], extras: [String] = []) -> [OnlineResume] {
    #if !os(tvOS)
    // Mixed and formerly mixed accounts need a verified group AND current channel access.
    guard let viewer else { return [] }
    let strict = requiresParentPIN || verifyHistory
    let known = entries.filter { entry in
      let key = entry.assetKey
      guard !unrecognized.contains(key) else { return false }
      if route == .library && previouslyRestricted(key) { return false }
      if strict { return classifications[key] == route }
      return (classifications[key] ?? .library) == .library
    }
    if let zone { return viewer.areas.contains(zone) ? known : [] }
    guard route == .library else { return [] }
    guard !viewer.canBrowseExtras else { return known }
    var hidden = knownShorts.union(ordinaryShorts)
    hidden.formUnion(extras)
    hidden.formUnion(chapterPositions.values.map(\.asset))
    return known.filter { !hidden.contains($0.assetKey) }
    #else
    guard viewer?.canBrowseExtras != true else { return entries }
    let hidden = Set(extras)
    return entries.filter { !hidden.contains($0.assetKey) }
    #endif
  }

  func displayProgress(_ entry: OnlineResume, fromSite: Bool = false) -> (seconds: Double, duration: Double, episode: String?) {
    #if !os(tvOS)
    // Matching file offsets can still refer to differently labelled chapter revisions.
    if let chapter = chapterPositions[entry.id], chapter.matches(entry),
       !fromSite || entry.episode == nil || entry.episode == chapter.episode {
      return (chapter.elapsed, chapter.duration, chapter.episode ?? entry.episode)
    }
    if let chapter = measuredPosition(entry) {
      return (chapter.elapsed, chapter.duration, chapter.episode)
    }
    #endif
    #if os(iOS)
    if !fromSite, let part = seriesPositions[entry.id], part.matches(entry) {
      return (part.elapsed, part.duration, part.episode)
    }
    if let part = seriesMaps[entry.id]?.position(entry, fromSite: true) {
      return (part.elapsed, part.duration, part.episode)
    }
    #endif
    return (entry.seconds, entry.duration, entry.episode)
  }

  #if !os(tvOS)
    @Published private(set) var syncEnabled = false
    @Published private(set) var syncBusy = false
    @Published private(set) var syncMessage: String?
    @Published private(set) var syncConflict: ProgressConflict?
    private var syncAgain = false
    private var unconfirmedProgress: (local: [OnlineResume], entries: [OnlineResume])?

    var canSync: Bool {
      viewer?.role == "member" && viewer?.member?.canPlay != false && historyKey != nil
    }

    func siteProgress(from source: Service, duringSync: Bool = false) async throws -> ProgressSnapshot {
      guard source === service, canSync, duringSync || !busy else { throw CancellationError() }
      let snapshot: ProgressSnapshot
      do { snapshot = try await source.request("member/progress") }
      catch ServiceError.missing { throw SiteResumeError.unsupported }
      guard source === service, canSync, duringSync || !busy, !Task.isCancelled else { throw CancellationError() }
      let extras = snapshot.extraAssetKeys ?? []
      guard extras.count <= snapshot.entries.count, Set(extras).count == extras.count,
        Set(extras).isSubset(of: Set(snapshot.entries.map(\.assetKey))),
        !snapshot.revision.isEmpty, snapshot.entries.count <= 50,
        Set(snapshot.entries.map(\.id)).count == snapshot.entries.count,
        snapshot.entries.allSatisfy({ !$0.id.isEmpty && !$0.assetKey.isEmpty && !$0.name.isEmpty &&
          $0.seconds >= 1 && $0.seconds < $0.duration - 0.5 && $0.duration < 1e10 })
      else { throw ServiceError.invalid }
      return snapshot
    }

    func adopt(_ choice: SiteResumeChoice, from source: Service) async throws -> Work {
      guard source === service, canSync, !busy, !syncBusy, let historyKey else { throw SiteResumeError.changed }
      let entry = choice.entry
      let generation = lockID
      let film = try await source.detail(entry.work)
      try Task.checkCancellation()
      #if !os(tvOS)
      guard source === service, generation == lockID else { throw CancellationError() }
      guard film.assetKey == entry.assetKey else { throw ServiceError.missing }
      // A fresh detail can revoke the old card even when adoption is denied.
      classify([film])
      guard permits(film) else { throw ServiceError.missing }
      #endif
      let ids = film.variants?.map(\.id) ?? []
      guard (ids.isEmpty ? [film.assetKey] : ids).filter({ $0 == entry.id }).count == 1
      else { throw ServiceError.missing }
      let snapshot = try await siteProgress(from: source)
      guard generation == lockID, permits(film), !syncBusy, visibleHistory(snapshot.entries, extras: snapshot.extraAssetKeys ?? []).contains(entry),
        recent.first(where: { $0.id == entry.id }) == choice.local else { throw SiteResumeError.changed }

      // Preserve the merge baseline of every other episode, including pending local deletions.
      let key = historyKey + ".baseline"
      let previous = try store.data(forKey: key).map { try JSONDecoder().decode(ProgressSnapshot.self, from: $0) }
      let updated = [entry] + recent.filter { $0.id != entry.id }
      let evicted = Set(updated.dropFirst(50).map(\.id))
      let others = (previous?.entries ?? []).filter { $0.id != entry.id && !evicted.contains($0.id) }
      let baseline = ProgressSnapshot(revision: snapshot.revision, entries: [entry] + others)
      let data = try JSONEncoder().encode(baseline)
      recent = Array(updated.prefix(50))
      #if !os(tvOS)
      #if os(iOS)
      seriesPositions[entry.id] = seriesPosition(film, for: entry)
      #endif
      // Persist the verified chapter in the same snapshot as the adopted file offset.
      if film.metadata?.catalogSection == "extras", let chapter = chapterPosition(film, for: entry) {
        chapterPositions[entry.id] = chapter
      }
      #endif
      store.set(data, forKey: key)
      unconfirmedProgress = nil
      persist()
      #if os(iOS)
      finishProgressWrites()
      #endif
      if let conflict = syncConflict, conflict.ids.contains(entry.id) {
        syncConflict = nil
        syncMessage = "已采用本集进度。请立即同步以重新核对其他记录。"
      }
      return film
    }

    private func discardPendingReadback() {
      guard unconfirmedProgress != nil else { return }
      unconfirmedProgress = nil
      #if os(iOS)
      persist()
      finishProgressWrites()
      #endif
    }

    func disableSync() {
      guard !syncBusy else { return }
      syncEnabled = false
      unconfirmedProgress = nil
      syncMessage = nil
      syncConflict = nil
      if let historyKey { store.removeObject(forKey: historyKey + ".enabled") }
      #if os(iOS)
      persist()
      finishProgressWrites()
      #endif
    }

    func selectProgress(_ side: ProgressSnapshot.Preference, for id: String, token: UUID) {
      guard !syncBusy, syncConflict?.token == token, syncConflict?.ids.contains(id) == true else { return }
      syncConflict?.selections[id] = side
    }

    func syncProgress(enable: Bool = false, prefer: ProgressSnapshot.Preference? = nil,
                      selections: [String: ProgressSnapshot.Preference] = [:], token: UUID? = nil) async {
      if let token, syncConflict?.token != token { return }
      guard canSync, let viewer, let historyKey, enable || syncEnabled else { return }
      if syncBusy { syncAgain = true; return }
      let source = service
      let local = recent
      let conflict = syncConflict
      syncBusy = true
      syncMessage = nil
      defer {
        if service === source {
          syncBusy = false
          if syncAgain {
            syncAgain = false
            Task { if service === source { await syncProgress() } }
          }
        }
      }
      do {
        let remote = try await siteProgress(from: source, duringSync: true)
        #if os(iOS)
        let newlyEnabled = !syncEnabled
        #endif
        syncEnabled = true
        store.set(true, forKey: historyKey + ".enabled")
        #if os(iOS)
        if newlyEnabled {
          persist()
          finishProgressWrites()
        }
        #endif
        let previous = store.data(forKey: historyKey + ".baseline").flatMap {
          try? JSONDecoder().decode(ProgressSnapshot.self, from: $0)
        }
        // A failed response can follow a committed write. Only accept an exact readback.
        let confirmed = unconfirmedProgress?.local == local && unconfirmedProgress?.entries == remote.entries
        if confirmed { unconfirmedProgress = nil }
        else { discardPendingReadback() }
        let current = conflict?.remote.revision == remote.revision && conflict?.remote.entries == remote.entries && conflict?.local == local
        let choice = current ? prefer : nil
        let decisions = current && token != nil ? selections : [:]
        let merged = remote.merge(base: confirmed ? local : (previous?.entries ?? []), local: local, prefer: choice, selections: decisions)
        // Keep the draft until the server acknowledges the write. Every retry reads a fresh snapshot.
        if !current || local != recent { syncConflict = nil }
        guard local == recent else { syncMessage = "本机进度有变化，请稍后再同步。"; return }
        if choice == nil && merged.conflicts.contains(where: { decisions[$0] == nil }) {
          syncMessage = "两台设备的进度不同，请选择保留哪一边。"
          if current, let conflict, conflict.ids == merged.conflicts {
            syncConflict = conflict
          } else {
            syncConflict = ProgressConflict(remote: remote, local: local, ids: merged.conflicts)
          }
          return
        }
        let saved: ProgressSnapshot
        if merged.entries == remote.entries {
          saved = remote
        } else {
          var extras = Set(remote.extraAssetKeys ?? [])
          #if !os(tvOS)
          extras.formUnion(chapterPositions.values.map(\.asset))
          #endif
          extras.formIntersection(merged.entries.map(\.assetKey))
          let update = ProgressSnapshot(revision: remote.revision, entries: merged.entries,
            extraAssetKeys: extras.isEmpty ? nil : extras.sorted())
          unconfirmedProgress = (local, merged.entries)
          #if os(iOS)
          // Save the expected response before a POST that may outlive this process.
          persist()
          finishProgressWrites()
          #endif
          saved = try await source.request("member/progress", csrf: viewer.csrfToken,
            encodedBody: JSONEncoder().encode(update))
          guard source === service, !Task.isCancelled else { return }
          guard saved.entries == merged.entries else { throw ServiceError.invalid }
        }
        unconfirmedProgress = nil
        syncConflict = nil
        // Changes made while the POST was in flight remain local edits for the next merge.
        let updated = saved.merge(base: local, local: recent, prefer: .local)
        #if !os(tvOS)
        let knownExtras = Set(saved.extraAssetKeys ?? []).union(remote.extraAssetKeys ?? [])
          .union(chapterPositions.values.map(\.asset))
        for entry in updated.entries where knownExtras.contains(entry.assetKey)
          && chapterPositions[entry.id]?.matches(entry) != true {
          chapterPositions[entry.id] = measuredPosition(entry) ?? ChapterPosition(asset: entry.assetKey, position: entry.seconds,
            length: entry.duration, elapsed: entry.seconds, duration: entry.duration, episode: entry.episode)
        }
        #endif
        recent = updated.entries
        store.set(try JSONEncoder().encode(saved), forKey: historyKey + ".baseline")
        store.removeObject(forKey: historyKey + ".pendingRemovals")
        persist()
        #if os(iOS)
        finishProgressWrites()
        #endif
      } catch {
        guard source === service, !Task.isCancelled else { return }
        if error as? ServiceError == .conflict { discardPendingReadback() }
        if local != recent || error as? ServiceError == .conflict { syncConflict = nil }
        if error as? SiteResumeError == .unsupported { syncMessage = error.localizedDescription; return }
        switch error as? ServiceError {
        case .expired: expireSession()
        case .missing: syncMessage = "该站点暂不支持进度同步。"
        case .conflict: syncMessage = "其他设备刚更新了进度，请重新同步。"
        default:
          if token != nil, syncConflict?.token == token, !selections.isEmpty {
            syncMessage = "同步未确认，已保留选择。请再次应用，系统会先核对最新进度。"
          } else {
            syncMessage = "同步失败，已保留本机进度，请稍后重试。"
          }
        }
      }
    }
  #endif

  #if os(macOS) || os(iOS)
  private func subtitlePreferences(_ choice: Selection, source: Service) -> (String, String, [SubtitleChoice])? {
    guard service === source, let historyKey else { return nil }
    let key = historyKey + ".subtitles"
    let asset = Data(SHA256.hash(data: Data(choice.key.utf8))).base64EncodedString()
    let saved = store.data(forKey: key).flatMap { try? JSONDecoder().decode([SubtitleChoice].self, from: $0) }
    return (key, asset, saved ?? [])
  }

  func rememberSubtitle(_ tracks: EmbeddedSubtitles, index: Int?, choice: Selection, source: Service) {
    guard let (key, asset, saved) = subtitlePreferences(choice, source: source) else { return }
    let selected = SubtitleChoice(asset: asset, tracks: tracks, index: index)
    let updated = [selected] + saved.filter { $0.asset != asset }.prefix(99)
    if let data = try? JSONEncoder().encode(updated) { store.set(data, forKey: key) }
  }

  func restoreSubtitle(_ player: AVPlayer, choice: Selection, source: Service) async {
    guard let (key, asset, saved) = subtitlePreferences(choice, source: source),
      let selected = saved.first(where: { $0.asset == asset }) else { return }
    await selected.restore(on: player) {
      guard let (currentKey, _, latest) = subtitlePreferences(choice, source: source) else { return false }
      return currentKey == key && latest.first(where: { $0.asset == asset }) == selected
    }
  }
  #endif

  init(store: UserDefaults = .standard) {
    self.store = store
    #if os(iOS) || os(macOS)
    restoringLogin = savedLoginSite != nil
  #endif
  #if !os(tvOS)
    for target in LibrarySite.allCases {
      let key = loginWaitKey(target)
      guard let date = store.object(forKey: key) as? Date else { continue }
      let remaining = date.timeIntervalSinceNow
      if remaining > 0 && remaining <= Double(UInt32.max) {
        loginHolds[target] = ContinuousClock.now.advanced(by: .seconds(remaining))
      } else {
        store.removeObject(forKey: key)
      }
    }
    #endif
  }

  // Decode local records independently. The server response still requires a valid snapshot.
  private struct StoredProgress: Decodable {
    let entry: OnlineResume?
    init(from decoder: Decoder) throws {
      entry = try? OnlineResume(from: decoder)
    }
  }

  private func restore(_ viewer: Viewer) {
    historyKey = OnlineResume.namespace(viewer, origin: service.origin)
    #if os(iOS)
    unconfirmedProgress = nil
    #endif
    #if !os(tvOS)
    chapterPositions = [:]
    chapterMaps = [:]
    #if os(iOS)
    seriesPositions = [:]
    seriesMaps = [:]
    finishedShorts.removeAll()
    shortCorrections.removeAll()
    #endif
    if let historyKey, let data = store.data(forKey: historyKey + ".chapters") {
      chapterPositions = (try? JSONDecoder().decode([String: ChapterPosition].self, from: data)) ?? [:]
    }
    #endif
    var progress = historyKey.flatMap { store.data(forKey: $0) }
    #if os(iOS)
    if let historyKey, let url = progressURL(historyKey) {
      finishProgressWrites()
      if let data = try? progressData(url),
         let file = try? JSONDecoder().decode(ProgressFile.self, from: data),
         (try? JSONDecoder().decode([StoredProgress].self, from: file.entries)) != nil {
        progress = file.entries
        chapterPositions = file.chapters
        seriesPositions = file.series ?? [:]
        ordinaryShorts = Set(file.publicShortKeys ?? [])
        finishedShorts = file.completedShorts?.values ?? []
        shortCorrections = file.corrections?.values ?? []
        // Older files carry no sync state. Keep their existing defaults on migration.
        if let sync = file.sync {
          if sync.enabled, let pending = sync.awaitingReadback,
             let local = try? JSONDecoder().decode([OnlineResume].self, from: file.entries),
             let expected = try? JSONDecoder().decode([OnlineResume].self, from: pending) {
            unconfirmedProgress = (local, expected)
          }
          store.set(sync.enabled, forKey: historyKey + ".enabled")
          store.set(sync.baseline, forKey: historyKey + ".baseline")
          store.set(sync.removals, forKey: historyKey + ".pendingRemovals")
        }
      }
    }
    #endif
    guard let historyKey, let data = progress else {
      recent = []
      return
    }
    let rows = try? JSONDecoder().decode([StoredProgress].self, from: data)
    var seen = Set<String>()
    recent = (rows ?? []).compactMap(\.entry).filter {
      !$0.id.isEmpty && !$0.assetKey.isEmpty && $0.seconds >= 1 &&
        $0.seconds < $0.duration && $0.duration < 1e10 && seen.insert($0.id).inserted
    }
    #if !os(tvOS)
    if rows?.count != recent.count {
      // A missing row alone is not a deletion. Keep the original values for
      // explicit removals so concurrent edits still go through conflict resolution.
      let key = historyKey + ".baseline"
      let pending = Set(store.stringArray(forKey: historyKey + ".pendingRemovals") ?? [])
      if let data = store.data(forKey: key),
         let previous = try? JSONDecoder().decode(ProgressSnapshot.self, from: data),
         let repaired = try? JSONEncoder().encode(ProgressSnapshot(revision: previous.revision,
           entries: previous.entries.filter { seen.contains($0.id) || pending.contains($0.id) })) {
        store.set(repaired, forKey: key)
      } else {
        store.removeObject(forKey: key)
      }
    }
    #endif
  }

  #if !os(tvOS)
  private func chapterPosition(_ work: Work, for entry: OnlineResume) -> ChapterPosition? {
    rememberChapters(work, for: entry)
    guard let episode = work.shortEpisode(at: entry.seconds, in: entry.id) else {
      #if os(iOS)
      // A gap still needs the channel marker so parental filtering survives a refresh.
      if let file = work.variants?.first(where: { $0.id == entry.id }),
         let row = file.chapters(duration: entry.duration).last(where: { $0.start <= entry.seconds }),
         Work.pastEpisodeEnd(start: row.start, end: row.end, at: entry.seconds) {
        return ChapterPosition(asset: entry.assetKey, position: entry.seconds, length: entry.duration,
          elapsed: entry.seconds, duration: entry.duration, episode: file.label)
      }
      #endif
      return nil
    }
    let part = work.shortProgress(in: entry.id, at: entry.seconds, duration: entry.duration)
    return ChapterPosition(asset: entry.assetKey, position: entry.seconds,
      length: entry.duration, elapsed: part?.elapsed ?? entry.seconds, duration: part?.duration ?? entry.duration,
      episode: episode.label)
  }

  func updateChapterTimes(_ work: Work, from source: Service) {
    guard service === source, viewer != nil, historyKey != nil else { return }
    #if os(iOS)
    if work.metadata?.catalogSection != "extras" {
      var updated = seriesPositions
      for entry in recent where entry.assetKey == work.assetKey {
        updated[entry.id] = seriesPosition(work, for: entry)
      }
      guard updated != seriesPositions else { return }
      objectWillChange.send()
      seriesPositions = updated
      persist()
      return
    }
    #endif
    guard work.metadata?.catalogSection == "extras" else { return }
    var updated = chapterPositions
    for entry in recent where entry.assetKey == work.assetKey {
      if let position = chapterPosition(work, for: entry) { updated[entry.id] = position }
    }
    guard updated != chapterPositions else { return }
    objectWillChange.send()
    chapterPositions = updated
    persist()
  }
  #endif

  private func persist() {
    guard let historyKey else { return }
    #if !os(tvOS)
    let key = historyKey + ".pendingRemovals"
    if let pending = store.stringArray(forKey: key) {
      let active = Set(recent.map(\.id))
      let retained = pending.filter { !active.contains($0) }
      if retained.isEmpty { store.removeObject(forKey: key) }
      else if retained != pending { store.set(retained, forKey: key) }
    }
    #endif
    #if !os(tvOS)
    #if os(iOS)
    if !seriesPositions.isEmpty || !seriesMaps.isEmpty {
      var retained: [String: ChapterPosition] = [:]
      var maps: [String: SeriesMap] = [:]
      for entry in recent where chapterPositions[entry.id] == nil {
        if let map = seriesMaps[entry.id], map.asset == entry.assetKey, map.duration == entry.duration {
          maps[entry.id] = map
          retained[entry.id] = map.position(entry, fromSite: true)
        } else if let part = seriesPositions[entry.id], part.matches(entry) {
          retained[entry.id] = part
        }
      }
      seriesMaps = maps
      seriesPositions = retained
    }
    #endif
    if !chapterPositions.isEmpty {
      var retained: [String: ChapterPosition] = [:]
      for entry in recent {
        if let part = chapterPositions[entry.id], part.matches(entry) { retained[entry.id] = part }
      }
      chapterPositions = retained
      chapterMaps = chapterMaps.filter { id, map in
        retained[id]?.asset == map.asset && retained[id]?.length == map.length
      }
      if retained.isEmpty { store.removeObject(forKey: historyKey + ".chapters") }
      else if let data = try? JSONEncoder().encode(retained) { store.set(data, forKey: historyKey + ".chapters") }
    }
    #endif
    guard let data = try? JSONEncoder().encode(recent) else { return }
    if recent.isEmpty { store.removeObject(forKey: historyKey) }
    else { store.set(data, forKey: historyKey) }
    #if os(iOS)
    writeProgress(historyKey, entries: data)
    #endif
  }

  #if !os(tvOS)
  func removalScope(for id: String) -> String {
    let knownToSite = historyKey.flatMap { store.data(forKey: $0 + ".baseline") }
      .flatMap { try? JSONDecoder().decode(ProgressSnapshot.self, from: $0) }?
      .entries.contains { $0.id == id } == true
    if syncEnabled {
      return knownToSite
        ? "将清除本机进度并同步到站点。其他设备同步后也会移除这条记录。"
        : "将清除本机进度。其他设备上尚未同步的记录可能会保留。"
    }
    return knownToSite
      ? "只清除本机的这条进度。若站点仍保留记录，再次同步时可能恢复。"
      : "只清除本机的这条进度。"
  }

  func forget(_ id: String) {
    guard !busy, !syncBusy, recent.contains(where: { $0.id == id }) else { return }
    guard prepareRemoval(id) else { return }
    removePosition(id)
  }

  private func prepareRemoval(_ id: String) -> Bool {
    // A local-only removal must not become a deletion on the next merge.
    if !syncEnabled, let historyKey {
      let key = historyKey + ".baseline"
      if let data = store.data(forKey: key) {
        do {
          let previous = try JSONDecoder().decode(ProgressSnapshot.self, from: data)
          let retained = ProgressSnapshot(revision: previous.revision, entries: previous.entries.filter { $0.id != id })
          store.set(try JSONEncoder().encode(retained), forKey: key)
        } catch {
          syncMessage = "无法读取同步记录，已保留本机进度。"
          return false
        }
      }
    }
    if syncEnabled, let historyKey,
       let data = store.data(forKey: historyKey + ".baseline"),
       let previous = try? JSONDecoder().decode(ProgressSnapshot.self, from: data),
       previous.entries.contains(where: { $0.id == id }) {
      let key = historyKey + ".pendingRemovals"
      var pending = Set(store.stringArray(forKey: key) ?? [])
      pending.insert(id)
      store.set(pending.sorted(), forKey: key)
    }
    return true
  }
  #endif

  func removePosition(_ id: String) {
    guard recent.contains(where: { $0.id == id }) else { return }
    recent.removeAll { $0.id == id }
    persist()
    #if os(iOS)
    // No player dismissal follows a deletion from the library.
    finishProgressWrites()
    #endif
  }

  func save(_ work: Work, choice: Selection, seconds: Double, duration: Double, source: Service, replacing prior: OnlineResume? = nil) {
    guard service === source, viewer != nil, seconds.isFinite, duration.isFinite,
      seconds >= 0, duration > 0, duration < 1e10 else { return }
    if seconds >= duration - 0.5 { removePosition(choice.key); return }
    guard seconds >= 1 else { return }
    #if os(iOS)
    let previousCompletions = finishedShorts.count
    if !finishedShorts.isEmpty && work.metadata?.catalogSection == "extras" {
      let asset = ShortCompletion.digest(work.id)
      finishedShorts.removeAll { $0.asset == asset }
    }
    #endif
    if let first = recent.first, first.id == choice.key, first.line == choice.line,
      first.seconds == seconds, first.duration == duration {
      #if os(iOS)
      if previousCompletions != finishedShorts.count { persist() }
      #endif
      return
    }
    let current = work.shortEpisode(at: seconds, in: choice.key)
    let label = current.flatMap { episode -> String? in
      let text = episode.label.components(separatedBy: .controlCharacters).joined(separator: " ")
      return text.utf16.count <= 512 ? text : episode.number.map { "第 \($0) 集" }
    } ?? work.variants?.first { $0.id == choice.key }?.label
    let entry = OnlineResume(assetKey: work.assetKey, publicId: work.publicId, name: work.name,
      id: choice.key, episode: label,
      line: choice.line, seconds: seconds, duration: duration)
    #if !os(tvOS)
    if work.metadata?.catalogSection == "extras" {
      // Single-episode files also need a local channel marker for membership changes.
      rememberChapters(work, for: entry)
      let part = work.shortProgress(in: choice.key, at: seconds, duration: duration)
      chapterPositions[entry.id] = ChapterPosition(asset: entry.assetKey, position: seconds,
        length: duration, elapsed: part?.elapsed ?? seconds, duration: part?.duration ?? duration, episode: label)
    }
    #endif
    #if os(iOS)
    seriesPositions[entry.id] = seriesPosition(work, for: entry)
    if work.metadata?.catalogSection == "extras", work.destination == .library {
      ordinaryShorts.insert(work.assetKey)
    }
    #endif
    // Move only the unchanged checkpoint once its replacement is playable.
    // A failed grant or a newer position from another device keeps the old row.
    let previous = prior.flatMap { saved -> OnlineResume? in
      guard saved.assetKey == work.assetKey, recent.contains(saved),
            work.alternateStart(from: saved.id, to: choice.key, at: saved.seconds) != nil else { return nil }
      #if !os(tvOS)
      guard prepareRemoval(saved.id) else { return nil }
      #endif
      return saved
    }
    recent = [entry] + recent.filter { $0.id != choice.key && $0 != previous }.prefix(49)
    persist()
  }

  #if !os(tvOS)
  private var loginSiteKey: String {
    #if targetEnvironment(simulator) && DEBUG
    if let port = ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"] { return "fixture.login." + port }
    #endif
    return "wwp.login.site.v1"
  }

  #endif
  #if os(iOS) || os(macOS)
  #if os(macOS)
  @Published var keepMacLogin = false
  @Published var macLoginSaveFailed = false
  #endif
  private var triedRestore = false
  private var restoreRequest: Task<Viewer, Error>?

  func cancelRestore() {
    restoreRequest?.cancel()
  }
  @Published private(set) var restoringLogin = false
  @Published private(set) var retryRestore = false
  private(set) var restoreCancelled = false
  private(set) var loginStorageUnavailable = false

  private var emailMemberID: String?

  #if os(iOS)
  private var loginMarker: URL? {
    guard store === UserDefaults.standard else { return nil }
    return URL.applicationSupportDirectory.appendingPathComponent("LoginMarkers", isDirectory: true)
      .appendingPathComponent(loginSiteKey.replacingOccurrences(of: "/", with: "_"))
  }

  // Only the site goes on disk. The session and member binding stay in Keychain.
  private func writeLoginMarker(_ savedSite: LibrarySite?) {
    guard let url = loginMarker else { return }
    // An empty marker overrides a stale preference if termination interrupts logout.
    let data = Data((savedSite?.rawValue ?? "").utf8)
    if (try? Data(contentsOf: url)) == data { return }
    do {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    } catch {
      try? FileManager.default.removeItem(at: url)
    }
  }
  #endif

  private var savedLoginSite: LibrarySite? {
    #if os(iOS)
    if let url = loginMarker, let raw = try? String(contentsOf: url, encoding: .utf8) {
      return LibrarySite(rawValue: raw)
    }
    #endif
    return store.string(forKey: loginSiteKey).flatMap(LibrarySite.init(rawValue:))
  }

  private func clearLoginMarker() {
    #if os(iOS)
    writeLoginMarker(nil)
    #endif
    store.removeObject(forKey: loginSiteKey)
  }

  private func persistConfirmedLogin() {
    #if os(macOS)
    guard keepMacLogin else { return }
    #endif
    if service.saveLogin(emailMemberID: emailMemberID) {
      #if os(iOS)
      #if DEBUG && targetEnvironment(simulator)
      if service.origin.host == "127.0.0.1", ProcessInfo.processInfo.arguments.contains("-simulateMissingContainer") {
        if let marker = loginMarker { try? FileManager.default.removeItem(at: marker) }
        store.removeObject(forKey: loginSiteKey)
        return
      }
      #endif
      writeLoginMarker(site)
      #if DEBUG && targetEnvironment(simulator)
      if service.origin.host == "127.0.0.1", ProcessInfo.processInfo.arguments.contains("-skipLoginPreference") { return }
      #endif
      #endif
      store.set(site.rawValue, forKey: loginSiteKey)
    } else {
      #if os(macOS)
      macLoginSaveFailed = true
      #endif
    }
  }

  private func forgetLogin() {
    emailMemberID = nil
    #if os(macOS)
    if store.string(forKey: loginSiteKey) != nil { service.clearLogin() }
    #else
    service.clearLogin()
    #endif
    clearLoginMarker()
    retryRestore = false
  }

  #endif
  #if !os(tvOS)
  private func loginWaitKey(_ site: LibrarySite) -> String {
    loginSiteKey + ".retry." + site.rawValue
  }

  fileprivate func rememberLoginWait(from source: Service? = nil) {
    guard let deadline = (source ?? service).loginDeadline, deadline > .now else { return }
    loginHolds[site] = deadline
    // Only the absolute expiry crosses launches. Use a monotonic clock while running.
    let remaining = ContinuousClock.now.duration(to: deadline).components
    let seconds = Double(remaining.seconds) + Double(remaining.attoseconds) / 1e18
    store.set(Date(timeIntervalSinceNow: seconds), forKey: loginWaitKey(site))
  }

  #endif
  #if os(iOS) || os(macOS)
  func resumeLogin() async {
    guard !busy, viewer == nil, !triedRestore || retryRestore else { return }
    triedRestore = true
    defer { restoringLogin = false }
    var candidate = savedLoginSite
    #if os(iOS)
    // A missing container can coexist with a device-bound Keychain session.
    // Never override a logout tombstone or an unrecognized site marker.
    if candidate == nil, store === UserDefaults.standard, service.emailOnly,
       let marker = loginMarker, !FileManager.default.fileExists(atPath: marker.path),
       store.object(forKey: loginSiteKey) == nil {
      let probe = Service(site: .cloud)
      switch probe.loadLogin() {
      case .loaded(let id) where id?.isEmpty == false:
        candidate = .cloud
      case .unavailable:
        loginStorageUnavailable = true
        retryRestore = true
        return
      case .loaded, .expired:
        probe.clearLogin()
      case .missing:
        break
      }
    }
    #endif
    guard let savedSite = candidate else { return }
    guard savedSite == .cloud || !service.emailOnly else {
      message = "请使用邮箱和密码重新登录。"
      return
    }
    if let deadline = loginHolds[savedSite], deadline > .now {
      if site != savedSite { site = savedSite; service = Service(site: savedSite) }
      retryRestore = true
      return
    }
    let source = Service(site: savedSite)
    site = savedSite
    service = source
    loginStorageUnavailable = false
    restoreCancelled = false
    #if DEBUG && targetEnvironment(simulator)
    let simulateLock = !retryRestore && source.origin.host == "127.0.0.1"
      && ProcessInfo.processInfo.arguments.contains("-simulateLockedLogin")
    let read: Service.LoginRead = simulateLock ? .unavailable : source.loadLogin()
    #else
    let read = source.loadLogin()
    #endif
    let savedEmailID: String?
    switch read {
    case .unavailable:
      loginStorageUnavailable = true
      retryRestore = true
      return
    case .expired, .missing:
      if read == .expired { source.clearLogin() }
      clearLoginMarker()
      retryRestore = false
      #if os(macOS)
      keepMacLogin = false
      #endif
      message = "上次登录已失效，请重新登录。"
      credentialError = true
      return
    case .loaded(let id):
      savedEmailID = id
    }
    #if os(macOS)
    keepMacLogin = true
    #endif
    busy = true
    restoringLogin = true
    retryRestore = false
    message = nil
    #if os(iOS)
    let request = Task { try await source.check(retryConfirmation: true) }
    #else
    let request = Task { try await source.check() }
    #endif
    restoreRequest = request
    defer { restoreRequest = nil; busy = false }
    do {
      let member = try await withTaskCancellationHandler {
        try await request.value
      } onCancel: { request.cancel() }
      guard !request.isCancelled else { throw CancellationError() }
      guard service === source else { return }
      guard !member.csrfToken.isEmpty else { throw ServiceError.invalid }
      // Older keychain entries contain only the cookie. Confirm the account
      // type before restoring any history or exposing the catalog.
      if source.emailOnly && !member.permitsEmailRestore(boundTo: savedEmailID) {
        reset("请使用邮箱和密码重新登录。")
        source.abandonLogin(member.csrfToken)
        return
      }
      emailMemberID = source.emailOnly ? member.member?.id : savedEmailID
      await acceptLogin(member)
    } catch {
      guard service === source else { return }
      if error as? ServiceError == .expired {
        expireSession()
      } else {
        rememberLoginWait()
        service = Service(site: site)
        restoreCancelled = request.isCancelled
        retryRestore = true
      }
    }
  }
  #endif

  private func acceptLogin(_ signedIn: Viewer) async {
    restore(signedIn)
    #if !os(tvOS)
    restrictedDigests = Set(store.array(forKey: restrictionKey) as? [Data] ?? [])
    protectHistory(signedIn)
  #endif
  #if os(iOS) || os(macOS)
    persistConfirmedLogin()
    #endif
    viewer = signedIn
    #if !os(tvOS)
    if canSync, let historyKey, store.bool(forKey: historyKey + ".enabled") {
      syncEnabled = true
      // Publishing the viewer replaces the sign-in view and may cancel its task.
      // Finish the initial sync under the authenticated session's ownership.
      let source = service
      await Task {
        guard service === source else { return }
        await syncProgress()
      }.value
    }
    #endif
  }

  func select(_ target: LibrarySite) {
    guard !busy, viewer == nil, target != site else { return }
    #if os(iOS) || os(macOS)
    guard target == .cloud || !service.emailOnly else { return }
    #endif
    reset(nil)
    site = target
    service = Service(site: target)
  }

  func login(email: String?, secret: String, replacement: String? = nil, onSignedIn: () -> Void = {}) async {
    guard !busy else { return }
    #if !os(tvOS)
    if let loginDeadline, loginDeadline > .now { return }
    let window = setupWindow
    #endif
    busy = true
    message = nil
    defer {
      confirmingLogin = false
      busy = false
    }
    do {
      deviceLimit = nil
      let signedIn = try await service.login(email: email, secret: secret, replacement: replacement) {
        self.confirmingLogin = true
      }
      if Task.isCancelled {
        service.abandonLogin(signedIn.csrfToken)
        throw CancellationError()
      }
      onSignedIn()
      #if os(iOS) || os(macOS)
      forgetLogin()
      if email != nil && signedIn.member?.emailAccount != false { emailMemberID = signedIn.member?.id }
  #endif
  #if !os(tvOS)
      setupDeadline = signedIn.needsParentPIN && window == setupWindow ? .now.advanced(by: .seconds(120)) : nil
  #endif
  #if os(iOS)
      signedInEmail = email
      expiredEmail = nil
      #endif
      await acceptLogin(signedIn)
    } catch let limit as DeviceLimit {
      if !Task.isCancelled { deviceLimit = limit }
    } catch {
      #if !os(tvOS)
      rememberLoginWait()
      #endif
      service = Service(site: site)
      if Task.isCancelled { return }
      if let network = error as? URLError {
        switch network.code {
        case .timedOut: message = "连接影库超时，请稍后重试。"
        case .networkConnectionLost: message = "登录时连接中断，请在网络恢复后重试。"
        case .notConnectedToInternet: message = "当前设备未联网，请检查网络连接。"
        default: message = "无法连接影库，请检查网络。"
        }
      } else if error as? ServiceError == .expired {
        #if (os(iOS) && !(DEBUG && targetEnvironment(simulator))) || (os(macOS) && !WWP_LOCAL_TESTS)
        message = "邮箱或密码不正确，请重新输入。"
        #else
        message = "通行码无效，请重新输入。"
        #endif
      } else {
        message = error.localizedDescription
      }
      switch error {
      case LoginIssue.credentials, LoginIssue.invalidEmailInput, ServiceError.expired:
        credentialError = true
      default: break
      }
    }
  }

  func refreshAccess(from source: Service, for work: Work? = nil) async -> String? {
    guard source === service, !busy, let previous = viewer,
      work.map({ !previous.canPlay($0) }) ?? true,
      let id = previous.member?.id, !id.isEmpty else { return nil }
    busy = true
    defer { busy = false }
    do {
      let updated = try await source.check()
      guard source === service else { return nil }
      guard updated.role == previous.role, updated.member?.id == id else {
        reset("登录账号已变化，请重新登录。")
        return nil
      }
      guard let allowed = updated.member?.canPlay, !updated.csrfToken.isEmpty else {
        throw ServiceError.invalid
      }
      #if os(iOS) || os(macOS)
      if source.emailOnly && updated.member?.emailAccount == false {
        reset("请使用邮箱和密码重新登录。")
        source.abandonLogin(updated.csrfToken)
        return nil
      }
      if updated.member?.emailAccount == false { emailMemberID = nil }
      // auth/check can extend the idle deadline even when access has not changed.
      persistConfirmedLogin()
      #endif
      #if !os(tvOS)
      protectHistory(updated)
      if updated.areas != previous.areas { lockParentGate() }
      #endif
      viewer = updated
      guard allowed else { return "尚未获得观看权限。" }
      if let work, !updated.canPlay(work) { return "当前会员权限不包含这部影片。" }
      #if !os(tvOS)
        if !syncEnabled, canSync, let historyKey, store.bool(forKey: historyKey + ".enabled") {
          await syncProgress(enable: true)
        }
      #endif
      return nil
    } catch {
      guard source === service, !Task.isCancelled else { return nil }
      if error as? ServiceError == .expired {
        expireSession()
        return nil
      }
      return "刷新失败，请稍后重试。"
    }
  }

  func logout() async {
    guard let viewer, !busy else { return }
    // Detach the local session before waiting for the old server to reply.
    let previous = service
    reset("本机已退出，正在等待服务器确认…")
    let signedOut = service
    var warning: String?
    do {
      try await previous.logout(viewer.csrfToken)
    } catch ServiceError.expired {
      // The server session is already gone.
    } catch {
      warning = "已清除本机登录。服务器未确认退出，请在网页端检查会话。"
    }
    guard service === signedOut, self.viewer == nil, !busy else { return }
    message = warning
  }

  func expireSession() {
    #if os(iOS)
    let address = signedInEmail
    #endif
    reset(service.sessionEndMessage ?? ServiceError.expired.localizedDescription)
    #if os(iOS)
    expiredEmail = address
    #endif
  }

  func reset(_ reason: String?) {
    #if os(macOS)
    MacDownloads.shared.pause()
    #endif
    #if !os(tvOS)
    lockParentGate()
    classifications.removeAll()
    restrictedDigests.removeAll()
    rechecked.removeAll()
    ordinaryShorts.removeAll()
    knownShorts.removeAll()
    attemptedHistory.removeAll()
    unrecognized.removeAll()
  #endif
  #if os(macOS)
    forgetLogin()
    keepMacLogin = false
    macLoginSaveFailed = false
  #endif
  #if os(iOS)
    forgetLogin()
    titleRates.removeAll()
    autoplayWorks.removeAll()
    finishedShorts.removeAll()
    shortCorrections.removeAll()
    signedInEmail = nil
    expiredEmail = nil
    #endif
    #if !os(tvOS)
      syncEnabled = false
      unconfirmedProgress = nil
      syncMessage = nil
      syncBusy = false
      syncAgain = false
      syncConflict = nil
      shelf = nil
      shelfMessage = nil
      shelfBusy = false
    #endif
    recent = []
    #if !os(tvOS)
    chapterPositions = [:]
    chapterMaps = [:]
    #if os(iOS)
    seriesPositions = [:]
    seriesMaps = [:]
    #endif
    #endif
    historyKey = nil
    viewer = nil
    service = Service(site: site)
    message = reason
  }
}

#if os(iOS) || os(macOS)
private struct LoginRestoreProgress: View {
  let cancel: () -> Void
  @State private var started = ContinuousClock.now

  var body: some View {
    VStack(spacing: 18) {
      ProgressView("正在恢复登录…").font(.headline).accessibilityIdentifier("restoringLogin")
      Button("取消", action: cancel)
        .buttonStyle(.bordered).controlSize(.large).accessibilityIdentifier("cancelRestore")
      TimelineView(.periodic(from: .now, by: 1)) { _ in
        let seconds = started.duration(to: .now).components.seconds
        // Reserve space so the cancel button stays under the finger as the hint appears.
        let hint = Text("已等待 \(seconds) 秒\n取消后仍可重试恢复登录")
          .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
          .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        if seconds >= 5 {
          hint.accessibilityIdentifier("restoreWaiting")
        } else {
          hint.hidden().accessibilityHidden(true)
        }
      }
    }
    .padding().frame(maxWidth: 420)
    #if os(iOS)
    .navigationTitle("登录影库")
    .navigationBarTitleDisplayMode(.inline)
    #else
    .navigationTitle("在线影视库")
    #endif
  }
}
#endif

struct OnlineLibrary: View {
  #if os(macOS)
    @ObservedObject var account: Account
  #else
    @StateObject private var account = Account()
  #endif
  #if os(iOS)
    @Environment(\.isSceneCaptured) private var captured
    @Environment(\.scenePhase) private var libraryPhase
    @Environment(\.verticalSizeClass) private var loginHeight
    @Environment(\.horizontalSizeClass) private var loginWidth
    @Environment(\.dynamicTypeSize) private var loginType
    // A new navigation stack can appear before onChange clears the old destination.
    private struct ShelfDestination: Hashable {
      let route: ZoneRoute
      let id = UUID()
    }
    @State private var shelfDestination: ShelfDestination?
  #elseif os(macOS)
    @State private var showShelf = false
  #endif
  private enum LoginField { case email, secret }
  @FocusState private var loginFocus: LoginField?
  #if (os(iOS) && !(DEBUG && targetEnvironment(simulator))) || (os(macOS) && !WWP_LOCAL_TESTS)
  private let useEmail = true
  #else
  @State private var useEmail = true
  @State private var showConnection = false
  private var allowLoginOptions: Bool {
    #if os(iOS) || os(macOS)
    !account.service.emailOnly
    #else
    true
    #endif
  }
  #endif
  @State private var email = ""
  @State private var secret = ""
  @State private var loginTask: Task<Void, Never>?
  @State private var loginStarted: Date?

  private var canSubmit: Bool {
    !account.busy && !secret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (!useEmail || !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  private var loginInToolbar: Bool {
    #if os(iOS)
    loginHeight == .compact || (loginType.isAccessibilitySize && account.service.emailOnly)
    #else
    false
    #endif
  }

  private var loginButton: some View {
    Button(action: submitLogin) {
      HStack {
        Spacer()
        if account.busy { ProgressView() } else { Text("登录").bold() }
        Spacer()
      }
    }.disabled(!canSubmit)
    .accessibilityIdentifier("login")
  }

  private func submitLogin() { submitLogin(replacement: nil) }

  private func submitLogin(replacement: String?) {
    guard loginTask == nil, canSubmit else { return }
    #if !os(tvOS)
    guard account.loginDeadline == nil else { return }
    #endif
    loginFocus = nil
    #if os(tvOS) || (DEBUG && targetEnvironment(simulator)) || WWP_LOCAL_TESTS
    showConnection = false
    #endif
    let credential = secret
    loginStarted = Date()
    let address = useEmail ? email.trimmingCharacters(in: .whitespacesAndNewlines) : nil
    loginTask = Task {
      await account.login(email: address, secret: credential, replacement: replacement) {
        email = ""
        secret = ""
      }
      loginStarted = nil
      loginTask = nil
    }
  }

  #if os(iOS) || os(macOS)
  private func loginCountdown(_ deadline: ContinuousClock.Instant) -> some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let seconds = max(1, Int(ContinuousClock.now.duration(to: deadline).components.seconds) + 1)
      Text(account.retryRestore ? "\(seconds) 秒后可重试恢复登录" : "\(seconds) 秒后可重新登录").monospacedDigit()
        .frame(maxWidth: .infinity).accessibilityIdentifier("loginCooldown")
    }
  }

  private var restoreSection: some View {
    Section {
      VStack(alignment: .leading, spacing: 12) {
        Label(account.restoreCancelled ? "已取消恢复登录" : "暂时无法确认登录状态", systemImage: "person.crop.circle")
          .font(.headline)
        Text(account.loginStorageUnavailable ? "暂时无法读取钥匙串，请解锁设备或允许访问后重试。" : "恢复上次登录无需重新输入密码。")
          .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("restoreHint")
        if let deadline = account.loginDeadline {
          if !loginInToolbar { loginCountdown(deadline).frame(minHeight: 44) }
        } else {
          Button {
            // The draft belongs to manual sign-in. Removing populated fields
            // during a session check can trigger a spurious iOS password save.
            let draft = (email, secret)
            email = ""
            secret = ""
            loginFocus = nil
            Task {
              await account.resumeLogin()
              if account.viewer == nil {
                (email, secret) = draft
              }
            }
          } label: {
            Label("重试恢复登录", systemImage: "arrow.clockwise")
              .frame(maxWidth: .infinity, minHeight: 36)
          }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("retryRestore")
        }
      }
      .padding(.vertical, 4)
    }.disabled(account.busy)
  }
  #endif

  @ViewBuilder private var loginStatus: some View {
    if account.busy, let loginStarted {
      TimelineView(.periodic(from: loginStarted, by: 1)) { tick in
        let seconds = max(0, Int(tick.date.timeIntervalSince(loginStarted)))
        let progress = account.confirmingLogin ? "正在确认登录状态" : "正在登录"
        Text(seconds < 5 ? progress + "…" : progress + "，首次启动可能较慢。已等 \(seconds) 秒")
          .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
          .accessibilityIdentifier("loginWaiting")
      }
    }
    if let message = account.message {
      Text(message).foregroundStyle(.orange)
    }
  }

  @ViewBuilder private func loginInput<Content: View>(_ field: LoginField, text: Binding<String>,
    @ViewBuilder content: () -> Content) -> some View {
    #if os(iOS)
    HStack(spacing: 4) {
      content()
      if useEmail && !text.wrappedValue.isEmpty {
        Button {
          text.wrappedValue = ""
          loginFocus = field
        } label: {
          Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(field == .email ? "清空邮箱地址" : "清空密码")
        .accessibilityIdentifier(field == .email ? "clearLoginEmail" : "clearLoginPassword")
      }
    }
    .frame(minHeight: 44)
    .onChange(of: text.wrappedValue) { account.editedCredentials() }
    #else
    content()
    #endif
  }

  private var loginForm: some View {
    Form {
      #if os(iOS)
      if !loginInToolbar && !loginType.isAccessibilitySize && !account.retryRestore && account.service.emailOnly {
        HStack(spacing: 12) {
          Image("brand").resizable().frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
          Text("WWP").font(.system(size: 30, weight: .bold, design: .rounded))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, loginWidth == .regular ? 28 : 4)
        .listRowBackground(Color.clear)
        .accessibilityIdentifier("loginBrand")
      }
      #endif
      #if os(iOS) || os(macOS)
      if account.retryRestore { restoreSection }
      #endif
      Section {
        #if os(tvOS) || (DEBUG && targetEnvironment(simulator)) || WWP_LOCAL_TESTS
        if allowLoginOptions {
          Picker("登录方式", selection: $useEmail) {
            Text("邮箱").tag(true)
            Text("通行码").tag(false)
          }.pickerStyle(.segmented).onChange(of: useEmail) {
            loginFocus = nil
            email = ""
            secret = ""
          }
        }
        #endif
        if useEmail {
          loginInput(.email, text: $email) {
            TextField("邮箱地址", text: $email).accessibilityIdentifier("email")
              #if os(iOS)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never)
              #endif
              .autocorrectionDisabled().textContentType(.username)
              .focused($loginFocus, equals: .email).submitLabel(.next)
              .onSubmit { loginFocus = .secret }
          }
        }
        #if (os(iOS) && !(DEBUG && targetEnvironment(simulator))) || (os(macOS) && !WWP_LOCAL_TESTS)
        let secretLabel = "密码"
        #else
        let secretLabel = useEmail ? "密码" : "通行码"
        #endif
        loginInput(.secret, text: $secret) {
          SecureField(secretLabel, text: $secret)
            .textContentType(.password).accessibilityIdentifier("secret")
            .focused($loginFocus, equals: .secret).submitLabel(.go)
            .onSubmit(submitLogin)
        }
        #if os(macOS)
        Toggle("在此 Mac 上保持登录", isOn: $account.keepMacLogin)
          .accessibilityIdentifier("keepMacLogin")
        #endif
      } footer: {
        #if os(macOS)
        Text(account.keepMacLogin ? "有效会话存入钥匙串，退出登录后清除。不会保存密码。" : "登录仅在本次运行期间有效。")
        #elseif os(iOS)
        Text("本机保留有效登录，退出后清除。不会保存密码。")
        #else
        Text("登录仅在本次运行期间有效。")
        #endif
      }.disabled(account.busy)
      if !loginInToolbar { loginStatus }
      #if os(iOS) || os(macOS)
      if let deadline = account.loginDeadline {
        if !loginInToolbar && !account.retryRestore { loginCountdown(deadline) }
      } else if !loginInToolbar {
        loginButton
      }
      #else
      loginButton
      #endif
      if !loginInToolbar, account.busy, let loginTask {
        Button("取消登录", role: .cancel) { loginTask.cancel() }
          .accessibilityIdentifier("cancelLogin")
      }
      #if os(tvOS) || (DEBUG && targetEnvironment(simulator)) || WWP_LOCAL_TESTS
      if allowLoginOptions {
        Section {
          Button {
            showConnection.toggle()
          } label: {
            Label("连接设置", systemImage: showConnection ? "chevron.down" : "chevron.right")
          }.accessibilityIdentifier("connectionSettings")
          if showConnection {
            Picker(
              "站点",
              selection: Binding(
                get: { account.site },
                set: { site in
                  secret = ""
                  email = ""
                  account.select(site)
                })
            ) {
              ForEach(LibrarySite.allCases, id: \.self) { site in Text(site.rawValue).tag(site) }
            }.pickerStyle(.segmented)
            Text(account.service.origin.absoluteString).font(.footnote).foregroundStyle(.secondary)
          } else if account.site != .initial {
            Text("当前连接：" + account.site.rawValue).font(.footnote)
          }
        }.disabled(account.busy)
      }
      #endif
    }
    #if os(macOS)
      .formStyle(.grouped)
      .scrollContentBackground(.hidden)
      .safeAreaInset(edge: .top, spacing: 0) {
        VStack(spacing: 12) {
          Image(systemName: "film.stack").font(.system(size: 44, weight: .medium)).foregroundStyle(.mint)
          Text("WWP").font(.system(size: 32, weight: .bold, design: .rounded))
          Text("登录影库").font(.title3).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.vertical, 20)
      }
      .frame(maxWidth: 480, maxHeight: account.retryRestore ? 610 : 490)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(Color(nsColor: .windowBackgroundColor))

    #endif
    #if os(iOS)
    .scrollDismissesKeyboard(.interactively)
    .scrollContentBackground(.hidden)
    .frame(maxWidth: loginWidth == .regular ? 520 : .infinity)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(uiColor: .systemGroupedBackground))
    .navigationTitle("登录影库")
    .navigationBarTitleDisplayMode(.inline)
    #else
    .navigationTitle("在线影视库")
    #endif
    .sheet(item: $account.deviceLimit) { limit in
      DeviceChoiceSheet(limit: limit) { choice in
        account.deviceLimit = nil
        if let choice { submitLogin(replacement: choice) }
        else { secret = "" }
      }
    }
    #if !os(tvOS)
    .task(id: account.loginDeadline) {
      guard let deadline = account.loginDeadline else { return }
      do { try await ContinuousClock().sleep(until: deadline) } catch { return }
      account.finishLoginWait(deadline)
    }
  #endif
  #if os(iOS)
    .safeAreaInset(edge: .top, spacing: 0) {
      if loginInToolbar {
        VStack(spacing: 4) {
          loginStatus
          if let deadline = account.loginDeadline {
            loginCountdown(deadline)
          }
        }
        .font(.callout)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
      }
    }
    .toolbar {
      if loginInToolbar {
        ToolbarItem(placement: .topBarLeading) {
          if account.busy, let loginTask {
            Button("取消登录", role: .cancel) { loginTask.cancel() }
              .accessibilityIdentifier("cancelLogin")
          } else if account.loginDeadline == nil {
            Button("登录", action: submitLogin)
              .disabled(!canSubmit)
              .accessibilityIdentifier("login")
          }
        }
      }
      ToolbarItem(placement: .topBarTrailing) { PlaybackHelpButton() }
    }
    .onAppear {
      if let address = account.takeExpiredEmail(), useEmail {
        email = address
        secret = ""
      }
    }
    .onDisappear { loginFocus = nil }
    #else
    .onDisappear {
      secret = ""
      email = ""
    }
    #endif
  }

  #if !os(tvOS)
  private var routedLibrary: some View {
    Group {
      switch account.route {
      case .challenge:
        ParentGate(lockID: account.lockID, account: account).id(account.lockID)
      case .picker:
        ParentViewport {
          VStack(spacing: 20) {
            Text("选择专区").font(.title2.bold())
            ForEach(account.viewer?.areas ?? [], id: \.self) { area in
              Button(area.title) { account.select(area) }
                .buttonStyle(.borderedProminent).accessibilityIdentifier("zone-" + area.rawValue)
            }
            Button("返回普通片库") { account.lockParentGate() }
          }
        }
      case .library, .area:
        #if os(iOS)
        if let viewer = account.viewer, account.zone == nil {
          MobileSections(account: account, viewer: viewer, home: libraryContent)
            .id(ObjectIdentifier(account.service))
        } else {
          libraryContent.id(account.route)
        }
        #else
        libraryContent.id(account.route)
        #endif
      }
    }
  }
  #endif

  var body: some View {
    #if !os(tvOS)
    #if os(iOS)
    Group {
      if captured && account.requiresParentPIN {
        ParentViewport {
          VStack(spacing: 20) {
            Image(systemName: "lock.fill").font(.largeTitle)
            Text("请先停止录屏或屏幕镜像，再进入专区。")
              .accessibilityIdentifier("privateCaptureNotice")
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-simulatePrivateCapture") {
              Button("停止模拟录屏") { simulatePrivateCapture(false) }
                .accessibilityIdentifier("endTestCapture")
            }
            #endif
            Button("返回普通片库") { account.lockParentGate() }
              .accessibilityIdentifier("cancelZone")
          }
        }
      } else {
        routedLibrary
      }
    }
    .onChange(of: captured && account.requiresParentPIN, initial: true) {
      if captured && account.requiresParentPIN { lockLibrary() }
    }
    .background(ParentPrivacyCover(enabled: account.viewer?.needsParentPIN == true))
    .onChange(of: libraryPhase) {
      if libraryPhase != .active { account.revokeSetupWindow() }
      // Opening the app switcher and returning to the same card can skip
      // background entirely. Leave an unfinished PIN challenge alone until background.
      if libraryPhase == .background ||
          (libraryPhase == .inactive && account.requiresParentPIN && !account.parentLocked) {
        lockLibrary()
      }
    }
    .onChange(of: account.route) { shelfDestination = nil }
    #else
    routedLibrary.onChange(of: account.route) { showShelf = false }
    #endif
    #else
    libraryContent
      #if DEBUG && targetEnvironment(simulator)
      .task {
        let env = ProcessInfo.processInfo.environment
        if account.service.origin.host == "127.0.0.1", let address = env["WWP_TEST_EMAIL"],
           let password = env["WWP_TEST_SECRET"], account.viewer == nil, !account.startedDeviceFixture {
          account.startedDeviceFixture = true
          email = address
          secret = password
          submitLogin()
        }
      }
      #endif
    #endif
  }

  #if os(iOS)
  private func lockLibrary() {
    guard account.viewer?.needsParentPIN == true else { return }
    shelfDestination = nil
    let wasPrivate = account.requiresParentPIN
    account.lockParentGate()
    if wasPrivate { account.openGate() }
  }
  #endif

  private var libraryContent: some View {
    NavigationStack {
      if let viewer = account.viewer {
        Catalog(account: account, service: account.service)
          #if !os(tvOS)
            .navigationTitle(account.zone?.title ?? "影视库")
          #else
            .navigationTitle("影视库")
          #endif
          #if !os(tvOS)
            #if os(iOS)
            .navigationDestination(item: $shelfDestination) { destination in
              if destination.route == account.route {
                MemberShelf(account: account, embedded: true, isPresented: {
                  shelfDestination == destination && account.route == destination.route
                }).id(destination.id)
              }
            }
            #else
            .sheet(isPresented: $showShelf) { MemberShelf(account: account).frame(minWidth: 720, minHeight: 500) }
            #endif
          #endif
          .toolbar {
            #if os(iOS)
            if account.zone != nil {
              if viewer.canUseShelf {
                ToolbarItem(placement: .topBarTrailing) {
                  Button { shelfDestination = ShelfDestination(route: account.route) } label: {
                    Label("专区片单", systemImage: "list.star")
                  }.disabled(account.shelfBusy).accessibilityIdentifier("openShelf")
                }
              }
              ToolbarItem(placement: .topBarTrailing) { ExitPrivateArea(account: account) }
            }
            #else
            ToolbarItem(placement: .navigation) {
              Text(viewer.member?.name ?? viewer.role).lineLimit(1)
            }
            #if os(macOS)
            ToolbarItem {
              SettingsLink { Label("播放缓存",systemImage:"internaldrive") }.help("管理播放缓存")
            }
            if account.zone != nil {
              ToolbarItemGroup {
                Button("专区片单") { showShelf = true }
                Button("退出专区") { account.lockParentGate() }
              }
            } else if viewer.canUseShelf {
              ToolbarItem {
                Button("在线片单") { showShelf = true }
                  .disabled(account.shelfBusy).accessibilityIdentifier("openShelf")
              }
            }
            #endif
            #if os(macOS)
            ToolbarItem { DeviceListButton(account: account) }
            ToolbarItem(placement: .primaryAction) {
              Button("退出登录") { Task { await account.logout() } }
                .disabled(account.busy).accessibilityIdentifier("logout")
            }
            #endif
            #endif
          }
      } else {
        #if os(iOS) || os(macOS)
        if account.restoringLogin {
          LoginRestoreProgress(cancel: account.cancelRestore)
        } else {
          loginForm
        }
        #else
        loginForm
        #endif
      }
    }
    // Expiry can arrive while a detail is pushed and a player covers it.
    // A new session must not inherit the previous member's navigation stack.
    // A failed sign-in replaces the HTTP session. Keep the login form alive
    // so a failed attempt can be retried without retyping either field.
    .id(account.viewer == nil ? nil : ObjectIdentifier(account.service))
    #if os(macOS)
      .task { await account.resumeLogin() }
      .alert("本次登录仅在应用运行期间有效", isPresented: $account.macLoginSaveFailed) {
        Button("知道了") {}
      } message: {
        Text("未能保存有效会话，下次打开应用时请重新登录。")
      }
    #endif
    #if os(iOS)
      .task { await account.resumeLogin() }
      .onChange(of: account.viewer == nil) {
        if account.viewer == nil { shelfDestination = nil }
      }
    #endif
  }
}

#if os(iOS)
private extension EnvironmentValues {
  @Entry var publicSearchHistory: Binding<RecentSearches>? = nil
}

private enum MobileSection: String, CaseIterable {
  case home, search, playing, discover, profile

  var title: String {
    switch self {
    case .home: "Home"
    case .search: "搜索"
    case .playing: "正在播放"
    case .discover: "发现"
    case .profile: "我的"
    }
  }

  var symbol: String {
    switch self {
    case .home: "house"
    case .search: "magnifyingglass"
    case .playing: "play.fill"
    case .discover: "safari"
    case .profile: "person"
    }
  }
}

private struct ZoneEntry: View {
  let account: Account
  let profile: Bool
  @Environment(\.playbackDock) private var dock
  @Environment(\.isSceneCaptured) private var captured
  @State private var confirming = false

  var body: some View {
    Button("专区", systemImage: profile ? "lock" : "lock.fill") {
      if dock?.request != nil { confirming = true }
      else { account.openGate() }
    }
    .accessibilityIdentifier(profile ? "profileZone" : "openZone")
    .alert(captured ? "请先停止录屏或屏幕镜像，再进入专区。" : "进入专区会停止当前播放",
           isPresented: $confirming) {
      Button(captured ? "知道了" : "取消", role: .cancel) {}
      if !captured {
        Button("停止播放并继续") {
          guard !captured else { return }
          account.openGate()
        }
      }
    }
    .onChange(of: captured) { confirming = false }
  }
}

private struct MobileSections<Home: View>: View {
  @Environment(\.dynamicTypeSize) private var dockType
  @Environment(\.horizontalSizeClass) private var dockWidth
  @ObservedObject var account: Account
  let viewer: Viewer
  let home: Home
  @StateObject private var dock = PlaybackDock()
  @State private var selection = MobileSection.home
  @State private var publicHistory = RecentSearches()
  @State private var shelf = false
  @State private var profileResume: Catalog.ResumeDestination?
  @State private var message: String?

  private struct MiniEpisode: Equatable {
    let requestID: UUID?
    let key: String
    let label: String
  }
  @State private var miniEpisode: MiniEpisode?
  @State private var miniPaused = false
  @State private var renewableGrant: Date?

  private var canRenewAddress: Bool {
    dock.minimized && !dock.interrupted && renewableGrant != nil && renewableGrant == dock.pendingGrant
  }

  private struct MiniRewind {
    let id = UUID()
    weak var item: AVPlayerItem?
    let origin: Double
    let target: Double
    let expires = ContinuousClock.now.advanced(by: .seconds(6))
  }
  @State private var miniRewind: MiniRewind?

  private var reversibleRewind: MiniRewind? {
    guard let rewind = miniRewind, let item = rewind.item,
          dock.minimized, dock.transportReady, !dock.interrupted,
          dock.speed == nil, dock.pauseReason == nil, !dock.canReconnect,
          item === dock.player?.currentItem, ContinuousClock.now < rewind.expires else { return nil }
    return rewind
  }

  private var visibleStop: PlaybackDock.StoppedSeries? {
    guard let notice = dock.stopped, account.service === notice.service,
          !account.requiresParentPIN, account.permits(notice.request.work),
          account.viewer?.canPlay(notice.request.work) == true else { return nil }
    return notice
  }

  private var playingSymbol: String {
    if visibleStop != nil { return "list.number" }
    if dock.interrupted { return dock.retryDelay == nil ? "exclamationmark.circle" : "hourglass" }
    if canRenewAddress || (dock.minimized && dock.canReconnect) { return "hourglass" }
    return dock.minimized && miniPaused ? "pause.fill" : MobileSection.playing.symbol
  }

  private var playingDestination: String {
    if let notice = visibleStop {
      return "手动选集，" + notice.request.work.name + "，" + notice.reason
    }
    if let request = dock.request {
      if let countdown = dock.retryCountdown { return "播放中断，" + countdown + "，" + request.work.name }
      if let title = dock.retryTitle { return "查看播放中断详情，" + request.work.name + "，" + title }
      if dock.interrupted { return "查看播放中断详情，" + request.work.name }
      var destination = (dock.minimized && miniPaused ? "已暂停，返回播放，" : "返回播放，") + request.work.name
      if dock.minimized, let miniEpisode, miniEpisode.requestID == request.id, miniEpisode.key == dock.currentKey {
        destination += "，" + miniEpisode.label
      }
      if canRenewAddress { destination += "，可重新获取地址" }
      else if dock.minimized && dock.canReconnect { destination += "，可手动重连" }
      return destination
    }
    if account.syncConflict != nil { return "最近播放，待处理进度冲突" }
    return account.visibleRecent.isEmpty && !account.hasProgressNotice ? "当前没有播放中的影片" : "最近播放"
  }

  private var bottomBar: some View {
    HStack(spacing: 0) {
      ForEach(MobileSection.allCases, id: \.self) { tab in
        let active = tab == selection
        Button {
          if tab == .playing, visibleStop != nil {
            dock.choosingAfterStop = true
            return
          }
          if tab == .playing, dock.request != nil {
            dock.minimized = false
            return
          }
          guard !active else { return }
          selection = tab
        } label: {
          VStack(spacing: 3) {
            Image(systemName: tab == .playing ? playingSymbol : tab.symbol)
              .symbolVariant(active ? .fill : .none)
              .font(.system(size: tab == .playing ? 15 : 20, weight: .semibold))
              .foregroundStyle(tab == .playing ? Color.black : active ? Color.mint : Color.secondary)
              .frame(width: 44, height: 28)
              .background(tab == .playing ? (dock.interrupted ? Color.orange : Color.mint) : Color.clear, in: Capsule())
            Text(tab.title).font(.caption2.weight(active ? .bold : .medium))
              .lineLimit(1).minimumScaleFactor(0.7)
              .foregroundStyle(active ? Color.mint : Color.secondary)
          }
          .frame(maxWidth: .infinity, minHeight: 54)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.title)
        .accessibilityValue(tab == .playing ? playingDestination : "")
        .accessibilityIdentifier("tab-" + tab.rawValue)
        .accessibilityAddTraits(active ? .isSelected : [])
      }
    }
    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    .frame(maxWidth: 760)
    .frame(maxWidth: .infinity)
    .padding(.vertical, 4)
    .background(.ultraThinMaterial)
    .overlay(alignment: .top) { Divider() }
  }

  var body: some View {
    TabView(selection: $selection) {
      home.toolbar(.hidden, for: .tabBar).tag(MobileSection.home)
      ForEach([MobileSection.search, .discover], id: \.self) { tab in
        NavigationStack {
          Catalog(account: account, service: account.service, mode: tab == .search ? .search : .discover)
            .navigationTitle(tab.title)
        }.toolbar(.hidden, for: .tabBar).tag(tab)
      }
      NavigationStack {
        if account.visibleRecent.isEmpty && !account.hasProgressNotice {
          ContentUnavailableView {
            Label("当前没有播放中的影片", systemImage: "play.circle")
          } actions: {
            Button("去发现影片") { selection = .discover }.buttonStyle(.borderedProminent)
              .accessibilityIdentifier("findMovie")
            RecentSyncButton(account: account, service: account.service)
          }.navigationTitle("正在播放")
        } else {
          ResumeList(title: "最近播放", account: account, service: account.service)
        }
      }.toolbar(.hidden, for: .tabBar).tag(MobileSection.playing)
      NavigationStack { profile }
        .toolbar(.hidden, for: .tabBar).tag(MobileSection.profile)
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 0) {
        if dock.minimized, let request = dock.request {
          miniBar(request.work)
        } else if let notice = visibleStop {
          StoppedSeriesBar(dock: dock, account: account, notice: notice).id(notice.request.id)
        }
        bottomBar
      }
    }
    .environment(\.publicSearchHistory, $publicHistory)
    .disabled(dock.request != nil && !dock.minimized)
    .accessibilityElement(children: .contain)
    .accessibilityHidden(dock.request != nil && !dock.minimized)
    .overlay {
      if let request = dock.request {
        MobilePlayerStage(dock: dock, account: account, viewer: viewer, request: request)
          .id(request.id)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .opacity(dock.minimized ? 0 : 1)
          .disabled(dock.minimized)
          .allowsHitTesting(!dock.minimized)
          .accessibilityElement(children: dock.minimized ? .ignore : .contain)
          .accessibilityHidden(dock.minimized)
          .ignoresSafeArea(.keyboard)
      }
    }
    .task(id: ObjectIdentifier(account.service)) {
      guard viewer.canUseShelf, !viewer.needsParentPIN, !account.requiresParentPIN, account.shelf == nil else { return }
      await account.syncShelf()
    }
    .environment(\.playbackDock, dock)
    .environment(\.minimizedAsset, dock.minimized ? dock.currentKey : nil)
    .onDisappear { dock.close() }
    .onChange(of: dock.stopped != nil && visibleStop == nil) { _, revoked in
      if revoked { dock.close() }
    }
    .onChange(of: dock.request.map { account.permits($0.work) && account.viewer?.canPlay($0.work) == true }) { _, permitted in
      if permitted == false { dock.close() }
    }
  }

  private func miniBar(_ work: Work) -> some View {
    TimelineView(.periodic(from: .now, by: 0.5)) { tick in
      let key = dock.currentKey ?? ""
      let active = dock.currentTime(for: work, key: key)
      // The new player clock reads zero until its initial seek completes.
      let seconds = active?.seconds ?? dock.requestedSeconds
      let progress = active.flatMap { work.miniProgress(key: key, seconds: $0.seconds, duration: $0.duration) }
      let chapter = progress?.episode ?? work.dockEpisode(key: key, at: seconds, duration: active?.duration)
      let episode = chapter ?? work.variants?.first { $0.id == key }?.label
      let title = [work.name, episode].compactMap { $0 }.joined(separator: " · ")
      let selectedEpisode = episode.flatMap { label -> MiniEpisode? in
        guard !label.isEmpty, chapter != nil || (work.variants?.count ?? 0) > 1 ||
                work.metadata?.catalogSection == "extras" else { return nil }
        return MiniEpisode(requestID: dock.request?.id, key: key, label: label)
      }
      let muted = !dock.interrupted && PlaybackDisplaySession.outputMuted
      let paused = dock.transportReady ? dock.player?.timeControlStatus == .paused : dock.pausePending || dock.pauseReason != nil
      let reason = paused ? dock.pauseReason?.compactReason : nil
      let elapsed = History.clock(progress?.elapsed ?? (seconds.isFinite ? max(0, seconds) : 0))
      let duration = progress.map { History.clock($0.duration) }
      let speed = dock.speed ?? (dock.transportReady ? nil : "— KB/s")
      let manualPause = paused && reason == nil && dock.transportReady
      let renewable = dock.pendingGrant.flatMap { started in
        !dock.interrupted && tick.date.timeIntervalSince(started) >= 8 ? started : nil
      }
      let waitingPaused = !dock.transportReady && dock.pausePending && reason == nil
      let pauseStatus = waitingPaused ? "已暂停" : reason
      let status = pauseStatus.map { $0 + " · " + (dock.transportReady ? elapsed : speed ?? elapsed) } ?? speed
      let timing = duration.map { elapsed + " / " + $0 } ?? elapsed
      let pauseTiming = manualPause ? "已暂停 · " + timing : timing
      let interruption = dock.retryCountdown.map { "播放中断，" + $0 } ?? "播放中断，" + (dock.retryTitle ?? "查看详情")
      let shortInterruption = dock.retryDelay.map { "\($0) 秒后可重试" } ?? dock.retryTitle ?? "播放中断"
      let spokenTime = duration.map { "总时长 " + $0 + "、" + elapsed } ?? elapsed
      let largeCompact = dockType.isAccessibilitySize && dockWidth == .compact
      HStack(spacing: 4) {
        Button { dock.minimized = false } label: {
          HStack(spacing: 12) {
            if (!largeCompact && reversibleRewind == nil) || muted || dock.interrupted || reason != nil || speed != nil {
              Group {
                if dock.interrupted {
                  Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                } else if reason != nil {
                  Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                } else if speed != nil {
                  FilmReel().scaleEffect(0.42)
                } else {
                  Image(systemName: paused ? "pause.circle" : "waveform").foregroundStyle(.mint)
                }
              }.font(.system(size: 21)).frame(width: 26, height: 26)
                .overlay(alignment: .bottomTrailing) {
                  if muted {
                    Image(systemName: "speaker.slash.fill").font(.system(size: 10, weight: .bold))
                      .foregroundStyle(.orange).frame(width: 17, height: 17)
                      .background(.regularMaterial, in: Circle()).offset(x: 5, y: 5)
                      .accessibilityHidden(true)
                  }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
              ViewThatFits(in: .horizontal) {
                Text(title).fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 1) {
                  Text(work.name).lineLimit(1).minimumScaleFactor(largeCompact ? 0.85 : 1)
                  if let episode {
                    Text(episode).font(.caption.bold()).lineLimit(1).truncationMode(.middle)
                  }
                }
              }.font(.subheadline.bold())
              ViewThatFits(in: .horizontal) {
                Text(dock.interrupted ? interruption : status ?? pauseTiming)
                  .fixedSize(horizontal: true, vertical: false)
                if let countdown = dock.retryCountdown {
                  Text(countdown).fixedSize(horizontal: true, vertical: false)
                }
                if !dock.interrupted, let speed {
                  // Keep the unit with the number when the loading controls take up the row.
                  let parts = speed.components(separatedBy: " ↓ ")
                  let source = parts.count == 2 ? parts[0] + " ↓" : nil
                  let state = waitingPaused || manualPause ? "暂停" : reason
                  VStack(alignment: .leading, spacing: 1) {
                    if state != nil || source != nil {
                      Text([state, source].compactMap { $0 }.joined(separator: " · "))
                        .fontWeight(.medium)
                    }
                    Text(parts.last ?? speed)
                  }
                  .lineLimit(1).minimumScaleFactor(0.5)
                  .fixedSize(horizontal: false, vertical: true)
                } else if dock.interrupted {
                  Text(shortInterruption).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                  VStack(alignment: .leading, spacing: 1) {
                    let state = paused ? dock.pauseReason?.narrowReason ?? "暂停" : nil
                    Text(state.map { $0 + " " + elapsed } ?? elapsed)
                    if let duration { Text("共 " + duration) }
                  }
                  .lineLimit(1).minimumScaleFactor(0.5)
                  .fixedSize(horizontal: false, vertical: true)
                }
              }
                .monospacedDigit().font(.caption).foregroundStyle(.secondary)
                .accessibilityIdentifier("miniElapsed")
            }
            Spacer(minLength: 0)
          }.frame(minHeight: 48).contentShape(Rectangle())
        }
        .accessibilityLabel(title + (muted ? "、已静音、" : "、") +
          (dock.interrupted ? interruption : (manualPause ? "已暂停、" : "") + (status ?? spokenTime)))
        .accessibilityValue(progress.map { $0.fraction.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        .accessibilityIdentifier("expandStream")
        if let started = renewable {
          Button {
            guard dock.minimized, dock.pendingGrant == started else { return }
            NotificationCenter.default.post(name: PlaybackDock.reconnectNotification, object: started)
          } label: {
            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
          }.accessibilityLabel("重新获取地址").accessibilityIdentifier("miniRenewAddress")
        } else if dock.canReconnect && !dock.interrupted {
          Button { dock.reconnect() } label: {
            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
          }.contentShape(.accessibility, Rectangle()).accessibilityLabel("立即重连").accessibilityIdentifier("miniReconnect")
        }
        if let retryTitle = dock.retryTitle {
          if let previous = dock.previousVersionTitle {
            Button { dock.requestRecovery(.previousVersion) } label: {
              Image(systemName: "arrow.uturn.backward").frame(width: 44, height: 44).contentShape(Rectangle())
            }.contentShape(.accessibility, Rectangle()).accessibilityLabel(previous).accessibilityIdentifier("miniReturnToVersion")
          }
          Button { dock.requestRecovery(.retry) } label: {
            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
          }.contentShape(.accessibility, Rectangle()).accessibilityLabel(retryTitle).accessibilityIdentifier("miniRetry")
            .disabled(dock.requestedAction != nil)
        } else if dock.interrupted {
          Button { dock.minimized = false } label: {
            Image(systemName: dock.retryDelay == nil ? "arrow.up.right.square" : "hourglass").frame(width: 44, height: 44).contentShape(Rectangle())
          }.contentShape(.accessibility, Rectangle()).accessibilityLabel("查看中断详情").accessibilityIdentifier("miniRecovery")
        } else if dock.transportReady {
          if let progress, speed == nil, reason == nil, !dock.canReconnect {
            if let rewind = reversibleRewind {
              Button {
                guard reversibleRewind?.id == rewind.id,
                      dock.currentTime(for: work, key: key) != nil else { return }
                miniRewind = nil
                dock.player?.jumpToTime(rewind.origin, source: .undo)
              } label: {
                Image(systemName: "arrow.uturn.backward.circle.fill").foregroundStyle(.mint)
                  .frame(width: 44, height: 44).contentShape(Rectangle())
              }.accessibilityLabel("撤销上次回退").accessibilityIdentifier("miniUndoRewind")
            }
            Button {
              guard dock.speed == nil, dock.pauseReason == nil, !dock.canReconnect,
                    let time = dock.currentTime(for: work, key: key) else { return }
              let target = work.rewindTarget(in: key, at: time.seconds, duration: time.duration)
              guard target < time.seconds else { return }
              dock.player?.jumpToTime(target, source: .miniRewind(origin: time.seconds))
            } label: {
              Image(systemName: "gobackward.10").frame(width: 44, height: 44).contentShape(Rectangle())
            }.contentShape(.accessibility, Rectangle()).accessibilityLabel("回退 10 秒")
              .accessibilityIdentifier("miniRewind").disabled(progress.elapsed < 0.01)
          }
          Button { dock.toggle() } label: {
            Image(systemName: paused ? "play.fill" : "pause.fill").frame(width: 44, height: 44).contentShape(Rectangle())
          }.contentShape(.accessibility, Rectangle()).accessibilityLabel(paused ? "播放" : "暂停").accessibilityIdentifier("miniToggle")
        } else if reason == nil {
          Button { dock.setLoadingPause(!dock.pausePending, fromMini: true) } label: {
            Image(systemName: dock.pausePending ? "play.fill" : "pause.fill")
              .frame(width: 44, height: 44).contentShape(Rectangle())
          }.contentShape(.accessibility, Rectangle()).accessibilityLabel(dock.pausePending ? "撤销等待期间的暂停" : "暂停")
            .accessibilityIdentifier("miniPauseLoading")
        }
        Button { dock.close() } label: {
          Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
        }.contentShape(.accessibility, Rectangle()).accessibilityLabel("停止播放").accessibilityIdentifier("miniClose")
      }
      .font(.system(size: 19, weight: .medium))
      .buttonStyle(.plain).padding(.leading, 18).padding(.trailing, 6)
      .padding(.top, 2)
      .frame(maxWidth: 760)
      .overlay(alignment: .top) {
        if let progress {
          GeometryReader { frame in
            Rectangle().fill(Color.mint)
              .frame(width: frame.size.width * progress.fraction)
          }
          .frame(height: 2)
          .background(.secondary.opacity(0.2))
          .allowsHitTesting(false)
          .accessibilityHidden(true)
        }
      }
      .frame(maxWidth: .infinity)
      .background(.regularMaterial)
      .onChange(of: renewable, initial: true) { renewableGrant = renewable }
      .onChange(of: paused, initial: true) { miniPaused = paused }
      .onChange(of: selectedEpisode, initial: true) { miniEpisode = selectedEpisode }
      .task(id: miniRewind?.id) {
        guard let rewind = miniRewind else { return }
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-externalSeekAfterRewind") {
          do { try await Task.sleep(for: .seconds(2)) } catch { return }
          guard reversibleRewind?.id == rewind.id else { return }
          // System controls can seek directly without an AVPlayer.manualJump.
          _ = await dock.player?.seek(to: CMTime(seconds: 18, preferredTimescale: 600),
                            toleranceBefore: .zero, toleranceAfter: .zero)
        }
        #endif
        try? await ContinuousClock().sleep(until: rewind.expires)
        if !Task.isCancelled, miniRewind?.id == rewind.id { miniRewind = nil }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVPlayer.manualJump)) { note in
        guard let player = note.object as? AVPlayer, player === dock.player else { return }
        if case let .miniRewind(origin) = note.userInfo?["source"] as? AVPlayer.JumpSource,
           let target = note.userInfo?["seconds"] as? Double {
          miniRewind = MiniRewind(item: player.currentItem, origin: origin, target: target)
        } else {
          miniRewind = nil
        }
      }
      .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.timeJumpedNotification)
        .receive(on: RunLoop.main)) { note in
        guard let rewind = miniRewind, let item = note.object as? AVPlayerItem,
              item === rewind.item else { return }
        // Allow the rewind's own seek and the first frames of resumed playback.
        if abs(item.currentTime().seconds - rewind.target) > 1 { miniRewind = nil }
      }
      .onDisappear { miniEpisode = nil; miniRewind = nil; renewableGrant = nil }
    }
  }

  private var profile: some View {
    List {
      Section {
        Label(viewer.member?.name ?? (viewer.role == "admin" ? "管理员" : "会员"), systemImage: "person.crop.circle")
          .font(.title3.bold())
        DeviceListButton(account: account)
        if viewer.member?.vipTypes != nil {
          Button("刷新观看权限") {
            let service = account.service
            Task {
              let result = await account.refreshAccess(from: service)
              guard account.service === service else { return }
              message = result ?? "观看权限已刷新"
            }
          }.disabled(account.busy || account.syncBusy).accessibilityIdentifier("refreshMemberAccess")
          if let message { Text(message).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("memberAccessNotice") }
        }
      }
      Section {
        NavigationLink {
          ResumeList(account: account, service: account.service)
        } label: { Label("观看历史", systemImage: "clock.arrow.circlepath") }
        .accessibilityIdentifier("profileHistory")
        if viewer.canUseShelf {
          Button { shelf = true } label: { Label("我的片单", systemImage: "list.star") }
            .disabled(account.shelfBusy).accessibilityIdentifier("profileShelf")
        }
        if viewer.needsParentPIN {
          ZoneEntry(account: account, profile: true)
        }
      }
      if account.canSync {
        Section("观看进度") {
          ProgressControls(account: account) { entry, film in
            profileResume = Catalog.ResumeDestination(entry: entry, verified: film)
          }.listRowInsets(EdgeInsets())
        }
      }
      Section {
        PlaybackHelpButton(identifier: "profilePlayback", showTitle: true)
        VStack(alignment: .leading, spacing: 4) {
          Text(PlaybackBuild.label).font(.footnote).foregroundStyle(.secondary)
          SigningExpiryLabel()
        }
      }
      Section {
        Button("退出登录", role: .destructive) { Task { await account.logout() } }
          .disabled(account.busy).accessibilityIdentifier("profileLogout")
      }
    }
    .contentMargins(.bottom, dock.minimized || visibleStop != nil ? 160 : 76, for: .scrollContent)
    .navigationTitle("我的")
      .navigationDestination(item: $profileResume) { destination in
        WorkDetail(account: account, service: account.service, work: destination.entry.work,
          resume: destination.entry, verified: destination.verified)
      }
      .navigationDestination(isPresented: $shelf) { MemberShelf(account: account, embedded: true, isPresented: { shelf }) }
  }
}

struct ExitPrivateArea: View {
  let account: Account
  var identifier = "lockLibrary"

  var body: some View {
    Button("退出专区", systemImage: "lock.fill") { account.lockParentGate() }
      .accessibilityIdentifier(identifier)
  }
}
#endif

enum CatalogSearchScope: String, CaseIterable {
  case all = "全部", library = "仅影视", shorts = "仅短剧"

  var channel: LibraryChannel { self == .shorts ? .extras : .recommended }
  var includesExtras: Bool { self == .all }

  func matches(_ work: Work) -> Bool {
    let short = work.metadata?.catalogSection == "extras"
    switch self {
    case .all: return true
    case .library: return !short
    case .shorts: return short
    }
  }

  var identifier: String {
    switch self {
    case .all: "searchAll"
    case .library: "searchLibrary"
    case .shorts: "searchShorts"
    }
  }
}

struct RecentSearches {
  struct Entry: Identifiable {
    let term: String
    let scope: CatalogSearchScope?
    var id: String { term }
    var label: String {
      guard let scope else { return term }
      return term + " · " + scope.rawValue
    }
  }

  private(set) var entries: [Entry] = []
  #if os(iOS)
  // Only the tabs still showing a deleted term lose permission to remember it.
  private var activeTerms: [Catalog.Mode: String] = [:]

  mutating func track(_ query: String, in mode: Catalog.Mode) {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    activeTerms[mode] = term.isEmpty || term.utf16.count > 120 ? nil : term
  }

  func canRemember(_ query: String, in mode: Catalog.Mode) -> Bool {
    activeTerms[mode] == query.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  #endif

  mutating func remove(_ entry: Entry) {
    #if os(iOS)
    activeTerms = activeTerms.filter { $0.value.caseInsensitiveCompare(entry.term) != .orderedSame }
    #endif
    entries.removeAll { $0.id == entry.id }
  }

  mutating func removeShortsOnly() {
    entries.removeAll { $0.scope == .shorts }
  }

  mutating func remember(_ query: String, scope: CatalogSearchScope? = nil) {
    let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !term.isEmpty, term.utf16.count <= 120 else { return }
    entries.removeAll { $0.term.caseInsensitiveCompare(term) == .orderedSame }
    entries.insert(Entry(term: term, scope: scope), at: 0)
    if entries.count > 8 { entries.removeLast() }
  }
}

#if !os(tvOS)
private extension View {
  @MainActor
  func resumeRemoval(_ selection: Binding<OnlineResume?>, account: Account, service: Service) -> some View {
    let removal = selection.wrappedValue
    return self
    .alert("清除观看进度？", isPresented: Binding(
      get: { selection.wrappedValue != nil }, set: { if !$0 { selection.wrappedValue = nil } }
    ), presenting: removal) { entry in
      Button("取消", role: .cancel) {}
      Button("清除", role: .destructive) {
        guard account.service === service, !account.syncBusy, !account.busy,
          account.visibleRecent.contains(entry) else { return }
        account.forget(entry.id)
        if account.syncEnabled {
          Task { if account.service === service { await account.syncProgress() } }
        }
      }
    } message: { entry in
      let progress = account.displayProgress(entry)
      let title = [entry.name, progress.episode, History.clock(progress.seconds)].compactMap { $0 }.joined(separator: " · ")
      Text(title + "\n" + account.removalScope(for: entry.id))
    }
  }
}
#endif

#if os(iOS)
private extension Work {
  func dockEpisode(key: String, at seconds: Double, duration: Double?) -> String? {
    let position = seconds.isFinite ? max(0, seconds) : 0
    if duration == nil, let part = displayChapters(in: key, duration: nil)?.progress(at: position) {
      return part.episode.label
    }
    return shortEpisode(at: position, in: key)?.label
  }

  func miniProgress(key: String, seconds: Double, duration: Double) -> (elapsed: Double, duration: Double, fraction: Double, episode: String?)? {
    let merged = displayChapters(in: key, duration: duration)?.progress(at: seconds)
    let part = merged?.time ?? shortProgress(in: key, at: seconds, duration: duration)
    let elapsed = part?.elapsed ?? seconds
    let total = part?.duration ?? duration
    guard elapsed.isFinite, total.isFinite, total > 0 else { return nil }
    return (elapsed, total, min(1, max(0, elapsed / total)), merged?.episode.label ?? shortEpisode(at: seconds, in: key)?.label)
  }
}
#endif

#if !os(tvOS)
private typealias ResumeTime = (seconds: Double, duration: Double, episode: String?)

private struct ResumeProgress<Content: View>: View {
  @ObservedObject var account: Account
  let entry: OnlineResume
  @ViewBuilder let content: (ResumeTime) -> Content
  #if os(iOS)
  @Environment(\.playbackDock) private var dock
  @Environment(\.minimizedAsset) private var minimizedAsset
  #endif

  var body: some View {
    let saved = account.displayProgress(entry)
    #if os(iOS)
    if minimizedAsset == entry.id, let dock, let work = dock.request?.work,
       work.assetKey == entry.assetKey, account.permits(work) {
      TimelineView(.periodic(from: .now, by: 0.5)) { _ in
        let active = dock.currentTime(for: work, key: entry.id)
        if let active, let part = work.miniProgress(key: entry.id, seconds: active.seconds, duration: active.duration) {
          content((part.elapsed, part.duration, part.episode ?? entry.episode))
        } else {
          content(saved)
        }
      }
    } else {
      content(saved)
    }
    #else
    content(saved)
    #endif
  }
}
#endif

#if os(iOS)
private struct QuickResumeButton: View {
  @Environment(\.playbackDock) private var dock
  @Environment(\.minimizedAsset) private var minimizedAsset
  @ObservedObject var account: Account
  let entry: OnlineResume
  let time: ResumeTime
  let play: () -> Void

  var body: some View {
    if account.viewer?.member?.canPlay != false {
      let returning = minimizedAsset == entry.id && dock?.request?.work.assetKey == entry.assetKey
      Button {
        if returning, let dock, dock.minimized, dock.currentKey == entry.id,
           let work = dock.request?.work, work.assetKey == entry.assetKey,
           account.permits(work), account.viewer?.canPlay(work) == true {
          dock.minimized = false
        } else {
          play()
        }
      } label: {
        Image(systemName: returning ? "arrow.up.left.and.arrow.down.right.circle.fill" : "play.circle.fill")
          .font(.title).foregroundStyle(.mint)
          .frame(width: 44, height: 44).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .disabled(account.syncBusy || account.busy)
        .accessibilityIdentifier("quickResume-" + entry.id)
        .accessibilityLabel([returning ? "返回播放" : "继续播放", entry.name, time.episode, History.clock(time.seconds)]
          .compactMap { $0 }.joined(separator: " · "))
    }
  }
}

private struct ClearProgressButton: View {
  @Environment(\.minimizedAsset) private var minimizedAsset
  @ObservedObject var account: Account
  let entry: OnlineResume
  @Binding var removal: OnlineResume?

  var body: some View {
    let active = minimizedAsset == entry.id
    let episode = account.displayProgress(entry).episode
    Button { removal = entry } label: {
      Image(systemName: "xmark.circle").frame(width: 44, height: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(.secondary)
      .disabled(active || account.syncBusy || account.busy)
      .accessibilityIdentifier("remove-" + entry.id)
      .accessibilityLabel(["清除进度", entry.name, episode].compactMap { $0 }.joined(separator: "，"))
      .accessibilityHint(active ? "请先关闭迷你播放器" : "需要确认")
      .help(active ? "请先关闭迷你播放器" : account.syncEnabled ? "同步清除这条观看进度" : "清除这条本机观看进度")
  }
}

private extension Account {
  var hasProgressNotice: Bool {
    syncEnabled && (syncBusy || syncMessage != nil || syncConflict != nil)
  }
}

private struct RecentSyncButton: View {
  @ObservedObject var account: Account
  let service: Service

  var body: some View {
    if account.syncEnabled && account.canSync && !account.hasProgressNotice {
      Button {
        Task { await account.refreshRecent(from: service) }
      } label: {
        Label("同步观看进度", systemImage: "arrow.clockwise")
      }.disabled(account.busy).accessibilityIdentifier("syncRecent")
    }
  }
}

private extension Account {
  func refreshRecent(from source: Service) async {
    guard source === service, syncEnabled, canSync, !busy, !syncBusy, syncConflict == nil else { return }
    await syncProgress()
  }
}

private struct ResumeList: View {
  @Environment(\.playbackDock) private var dock
  @Environment(\.dynamicTypeSize) private var historyType
  @Environment(\.minimizedAsset) private var minimizedAsset
  var title: String = "继续观看"
  @State private var quickEntry: OnlineResume?
  @ObservedObject var account: Account
  let service: Service
  @State private var query = ""
  @State private var selected: OnlineResume?
  @State private var editingSearch = false
  @State private var removal: OnlineResume?

  private var matches: [OnlineResume] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    guard !terms.isEmpty else { return account.visibleRecent }
    return account.visibleRecent.filter { entry in
      let title = entry.name.filter { !$0.isWhitespace }
      let episode = (account.displayProgress(entry).episode ?? "").filter { !$0.isWhitespace }
      return terms.allSatisfy { term in
        title.localizedStandardContains(term) || episode.localizedStandardContains(term)
      } || (title + episode).localizedStandardContains(terms.joined())
    }
  }

  var body: some View {
    records
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          RecentSyncButton(account: account, service: service).labelStyle(.iconOnly)
        }
      }
  }

  @ViewBuilder private var records: some View {
    if account.syncEnabled && account.canSync {
      history.refreshable {
        // Finish the merge even if the user changes tabs during the request.
        await Task { await account.refreshRecent(from: service) }.value
      }
    } else {
      history
    }
  }

  private func playbackStatus(for entry: OnlineResume) -> (title: String, icon: String, color: Color)? {
    guard minimizedAsset == entry.id, let dock, dock.minimized, dock.currentKey == entry.id,
          let work = dock.request?.work, work.assetKey == entry.assetKey, account.permits(work) else { return nil }
    if dock.interrupted {
      if let countdown = dock.retryCountdown {
        return ("播放中断 · " + countdown, "hourglass", .orange)
      }
      if let action = dock.retryTitle {
        return ("播放中断 · " + action, "arrow.clockwise", .orange)
      }
      return ("播放中断", "exclamationmark.circle.fill", .orange)
    }
    if dock.pauseReason != nil || (dock.transportReady ? dock.player?.timeControlStatus == .paused : dock.pausePending) {
      return ("已暂停", "pause.fill", .mint)
    }
    if dock.player?.timeControlStatus == .playing { return ("正在播放", "waveform", .mint) }
    return ("播放器已收起", "rectangle.inset.bottomthird.filled", .secondary)
  }

  @ViewBuilder
  private func historyAction(_ entry: OnlineResume) -> some View {
    if minimizedAsset == entry.id, let dock, dock.minimized, dock.currentKey == entry.id,
       let request = dock.request, request.work.assetKey == entry.assetKey,
       account.permits(request.work), account.viewer?.canPlay(request.work) == true,
       case let .retry(title, _) = dock.recovery {
      Button {
        guard dock.minimized, dock.request?.id == request.id, dock.currentKey == entry.id,
              account.service === service, account.permits(request.work),
              account.viewer?.canPlay(request.work) == true,
              case let .retry(current, _) = dock.recovery, current == title else { return }
        dock.requestRecovery(.retry)
      } label: {
        Text("重试").font(.callout.bold()).foregroundStyle(.orange)
          .fixedSize().frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("historyRetry-" + entry.id)
      .accessibilityLabel(title)
    } else {
      ClearProgressButton(account: account, entry: entry, removal: $removal)
    }
  }

  private func historyDetails(_ entry: OnlineResume, time: ResumeTime) -> some View {
    let elapsed = History.clock(time.seconds)
    let duration = History.clock(time.duration)
    let timing = elapsed + " / " + duration
    return Button {
      editingSearch = false
      selected = entry
    } label: {
      HStack(spacing: 14) {
        VStack(alignment: .leading, spacing: 7) {
          if let status = playbackStatus(for: entry) {
            Label(status.title, systemImage: status.icon)
              .font(.caption.bold()).foregroundStyle(status.color)
          }
          Text(entry.name).font(.headline).lineLimit(2)
          if let episode = time.episode { Text(episode).font(.subheadline) }
          ViewThatFits(in: .horizontal) {
            Text(timing).fixedSize()
            VStack(alignment: .leading, spacing: 3) {
              Text("已看 " + elapsed)
              Text("总长 " + duration)
            }.lineLimit(1).minimumScaleFactor(0.7)
          }
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          .accessibilityElement(children: .ignore).accessibilityLabel(timing)
          ProgressView(value: time.seconds / time.duration).tint(.mint).accessibilityHidden(true)
        }
        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
          .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      }.padding(.vertical, 6).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("history-" + entry.id)
  }

  private var history: some View {
    List {
      if account.hasProgressNotice {
        VStack(alignment: .leading, spacing: 12) {
          if let message = account.syncMessage {
            Text(message).foregroundStyle(.orange)
          }
          if account.syncBusy {
            ProgressView().accessibilityLabel("同步观看进度")
          }
          if let conflict = account.syncConflict {
            ConflictChoices(account: account, conflict: conflict)
              .id(conflict.token).disabled(account.busy || account.syncBusy)
          } else if !account.syncBusy {
            Button("立即同步") {
              Task { await account.refreshRecent(from: service) }
            }.disabled(account.busy).accessibilityIdentifier("retryRecentSync")
          }
        }.buttonStyle(.borderless).font(.callout).padding(.vertical, 6)
      }
      ForEach(matches) { entry in
        ResumeProgress(account: account, entry: entry) { time in
          let play = QuickResumeButton(account: account, entry: entry, time: time) {
            editingSearch = false
            quickEntry = entry
          }
          let action = historyAction(entry)
          let details = historyDetails(entry, time: time)
          if historyType.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
              details
              HStack {
                play
                Spacer()
                action
              }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
          } else {
            HStack(spacing: 10) {
              play
              details
              action
            }
          }
        }
        .swipeActions(allowsFullSwipe: false) {
          Button("清除", role: .destructive) { removal = entry }
            .disabled(minimizedAsset == entry.id || account.syncBusy || account.busy)
            .accessibilityIdentifier("forget-" + entry.id)
        }
      }
    }
    .resumeRemoval($removal, account: account, service: service)
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .searchable(text: $query, isPresented: $editingSearch, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索片名、集数，可用空格组合")
    .overlay {
      if account.hasProgressNotice && matches.isEmpty {
        EmptyView()
      } else if account.visibleRecent.isEmpty {
        // The previous episode can finish before the next one has a saved position.
        if let minimizedAsset, let dock, dock.minimized, dock.currentKey == minimizedAsset,
           let request = dock.request, account.permits(request.work), account.viewer?.canPlay(request.work) == true {
          Button {
            guard dock.minimized, dock.currentKey == minimizedAsset, dock.request?.id == request.id,
                  account.permits(request.work), account.viewer?.canPlay(request.work) == true else { return }
            dock.minimized = false
          } label: {
            VStack(spacing: 12) {
              Text(request.work.name).font(.headline).foregroundStyle(.primary).lineLimit(2)
              Label("返回播放", systemImage: "arrow.up.left.and.arrow.down.right.circle.fill")
                .foregroundStyle(.mint).frame(minHeight: 44)
            }
            .multilineTextAlignment(.center)
            .padding()
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("historyReturnToPlayer")
          .accessibilityLabel("返回播放，" + request.work.name)
        } else {
          ContentUnavailableView("暂无观看进度", systemImage: "clock")
        }
      } else if matches.isEmpty {
        ContentUnavailableView.search(text: query).allowsHitTesting(false)
      }
    }
    .navigationDestination(item: $quickEntry) { entry in
      WorkDetail(account: account, service: service, work: entry.work, resume: entry, quickResume: true)
    }
    .navigationDestination(item: $selected) { entry in
      WorkDetail(account: account, service: service, work: entry.work, resume: entry)
    }
  }
}
#endif

#if os(iOS)
struct CatalogRetry: View {
  let deadline: ContinuousClock.Instant?
  let action: () -> Void

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { _ in
      let remaining = deadline.map { ContinuousClock.now.duration(to: $0) } ?? .zero
      let seconds = remaining > .zero ? remaining.components.seconds + 1 : 0
      Button(seconds > 0 ? "\(seconds) 秒后重试" : "重试", action: action)
        .monospacedDigit().frame(minHeight: 44).disabled(seconds > 0)
    }
  }
}

private struct CatalogWait: View {
  let message: String
  var detail = false
  let retry: () -> Void
  @State private var started = Date()

  var body: some View {
    TimelineView(.periodic(from: started, by: 1)) { tick in
      let seconds = max(0, Int(tick.date.timeIntervalSince(started)))
      VStack(spacing: 12) {
        ProgressView()
        if seconds >= 2 {
          Text(message + " · 已等 \(seconds) 秒")
            .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            .accessibilityIdentifier(detail ? "detailWaiting" : "catalogWaiting")
        }
        if seconds >= 8 {
          Button("重新加载", action: retry)
            .buttonStyle(.bordered).accessibilityIdentifier(detail ? "reloadDetail" : "reloadCatalog")
        }
      }.padding()
    }
  }
}
#endif

struct Catalog: View {
  enum Mode { case home, search, discover }
  let mode: Mode
  @ObservedObject var account: Account
  let service: Service
  @State private var query = ""
  #if os(iOS)
  @Environment(\.publicSearchHistory) private var inheritedHistory
  private var sharedHistory: Binding<RecentSearches>? {
    account.requiresParentPIN ? nil : inheritedHistory
  }
  @State private var privateHistory = RecentSearches()
  @Environment(\.dynamicTypeSize) private var searchType
  private var searches: RecentSearches {
    get { sharedHistory?.wrappedValue ?? privateHistory }
    nonmutating set {
      if let sharedHistory { sharedHistory.wrappedValue = newValue }
      else { privateHistory = newValue }
    }
  }
  #else
  @State private var searches = RecentSearches()
  #endif
  @State private var submitted: String?
  #if os(iOS)
  @State private var hideWatched = false

  private var watchedKeys: Set<String> {
    guard mode != .search, searchTerm.isEmpty, !account.requiresParentPIN,
          account.viewer?.canUseShelf == true, let shelf = account.shelf else { return [] }
    return Set(shelf.entries.compactMap { $0.mark == .watched && account.permitsShelfEntry($0) ? $0.assetKey : nil })
  }

  private func watchedFilter(_ count: Int) -> some View {
    Button {
      hideWatched.toggle()
    } label: {
      Label(hideWatched ? "已隐藏看过的 \(count) 部 · 显示全部" : "隐藏看过的 \(count) 部",
            systemImage: hideWatched ? "eye.slash" : "eye")
        .font(.subheadline).frame(minHeight: 44)
    }
    .accessibilityIdentifier("toggleWatched")
    .padding(.horizontal).frame(maxWidth: .infinity, alignment: .leading)
  }
  #endif
  @State private var works: [Work] = []
  @State private var featured = false
  private var resumeCards: [OnlineResume] {
    #if os(iOS)
    // History is newest first. Keep per-episode entries for search and synchronization.
    var seen = Set<String>()
    return account.visibleRecent.filter { seen.insert($0.assetKey).inserted }
    #else
    return account.visibleRecent
    #endif
  }

  // Keep the verified film in the navigation value. The destination may be
  // evaluated with an earlier snapshot of separate view state.
  fileprivate struct ResumeDestination: Hashable {
    let entry: OnlineResume
    let verified: Work?
    static func == (lhs: Self, rhs: Self) -> Bool { lhs.entry == rhs.entry }
    func hash(into hasher: inout Hasher) { hasher.combine(entry) }
  }
  @State private var selectedResume: ResumeDestination?
  @State private var quickEntry: OnlineResume?
  #if !os(tvOS)
  @State private var removal: OnlineResume?
  #endif
  @State private var revision: String?
  @State private var next: Int?
  @State private var offset = 0
  #if !os(tvOS)
  @State private var skippedPages = 0
  #endif
  private struct BrowseState {
    let works: [Work]
    let featured: Bool
    let revision: String?
    let next: Int?
    let pageFailure: String?
  }
  @State private var inSearch = false
  @State private var savedBrowse: BrowseState?
  @State private var lastLoaded: [String]?
  @Environment(\.isEnabled) private var isEnabled
  @FocusState private var searching: Bool
  init(account: Account, service: Service, mode: Mode = .home, initialQuery: String = "") {
    _query = State(initialValue: initialQuery)
    self.mode = mode
    self.account = account
    self.service = service
    #if !os(tvOS)
    let extras = account.zone != nil
    #else
    let extras = account.viewer?.startsWithExtras == true
    #endif
    _channel = State(initialValue: extras ? .extras : .recommended)
    _sort = State(initialValue: mode == .discover ? .random : extras ? .recent : .newGood)
  }

  @State private var channel: LibraryChannel
  @State private var sort: LibrarySort
  private var searchTerm: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
  #if !os(tvOS)
  @Environment(\.scenePhase) private var catalogPhase
  // Membership labels and the server's actual catalog grants can change independently.
  private struct CatalogAccess: Equatable {
    let types: [String]?
    let extras: Bool
  }
  private var catalogAccess: CatalogAccess? {
    account.viewer.map { CatalogAccess(types: $0.member?.vipTypes, extras: $0.canBrowseExtras) }
  }

  @State private var searchOverride: CatalogSearchScope?
  private var searchScope: CatalogSearchScope {
    if account.zone != nil { return .shorts }
    guard account.viewer?.canBrowseExtras == true else { return .library }
    return searchOverride ?? (channel == .extras ? .shorts : .all)
  }
  private var canChooseScope: Bool {
    account.zone == nil && !searchTerm.isEmpty && account.viewer?.canBrowseExtras == true
  }

  private func matchesScope(_ work: Work) -> Bool {
    // Private areas have their own access groups and can contain other formats.
    guard account.zone == nil else { return true }
    if searchTerm.isEmpty { return channel != .extras || CatalogSearchScope.shorts.matches(work) }
    return searchScope.matches(work)
  }

  private var searchScopes: some View {
    #if os(macOS)
    Picker("搜索范围", selection: Binding(get: { searchScope }, set: { searchOverride = $0 })) {
      ForEach(CatalogSearchScope.allCases, id: \.self) { scope in
        Text(scope.rawValue).tag(scope).accessibilityIdentifier(scope.identifier)
      }
    }
    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
    .accessibilityIdentifier("searchScope")
    #else
    HStack(spacing: 8) {
      ForEach(CatalogSearchScope.allCases, id: \.self) { scope in
        let selected = searchScope == scope
        Button {
          searching = false
          searchOverride = scope
        } label: {
          Text(scope.rawValue)
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(selected ? Color.black : Color.primary)
            .background(selected ? Color.mint : Color.secondary.opacity(0.12), in: Capsule())
        }.buttonStyle(.plain)
          .accessibilityIdentifier(scope.identifier)
          .accessibilityAddTraits(selected ? .isSelected : [])
      }
    }.padding(.horizontal)
    #endif
  }
  #endif

  // Search scope must not change the channel backing the saved browse page.
  private var requestChannel: LibraryChannel {
    #if !os(tvOS)
    if !searchTerm.isEmpty { return searchScope.channel }
    #endif
    return channel
  }

  private var includeExtras: Bool {
    #if !os(tvOS)
    !searchTerm.isEmpty && searchScope.includesExtras
    #else
    account.viewer?.canBrowseExtras == true
    #endif
  }

  private var requestID: [String] {
    [searchTerm, requestChannel.rawValue, String(includeExtras), sort.rawValue, String(searchTerm.isEmpty ? offset : 0), String(retry)]
  }

  #if !os(tvOS)
  private func resumeDetails(_ entry: OnlineResume, time: ResumeTime, large: Bool) -> some View {
    Button {
      selectedResume = ResumeDestination(entry: entry, verified: nil)
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        Text(entry.name).font(.headline).lineLimit(large ? 2 : 1)
        if large {
          if let episode = time.episode {
            Text(episode).font(.caption).foregroundStyle(.secondary).lineLimit(2)
          }
          Text(History.clock(time.seconds)).font(.caption.monospacedDigit())
        } else {
          Text([time.episode, History.clock(time.seconds)].compactMap { $0 }.joined(separator: " · "))
            .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
        }
        ProgressView(value: time.seconds / time.duration).tint(.mint)
          #if os(macOS)
          .accessibilityHidden(true)
          #endif
      }.frame(width: large ? nil : 196).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier("resume-" + entry.id)
  }

  #if os(iOS)
  private var allResumeLink: some View {
    NavigationLink {
      ResumeList(account: account, service: service)
    } label: {
      HStack(spacing: 5) {
        Text("全部（\(account.visibleRecent.count)）")
        Image(systemName: "chevron.right").font(.caption)
      }.font(.subheadline).frame(minHeight: 44)
    }.accessibilityIdentifier("allResume")
  }

  @ViewBuilder private func resumeCard(_ entry: OnlineResume, time: ResumeTime) -> some View {
    let play = QuickResumeButton(account: account, entry: entry, time: time) { quickEntry = entry }
    let clear = ClearProgressButton(account: account, entry: entry, removal: $removal)
    if searchType.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 12) {
        resumeDetails(entry, time: time, large: true)
        HStack {
          play
          Spacer()
          clear
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
      }
      .padding(12)
      .containerRelativeFrame(.horizontal) { width, _ in min(520, width) }
      .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    } else {
      HStack {
        play
        resumeDetails(entry, time: time, large: false)
        clear
      }.padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }
  }
  #endif

  // Live results may include intermediate IME input. Remember only a confirmed or cleared search.
  private func rememberResult() {
    #if os(iOS)
    guard searches.canRemember(query, in: mode) else { return }
    #endif
    guard lastLoaded == requestID, works.contains(where: { account.permits($0) && matchesScope($0) }) else { return }
    let scope = account.viewer?.canBrowseExtras == true ? searchScope : nil
    searches.remember(query, scope: scope)
  }

  private func repeatSearch(_ entry: RecentSearches.Entry) {
    let term = entry.term
    searchOverride = account.viewer?.canBrowseExtras == true ? entry.scope : nil
    searching = false
    offset = 0
    #if os(iOS)
    searches.track(term, in: mode)
    #endif
    submitted = term
    query = term
    if lastLoaded == requestID { rememberResult() }
  }

  private func forgetSearch(_ entry: RecentSearches.Entry) {
    searches.remove(entry)
    if submitted == entry.term { submitted = nil }
  }

  #if os(iOS)
  private var recentSearchRows: some View {
    let adaptive = !searchType.isAccessibilitySize && searches.entries.count > 1
    let column = GridItem(adaptive ? .adaptive(minimum: 420) : .flexible(), spacing: 12)
    return VStack(alignment: .leading, spacing: 8) {
      Text("最近搜索").font(.headline).accessibilityAddTraits(.isHeader)
      LazyVGrid(columns: [column], spacing: 8) {
        ForEach(searches.entries) { entry in
          HStack(spacing: 0) {
            Button { repeatSearch(entry) } label: {
              Group {
                if searchType.isAccessibilitySize {
                  VStack(alignment: .leading, spacing: 4) {
                    Text(entry.term).lineLimit(3)
                    if let scope = entry.scope {
                      Text(scope.rawValue).font(.caption).foregroundStyle(.secondary)
                    }
                  }
                  .multilineTextAlignment(.leading)
                  .frame(maxWidth: .infinity, alignment: .leading)
                  .padding(.vertical, 8)
                } else {
                  HStack(spacing: 10) {
                    Image(systemName: "clock").foregroundStyle(.secondary)
                    Text(entry.term).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if let scope = entry.scope {
                      Text(scope.rawValue).font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                  }
                }
              }
              .padding(.leading, 12).frame(maxWidth: .infinity, minHeight: 48)
              .contentShape(Rectangle())
            }
            .accessibilityLabel("搜索 " + entry.label).accessibilityIdentifier("repeatSearch")
            Button { forgetSearch(entry) } label: {
              Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                .frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("删除 " + entry.label).accessibilityIdentifier("forgetSearch")
          }
          .buttonStyle(.plain)
          .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        }
      }
    }.frame(maxWidth: adaptive ? 1200 : 680).padding(.horizontal)
  }
  #endif

  private var searchMenu: some View {
    Menu {
      Section("本次登录的最近搜索") {
        ForEach(searches.entries) { entry in
          Button(entry.label) { repeatSearch(entry) }
        }
      }
      Divider()
      if searches.entries.count > 1 {
        Menu {
          ForEach(searches.entries) { entry in
            Button(entry.label, role: .destructive) {
              forgetSearch(entry)
            }
          }
        } label: {
          Label("删除单条记录", systemImage: "trash")
        }
      }
      Button("清空最近搜索", role: .destructive) {
        searches = RecentSearches()
        submitted = nil
      }
    } label: {
      #if os(iOS)
      Image(systemName: "clock.arrow.circlepath")
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: 44, height: 44).contentShape(Rectangle())
      #else
      Image(systemName: "clock.arrow.circlepath").frame(width: 32, height: 28)
      #endif
    }.fixedSize().accessibilityLabel("最近搜索").accessibilityIdentifier("recentSearches")
      .help("最近搜索")
  }

  private var browseControls: some View {
    #if os(iOS)
    let layout = searchType.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(spacing: 10))
    #else
    let layout = AnyLayout(HStackLayout(spacing: 10))
    #endif
    return layout {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 4) {
          #if !os(tvOS)
          if let area = account.zone {
            Label(area.title, systemImage: "lock.open.fill").font(.subheadline.bold()).foregroundStyle(.mint)
          } else {
            if account.viewer?.needsParentPIN == true {
              Group {
                #if os(iOS)
                ZoneEntry(account: account, profile: false)
                #else
                Button("专区", systemImage: "lock.fill") { account.openGate() }
                  .accessibilityIdentifier("openZone")
                #endif
              }
              .font(.subheadline.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 9)
              .background(Color.secondary.opacity(0.12), in: Capsule())
              .buttonStyle(.plain)
            }
            channels
          }
          #else
          channels
          #endif
        }
      }
      sortMenu
    }.padding(.horizontal).padding(.top, 6)
  }

  private var channels: some View {
    ForEach(LibraryChannel.allCases.filter { $0 != .extras || account.viewer?.canBrowseExtras == true }, id: \.self) { item in
      let selected = item == channel
      Button {
        searching = false
        guard channel != item else { return }
        offset = 0
        if item == .extras { sort = .recent }
        else if channel == .extras { sort = .newGood }
        channel = item
      } label: {
        Text(item.title).font(.subheadline.weight(.semibold))
          .foregroundStyle(selected ? Color.black : Color.primary)
          .padding(.horizontal, 10).padding(.vertical, 9)
          .background(selected ? Color.mint : Color.secondary.opacity(0.12), in: Capsule())
      }.buttonStyle(.plain).accessibilityIdentifier("channel-" + item.rawValue)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
  }

  private var sortMenu: some View {
    Menu {
      ForEach(LibrarySort.allCases, id: \.self) { item in
        Button {
          searching = false
          guard sort != item else { return }
          offset = 0
          sort = item
        } label: {
          if sort == item { Label(item.title, systemImage: "checkmark") }
          else { Text(item.title) }
        }
      }
    } label: {
      Label(sort.title, systemImage: "arrow.up.arrow.down").font(.subheadline)
    }.fixedSize().accessibilityIdentifier("catalogSort")
  }
  #endif
  @State private var loading = true
  @State private var failure: String?
  @State private var retry = 0

  private func retryCatalog() {
    // Searching resets offset. A restored page failure still belongs to the saved cursor.
    if searchTerm.isEmpty, let next { offset = next }
    retry += 1
  }

  private func apply(_ page: Page, start: Int, term: String) {
    if start == 0 || page.reset == true { works = []; revision = nil }
    var seen = Set(works.map(\.id))
    #if !os(tvOS)
    account.classify(page.results)
    let additions = page.results.filter { work in
      guard matchesScope(work) else { return false }
      return (account.permits(work) || account.needsPublicCheck(work)) && seen.insert(work.id).inserted
    }
    works += additions
    let hasVisibleAdditions = additions.contains { account.permits($0) }
    if start == 0 || page.reset == true {
      featured = term.isEmpty && channel == .recommended && sort == .newGood && additions.filter { account.permits($0) }.count >= 4
    }
    #else
    works += page.results.filter { seen.insert($0.id).inserted }
    #endif
    lastLoaded = requestID
    #if !os(tvOS)
    if submitted == query { rememberResult() }
    #endif
    revision = page.catalogRevision ?? revision
    next =
      term.isEmpty && sort != .random && page.hasMore == true
        && (page.nextOffset ?? 0) > (page.reset == true ? 0 : start) ? page.nextOffset : nil
    #if !os(tvOS)
    // One tap can cross private-only or duplicate pages. Bound the number of
    // automatic requests even if the server always returns a fresh cursor.
    if start == 0 { skippedPages = 0 }
    if !hasVisibleAdditions, let next, next > start, skippedPages < 3 {
      skippedPages += 1
      offset = next
    } else {
      skippedPages = 0
    }
    #endif
  }

  #if os(iOS)
  @State private var refreshTask: Task<Void, Never>?
  @State private var refreshFailed = false
  @State private var slowRefresh = false

  private func beginRefresh() {
    guard mode != .search || !searchTerm.isEmpty else { return }
    guard !loading, refreshTask == nil, account.service === service, account.viewer != nil else { return }
    let current = requestID
    refreshFailed = false
    slowRefresh = false
    refreshTask = Task { @MainActor in
      defer { if !Task.isCancelled { refreshTask = nil } }
      guard !Task.isCancelled, requestID == current else { return }
      await refreshCatalog(current)
    }
  }

  private func cancelRefresh() {
    refreshTask?.cancel()
    refreshTask = nil
  }

  private func refreshCatalog(_ current: [String]) async {
    let term = searchTerm
    do {
      let page = try await service.list(term, channel: requestChannel, sort: sort,
        includeExtras: includeExtras)
      try Task.checkCancellation()
      guard requestID == current, account.service === service, account.viewer != nil else { return }
      offset = 0
      failure = nil
      apply(page, start: 0, term: term)
    } catch {
      guard !Task.isCancelled, requestID == current, account.service === service else { return }
      if error as? ServiceError == .expired { account.expireSession() }
      else { refreshFailed = true }
    }
  }
  #endif

  @ViewBuilder private func watchedBadge(seconds: Double, duration: Double) -> some View {
    let fraction = seconds / duration
    if fraction.isFinite && fraction > 0 {
      let amount = fraction < 0.01 ? "<1%" : "\(Int(100 * min(1, fraction)))%"
      Text("已看 " + amount).font(.caption.bold()).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.5)
        .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4)
        .background(.black.opacity(0.72), in: Capsule()).padding(9)
    }
  }

  var body: some View {
    ScrollView {
      #if os(tvOS)
      HStack(spacing: 40) {
        DeviceListButton(account: account)
        Button("退出登录") { Task { await account.logout() } }
          .disabled(account.busy).accessibilityIdentifier("logout")
      }.padding(.vertical, 24)
      #endif
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(requestChannel == .extras ? "搜索短剧" : "搜索在线影视库", text: $query)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never)
          #endif
          .focused($searching)
          #if os(iOS)
          .onChange(of: isEnabled) { _, enabled in
            if !enabled { searching = false }
          }
          #endif
          .onSubmit {
            searching = false
            #if !os(tvOS)
            #if os(iOS)
            searches.track(query, in: mode)
            #endif
            submitted = query
            rememberResult()
            #endif
          }
          .accessibilityIdentifier("onlineQuery")
        if !query.isEmpty {
          Button {
            searching = false
            #if !os(tvOS)
            rememberResult()
            submitted = nil
            #endif
            query = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .accessibilityLabel("清空").accessibilityIdentifier("clearQuery")
        }
        #if !os(tvOS)
        if query.isEmpty && !searches.entries.isEmpty { searchMenu }
        #endif
      }.padding(12).background(.thinMaterial, in: Capsule()).padding(.horizontal)
      #if !os(tvOS)
      if canChooseScope { searchScopes }
      #if os(iOS)
      if slowRefresh && refreshTask != nil {
        HStack {
          ProgressView().controlSize(.small)
          Text("正在刷新").foregroundStyle(.secondary)
          Button("停止刷新") { cancelRefresh() }
            .frame(minHeight: 44).accessibilityIdentifier("stopCatalogRefresh")
        }.font(.subheadline)
      } else if refreshFailed {
        HStack {
          Text("刷新失败").foregroundStyle(.secondary)
            .accessibilityIdentifier("catalogRefreshFailed")
          CatalogRetry(deadline: service.catalogDeadline(search: !searchTerm.isEmpty), action: beginRefresh)
            .disabled(refreshTask != nil).accessibilityIdentifier("retryRefresh")
        }.font(.subheadline)
      }
      #endif
      #if os(iOS)
      let showProgress = account.zone != nil
      #else
      let showProgress = true
      #endif
      if showProgress && mode == .home && query.isEmpty && account.canSync {
        ProgressControls(account: account) { entry, film in
          selectedResume = ResumeDestination(entry: entry, verified: film)
        }
      }
      if mode == .home && query.isEmpty && !account.visibleRecent.isEmpty {
        VStack(alignment: .leading, spacing: 10) {
          #if os(iOS)
          ViewThatFits(in: .horizontal) {
            HStack {
              Text("继续观看").font(.title2.bold()).fixedSize()
              Spacer(minLength: 8)
              allResumeLink.fixedSize()
            }
            VStack(alignment: .leading, spacing: 4) {
              Text("继续观看").font(.title2.bold())
              allResumeLink
            }
          }
          #else
          Text("继续观看").font(.title2.bold())
          #endif
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
              ForEach(resumeCards) { entry in
                ResumeProgress(account: account, entry: entry) { time in
                  #if os(iOS)
                  resumeCard(entry, time: time)
                  #else
                  HStack {
                    resumeDetails(entry, time: time, large: false)
                    Button {
                      removal = entry
                    } label: {
                      Image(systemName: "xmark.circle").frame(width: 36, height: 44)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                      .disabled(account.syncBusy || account.busy)
                      .accessibilityIdentifier("remove-" + entry.id)
                      .accessibilityLabel("清除进度，" + entry.name)
                      .help(account.syncEnabled ? "同步清除这条观看进度" : "清除这条本机观看进度")
                  }.padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                  #endif
                }
              }
            }
          }
        }.padding(.horizontal).padding(.top, 12)
      }
      #endif
      #if !os(tvOS)
      if mode != .search && searchTerm.isEmpty {
        browseControls
        if sort == .random {
          HStack {
            Text(channel.title + " · 随机推荐").foregroundStyle(.secondary)
            Spacer()
            Button {
              searching = false
              #if os(iOS)
              beginRefresh()
              #else
              offset = 0
              retry += 1
              #endif
            } label: {
              Label("换一批", systemImage: "shuffle")
            }
            #if os(iOS)
            .disabled(refreshTask != nil || refreshFailed || failure != nil)
            #endif
            .disabled(loading).accessibilityIdentifier("shuffleAgain")
          }.font(.subheadline).padding(.horizontal).padding(.top, 8)
        }
      }
      #endif
      #if !os(tvOS)
      let permittedWorks = works.filter { work in
        guard matchesScope(work) else { return false }
        return account.permits(work)
      }
      #if os(iOS)
      let watched = watchedKeys
      let count = permittedWorks.lazy.filter { watched.contains($0.assetKey) }.count
      if count > 0 { watchedFilter(count) }
      let visibleWorks = hideWatched && count > 0
        ? permittedWorks.filter { !watched.contains($0.assetKey) } : permittedWorks
      #else
      let visibleWorks = permittedWorks
      #endif
      #else
      let visibleWorks = works
      #endif
      #if !os(tvOS)
      if featured, let first = visibleWorks.first {
        NavigationLink {
          WorkDetail(account: account, service: service, work: first)
        } label: {
          SpotlightCard(service: service, work: first)
        }.buttonStyle(.plain).accessibilityIdentifier("work-" + first.id)
          #if os(iOS)
          .modifier(CatalogShelfMenu(account: account, service: service, work: first, featured: true))
          #endif
          .padding(.horizontal).padding(.top, 12)
      }
      #endif
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 16)], spacing: 22) {
        ForEach(visibleWorks.dropFirst(featured ? 1 : 0)) { work in
          NavigationLink {
            WorkDetail(account: account, service: service, work: work)
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              Cover(service: service, work: work)
                .overlay(alignment: .topTrailing) {
                  if let score = work.score {
                    Text("综合 \(score)").font(.caption.bold()).monospacedDigit()
                      .foregroundStyle(.yellow).padding(.horizontal, 8).padding(.vertical, 4)
                      .background(.black.opacity(0.78), in: Capsule()).padding(8)
                  }
                }
                .overlay(alignment: .bottomLeading) {
                  if let entry = account.visibleRecent.first(where: { $0.assetKey == work.assetKey }) {
                    #if os(iOS)
                    ResumeProgress(account: account, entry: entry) { time in
                      watchedBadge(seconds: time.seconds, duration: time.duration)
                    }
                    #else
                    let time = account.displayProgress(entry)
                    watchedBadge(seconds: time.seconds, duration: time.duration)
                    #endif
                  }
                }
              if work.metadata?.accessGroups?.contains("bl") == true {
                Text("BL 短剧").font(.caption.bold()).foregroundStyle(.mint)
              }
              Text(work.name).font(.headline).lineLimit(2, reservesSpace: true)
              Text(work.info).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityIdentifier("work-" + work.id)
          #if os(iOS)
          .modifier(CatalogShelfMenu(account: account, service: service, work: work))
          #endif
        }
      }.padding()
      if loading {
        #if os(iOS)
        CatalogWait(message: searchTerm.isEmpty ? "正在加载" + channel.title : "正在搜索") {
          retry += 1
        }.id(requestID)
        #else
        ProgressView()
        #endif
      } else if let failure {
        Text(failure).foregroundStyle(.secondary)
        #if os(iOS)
        CatalogRetry(deadline: service.catalogDeadline(search: !searchTerm.isEmpty), action: retryCatalog)
          .padding().accessibilityIdentifier("retryCatalog")
        #else
        Button("重试", action: retryCatalog).padding().accessibilityIdentifier("retryCatalog")
        #endif
      } else if let next {
        Button("加载更多") {
          offset = next
          retry += 1
        }.padding()
      } else if mode == .search && searchTerm.isEmpty {
        #if os(iOS)
        if query.isEmpty && !searches.entries.isEmpty {
          recentSearchRows
        } else {
          ContentUnavailableView("搜索影片", systemImage: "magnifyingglass",
            description: Text("可以搜索片名、导演或演员。"))
        }
        #else
        ContentUnavailableView("搜索影片", systemImage: "magnifyingglass",
          description: Text("可以搜索片名、导演或演员。"))
        #endif
      } else if visibleWorks.isEmpty {
        #if !os(tvOS)
        if searchTerm.isEmpty {
          #if os(iOS)
          if hideWatched && count > 0 {
            ContentUnavailableView("这批影片都看过了", systemImage: "checkmark.circle")
          } else {
            ContentUnavailableView("没有找到影片", systemImage: "film")
          }
          #else
          ContentUnavailableView("没有找到影片", systemImage: "film")
          #endif
        } else {
          let scoped = canChooseScope && searchScope != .all
          ContentUnavailableView {
            Label(scoped ? (searchScope == .shorts ? "没有找到短剧" : "没有找到影视作品") : "没有找到影片",
                  systemImage: "magnifyingglass")
          } description: {
            Text("试试更短的片名，或只输入导演、演员的姓名。")
          } actions: {
            if scoped {
              Button("搜索全部") {
                searching = false
                searchOverride = .all
              }.buttonStyle(.borderedProminent).accessibilityIdentifier("expandSearch")
            }
            Button("修改关键词") { searching = true }
              .buttonStyle(.bordered).accessibilityIdentifier("editSearch")
          }
        }
        #else
        ContentUnavailableView("没有找到影片", systemImage: "film")
        #endif
      }
    }
    #if !os(tvOS)
    .resumeRemoval($removal, account: account, service: service)
    .navigationDestination(item: $selectedResume) { destination in
      WorkDetail(account: account, service: service, work: destination.entry.work,
        resume: destination.entry, verified: destination.verified)
    }
    .navigationDestination(item: $quickEntry) { entry in
      WorkDetail(account: account, service: service, work: entry.work, resume: entry, quickResume: true)
    }
    #endif
    #if !os(tvOS)
    .onChange(of: catalogAccess) { old, new in
      guard let new else { return }
      #if os(iOS)
      cancelRefresh()
      #endif
      savedBrowse = nil
      lastLoaded = nil
      offset = 0
      if !new.extras {
        // Never replay a shorts-only query against the unrestricted search endpoint.
        searches.removeShortsOnly()
        if (searchOverride ?? (channel == .extras ? .shorts : .all)) == .shorts {
          searching = false
          query = ""
          submitted = nil
        }
        searchOverride = nil
        if channel == .extras {
          channel = .recommended
          sort = .newGood
        }
      }
      retry += 1
    }
    #endif
    #if os(iOS)
    // Keep the catalog interactive during a slow refresh. The page owns the
    // network task and offers cancellation once the pull indicator is gone.
    .refreshable {
      beginRefresh()
      for _ in 0..<15 where refreshTask != nil {
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
      }
    }
  #endif
  #if !os(tvOS)
    // List rendering and pagination must not wait for a detail network round trip.
    .onChange(of: catalogPhase == .active ? works.map(\.id) : [], initial: true) {
      guard catalogPhase == .active else { return }
      account.schedulePublicChecks(works, from: service)
    }
    .task(id: catalogPhase == .active && !loading && !account.busy && lastLoaded == requestID && searchTerm.isEmpty) {
      guard catalogPhase == .active, !loading, !account.busy, lastLoaded == requestID,
        searchTerm.isEmpty else { return }
      await account.restoreRecentCards(from: service)
    }
  #endif
  #if os(iOS)
    .task(id: refreshTask) {
      guard refreshTask != nil else { return }
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      if !Task.isCancelled { slowRefresh = true }
    }
    .onDisappear { cancelRefresh() }
    #endif
    .scrollDismissesKeyboard(.interactively)
    .onChange(of: query) {
      #if os(iOS)
      searches.track(query, in: mode)
      #endif
      if !searchTerm.isEmpty { offset = 0 }
      #if !os(tvOS)
      if searchTerm.isEmpty { searchOverride = nil }
      #endif
      if submitted != query { submitted = nil }
    }
    .task(id: requestID) {
      if mode == .search && searchTerm.isEmpty {
        works = []
        failure = nil
        next = nil
        lastLoaded = nil
        loading = false
        #if os(iOS)
        // At accessibility sizes the keyboard can cover even the first history row.
        searching = isEnabled && (!searchType.isAccessibilitySize || searches.entries.isEmpty)
        #else
        searching = isEnabled
        #endif
        return
      }
      let current = requestID
      guard lastLoaded != current else { return }
      #if os(iOS)
      cancelRefresh()
      refreshFailed = false
      #endif
      let term = searchTerm
      #if !os(tvOS)
      if term.isEmpty, let saved = savedBrowse {
        works = saved.works
        featured = saved.featured
        revision = saved.revision
        next = saved.next
        inSearch = false
        savedBrowse = nil
        lastLoaded = current
        failure = saved.pageFailure
        loading = false
        return
      }
      if !term.isEmpty && !inSearch && (revision != nil || !works.isEmpty || lastLoaded != nil) {
        savedBrowse = BrowseState(works: works, featured: featured, revision: revision, next: next,
          pageFailure: next == nil ? nil : failure)
      }
      inSearch = !term.isEmpty
      #endif
      lastLoaded = nil
      let start = term.isEmpty ? offset : 0
      if start == 0 {
        works = []
        revision = nil
        next = nil
      }
      loading = true
      failure = nil
      do {
        if !term.isEmpty { try await Task.sleep(for: .milliseconds(400)) }
        let page = try await service.list(term, offset: start, revision: revision, channel: requestChannel, sort: sort,
          includeExtras: includeExtras)
        try Task.checkCancellation()
        guard current == requestID, account.service === service else { return }
        apply(page, start: start, term: term)
      } catch {
        guard !Task.isCancelled else { return }
        if error as? ServiceError == .expired, service === account.service {
          account.expireSession()
        } else {
          failure = error.localizedDescription
        }
      }
      loading = false
    }
  }
}

#if !os(tvOS)
private struct SpotlightCard: View {
  let service: Service
  let work: Work

  var body: some View {
    HStack(spacing: 18) {
      VStack(alignment: .leading, spacing: 10) {
        HStack(spacing: 10) {
          Text("今日精选").foregroundStyle(.mint)
          if let score = work.score { Text("综合 \(score)").foregroundStyle(.yellow) }
        }.font(.subheadline.bold())
        Text(work.name).font(.title.bold()).lineLimit(2)
        Text(work.info).font(.caption).foregroundStyle(.white.opacity(0.82)).lineLimit(2)
        if let summary = work.metadata?.description ?? work.summary, !summary.isEmpty {
          Text(summary).font(.callout).lineLimit(2).foregroundStyle(.white.opacity(0.82))
        }
        Label("查看详情", systemImage: "arrow.right.circle.fill")
          .font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 14)
          .padding(.vertical, 9).background(.mint, in: Capsule()).padding(.top, 4)
      }.frame(maxWidth: .infinity, alignment: .leading)
      Cover(service: service, work: work)
        .frame(minWidth: 82, idealWidth: 150, maxWidth: 160)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }.foregroundStyle(.white).padding(20).contentShape(Rectangle())
      .background(LinearGradient(colors: [Color(red: 0.05, green: 0.13, blue: 0.17),
        Color(red: 0.08, green: 0.28, blue: 0.30)], startPoint: .bottomLeading, endPoint: .topTrailing))
      .clipShape(RoundedRectangle(cornerRadius: 20))
  }
}
#endif

struct Cover: View {
  let service: Service
  let work: Work
  @State private var poster: Image?

  var body: some View {
    Color.clear.aspectRatio(2.0 / 3, contentMode: .fit)
      .background {
        if let poster {
          poster.resizable().scaledToFill()
        } else {
          LinearGradient(
            colors: [.teal.opacity(0.4), .indigo.opacity(0.35)], startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
          .overlay {
            VStack(spacing: 12) {
              Image(systemName: "film").font(.title2)
              if work.metadata?.accessGroups?.contains("bl") == true {
                Text("BL 短剧").font(.caption.bold()).foregroundStyle(.mint)
              }
              Text(work.name).font(.headline).lineLimit(3).multilineTextAlignment(.center)
            }.foregroundStyle(.white.opacity(0.82)).padding(10).accessibilityHidden(true)
          }
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 14))
      .contentShape(Rectangle())
      .task(id: work.posters) {
        poster = nil
        if let image = await service.poster(work.posters), !Task.isCancelled {
          poster = Image(decorative: image, scale: 1)
        }
      }
  }
}

struct WorkDetail: View {
  @ObservedObject var account: Account
  let service: Service
  let work: Work
  var resume: OnlineResume? = nil
  var verified: Work? = nil
  var quickResume = false
  @State private var startRequested = false
  @State private var interrupted = false
  @State private var resumeDeadline: ContinuousClock.Instant?
  @Environment(\.scenePhase) private var phase
  @State private var loaded: Work?
  private var detail: Work? { verified ?? loaded }
  @State private var failure: String?
  @State private var retry = 0

  #if os(iOS)
  @State private var creditQuery: String?
  @State private var castExpanded = false
  @State private var detailWidth: CGFloat = 0
  @Environment(\.dynamicTypeSize) private var detailTypeSize
  private var wideDetail: Bool {
    UIDevice.current.userInterfaceIdiom == .pad && detailWidth >= (detailTypeSize.isAccessibilitySize ? 1100 : 840)
  }
  @State private var denied = false
  @State private var detailDeadline: ContinuousClock.Instant?
  #endif
  @State private var accessNotice: String?

  private var creditsUnderPoster: Bool {
    #if os(iOS)
    wideDetail && !detailTypeSize.isAccessibilitySize
    #else
    false
    #endif
  }

  private func creditLine(_ role: String, _ names: [String], preview: Bool = false) -> some View {
    let suffix = preview ? "…" : ""
    // Keep short names together while allowing longer credits to wrap naturally.
    let display = names.map { name in
      let compact = name.count <= 8 || (name.utf8.count <= 16 && name.allSatisfy(\.isASCII))
      guard compact else { return name }
      return name.replacingOccurrences(of: " ", with: "\u{00a0}")
        .map(String.init).joined(separator: "\u{2060}")
    }.joined(separator: "、")
    return Text(role + "  " + display + suffix)
      .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
      .accessibilityLabel(Text(role + "  " + names.joined(separator: "、") + suffix))
  }

  @ViewBuilder private func credits(_ item: Work) -> some View {
    if let countries = item.metadata?.work?.countries, !countries.isEmpty {
      Text("地区  " + countries.joined(separator: " / "))
    }
    let directors = item.directors
    if !directors.isEmpty { creditLine("导演", directors).accessibilityIdentifier("detailDirector") }
    let names = item.cast
    if !names.isEmpty {
      #if os(iOS)
      let limit = 8
      let preview = names.count > limit && !castExpanded
      creditLine("主演", preview ? Array(names.prefix(limit)) : names, preview: preview)
        .accessibilityIdentifier("detailCast")
      if names.count > limit {
        Button {
          castExpanded.toggle()
        } label: {
          Label(castExpanded ? "收起演员名单" : "查看全部 \(names.count) 位演员",
                systemImage: castExpanded ? "chevron.up" : "chevron.down")
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).foregroundStyle(.mint)
        .accessibilityIdentifier("toggleDetailCast")
      }
      #else
      creditLine("主演", names).accessibilityIdentifier("detailCast")
      #endif
    }
    #if os(iOS)
    if !creditsUnderPoster { creditSearch(item) }
    #endif
  }

  #if os(iOS)
  @ViewBuilder private func creditSearch(_ item: Work) -> some View {
    let directors = item.directors
    let names = item.cast
    if !directors.isEmpty || !names.isEmpty {
      Menu {
        creditOptions("导演", directors)
        creditOptions("主演", names)
      } label: {
        Label("搜索主创作品", systemImage: "person.crop.circle.badge.magnifyingglass")
          .frame(minHeight: 44)
      }
      .foregroundStyle(.mint)
      .accessibilityIdentifier("searchCredits")
    }
  }

  @ViewBuilder private func creditOptions(_ role: String, _ names: [String]) -> some View {
    if !names.isEmpty {
      Section(role) {
        ForEach(names.indices, id: \.self) { index in
          Button(names[index]) { creditQuery = names[index] }
        }
      }
    }
  }
  #endif

  @ViewBuilder private func synopsis(_ item: Work) -> some View {
    VStack(alignment: .leading, spacing: 9) {
      if let score = item.score {
        Text("综合 \(score) / 100").font(.headline).foregroundStyle(.primary)
      }
      if !item.ratings.isEmpty {
        Label(item.ratings, systemImage: "star.fill").font(.subheadline.bold()).foregroundStyle(.yellow)
      }
      if !creditsUnderPoster { credits(item) }
    }.font(.subheadline).foregroundStyle(.secondary)
    if let summary = [item.metadata?.description, item.summary].compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
      VStack(alignment: .leading, spacing: 8) {
        Text("剧情简介").font(.headline)
        Text(summary).lineSpacing(6).foregroundStyle(.primary.opacity(0.85))
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  @ViewBuilder private func details(_ item: Work) -> some View {
    #if os(iOS)
      let stackedTitle = !wideDetail && detailTypeSize.isAccessibilitySize && detailWidth < 600
      let title = Text(item.name).font(wideDetail ? .largeTitle.bold() : .title.bold())
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("detailTitle")
      let metadataBelow = stackedTitle && (item.variants?.count ?? 0) > 1
      if stackedTitle { title }
      let header = HStack(spacing: 18) {
        if !wideDetail { Cover(service: service, work: item).frame(width: stackedTitle ? 80 : 112) }
        VStack(alignment: .leading, spacing: 10) {
          if !stackedTitle { title }
          if !item.info.isEmpty { Text(item.info).font(wideDetail ? .body : .subheadline).foregroundStyle(.mint) }
        }.fixedSize(horizontal: false, vertical: true)
      }
      if !metadataBelow { header }
      if creditsUnderPoster { creditSearch(item) }
    #else
      VStack(alignment: .leading, spacing: 8) {
        Text(item.name).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
        if !item.info.isEmpty { Text(item.info).foregroundStyle(.mint) }
      }
    #endif
    #if os(iOS)
      let shelfBelow = detailTypeSize.isAccessibilitySize
    #elseif os(macOS)
      let shelfBelow = false
    #endif
    #if !os(tvOS)
      if !shelfBelow, account.viewer?.canUseShelf == true { ShelfControl(account: account, work: item) }
    #endif
    #if os(tvOS)
      synopsis(item)
    #endif
    if let viewer = account.viewer {
      if !viewer.canPlay(item) {
        Label(viewer.member?.canPlay == false ? "当前账号仅可浏览" : "当前会员可浏览此片，暂无播放权限", systemImage: "info.circle").font(.footnote).foregroundStyle(
          .secondary)
        Button("刷新观看权限") {
          accessNotice = nil
          Task { accessNotice = await account.refreshAccess(from: service, for: item) }
        }.disabled(account.busy).accessibilityIdentifier("refreshAccess")
        if let accessNotice { Text(accessNotice).font(.footnote).foregroundStyle(.secondary) }
      } else {
        if let resume, !(item.variants?.map(\.id) ?? [item.assetKey]).contains(resume.id) {
          if item.isMovie, resume.assetKey == item.assetKey {
            let name = resume.episode.flatMap { $0.isEmpty ? nil : $0 } ?? "原版本"
            Label("\(name) 已不可用，上次看到 \(History.clock(resume.seconds))。其他版本使用各自的进度。",
                  systemImage: "info.circle")
              .font(.subheadline).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
              .accessibilityIdentifier("missingMovieVersion")
          } else {
            Text("上次观看的版本已不可用，请重新选择。").foregroundStyle(.orange)
          }
        }
        PlaybackOptions(work: item, service: service, viewer: viewer, account: account, resume: resume, startRequested: $startRequested)
      }
    }
    #if os(iOS)
    if metadataBelow { header }
    if shelfBelow, account.viewer?.canUseShelf == true { ShelfControl(account: account, work: item) }
    #endif
  }

  #if os(iOS)
  @ViewBuilder private var pendingTitle: some View {
    if account.permitsCachedTitle(work.assetKey) {
      Text(work.name).font(.title2.bold())
    }
    if let resume, let saved = account.visibleRecent.first(where: { $0.id == resume.id }) {
      let progress = account.displayProgress(saved)
      Text([progress.episode, "上次看到 " + History.clock(progress.seconds)].compactMap { $0 }.joined(separator: " · "))
        .foregroundStyle(.secondary).accessibilityIdentifier("unavailableResume")
    }
  }
  #endif

  private var blocked: Bool {
    #if !os(tvOS)
    !account.permitsCachedTitle(work.assetKey)
    #else
    false
    #endif
  }

  var body: some View {
    ScrollView {
      if blocked {
        ContentUnavailableView("影片暂不可用", systemImage: "film")
      } else if let item = detail {
        #if os(macOS)
          HStack(alignment: .top, spacing: 30) {
            Cover(service: service, work: item).frame(width: 218)
              .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.12)))
              .shadow(color: .black.opacity(0.32), radius: 16, y: 10)
            VStack(alignment: .leading, spacing: 20) {
              details(item)
              synopsis(item)
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.padding(32).frame(maxWidth: 1000)
        #elseif os(iOS)
          HStack(alignment: .top, spacing: wideDetail ? 36 : 0) {
            if wideDetail {
              VStack(alignment: .leading, spacing: 16) {
                Cover(service: service, work: item)
                  .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.12)))
                  .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                  .accessibilityElement(children: .ignore)
                  .accessibilityLabel("影片海报").accessibilityIdentifier("detailPoster")
                if creditsUnderPoster {
                  VStack(alignment: .leading, spacing: 9) { credits(item) }
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
              }.frame(width: min(336, detailWidth * 0.27), alignment: .leading)
            }
            VStack(alignment: .leading, spacing: wideDetail ? 22 : 16) {
              details(item)
              if wideDetail { Divider() }
              synopsis(item)
            }.frame(maxWidth: .infinity, alignment: .leading)
          }
          .padding(wideDetail ? 32 : 16)
          .frame(maxWidth: wideDetail ? 1240 : 700)
          .frame(maxWidth: .infinity)
        #else
          VStack(alignment: .leading, spacing: 16) {
            Cover(service: service, work: item).frame(maxWidth: 220).frame(maxWidth: .infinity)
            details(item)
          }.padding().frame(maxWidth: 640)
        #endif
      } else if let failure {
        #if os(iOS)
        VStack(spacing: 16) {
          Image(systemName: denied ? "lock.circle" : "film")
            .font(.largeTitle).foregroundStyle(.secondary).accessibilityHidden(true)
          pendingTitle
          Text(failure).accessibilityIdentifier("detailFailure")
          Group {
            if let detailDeadline {
              CatalogRetry(deadline: detailDeadline) { retry += 1 }
            } else {
              Button(denied ? "重新检查权限" : "重试") { retry += 1 }
            }
          }
          .buttonStyle(.borderedProminent).accessibilityIdentifier("retryDetail")
        }.multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity)
        #else
        Text(failure)
        Button("重试") { retry += 1 }.padding()
        #endif
      } else {
        #if os(iOS)
        VStack(spacing: 12) {
          pendingTitle
          if quickResume {
            if retry == 0, !interrupted, let deadline = resumeDeadline {
              Button("只看详情") { interrupted = true }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("cancelQuickResume")
                .task(id: deadline) {
                  do { try await ContinuousClock().sleep(until: deadline) } catch { return }
                  guard !Task.isCancelled, loaded == nil else { return }
                  interrupted = true
                }
            } else if interrupted || retry > 0 {
              Text("加载完成后请手动播放").font(.footnote).foregroundStyle(.secondary)
                .accessibilityIdentifier("manualResumeNotice")
            }
          }
          CatalogWait(message: "正在加载影片详情", detail: true) { retry += 1 }.id(retry)
        }.multilineTextAlignment(.center).padding(24).frame(maxWidth: .infinity)
        #else
        ProgressView()
        #endif
      }
    }
    #if os(macOS)
      .background(alignment: .topLeading) {
        if let item = detail, !item.posters.isEmpty {
          Cover(service: service, work: item)
            .frame(width: 640).blur(radius: 68).opacity(0.32)
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .mask(LinearGradient(colors: [.black, .clear], startPoint: UnitPoint(x: 0.35, y: 0.5), endPoint: .trailing))
            .offset(x: -80, y: -120).accessibilityHidden(true).allowsHitTesting(false)
        }
      }.clipped()
    #elseif os(iOS)
      .navigationDestination(item: $creditQuery) { name in
        Catalog(account: account, service: service, mode: .search, initialQuery: name)
          .environment(\.publicSearchHistory, nil)
          .navigationTitle("搜索主创作品")
          .toolbar {
            if account.zone != nil {
              ToolbarItem(placement: .topBarTrailing) {
                ExitPrivateArea(account: account, identifier: "lockCreditSearch")
              }
            }
          }
          .navigationBarTitleDisplayMode(.inline)
      }
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        if account.zone != nil {
          ToolbarItem(placement: .topBarTrailing) { ExitPrivateArea(account: account, identifier: "lockDetail") }
        }
      }
    #endif
    #if os(iOS)
    .onChange(of: phase) { _, next in
      if next != .active { interrupted = true; startRequested = false }
    }
    #endif
    .task(id: retry) {
      failure = nil
      #if !os(tvOS)
      if let detail { account.updateChapterTimes(detail, from: service) }
      #endif
      guard detail == nil else { return }
      let attempt = retry
      if quickResume, attempt == 0, resumeDeadline == nil {
        resumeDeadline = .now.advanced(by: .seconds(8))
      }
      do {
        let result = try await service.detail(work)
        guard !Task.isCancelled, attempt == retry, service === account.service else { return }
        guard result.assetKey == work.assetKey else { throw ServiceError.detailMismatch }
        #if !os(tvOS)
        account.classify([result])
        guard account.permits(result) else { throw ServiceError.missing }
        account.updateChapterTimes(result, from: service)
        #endif
        #if os(iOS)
        if quickResume, attempt == 0, !interrupted, phase == .active,
           let deadline = resumeDeadline, ContinuousClock.now < deadline,
           account.viewer?.canPlay(result) == true, let resume, resume.assetKey == result.assetKey {
          startRequested = true
        }
        #endif
        loaded = result
      } catch {
        guard !Task.isCancelled, attempt == retry, service === account.service else { return }
        if error as? ServiceError == .expired, service === account.service {
          account.expireSession()
        } else {
          #if os(iOS)
          denied = error as? ServiceError == .detailDenied
          detailDeadline = (error as? Service.CatalogHold)?.until
          #endif
          failure = error.localizedDescription
        }
      }
    }
  }
}

#if !os(tvOS)
import CommonCrypto
import Security

private extension Viewer {
  func parentIdentity(at service: Service) -> String? {
    let subject: String
    if role == "admin" { subject = "admin" }
    else if role == "member", let id = member?.id, !id.isEmpty { subject = "member/" + id }
    else { return nil }
    return Data(SHA256.hash(data: Data((service.origin.absoluteString + "|" + subject).utf8))).base64EncodedString()
  }

  var areas: [PrivateArea] {
    let scopes = Set((member?.vipTypes ?? member?.contentScopes ?? []).map { $0.lowercased() })
    return PrivateArea.allCases.filter { role == "admin" || scopes.contains($0.rawValue)
      || ($0 == .adult && !scopes.isDisjoint(with: PrivateArea.adultAliases)) }
  }
  var needsParentPIN: Bool { !areas.isEmpty }
}

fileprivate enum PrivateArea: String, CaseIterable {
  case bl, adult
  var title: String { self == .bl ? "BL 短剧" : "成人专区" }
  static let adultAliases: Set<String> = ["adult", "18+", "成人", "成人向", "成人短剧",
    "bl成人", "成人bl", "bl成人短剧", "成人bl短剧", "bl 成人", "成人 bl"]
}

fileprivate enum ZoneRoute: Hashable {
  case library, challenge, picker, area(PrivateArea)
}

private extension Work {
  var destination: ZoneRoute? {
    guard metadata?.invalidAccessGroups != true else { return nil }
    let groups = Set((metadata?.accessGroups ?? []).map {
      $0.precomposedStringWithCompatibilityMapping.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    })
    if !groups.isDisjoint(with: PrivateArea.adultAliases) { return .area(.adult) }
    if groups.contains("bl") { return .area(.bl) }
    return groups.isSubset(of: ["extras", "extra", "public", "everyone", "all", "全部", "全员", "全員", "公开", "公開", "短剧入口", "周边", "周邊", "周边视频", "周邊視頻", "周边入口"]) ? .library : nil
  }
}

// One device-wide verifier, independent of login cookies and membership changes.
// Persist elapsed time across app launches. A smaller clock reading indicates a reboot.
private enum ParentDelay {
  static var elapsed: TimeInterval {
    var scale = mach_timebase_info_data_t()
    mach_timebase_info(&scale)
    return Double(mach_continuous_time()) * Double(scale.numer) / Double(scale.denom) / 1e9
  }

  static func duration(_ failures: Int) -> TimeInterval {
    failures < 5 ? 0 : Double(30 << (min(10, failures) - 5))
  }

  static func remaining(failures: Int, started: TimeInterval?, elapsed: TimeInterval,
                        retry: Date, now: Date) -> TimeInterval {
    let limit = duration(failures)
    if let started, elapsed >= started { return max(0, limit - (elapsed - started)) }
    return min(limit, max(0, retry.timeIntervalSince(now)))
  }
}

private actor ParentPIN {
  static let shared = ParentPIN()
  private struct Record: Codable {
    let salt: Data
    let hash: Data
    var owner: String? = nil
    var failures = 0
    var retry = Date.distantPast
    var started: TimeInterval?
  }
  struct Approval {
    fileprivate let salt: Data
    fileprivate let expires = ContinuousClock.now.advanced(by: .seconds(90))
  }
  enum Outcome { case missing, ready, unlocked, approved(Approval), changed, cooldown(ContinuousClock.Instant), failed(String) }
  enum Action {
    case unlock, create(String?), verifyOld, recover(String), replace(Approval)
  }

  private var key: [String: Any] {
    var name = "device"
    #if DEBUG && targetEnvironment(simulator)
    if let port = ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"] { name = "fixture-" + port }
    #endif
    return [kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "com.boccaro.wwp.parent.v1", kSecAttrAccount as String: name]
  }

  private func derive(_ pin: String, salt: Data) -> Data? {
    var bytes = [UInt8](repeating: 0, count: 32)
    let status = salt.withUnsafeBytes { raw in
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count,
        raw.bindMemory(to: UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
        600_000, &bytes, 32)
    }
    return status == kCCSuccess ? Data(bytes) : nil
  }

  private func newRecord(_ pin: String, owner: String?) -> Data? {
    var bytes = [UInt8](repeating: 0, count: 16)
    guard pin.utf8.count == 6, pin.utf8.allSatisfy({ (48...57).contains($0) }),
          SecRandomCopyBytes(kSecRandomDefault, 16, &bytes) == errSecSuccess,
          let hash = derive(pin, salt: Data(bytes)) else { return nil }
    return try? JSONEncoder().encode(Record(salt: Data(bytes), hash: hash, owner: owner))
  }

  func check(_ pin: String? = nil, action: Action = .unlock) -> Outcome {
    let unavailable = Outcome.failed("无法访问家长锁，请解锁设备后重试。")
    guard !Task.isCancelled else { return unavailable }
    var query = key
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound {
      guard case .create(let owner) = action, let pin else { return .missing }
      guard let data = newRecord(pin, owner: owner), !Task.isCancelled else { return unavailable }
      var item = key
      item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      item[kSecValueData as String] = data
      return SecItemAdd(item as CFDictionary, nil) == errSecSuccess ? .unlocked : unavailable
    }
    guard status == errSecSuccess, let data = result as? Data,
          var record = try? JSONDecoder().decode(Record.self, from: data),
          record.salt.count == 16, record.hash.count == 32 else { return unavailable }
    switch action {
    case .create: return .ready
    case .recover(let identity):
      guard record.owner == identity else { return .failed("请使用设置家长锁时的账号和密码。") }
      return .approved(Approval(salt: record.salt))
    case .replace(let approval):
      guard approval.salt == record.salt, approval.expires > .now, let pin else {
        return .failed("验证已失效，请取消后重新验证。")
      }
      guard let data = newRecord(pin, owner: record.owner), !Task.isCancelled,
            SecItemUpdate(key as CFDictionary, [kSecValueData as String: data] as CFDictionary) == errSecSuccess
        else { return unavailable }
      return .changed
    case .unlock, .verifyOld: break
    }
    let elapsed = ParentDelay.elapsed
    let remaining = ParentDelay.remaining(failures: record.failures, started: record.started,
      elapsed: elapsed, retry: record.retry, now: .now)
    if record.failures >= 5 && (record.started.map { elapsed < $0 } ?? true) {
      // Migrate older records and bound the wait after a reboot, even if the date moved back.
      record.started = elapsed - (ParentDelay.duration(record.failures) - remaining)
      guard let encoded = try? JSONEncoder().encode(record),
            SecItemUpdate(key as CFDictionary, [kSecValueData as String: encoded] as CFDictionary) == errSecSuccess
        else { return unavailable }
    }
    if remaining > 0 { return .cooldown(.now.advanced(by: .seconds(remaining))) }
    guard let pin else { return .ready }
    guard let hash = derive(pin, salt: record.salt) else { return unavailable }
    let matches = zip(hash, record.hash).reduce(UInt8.zero) { $0 | ($1.0 ^ $1.1) } == 0
    record.failures = matches ? 0 : min(10, record.failures + 1)
    let delay = ParentDelay.duration(record.failures)
    record.started = delay > 0 ? ParentDelay.elapsed : nil
    record.retry = Date.now.addingTimeInterval(delay)
    guard let encoded = try? JSONEncoder().encode(record),
          SecItemUpdate(key as CFDictionary, [kSecValueData as String: encoded] as CFDictionary) == errSecSuccess
      else { return unavailable }
    if matches, case .verifyOld = action { return .approved(Approval(salt: record.salt)) }
    if matches { return .unlocked }
    return delay > 0 ? .cooldown(.now.advanced(by: .seconds(delay))) : .failed("PIN 不正确，请重试。")
  }
}

#if os(iOS)
#if DEBUG && targetEnvironment(simulator)
@MainActor func simulatePrivateCapture(_ active: Bool) {
  for case let scene as UIWindowScene in UIApplication.shared.connectedScenes where scene.activationState == .foregroundActive {
    scene.traitOverrides.sceneCaptureState = active ? .active : .inactive
  }
}
#endif

// Cover the window, including presented sheets and full-screen playback, before the app switcher snapshot.
private struct ParentPrivacyCover: UIViewRepresentable {
  let enabled: Bool
  func makeUIView(context: Context) -> Anchor { Anchor() }
  func updateUIView(_ view: Anchor, context: Context) { view.enabled = enabled }
  static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

  final class Anchor: UIView {
    private let maskViewForPrivacy = UIView()
    var enabled = false { didSet { refresh() } }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      detach()
      guard let scene = window?.windowScene else { return }
      NotificationCenter.default.addObserver(self, selector: #selector(cover),
        name: UIScene.willDeactivateNotification, object: scene)
      NotificationCenter.default.addObserver(self, selector: #selector(uncover),
        name: UIScene.didActivateNotification, object: scene)
      refresh()
    }
    func detach() {
      NotificationCenter.default.removeObserver(self)
      uncover()
    }
    private func refresh() {
      if enabled && window?.windowScene?.activationState != .foregroundActive { cover() }
      else { uncover() }
    }
    @objc private func cover() {
      guard enabled, let window else { return }
      // Keep VoiceOver on the privacy cover while the underlying view is hidden.
      maskViewForPrivacy.accessibilityViewIsModal = true
      maskViewForPrivacy.isAccessibilityElement = true
      maskViewForPrivacy.accessibilityLabel = "内容已隐藏"
      maskViewForPrivacy.backgroundColor = .black
      maskViewForPrivacy.frame = window.bounds
      maskViewForPrivacy.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      window.addSubview(maskViewForPrivacy)
    }
    @objc private func uncover() { maskViewForPrivacy.removeFromSuperview() }
  }
}

#endif
// Preserve Return on iPad and Mac. On phones leave room for the action row.
@MainActor private var dismissPINKeyboard: Bool {
  #if os(iOS)
  UIDevice.current.userInterfaceIdiom == .phone
  #else
  false
  #endif
}

private extension View {
  @ViewBuilder func pinCorrection(_ pin: Binding<String>, disabled: Bool, refocus: @escaping () -> Void) -> some View {
    #if os(iOS)
    HStack(spacing: 4) {
      self
      Button {
        pin.wrappedValue = ""
        refocus()
      } label: {
        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          .frame(width: 44, height: 44).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("清空 PIN 并重新输入")
      .accessibilityIdentifier("clearParentPIN")
      .disabled(disabled || pin.wrappedValue.isEmpty)
      .opacity(pin.wrappedValue.isEmpty ? 0 : 1)
      .accessibilityHidden(pin.wrappedValue.isEmpty)
    }
    #else
    self
    #endif
  }
}

private struct ParentViewport<Content: View>: View {
  @ViewBuilder let content: Content
  var body: some View {
    GeometryReader { bounds in
      ScrollView {
        content
          .multilineTextAlignment(.center)
          .frame(maxWidth: 340)
          .padding(.horizontal, 16).padding(.vertical, 10)
          .frame(maxWidth: .infinity, minHeight: bounds.size.height)
      }
      .scrollBounceBehavior(.basedOnSize)
      #if os(iOS)
      .scrollDismissesKeyboard(.interactively)
      #endif
    }
  }
}

private struct ParentGate: View {
  let lockID: UUID
  @ObservedObject var account: Account
  @State private var pin = ""
  @State private var first = ""
  @State private var message = ""
  @State private var setting: Bool?
  @State private var editing = false
  @State private var mode = ParentChange.Mode.change
  @State private var retryAt: ContinuousClock.Instant?
  @State private var verifiedUntil: ContinuousClock.Instant?
  private var creationDeadline: ContinuousClock.Instant? {
    guard setting == true, !editing else { return nil }
    return verifiedUntil ?? account.setupDeadline
  }
  private var canCreate: Bool { creationDeadline.map { .now < $0 } ?? false }

  private func expireSetup() {
    enteringPIN = false
    first = ""
    pin = ""
    message = "验证已过期，请重新验证账号。"
  }
  @State private var changed = false
  @State private var request = 0
  @State private var checking = true
  @Environment(\.scenePhase) private var phase

  #if os(iOS)
  @Environment(\.verticalSizeClass) private var heightClass
  private var compact: Bool { heightClass == .compact }
  #else
  private var compact: Bool { false }
  #endif
  @FocusState private var enteringPIN: Bool

  var body: some View {
    ParentViewport { form }
  }

  private var form: some View {
    VStack(spacing: compact ? 10 : 18) {
      if !compact {
        Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.mint)
      }
      if editing {
        ParentChange(account: account, mode: mode, retryAt: $retryAt) { success in
          guard phase == .active, account.lockID == lockID else { return }
          editing = false
          if mode == .setup {
            if success { verifiedUntil = .now.advanced(by: .seconds(90)) }
          } else {
            if success { retryAt = nil }
            changed = success
          }
        }
      } else {
        Text(setting == true ? (first.isEmpty ? "设置家长 PIN" : "再次输入家长 PIN") : "家长锁").font(.title2.bold())
        if changed { Text("家长 PIN 已更新，请用新 PIN 解锁。").accessibilityIdentifier("pinChanged") }
        if setting == true && !canCreate {
          if account.viewer?.member?.vipTypes != nil {
            Text("首次设置需要家长验证当前账号。")
            Button("验证账号密码") { edit(.setup) }.buttonStyle(.borderedProminent)
              .accessibilityIdentifier("verifySetup")
          } else {
            Text("请家长退出并重新登录，设置本机的 6 位 PIN。")
          }
        } else if let setting {
          Text(setting ? "本机所有账号共用，请勿告诉孩子。" : "进入专区，请输入 6 位家长 PIN。")
          SecureField("6 位数字", text: $pin)
            #if os(iOS)
            .keyboardType(.numberPad)
            #endif
            .textFieldStyle(.roundedBorder).multilineTextAlignment(.center)
            .accessibilityIdentifier("parentPIN").focused($enteringPIN)
            .disabled(retryAt != nil || checking)
            .onChange(of: pin) {
              pin = String(pin.filter { $0.isASCII && $0.isNumber }.prefix(6))
              if !pin.isEmpty { message = "" }
              if pin.count == 6 && dismissPINKeyboard { enteringPIN = false }
            }
            .onSubmit { submitPIN(setting: setting) }
            .pinCorrection($pin, disabled: checking || retryAt != nil) { enteringPIN = true }
          Button(setting ? (first.isEmpty ? "下一步" : "确认设置") : "解锁") {
            submitPIN(setting: setting)
          }.buttonStyle(.borderedProminent).disabled(pin.count != 6 || checking || retryAt != nil)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("confirmPIN")
        } else if !checking {
          Button("重试") { checking = true; request += 1 }
        }
        if let retryAt {
          TimelineView(.periodic(from: .now, by: 1)) { _ in
            let left = ContinuousClock.now.duration(to: retryAt).components
            let seconds = max(1, Int(left.seconds) + (left.attoseconds > 0 ? 1 : 0))
            Text("尝试次数过多，\(seconds) 秒后可重试。")
              .monospacedDigit().foregroundStyle(.orange).accessibilityIdentifier("pinCountdown")
          }
        } else if !message.isEmpty {
          Text(message).foregroundStyle(.orange).accessibilityIdentifier("pinError")
        }
        if setting == false {
          HStack(spacing: 24) {
            Button("修改 PIN") { edit(.change) }.disabled(retryAt != nil).accessibilityIdentifier("changePIN")
            Button("忘记 PIN？") { edit(.recover) }.accessibilityIdentifier("forgotPIN")
          }.disabled(checking)
        }
        Button("返回普通片库") { account.lockParentGate(cancel: true) }.accessibilityIdentifier("cancelZone")
        Button("退出登录") { Task { await account.logout() } }.disabled(account.busy)
          .accessibilityIdentifier("logout")
      }
    }
      .task(id: creationDeadline) {
        guard let deadline = creationDeadline else { return }
        do { try await ContinuousClock().sleep(until: deadline) }
        catch { return }
        guard !Task.isCancelled, phase == .active, deadline == creationDeadline else { return }
        expireSetup()
      }
      .task(id: retryAt) {
        guard let deadline = retryAt else { return }
        do { try await ContinuousClock().sleep(until: deadline) }
        catch { return }
        if retryAt == deadline { retryAt = nil }
      }
      .task(id: request) {
        if setting == true, !pin.isEmpty, !canCreate {
          checking = false
          expireSetup()
          return
        }
        let value = pin
        pin = ""; first = ""
        let outcome = await ParentPIN.shared.check(value.isEmpty ? nil : value,
          action: setting == true && canCreate
            ? .create(account.viewer?.parentIdentity(at: account.service)) : .unlock)
        guard !Task.isCancelled, phase == .active else { checking = false; return }
        checking = false
        switch outcome {
        case .ready: setting = false; retryAt = nil; message = ""
        case .cooldown(let deadline): setting = false; retryAt = deadline; message = ""
        case .missing: setting = true; message = ""
        case .approved, .changed: break
        case .unlocked: account.unlockParentGate(lockID)
        case .failed(let reason): message = reason
        }
      }
      .onChange(of: phase) {
        if phase != .active { pin = ""; first = ""; editing = false; verifiedUntil = nil }
        else { checking = true; request += 1 }
      }
  }
  private func submitPIN(setting: Bool) {
    guard phase == .active, account.lockID == lockID, !editing, !checking, retryAt == nil,
          pin.count == 6, pin.allSatisfy({ $0.isASCII && $0.isNumber }) else { return }
    message = ""
    enteringPIN = false
    if setting && !canCreate { expireSetup(); return }
    if setting && first.isEmpty { first = pin; pin = ""; return }
    if setting && first != pin {
      first = ""; pin = ""; message = "两次输入不一致，请重新设置。"; return
    }
    checking = true
    request += 1
  }

  private func edit(_ next: ParentChange.Mode) {
    pin = ""; first = ""; message = ""; changed = false
    mode = next
    editing = true
  }

}
#endif

#if !os(tvOS)
private struct ParentChange: View {
  @ObservedObject var account: Account
  enum Mode { case change, recover, setup }
  let mode: Mode
  @Binding var retryAt: ContinuousClock.Instant?
  let finish: (Bool) -> Void
  @State private var approval: ParentPIN.Approval?
  @State private var email = ""
  @State private var secret = ""
  @State private var pin = ""
  @State private var first = ""
  @State private var message = ""
  @State private var request = 0
  @State private var checking = false
  @State private var retryable = false

  private enum Field { case email, password, pin }
  @FocusState private var focus: Field?
  private var needsLogin: Bool { mode != .change && approval == nil }
  private var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }

  var body: some View {
    Text(approval != nil ? (first.isEmpty ? "设置新 PIN" : "再次输入新 PIN") :
      (mode == .setup ? "验证家长账号" : mode == .recover ? "重置家长 PIN" : "验证当前 PIN")).font(.title2.bold())
    if needsLogin {
      Text(mode == .setup ? "请输入当前账号的邮箱和密码，验证后即可设置本机的家长 PIN。" :
        "请输入设置家长锁时的账号和密码。重置后，本机所有账号都使用新 PIN。")
      TextField("家长账号邮箱", text: $email)
        #if os(iOS)
        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
        #endif
        .focused($focus, equals: .email).submitLabel(.next)
        .onSubmit { focus = .password }
        .textFieldStyle(.roundedBorder).accessibilityIdentifier("parentEmail").disabled(checking)
      SecureField("账号密码", text: $secret).textContentType(.password)
        .focused($focus, equals: .password).submitLabel(.go)
        .onSubmit {
          if address.isEmpty { focus = .email }
          else if needsLogin { submit() }
        }
        .textFieldStyle(.roundedBorder).accessibilityIdentifier("parentPassword").disabled(checking)
    } else {
      SecureField("6 位数字", text: $pin)
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
        .textFieldStyle(.roundedBorder).accessibilityIdentifier("editPIN").focused($focus, equals: .pin)
        .onSubmit { if !needsLogin { submit() } }
        .onChange(of: pin) {
          pin = String(pin.filter { $0.isASCII && $0.isNumber }.prefix(6))
          if !pin.isEmpty { message = "" }
          if pin.count == 6 && dismissPINKeyboard { focus = nil }
        }
        .disabled(checking)
        .pinCorrection($pin, disabled: checking) { focus = .pin }
    }
    if needsLogin, let deadline = account.loginDeadline {
      TimelineView(.periodic(from: .now, by: 1)) { _ in
        let seconds = max(1, Int(ContinuousClock.now.duration(to: deadline).components.seconds) + 1)
        Text("\(seconds) 秒后可重新验证").monospacedDigit().accessibilityIdentifier("recoveryWait")
      }
      .task(id: deadline) {
        do { try await ContinuousClock().sleep(until: deadline) } catch { return }
        account.finishLoginWait(deadline)
      }
    } else if !message.isEmpty { Text(message).foregroundStyle(.orange).accessibilityIdentifier("editError") }
    HStack(spacing: 24) {
      Button("取消") {
        focus = nil
        email = ""; secret = ""; pin = ""; first = ""
        finish(false)
      }.accessibilityIdentifier("cancelPIN")
        .disabled(checking && approval != nil)
      Button(checking ? "处理中…" : (first.isEmpty ? "下一步" : "确认更新"), action: submit)
        .buttonStyle(.borderedProminent)
        .disabled(!canSubmit)
        .keyboardShortcut(needsLogin ? nil : .defaultAction)
        .accessibilityIdentifier("submitEditPIN")
    }
    .task(id: approval?.expires) {
      guard let expiry = approval?.expires else { return }
      do { try await ContinuousClock().sleep(until: expiry) } catch { return }
      guard !checking else { return }
      approval = nil
      pin = ""; first = ""
      message = "验证已过期，请重新验证。"
    }
    .task(id: request) {
      guard checking else { return }
      let result: ParentPIN.Outcome
      if let approval {
        result = await ParentPIN.shared.check(pin, action: .replace(approval))
      } else if needsLogin {
        result = await authenticate()
      } else {
        result = await ParentPIN.shared.check(pin, action: .verifyOld)
      }
      guard !Task.isCancelled else { return }
      checking = false
      pin = ""; first = ""
      if !retryable { secret = "" }
      switch result {
      case .approved(let token): approval = token; email = ""
      case .cooldown(let deadline): retryAt = deadline; finish(false)
      case .ready where mode == .setup: finish(true)
      case .changed: finish(true)
      case .failed(let reason): message = reason
      default: finish(false)
      }
    }
  }

  private var canSubmit: Bool {
    !checking && (needsLogin ? account.loginDeadline == nil && !address.isEmpty && !secret.isEmpty : pin.count == 6)
  }

  private func submit() {
    guard canSubmit else { return }
    focus = nil
    message = ""
    if approval != nil {
      if first.isEmpty { first = pin; pin = ""; return }
      guard pin == first else {
        first = ""; pin = ""; message = "两次输入不一致，请重新设置。"; return
      }
    }
    retryable = false
    checking = true
    request += 1
  }

  @MainActor private func authenticate() async -> ParentPIN.Outcome {
    if let deadline = account.loginDeadline {
      guard deadline <= .now else { return .failed("登录请求过于频繁，请稍后重试。") }
      account.finishLoginWait(deadline)
    }
    let temporary = Service(site: account.site)
    do {
      let viewer = try await temporary.login(email: address, secret: secret)
      // Close the verification session even when the form was dismissed mid-request.
      let logout = Task { try? await temporary.logout(viewer.csrfToken) }
      await logout.value
      guard !Task.isCancelled, let identity = viewer.parentIdentity(at: temporary)
        else { return .failed("无法核对账号，请重试。") }
      if mode == .setup {
        guard identity == account.viewer?.parentIdentity(at: account.service) else {
          return .failed("请使用当前登录的账号验证。")
        }
        return .ready
      }
      return await ParentPIN.shared.check(action: .recover(identity))
    } catch {
      account.rememberLoginWait(from: temporary)
      retryable = temporary.loginDeadline != nil || error is URLError ||
        error as? ServiceError == .unavailable || error as? LoginIssue == .throttled
      if retryable { return .failed("验证暂时不可用，请重试。") }
      if let issue = error as? LoginIssue { return .failed(issue.localizedDescription) }
      if error as? ServiceError == .expired || error as? ServiceError == .rejected {
        return .failed(mode == .setup ? "请使用当前登录的账号验证。" : "请使用设置家长锁时的账号和密码。")
      }
      return .failed("暂时无法验证家长账号，请稍后重试。")
    }
  }
}
#endif

private struct DeviceChoiceSheet: View {
  let limit: DeviceLimit
  let finish: (String?) -> Void
  @State private var selection: String?

  private var choices: some View {
    ForEach(limit.devices, id: \.replaceDevice) { item in
      Button {
        selection = item.replaceDevice
      } label: {
        HStack {
          VStack(alignment: .leading) {
            Text(item.device + " #" + item.suffix)
            Text("最近活跃 " + deviceTime(item.lastSeenAt)).font(.subheadline)
          }
          Spacer()
          Image(systemName: selection == item.replaceDevice ? "checkmark.circle.fill" : "circle")
        }
      }.accessibilityIdentifier("choice-" + item.suffix)
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("已达到 3 台设备上限").font(.title2.bold())
      Text(limit.remaining > 1 ? "还需选择 " + String(limit.remaining) + " 台设备，最后确认后一起退出。" : "请选择要退出的旧设备，为本机腾出名额。")
      #if os(tvOS)
      ScrollView { VStack(spacing: 20) { choices }.padding(32) }
      #else
      List { choices }
      #endif
      HStack {
        Button("取消登录") { finish(nil) }
        Spacer()
        Button(limit.remaining > 1 ? "继续选择" : "退出所选设备并登录") { finish(selection) }
          .disabled(selection == nil).accessibilityIdentifier("replaceLogin")
      }
    }.padding()
    #if os(macOS)
    .frame(width: 480, height: 440)
    #endif
  }
}

private func deviceTime(_ value: String) -> String {
  let format = ISO8601DateFormatter()
  format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
  return format.date(from: value)?.formatted(date: .abbreviated, time: .shortened) ?? value
}

private struct DeviceListButton: View {
  @ObservedObject var account: Account
  @State private var showing = false

  var body: some View {
    Button { showing = true } label: {
      Label("登录设备", systemImage: "desktopcomputer")
    }
    .accessibilityIdentifier("loginDevices")
    .sheet(isPresented: $showing) {
      LoginDevices(account: account, source: account.service)
    }
  }
}

struct LoginDevices: View {
  struct Device: Decodable, Identifiable {
    struct Login: Decodable {
      let createdAt: String
      let status: String
      let provider: String?
      var detail: String {
        let method = provider == "password" ? "密码" : provider == "passcode" ? "通行码" : "其他"
        let state = status == "active" ? "已登录" : status == "revoked" ? "已退出" : "已失效"
        return method + " · " + state
      }
    }
    let id, device, lastSeenAt: String
    let activeCount: Int
    let current, legacy: Bool
    let logins: [Login]
    var title: String { device + " #" + id.prefix(6) }
  }
  struct Response: Decodable { let devices: [Device] }
  struct Revocation: Decodable { let selfRevoked: Bool
    enum CodingKeys: String, CodingKey { case selfRevoked = "self" }
  }
  @ObservedObject var account: Account
  let source: Service
  @Environment(\.dismiss) private var dismiss
  @State private var devices: [Device] = []
  @State private var pending: Device?
  @State private var loading = false
  @State private var errorText: String?
  @State private var expanded: String?

  private func reload(removing device: Device? = nil) async {
    guard !loading, account.service === source, let viewer = account.viewer else { return }
    loading = true
    errorText = nil
    defer { loading = false }
    do {
      if let device {
        guard !device.current, device.activeCount > 0, device.id.count == 64,
          device.id.allSatisfy({ $0.isHexDigit }) else { throw ServiceError.invalid }
        let result: Revocation = try await source.request("auth/devices/" + device.id, csrf: viewer.csrfToken, deleting: true)
        guard account.service === source else { return }
        if result.selfRevoked { account.expireSession(); return }
        devices.removeAll { $0.id == device.id }
      }
      let response: Response = try await source.request("auth/devices")
      guard account.service === source, !Task.isCancelled else { return }
      devices = response.devices
    } catch {
      guard account.service === source, !Task.isCancelled else { return }
      if error as? ServiceError == .expired { account.expireSession() }
      else { errorText = "无法确认设备状态，请刷新后重试。" }
    }
  }

  var body: some View {
    VStack(spacing: 12) {
      HStack {
        Text("登录设备").font(.headline)
        Spacer()
        Button("刷新") { Task { await reload() } }.disabled(loading)
        Button("关闭") { dismiss() }.accessibilityIdentifier("closeDevices")
      }.padding(.horizontal)
      if loading { ProgressView() }
      if let errorText { Text(errorText).foregroundStyle(.orange) }
      if !devices.isEmpty {
        let used = devices.filter { $0.activeCount > 0 }.count
        let admin = account.viewer?.role == "admin"
        Text(admin ? "已登录 \(used) 台 · 管理员不限数量" : "已登录 \(used) 台 · 最多 3 台")
          .font(.subheadline)
        if !admin && used > 3 { Text("请移除 \(used - 3) 台旧设备，保留常用设备。").foregroundStyle(.orange) }
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          ForEach(devices) { device in
            VStack(alignment: .leading, spacing: 8) {
              Text(device.title).font(.headline)
              Text(device.current ? "当前设备" : device.activeCount > 0 ? "已登录" : "已退出或失效")
              if let login = device.logins.first {
                Text("最近登录 " + deviceTime(login.createdAt)).font(.subheadline).foregroundStyle(.secondary)
              }
              Text("最近活跃 " + deviceTime(device.lastSeenAt)).font(.subheadline).foregroundStyle(.secondary)
              if device.legacy { Text("旧版单次登录").font(.caption) }
              Button(expanded == device.id ? "收起记录" : "登录记录") {
                expanded = expanded == device.id ? nil : device.id
              }
              if expanded == device.id {
                ForEach(device.logins.indices, id: \.self) { i in
                  Text(deviceTime(device.logins[i].createdAt) + " · " + device.logins[i].detail).font(.subheadline)
                }
              }
              if !device.current && device.activeCount > 0 {
                Button("退出此设备", role: .destructive) { pending = device }
                  .accessibilityIdentifier("revokeDevice-" + device.id)
              }
            }.padding(.vertical, 6)
            #if !os(tvOS)
            .buttonStyle(.borderless)
            #endif
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
      }.disabled(loading)
    }
    .padding(.vertical)
    #if os(macOS)
    .frame(width: 480, height: 500)
    #endif
    .task { await reload() }
    .alert(item: $pending) { device in
      Alert(title: Text("退出 " + device.title + "？"), message: Text("将结束本账号在该设备上的全部登录。"),
        primaryButton: .destructive(Text("确认退出")) { Task { await reload(removing: device) } },
        secondaryButton: .cancel(Text("取消")))
    }
  }
}
