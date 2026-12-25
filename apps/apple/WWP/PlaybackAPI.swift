import AVFoundation
import CryptoKit
import Foundation
import OSLog

enum PlaybackIssue: String, LocalizedError {
  case unavailable, invalidMedia, failed, expiredAddress, forbidden, throttled, serviceUnavailable
  case loadTimeout, seekTimeout, bufferTimeout, positionUnavailable

  var timeoutReason: String? {
    switch self {
    case .loadTimeout: "影片载入超时"
    case .seekTimeout: "定位播放进度超时"
    case .bufferTimeout: "影片缓冲超时"
    default: nil
    }
  }

  var errorDescription: String? {
    switch self {
    case .forbidden: "当前账号没有这部影片的观看权限。"
    case .throttled: "请求过于频繁，请稍后重试。"
    case .serviceUnavailable: "播放服务暂不可用，请稍后重试。"
    case .expiredAddress: "影片地址已过期，请稍后重试。"
    case .unavailable: "影片地址暂不可用，请稍后重试。"
    case .invalidMedia: "无法使用该播放地址。"
    case .loadTimeout, .seekTimeout, .bufferTimeout: timeoutReason.map { $0 + "，请检查网络后重试。" }
    case .positionUnavailable: "原播放位置已超出当前影片时长。返回详情可保留原进度。"
    case .failed: "播放中断，请检查网络后重试。"
    }
  }
}

// Older progress records and the sync API require this field. It never selects a media URL.
enum Route: String, Codable {
  case domestic, international
}

struct Selection: Hashable {
  let key: String
  let line: Route
}

extension Selection {
  init(key: String, history: [OnlineResume], resume: OnlineResume?) {
    let prior = history.first { $0.id == key } ?? (resume?.id == key ? resume : nil)
    self.init(key: key, line: prior?.line ?? .domestic)
  }
}

// Persist only catalog references and playback state. Never cache a grant or session.
struct OnlineResume: Codable, Identifiable, Hashable {
  let assetKey: String
  let publicId: String?
  let name: String
  let id: String
  let episode: String?
  let line: Route
  let seconds: Double
  let duration: Double

  var work: Work {
    Work(variants: nil, assetKey: assetKey, title: name, publicId: publicId,
      durationLabel: nil, summary: nil, metadata: nil)
  }

  static func namespace(_ viewer: Viewer, origin: URL) -> String? {
    guard let id = viewer.member?.id, !id.isEmpty else { return nil }
    let hash = SHA256.hash(data: Data((origin.absoluteString + "|" + id).utf8))
    return "wwp.recent." + Data(hash).base64EncodedString()
  }
}


extension Service {
  func directItem(_ key: String, viewer: Viewer, playbackSessionId: UUID? = nil, attempt: Int = 1) async throws -> AVPlayerItem {
    struct Grant: Decodable { let assetKey, downloadUrl: String; let expiresAt: String? }
    guard viewer.member?.canPlay != false else { throw PlaybackIssue.forbidden }
    struct GrantRequest: Encodable { let assetKey: String; let playbackSessionId: UUID?; let attempt: Int? }
    let input = GrantRequest(assetKey: key, playbackSessionId: playbackSessionId, attempt: playbackSessionId == nil ? nil : attempt)
    let requestId = playbackSessionId.map { "wwp-playback:" + $0.uuidString.lowercased() + ":" + String(attempt) }
    let grant: Grant = try await request("direct-download", csrf: viewer.csrfToken,
      encodedBody: JSONEncoder().encode(input), requestId: requestId)
    guard grant.assetKey == key, let url = URL(string: grant.downloadUrl),
      url.host?.isEmpty == false, url.user == nil, url.password == nil, url.fragment == nil,
      url.scheme == "https" || (origin.host == "127.0.0.1" && url.host == origin.host && url.scheme == "http")
    else { throw PlaybackIssue.invalidMedia }
    if let expiry = grant.expiresAt {
      let fractional = ISO8601DateFormatter()
      fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      guard let date = fractional.date(from: expiry) ?? ISO8601DateFormatter().date(from: expiry)
      else { throw PlaybackIssue.invalidMedia }
      guard date > Date() else { throw PlaybackIssue.expiredAddress }
    }
    return AVPlayerItem(url: url)
  }
}

struct StreamDiagnostic: Encodable {
  enum Event: String, Encodable { case loadstart, playing, stalled, error, retry, recovered }
  enum RetryKind: String, Encodable { case manual, automatic }

  let assetKey: String
  let playbackSessionId: UUID
  let attempt: Int
  let event: Event
  let retryKind: RetryKind?
  let currentTime: Double?
  let bufferedEnd: Double?
  let sourceHost: String?
  let errorCode: Int?
  let sourceErrorCode: Int?
  let failureReason: String?
  let sourceHttpStatus: Int?
  let observedBitrate: Double?
  let indicatedBitrate: Double?
  let bytesTransferred: Int64?

  @MainActor
  init(key: String, session: UUID, attempt: Int, event: Event, retryKind: RetryKind?,
       player: AVPlayer?, position: Double, failure: Error?) {
    let item = player?.currentItem
    let access = item?.accessLog()?.events.last
    let sourceError = item?.errorLog()?.events.last
    let accessURI = event == .error ? sourceError?.uri ?? access?.uri : access?.uri
    assetKey = key
    playbackSessionId = session
    self.attempt = attempt
    self.event = event
    self.retryKind = retryKind
    let time = Self.reportedTime(event, failure as? PlaybackIssue, position, player?.currentTime().seconds)
    currentTime = time
    bufferedEnd = Self.contiguousEnd(at: time, ranges: item?.loadedTimeRanges.map(\.timeRangeValue) ?? [])
    sourceHost = accessURI.flatMap { URL(string: $0)?.host } ?? (item?.asset as? AVURLAsset)?.url.host
    errorCode = (item?.error ?? player?.error ?? failure).map { ($0 as NSError).code }
    sourceErrorCode = sourceError?.errorStatusCode
    failureReason = switch failure {
    case let issue as PlaybackIssue: issue.rawValue
    case is URLError: "network"
    case let issue as ServiceError where issue == .expired: "sessionExpired"
    default: nil
    }
    sourceHttpStatus = sourceErrorCode.flatMap { (100...599).contains($0) ? $0 : nil }
    observedBitrate = Self.measurement(access?.observedBitrate)
    indicatedBitrate = Self.measurement(access?.indicatedBitrate)
    bytesTransferred = access.map(\.numberOfBytesTransferred).flatMap { $0 >= 0 ? $0 : nil }
  }

  static func reportedTime(_ event: Event, _ issue: PlaybackIssue?, _ position: Double, _ clock: Double?) -> Double? {
    let requested = measurement(position)
    let actual = measurement(clock)
    // Before a seek completes, the clock can still point at the previous scene.
    if event == .loadstart || event == .retry || event == .stalled ||
       (event == .error && (issue == .seekTimeout || issue == .loadTimeout)) {
      return requested ?? actual
    }
    return actual ?? requested
  }

  static func contiguousEnd(at position: Double?, ranges: [CMTimeRange]) -> Double? {
    guard let position = measurement(position) else { return nil }
    var end = position
    let spans = ranges.compactMap { range -> (Double, Double)? in
      guard let start = measurement(range.start.seconds),
            let stop = measurement(range.end.seconds), stop > start else { return nil }
      return (start, stop)
    }.sorted { $0.0 < $1.0 }
    for (start, stop) in spans {
      if start > end { break }
      end = max(end, stop)
    }
    return end > position ? end : nil
  }

  private static func measurement(_ value: Double?) -> Double? {
    guard let value, value.isFinite, value >= 0 else { return nil }
    return value
  }
}

private let streamDiagnosticLog = Logger(subsystem: "com.boccaro.wwp", category: "playback")

extension Service {
  func reportStreamDiagnostic(_ diagnostic: StreamDiagnostic, viewer: Viewer) async {
    struct Ack: Decodable { let ok: Bool }
    streamDiagnosticLog.info("""
      Playback \(diagnostic.playbackSessionId.uuidString, privacy: .public) attempt \(diagnostic.attempt) \(diagnostic.event.rawValue, privacy: .public) \
      at \(diagnostic.currentTime ?? -1)s, buffered to \(diagnostic.bufferedEnd ?? -1)s, \
      host \(diagnostic.sourceHost ?? "unknown", privacy: .public), HTTP \(diagnostic.sourceHttpStatus ?? 0), \
      reason \(diagnostic.failureReason ?? "none", privacy: .public), error \(diagnostic.errorCode ?? 0), \
      source error \(diagnostic.sourceErrorCode ?? 0), observed bitrate \(diagnostic.observedBitrate ?? -1)
      """)
    do {
      let _: Ack = try await request("playback-diagnostic", csrf: viewer.csrfToken,
        encodedBody: JSONEncoder().encode(diagnostic))
    } catch {
      streamDiagnosticLog.debug("Playback diagnostic delivery failed")
    }
  }
}
