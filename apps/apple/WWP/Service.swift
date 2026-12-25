import Foundation
import ImageIO

struct DeviceLimit: Error, Decodable, Identifiable {
  struct Choice: Decodable {
    let device, suffix, lastSeenAt, replaceDevice: String
  }
  let code: String
  let remaining: Int
  let devices: [Choice]
  var id: String { devices.map(\.replaceDevice).joined(separator: ";") }
}

struct Viewer: Decodable {
  struct Member: Decodable {
    let id: String
    let name: String
    let canPlay: Bool?
    var emailAccount: Bool? = nil
    var contentScopes: [String]? = nil
    var vipTypes: [String]? = nil
  }
  var confirmedIdentity: Bool {
    guard !csrfToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    if role == "admin" { return true }
    guard role == "member", let member else { return false }
    return !member.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var canBrowseExtras: Bool {
    role == "admin" || member?.contentScopes?.contains("extras") == true
  }
  var startsWithExtras: Bool {
    canBrowseExtras && member?.vipTypes == ["bl"]
  }
  // Email members may browse ordinary titles without a cinema subscription.
  // The server remains authoritative for the grant and any custom access groups.
  func canPlay(_ work: Work) -> Bool {
    guard work.metadata?.invalidAccessGroups != true else { return false }
    guard role != "admin" else { return true }
    guard member?.canPlay != false else { return false }
    guard let types = member?.vipTypes else { return true } // Legacy passcode.
    let groups = Set((work.metadata?.accessGroups ?? []).map {
      $0.precomposedStringWithCompatibilityMapping.lowercased()
        .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    })
    if !groups.isDisjoint(with: ["adult", "18+", "成人", "成人向", "成人短剧", "bl成人",
                                 "成人bl", "bl成人短剧", "成人bl短剧", "bl 成人", "成人 bl"]) {
      return types.contains("adult")
    }
    return types.contains(groups.contains("bl") ? "bl" : "cinema")
  }

  // An explicit server decision takes precedence. A cookie saved before
  // account binding was introduced needs an affirmative server flag.
  func permitsEmailRestore(boundTo id: String?) -> Bool {
    guard role == "member", let member, !member.id.isEmpty else { return false }
    if let id, id != member.id { return false }
    return member.emailAccount ?? (id != nil)
  }

  let role: String
  let member: Member?
  let csrfToken: String
}

enum LibraryChannel: String, CaseIterable {
  case recommended, extras, movie, tv, animation, children
  var title: String {
    switch self {
    case .recommended: "推荐"
    case .extras: "短剧"
    case .movie: "电影"
    case .tv: "剧集"
    case .animation: "动画"
    case .children: "少儿"
    }
  }
}

enum LibrarySort: String, CaseIterable {
  case newGood, recent, popular, topRated, doubanRank, imdbRank, rottenRank, random
  var title: String {
    switch self {
    case .newGood: "近期佳片"
    case .recent: "最近更新"
    case .popular: "热门佳片"
    case .topRated: "评价最高"
    case .doubanRank: "豆瓣评分"
    case .imdbRank: "IMDb 评分"
    case .rottenRank: "烂番茄评分"
    case .random: "随便看看"
    }
  }
}

// A missing key is valid for older public titles. Keep malformed entries
// identifiable so classification can also suppress stale cards for the same key.
@propertyWrapper
struct CatalogGroups: Decodable {
  let wrappedValue: [String]?
  let malformed: Bool

  init() {
    wrappedValue = nil
    malformed = false
  }

  init(from decoder: Decoder) throws {
    wrappedValue = try? [String](from: decoder)
    malformed = wrappedValue == nil || wrappedValue?.contains {
      $0.precomposedStringWithCompatibilityMapping.allSatisfy(\.isWhitespace)
    } == true
  }
}

private extension KeyedDecodingContainer {
  func decode(_ type: CatalogGroups.Type, forKey key: Key) throws -> CatalogGroups {
    guard contains(key) else { return CatalogGroups() }
    return try CatalogGroups(from: superDecoder(forKey: key))
  }
}

struct Work: Decodable, Identifiable {
  struct Metadata: Decodable {
    struct Display: Decodable {
      let title, year, directorLine, castLine: String?
    }
    struct Names: Decodable {
      var values: [String] = []
      init(from decoder: Decoder) throws {
        guard var rows = try? decoder.unkeyedContainer() else { return }
        while !rows.isAtEnd {
          let row = try rows.superDecoder()
          if let value = try? String(from: row) { values.append(value) }
        }
      }
    }
    struct Credits: Decodable {
      var directors: [String] = []
      var actors: [String] = []

      init(from decoder: Decoder) throws {
        struct Entry: Decodable {
          let department: String
          let name, originalName, personId: String?
          let order: Int?
        }
        // A malformed optional credit must not prevent opening a playable title.
        guard var rows = try? decoder.unkeyedContainer() else { return }
        var entries: [Entry] = []
        while !rows.isAtEnd {
          let row = try rows.superDecoder()
          if let entry = try? Entry(from: row) { entries.append(entry) }
        }
        var seen = Set<String>()
        for entry in entries.sorted(by: { ($0.order ?? .max) < ($1.order ?? .max) }) {
          guard entry.department == "acting" || entry.department == "directing",
                let name = [entry.name, entry.originalName].compactMap({ $0?.trimmingCharacters(in: .whitespacesAndNewlines) })
                  .first(where: { !$0.isEmpty && $0 != "N/A" }) else { continue }
          let id = entry.personId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          let identity = id.isEmpty ? "name:" + name : "id:" + id
          guard seen.insert(entry.department + identity).inserted else { continue }
          if entry.department == "acting" { actors.append(name) } else { directors.append(name) }
        }
      }
    }
    struct Rating: Decodable { let label, value: String }
    struct External: Decodable {
      struct OMDb: Decodable {
        let ratings: [Rating]?
        let imdbRating, metascore: String?
        let directors, actors: Names?
      }
      let omdb: OMDb?
    }
    let external: External?
    struct Poster: Decodable { let url: String }
    struct Profile: Decodable {
      struct Media: Decodable { let posters: [Poster]? }
      let media: Media?
      let kind: String?
      let display: Display?
      let genres, countries: [String]?
      let credits: Credits?
      let ratings: [Rating]?
    }
    let display: Display?
    let work: Profile?
    let year, description, posterUrl, kind, type: String?
    let posters: [Poster]?
    let genres: [String]?
    let directors, people: Names?
    let credits: Credits?
    @CatalogGroups var accessGroups: [String]?
    var invalidAccessGroups: Bool { _accessGroups.malformed }
    let catalogSection: String?
    let ratings: [Rating]?
  }
  struct Variant: Decodable, Identifiable {
    struct Chapter: Identifiable {
      let id: Int
      let title: String
      let start: Double
      var end: Double? = nil
    }

    struct ChapterList: Decodable {
      let entries: [Chapter]
      private(set) var ambiguous = Set<Int>()
      private(set) var duplicateStarts: [Double] = []
      init(from decoder: Decoder) throws {
        struct Row: Decodable {
          let episodeNumber: Int
          let title: String?
          let startSeconds: Double
        }
        struct End: Decodable { let endSeconds: Double }
        var seen = Set<Int>()
        var result = [Chapter]()
        if var rows = try? decoder.unkeyedContainer() {
          while !rows.isAtEnd {
            let element = try rows.superDecoder()
            guard let row = try? Row(from: element), row.episodeNumber > 0,
              row.startSeconds.isFinite, row.startSeconds >= 0, row.startSeconds < 1e10 else { continue }
            guard seen.insert(row.episodeNumber).inserted else {
              ambiguous.insert(row.episodeNumber)
              duplicateStarts.append(row.startSeconds)
              continue
            }
            let name = row.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let end = try? End(from: element).endSeconds
            result.append(Chapter(id: row.episodeNumber,
              title: name.isEmpty ? "第 \(row.episodeNumber) 集" : name, start: row.startSeconds, end: end))
          }
        }
        entries = result.sorted { $0.start < $1.start }
      }
    }

    func chapters(duration: Double) -> [Chapter] {
      guard duration.isFinite, duration > 0, duration < 1e10 else { return [] }
      return metadata?.chapters?.entries.filter { $0.start < duration } ?? []
    }

    struct Specs: Decodable {
      let chapters: ChapterList?
      let durationSeconds: Double?
      let resolution, edition, videoCodec, videoDynamicRange: String?
      let episodeNumber, episodeEndNumber: Int?
      let audioLanguages, subtitleLanguages: [String]?
      let noSubtitles: Bool?
      let approximateSizeGb, exactByteSize: Double?

      private static let languages = [
        "zh-Hans": "简中", "zh-Hant": "繁中", "zh-Mandarin": "普通话", "zh-Cantonese": "粤语",
        "zh-Taiwan": "台配", "en": "英语", "ja": "日语", "ko": "韩语", "es": "西班牙语",
        "hr": "克罗地亚语", "commentary": "评论音轨", "none": "无"
      ]
      private func language(_ values: [String]?) -> String? {
        let list = (values ?? []).filter { !$0.isEmpty }.map { Self.languages[$0] ?? $0 }
        return list.isEmpty ? nil : list.joined(separator: "、")
      }
      var heading: String? {
        var parts: [String] = []
        if let n = episodeNumber, n > 0 {
          if let end = episodeEndNumber, end > n { parts.append("第\(n)–\(end)集") }
          else { parts.append("第\(n)集") }
        }
        if let edition, !edition.isEmpty { parts.append(edition) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
      }
      var summary: String { summary(includingResolution: true) }

      func summary(includingResolution: Bool) -> String {
        var parts = [includingResolution ? resolution : nil, videoDynamicRange, videoCodec].compactMap { $0 }.filter { !$0.isEmpty }
        if let audio = language(audioLanguages) { parts.append("音轨 " + audio) }
        if let subtitles = noSubtitles == true ? "无" : language(subtitleLanguages) {
          parts.append("字幕 " + subtitles)
        }
        if let size = approximateSizeGb, size > 0 {
          parts.append(String(format: "约 %.2f GB", size))
        } else if let bytes = exactByteSize, bytes > 0 {
          parts.append(String(format: "%.2f GB", bytes / 1e9))
        }
        return parts.joined(separator: " · ")
      }
    }
    let assetKey, label: String
    let metadata: Specs?
    // Parse only standalone episode labels. A title, year or resolution alone is not an episode.
    private static let numberedLabel = try! NSRegularExpression(
      pattern: #"^(?:(?:(?:S([0-9]{1,2})E|([0-9]{1,2})x)|(?:Episode|Ep|E)[ ._-]*)([0-9]{1,4}))$"#,
      options: .caseInsensitive)

    private let labelNumbers: (season: Int?, episode: Int)?
    private enum CodingKeys: String, CodingKey { case assetKey, label, metadata }

    init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      assetKey = try values.decode(String.self, forKey: .assetKey)
      label = try values.decode(String.self, forKey: .label)
      metadata = try values.decodeIfPresent(Specs.self, forKey: .metadata)
      labelNumbers = Self.parseEpisodeLabel(label)
    }

    private static let seasonPrefix = try! NSRegularExpression(
      pattern: #"^第\s*([0-9]{1,2}|[一二两三四五六七八九十]{1,3})\s*季(?=\s|第|$)"#)
    private static let episodePrefix = try! NSRegularExpression(
      pattern: #"^第\s*([0-9]{1,4}|[一二两三四五六七八九十百零〇]{1,9})\s*[集话話]"#)

    private static func consumeNumber(_ pattern: NSRegularExpression, from text: inout String) -> Int? {
      guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range, in: text), let digits = Range(match.range(at: 1), in: text)
      else { return nil }
      let token = String(text[digits])
      let value: Int
      if let n = Int(token) {
        value = n
      } else {
        let words = token.replacingOccurrences(of: "两", with: "二").replacingOccurrences(of: "〇", with: "零")
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .spellOut
        guard let n = formatter.number(from: words), formatter.string(from: n) == words else { return nil }
        value = n.intValue
      }
      guard value > 0 || pattern === seasonPrefix else { return nil }
      text = String(text[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
      return value
    }

    private static func parseEpisodeLabel(_ label: String) -> (season: Int?, episode: Int)? {
      var text = label.folding(options: .widthInsensitive, locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      if text.hasPrefix("第") {
        let season = consumeNumber(seasonPrefix, from: &text)
        guard let episode = consumeNumber(episodePrefix, from: &text), text.isEmpty else { return nil }
        return (season, episode)
      }
      guard let match = numberedLabel.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
      else { return nil }
      func number(_ index: Int) -> Int? {
        Range(match.range(at: index), in: text).flatMap { Int(text[$0]) }
      }
      guard let episode = number(3), episode > 0 else { return nil }
      return (number(1) ?? number(2), episode)
    }

    var seriesNumber: Int? { metadata?.episodeNumber ?? labelNumbers?.episode }
    var seriesSeason: Int? { labelNumbers?.season }

    var heading: String {
      guard let heading = metadata?.heading else { return label }
      guard let season = seriesSeason else { return heading }
      return "第\(season)季 · " + heading
    }
    var summary: String { metadata?.summary ?? "" }

    var episodeSpan: ClosedRange<Int>? {
      guard let start = seriesNumber, start > 0 else { return nil }
      let end = metadata?.episodeEndNumber ?? start
      return end >= start ? start...end : nil
    }

    func sameEpisodes(as other: Variant) -> Bool {
      guard let span = episodeSpan else { return false }
      return span == other.episodeSpan && seriesSeason == other.seriesSeason
    }

    var mergedEpisodes: [Chapter] {
      guard let first = metadata?.episodeNumber, first > 0,
            let last = metadata?.episodeEndNumber, last > first,
            let duration = metadata?.durationSeconds else { return [] }
      let rows = chapters(duration: duration)
      let counts = Dictionary(grouping: rows, by: \.start)
      return rows.filter {
        (first...last).contains($0.id) && counts[$0.start]?.count == 1
          && metadata?.chapters?.ambiguous.contains($0.id) == false
      }
    }

    var mergedFirst: Chapter? {
      guard let first = mergedEpisodes.first, first.id == metadata?.episodeNumber,
            metadata?.chapters?.entries.first?.id == first.id else { return nil }
      return first
    }

    func mergedContinuation(seconds: Double?, duration: Double?) -> Double? {
      guard let number = metadata?.episodeNumber, number > 0,
            let end = metadata?.episodeEndNumber, end > number else { return nil }
      // Without chapter timing a file-level resume could skip the whole first episode.
      guard let first = mergedFirst else { return 0 }
      guard let seconds, let duration, seconds > first.start, seconds < duration,
            seconds < (metadata?.durationSeconds ?? 0),
            let second = metadata?.chapters?.entries.dropFirst().first,
            second.id - first.id == 1, mergedEpisodes.dropFirst().first?.id == second.id, seconds < second.start,
            seconds < (first.end ?? second.start) else { return first.start }
      return seconds
    }

    private static func isUHD(_ value: String) -> Bool {
      ["4k", "2160", "2160p"].contains(value.lowercased())
    }

    // Keep the supplied label in the UI and normalize only for comparison.
    var resolutionKey: String? {
      guard let value = metadata?.resolution?.trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: .widthInsensitive, locale: nil).lowercased(), !value.isEmpty else { return nil }
      return Self.isUHD(value) ? "2160p" : value
    }

    private static let seasonQuery = try! NSRegularExpression(
      pattern: #"^(?:S([0-9]{1,2})(?:\s*E([0-9]{1,4}))?|([0-9]{1,2})x([0-9]{1,4}))(?=\s|第|$)"#,
      options: .caseInsensitive)

    static func matchingIndices(_ versions: [Variant], query: String) -> [Int] {
      var text = query.folding(options: .widthInsensitive, locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      var season: Int?
      var episode: Int?
      if let match = seasonQuery.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
         let prefix = Range(match.range, in: text) {
        func number(_ index: Int) -> Int? {
          Range(match.range(at: index), in: text).flatMap { Int(text[$0]) }
        }
        season = number(1) ?? number(3)
        episode = number(2) ?? number(4)
        text = String(text[prefix.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if season == nil { season = consumeNumber(seasonPrefix, from: &text) }
      if episode == nil { episode = consumeNumber(episodePrefix, from: &text) }
      // Older entries may have only a display label such as 第二集.
      let labelPattern = episode.map { number in
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.numberStyle = .spellOut
        let words = formatter.string(from: NSNumber(value: number)) ?? String(number)
        return #"第\s*(?:0*"# + String(number) + "|" + NSRegularExpression.escapedPattern(for: words) + #")\s*集"#
      }
      let terms = text.split(whereSeparator: \.isWhitespace).map(String.init)
      return versions.indices.filter { index in
        let version = versions[index]
        if let season, version.seriesSeason != season { return false }
        if let episode, let labelPattern {
          if let first = version.seriesNumber, first > 0 {
            guard episode >= first, episode <= max(first, version.metadata?.episodeEndNumber ?? first) else { return false }
          } else {
            let label = version.label.folding(options: .widthInsensitive, locale: nil)
            guard label.range(of: labelPattern, options: .regularExpression) != nil else { return false }
          }
        }
        let fields = [version.heading, version.label, version.summary]
        return terms.allSatisfy { term in
          if term.hasPrefix("#") { return term.dropFirst().allSatisfy(\.isNumber) && Int(term.dropFirst()) == index + 1 }
          if isUHD(term), version.resolutionKey == "2160p" { return true }
          return fields.contains { $0.localizedStandardContains(term) }
        }
      }
    }
    var id: String { assetKey }
  }
  let variants: [Variant]?
  let assetKey, title: String
  let publicId, durationLabel, summary: String?
  let metadata: Metadata?
  var id: String { assetKey }
  var display: Metadata.Display? { metadata?.display ?? metadata?.work?.display }
  var name: String { display?.title ?? title }
  var info: String {
    [
      display?.year ?? metadata?.year,
      (metadata?.genres ?? metadata?.work?.genres)?.joined(separator: " / "), durationLabel,
    ]
    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
  }
  private var candidates: [Metadata.Rating] {
    let omdb = metadata?.external?.omdb
    var values = (metadata?.ratings ?? []) + (omdb?.ratings ?? [])
    if let value = omdb?.imdbRating { values.append(.init(label: "IMDb", value: value)) }
    if let value = omdb?.metascore { values.append(.init(label: "Metacritic", value: value)) }
    return values.filter { !$0.label.isEmpty && !$0.value.isEmpty && $0.value != "N/A" }
  }

  // Keep source order and weighting in sync with web/src/cinema/composite-rating.ts.
  private static let sources: [(String, Double)] = [
    ("douban|豆瓣", 13), ("imdb", 27), ("^rt$|rotten|tomato|tomatometer|烂番茄|爛番茄", 25),
    (#"^meta$|metacritic|meta\s*critic|metascore|metamatrix|metamatrices"#, 35)
  ]
  private var matched: [(Metadata.Rating, Double)] {
    let values = candidates
    return Self.sources.compactMap { pattern, weight in
      guard let rating = values.first(where: {
        $0.label.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
      }) else { return nil }
      return (rating, weight)
    }
  }
  var score: Int? {
    var total = 0.0, weights = 0.0
    for (rating, weight) in matched {
      guard let range = rating.value.range(of: #"[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression),
        let number = Double(rating.value[range]), number.isFinite, number > 0 else { continue }
      let tenPoint = weight == 13 || weight == 27
      total += min(100, tenPoint && number <= 10 ? number * 10 : number) * weight
      weights += weight
    }
    return weights > 0 ? Int((total / weights).rounded()) : nil
  }
  var ratings: String {
    let chosen = matched.map(\.0)
    let fallback = (metadata?.work?.ratings ?? []).filter { !$0.value.isEmpty && $0.value != "N/A" }
    return (chosen.isEmpty ? (candidates.isEmpty ? fallback : candidates) : chosen)
      .prefix(4).map { $0.label + " " + $0.value }.joined(separator: "   ·   ")
  }
  private func creditNames(_ field: KeyPath<Metadata.Display, String?>, fallback: [String]?...) -> [String] {
    func cleaned(_ names: [String]) -> [String] {
      names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty && $0 != "N/A" }
    }
    // Match the catalog's credit sync separators. An array already has name boundaries.
    for display in [metadata?.work?.display, metadata?.display] {
      guard let line = display?[keyPath: field], line.trimmingCharacters(in: .whitespacesAndNewlines) != "N/A" else { continue }
      let names = cleaned(line.components(separatedBy: CharacterSet(charactersIn: "/、|")))
      if !names.isEmpty { return names }
    }
    for source in fallback {
      let names = cleaned(source ?? [])
      if !names.isEmpty { return names }
    }
    return []
  }
  var directors: [String] {
    creditNames(\.directorLine, fallback: metadata?.directors?.values, metadata?.work?.credits?.directors,
                metadata?.credits?.directors, metadata?.external?.omdb?.directors?.values)
  }
  var cast: [String] {
    creditNames(\.castLine, fallback: metadata?.people?.values, metadata?.work?.credits?.actors,
                metadata?.credits?.actors, metadata?.external?.omdb?.actors?.values)
  }
  struct ShortEpisode: Identifiable {
    let key: String
    let number: Int?
    let title: String
    let start: Double
    var end: Double? = nil
    var id: String { key + "#" + String(number ?? 0) }
    static func range(_ label: String) -> ClosedRange<Int>? {
      let text = label.folding(options: .widthInsensitive, locale: nil)
      if text.range(of: #"番外|花絮|特辑|特輯|\b(?:extra|special)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return nil }
      guard let regex = try? NSRegularExpression(pattern: #"第\s*([0-9]{1,4})\s*[-~–—至到]\s*([0-9]{1,4})\s*[集话話]"#),
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let a = Range(match.range(at: 1), in: text), let b = Range(match.range(at: 2), in: text),
            let start = Int(text[a]), let end = Int(text[b]), start > 0, end >= start else { return nil }
      return start...end
    }
    static func matching(_ query: String, in episodes: [Self]) -> [Self] {
      let input = query.folding(options: .widthInsensitive, locale: nil)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !input.isEmpty else { return episodes }
      let normalized = input.replacingOccurrences(of: #"^(?:第\s*|#\s*)?([0-9]+)\s*集"#,
        with: "$1 ", options: .regularExpression)
        .replacingOccurrences(of: #"^(?:第|#)\s*(?=[0-9])"#, with: "", options: .regularExpression)
      var terms = normalized.split(whereSeparator: { $0.isWhitespace || $0 == "·" })
      let number = terms.first.flatMap { Int($0) }
      if number != nil { terms.removeFirst() }
      return episodes.filter { episode in
        if let number, episode.number != number, !(Self.range(episode.title)?.contains(number) ?? false) { return false }
        return terms.allSatisfy { episode.title.localizedStandardContains(String($0)) }
      }
    }

    var label: String {
      if let range = Self.range(title), range.lowerBound == number, range.upperBound > range.lowerBound { return title }
      guard let number else { return title }
      let prefix = "第 \(number) 集"
      return title.isEmpty || title == prefix ? prefix : prefix + " · " + title
    }
  }

  func shortEpisode(at seconds: Double, in key: String) -> ShortEpisode? {
    guard metadata?.catalogSection == "extras",
      let video = variants?.first(where: { $0.id == key }) else { return nil }
    let entries = video.metadata?.chapters?.entries ?? []
    let duration = video.metadata?.durationSeconds ?? 0
    if let chapter = entries.last(where: { $0.start <= seconds && (duration <= 0 || $0.start < duration) })
      ?? entries.first(where: { duration <= 0 || $0.start < duration }) {
      #if os(iOS)
      if Self.pastEpisodeEnd(start: chapter.start, end: chapter.end, at: seconds) { return nil }
      #endif
      return ShortEpisode(key: key, number: chapter.id, title: chapter.title, start: chapter.start, end: chapter.end)
    }
    let range = ShortEpisode.range(video.label)
    guard let number = video.metadata?.episodeNumber ?? range?.lowerBound, number > 0 else { return nil }
    return ShortEpisode(key: key, number: number, title: range?.lowerBound == number ? video.label : "", start: 0)
  }

  #if !os(tvOS)
  // AVPlayer.jumpToTime uses 600 ticks per second. Never round into the previous episode.
  static func rewindFloor(start: Double?, at current: Double) -> Double {
    guard let start, start.isFinite, start > 0, start <= current else { return 0 }
    let tick = (start * 600).rounded(.down)
    return min(current, (tick / 600 < start ? tick + 1 : tick) / 600)
  }

  func rewindTarget(in key: String, at seconds: Double, duration: Double) -> Double {
    let start: Double?
    if metadata?.catalogSection == "extras" {
      // Display progress stops at an explicit end. During gaps only the start is authoritative.
      start = variants?.first(where: { $0.id == key })?.chapters(duration: duration)
        .last(where: { $0.start <= seconds })?.start
    } else {
      let known = mergedTimeline(in: key, duration: duration).last(where: { $0.start <= seconds })?.start
      #if os(iOS)
      start = known ?? displayChapters(in: key, duration: duration)?.progress(at: seconds)?.episode.start
      #else
      start = known
      #endif
    }
    return max(seconds - 10, Self.rewindFloor(start: start, at: seconds))
  }

  struct MergedProgress {
    let episode: ShortEpisode
    let time: (elapsed: Double, duration: Double)
  }

  #if os(iOS)
  // Display valid chapters independently. Navigation still requires its own continuity checks.
  struct DisplayChapters {
    let key: String
    let duration: Double
    let rows: [Variant.Chapter]
    let valid: Set<Int>
    let duplicateStarts: [Double]

    func progress(at seconds: Double) -> MergedProgress? {
      guard seconds.isFinite, seconds >= 0, seconds < duration,
            let row = rows.last(where: { $0.start <= seconds }), valid.contains(row.id),
            let time = Work.chapterProgress(rows, at: seconds, duration: duration) else { return nil }
      let boundary = duplicateStarts.filter { $0 >= row.start }.min() ?? duration
      let length = min(time.duration, boundary - row.start)
      guard seconds - row.start < length else { return nil }
      return MergedProgress(episode: ShortEpisode(key: key, number: row.id, title: row.title, start: row.start),
        time: (seconds - row.start, length))
    }
  }

  func displayChapters(in key: String, duration: Double?) -> DisplayChapters? {
    guard episodic, metadata?.catalogSection != "extras",
          let file = variants?.first(where: { $0.id == key }),
          let total = duration ?? file.metadata?.durationSeconds, total.isFinite, total > 0,
          let chapters = file.metadata?.chapters else { return nil }
    let valid = Set(file.mergedEpisodes.map(\.id))
    guard !valid.isEmpty else { return nil }
    return DisplayChapters(key: key, duration: total, rows: file.chapters(duration: total),
      valid: valid, duplicateStarts: chapters.duplicateStarts)
  }
  #endif

  func mergedProgress(in key: String, at seconds: Double, duration: Double) -> MergedProgress? {
    guard seconds.isFinite, seconds >= 0, seconds < duration,
          let episode = mergedTimeline(in: key, duration: duration).last(where: { $0.start <= seconds }),
          let video = variants?.first(where: { $0.id == key }),
          let time = Self.chapterProgress(video.chapters(duration: duration), at: seconds, duration: duration),
          seconds - episode.start < time.duration else { return nil }
    return MergedProgress(episode: episode, time: time)
  }

  func shortProgress(in key: String, at seconds: Double, duration: Double) -> (elapsed: Double, duration: Double)? {
    guard metadata?.catalogSection == "extras", duration.isFinite, duration > 0,
      let video = variants?.first(where: { $0.id == key }) else { return nil }
    return Self.chapterProgress(video.chapters(duration: duration), at: seconds, duration: duration)
  }

  static func pastEpisodeEnd(start: Double, end: Double?, at position: Double) -> Bool {
    guard let end, end.isFinite, end > start else { return false }
    return position >= end
  }

  static func chapterProgress(_ chapters: [Variant.Chapter], at seconds: Double, duration: Double) -> (elapsed: Double, duration: Double)? {
    guard let part = chapters.last(where: { $0.start <= seconds }) ?? chapters.first else { return nil }
    #if os(iOS)
    if pastEpisodeEnd(start: part.start, end: part.end, at: seconds) { return nil }
    #endif
    let next = chapters.first(where: { $0.start > part.start })?.start ?? duration
    let end = part.end.flatMap { $0.isFinite && $0 > part.start ? min($0, next) : nil } ?? next
    let length = end - part.start
    return (min(max(0, seconds - part.start), length), length)
  }
  #endif

  static func adjacentShort(in rows: [ShortEpisode], key: String, at position: Double, forward: Bool) -> ShortEpisode? {
    let current = rows.indices.filter { rows[$0].key == key && rows[$0].start <= position }
      .max { rows[$0].start < rows[$1].start }
      ?? rows.indices.filter { rows[$0].key == key }.min { rows[$0].start < rows[$1].start }
    guard let current else { return nil }
    let step = forward ? 1 : -1
    var index = current + step
    while rows.indices.contains(index) {
      let row = rows[index]
      if row.number == nil || row.number != rows[current].number {
        if row.key != key || (forward ? row.start > position : row.start < rows[current].start) { return row }
      }
      index += step
    }
    return nil
  }

  var shortEpisodes: [ShortEpisode] {
    guard metadata?.catalogSection == "extras" else { return [] }
    var rows = [ShortEpisode]()
    for video in variants ?? [] where !video.id.isEmpty {
      let duration = video.metadata?.durationSeconds ?? 0
      let chapters = duration > 0 ? video.chapters(duration: duration) : video.metadata?.chapters?.entries ?? []
      if chapters.isEmpty {
        let range = ShortEpisode.range(video.label)
        let number = video.metadata?.episodeNumber.flatMap { $0 > 0 ? $0 : nil } ?? range?.lowerBound
        rows.append(ShortEpisode(key: video.id, number: number, title: number == nil || range?.lowerBound == number ? video.label : "", start: 0))
      } else {
        for chapter in chapters {
          rows.append(ShortEpisode(key: video.id, number: chapter.id, title: chapter.title, start: chapter.start, end: chapter.end))
        }
      }
    }
    return rows.sorted { ($0.number ?? .max) < ($1.number ?? .max) }
  }

  var episodic: Bool {
    let kind = metadata?.work?.kind ?? metadata?.kind ?? ""
    let type = metadata?.type ?? ""
    return ["series", "season", "episode"].contains(kind)
      || ["tv", "series", "season", "电视", "剧集", "影集"].contains {
        type.localizedCaseInsensitiveContains($0)
      }
  }

  // Count the union of episode ranges without allocating a row for each number.
  var catalogEpisodeCount: Int? {
    guard episodic, metadata?.catalogSection != "extras", let variants, !variants.isEmpty else { return nil }
    var total = 0
    let seasons = Dictionary(grouping: variants, by: \.seriesSeason)
    guard seasons.count == 1 || seasons[nil] == nil else { return nil }
    for files in seasons.values {
      let spans = files.compactMap(\.episodeSpan)
      guard spans.count == files.count else { return nil }
      var last = 0
      for span in spans.sorted(by: { $0.lowerBound < $1.lowerBound }) where span.upperBound > last {
        let added = span.upperBound - max(last, span.lowerBound - 1)
        guard total <= Int.max - added else { return nil }
        total += added
        last = span.upperBound
      }
    }
    return total
  }

  func seriesSummary(at index: Int) -> String {
    guard let variants, variants.indices.contains(index) else { return "选集" }
    let selected = variants[index]
    let copies = variants.indices.filter { selected.sameEpisodes(as: variants[$0]) }
    let count = catalogEpisodeCount.map { "已收录 \($0) 集" } ?? "\(variants.count) 个文件"
    guard copies.count > 1, let rank = copies.firstIndex(of: index) else { return "选集 · " + count }
    return count + " · 版本 \(rank + 1)/\(copies.count)"
  }

  var isMovie: Bool {
    metadata?.catalogSection != "extras" && !episodic && (metadata?.work?.kind ?? metadata?.kind) == "movie"
  }

  // Only transfer the clock between matching cuts. A merged
  // file may have different chapter offsets even when its total length matches.
  func alternateStart(from key: String, to target: String, at seconds: Double) -> Double? {
    guard metadata?.catalogSection != "extras", key != target,
          seconds.isFinite, seconds >= 0,
          let source = variants?.first(where: { $0.id == key }),
          let destination = variants?.first(where: { $0.id == target }),
          source.metadata?.edition == destination.metadata?.edition,
          let original = source.metadata?.durationSeconds, let other = destination.metadata?.durationSeconds,
          original.isFinite, other.isFinite, abs(original - other) <= 1,
          seconds < min(original, other) else { return nil }
    if isMovie {
      guard source.seriesNumber == nil, destination.seriesNumber == nil,
            source.metadata?.edition?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return nil }
    } else {
      guard episodic, let span = source.episodeSpan, span.lowerBound == span.upperBound,
            source.sameEpisodes(as: destination) else { return nil }
    }
    return seconds
  }

  func seriesNeighbor(of key: String, forward: Bool) -> Variant? {
    let delta = forward ? 1 : -1
    guard episodic, metadata?.catalogSection != "extras", let variants,
          let index = variants.firstIndex(where: { $0.id == key }),
          let start = variants[index].seriesNumber, start > 0 else {
      return adjacent(to: key, offset: delta)
    }
    let current = variants[index]
    let currentResolution = current.resolutionKey
    func score(_ candidate: Variant) -> Int {
      let source = current.metadata
      let target = candidate.metadata
      let edition = source?.edition?.isEmpty == false && source?.edition == target?.edition
      let audio = source?.audioLanguages?.isEmpty == false && source?.audioLanguages == target?.audioLanguages
      let resolution = currentResolution != nil && currentResolution == candidate.resolutionKey
      return (edition ? 4 : 0) + (audio ? 2 : 0) + (resolution ? 1 : 0)
    }
    // Catalog files can be grouped by quality instead of episode. Preserve the
    // original picker order and only compare disjoint spans within one season.
    // A bonus file without a number must not disable season boundaries.
    let hasSeasons = variants.contains { $0.seriesSeason != nil }
    if let span = current.episodeSpan, hasSeasons || variants.allSatisfy({ $0.episodeSpan != nil }) {
      var best: Variant?
      var distance = Int.max
      for file in variants where file.seriesSeason == current.seriesSeason {
        guard let other = file.episodeSpan else { continue }
        let gap = forward ? other.lowerBound - span.upperBound : span.lowerBound - other.upperBound
        guard gap > 0, gap <= distance else { continue }
        if gap == distance, let best, score(file) <= score(best) { continue }
        best = file
        distance = gap
      }
      return best
    }
    // Unnumbered specials keep their original position among adjacent copies.
    var i = index + delta
    while variants.indices.contains(i), current.sameEpisodes(as: variants[i]) { i += delta }
    guard variants.indices.contains(i) else { return nil }
    let first = variants[i]
    var best = first
    i += delta
    while variants.indices.contains(i), first.sameEpisodes(as: variants[i]) {
      if score(variants[i]) > score(best) { best = variants[i] }
      i += delta
    }
    return best
  }

  enum EpisodeGap {
    case missingChapter(Int)
    case numbering(ClosedRange<Int>)
    case missingSeason
    case inconsistent

    var reason: String {
      switch self {
      case .missingChapter(let number): return "当前片源缺少第 \(number) 集"
      case .numbering(let range):
        return range.lowerBound == range.upperBound ? "目录中缺少第 \(range.lowerBound) 集"
          : "目录中缺少第 \(range.lowerBound) 至 \(range.upperBound) 集"
      case .missingSeason: return "季号信息不完整，无法确认下一集"
      case .inconsistent: return "集号不连续"
      }
    }
  }

  func episodeGap(after key: String, measured: [String: Double] = [:]) -> EpisodeGap? {
    guard episodic, metadata?.catalogSection != "extras",
          let current = variants?.first(where: { $0.id == key }),
          let start = current.seriesNumber, start > 0 else { return nil }
    guard let next = seriesNeighbor(of: key, forward: true) else {
      // Catalog order can explain a stopped transition, but cannot establish a shared season.
      guard let adjacent = adjacent(to: key, offset: 1), adjacent.seriesNumber != nil,
            (current.seriesSeason == nil) != (adjacent.seriesSeason == nil) else { return nil }
      return .missingSeason
    }
    guard let following = next.seriesNumber, following > 0 else { return nil }
    let end = current.metadata?.episodeEndNumber ?? start
    if let duration = measured[key], current.mergedEpisodes.contains(where: { $0.id == end && $0.start >= duration }) {
      return .missingChapter(end)
    }
    if let duration = measured[next.id], let first = next.mergedFirst, first.start >= duration {
      return .missingChapter(first.id)
    }
    guard end >= start, following > end else { return .inconsistent }
    return following - end > 1 ? .numbering((end + 1)...(following - 1)) : nil
  }

  func hasEpisodeGap(after key: String, measured: [String: Double] = [:]) -> Bool {
    episodeGap(after: key, measured: measured) != nil
  }

  func nextSeriesFile(after key: String, measured: [String: Double] = [:]) -> Variant? {
    guard episodic, let next = seriesNeighbor(of: key, forward: true),
          !next.id.isEmpty, next.id != key, !hasEpisodeGap(after: key, measured: measured) else { return nil }
    if let first = next.metadata?.episodeNumber, first > 0,
       let end = next.metadata?.episodeEndNumber, end > first {
      if next.metadata?.chapters?.entries.isEmpty == false && next.mergedFirst == nil { return nil }
    }
    return next
  }

  func previousSeriesEpisode(before version: Variant, measured: [String: Double] = [:]) -> ShortEpisode? {
    guard episodic, metadata?.catalogSection != "extras",
          let number = version.seriesNumber, number > 1,
          let previous = seriesNeighbor(of: version.id, forward: false),
          previous.id != version.id, !previous.id.isEmpty,
          let first = previous.seriesNumber, first > 0, !hasEpisodeGap(after: previous.id, measured: measured) else { return nil }
    let end = previous.metadata?.episodeEndNumber ?? first
    guard end == number - 1, first <= end else { return nil }
    if first == end {
      return ShortEpisode(key: previous.id, number: end, title: "", start: 0)
    }
    guard let last = previous.mergedEpisodes.last, last.id == end,
          let duration = previous.metadata?.durationSeconds,
          previous.chapters(duration: duration).last?.id == end else { return nil }
    return ShortEpisode(key: previous.id, number: end, title: "", start: last.start)
  }

  func mergedTimeline(in key: String, duration: Double) -> [ShortEpisode] {
    guard episodic, metadata?.catalogSection != "extras",
          let version = variants?.first(where: { $0.id == key }),
          let span = version.episodeSpan, span.upperBound > span.lowerBound,
          duration.isFinite, duration > 0 else { return [] }
    let rows = version.mergedEpisodes
    guard rows.count == span.upperBound - span.lowerBound + 1,
          rows.count == version.chapters(duration: duration).count,
          rows.enumerated().allSatisfy({ index, row in
            row.id == span.lowerBound + index && row.start < duration
          }) else { return [] }
    return rows.map { ShortEpisode(key: key, number: $0.id, title: $0.title, start: $0.start, end: $0.end) }
  }

  struct MergedNavigation {
    let current: Int?
    var previous: ShortEpisode?
    var next: ShortEpisode?
  }

  func mergedNavigation(for version: Variant, at seconds: Double, duration: Double, measured: [String: Double] = [:]) -> MergedNavigation? {
    guard episodic, metadata?.catalogSection != "extras",
          let first = version.metadata?.episodeNumber, first > 0,
          let last = version.metadata?.episodeEndNumber, last > first,
          let entries = version.metadata?.chapters?.entries, !entries.isEmpty else { return nil }
    let valid = version.mergedEpisodes.filter { $0.start < duration }
    guard let index = entries.lastIndex(where: { $0.start <= seconds }),
          valid.contains(where: { $0.id == entries[index].id }) else {
      return MergedNavigation(current: nil)
    }
    let number = entries[index].id
    func step(_ delta: Int) -> ShortEpisode? {
      let target: Variant
      let row: Variant.Chapter
      if delta < 0 && number == first { return previousSeriesEpisode(before: version, measured: measured) }
      if delta > 0 && number == last {
        guard let other = nextSeriesFile(after: version.id, measured: measured), !other.id.isEmpty,
              other.id != version.id else { return nil }
        target = other
        if let boundary = other.mergedFirst {
          row = boundary
        } else {
          guard let single = other.seriesNumber,
                (other.metadata?.episodeEndNumber ?? single) == single,
                single > 0, single - number == delta else { return nil }
          return ShortEpisode(key: other.id, number: single, title: "", start: 0)
        }
      } else {
        guard entries.indices.contains(index + delta),
              let neighbor = valid.first(where: { $0.id == entries[index + delta].id }) else { return nil }
        target = version
        row = neighbor
      }
      guard row.id - number == delta else { return nil }
      return ShortEpisode(key: target.id, number: row.id, title: "", start: row.start)
    }
    return MergedNavigation(current: number, previous: step(-1), next: step(1))
  }

  func adjacent(to key: String, offset: Int) -> Variant? {
    guard let variants, let index = variants.firstIndex(where: { $0.id == key }),
      variants.indices.contains(index + offset) else { return nil }
    return variants[index + offset]
  }

  var posters: [String] {
    if let values = metadata?.posters ?? metadata?.work?.media?.posters { return values.map(\.url) }
    return [metadata?.posterUrl].compactMap { $0 }
  }
}

struct Page: Decodable {
  let results: [Work]
  let hasMore, reset: Bool?
  let nextOffset: Int?
  let catalogRevision: String?
}

enum LoginIssue: LocalizedError {
  case credentials, invalidEmailInput, throttled, unconfirmed, accountMismatch

  var errorDescription: String? {
    switch self {
    case .credentials: "邮箱或密码不正确，请重新输入。"
    case .invalidEmailInput: "请检查邮箱格式，密码应为 12 至 128 个字符。"
    case .throttled: "登录请求过于频繁，请稍后再试。"
    case .unconfirmed: "站点未能确认登录状态，请重新登录。"
    case .accountMismatch: "无法确认邮箱账号，请重新登录。"
    }
  }
}

enum ServiceError: LocalizedError {
  case expired, rejected, missing, unavailable, invalid, conflict, detailDenied, detailMismatch
  var errorDescription: String? {
    switch self {
    case .conflict: "片单已在其他设备更新，请核对后重新选择。"
    case .expired: "登录已过期，请重新登录。"
    case .detailMismatch: "影片详情与所选片目不符，请重试。"
    case .detailDenied: "当前账号暂时无法访问这部影片。"
    case .rejected: "请求未获允许，请检查账号或权限。"
    case .missing: "该片目已下架或不可访问。"
    case .unavailable: "暂时无法连接影视库，请稍后重试。"
    case .invalid: "无法识别服务器返回的数据。"
    }
  }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

enum LibrarySite: String, CaseIterable {
  case home = "家庭站"
  case cloud = "云端站"

  static var initial: LibrarySite {
    #if os(iOS) || os(macOS)
    .cloud
    #else
    .home
    #endif
  }

  var origin: URL {
    switch self {
    case .home: URL(string: "https://www888eee.synology.me:38443")!
    case .cloud: URL(string: "https://gentle-rock-049daed00.7.azurestaticapps.net")!
    }
  }
}

final class Service {
  @MainActor private(set) var sessionEndMessage: String?
  private static let model: String? = {
    #if os(macOS)
    let field = "hw.model"
    #else
    let field = "hw.machine"
    #endif
    var length = 0
    guard sysctlbyname(field, nil, &length, nil, 0) == 0, length > 1, length <= 49 else { return nil }
    var bytes = [CChar](repeating: 0, count: length)
    guard sysctlbyname(field, &bytes, &length, nil, 0) == 0 else { return nil }
    return String(cString: bytes)
  }()

  private static let deviceHeader: String = {
    #if os(iOS)
    let platform = "ios"
    #elseif os(tvOS)
    let platform = "tvos"
    #else
    let platform = "macos"
    #endif
    let key = "wwp.installation.v1"
    let defaults = UserDefaults.standard
    let id = defaults.string(forKey: key).flatMap { UUID(uuidString: $0) } ?? UUID()
    defaults.set(id.uuidString, forKey: key)
    return platform + ":" + id.uuidString
  }()


  #if !os(tvOS)
  @MainActor private var playbackHold: (until: ContinuousClock.Instant, issue: PlaybackIssue)?

  @MainActor var playbackDelayIssue: PlaybackIssue? {
    guard let hold = playbackHold, hold.until > .now else { return nil }
    return hold.issue
  }

  @MainActor var playbackDelay: Int {
    guard let hold = playbackHold, hold.until > .now else { return 0 }
    return Int(ContinuousClock.now.duration(to: hold.until).components.seconds) + 1
  }

  @MainActor private func checkPlaybackDelay() throws {
    if let issue = playbackDelayIssue { throw issue }
  }

  #endif
  #if os(iOS)
  struct CatalogHold: LocalizedError {
    let until: ContinuousClock.Instant
    let errorDescription: String?
  }
  @MainActor private var catalogHolds: [String: CatalogHold] = [:]

  @MainActor func catalogDeadline(search: Bool) -> ContinuousClock.Instant? {
    catalogHolds[search ? "search" : "browse-assets"]?.until
  }

  @MainActor private func checkCatalogDelay(_ path: String) throws {
    if let hold = catalogHolds[path], hold.until > .now { throw hold }
  }

  @MainActor private func deferCatalog(_ path: String, status: Int, until: ContinuousClock.Instant?) throws {
    let unavailable = path == "member/progress" ? "站点进度暂不可用，请稍后重试。" : "片库服务暂不可用，请稍后重试。"
    let message = status == 429 ? "请求过于频繁，请稍后重试。" : unavailable
    catalogHolds = catalogHolds.filter { $0.value.until > .now }
    if let until, until > (catalogHolds[path]?.until ?? .now) {
      catalogHolds[path] = CatalogHold(until: until, errorDescription: message)
    }
    try checkCatalogDelay(path)
    throw CatalogHold(until: .now, errorDescription: message)
  }

  #endif
  #if !os(tvOS)
  @MainActor private(set) var loginDeadline: ContinuousClock.Instant?

  private static func retryDeadline(_ response: HTTPURLResponse) -> ContinuousClock.Instant? {
    guard let header = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
    let value = header.trimmingCharacters(in: .whitespaces)
    let delay: TimeInterval
    if let seconds = UInt32(value) {
      delay = Double(seconds)
    } else {
      let format = DateFormatter()
      format.locale = Locale(identifier: "en_US_POSIX")
      format.timeZone = TimeZone(secondsFromGMT: 0)
      format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
      guard let date = format.date(from: value) else { return nil }
      // Both dates come from the same server clock. Count only elapsed time locally.
      let reference = response.value(forHTTPHeaderField: "Date").flatMap { format.date(from: $0) } ?? Date()
      delay = date.timeIntervalSince(reference)
    }
    guard delay > 0 else { return nil }
    return ContinuousClock.now.advanced(by: .seconds(delay))
  }

  @MainActor private func deferPlayback(until: ContinuousClock.Instant, issue: PlaybackIssue) {
    if let hold = playbackHold, hold.until >= until { return }
    playbackHold = (until, issue)
  }
  #endif

  private let covers = PosterCache()
  let origin: URL
  private let session: URLSession

  init(site: LibrarySite = .initial) {
    #if (DEBUG && targetEnvironment(simulator)) || WWP_LOCAL_TESTS
      if let value = ProcessInfo.processInfo.environment["WWP_FIXTURE_PORT"],
        let port = UInt16(value)
      {
        origin = URL(string: "http://127.0.0.1:\(port)")!
      } else {
        origin = site.origin
      }
    #else
      origin = site.origin
    #endif
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20
    config.urlCache = nil
    config.httpMaximumConnectionsPerHost = 3
    session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
  }
  deinit { session.invalidateAndCancel() }

  func request<T: Decodable>(
    _ path: String, query: [String: String] = [:],
    body: [String: String]? = nil, csrf: String? = nil, deleting: Bool = false,
    encodedBody: Data? = nil, requestId: String? = nil, retryConfirmation: Bool = false
  ) async throws -> T {
    #if os(iOS)
    let progressRead = path == "member/progress" && body == nil && encodedBody == nil && !deleting
    let catalog = progressRead || path == "search" || path == "browse-assets" || path.hasPrefix("library-assets/")
    if catalog { try await checkCatalogDelay(path) }
    #endif
    var components = URLComponents(url: origin, resolvingAgainstBaseURL: false)!
    components.percentEncodedPath = "/api/" + path
    if !query.isEmpty {
      components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
      components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
        of: "+", with: "%2B")
    }
    guard let url = components.url else { throw ServiceError.invalid }
    var req = URLRequest(url: url)
    req.setValue(requestId, forHTTPHeaderField: "x-request-id")
    // Sign-in and playback can both wake a cold server.
    #if (os(iOS) && !(DEBUG && targetEnvironment(simulator))) || (os(macOS) && !WWP_LOCAL_TESTS)
    let loginRequest = path == "auth/email-login" || path == "auth/check"
    #else
    let loginRequest = path == "auth/login" || path == "auth/email-login" || path == "auth/check"
    #endif
    if loginRequest {
      req.setValue(Self.deviceHeader, forHTTPHeaderField: "x-wwpdw-device")
      req.setValue(Self.model, forHTTPHeaderField: "x-wwpdw-model")
    }
    if loginRequest || path == "direct-download" {
      req.timeoutInterval = 90
    }
    #if os(iOS)
    if (path == "browse-assets" && query["offset"] == "0") || path.hasPrefix("library-assets/") {
      req.timeoutInterval = 90
    }
    #endif
    if body != nil || encodedBody != nil || deleting {
      req.httpMethod = deleting ? "DELETE" : "POST"
      req.setValue(origin.absoluteString, forHTTPHeaderField: "Origin")
      req.setValue(csrf, forHTTPHeaderField: "x-wwpdw-csrf-token")
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      if let body {
        req.httpBody = try JSONEncoder().encode(body)
      } else {
        req.httpBody = encodedBody
      }
    }
    try Task.checkCancellation()
    #if !os(tvOS)
    if path == "direct-download" { try await checkPlaybackDelay() }
    #endif
    let started = ContinuousClock.now
    let transientLoginStatuses = [408, 502, 503, 504]
    // Retry only the read-only confirmation, never the credential submission.
    // The second request uses the same ephemeral cookie and no retry allowance.
    let confirming = retryConfirmation && path == "auth/check" && req.httpMethod == "GET"
    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: req)
    } catch let error as URLError where confirming && error.code == .networkConnectionLost &&
      started.duration(to: .now) < .seconds(10) {
      try await Task.sleep(for: .seconds(1))
      return try await request("auth/check")
    }
    try Task.checkCancellation()
    if confirming, let http = response as? HTTPURLResponse, transientLoginStatuses.contains(http.statusCode),
       http.value(forHTTPHeaderField: "Retry-After") == nil,
       started.duration(to: .now) < .seconds(10) {
      try await Task.sleep(for: .seconds(1))
      return try await request("auth/check")
    }
    #if !os(tvOS)
    if let http = response as? HTTPURLResponse,
       [429, 503].contains(http.statusCode) || (loginRequest && transientLoginStatuses.contains(http.statusCode)) {
      var until = Self.retryDeadline(http)
      // Preserve the in-player retry path even when a grant is throttled without a usable deadline.
      if path == "direct-download", http.statusCode == 429, until == nil {
        until = ContinuousClock.now.advanced(by: .seconds(10))
      }
      #if os(iOS)
      if catalog {
        try await deferCatalog(path, status: http.statusCode, until: until)
      }
      #endif
      if let until {
        if loginRequest {
          await MainActor.run { self.loginDeadline = until }
        } else if path == "direct-download" {
          await deferPlayback(until: until, issue: http.statusCode == 429 ? .throttled : .serviceUnavailable)
        }
      }
    }
    #endif
    switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
    case 200, 201, 202:
      guard let result = try? JSONDecoder().decode(T.self, from: data) else {
        throw ServiceError.invalid
      }
      return result
    case 409 where path == "auth/email-login" || path == "auth/login":
      if let limit = try? JSONDecoder().decode(DeviceLimit.self, from: data),
         limit.code == "DEVICE_LIMIT", !limit.devices.isEmpty { throw limit }
      throw ServiceError.unavailable
    case 400 where path == "auth/email-login": throw LoginIssue.invalidEmailInput
    case 401 where path == "auth/email-login": throw LoginIssue.credentials
    case 429 where loginRequest:
      throw LoginIssue.throttled
    case 401:
      let reason = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "x-wwpdw-session-end")
      await MainActor.run {
        switch reason {
        case "device_replaced": self.sessionEndMessage = "新设备登录时替换了本设备，请重新登录。"
        case "device_logout": self.sessionEndMessage = "本设备已在其他设备上被移除，请重新登录。"
        case "admin_revoked": self.sessionEndMessage = "管理员已移除本设备，请重新登录。"
        default: break
        }
      }
      throw ServiceError.expired
    case 403 where path.hasPrefix("library-assets/"): throw ServiceError.detailDenied
    case 403 where path == "direct-download": throw PlaybackIssue.forbidden
    case 429 where path == "direct-download": throw PlaybackIssue.throttled
    case 500...599 where path == "direct-download": throw PlaybackIssue.serviceUnavailable
    case 400, 403: throw ServiceError.rejected
    case 409 where path == "member/collection/mark" || path == "member/progress": throw ServiceError.conflict
    case 408 where loginRequest, 504 where loginRequest: throw URLError(.timedOut)
    case 404 where loginRequest, 409 where loginRequest, 410 where loginRequest: throw ServiceError.unavailable
    case 409, 410: throw PlaybackIssue.unavailable
    case 404: throw ServiceError.missing
    default: throw ServiceError.unavailable
    }
  }

  #if os(iOS) || os(macOS)
  var emailOnly: Bool {
    #if (DEBUG && targetEnvironment(simulator)) || WWP_LOCAL_TESTS
    // Older local media fixtures use synthetic passcodes to choose a test scenario.
    if origin.host == "127.0.0.1" && !ProcessInfo.processInfo.arguments.contains("-emailOnlyFixture") {
      return false
    }
    #endif
    return true
  }
  #endif

  func login(email: String?, secret: String, replacement: String? = nil, confirming: @MainActor () -> Void = {}) async throws -> Viewer {
    struct Login: Decodable { let csrfToken: String }
    #if os(iOS) || os(macOS)
    if emailOnly && (email?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false || secret.isEmpty) {
      throw LoginIssue.invalidEmailInput
    }
    #endif
    #if (os(iOS) && !(DEBUG && targetEnvironment(simulator))) || (os(macOS) && !WWP_LOCAL_TESTS)
    guard let email else { throw LoginIssue.invalidEmailInput }
    var credentials = ["email": email, "password": secret]
    credentials["replaceDevice"] = replacement
    let issued: Login = try await request("auth/email-login", body: credentials)
    #else
    var credentials = email.map { ["email": $0, "password": secret] } ?? ["passcode": secret]
    credentials["replaceDevice"] = replacement
    let issued: Login = try await request(email == nil ? "auth/login" : "auth/email-login", body: credentials)
    #endif
    do {
      try Task.checkCancellation()
      await confirming()
      let viewer: Viewer = try await request("auth/check", retryConfirmation: true)
      guard viewer.confirmedIdentity else { throw LoginIssue.unconfirmed }
      #if os(iOS) || os(macOS)
      if emailOnly && viewer.member?.emailAccount == false {
        throw LoginIssue.accountMismatch
      }
      #endif
      return viewer
    } catch ServiceError.expired {
      throw LoginIssue.unconfirmed
    } catch {
      // Keep this attempt's ephemeral session alive only for its own logout.
      abandonLogin(issued.csrfToken)
      throw error
    }
  }

  func abandonLogin(_ token: String) {
    guard !token.isEmpty else { return }
    Task { try? await self.logout(token) }
  }

  func check(retryConfirmation: Bool = false) async throws -> Viewer {
    let viewer: Viewer = try await request("auth/check", retryConfirmation: retryConfirmation)
    guard viewer.confirmedIdentity else { throw ServiceError.invalid }
    return viewer
  }

  func logout(_ token: String) async throws {
    struct Result: Decodable { let ok: Bool }
    let result: Result = try await request("auth/logout", body: [:], csrf: token)
    guard result.ok else { throw ServiceError.invalid }
  }

  func list(_ term: String, offset: Int = 0, revision: String? = nil,
    channel: LibraryChannel = .recommended, sort: LibrarySort = .newGood,
    includeExtras: Bool = false) async throws -> Page {
    if !term.isEmpty {
      var params = ["q": term]
      if channel == .extras { params["section"] = "extras" }
      else if includeExtras { params["includeExtras"] = "true" }
      return try await request("search", query: params)
    }
    var query = ["limit": "24"]
    if channel != .recommended { query["channel"] = channel.rawValue }
    if sort == .random {
      query["mode"] = "random"
      query["seed"] = UUID().uuidString
    } else {
      query["mode"] = "paged"
      query["offset"] = String(offset)
      query["view"] = sort.rawValue
      query["revision"] = revision
    }
    return try await request("browse-assets", query: query)
  }

  func detail(_ work: Work) async throws -> Work {
    struct Detail: Decodable { let result: Work }
    let key = work.publicId ?? work.assetKey
    let encoded = try Self.segment(key)
    let detail: Detail = try await request("library-assets/" + encoded)
    return detail.result
  }

  static func segment(_ key: String) throws -> String {
    guard !key.isEmpty, key != ".", key != "..",
      let encoded = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics)
    else { throw ServiceError.invalid }
    return encoded
  }

  func mediaCookies(for url: URL) -> [HTTPCookie] {
    session.configuration.httpCookieStorage?.cookies(for: url) ?? []
  }

  func poster(_ paths: [String]) async -> CGImage? {
    for path in paths where path.hasPrefix("/api/posters/") {
      guard !Task.isCancelled, !path.contains("?"), !path.contains("#"),
        let url = URL(string: path, relativeTo: origin)?.absoluteURL,
        url.standardized.path.hasPrefix("/api/posters/")
      else { continue }
      if let image = await covers.image(url, via: session) { return image }
    }
    // Match the web client's Azure fallback without forwarding the WWP session.
    guard !Task.isCancelled, paths.contains(where: { $0.hasPrefix("https://") }) else { return nil }
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForRequest = 12
    let blobs = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    defer { blobs.invalidateAndCancel() }
    for path in paths {
      guard !Task.isCancelled, let url = URL(string: path), url.scheme == "https",
        url.host?.lowercased().hasSuffix(".blob.core.windows.net") == true,
        url.user == nil, url.password == nil, url.port == nil
      else { continue }
      if let image = await covers.image(url, via: blobs) { return image }
    }
    return nil
  }
}

// One cache per signed-in service. Share work across the grid, shelf and detail.
private actor PosterCache {
  private let images = NSCache<NSURL, CGImage>()
  private var pending: [URL: Task<CGImage?, Never>] = [:]

  init() {
    images.countLimit = 64
    images.totalCostLimit = 16 * 1024 * 1024
  }

  func image(_ url: URL, via client: URLSession) async -> CGImage? {
    if let cached = images.object(forKey: url as NSURL) { return cached }
    if let request = pending[url] { return await request.value }
    let request = Task<CGImage?, Never> {
      guard let (data, response) = try? await client.data(from: url),
        (response as? HTTPURLResponse)?.statusCode == 200,
        response.mimeType?.hasPrefix("image/") == true, data.count <= 8 * 1024 * 1024,
        let source = CGImageSourceCreateWithData(data as CFData, nil)
      else { return nil }
      return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: 840
      ] as CFDictionary)
    }
    pending[url] = request
    defer { pending[url] = nil }
    guard let image = await request.value else { return nil }
    images.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
    return image
  }
}

#if os(iOS) || os(macOS)
import Security

extension Service {
  private struct SavedLogin: Codable {
    let value: String
    let expiry: Date
    let emailMemberID: String?
  }

  private var loginQuery: [String: Any] {
    [kSecClass as String: kSecClassGenericPassword,
     kSecAttrService as String: "com.boccaro.wwp.login.v1",
     kSecAttrAccount as String: origin.absoluteString]
  }

  func clearLogin() {
    SecItemDelete(loginQuery as CFDictionary)
  }

  func saveLogin(emailMemberID: String?) -> Bool {
    guard let cookie = mediaCookies(for: origin).first(where: { $0.name == "wwpdw_session" }),
          cookie.isHTTPOnly, let expiry = cookie.expiresDate, expiry > Date(),
          let data = try? JSONEncoder().encode(SavedLogin(value: cookie.value, expiry: expiry, emailMemberID: emailMemberID))
    else { return false }
    var attributes: [String: Any] = [kSecValueData as String: data]
    #if os(iOS)
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
    let result = SecItemUpdate(loginQuery as CFDictionary, attributes as CFDictionary)
    if result == errSecItemNotFound {
      return SecItemAdd(loginQuery.merging(attributes) { _, new in new } as CFDictionary, nil) == errSecSuccess
    }
    return result == errSecSuccess
  }

  enum LoginRead: Equatable { case loaded(emailMemberID: String?), missing, expired, unavailable }

  func loadLogin() -> LoginRead {
    var query = loginQuery
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return .missing }
    guard status == errSecSuccess else { return .unavailable }
    guard let data = result as? Data,
          let saved = try? JSONDecoder().decode(SavedLogin.self, from: data),
          saved.expiry > Date(), let host = origin.host else { return .expired }
    var fields: [HTTPCookiePropertyKey: Any] = [
      .name: "wwpdw_session", .value: saved.value, .path: "/", .domain: host,
      .expires: saved.expiry, HTTPCookiePropertyKey("HttpOnly"): "TRUE"
    ]
    if origin.scheme == "https" { fields[.secure] = "TRUE" }
    guard let cookie = HTTPCookie(properties: fields) else { return .expired }
    session.configuration.httpCookieStorage?.setCookie(cookie)
    return .loaded(emailMemberID: saved.emailMemberID)
  }
}
#endif
