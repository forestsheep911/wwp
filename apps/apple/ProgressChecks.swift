import CoreMedia
import Foundation

@main
struct ProgressChecks {
  private static func checkTitleAccess() throws {
    func work(_ groups: [String]) throws -> Work {
      let data = try JSONSerialization.data(withJSONObject: [
        "assetKey": "sample", "title": "Sample", "metadata": ["accessGroups": groups]
      ])
      return try JSONDecoder().decode(Work.self, from: data)
    }
    func viewer(_ types: [String]?, active: Bool = true) -> Viewer {
      Viewer(role: "member", member: .init(id: "fixture", name: "Test", canPlay: active,
        vipTypes: types), csrfToken: "")
    }
    let session = viewer(["cinema"])
    precondition(session.permitsEmailRestore(boundTo: "fixture"))
    precondition(!session.permitsEmailRestore(boundTo: nil))
    precondition(!session.permitsEmailRestore(boundTo: "other"))
    for flag in [true, false] {
      let response = Viewer(role: "member", member: .init(id: "fixture", name: "Test",
        canPlay: true, emailAccount: flag), csrfToken: "")
      precondition(response.permitsEmailRestore(boundTo: nil) == flag)
      precondition(response.permitsEmailRestore(boundTo: "fixture") == flag)
      precondition(!response.permitsEmailRestore(boundTo: "other"))
    }
    print("Email restore checks passed for legacy, matching, changed and denied members")
    let movie = try work([]), short = try work([" ＢＬ "]), restricted = try work(["bl", "成人向"])
    let bl = viewer(["bl"]), cinema = viewer(["cinema"]), combo = viewer(["cinema", "bl"])
    precondition(bl.canPlay(short) && !bl.canPlay(movie) && !bl.canPlay(restricted))
    precondition(cinema.canPlay(movie) && !cinema.canPlay(short))
    precondition(combo.canPlay(movie) && combo.canPlay(short) && !combo.canPlay(restricted))
    precondition(viewer(["adult"]).canPlay(restricted))
    precondition(!viewer([], active: false).canPlay(movie))
    precondition(viewer(nil).canPlay(movie) && !viewer(nil, active: false).canPlay(movie))
    precondition(Viewer(role: "admin", member: nil, csrfToken: "").canPlay(restricted))
    print("Title access passed for browse-only, cinema, BL, combined, adult, passcode and admin")
  }

  private static func checkDiagnostics() {
    let time = StreamDiagnostic.reportedTime
    precondition(time(.error, .seekTimeout, 2180, 5) == 2180)
    precondition(time(.error, .loadTimeout, 2180, 0) == 2180)
    precondition(time(.stalled, nil, 2180, 2183) == 2180)
    precondition(time(.retry, nil, 2180, 5) == 2180)
    precondition(time(.playing, nil, 2180, 2183) == 2183)
    precondition(time(.error, .seekTimeout, .nan, 5) == 5)
    func span(_ start: Int64, _ end: Int64) -> CMTimeRange {
      CMTimeRange(start: CMTime(value: start, timescale: 1), end: CMTime(value: end, timescale: 1))
    }
    let ranges = [span(60, 80), span(14, 25), span(10, 15), .invalid, span(25, 30)]
    let end = StreamDiagnostic.contiguousEnd
    precondition(end(12, ranges) == 30)
    precondition(end(30, ranges) == nil)
    precondition(end(50, ranges) == nil)
    precondition(end(60, ranges) == 80)
    precondition(end(nil, ranges) == nil)
    print("Diagnostic checks passed for seek, retry, discontinuities and invalid ranges")
  }

  private static func checkTransferRates() {
    let start = ContinuousClock.now
    var last = TransferSample(time: start, media: 100, received: ["en0": 0])
    func read(_ second: Int, _ media: Int64?, _ device: UInt32) -> String? {
      var sample = TransferSample(time: start.advanced(by: .seconds(second)), media: media, received: ["en0": device])
      let value = sample.rate(since: last)
      last = sample
      return value
    }
    precondition(read(1, 100, 2000) == "设备 ↓ 2.0 KB/s")
    precondition(read(2, 100, 3000) == "设备 ↓ 1.0 KB/s")
    precondition(read(3, 6_000_100, 4000) == "影片 ↓ 2.0 MB/s")
    precondition(read(4, 6_003_100, 5000) == "影片 ↓ 3.0 KB/s")
    precondition(read(5, 0, 6000) == "设备 ↓ 1.0 KB/s")
    precondition(read(6, 4000, 7000) == "影片 ↓ 4.0 KB/s")
    precondition(read(10, 20000, 10000) == nil)
    precondition(read(11, 21000, 10000) == "影片 ↓ 1.0 KB/s")
    for tick in 12...14 { precondition(read(tick, 21000, 10000) == "设备 ↓ 0.0 KB/s") }
    precondition(read(15, 8_021_000, 12000) == "设备 ↓ 2.0 KB/s")
    precondition(read(16, 9_021_000, 12000) == "影片 ↓ 1.0 MB/s")
    for tick in 17...24 { precondition(read(tick, 9_021_000, 12000) == "设备 ↓ 0.0 KB/s") }
    precondition(read(25, 18_021_000, 0) == nil)
    precondition(read(26, 18_024_000, 3000) == "影片 ↓ 3.0 KB/s")
    // A new radio has an unrelated cumulative byte count. Wait for a
    // second sample before displaying the device rate after handoff.
    var cellular = TransferSample(time: start.advanced(by: .seconds(27)), media: nil, received: ["pdp_ip0": 800_000_000])
    var cadence = TransferCadence()
    precondition(cadence.interval == .milliseconds(250))
    cadence.record("影片 ↓ 3.0 KB/s")
    precondition(cadence.interval == .seconds(1))
    let handoff = cellular.rate(since: last)
    precondition(handoff == nil)
    cadence.record(handoff)
    precondition(cadence.interval == .milliseconds(250))
    var fast = TransferSample(time: cellular.time.advanced(by: cadence.interval), media: nil, received: ["pdp_ip0": 800_250_000])
    let recovered = fast.rate(since: cellular)
    precondition(recovered == "设备 ↓ 1.0 MB/s")
    cadence.record(recovered)
    precondition(cadence.interval == .seconds(1))
    cadence.record(nil)
    cadence.record(nil)
    precondition(cadence.interval == .seconds(1))
    var traffic = TransferSample(time: start.advanced(by: .seconds(28)), media: 500, received: ["pdp_ip0": 812_000_000])
    precondition(traffic.rate(since: cellular) == "设备 ↓ 12.0 MB/s")
    var video = TransferSample(time: start.advanced(by: .seconds(29)), media: 1500, received: ["pdp_ip0": 836_000_000])
    precondition(video.rate(since: traffic) == "影片 ↓ 1.0 KB/s")
    print("Transfer checks passed for stale logs, counter reset, network handoff and competing traffic")
  }

  @MainActor static func main() async throws {
    checkDiagnostics()
    checkTransferRates()
    try checkTitleAccess()
    let first = "wwp.sync." + UUID().uuidString, second = first + ".second"
    let aStore = UserDefaults(suiteName: first)!, bStore = UserDefaults(suiteName: second)!
    defer {
      aStore.removePersistentDomain(forName: first)
      bStore.removePersistentDomain(forName: second)
    }
    let a = Account(store: aStore), b = Account(store: bStore)
    precondition(a.service.origin.host == "127.0.0.1" && b.service.origin.host == "127.0.0.1")
    let user = "one@example.test"
    let film = try JSONDecoder().decode(Work.self, from: Data("""
      {"assetKey":"work","title":"极夜之湖","publicId":"w_123","variants":[
        {"assetKey":"episode/1","label":"第一集"},{"assetKey":"episode/2","label":"第二集"}]}
      """.utf8))
    let one = Selection(key: "episode/1", line: .international)
    let two = Selection(key: "episode/2", line: .domestic)
    func play(_ client: Account, _ choice: Selection, _ seconds: Double) {
      client.save(film, choice: choice, seconds: seconds, duration: 24, source: client.service)
    }
    await a.login(email: user, secret: UUID().uuidString)
    await b.login(email: user, secret: UUID().uuidString)
    precondition(a.canSync && b.canSync && !a.syncEnabled && !b.syncEnabled)
    play(a, one, 12.25)
    await a.syncProgress()
    await b.syncProgress(enable: true)
    precondition(b.syncEnabled && b.recent.isEmpty)
    await a.syncProgress(enable: true)
    await b.syncProgress()
    precondition(b.recent == a.recent && b.recent.first?.episode == "第一集")
    let previous = OnlineResume(assetKey: "work", publicId: nil, name: "Sample", id: "episode/1",
      episode: "1", line: .international, seconds: 12, duration: 24)
    let other = OnlineResume(assetKey: "work", publicId: nil, name: "Sample", id: "episode/2",
      episode: "2", line: .domestic, seconds: 5, duration: 24)
    precondition(Selection(key: previous.id, history: [other], resume: previous).line == .international)
    precondition(Selection(key: other.id, history: [previous, other], resume: previous).line == .domestic)
    precondition(Selection(key: "episode/3", history: [previous], resume: previous).line == .domestic)
    precondition(Selection(key: previous.id, history: [previous], resume: other).line == .international)
    // A legacy route change alone must not block another device's edit.
    play(b, Selection(key: one.key, line: .domestic), 12.25)
    play(a, one, 12.75)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.syncConflict == nil && b.recent == a.recent && b.recent.first?.seconds == 12.75)
    play(a, one, 12.25)
    await a.syncProgress()
    await b.syncProgress()
    if CommandLine.arguments.contains("--windows") {
      let check = Process()
      check.executableURL = URL(fileURLWithPath: "/usr/bin/env")
      check.arguments = ["dotnet", "apps/native-tests/bin/Debug/net10.0/CatalogChecks.dll", "--sync"]
      try check.run()
      check.waitUntilExit()
      precondition(check.terminationStatus == 0)
      await a.syncProgress()
      await b.syncProgress()
      precondition(a.recent == b.recent && a.recent.first?.seconds == 14.5 && a.recent.first?.line == .domestic)
    }
    play(a, one, 13)
    play(b, two, 6)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.recent.map(\.seconds) == [6, 13] && b.syncConflict == nil)
    await a.syncProgress()
    play(a, one, 17)
    play(b, one, 19)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.syncConflict?.ids == [one.key] && b.recent.first?.seconds == 19)
    play(a, one, 21)
    await a.syncProgress()
    await b.syncProgress(prefer: .local)
    precondition(b.syncConflict?.remote.entries.first?.seconds == 21)
    await b.syncProgress(prefer: .remote)
    precondition(b.recent == a.recent && b.recent.first?.seconds == 21)
    play(a, one, 24)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.recent.count == 1 && b.recent.first?.id == two.key)
    play(a, two, 11)
    b.forget(two.key)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.syncConflict?.ids == [two.key])
    await b.syncProgress(prefer: .local)
    await a.logout()
    precondition(a.recent.isEmpty && !a.syncEnabled)
    await a.login(email: user, secret: UUID().uuidString)
    precondition(a.syncEnabled && a.recent.isEmpty)
    a.disableSync()
    play(a, one, 8)
    await a.syncProgress()
    await b.syncProgress()
    precondition(b.recent.isEmpty)
    play(b, two, 9)
    await b.syncProgress()
    let source = a.service
    let remote = try await a.siteProgress(from: source)
    let entry = remote.entries.first!
    precondition(entry.id == two.key)
    let choice = SiteResumeChoice(entry: entry, local: nil)
    play(a, two, 5)
    do {
      _ = try await a.adopt(choice, from: source)
      preconditionFailure("Local edit lost")
    } catch SiteResumeError.changed {}
    precondition(a.recent.first?.seconds == 5)
    _ = try await a.adopt(SiteResumeChoice(entry: entry, local: a.recent.first), from: source)
    precondition(!a.syncEnabled && a.recent.map(\.seconds) == [9, 8])
    let unchanged = try await a.siteProgress(from: source)
    precondition(unchanged.entries == remote.entries && unchanged.revision == remote.revision)
    await a.syncProgress(enable: true)
    await b.syncProgress()
    precondition(b.recent.map(\.seconds) == [8, 9])
    let historyKey = OnlineResume.namespace(b.viewer!, origin: b.service.origin)!
    let intact = b.recent
    let snapshot = try await b.siteProgress(from: b.service)
    await b.logout()
    let good = String(decoding: try JSONEncoder().encode(intact[0]), as: UTF8.self)
    bStore.set(Data("[null,\(good),{\"id\":\"episode/2\"},\(good)]".utf8), forKey: historyKey)
    bStore.removeObject(forKey: historyKey + ".enabled")
    await b.login(email: user, secret: UUID().uuidString)
    precondition(b.recent == [intact[0]])
    await b.syncProgress(enable: true)
    let repaired = try await b.siteProgress(from: b.service)
    precondition(b.recent == intact && repaired.revision == snapshot.revision)
    await b.logout()
    bStore.set(Data("[".utf8), forKey: historyKey)
    await b.login(email: user, secret: UUID().uuidString)
    let recovered = try await b.siteProgress(from: b.service)
    precondition(b.recent == intact && recovered.revision == snapshot.revision)
    print("Recovered partial and truncated history without changing site revision")
    a.disableSync()
    a.forget(one.key)
    play(b, two, 17)
    await b.syncProgress()
    let later = try await a.siteProgress(from: source)
    let selected = SiteResumeChoice(entry: later.entries.first!, local: entry)
    _ = try await a.adopt(selected, from: source)
    precondition(!a.syncEnabled && a.recent.map(\.seconds) == [17])
    await a.syncProgress(enable: true)
    await b.syncProgress()
    // A local-only removal leaves the other device's episode intact on re-enable.
    precondition(a.syncConflict == nil && b.recent == a.recent)
    precondition(b.recent.map(\.id) == [two.key, one.key] && b.recent.map(\.seconds) == [17, 8])
    let restored = try await a.siteProgress(from: source)
    precondition(restored.entries == later.entries && restored.revision == later.revision)
    // Replaying a cleared episode cancels its pending deletion.
    let pendingKey = historyKey + ".pendingRemovals"
    a.forget(one.key)
    precondition(aStore.stringArray(forKey: pendingKey) == [one.key])
    play(a, one, 8)
    precondition(aStore.object(forKey: pendingKey) == nil)
    // A damaged second row must not undo an explicit removal or delete the second episode.
    a.forget(one.key)
    await a.logout()
    aStore.set(Data("[null]".utf8), forKey: historyKey)
    await a.login(email: user, secret: UUID().uuidString)
    precondition(aStore.object(forKey: pendingKey) == nil)
    print("Recovered unrelated progress while preserving the explicit removal")
    await b.syncProgress()
    precondition(a.syncConflict == nil && b.recent == a.recent && b.recent.map(\.seconds) == [17])
    precondition(b.recent.first?.id == two.key)
    // The remote edit must win if the member explicitly chooses it after recovery.
    play(a, one, 5)
    await a.syncProgress()
    await b.syncProgress()
    a.forget(one.key)
    await a.logout()
    play(b, one, 14)
    await b.syncProgress()
    aStore.set(Data("[".utf8), forKey: historyKey)
    await a.login(email: user, secret: UUID().uuidString)
    precondition(a.syncConflict?.ids == [one.key])
    precondition(aStore.stringArray(forKey: pendingKey) == [one.key])
    await a.syncProgress(prefer: .remote)
    precondition(a.recent == b.recent && a.recent.map(\.seconds) == [14, 17])
    precondition(aStore.object(forKey: pendingKey) == nil)
    print("Preserved the concurrent site edit after resolving a recovered deletion")
    let cuts = try JSONDecoder().decode(Work.self, from: Data("""
      {"assetKey":"work","title":"极夜之湖","publicId":"w_123","metadata":{"kind":"series"},"variants":[
        {"assetKey":"episode/1","label":"第一集","metadata":{"durationSeconds":24,"resolution":"1080p"}},
        {"assetKey":"episode/hd","label":"第一集","metadata":{"durationSeconds":24,"resolution":"4K"}}]}
      """.utf8))
    let hd = Selection(key: "episode/hd", line: .domestic)
    func changeQuality() {
      let prior = a.recent.first { $0.id == one.key }!
      a.save(cuts, choice: hd, seconds: prior.seconds, duration: 24, source: a.service, replacing: prior)
      precondition(a.recent.first?.id == hd.key && !a.recent.contains(prior))
    }
    changeQuality()
    await a.logout()
    var damaged = try JSONSerialization.jsonObject(with: aStore.data(forKey: historyKey)!) as! [Any]
    damaged.append(NSNull())
    aStore.set(try JSONSerialization.data(withJSONObject: damaged), forKey: historyKey)
    await a.login(email: user, secret: UUID().uuidString)
    await b.syncProgress()
    precondition(a.recent.map(\.id) == [hd.key, two.key] && a.recent == b.recent)
    print("Recovered quality transfer without restoring the old copy")
    play(b, one, 9)
    await b.syncProgress()
    await a.syncProgress()
    changeQuality()
    play(b, one, 18)
    await b.syncProgress()
    await a.syncProgress()
    precondition(a.syncConflict?.ids == [one.key])
    await a.syncProgress(prefer: .remote)
    await b.syncProgress()
    precondition(a.recent == b.recent && b.recent.first { $0.id == one.key }?.seconds == 18)
    print("Concurrent edit survived a quality transfer")
    a.disableSync()
    changeQuality()
    await a.syncProgress(enable: true)
    await b.syncProgress()
    precondition(a.recent == b.recent && b.recent.first { $0.id == one.key }?.seconds == 18)
    print("Offline quality change preserved the site checkpoint")
    await a.logout()
    await a.login(email: "two@example.test", secret: UUID().uuidString)
    precondition(a.recent.isEmpty && !a.syncEnabled)
    do {
      _ = try await a.adopt(selected, from: source)
      preconditionFailure("Previous login accepted")
    } catch SiteResumeError.changed {}
    print("Site resume preserved unrelated changes, pending deletion, local edits, opt-out and account isolation")
    await a.syncProgress(enable: true)
    precondition(a.recent.isEmpty && a.syncEnabled)
    await a.logout()
    await b.logout()
    print("Two clients passed opt-in, opt-out, independent edits, conflicts, stale choice, completion, deletion, login and account isolation")
  }
}
