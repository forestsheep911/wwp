import SwiftUI
import AppKit
import AVFoundation
import AVKit

@MainActor
private final class Presentation: ObservableObject {
    @Published var showing = false
    @Published var completed: String?
    var dismissals = 0
    var finishes = 0
}

private struct Host: View {
    @ObservedObject var state: Presentation
    let account: Account
    let viewer: Viewer
    let work: Work
    let choice: Selection
    @State var position = 0.0
    @State private var measuredDurations: [String: Double] = [:]

    var body: some View {
        Text("WWP · 在线续播验证").frame(width: 860, height: 520)
            .playbackCover(isPresented: $state.showing, onDismiss: {
                state.dismissals += 1
            }) {
                StreamPlayer(work: work, service: account.service, viewer: viewer,
                    choice: choice, account: account,
                    startSeconds: position, completedKey: $state.completed, measuredDurations: $measuredDurations,
                    onFinished: {
                        position = account.recent.first?.seconds ?? 0
                        state.finishes += 1
                    })
            }
    }
}

@main
struct MacStreamChecks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            do { try await exercise(); app.terminate(nil) }
            catch { print("Mac playback failed", error); exit(1) }
        }
        app.run()
    }

    @MainActor static func exercise() async throws {
        struct Failure: Error { let line: UInt }
        func wait(_ line: UInt = #line, until done: () -> Bool) async throws {
            for _ in 0..<350 {
                if done() { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw Failure(line: line)
        }
        func video(_ view: NSView?) -> AVPlayer? {
            if let player = (view as? AVPlayerView)?.player { return player }
            for child in view?.subviews ?? [] {
                if let found = video(child) { return found }
            }
            return nil
        }
        func sendClick(_ window: NSWindow, _ view: NSView, _ frame: CGRect, _ id: String) throws {
            let center = NSPoint(x: frame.midX, y: view.isFlipped ? frame.midY : view.bounds.height - frame.midY)
            let point = view.convert(center, to: nil)
            guard window.contentLayoutRect.contains(point) else { throw Failure(line: #line) }
            print("Click", id, "at", point)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
                else { throw Failure(line: #line) }
                window.sendEvent(event)
            }
        }
        if CommandLine.arguments.contains("--seed-login") {
            guard let id = CommandLine.arguments.last.flatMap(UUID.init(uuidString:)),
                  let store = UserDefaults(suiteName: "WWP.StreamChecks." + id.uuidString) else {
                throw Failure(line: #line)
            }
            let seed = Account(store: store)
            guard seed.service.origin.host == "127.0.0.1", seed.service.emailOnly, !seed.keepMacLogin else { throw Failure(line: #line) }
            seed.keepMacLogin = true
            await seed.login(email: "mixed@example.test", secret: UUID().uuidString)
            guard seed.viewer?.canBrowseExtras == true, !seed.macLoginSaveFailed,
                  store.synchronize() else { throw Failure(line: #line) }
            return
        }
        let testID = UUID().uuidString
        let suite = "WWP.StreamChecks." + testID
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        let account = Account(store: store)
        guard account.service.origin.host == "127.0.0.1" else { throw Failure(line: #line) }
        if CommandLine.arguments.contains("--search-scopes") {
            let samples = try JSONDecoder().decode([Work.Variant].self, from: Data("""
            [{"assetKey":"a","label":"A","metadata":{"episodeNumber":1,"resolution":"4K"}},
             {"assetKey":"b","label":"B","metadata":{"episodeNumber":2,"resolution":"2160p"}},
             {"assetKey":"c","label":"C","metadata":{"episodeNumber":2,"resolution":"1080p"}},
             {"assetKey":"d","label":"D","metadata":{"episodeNumber":3,"resolution":" ２１６０ "}}]
            """.utf8))
            for query in ["4K", "２１６０Ｐ", "2160"] {
                guard Work.Variant.matchingIndices(samples, query: query) == [0, 1, 3],
                      Work.Variant.matchingIndices(samples, query: "第2集 " + query) == [1]
                else { throw Failure(line: #line) }
            }
            print("4K / 2160p episode filters passed")
            let keep = CommandLine.arguments.contains("--keep-login")
            guard account.service.emailOnly, !account.keepMacLogin else { throw Failure(line: #line) }
            defer { if keep { account.service.clearLogin() } }
            if keep {
                let child = Process()
                child.executableURL = Bundle.main.executableURL
                child.arguments = ["-emailOnlyFixture", "--seed-login", testID]
                try child.run()
                defer { if child.isRunning { child.terminate() } }
                try await wait { !child.isRunning }
                guard child.terminationStatus == 0, store.synchronize() else { throw Failure(line: #line) }
            } else {
                await account.login(email: "mixed@example.test", secret: UUID().uuidString)
                guard account.viewer?.canBrowseExtras == true else { throw Failure(line: #line) }
            }
            let fresh = Account(store: store)
            guard fresh.restoringLogin == keep, !account.macLoginSaveFailed else { throw Failure(line: #line) }
            await fresh.resumeLogin()
            if keep {
                guard fresh.retryRestore, fresh.viewer == nil, !fresh.busy else { throw Failure(line: #line) }
                await fresh.resumeLogin()
            }
            guard !fresh.retryRestore, !fresh.restoringLogin, (fresh.viewer != nil) == keep else { throw Failure(line: #line) }
            let account = keep ? fresh : account
            var history = RecentSearches()
            for scope in CatalogSearchScope.allCases {
                let page = try await account.service.list("lake", channel: scope.channel,
                    includeExtras: scope.includesExtras)
                let visible = page.results.filter { scope.matches($0) && account.permits($0) }
                let expected: String
                switch scope {
                case .all: expected = "综合搜索结果"
                case .library: expected = "仅影视搜索结果"
                case .shorts: expected = "短剧搜索结果"
                }
                guard visible.map(\.name) == [expected] else { throw Failure(line: #line) }
                history.remember("lake", scope: scope)
                guard history.entries.count == 1, history.entries.first?.scope == scope else { throw Failure(line: #line) }
                print(scope.rawValue, page.results.count, "->", expected)
            }
            let empty = try await account.service.list("ocean", channel: CatalogSearchScope.shorts.channel)
            guard !empty.results.isEmpty, !empty.results.contains(where: CatalogSearchScope.shorts.matches)
                else { throw Failure(line: #line) }
            history.removeShortsOnly()
            guard history.entries.isEmpty else { throw Failure(line: #line) }
            await account.logout()
            let signedOut = Account(store: store)
            await signedOut.resumeLogin()
            guard signedOut.viewer == nil, !signedOut.keepMacLogin,
                  !keep || signedOut.service.loadLogin() == .missing else { throw Failure(line: #line) }
            print("Mac session restore and logout verified, opt-in:", keep)
            return
        }
        if CommandLine.arguments.contains("--confirmation-transport") {
            for scenario in ["missingMember", "blankID", "unknownRole", "blankToken"] {
                await account.login(email: "viewer@example.test", secret: "fixture-only")
                guard account.viewer == nil, !account.busy,
                      account.message == LoginIssue.unconfirmed.localizedDescription else {
                    throw Failure(line: #line)
                }
                print("Rejected", scenario)
            }
            await account.login(email: "viewer@example.test", secret: "fixture-only")
            guard account.viewer == nil, !account.busy,
                  account.message == "登录时连接中断，请在网络恢复后重试。" else { throw Failure(line: #line) }
            await account.login(email: "viewer@example.test", secret: "fixture-only")
            guard account.viewer != nil, !account.busy else { throw Failure(line: #line) }
            await account.logout()
            guard account.viewer == nil else { throw Failure(line: #line) }
            print("Mac confirmation recovery passed")
            return
        }
        if CommandLine.arguments.contains("--member-api") {
            guard let password = ProcessInfo.processInfo.environment["WWP_TEST_PASSWORD"] else { throw Failure(line: #line) }
            let source = account.service
            let passcode = CommandLine.arguments.contains("--passcode")
            await account.login(email: passcode ? nil : "viewer@example.test", secret: password)
            guard account.viewer != nil,
                  let film = try await source.list("Membership fixture film").results.first,
                  let episode = try await source.detail(film).variants?.first,
                  episode.id == "fixture-video" else { throw Failure(line: #line) }
            if !passcode {
                guard account.viewer?.member?.canPlay == false else { throw Failure(line: #line) }
                print("BROWSE_ONLY")
                fflush(stdout)
                guard readLine() == "ready", await account.refreshAccess(from: source) == nil,
                      account.viewer?.member?.canPlay == true else { throw Failure(line: #line) }
            }
            guard let active = account.viewer, active.member?.canPlay != false else { throw Failure(line: #line) }
            let item = try await source.directItem(episode.id, viewer: active)
            let player = AVPlayer(playerItem: item)
            player.isMuted = true
            defer { player.pause() }
            player.play()
            try await wait { item.status == .failed || player.currentTime().seconds > 1 }
            guard item.status == .readyToPlay, item.presentationSize.width > 0 else { throw Failure(line: #line) }
            if CommandLine.arguments.contains("--local-only") {
                player.pause()
                let position = player.currentTime().seconds
                let choice = Selection(key: episode.id, line: .domestic)
                account.save(film, choice: choice, seconds: position, duration: item.duration.seconds, source: source)
                await account.syncProgress(enable: true)
                guard account.syncMessage == "该站点暂不支持进度同步。", !account.syncEnabled,
                      account.recent.first?.seconds == position else { throw Failure(line: #line) }
            }
            if CommandLine.arguments.contains("--handoff") {
                try await wait { player.currentTime().seconds >= 3 }
                player.pause()
                let position = player.currentTime().seconds
                let detail = try await source.detail(film)
                let choice = Selection(key: episode.id, line: .domestic)
                account.save(detail, choice: choice, seconds: position, duration: item.duration.seconds, source: source)
                await account.syncProgress(enable: true)
                guard account.syncMessage == nil, account.recent.first?.seconds == position else { throw Failure(line: #line) }
                account.disableSync()
                account.forget(episode.id)
                guard account.recent.isEmpty else { throw Failure(line: #line) }
                await account.syncProgress(enable: true)
                guard account.syncMessage == nil, account.recent.first?.seconds == position else { throw Failure(line: #line) }
                print("MAC_POSITION=\(position)")
                fflush(stdout)
                guard readLine() == "updated" else { throw Failure(line: #line) }
                await account.syncProgress()
                guard account.syncMessage == nil, account.syncConflict == nil,
                      let resumed = account.recent.first, resumed.id == episode.id,
                      resumed.seconds == 12.5 else { throw Failure(line: #line) }
                guard await player.seek(to: CMTime(seconds: resumed.seconds, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) else { throw Failure(line: #line) }
                player.play()
                try await wait { player.currentTime().seconds >= item.duration.seconds - 0.1 }
                account.save(detail, choice: choice, seconds: item.duration.seconds, duration: item.duration.seconds, source: source)
                await account.syncProgress()
                guard account.recent.isEmpty, account.syncMessage == nil else { throw Failure(line: #line) }
            }
            await account.logout()
            print("MEDIA_OK")
            fflush(stdout)
            return
        }
        let migration = CommandLine.arguments.contains("--short-migration")
        let shortAutoplay = migration || CommandLine.arguments.contains("--short-autoplay")
        await account.login(email: shortAutoplay ? "bl@example.test" : "stream@example.test", secret: UUID().uuidString)
        let service = account.service
        if ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_REFRESH"] == "1" {
            guard let previous = account.viewer, previous.member?.canPlay == false,
                  await account.refreshAccess(from: service) == "刷新失败，请稍后重试。",
                  !account.canSync,
                  await account.refreshAccess(from: service) == "尚未获得观看权限。",
                  !account.canSync,
                  await account.refreshAccess(from: service) == nil, account.canSync,
                  account.viewer?.csrfToken != previous.csrfToken else { throw Failure(line: #line) }
            print("Permission refresh recovered and rotated the session token")
        }
        guard let viewer = account.viewer else { throw Failure(line: #line) }
        let listing = try await service.list("", channel: shortAutoplay ? .extras : .recommended, sort: shortAutoplay ? .recent : .newGood)
        guard let first = listing.results.first else { throw Failure(line: #line) }
        let work = try await service.detail(first)
        if shortAutoplay { account.exerciseBLGate(work) }
        let choice = Selection(key: shortAutoplay ? "demo/first" : work.variants!.first!.id, line: .international)
        let key = OnlineResume.namespace(viewer, origin: service.origin)!
        if migration {
            let variants = try JSONDecoder().decode([Work.Variant].self, from: Data("""
            [
              {"assetKey":"range","label":"合辑","metadata":{"episodeNumber":10,"episodeEndNumber":13,"resolution":"2160p"}},
              {"assetKey":"single","label":"独立版","metadata":{"episodeNumber":12,"resolution":"1080p"}},
              {"assetKey":"extra","label":"第 １２ 集 花絮"},
              {"assetKey":"later","label":"第 112 集"},
              {"assetKey":"legacy","label":"第二集"}
            ]
            """.utf8))
            for (term, expected) in [("第 １２ 集", [0,1,2]), ("第12集2160", [0]), ("第12集 1080", [1]),
                                     ("第10集", [0]), ("第13集", [0]), ("第14集", []), ("第2集", [4]),
                                     ("＃２", [1]), ("#002", [1]), ("第12集 #3", [2]), ("2160", [0])] {
                guard Work.Variant.matchingIndices(variants, query: term) == expected else {
                    print("Unexpected variant matches", term)
                    throw Failure(line: #line)
                }
            }
            let series = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"joined","title":"Episodes","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"A","metadata":{"episodeNumber":1,"episodeEndNumber":2,"durationSeconds":24,
                "chapters":[{"episodeNumber":1,"startSeconds":0},{"episodeNumber":2,"startSeconds":11.5}]}},
              {"assetKey":"b","label":"B","metadata":{"episodeNumber":3,"episodeEndNumber":4,"durationSeconds":24,
                "chapters":[{"episodeNumber":3,"startSeconds":1},{"episodeNumber":4,"startSeconds":12}]}},
              {"assetKey":"c","label":"C","metadata":{"episodeNumber":5}}
            ]}
            """.utf8))
            guard let parts = series.variants, parts.count == 3 else { throw Failure(line: #line) }
            func step(_ index: Int, _ time: Double, duration: Double = 24) -> Work.MergedNavigation? {
                series.mergedNavigation(for: parts[index], at: time, duration: duration)
            }
            guard step(0, 0)?.previous == nil, step(0, 0)?.next?.start == 11.5,
                  step(0, 0, duration: 10)?.next == nil, step(0, 11.5)?.current == 2,
                  step(0, 11.5)?.next?.key == "b", step(0, 11.5)?.next?.start == 1,
                  step(1, 0)?.current == nil, step(1, 1)?.previous?.start == 11.5,
                  step(1, 12)?.next?.key == "c", step(2, 0) == nil else { throw Failure(line: #line) }
            guard series.nextSeriesFile(after: "a")?.id == "b" else { throw Failure(line: #line) }
            for (saved, expected) in [(0.0, 1.0), (6, 6), (11.5, 11.5), (12, 1), (17, 1), (24, 1)] {
                guard parts[1].mergedContinuation(seconds: saved, duration: 24) == expected
                  else { throw Failure(line: #line) }
            }
            print("Merged resume kept first chapter progress and rejected later chapter progress")
            guard series.previousSeriesEpisode(before: parts[0]) == nil,
                  series.previousSeriesEpisode(before: parts[2])?.number == 4,
                  series.previousSeriesEpisode(before: parts[2])?.start == 12 else { throw Failure(line: #line) }
            let copies = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"copies","title":"Series","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"A","metadata":{"episodeNumber":1,"edition":"原版","resolution":"1080p"}},
              {"assetKey":"b","label":"B","metadata":{"episodeNumber":1,"edition":"剪辑版","resolution":"2160p"}},
              {"assetKey":"c","label":"C","metadata":{"episodeNumber":2,"edition":"剪辑版","resolution":"1080p"}},
              {"assetKey":"d","label":"D","metadata":{"episodeNumber":2,"edition":"原版","resolution":"2160p"}},
              {"assetKey":"e","label":"E","metadata":{"episodeNumber":4}},
              {"assetKey":"f","label":"F","metadata":{"episodeNumber":4}}
            ]}
            """.utf8))
            guard let rows = copies.variants, rows.count == 6,
                  copies.nextSeriesFile(after: "a")?.id == "d", copies.nextSeriesFile(after: "b")?.id == "c",
                  copies.previousSeriesEpisode(before: rows[3])?.key == "a",
                  copies.hasEpisodeGap(after: "c"), copies.nextSeriesFile(after: "c") == nil,
                  copies.previousSeriesEpisode(before: rows[4]) == nil,
                  !copies.hasEpisodeGap(after: "e"), copies.nextSeriesFile(after: "e") == nil
              else { throw Failure(line: #line) }
            print("Edition preference, reverse navigation, gap and duplicate finale passed")
            let shuffled = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"shuffled","title":"Series","metadata":{"kind":"series"},"variants":[
              {"assetKey":"low2","label":"S01E02","metadata":{"resolution":"1080p"}},
              {"assetKey":"other","label":"S02E02","metadata":{"resolution":"4K"}},
              {"assetKey":"high1","label":"S01E01","metadata":{"resolution":"2160p"}},
              {"assetKey":"high2","label":"S01E02","metadata":{"resolution":"4K"}},
              {"assetKey":"low1","label":"S01E01","metadata":{"resolution":"1080p"}},
              {"assetKey":"end","label":"S01E04"}
            ]}
            """.utf8))
            guard let shuffledRows = shuffled.variants,
                  shuffled.seriesSummary(at: 3) == "已收录 4 集 · 版本 2/2",
                  shuffled.nextSeriesFile(after: "low1")?.id == "low2",
                  shuffled.nextSeriesFile(after: "high1")?.id == "high2",
                  shuffled.previousSeriesEpisode(before: shuffledRows[3])?.key == "high1",
                  shuffled.hasEpisodeGap(after: "high2"), shuffled.nextSeriesFile(after: "high2") == nil,
                  shuffled.nextSeriesFile(after: "other") == nil,
                  shuffled.seriesNeighbor(of: "end", forward: true) == nil else { throw Failure(line: #line) }
            for query in ["S2E2", "Ｓ０２Ｅ０２", "s2 e2", "2x02", "第 2 季第 2 集", "第二季第二集", "第二季 第２話", "S2 2160p", "S2 #2"] {
                guard Work.Variant.matchingIndices(shuffledRows, query: query) == [1]
                else { throw Failure(line: #line) }
            }
            guard Work.Variant.matchingIndices(shuffledRows, query: "第1季 第2集") == [0,3],
                  Work.Variant.matchingIndices(shuffledRows, query: "第2集") == [0,1,3],
                  Work.Variant.matchingIndices(shuffledRows, query: "s1e2 4k") == [3],
                  Work.Variant.matchingIndices(shuffledRows, query: "S2E1").isEmpty,
                  Work.Variant.matchingIndices(shuffledRows, query: "S2 #1").isEmpty
            else { throw Failure(line: #line) }
            let chinese = try JSONDecoder().decode([Work.Variant].self, from: Data("""
            [{"assetKey":"a","label":"第二季第十二集"},
             {"assetKey":"b","label":"第２季 第１２話"},
             {"assetKey":"c","label":"第二季第十二集 花絮"},
             {"assetKey":"d","label":"第二季第三集第四集"},
             {"assetKey":"e","label":"第二季第十二集","metadata":{"episodeNumber":13}}]
            """.utf8))
            guard Work.Variant.matchingIndices(chinese, query: "S02E12") == [0,1],
                  Work.Variant.matchingIndices(chinese, query: "第二季第十三话") == [4],
                  chinese[2].seriesSeason == nil, chinese[3].seriesNumber == nil
            else { throw Failure(line: #line) }
            print("Season, episode, quality and original index filters passed")
            print("Interleaved copies, reversed files, seasons and missing episodes passed")
            let cuts = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"cuts","title":"Series","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"第二季第一集","metadata":{"durationSeconds":24}},
              {"assetKey":"b","label":"S02E01","metadata":{"durationSeconds":24.5}},
              {"assetKey":"c","label":"S01E01","metadata":{"durationSeconds":24}},
              {"assetKey":"d","label":"S02E02","metadata":{"durationSeconds":24}},
              {"assetKey":"e","label":"S02E01","metadata":{"durationSeconds":24,"edition":"剪辑版"}},
              {"assetKey":"f","label":"S02E01","metadata":{"durationSeconds":27}},
              {"assetKey":"g","label":"S02E01"},
              {"assetKey":"h","label":"S02E01","metadata":{"durationSeconds":24,"episodeEndNumber":2}}
            ]}
            """.utf8))
            guard cuts.alternateStart(from: "a", to: "b", at: 10.5) == 10.5,
                  cuts.alternateStart(from: "b", to: "a", at: 0) == 0,
                  ["a","c","d","e","f","g","h"].allSatisfy({ cuts.alternateStart(from: "a", to: $0, at: 10) == nil }),
                  [-1.0,24,Double.nan].allSatisfy({ cuts.alternateStart(from: "a", to: "b", at: $0) == nil })
              else { throw Failure(line: #line) }
            let movies = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"film","title":"Movie","metadata":{"kind":"movie"},"variants":[
              {"assetKey":"a","label":"HD","metadata":{"edition":"院线版","durationSeconds":24}},
              {"assetKey":"b","label":"4K","metadata":{"edition":"院线版","durationSeconds":24.5}},
              {"assetKey":"c","label":"Director","metadata":{"edition":"导演剪辑版","durationSeconds":24}},
              {"assetKey":"d","label":"Bonus","metadata":{"durationSeconds":24}},
              {"assetKey":"e","label":"Other","metadata":{"durationSeconds":24}},
              {"assetKey":"f","label":"Extended","metadata":{"edition":"院线版","durationSeconds":30}}
            ]}
            """.utf8))
            guard movies.isMovie, !movies.episodic, movies.nextSeriesFile(after: "a") == nil,
                  movies.alternateStart(from: "a", to: "b", at: 10.5) == 10.5,
                  movies.alternateStart(from: "d", to: "e", at: 10) == nil,
                  ["c","d","f"].allSatisfy({ movies.alternateStart(from: "a", to: $0, at: 10) == nil })
              else { throw Failure(line: #line) }
            print("Movie cut matching, missing edition and no autoplay passed")
            let lower = Selection(key: "a", line: .domestic)
            let higher = Selection(key: "b", line: .domestic)
            account.save(cuts, choice: lower, seconds: 8, duration: 24, source: service)
            guard let prior = account.recent.first, prior.id == "a" else { throw Failure(line: #line) }
            account.save(cuts, choice: higher, seconds: 0, duration: 24, source: service, replacing: prior)
            guard account.recent.first == prior else { throw Failure(line: #line) }
            account.save(cuts, choice: lower, seconds: 11, duration: 24, source: service)
            account.save(cuts, choice: higher, seconds: 8, duration: 24, source: service, replacing: prior)
            guard let newer = account.recent.first(where: { $0.id == "a" }), newer.seconds == 11 else { throw Failure(line: #line) }
            account.save(cuts, choice: higher, seconds: 11, duration: 24, source: service, replacing: newer)
            guard !account.recent.contains(newer), account.recent.first?.id == "b" else { throw Failure(line: #line) }
            account.removePosition("b")
            print("Alternate version clock, incompatible cuts and progress transfer passed")
            let legacyLabels = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"legacy","title":"Episodes","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"第十二集"},
              {"assetKey":"b","label":"Ｓ０１Ｅ１３"},
              {"assetKey":"c","label":"2x14"},
              {"assetKey":"d","label":"Ep.015"},
              {"assetKey":"e","label":"第 １６ 話"},
              {"assetKey":"f","label":"Episode 33","metadata":{"episodeNumber":17}},
              {"assetKey":"g","label":"1080p"},
              {"assetKey":"h","label":"第1集 第2集"},
              {"assetKey":"i","label":"2026"}
            ]}
            """.utf8))
            guard let labels = legacyLabels.variants,
                  labels.map(\.seriesNumber) == [12,13,14,15,16,17,nil,nil,nil],
                  legacyLabels.nextSeriesFile(after: "a") == nil,
                  legacyLabels.seriesNeighbor(of: "b", forward: false) == nil,
                  legacyLabels.nextSeriesFile(after: "c") == nil,
                  legacyLabels.nextSeriesFile(after: "f") == nil,
                  legacyLabels.nextSeriesFile(after: "b") == nil,
                  legacyLabels.previousSeriesEpisode(before: labels[2]) == nil,
                  legacyLabels.previousSeriesEpisode(before: labels[5])?.number == 16,
                  Work.Variant.matchingIndices(labels, query: "第13集") == [1],
                  Work.Variant.matchingIndices(labels, query: "第33集").isEmpty
              else { throw Failure(line: #line) }
            print("Legacy labels, season boundary, metadata priority and search passed")
            let gaps = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"gaps","title":"Episodes","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"A","metadata":{"episodeNumber":1,"episodeEndNumber":2,"durationSeconds":24,
                "chapters":[{"episodeNumber":1,"startSeconds":0},{"episodeNumber":2,"startSeconds":27}]}},
              {"assetKey":"b","label":"B","metadata":{"episodeNumber":3}},
              {"assetKey":"c","label":"C","metadata":{"episodeNumber":4}},
              {"assetKey":"d","label":"D","metadata":{"episodeNumber":6}}
            ]}
            """.utf8))
            guard let files = gaps.variants, files.count == 4,
                  gaps.nextSeriesFile(after: "b")?.id == "c",
                  gaps.hasEpisodeGap(after: "c"), gaps.nextSeriesFile(after: "c") == nil,
                  gaps.previousSeriesEpisode(before: files[1]) == nil,
                  gaps.previousSeriesEpisode(before: files[2])?.start == 0,
                  gaps.previousSeriesEpisode(before: files[3]) == nil else { throw Failure(line: #line) }
            let overlap = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"overlap","title":"Series","metadata":{"kind":"series"},"variants":[
              {"assetKey":"a","label":"A","metadata":{"episodeNumber":4,"episodeEndNumber":8}},
              {"assetKey":"b","label":"B","metadata":{"episodeNumber":1,"episodeEndNumber":5}},
              {"assetKey":"c","label":"C","metadata":{"episodeNumber":10}},
              {"assetKey":"d","label":"D","metadata":{"episodeNumber":4,"episodeEndNumber":8}}
            ]}
            """.utf8))
            guard series.catalogEpisodeCount == 5, copies.catalogEpisodeCount == 3,
                  gaps.catalogEpisodeCount == 5, overlap.catalogEpisodeCount == 9,
                  legacyLabels.catalogEpisodeCount == nil, work.catalogEpisodeCount == nil,
                  copies.seriesSummary(at: 1) == "已收录 3 集 · 版本 2/2" else { throw Failure(line: #line) }
            let rewind = MacEpisodeRewind(work: series, key: "a")
            guard rewind.target(at: 11.5, duration: 24) == 11.5,
                  rewind.target(at: 15, duration: 24) == 11.5,
                  rewind.target(at: 23, duration: 24) == 13,
                  rewind.target(at: 4, duration: 24) == 0,
                  MacEpisodeRewind(work: series, key: "c").target(at: 16, duration: 24) == 6
            else { throw Failure(line: #line) }
            let spaced = try JSONDecoder().decode(Work.self, from: Data("""
            {"assetKey":"spaced","title":"Shorts","metadata":{"catalogSection":"extras"},"variants":[
              {"assetKey":"short","label":"Short","metadata":{"durationSeconds":30,"chapters":[
                {"episodeNumber":1,"startSeconds":0,"endSeconds":7},
                {"episodeNumber":2,"startSeconds":10.001,"endSeconds":14},
                {"episodeNumber":3,"startSeconds":21}]}}]}
            """.utf8))
            let shortRewind = MacEpisodeRewind(work: spaced, key: "short")
            let tick = 6001.0 / 600
            print("Short gap rewind", shortRewind.target(at: 17, duration: 30), "expected", tick)
            guard shortRewind.target(at: 17, duration: 30) == tick,
                  shortRewind.target(at: 12, duration: 30) == tick,
                  shortRewind.target(at: tick, duration: 30) == tick,
                  shortRewind.target(at: 9, duration: 30) == 0,
                  shortRewind.target(at: 21, duration: 30) == 21
            else { throw Failure(line: #line) }
            print("Mac episode rewind boundaries passed")
            guard series.mergedTimeline(in: "a", duration: 24).map(\.start) == [0, 11.5],
                  series.mergedTimeline(in: "b", duration: 24).map(\.number) == [3, 4],
                  series.mergedTimeline(in: "a", duration: 11).isEmpty,
                  series.mergedTimeline(in: "a", duration: .nan).isEmpty,
                  series.mergedTimeline(in: "c", duration: 24).isEmpty,
                  gaps.mergedTimeline(in: "a", duration: 24).isEmpty,
                  overlap.mergedTimeline(in: "b", duration: 24).isEmpty
              else { throw Failure(line: #line) }
            guard series.mergedProgress(in: "a", at: 11.4, duration: 24)?.time.duration == 11.5,
                  series.mergedProgress(in: "a", at: 11.5, duration: 24)?.episode.number == 2,
                  series.mergedProgress(in: "a", at: 16, duration: 24)?.time.elapsed == 4.5,
                  series.mergedProgress(in: "a", at: 16, duration: 24)?.time.duration == 12.5,
                  series.mergedProgress(in: "b", at: 0, duration: 24) == nil,
                  series.mergedProgress(in: "a", at: 24, duration: 24) == nil,
                  gaps.mergedProgress(in: "a", at: 2, duration: 24) == nil
            else { throw Failure(line: #line) }
            print("Merged relative progress and chapter boundaries passed")
            print("Merged timeline verified for complete, short, unknown and absent chapter data")
            print("Episode counts passed duplicate, merged, gap, overlap and unknown cases")
            print("Previous episode passed merged, single, gap and out-of-range cases")
            print("Merged episode boundaries and duration checks passed")
            guard variants[0].mergedContinuation(seconds: 16, duration: 24) == 0,
                  variants[1].mergedContinuation(seconds: 16, duration: 24) == nil else { throw Failure(line: #line) }
            print("Variant search passed 11 queries")
            let episodes = work.shortEpisodes
            for term in ["27", "第27集", "第 27 集 · 湖心", "２７ 湖心", "#27", "第２７集湖心", "湖心", "27 湖 心"] {
                guard Work.ShortEpisode.matching(term, in: episodes).map(\.number) == [27] else {
                    print("Unexpected short episode matches", term)
                    throw Failure(line: #line)
                }
            }
            for term in ["7", "26 湖心", "27 未知", "#127"] {
                guard Work.ShortEpisode.matching(term, in: episodes).isEmpty else { throw Failure(line: #line) }
            }
            print("Short search passed 8 matching and 4 nonmatching queries")
            let legacy = OnlineResume(assetKey: work.assetKey, publicId: work.publicId, name: work.name,
                id: "demo/episode", episode: "第 26 集 · 旧标题", line: .international, seconds: 16, duration: 24)
            await account.logout()
            store.set(try JSONEncoder().encode([legacy]), forKey: key)
            let migrated = Account(store: store)
            await migrated.login(email: "bl@example.test", secret: UUID().uuidString)
            guard migrated.recent == [legacy], migrated.displayProgress(legacy).seconds == 16 else { throw Failure(line: #line) }
            migrated.updateChapterTimes(work, from: service)
            guard migrated.displayProgress(legacy).seconds == 16 else { throw Failure(line: #line) }
            let verified = try await migrated.service.detail(legacy.work)
            migrated.exerciseBLGate(verified)
            migrated.updateChapterTimes(verified, from: migrated.service)
            guard migrated.displayProgress(legacy).seconds == 4.5,
                  migrated.displayProgress(legacy, fromSite: true).seconds == 16 else { throw Failure(line: #line) }
            await migrated.logout()
            await migrated.login(email: "stream@example.test", secret: UUID().uuidString)
            guard migrated.viewer != nil, migrated.recent.isEmpty,
                  migrated.displayProgress(legacy).seconds == 16 else { throw Failure(line: #line) }
            await migrated.logout()
            let restored = Account(store: store)
            await restored.login(email: "bl@example.test", secret: UUID().uuidString)
            let part = restored.displayProgress(legacy)
            guard restored.recent == [legacy], part.episode == "第 27 集 · 湖心", part.seconds == 4.5,
                  part.duration == 11 else { throw Failure(line: #line) }
            restored.removePosition(legacy.id)
            guard store.data(forKey: key) == nil, store.data(forKey: key + ".chapters") == nil,
                  restored.displayProgress(legacy).seconds == 16 else { throw Failure(line: #line) }
            await restored.logout()
            print("Legacy file 16s converted to chapter 27 at 4.5s. Account isolation, relogin and removal passed.")
            return
        }
        if CommandLine.arguments.contains("--access") {
            let issues: [Error] = [PlaybackIssue.forbidden, ServiceError.missing,
                PlaybackIssue.unavailable, PlaybackIssue.unavailable, PlaybackIssue.serviceUnavailable,
                PlaybackIssue.throttled, ServiceError.expired]
            for issue in issues {
                do {
                    _ = try await service.directItem(choice.key, viewer: viewer)
                    throw Failure(line: #line)
                } catch {
                    guard error.localizedDescription == issue.localizedDescription else { throw Failure(line: #line) }
                    if issue as? PlaybackIssue == .throttled {
                        guard service.playbackDelayIssue == .throttled, (1...10).contains(service.playbackDelay) else { throw Failure(line: #line) }
                        try await Task.sleep(for: .seconds(service.playbackDelay))
                    }
                }
            }
            let timeouts: [PlaybackIssue] = [.loadTimeout, .seekTimeout, .bufferTimeout]
            guard timeouts.compactMap(\.timeoutReason) == ["影片载入超时", "定位播放进度超时", "影片缓冲超时"],
                  timeouts.allSatisfy({ $0.localizedDescription.contains("请检查网络后重试") }),
                  PlaybackIssue.forbidden.timeoutReason == nil else { throw Failure(line: #line) }
            print("Seven service errors and three player timeout messages matched")
            return
        }
        let exitPrivate = CommandLine.arguments.contains("--exit-private")
        if (shortAutoplay && !exitPrivate) || CommandLine.arguments.contains("--review-next") {
            let pick = ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_PICK_EPISODE"] == "1"
            let second = Selection(key: work.variants!.last!.id, line: .domestic)
            let fresh = shortAutoplay && ProcessInfo.processInfo.environment["WWP_FIRST_SHORT"] == "1"
            if fresh {
                account.save(work, choice: second, seconds: 16, duration: 24, source: service)
                guard let entry = account.recent.first, entry.seconds == 16 else { throw Failure(line: #line) }
                let chapter = account.displayProgress(entry)
                guard chapter.episode == "第 27 集 · 湖心", chapter.seconds == 4.5, chapter.duration == 11
                else { throw Failure(line: #line) }
                print("Mac chapter progress", chapter.seconds, chapter.duration, "file", entry.seconds)
                account.removePosition(second.key)
            }
            if !fresh {
                account.save(work, choice: second, seconds: 13, duration: 24, source: service)
                account.save(work, choice: choice, seconds: 19, duration: 24, source: service)
            }
            final class Layout { var buttons: [String: CGRect] = [:] }
            let layout = Layout()
            let options = PlaybackOptions(work: work, service: service, viewer: viewer,
                account: account, resume: account.recent.first).padding().frame(width: 580, height: 540)
                .coordinateSpace(name: "playbackTest")
                .onPreferenceChange(PlaybackButtonFrames.self) { layout.buttons = $0 }
            let window = NSWindow(contentViewController: NSHostingController(rootView: options))
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            defer { window.orderOut(nil) }
            func click(_ id: String) async throws {
                try await wait { layout.buttons[id]?.isEmpty == false }
                window.makeKey()
                try await Task.sleep(for: .milliseconds(300))
                guard let frame = layout.buttons[id], let view = window.contentView,
                      window.attachedSheet == nil else { throw Failure(line: #line) }
                try sendClick(window, view, frame, id)
            }
            if shortAutoplay {
                guard work.variants?.first?.id == "demo/end", second.key == "demo/episode",
                      work.shortEpisode(at: 0, in: choice.key)?.start == 3,
                      Work.adjacentShort(in: work.shortEpisodes, key: choice.key, at: 0, forward: true)?.number == 26,
                      Work.adjacentShort(in: work.shortEpisodes, key: choice.key, at: 0, forward: false) == nil,
                      fresh ? account.recent.isEmpty : account.recent.contains(where: { $0.id == second.key && $0.seconds == 13 }) else {
                    throw Failure(line: #line)
                }
                try await click("automaticNext")
                try await click("stream")
                for (asset, number) in [(choice.key, 1), (second.key, 26), ("demo/end", 29)] {
                    try await wait {
                        guard let player = video(window.attachedSheet?.contentView),
                              player.rate > 0, let entry = account.recent.first, entry.id == asset else { return false }
                        let time = player.currentTime().seconds
                        return (number == 1 && !fresh ? time >= 19 : (1..<9).contains(time)) &&
                            work.shortEpisode(at: time, in: asset)?.number == number
                    }
                    guard let active = video(window.attachedSheet?.contentView),
                          active.preventsDisplaySleepDuringVideoPlayback else { throw Failure(line: #line) }
                    print("Mac short episode", number, "at", active.currentTime().seconds, "display sleep prevented")
                }
                try await wait { window.attachedSheet == nil && account.recent.isEmpty }
                guard layout.buttons["reviewNext"] == nil else { throw Failure(line: #line) }
                await account.logout()
                return
            }
            let automatic = ProcessInfo.processInfo.environment["WWP_AUTO_NEXT"] == "1"
            let skip = ProcessInfo.processInfo.environment["WWP_SKIP_NEXT"] == "1"
            if !automatic && !skip { try await click("automaticNext") }
            try await click("stream")
            try await wait { window.attachedSheet != nil }
            try await wait { StreamAutoplayButton.testFrame?.isEmpty == false }
            try await Task.sleep(for: .milliseconds(500))
            guard let sheet = window.attachedSheet, let surface = sheet.contentView,
                  let button = StreamAutoplayButton.testFrame else { throw Failure(line: #line) }
            if pick {
                guard work.variants?.count == 3 else { throw Failure(line: #line) }
                try await wait { PlaybackButtonFrames.bar["streamEpisodes"] != nil }
                try sendClick(sheet, surface, PlaybackButtonFrames.bar["streamEpisodes"]!, "streamEpisodes")
                try await wait { sheet.attachedSheet != nil && PlaybackButtonFrames.picker[second.key] != nil }
                try await Task.sleep(for: .milliseconds(500))
                guard let picker = sheet.attachedSheet, let view = picker.contentView,
                      let frame = PlaybackButtonFrames.picker[second.key] else { throw Failure(line: #line) }
                try sendClick(picker, view, frame, second.key)
            } else if skip {
                try await wait { StreamNextButton.testFrame?.isEmpty == false }
                guard let frame = StreamNextButton.testFrame else { throw Failure(line: #line) }
                try sendClick(sheet, surface, frame, "streamNext")
            } else {
                try sendClick(sheet, surface, button, "streamAutoplay")
            }
            if automatic {
                try await wait { (video(window.attachedSheet?.contentView)?.currentTime().seconds ?? 0) > 19 }
                guard let player = video(window.attachedSheet?.contentView), let item = player.currentItem else {
                    throw Failure(line: #line)
                }
                player.pause()
                let nearEnd = CMTime(seconds: item.duration.seconds - 0.08, preferredTimescale: 600)
                guard await player.seek(to: nearEnd, toleranceBefore: .zero, toleranceAfter: .zero),
                      player.currentTime().seconds >= item.duration.seconds - 0.1 else { throw Failure(line: #line) }
                NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification,
                    object: AVPlayerItem(asset: item.asset))
                try await Task.sleep(for: .milliseconds(1800))
                guard player.currentItem === item, player.rate == 0, window.attachedSheet != nil,
                      account.recent.contains(where: { $0.id == choice.key }) else { throw Failure(line: #line) }
                print("Paused near end retained position and ignored unrelated completion")
                player.play()
            }
            if !automatic && !skip {
                try await wait { window.attachedSheet == nil && account.recent.count == 1 }
                try await click("reviewNext")
            }
            try await wait { window.attachedSheet != nil && account.recent.first?.id == second.key && (account.recent.first?.seconds ?? 0) > 13 }
            guard let resumed = account.recent.first, resumed.id == second.key, resumed.seconds < 17 else {
                throw Failure(line: #line)
            }
            print("Next episode resumed at", resumed.seconds)
            try await wait { window.attachedSheet == nil && !account.recent.contains(where: { $0.id == second.key }) }
            if skip {
                guard let saved = account.recent.first, saved.id == choice.key, saved.seconds > 19 else {
                    throw Failure(line: #line)
                }
                print("Skipped first episode retained", saved.seconds)
            } else if !account.recent.isEmpty { throw Failure(line: #line) }
            await account.logout()
            return
        }
        let long = ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_HOUR"] == "1"
        if long {
            await account.syncProgress(enable: true)
            guard account.recent.first?.seconds == 3598, History.clock(3598) == "59:58",
                  History.clock(3600) == "1:00:00" else { throw Failure(line: #line) }
        }
        let state = Presentation()
        let window = NSWindow(contentViewController: NSHostingController(rootView:
            Host(state: state, account: account, viewer: viewer, work: work, choice: choice, position: long ? 3598 : 0)))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        defer { window.orderOut(nil) }
        try await wait { window.isKeyWindow }
        state.showing = true
        if exitPrivate {
            let pending = CommandLine.arguments.contains("--slow-grant")
            try await wait { PlaybackButtonFrames.bar["exitPrivatePlayback"] != nil }
            if pending { try await Task.sleep(for: .milliseconds(700)) }
            else {
                // Exercise a saved position while the top bar is still visible.
                try await wait { (video(window.attachedSheet?.contentView)?.currentTime().seconds ?? 0) > 0.1 }
                guard let player = video(window.attachedSheet?.contentView),
                      await player.seek(to: CMTime(seconds: 4, preferredTimescale: 600),
                                        toleranceBefore: .zero, toleranceAfter: .zero)
                else { throw Failure(line: #line) }
            }
            if !pending { try await wait { (account.recent.first?.seconds ?? 0) >= 2 } }
            // Retaining the hosting view here delays SwiftUI's onDisappear.
            func clickExit() throws -> AVPlayer? {
                guard let sheet = window.attachedSheet, let surface = sheet.contentView,
                      let frame = PlaybackButtonFrames.bar["exitPrivatePlayback"], account.permits(work)
                else { throw Failure(line: #line) }
                let player = video(surface)
                try sendClick(sheet, surface, frame, "exitPrivatePlayback")
                return player
            }
            let active = try clickExit()
            try await wait { state.dismissals == 1 && state.finishes == 1 && window.attachedSheet == nil }
            guard !account.requiresParentPIN, !account.permits(work), account.visibleRecent.isEmpty,
                  active?.currentItem == nil, state.completed == nil,
                  pending ? account.recent.isEmpty : (account.recent.first?.seconds ?? 0) >= 2
            else { throw Failure(line: #line) }
            print("Private exit passed", pending ? "waiting" : "playing", "saved", account.recent.count)
            await account.logout()
            return
        }
        if CommandLine.arguments.contains("--slow-grant") {
            try await wait { window.attachedSheet != nil }
            try await Task.sleep(for: .seconds(6))
            state.showing = false
            try await wait { state.dismissals == 1 && state.finishes == 1 && window.attachedSheet == nil }
            guard account.recent.isEmpty else { throw Failure(line: #line) }
            state.showing = true
            try await wait { (account.recent.first?.seconds ?? 0) >= 2 }
            state.showing = false
            try await wait { state.dismissals == 2 && state.finishes == 2 && window.attachedSheet == nil }
            guard let saved = account.recent.first, saved.id == choice.key,
                  saved.seconds >= 2, store.data(forKey: key) != nil else { throw Failure(line: #line) }
            print("Cancelled before grant and resumed after cold start", saved.seconds)
            await account.logout()
            return
        }
        try await wait { (account.recent.first?.seconds ?? 0) >= (long ? 3602 : 2) }
        var recovered: Double?
        if CommandLine.arguments.contains("--stalled-jump") {
            guard let original = video(window.attachedSheet?.contentView), let item = original.currentItem,
                  PlaybackTime.jump("1:00:10", player: original, item: item) else { throw Failure(line: #line) }
            try await wait { PlaybackButtonFrames.buffer != nil }
            guard account.recent.first?.seconds == 3610 else { throw Failure(line: #line) }
            print("Stalled jump retained 1:00:10")
            try await wait {
                guard let current = video(window.attachedSheet?.contentView), current !== original else { return false }
                return current.currentTime().seconds > 3611 && (account.recent.first?.seconds ?? 0) > 3611
            }
            recovered = account.recent.first?.seconds
        }
        if CommandLine.arguments.contains("--buffer") {
            try await wait { PlaybackButtonFrames.buffer != nil }
            guard let initial = PlaybackButtonFrames.buffer, initial >= 8,
                  let stopped = account.recent.first?.seconds, stopped > 0 else { throw Failure(line: #line) }
            try await wait { (PlaybackButtonFrames.buffer ?? 0) > initial }
            guard account.recent.first?.seconds == stopped else { throw Failure(line: #line) }
            guard let rate = PlaybackButtonFrames.transfer,
                  rate.hasSuffix(" KB/s") || rate.hasSuffix(" MB/s") else { throw Failure(line: #line) }
            print("Mac transfer", rate)
            print("Mac stalled at", stopped, "counter", initial, "to", PlaybackButtonFrames.buffer ?? 0)
            guard let player = video(window.attachedSheet?.contentView) else { throw Failure(line: #line) }
            player.pause()
            try await wait { PlaybackButtonFrames.buffer == nil }
            try await Task.sleep(for: .seconds(2))
            guard player.timeControlStatus == .paused, account.recent.first?.seconds == stopped,
                  PlaybackButtonFrames.buffer == nil else { throw Failure(line: #line) }
            guard PlaybackButtonFrames.transfer == nil else { throw Failure(line: #line) }
            print("Paused during buffering, reel hidden, position retained")
            player.play()
            try await wait { PlaybackButtonFrames.buffer == nil && (account.recent.first?.seconds ?? 0) > stopped + 1 }
            recovered = account.recent.first?.seconds
        }
        state.showing = false
        try await wait { state.dismissals == 1 && state.finishes == 1 && window.attachedSheet == nil }
        guard let saved = account.recent.first, saved.id == choice.key, state.completed == nil,
              store.data(forKey: key) != nil else { throw Failure(line: #line) }
        print("Dismissed with progress", saved.seconds)
        if let recovered {
            guard saved.seconds >= recovered, let data = store.data(forKey: key),
                  try JSONDecoder().decode([OnlineResume].self, from: data).first == saved
            else { throw Failure(line: #line) }
            print("Read back saved episode and progress", saved.seconds)
            await account.logout()
            return
        }
        let legacy = OnlineResume(assetKey: saved.assetKey, publicId: saved.publicId, name: saved.name,
            id: saved.id, episode: saved.episode, line: .domestic, seconds: saved.seconds, duration: saved.duration)
        let snapshot = ProgressSnapshot(revision: "test", entries: [legacy])
        let same = snapshot.merge(base: [], local: [saved], prefer: nil)
        guard same.conflicts.isEmpty, same.entries == [legacy],
              snapshot.merge(base: [saved], local: [], prefer: nil).entries.isEmpty else { throw Failure(line: #line) }

        let paired = ProcessInfo.processInfo.environment["TEST_RUNNER_WWP_SYNC_CHECK"] == "1"
        let secondSuite = suite + ".second"
        let secondStore = UserDefaults(suiteName: secondSuite)!
        defer { secondStore.removePersistentDomain(forName: secondSuite) }
        let second = Account(store: secondStore)
        if paired {
            if !long { await account.syncProgress(enable: true) }
            guard account.syncMessage == nil else { throw Failure(line: #line) }
            print("First sync", account.canSync, account.syncEnabled, account.syncMessage ?? "ok", account.recent.count)
            await second.login(email: "stream@example.test", secret: UUID().uuidString)
            guard second.recent.isEmpty else { throw Failure(line: #line) }
            await second.syncProgress(enable: true)
            print("Second sync", second.canSync, second.syncEnabled, second.syncMessage ?? "ok", second.recent.count)
            guard second.recent == [saved], second.syncConflict == nil else { throw Failure(line: #line) }
            print("Independent profile received the saved episode and position")
        }
        state.showing = true
        let hold = CommandLine.arguments.contains("--hold")
        if hold {
            try await wait { PlaybackButtonFrames.cooling }
            guard service.playbackDelay > 0, PlaybackButtonFrames.retry == nil else { throw Failure(line: #line) }
            state.showing = false
            try await wait { state.dismissals == 2 && window.attachedSheet == nil && !PlaybackButtonFrames.cooling }
            state.showing = true
            try await wait { PlaybackButtonFrames.cooling }
            guard service.playbackDelay > 0, PlaybackButtonFrames.retry == nil else { throw Failure(line: #line) }
            try await wait { PlaybackButtonFrames.retry != nil }
            guard service.playbackDelay == 0, account.recent.first == saved,
                  let sheet = window.attachedSheet, let surface = sheet.contentView,
                  let frame = PlaybackButtonFrames.retry else { throw Failure(line: #line) }
            try sendClick(sheet, surface, frame, "retryStream")
        }
        try await wait { account.recent.first?.seconds != saved.seconds }
        guard let resumed = account.recent.first, resumed.seconds > saved.seconds,
              resumed.seconds < saved.seconds + 3 else { throw Failure(line: #line) }
        print("Resumed at", resumed.seconds)
        if CommandLine.arguments.contains("--repeat-file") {
            guard let sheet = window.attachedSheet, let surface = sheet.contentView,
                  let player = video(surface), let item = player.currentItem else { throw Failure(line: #line) }
            func clickRepeat(_ key: String) async throws {
                try await wait { PlaybackButtonFrames.bar[key] != nil }
                guard let frame = PlaybackButtonFrames.bar[key] else { throw Failure(line: #line) }
                if !PlaybackButtonFrames.barVisible {
                    print("Simulating hover on hidden playback bar")
                    NotificationCenter.default.post(name: PlaybackButtonFrames.hover, object: player,
                        userInfo: ["point": CGPoint(x: frame.midX, y: frame.midY)])
                    try await wait { PlaybackButtonFrames.barVisible }
                }
                guard let current = PlaybackButtonFrames.bar[key] else { throw Failure(line: #line) }
                try sendClick(sheet, surface, current, key)
            }
            try await wait { (account.recent.first?.seconds ?? 0) >= 1 }
            player.pause()
            guard await player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) else { throw Failure(line: #line) }
            try await wait { account.recent.isEmpty && store.data(forKey: key) == nil }
            player.jumpToTime(6)
            player.play()
            try await wait { (account.recent.first?.seconds ?? 0) >= 6 }
            player.pause()
            player.jumpToTime(0.5)
            guard account.recent.isEmpty, store.data(forKey: key) == nil else { throw Failure(line: #line) }
            player.play()
            try await wait { (account.recent.first?.seconds ?? 0) >= 1 }
            print("Rewind cleared native and manual positions and resumed saving")
            NotificationCenter.default.post(name: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            try await Task.sleep(for: .milliseconds(500))
            guard state.completed == nil, state.dismissals == 1, player.currentItem === item,
                  player.rate > 0, account.recent.first?.id == choice.key else { throw Failure(line: #line) }
            print("Online delayed end ignored after rewind")
            try await clickRepeat("repeatOff")
            try await wait { PlaybackButtonFrames.bar["repeatOn"] != nil }
            PlaybackSpeed.apply(1.5, to: player)
            guard await player.seek(to: CMTime(seconds: 23.6, preferredTimescale: 600),
                                    toleranceBefore: .zero, toleranceAfter: .zero) else { throw Failure(line: #line) }
            try await wait { player.currentTime().seconds < 2 && player.rate == 1.5 }
            guard state.dismissals == 1, state.completed == nil, player.currentItem === item else { throw Failure(line: #line) }
            try await clickRepeat("repeatOn")
            try await wait { PlaybackButtonFrames.bar["repeatOff"] != nil }
            print("Mac online repeat preserved item and speed", player.currentTime().seconds, player.rate)

        }
        let expected = hold ? 3 : 2
        try await wait { state.dismissals == expected && state.finishes == expected && window.attachedSheet == nil }
        guard state.completed == choice.key, account.recent.isEmpty,
              store.data(forKey: key) == nil else { throw Failure(line: #line) }
        print("Natural completion dismissed the playback sheet and cleared persisted progress")
        if paired {
            await second.syncProgress()
            guard second.recent.isEmpty, second.syncConflict == nil else { throw Failure(line: #line) }
            await second.logout()
            print("Completion cleared the second profile")
        }
        await account.logout()
    }
}
