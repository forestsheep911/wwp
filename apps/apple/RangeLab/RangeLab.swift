import Foundation

// Loopback experiment only. Each lane owns its own HTTP/1.1 session.
final class LocalLane: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
  private let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.urlCache = nil
    c.httpCookieStorage = nil
    c.httpMaximumConnectionsPerHost = 1
    c.timeoutIntervalForRequest = 5
    return URLSession(configuration: c)
  }()
  func urlSession(_ session: URLSession, task: URLSessionTask,
                  willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? { nil }
  func close() { session.invalidateAndCancel() }
  func fetch(_ url: URL, _ range: Range<Int>, _ size: Int, _ tag: String?) async throws -> (Data,String) {
    var request = URLRequest(url: url)
    let span = "\(range.lowerBound)-\(range.upperBound - 1)"
    request.setValue("bytes=" + span, forHTTPHeaderField: "Range")
    request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
    request.setValue(tag, forHTTPHeaderField: "If-Range")
    let (bytes, raw) = try await session.data(for: request, delegate: self)
    guard let response = raw as? HTTPURLResponse else { throw Failure.invalid }
    if [429,529].contains(response.statusCode) { throw Failure.throttled }
    if response.statusCode == 200 { throw Failure.sequential }
    guard response.statusCode == 206, bytes.count == range.count,
          response.value(forHTTPHeaderField: "Content-Range") == "bytes \(span)/\(size)",
          let etag = response.value(forHTTPHeaderField: "ETag"),
          etag.count >= 2, etag.first == "\"", etag.last == "\"",
          tag == nil || tag == etag else { throw Failure.invalid }
    return (bytes,etag)
  }
}
private enum Failure: Error { case invalid, sequential, throttled }

#if !PLAYER_LAB && !ROLLING_LAB
@main struct RangeLab {
  static func main() async {
    let args = CommandLine.arguments
    guard args.count == 5, let port = UInt16(args[1]),
          let expected = try? Data(contentsOf: URL(fileURLWithPath: args[2])) else { exit(2) }
    let path = args[3], policy = args[4]
    let url = URL(string: "http://127.0.0.1:\(port)/\(path)/\(policy)")!
    let size = expected.count, block = 65536
    let spans = stride(from: 0, to: size, by: block).map { $0..<min(size, $0+block) }
    let clock = ContinuousClock()
    let start = clock.now
    var lanes = [LocalLane()]
    defer { for lane in lanes { lane.close() } }
    do {
      let (first,tag) = try await lanes[0].fetch(url, spans[0], size, nil)
      var output = first
      let slow = start.duration(to: clock.now) > .milliseconds(105)
      if slow && policy != "single" {
        lanes[0].close()
        lanes[0] = LocalLane()
      }
      if slow && policy == "dual" { lanes.append(LocalLane()) }
      var index = 1
      var ready = 0.0
      var solo: Duration?
      let adaptive = slow && policy == "adaptive"
      // Only advance the contiguous prefix. Never count out-of-order bytes as ready.
      while index < spans.count {
        let end = min(index + lanes.count, spans.count)
        let window = clock.now
        let base = index
        let active = lanes
        try await withThrowingTaskGroup(of: (Int,Data).self) { group in
          for i in base..<end {
            group.addTask {
              let (data,_) = try await active[i-base].fetch(url, spans[i], size, tag)
              return (i,data)
            }
          }
          var pending = [Int:Data]()
          for try await (i,bytes) in group {
            pending[i] = bytes
            while let part = pending.removeValue(forKey: index) {
              output.append(part)
              index += 1
              if ready == 0 && output.count >= 4 * block {
                ready = start.duration(to: clock.now).secondsValue
              }
            }
          }
        }
        if adaptive {
          let elapsed = window.duration(to: clock.now)
          if base == 1 && elapsed > .milliseconds(105) {
            // Replacement still slow. Compare one full pair with the new lane.
            solo = elapsed
            lanes.append(LocalLane())
          } else if base == 2, let baseline = solo {
            if elapsed >= baseline * 1.7 {
              lanes.removeLast().close()
            }
          }
        }
      }
      guard output == expected else { throw Failure.invalid }
      print(path, policy, "final_lanes", lanes.count, "prefix_ms", Int(ready*1000), "total_ms", Int(start.duration(to: clock.now).secondsValue*1000))
    } catch { print(path, policy, error); exit(1) }
  }
}
private extension Duration {
  var secondsValue: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
#endif
