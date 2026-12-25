#if RESERVE_REPLAY
import AVFoundation
import UniformTypeIdentifiers

@MainActor final class ReplayFeed: NSObject, @preconcurrency AVAssetResourceLoaderDelegate {
    var pending = [AVAssetResourceLoadingRequest]()
    let prefix: Data
    let total: Int
    var visible = 0

    init(file: URL, length: Int) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        total = Int(try handle.seekToEnd())
        try handle.seek(toOffset: 0)
        prefix = try handle.read(upToCount: length) ?? Data()
        precondition(prefix.count == length)
    }

    func resourceLoader(_ loader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let info = request.contentInformationRequest {
            info.contentType = UTType.mpeg4Movie.identifier
            info.contentLength = Int64(total)
            info.isByteRangeAccessSupported = true
            request.finishLoading()
        } else {
            pending.append(request)
            pump()
        }
        return true
    }

    func pump() {
        let requests = pending
        pending.removeAll()
        for request in requests where !request.isCancelled && !request.isFinished {
            guard let data = request.dataRequest else { continue }
            let end = data.requestsAllDataToEndOfResource ? total :
                min(total, Int(data.requestedOffset) + data.requestedLength)
            let start = Int(data.currentOffset)
            let stop = min(visible, end)
            if stop > start { data.respond(with: prefix.subdata(in: start..<stop)) }
            if stop >= end { request.finishLoading() } else { pending.append(request) }
        }
    }
}

@main struct ReserveReplay {
    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        let target = Double(args[3])!, horizon = Double(args[4])!
        let events = try String(contentsOfFile: args[2], encoding: .utf8).split(separator: "\n").map {
            $0.split(separator: " ").map { Double($0)! }
        }
        guard let limit = events.first(where: { $0[2] >= horizon + 15 }) else {
            print("Insufficient continuous data for replay")
            exit(2)
        }
        let outage = args.count > 5 ? Double(args[5]) : nil
        var disconnected = false
        let feed = try ReplayFeed(file: URL(fileURLWithPath: args[1]), length: Int(limit[1]))
        let asset = AVURLAsset(url: URL(string: "replay://localhost/fixture.mp4")!)
        asset.resourceLoader.setDelegate(feed, queue: .main)
        let item = AVPlayerItem(asset: asset)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.automaticallyWaitsToMinimizeStalling = false
        defer { player.pause(); player.replaceCurrentItem(with: nil) }
        let origin = ProcessInfo.processInfo.systemUptime
        var index = 0, frames = 0
        var play = -1.0, first = -1.0, ahead = 0.0, previous = 0.0, tick = 0.0
        while true {
            try await Task.sleep(for: .milliseconds(10))
            let elapsed = ProcessInfo.processInfo.systemUptime - origin
            guard elapsed < horizon+100, item.status != .failed else { exit(1) }
            // A failed producer no longer advances the visible prefix. Keep
            // the asset and playback clock alive as long as cached bytes last.
            if let outage, elapsed >= outage && !disconnected {
                disconnected = true
                print("producer stopped", elapsed, "cached through", ahead)
            }
            while !disconnected && index < events.count && events[index][0] <= elapsed && events[index][1] <= limit[1] {
                feed.visible = Int(events[index][1])
                ahead = events[index][2]
                feed.pump()
                index += 1
            }
            if disconnected && player.currentTime().seconds >= ahead {
                print("cache exhausted")
                exit(3)
            }
            if play < 0 && (ahead >= target || elapsed >= 45) {
                play = elapsed
                player.play()
                print("target",target,"play",play,"ahead",ahead)
            }
            guard play >= 0 else { continue }
            if player.rate == 0 && item.status == .readyToPlay && !item.isPlaybackBufferEmpty { player.play() }
            let time = item.currentTime()
            if output.hasNewPixelBuffer(forItemTime: time),
               output.copyPixelBuffer(forItemTime: time,itemTimeForDisplay: nil) != nil {
                if first < 0 { first = elapsed }
                else if elapsed-tick-(time.seconds-previous) > 0.25 {
                    print("lost",elapsed-tick-(time.seconds-previous),"at",previous)
                }
                tick = elapsed
                previous = time.seconds
                frames += 1
                if previous >= horizon {
                    print("end",previous,"first",first,"frames",frames,"elapsed",elapsed,"excess",elapsed-play-previous)
                    return
                }
            }
        }
    }
}
#endif
