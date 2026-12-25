import AVFoundation
import UniformTypeIdentifiers

// All requests and cache mutations run on the main queue. Only the generated
// loopback URL is fetched. The reference bytes are used solely for validation.
@MainActor final class Loader: NSObject, @preconcurrency AVAssetResourceLoaderDelegate {
  let url: URL, sample: Data, adaptive: Bool
  let block = 65536
  var lanes = [LocalLane()]
  var requests = [AVAssetResourceLoadingRequest]()
  var cache = [Int: Data]()
  var order = [Int]()
  var cancelled = 0, peakBlocks = 0
  var stopped = false
  var tag: String?
  var worker: Task<Void,Never>?
  var batches = 0, received = 0
  var initialLatency = 0.0
  var path = "1"
  var contiguousBlocks = 0
  var trialRate = 0.0
  var rejectedRate = 0.0
  var cap: Int {
    let mode = url.lastPathComponent
    return mode.hasPrefix("scale") ? Int(mode.suffix(1))! : 2
  }
  func tune(_ elapsed: Double) {
    let rate = Double(lanes.count) / elapsed
    if elapsed < 0.105 && lanes.count > 1 {
      lanes.removeLast().close()
      trialRate = 0
      rejectedRate = 0
      path += ">" + String(lanes.count)
      return
    }
    if trialRate > 0 && rate < trialRate * 1.18 {
      lanes.removeLast().close()
      rejectedRate = trialRate
      trialRate = 0
    } else {
      trialRate = 0
      // Do not retry a failed expansion unless throughput improves substantially.
      if rejectedRate > 0 && rate <= rejectedRate * 1.3 { return }
      rejectedRate = 0
      guard lanes.count < cap, elapsed > 0.105, batches >= 2 else { return }
      trialRate = rate
      lanes.append(LocalLane())
    }
    path += ">"+String(lanes.count)
  }
  var solo = 0.0
  var error: Error?
  init(_ url: URL, _ sample: Data, _ adaptive: Bool) {
    self.url = url; self.sample = sample; self.adaptive = adaptive
  }
  func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource r: AVAssetResourceLoadingRequest) -> Bool {
    if let info = r.contentInformationRequest {
      info.contentType = UTType.mpeg4Movie.identifier
      info.contentLength = Int64(sample.count)
      info.isByteRangeAccessSupported = true
      r.finishLoading()
    } else {
      requests.append(r)
      pump()
    }
    return true
  }
  func resourceLoader(_ loader: AVAssetResourceLoader, didCancel r: AVAssetResourceLoadingRequest) {
    let wasCurrent = requests.last === r
    requests.removeAll { $0 === r }
    if wasCurrent && url.lastPathComponent == "cancel", let worker, !worker.isCancelled {
      cancelled += 1
      worker.cancel()
    }
  }
  var pausedRead = false
  var holds = 0
  var startBytes = 0
  var startedAt = 0.0
  var holdSince = 0.0
  func regulate(_ item: AVPlayerItem, time: CMTime, playing: Bool) {
    let ahead = item.loadedTimeRanges.map { $0.timeRangeValue }
      .filter { $0.containsTime(time) }.map { $0.end.seconds - time.seconds }.max() ?? 0
    let now = ProcessInfo.processInfo.systemUptime
    // This synthetic clip has constant average bitrate. Limit each burst
    // while AVFoundation's loadedTimeRanges catches up, with a fail-open timer.
    let paced = url.lastPathComponent == "pacedFinal"
    let elapsed = max(0, time.seconds - startedAt)
    let estimate = Double(received - startBytes) / (Double(sample.count) / 600) - elapsed
    let burst = paced && estimate >= 6 && (!pausedRead || now - holdSince < 0.35)
    let hold = playing && (ahead >= (pausedRead ? 2 : 5) || burst)
    guard hold != pausedRead else { return }
    pausedRead = hold
    if hold {
      holds += 1
      holdSince = now
    } else {
      startBytes = received
      startedAt = time.seconds
      pump()
    }
  }
  func pump() {
    guard !stopped, error == nil else { return }
    while let request = requests.last, let data = request.dataRequest {
      let offset = Int(data.currentOffset)
      let end = data.requestsAllDataToEndOfResource ? sample.count :
        min(sample.count, Int(data.requestedOffset) + data.requestedLength)
      if offset >= end || request.isCancelled {
        requests.removeLast()
        if !request.isCancelled { request.finishLoading() }
        continue
      }
      let first = offset / block
      if let part = cache[first] {
        let index = offset % block
        data.respond(with: part.subdata(in: index..<min(part.count,index+end-offset)))
        continue
      }
      guard !pausedRead, worker == nil else { return }
      var ids = [first]
      for id in (first+1)..<(first+lanes.count) {
        guard id*block < end, cache[id] == nil else { break }
        ids.append(id)
      }
      worker = Task {
        do { try await fetch(ids) }
        catch { if !Task.isCancelled { self.error = error } }
        worker = nil
        pump()
      }
      return
    }
  }
  func fetch(_ ids: [Int]) async throws {
    let start = ProcessInfo.processInfo.systemUptime
    let total = sample.count
    try await withThrowingTaskGroup(of: (Int,Data,String).self) { group in
      for (n,id) in ids.enumerated() {
        let lane = lanes[n], span = id*block..<min(total,(id+1)*block)
        group.addTask { [url,tag] in
          let (bytes,etag) = try await lane.fetch(url, span, total, tag)
          return (id,bytes,etag)
        }
      }
      for try await (id,bytes,etag) in group {
        precondition(bytes == sample.subdata(in: id*block..<min(total,(id+1)*block)))
        try Task.checkCancellation()
        if order.count == 12 { cache.removeValue(forKey: order.removeFirst()) }
        order.append(id)
        peakBlocks = max(peakBlocks, order.count)
        cache[id] = bytes; tag = etag; received += bytes.count
        while cache[contiguousBlocks] != nil { contiguousBlocks += 1 }
        // Drain contiguous bytes immediately even while the sibling is in flight.
        pump()
      }
    }
    let elapsed = ProcessInfo.processInfo.systemUptime - start
    if initialLatency == 0 { initialLatency = elapsed }
    guard adaptive, ids.allSatisfy({ cache[$0]?.count == block }) else { return }
    batches += 1
    if url.lastPathComponent.hasPrefix("scale") {
      if ids.count == lanes.count { tune(elapsed) }
      return
    }
    if batches == 1 && elapsed > 0.105 {
      lanes[0].close(); lanes[0] = LocalLane(); solo = elapsed
    } else if batches == 2 && solo > 0 && elapsed > 0.105 {
      solo = elapsed; lanes.append(LocalLane())
    } else if ids.count == 2 && elapsed >= solo * 1.7 {
      lanes.removeLast().close()
    }
  }
  func stop() {
    stopped = true
    worker?.cancel()
    for lane in lanes { lane.close() }
  }
}

@main struct Playback {
  @MainActor static func main() async throws {
    let args = CommandLine.arguments
    let port = UInt16(args[1])!
    let endpoint = URL(string:"http://127.0.0.1:\(port)/\(args[3])/\(args[4])")!
    let loader = Loader(endpoint, try Data(contentsOf: URL(fileURLWithPath: args[2])), !args[4].hasPrefix("single"))
    let scrub = args.count > 5
    let target: Double = scrub ? 480 : 16
    let asset = AVURLAsset(url: URL(string:"wwplab://localhost/movie.mp4")!)
    asset.resourceLoader.setDelegate(loader, queue: .main)
    let item = AVPlayerItem(asset: asset)
    let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
    item.add(output)
    if args[4] == "hintFinal" { item.preferredForwardBufferDuration = 5 }
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    player.automaticallyWaitsToMinimizeStalling = args[4] == "singleSystem"
    defer { player.pause(); player.replaceCurrentItem(with: nil); loader.stop() }
    func now() -> Double { ProcessInfo.processInfo.systemUptime }
    let start = now()
    var first = 0.0, seek = 0.0, resumed = 0.0, stalls = 0, gap = 0.0
    let scale = args[4].hasPrefix("scale")
    let capped = scale || args[4].hasPrefix("singleCap")
    let prefixBlocks = args[4].contains("Reserve") ? 12 : 8
    let limit = scale ? 15.0 : Double(args[4].dropFirst("singleCap".count)) ?? 5.0
    if capped || ["singleNow","singleSmart","singleSteady","singleSystem"].contains(args[4]) {
      var ready = 0.0, last = 0.0, frozen = 0.0, ahead = 0.0
      if capped || ["singleSteady","singleSmart"].contains(args[4]) {
        while now()-start < limit {
          try await Task.sleep(for: .milliseconds(10))
          if let problem = loader.error ?? item.error { throw problem }
          if (capped || args[4] == "singleSmart") && loader.initialLatency > 0 && loader.initialLatency < 0.105 { break }
          guard item.status == .readyToPlay else { continue }
          if ready == 0 { ready = now() }
          ahead = item.loadedTimeRanges.map { $0.timeRangeValue }
            .filter { $0.containsTime(.zero) }.map { $0.end.seconds }.max() ?? 0
          if capped {
            // Only for this fast-start fixture. Require a contiguous prefix.
            if ahead >= 10 || loader.contiguousBlocks >= prefixBlocks { break }
          } else if ahead >= 5 || now()-ready >= 1.2 { break }
        }
      }
      let playBytes = loader.received
      player.play()
      let horizon = args[3] == "midway" ? 60.0 : 10.0
      while now()-start < (horizon > 10 ? 145 : (capped ? 42 : 23)) {
        try await Task.sleep(for: .milliseconds(10))
        if let problem = loader.error ?? item.error { throw problem }
        let time = item.currentTime()
        if first > 0 { loader.regulate(item, time: time, playing: player.timeControlStatus == .playing) }
        if player.rate == 0 && item.status == .readyToPlay && !item.isPlaybackBufferEmpty { player.play() }
        if output.hasNewPixelBuffer(forItemTime: time),
           output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) != nil {
          let tick = now()
          if last == 0 { first = tick-start }
          else if tick-last > 0.25 { stalls += 1; frozen += tick-last }
          last = tick
          if time.seconds >= horizon {
            print(args[3],args[4],"first_ms",Int(first*1000),"gaps",stalls,"gap_ms",Int(frozen*1000),"total_ms",Int((tick-start)*1000),"path",loader.path,"play_bytes",playBytes,"ahead",ahead,"bytes",loader.received,"peak_blocks",loader.peakBlocks)
            return
          }
        }
      }
      print("startup timeout",first, item.currentTime().seconds)
      exit(2)
    }
    var atSeek = 0
    player.play()
    while now()-start < 22 {
      try await Task.sleep(for: .milliseconds(10))
      if let problem = loader.error ?? item.error { throw problem }
      let t = item.currentTime()
      if output.hasNewPixelBuffer(forItemTime: t),
         output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) != nil {
        if first == 0 { first = now()-start }
        if seek > 0 && t.seconds >= target && resumed == 0 { resumed = now()-seek }
      }
      if ["gateFinal","pacedFinal"].contains(args[4]) {
        loader.regulate(item, time: t, playing: player.timeControlStatus == .playing && (seek == 0 || resumed > 0))
      }
      if first > 0 && seek == 0 && t.seconds >= 0.4 {
        if scrub {
          for position in [120, 340, 60] {
            if !args[4].hasSuffix("Final") {
              player.seek(to: CMTime(seconds: Double(position), preferredTimescale: 600),
                          toleranceBefore: .zero, toleranceAfter: .zero) { _ in }
            }
            try await Task.sleep(for: .milliseconds(80))
          }
          // This fixture is 25 identical clips. No data from its final fifth
          // may already be cached when the last jump starts.
          precondition(loader.cache.keys.allSatisfy { $0 * loader.block < loader.sample.count * 3 / 4 })
        }
        atSeek = loader.received
        gap = 0
        loader.pausedRead = false
        loader.startBytes = loader.received
        loader.startedAt = target
        seek = now()
        await player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        loader.pump()
        player.play()
      }
      if first > 0 && (seek == 0 || resumed > 0) {
        if player.timeControlStatus != .playing {
          if gap == 0 { gap = now() }
          if player.rate == 0 && item.isPlaybackLikelyToKeepUp { player.play() }
        } else if gap > 0 {
          if now()-gap >= 0.1 { stalls += 1 }
          gap = 0
        }
      }
      if resumed > 0 && t.seconds >= target + (args.last == "sustain" ? 10 : 2) {
        print(args[3],args[4],"frame_ms",Int(first*1000),"seek_ms",Int(resumed*1000),"stalls",stalls,"bytes_at_seek",atSeek,"bytes",loader.received,"lanes",loader.lanes.count,"cancelled",loader.cancelled,"holds",loader.holds,"peak_blocks",loader.peakBlocks)
        return
      }
    }
    print("timeout",first,seek,resumed,item.currentTime().seconds,loader.received)
    exit(2)
  }
}
