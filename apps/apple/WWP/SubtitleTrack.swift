#if !os(tvOS)
import Foundation

struct SubtitleTrack: Sendable {
    private struct Cue: Sendable {
        let start, end: Double
        let text: String
        var latestEnd: Double = 0
    }
    private var cues: [Cue] = []

    private static func timestamp(_ raw: Substring) -> Double? {
        let fields = raw.split(separator: ":", omittingEmptySubsequences: false)
        guard (2...3).contains(fields.count),
              let hours = Int(fields.count == 3 ? fields[0] : "0"), hours >= 0,
              let minutes = Int(fields[fields.count - 2]), (0..<60).contains(minutes),
              let seconds = Double(fields.last!.replacingOccurrences(of: ",", with: ".")),
              (0..<60).contains(seconds) else { return nil }
        return Double(hours) * 3600 + Double(minutes) * 60 + seconds
    }

    init(_ source: String) throws {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        var index = 0
        while index < lines.count {
            let start = index
            while index < lines.count, !lines[index].isEmpty { index += 1 }
            let block = lines[start..<index]
            index += 1
            guard let first = block.first, !first.hasPrefix("NOTE "), first != "NOTE",
                  let timing = block.prefix(2).firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timing].split(whereSeparator: { $0.isWhitespace })
            guard parts.count >= 3, parts[1] == "-->", let from = Self.timestamp(parts[0]),
                  let to = Self.timestamp(parts[2]), from < to else { continue }
            let text = block[(timing + 1)...].joined(separator: "\n")
                .replacingOccurrences(of: "<[^>\\n]+>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&")
            if !text.isEmpty { cues.append(Cue(start: from, end: to, text: text)) }
        }
        guard !cues.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        cues.sort { $0.start < $1.start }
        // Prefix maxima allow a backward scan to stop even with overlapping dialogue.
        var end = 0.0
        for i in cues.indices {
            end = max(end, cues[i].end)
            cues[i].latestEnd = end
        }
    }

    func text(at seconds: Double) -> String {
        guard seconds.isFinite else { return "" }
        var low = 0, high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= seconds { low = mid + 1 } else { high = mid }
        }
        var lines: [String] = []
        while low > 0 && cues[low - 1].latestEnd > seconds {
            low -= 1
            if cues[low].end > seconds { lines.append(cues[low].text) }
        }
        return lines.reversed().joined(separator: "\n")
    }

    static func read(_ file: URL) throws -> SubtitleTrack {
        guard file.isFileURL, try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
        else { throw CocoaError(.fileReadUnsupportedScheme) }
        let data = try Data(contentsOf: file)
        let encoding: String.Encoding = data.starts(with: [0xFF,0xFE]) || data.starts(with: [0xFE,0xFF]) ? .utf16 : .utf8
        guard let source = String(data: data, encoding: encoding) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        return try SubtitleTrack(source.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}")))
    }

    static func adjacent(to movie: URL) -> URL? {
        guard movie.isFileURL else { return nil }
        return ["srt", "vtt"].map { movie.deletingPathExtension().appendingPathExtension($0) }
            .first { FileManager.default.isReadableFile(atPath: $0.path) }
    }
}

#endif
