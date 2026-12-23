import Foundation
import AVFoundation
import AppKit

@main
struct MacChecks {
  @MainActor static func checkCaptionMemory(_ root: URL, _ srt: URL, _ store: UserDefaults) async throws {
    let movie = root.appending(path: "captions.mp4")
    try FileHandle.standardInput.readDataToEndOfFile().write(to: movie)
    try FileManager.default.copyItem(at: srt, to: root.appending(path: "captions.srt"))
    let library = MacFiles(store: store)
    let film = await library.add([movie])!
    let history = History(store: store)
    for pass in 0...3 {
      let queue = MacQueue([film], starting: film, history: history)
      let captions = MacSubtitles(store: store)
      queue.player.isMuted = true
      queue.start(captions: captions)
      defer { queue.stop(); captions.stop() }
      for _ in 0..<100 where !queue.ready || captions.name == nil {
        try await Task.sleep(for: .milliseconds(50))
      }
      precondition(queue.ready && captions.name == "captions.srt")
      let tracks = await EmbeddedSubtitles.load(queue.player.currentItem!)!
      if pass == 0 {
        precondition(captions.enabled)
        var choices: [Int?] = []
        for next: Int? in [nil, 0, 1] {
          _ = captions.cycle(tracks, on: queue.player) { _, index in choices.append(index) }
          for _ in 0..<50 where tracks.current != next { try await Task.sleep(for: .milliseconds(50)) }
          precondition(!captions.enabled && tracks.current == next)
        }
        precondition(choices == [nil, 0, 1])
      } else if pass == 3 {
        precondition(captions.enabled)
        captions.useEmbedded()
        tracks.select(1, on: queue.player)
        captions.remember(tracks, index: 1)
      } else if pass == 1 {
        for _ in 0..<50 where tracks.current != 1 { try await Task.sleep(for: .milliseconds(50)) }
        precondition(!captions.enabled && tracks.current == 1)
        tracks.select(nil, on: queue.player)
        captions.remember(tracks, index: nil)
      } else {
        precondition(!captions.enabled && EmbeddedSubtitles.isMuted(tracks.item))
        captions.toggle()
      }
    }
    let next = root.appending(path: "moved.mp4")
    try FileManager.default.moveItem(at: movie, to: next)
    let moved = await library.relink(film, to: next, history: history)!
    precondition(store.object(forKey: MacSubtitles.preferenceKey(film)) == nil)
    precondition(store.dictionary(forKey: MacSubtitles.preferenceKey(moved)) != nil)
    library.remove(moved, history: history)
    precondition(store.object(forKey: MacSubtitles.preferenceKey(moved)) == nil)
    print("Mac subtitle memory passed: adjacent, embedded, off, re-enable, relink and removal")
  }

  @MainActor static func main() async throws {
    let variants = try JSONDecoder().decode([Work.Variant].self, from: Data("""
      [{"assetKey":"secret-key","label":"第一集"},{"assetKey":"second","label":"原始 B","metadata":{"edition":"剪辑版","resolution":"2160p","videoDynamicRange":"HDR10"}}]
      """.utf8))
    precondition(Work.Variant.matchingIndices(variants, query: " ") == [0, 1])
    precondition(Work.Variant.matchingIndices(variants, query: "  剪辑  b hdr 2160 ") == [1])
    precondition(Work.Variant.matchingIndices(variants, query: "#2 HDR") == [1])
    for query in ["#20", "#1 hdr", "secret-key", "#0"] {
      precondition(Work.Variant.matchingIndices(variants, query: query).isEmpty)
    }
    print("Version search passed: combined terms, source order, original label, no asset keys")
    if CommandLine.arguments.contains("--index") {
      struct Index: Decodable {
        struct Row: Decodable { let result: Work }
        let entries: [String: Row]
      }
      let index = try JSONDecoder().decode(Index.self, from: FileHandle.standardInput.readDataToEndOfFile())
      let films = index.entries.values.map(\.result)
      precondition(!films.isEmpty)
      var count = 0
      for film in films {
        precondition(!film.name.isEmpty && !film.assetKey.isEmpty)
        let variants = film.variants ?? []
        precondition(Set(variants.map(\.id)).count == variants.count)
        for version in variants {
          precondition(!version.heading.isEmpty && !version.id.isEmpty)
          if let resolution = version.metadata?.resolution { precondition(version.summary.contains(resolution)) }
          if !version.summary.isEmpty { count += 1 }
        }
      }
      print("Apple decoded \(films.count) records, \(count) variant specs and \(films.filter { !$0.posters.isEmpty }.count) poster lists")
      return
    }
    if CommandLine.arguments.contains("--ratings") {
      struct Case: Decodable { let film: Work; let score: Int? }
      let cases = try JSONDecoder().decode([Case].self, from: FileHandle.standardInput.readDataToEndOfFile())
      precondition(!cases.isEmpty)
      for item in cases { precondition(item.film.score == item.score, "Rating mismatch " + item.film.id) }
      print("Apple matched web ratings for \(cases.count) cases")
      return
    }
    var searches = RecentSearches()
    for n in 0..<10 { searches.remember("片名 \(n)") }
    searches.remember("  A+b  ")
    searches.remember("a+B")
    searches.remember("  ")
    searches.remember(String(repeating: "x", count: 121))
    precondition(searches.entries.count == 8 && searches.entries.first?.term == "a+B" && searches.entries.last?.term == "片名 3")
    searches.remember("A+B", scope: .shorts)
    precondition(searches.entries.count == 8 && searches.entries.first?.label == "A+B · 仅短剧")
    searches.remember("a+b", scope: .all)
    precondition(searches.entries.count == 8 && searches.entries.first?.label == "a+b · 全部")
    searches.remember("a+b", scope: .library)
    searches.remember("短剧关键词", scope: .shorts)
    searches.removeShortsOnly()
    precondition(searches.entries.first?.label == "a+b · 仅影视" && searches.entries.count == 7)
    print("Recent search scopes, revocation, trimming, deduplication, order and capacity passed")
    if CommandLine.arguments.contains("--searches") { return }
    let suite = "wwp.checks." + UUID().uuidString
    let store = UserDefaults(suiteName: suite)!
    defer { store.removePersistentDomain(forName: suite) }
    let files = MacFiles(store: store)
    let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "WWP/scene1.mp4")
    let original = try Data(contentsOf: url)
    let film = await files.add([url, url, url.deletingLastPathComponent().appending(path: "missing.mp4")])!
    precondition(files.files.count == 1 && files.issue != nil && film.duration == 24)
    files.toggle(film)
    let restored = MacFiles(store: store)
    precondition(restored.favorites.contains(film.id) && restored.files.first?.url == url)
    let removalHistory = History(store: store)
    removalHistory.setBookmarks([3], for: film)
    restored.remove(film, history: removalHistory)
    precondition(History(store: store).bookmarks(film).isEmpty)
    let unchanged = try Data(contentsOf: url)
    precondition(unchanged == original && restored.files.isEmpty && restored.favorites.isEmpty)
    print("Local import, duplicate, missing file, persisted favorite and non-destructive removal passed")

    let fm = FileManager.default
    let root = fm.temporaryDirectory.appending(path: suite, directoryHint: .isDirectory)
    let nested = root.appending(path: "第 1 季", directoryHint: .isDirectory)
    try fm.createDirectory(at: nested, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let empty = await restored.add([root])
    precondition(empty == nil && restored.issue != nil)
    let one = nested.appending(path: "第 1 集.MP4")
    let two = nested.appending(path: "第 2 集.mp4")
    try original.write(to: two)
    try original.write(to: one)
    try original.write(to: root.appending(path: ".hidden.mp4"))
    try Data().write(to: root.appending(path: "notes.txt"))
    try fm.createSymbolicLink(at: nested.appending(path: "loop"), withDestinationURL: root)
    let first = await restored.add([root, nested, two])
    precondition(first?.title == "第 1 集" && restored.issue == nil && !restored.importing)
    precondition(restored.files.map { $0.film.title } == ["第 1 集", "第 2 集"])
    precondition(first?.folderLabel == "第 1 季")
    precondition(first?.matchesLibrarySearch([suite, "1 季", "1 集", "mp4"]) == true)
    precondition(first?.matchesLibrarySearch(["第 2 季"]) == false)
    precondition(Film.library[0].matchesLibrarySearch(["日落", "dusk"]))
    let localHistory = History(store: store)
    localHistory.save(first!, time: 8, duration: 24)
    restored.toggle(first!)
    try Data().write(to: root.appending(path: "broken.mp4"))
    _ = await restored.add([root])
    precondition(restored.files.count == 2 && restored.issue?.contains("broken.mp4") == true)
    let task = Task { await restored.add([url, root]) }
    while !restored.importing { await Task.yield() }
    task.cancel()
    let cancelled = await task.value
    precondition(cancelled == nil && !restored.importing && restored.issue == nil)
    let reloaded = MacFiles(store: store)
    precondition(reloaded.files.count == 2 && reloaded.favorites.contains(first!.id))
    precondition(History(store: store).seconds(reloaded.files.first!.film) == 8)
    print("Folder search, mixed title and format, favorite and resume after reimport passed")
    let contents = try Data(contentsOf: one)
    precondition(contents == original)
    print("Folder recursion, natural order, overlap, exclusions, partial failure, cancellation and reload passed")

    let srt = one.deletingPathExtension().appendingPathExtension("srt")
    let vtt = one.deletingPathExtension().appendingPathExtension("vtt")
    try "\u{feff}1\r\n00:00:02,000 --> 00:00:03,000\r\n第二句\r\n\r\n2\r\n00:00:01,100 --> 00:00:04,000\r\n<i>第一句</i>\r\nLine 1".write(to: srt, atomically: true, encoding: .utf8)
    try """
    WEBVTT

    NOTE ignored
    00:01.000 --> 00:04.000
    secret

    dialogue
    00:02.000 --> 00:03.000 align:center
    Pale &amp; blue

    00:04.000 --> 00:03.000
    invalid
    """.write(to: vtt, atomically: true, encoding: .utf16)
    precondition(SubtitleTrack.adjacent(to: one) == srt && SubtitleTrack.adjacent(to: two) == nil)
    let track = try SubtitleTrack.read(srt)
    precondition(track.text(at: .nan).isEmpty && track.text(at: 1).isEmpty)
    precondition(track.text(at: 1.1) == "第一句\nLine 1")
    precondition(track.text(at: 2.5) == "第一句\nLine 1\n第二句")
    precondition(track.text(at: 3) == "第一句\nLine 1" && track.text(at: 4).isEmpty)
    let web = try SubtitleTrack.read(vtt)
    precondition(web.text(at: 2) == "Pale & blue" && web.text(at: 3).isEmpty)
    precondition((try? SubtitleTrack("broken")) == nil)
    let subtitles = MacSubtitles(store: store)
    let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 832, height: 468))
    let local = AVPlayer(url: one)
    let sought = await local.seek(to: CMTime(seconds: 2.2, preferredTimescale: 600),
      toleranceBefore: .zero, toleranceAfter: .zero)
    precondition(sought)
    PlaybackSpeed.apply(1.5, to: local)
    precondition(local.defaultRate == 1.5 && local.rate == 0)
    local.play()
    for _ in 0..<40 where local.timeControlStatus != .playing { try await Task.sleep(for: .milliseconds(50)) }
    precondition(local.rate == 1.5)
    let before = local.currentTime().seconds
    let started = ProcessInfo.processInfo.systemUptime
    try await Task.sleep(for: .milliseconds(800))
    let measured = (local.currentTime().seconds - before) / (ProcessInfo.processInfo.systemUptime - started)
    precondition(abs(measured - 1.5) < 0.2)
    PlaybackSpeed.apply(0.75, to: local)
    precondition(local.rate == 0.75)
    local.pause()
    let returned = await local.seek(to: CMTime(seconds: 2.2, preferredTimescale: 600),
      toleranceBefore: .zero, toleranceAfter: .zero)
    precondition(returned && local.rate == 0 && local.defaultRate == 0.75)
    PlaybackSpeed.apply(1, to: local)
    precondition(local.rate == 0 && local.defaultRate == 1)
    print("Playback rate passed: paused choice, resume, measured", measured, "live change, seek and reset")
    subtitles.attach(to: overlay, player: local)
    subtitles.load(one, automatic: true)
    for _ in 0..<100 where subtitles.name == nil { try await Task.sleep(for: .milliseconds(20)) }
    precondition(subtitles.name == srt.lastPathComponent && subtitles.enabled)
    subtitles.load(vtt)
    for _ in 0..<100 where subtitles.name != vtt.lastPathComponent { try await Task.sleep(for: .milliseconds(20)) }
    let backdrop = overlay.subviews.first!
    let label = backdrop.subviews.first as! NSTextField
    precondition(!backdrop.isHidden && label.stringValue == "Pale & blue")
    subtitles.shift(5)
    precondition(backdrop.isHidden)
    subtitles.shift(0)
    precondition(!backdrop.isHidden)
    subtitles.toggle()
    precondition(backdrop.isHidden)
    subtitles.toggle()
    subtitles.load(root.appending(path: "notes.txt"))
    for _ in 0..<100 where !subtitles.failed { try await Task.sleep(for: .milliseconds(20)) }
    precondition(subtitles.failed && !backdrop.isHidden && subtitles.name == vtt.lastPathComponent)
    subtitles.stop()
    precondition(overlay.subviews.isEmpty)
    local.replaceCurrentItem(with: nil)
    print("Subtitles passed: SRT, WebVTT, overlap, seek, offset, toggle, failed replacement and teardown")

    if ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_EMBEDDED_CHECK"] == "1" {
      try await checkCaptionMemory(root, srt, store)
    }
    let playlist = reloaded.files.map(\.film)
    let history = History(store: store)
    let mixed = [Film.library[0], playlist[0], Film.library[1], playlist[1]]
    let queue = MacQueue(mixed, starting: playlist[0], history: history)
    let samples = MacQueue(mixed, starting: Film.library[1], history: history)
    precondition(queue.films.map(\.id) == playlist.map(\.id))
    precondition(samples.index == 1 && samples.films.count == 2 && samples.films.allSatisfy { $0.file == nil })
    precondition(queue.addBookmark() == "当前无法添加书签")
    queue.player.isMuted = true
    func waitFor(_ condition: () -> Bool, line: UInt = #line) async throws {
      for _ in 0..<100 {
        if condition() { return }
        try await Task.sleep(for: .milliseconds(50))
      }
      preconditionFailure("Queue timed out at position \(queue.player.currentTime().seconds) line \(line)")
    }
    func seek(_ seconds: Double) async {
      let ok = await queue.player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                                      toleranceBefore: .zero, toleranceAfter: .zero)
      precondition(ok)
    }
    let videoLayer = AVPlayerLayer(player: queue.player)
    defer { videoLayer.player = nil }
    queue.start(captions: subtitles)
    try await waitFor { queue.player.rate > 0 && subtitles.enabled }
    let oldItem = queue.player.currentItem!
    queue.select(-1)
    precondition(queue.player.currentItem === oldItem && !queue.automatic)
    func markKey(_ text: String, code: UInt16 = 11, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false) -> String? {
      PlaybackKeys.handle(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
        timestamp: 0, windowNumber: 0, context: nil, characters: text,
        charactersIgnoringModifiers: text, isARepeat: repeatKey, keyCode: code)!, player: queue.player, queue: queue)
    }
    precondition(PlaybackTime.seconds(" 1：02：03 ", duration: 4000) == 3723)
    precondition(PlaybackTime.seconds("62:03", duration: 4000) == 3723)
    for bad in ["", "1:", ":1", "1::3", "0:60", "1:60:00", "-1", "0.5", "24", "1:2:3:4", "1e1"] {
      precondition(PlaybackTime.seconds(bad, duration: 24) == nil)
    }
    try await waitFor { oldItem.status == .readyToPlay && oldItem.duration.seconds.isFinite }
    precondition(PlaybackTime.jump("0:07", player: queue.player, item: oldItem))
    try await waitFor { queue.player.rate > 0 && (7..<9).contains(queue.player.currentTime().seconds) }
    queue.player.pause()
    precondition(PlaybackTime.jump("4", player: queue.player, item: oldItem))
    try await waitFor { queue.player.rate == 0 && abs(queue.player.currentTime().seconds - 4) < 0.03 }
    print("Local time jump passed, playing and paused")
    await seek(12.4)
    precondition(markKey("b", flags: .command) == nil && markKey("b", repeatKey: true) == nil)
    precondition(markKey("b") == "已添加书签 · 00:12")
    precondition(markKey("b") == "已有书签 · 00:12")
    await seek(5)
    precondition(markKey("b") == "已添加书签 · 00:05")
    precondition(History(store: store).bookmarks(playlist[0]) == [5, 12])
    precondition(markKey(".", repeatKey: true) == nil)
    precondition(markKey(".", flags: [.command, .shift]) == nil)
    precondition(markKey(">", code: 47, flags: .shift) == "下一帧")
    try await waitFor { abs(queue.player.currentTime().seconds - 5.05) < 0.01 }
    precondition(markKey("，", code: 43, flags: .shift) == "上一帧")
    try await waitFor { abs(queue.player.currentTime().seconds - 5) < 0.01 }
    precondition(queue.player.rate == 0 && history.bookmarks(queue.film) == [5, 12])
    print("Local frame steps passed: 5.00 -> 5.05 -> 5.00 without moving bookmarks")
    precondition(markKey(",") == "没有上一个书签" && markKey(".") == "书签 · 00:12")
    try await waitFor { abs(queue.player.currentTime().seconds - 12) < 0.05 }
    precondition(markKey(".") == "没有下一个书签" && markKey(",") == "书签 · 00:05")
    try await waitFor { abs(queue.player.currentTime().seconds - 5) < 0.05 }
    precondition(markKey("", code: 43) == "没有上一个书签" && markKey("。") == "书签 · 00:12")
    try await waitFor { abs(queue.player.currentTime().seconds - 12) < 0.05 }
    precondition(markKey("", code: 47) == "没有下一个书签" && markKey("，") == "书签 · 00:05")
    try await waitFor { abs(queue.player.currentTime().seconds - 5) < 0.05 }
    precondition(queue.player.rate == 0)
    subtitles.shift(5)
    queue.select(1)
    precondition(history.bookmarks(queue.film).isEmpty && queue.goToBookmark(5) == nil)
    precondition(subtitles.name == nil && subtitles.delay == 0 && history.seconds(playlist[0]) >= 5)
    queue.select(0)
    try await waitFor { queue.player.rate > 0 && queue.player.currentTime().seconds >= 5 }
    await seek(23.7)
    try await waitFor { queue.player.rate == 0 && queue.player.currentTime().seconds >= 23.99 }
    precondition(queue.index == 0 && history.seconds(playlist[0]) == 0)
    precondition(history.bookmarks(playlist[0]) == [5, 12])
    print("Bookmarks passed: sample separation, persistence, duplicate, shortcut guards, paused AVPlayer seek, bounds, isolation and completion")
    queue.select(0)
    try await waitFor { queue.player.rate > 0 }
    PlaybackSpeed.apply(1.5, to: queue.player)
    queue.toggleRepeat()
    let repeating = queue.player.currentItem
    await seek(23.7)
    try await waitFor { queue.player.currentTime().seconds < 2 && queue.player.rate == 1.5 }
    precondition(queue.player.currentItem === repeating && queue.repeatFile && queue.index == 0)
    precondition(history.bookmarks(queue.film) == [5, 12])
    PlaybackSpeed.apply(1, to: queue.player)
    queue.automatic = true
    queue.toggleRepeat()
    precondition(!queue.repeatFile)
    print("Local repeat passed: same item, rate, bookmarks and autoplay exclusion")
    NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: oldItem)
    precondition(queue.index == 0)
    await seek(6)
    queue.player.pause()
    history.save(queue.film, time: 6, duration: 24)
    NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: repeating)
    precondition(queue.index == 0 && queue.player.currentItem === repeating && history.seconds(playlist[0]) == 6)
    print("Local delayed end ignored on the active item")
    queue.player.play()
    await seek(23.7)
    try await waitFor { queue.index == 1 && queue.player.rate > 0 }
    precondition(history.seconds(playlist[0]) == 0 && subtitles.name == nil)
    await seek(23.7)
    try await waitFor { queue.player.rate == 0 && queue.player.currentTime().seconds >= 23.99 }
    precondition(queue.index == 1 && !queue.hasNext)
    queue.stop()
    let broken = Film(id: "broken", title: "损坏", subtitle: "", synopsis: "", file: root.appending(path: "broken.mp4"))
    let retry = MacQueue([broken, playlist[0]], starting: broken, history: history, from: .beginning)
    retry.player.isMuted = true
    history.save(broken, time: 9, duration: 24)
    retry.start(captions: subtitles)
    try await waitFor { retry.failed }
    precondition(history.seconds(broken) == 9)
    retry.select(1)
    try await waitFor { !retry.failed && retry.player.rate > 0 }
    retry.select(0)
    retry.stop()
    subtitles.stop()
    try await Task.sleep(for: .milliseconds(100))
    precondition(retry.player.currentItem == nil && !retry.failed)
    print("Queue passed: bounds, resume, subtitles, stale events, automatic advance, final stop, recovery and cancellation")

    let marked = history.bookmarkedFilms(mixed, matching: ["第 1 季", "MP4"])
    precondition(marked.map(\.id) == [playlist[0].id] && history.seconds(playlist[0]) == 0)
    precondition(history.bookmarkedFilms(mixed, matching: ["第 2 季"]).isEmpty)
    history.save(playlist[0], time: 3, duration: 24)
    history.save(playlist[1], time: 7, duration: 24)
    let direct = MacQueue(mixed, starting: playlist[0], history: history, from: .bookmark(12))
    direct.player.isMuted = true
    direct.start(captions: subtitles)
    try await waitFor { direct.player.rate > 0 && direct.player.currentTime().seconds >= 12 }
    precondition(direct.player.currentTime().seconds < 14)
    direct.select(1)
    try await waitFor { direct.player.rate > 0 && direct.player.currentTime().seconds >= 7 }
    precondition(direct.player.currentTime().seconds < 9)
    direct.stop()
    history.setBookmarks([5, 12, 24], for: playlist[0])
    let preserved = history.seconds(playlist[0])
    direct.select(0, from: .bookmark(24))
    try await waitFor { direct.failed && direct.invalidBookmark }
    direct.stop()
    precondition(history.seconds(playlist[0]) == preserved)
    history.setBookmarks([5, 12], for: playlist[0])
    print("Library bookmark start passed: finished film, filtered search, exact seek, next film resume and stale mark")

    let restarted = MacQueue(playlist, starting: playlist[0], history: history, from: .beginning)
    restarted.player.isMuted = true
    restarted.start(captions: subtitles)
    try await waitFor { restarted.player.rate > 0 && restarted.player.currentTime().seconds > 0 }
    precondition(restarted.player.currentTime().seconds < 2)
    restarted.stop()
    history.save(playlist[0], time: 9, duration: 24)
    let otherPosition = history.seconds(playlist[1])
    history.forget(playlist[0])
    let cleared = History(store: store)
    precondition(cleared.seconds(playlist[0]) == 0 && cleared.lastPlayed(playlist[0]) == 0)
    precondition(cleared.seconds(playlist[1]) == otherPosition && otherPosition > 0)
    precondition(cleared.bookmarks(playlist[0]) == [5, 12])
    precondition(MacFiles(store: store).favorites.contains(playlist[0].id))
    let bytesAfterClear = try Data(contentsOf: one)
    precondition(bytesAfterClear == original)
    print("Local progress passed: explicit restart, persisted clear, other title, bookmarks, favorite and original bytes")

    let moved = nested.appending(path: "改名.mp4")
    let oldFilm = playlist[0]
    history.save(oldFilm, time: 8, duration: 24)
    let stamp = history.lastPlayed(oldFilm)
    try fm.moveItem(at: one, to: moved)
    let duplicate = await reloaded.relink(oldFilm, to: two, history: history)
    precondition(duplicate == nil && reloaded.issue != nil && history.seconds(oldFilm) == 8)
    let invalid = await reloaded.relink(oldFilm, to: broken.file!, history: history)
    precondition(invalid == nil && reloaded.issue != nil && reloaded.favorites.contains(oldFilm.id))
    let replacement = await reloaded.relink(oldFilm, to: moved, history: history)!
    let afterMove = MacFiles(store: store)
    let movedHistory = History(store: store)
    precondition(afterMove.files.map(\.url) == [moved, two] && replacement.title == "改名")
    precondition(afterMove.favorites.contains(replacement.id) && !afterMove.favorites.contains(oldFilm.id))
    precondition(movedHistory.seconds(oldFilm) == 0 && movedHistory.lastPlayed(oldFilm) == 0)
    precondition(movedHistory.seconds(replacement) == 8 && movedHistory.lastPlayed(replacement) == stamp)
    precondition(movedHistory.bookmarks(oldFilm).isEmpty && movedHistory.bookmarks(replacement) == [5, 12])
    let resumedQueue = MacQueue([replacement], starting: replacement, history: movedHistory)
    resumedQueue.player.isMuted = true
    resumedQueue.start(captions: subtitles)
    try await waitFor { resumedQueue.player.rate > 0 && resumedQueue.player.currentTime().seconds >= 8 }
    resumedQueue.stop()
    let bytesAfterMove = try Data(contentsOf: moved)
    precondition(bytesAfterMove == original && !fm.fileExists(atPath: one.path))
    print("Relink passed: failed restart, duplicate and invalid targets, persisted favorite, timestamp, actual resume and original bytes")

    let account = Account(store: store)
    precondition(account.service.origin.host == "127.0.0.1")
    await account.login(email: nil, secret: UUID().uuidString)
    precondition(account.viewer != nil)
    let lineup = try JSONDecoder().decode(Work.self, from: Data("""
      {"assetKey":"show","title":"剧集","metadata":{"kind":"series"},"variants":[
        {"assetKey":"b","label":"特别篇"},{"assetKey":"a","label":"第一集"},{"assetKey":"c","label":"第二集"}]}
      """.utf8))
    precondition(lineup.episodic)
    precondition(lineup.adjacent(to: "a", offset: -1)?.id == "b")
    precondition(lineup.adjacent(to: "a", offset: 1)?.id == "c")
    precondition(lineup.adjacent(to: "b", offset: -1) == nil)
    precondition(lineup.adjacent(to: "c", offset: 1) == nil)
    precondition(lineup.adjacent(to: "removed", offset: 1) == nil)
    print("Episode steps passed: catalog order, edges and missing selection")
    let work = try await account.service.list("").results[0]
    precondition(!work.episodic && work.adjacent(to: work.id, offset: 1) == nil)
    let service = account.service
    let movies = try await service.list("", channel: .movie)
    precondition(movies.results.first?.name == "电影精选")
    for order in [LibrarySort.doubanRank, .imdbRank, .rottenRank] {
      let page = try await service.list("", channel: .movie, sort: order)
      precondition(page.results.first?.id == "movie-" + order.rawValue)
    }
    for n in 1...2 {
      let random = try await service.list("", offset: 9, revision: "stale", channel: .movie, sort: .random)
      precondition(random.results.first?.id == "shuffle-" + String(n) && random.nextOffset == nil)
    }
    print("Source rankings, fresh random seeds and pagination isolation passed")
    let ranked = try await service.list("", channel: .movie, sort: .topRated)
    let updated = try await service.list("", offset: ranked.nextOffset!, revision: ranked.catalogRevision,
      channel: .movie, sort: .topRated)
    precondition(updated.reset == true && updated.results.first?.name == "新版榜单")
    let more = try await service.list("", offset: updated.nextOffset!, revision: updated.catalogRevision,
      channel: .movie, sort: .topRated)
    precondition(more.results.first?.name == "更多电影")
    let global = try await service.list("a+b", channel: .movie, sort: .topRated)
    precondition(global.results.first?.name == "搜索命中")
    print("Channel, global search, sort, reset and pagination passed")
    async let firstCover = service.poster(work.posters)
    async let secondCover = service.poster(work.posters)
    let (firstImage, secondImage) = await (firstCover, secondCover)
    let detailImage = await service.poster(work.posters)
    precondition(firstImage != nil && firstImage === secondImage && firstImage === detailImage)
    precondition(max(firstImage!.width, firstImage!.height) <= 840)
    print("Poster passed: concurrent requests, detail reuse and thumbnail dimensions")
    let viewer = account.viewer!
    let key = OnlineResume.namespace(viewer, origin: service.origin)!
    let other = Viewer(role: viewer.role, member: Viewer.Member(id: "other", name: "Other", canPlay: true), csrfToken: "")
    precondition(OnlineResume.namespace(other, origin: service.origin) != key)
    precondition(OnlineResume.namespace(viewer, origin: LibrarySite.cloud.origin) != key)
    precondition(OnlineResume.namespace(Viewer(role: "guest", member: nil, csrfToken: ""), origin: service.origin) == nil)
    let episode = Selection(key: "episode2", line: .international)
    account.save(work, choice: episode, seconds: 12, duration: 24, source: service)
    let data = store.data(forKey: key)!
    precondition(!String(decoding: data, as: UTF8.self).contains(viewer.csrfToken))
    await account.logout()
    precondition(account.recent.isEmpty)
    await account.login(email: "other@example.test", secret: UUID().uuidString)
    precondition(account.viewer != nil && account.recent.isEmpty)
    account.save(work, choice: episode, seconds: 20, duration: 24, source: service)
    precondition(account.recent.isEmpty)
    let active = account.service
    let csrf = account.viewer!.csrfToken
    let detail = try await active.detail(work)
    let choice = Selection(key: detail.variants!.first!.id, line: .international)
    let item = try await active.directItem(choice.key, viewer: account.viewer!)
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    for _ in 0..<80 where item.status == .unknown { try await Task.sleep(for: .milliseconds(100)) }
    let chapters = detail.variants!.first!.chapters(duration: item.duration.seconds)
    precondition(chapters.map { $0.title } == ["序幕", "湖心", "第 3 集"])
    precondition(chapters[1].start == 11.5)
    let jumped = await player.seek(to: CMTime(seconds: chapters[1].start, preferredTimescale: 600),
      toleranceBefore: .zero, toleranceAfter: .zero)
    precondition(jumped)
    player.play()
    for _ in 0..<80 {
      if player.currentTime().seconds > chapters[1].start + 0.1 || item.status == .failed { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    precondition(item.status == .readyToPlay && player.currentTime().seconds > chapters[1].start + 0.1)
    player.pause()
    try await waitFor { player.timeControlStatus == .paused }
    let embedded = await EmbeddedSubtitles.load(item)
    if ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_EMBEDDED_CHECK"] == "1" {
      guard let embedded, embedded.options.filter({ !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }).count == 2, embedded.group.allowsEmptySelection else {
        fatalError("Missing optional subtitles")
      }
      let position = player.currentTime().seconds
      for target: Int? in [0, 1, nil, nil, 0, nil] {
        embedded.select(target, on: player)
        for _ in 0..<50 where embedded.current != target { try await Task.sleep(for: .milliseconds(50)) }
        let suppression = item.outputs.filter { $0 is AVPlayerItemLegibleOutput && $0.suppressesPlayerRendering }
        precondition(suppression.count == (target == nil ? 1 : 0))
        precondition(embedded.current == target && player.rate == 0 && abs(player.currentTime().seconds - position) < 0.2)
      }
      embedded.select(0, on: AVPlayer())
      embedded.select(embedded.options.count, on: player)
      precondition(embedded.current == nil)
      print("Embedded subtitles passed", embedded.name(0), embedded.name(1), "switch, off, pause, stale player")
    } else { precondition(embedded == nil) }
    let audio = await AudioTracks.load(item)
    if embedded != nil || ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_AUDIO_CHECK"] == "1" {
      guard let audio, audio.options.count == 2, let initial = audio.current else { fatalError("Missing dual audio") }
      let position = player.currentTime().seconds
      let target = 1 - initial
      audio.select(target, on: player)
      for _ in 0..<50 where audio.current != target { try await Task.sleep(for: .milliseconds(50)) }
      precondition(audio.current == target && player.rate == 0 && abs(player.currentTime().seconds - position) < 0.2)
      audio.select(initial, on: AVPlayer())
      precondition(audio.current == target)
      audio.select(nil, on: player)
      for _ in 0..<50 where audio.current != initial { try await Task.sleep(for: .milliseconds(50)) }
      precondition(audio.current == initial)
      print("Audio selection passed", audio.name(initial), audio.name(target), "paused, stale player and automatic restore")
    } else { precondition(audio == nil) }
    account.save(detail, choice: choice, seconds: player.currentTime().seconds,
      duration: item.duration.seconds, source: active)
    precondition(account.recent.first?.episode == "第一集")
    func press(_ code: UInt16, _ characters: String = "", flags: NSEvent.ModifierFlags = [], rewind: MacEpisodeRewind? = nil) -> String? {
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
        timestamp: 0, windowNumber: 0, context: nil, characters: characters,
        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
      return PlaybackKeys.handle(event, player: player, rewind: rewind)
    }
    precondition(press(30, "]") != nil && player.defaultRate == 1.25 && player.rate == 0)
    precondition(press(29, "0") != nil && player.defaultRate == 1)
    precondition(press(46, "m", flags: .command) == nil && player.isMuted)
    precondition(press(46, "m") != nil && !player.isMuted)
    precondition(press(125) != nil && player.volume < 1)
    precondition(press(126) != nil && player.volume == 1)
    try await waitFor { player.timeControlStatus == .paused }
    let beforeResume = player.currentTime().seconds
    precondition(press(49) != nil)
    for _ in 0..<100 where player.currentTime().seconds <= beforeResume + 0.05 {
      try await Task.sleep(for: .milliseconds(50))
    }
    print("Resume", player.rate, player.timeControlStatus.rawValue, player.reasonForWaitingToPlay?.rawValue ?? "-", beforeResume, player.currentTime().seconds)
    precondition(player.timeControlStatus == .playing && player.currentTime().seconds > beforeResume + 0.05)
    precondition(press(49) != nil)
    try await waitFor { player.timeControlStatus == .paused }
    func verifySeek(_ seconds: Double) async throws {
      for _ in 0..<60 where abs(player.currentTime().seconds - seconds) > 0.03 {
        try await Task.sleep(for: .milliseconds(50))
      }
      precondition(abs(player.currentTime().seconds - seconds) < 0.03 && player.rate == 0)
    }
    precondition(!PlaybackTime.jump("4", player: player, item: oldItem))
    precondition(!PlaybackTime.jump("0:24", player: player, item: item))
    precondition(PlaybackTime.jump("0：08", player: player, item: item))
    try await verifySeek(8)
    player.play()
    try await waitFor { player.timeControlStatus == .playing }
    precondition(PlaybackTime.jump("15", player: player, item: item))
    try await waitFor { player.timeControlStatus == .playing && (15..<17).contains(player.currentTime().seconds) }
    player.pause()
    print("Online time jump passed, playing, paused and stale item rejected")
    precondition(press(23, "5", flags: .command) == nil && press(124, flags: [.shift, .option]) == nil)
    precondition(press(23, "5") == "50%  ·  00:12")
    try await verifySeek(12)
    precondition(press(123, flags: .shift) == "00:11")
    try await verifySeek(11)
    precondition(press(124) == "00:21")
    try await verifySeek(21)
    precondition(press(92, "9") == "90%  ·  00:21")
    try await verifySeek(21.6)
    let joined = try JSONDecoder().decode(Work.self, from: Data("""
    {"assetKey":"joined","title":"Episodes","metadata":{"kind":"series"},"variants":[
      {"assetKey":"a","label":"A","metadata":{"episodeNumber":1,"episodeEndNumber":2,"durationSeconds":24,
      "chapters":[{"episodeNumber":1,"startSeconds":0},{"episodeNumber":2,"startSeconds":11.5}]}}]}
    """.utf8))
    let rewind = MacEpisodeRewind(work: joined, key: "a")
    precondition(press(123, rewind: rewind) != nil)
    try await verifySeek(11.6)
    precondition(press(38, "j", rewind: rewind) != nil)
    try await verifySeek(11.5)
    precondition(press(123, rewind: rewind) != nil)
    try await verifySeek(11.5)
    precondition(press(123, flags: .shift, rewind: rewind) != nil)
    try await verifySeek(10.5)
    print("Mac merged episode left, J and fine step passed")
    precondition(press(115) == "00:00")
    try await verifySeek(0)
    print("Mac percentage, fine seek, ten-second jump and Home passed while paused")
    precondition(PlaybackKeys.jump(player, by: -100) == 0)
    precondition(PlaybackKeys.jump(player, by: 100) == 24)
    print("Mac playback keyboard controls, modifier isolation and seek bounds passed")
    if let embedded {
      account.rememberSubtitle(embedded, index: 1, choice: choice, source: active)
      let subtitleKey = OnlineResume.namespace(account.viewer!, origin: active.origin)! + ".subtitles"
      let stored = String(decoding: store.data(forKey: subtitleKey)!, as: UTF8.self)
      precondition(!stored.contains(choice.key) && !stored.contains(csrf))
      embedded.select(nil, on: player)
      await account.restoreSubtitle(player, choice: episode, source: active)
      precondition(EmbeddedSubtitles.isMuted(item))
      await account.restoreSubtitle(player, choice: Selection(key: choice.key, line: .domestic), source: active)
      try await waitFor { embedded.current == 1 }
      account.rememberSubtitle(embedded, index: nil, choice: choice, source: active)
      await account.restoreSubtitle(player, choice: choice, source: active)
      precondition(EmbeddedSubtitles.isMuted(item))
      precondition(store.data(forKey: key + ".subtitles") == nil)
      print("Online captions passed: account, episode, route switch, English, off and private keys")
    }
    player.replaceCurrentItem(with: nil)
    print("Mac AVPlayer authenticated range playback, seek, and progress passed")
    await account.logout()
    await account.login(email: nil, secret: UUID().uuidString)
    if let embedded {
      account.rememberSubtitle(embedded, index: 0, choice: choice, source: active)
      precondition(store.data(forKey: key + ".subtitles") == nil)
    }
    let resumed = account.recent.first!
    precondition(resumed.line == .international && resumed.seconds == 12 && resumed.id == episode.key)
    let fresh = try await account.service.detail(resumed.work)
    precondition(fresh.assetKey == work.assetKey)
    account.save(work, choice: episode, seconds: 24, duration: 24, source: account.service)
    precondition(account.recent.isEmpty && store.data(forKey: key) == nil)
    for i in 0...50 {
      account.save(work, choice: Selection(key: "key-\(i)", line: .domestic),
        seconds: 8, duration: 24, source: account.service)
    }
    precondition(account.recent.count == 50 && account.recent.first?.id == "key-50")
    account.forget("key-50")
    precondition(account.recent.count == 49)
    print("Online resume, site and account isolation, stale session, completion, limit and removal passed")
    precondition(viewer.canUseShelf)
    precondition(Viewer(role: "admin", member: nil, csrfToken: "").canUseShelf)
    precondition(!Viewer(role: "guest", member: nil, csrfToken: "").canUseShelf)
    precondition(!Viewer(role: "member", member: nil, csrfToken: "").canUseShelf)
    await account.syncShelf()
    precondition(account.shelf?.revision == "0")
    await account.syncShelf(change: (work, .wantToWatch))
    precondition(account.shelf?.entries.first?.mark == .wantToWatch)
    await account.syncShelf(change: (work, .watched))
    precondition(account.shelfMessage != nil && account.shelf?.revision == "2")
    precondition(account.shelf?.entries.first?.mark == .wantToWatch)
    await account.syncShelf(change: (work, .watched))
    precondition(account.shelf?.entries.first?.mark == .watched)
    await account.syncShelf(change: (work, .watched))
    precondition(account.shelf?.entries.isEmpty == true)
    await account.logout()
    precondition(account.viewer == nil && account.shelf == nil)
    precondition(!account.shelfBusy && account.shelfMessage == nil)
    await account.syncShelf()
    precondition(account.shelf == nil)
    print("Collection add, revision conflict, refresh, change, removal and logout passed")
  }
}
