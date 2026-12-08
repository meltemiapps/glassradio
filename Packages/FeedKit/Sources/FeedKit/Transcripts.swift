import Foundation

/// The transcript formats named by `podcast:transcript type="…"`.
public enum TranscriptFormat: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case srt, vtt, json, html, plain

    /// Maps a MIME type (parameters ignored) to a format. Nil for types FeedKit does not read.
    public init?(mimeType: String) {
        let base = mimeType.lowercased().split(separator: ";").first.map {
            $0.trimmingCharacters(in: .whitespaces)
        } ?? ""
        switch base {
        case "application/srt", "application/x-subrip", "text/srt", "text/x-srt": self = .srt
        case "text/vtt", "text/webvtt": self = .vtt
        case "application/json", "application/json+transcript", "text/json": self = .json
        case "text/html", "application/xhtml+xml": self = .html
        case "text/plain": self = .plain
        default: return nil
        }
    }
}

/// One line of a transcript. Untimed cues (HTML, plain text) have `start == end == 0`.
public struct TranscriptCue: Identifiable, Sendable, Equatable, Hashable, Codable {
    /// Position in the transcript.
    public var id: Int
    public var start: TimeInterval
    public var end: TimeInterval
    public var speaker: String?
    public var text: String

    public init(id: Int = 0, start: TimeInterval, end: TimeInterval, speaker: String? = nil, text: String) {
        self.id = id; self.start = start; self.end = end; self.speaker = speaker; self.text = text
    }
}

public struct Transcript: Sendable, Equatable, Hashable, Codable {
    public var cues: [TranscriptCue]
    /// True when the source had timing (SRT, VTT, JSON). HTML and plain text are shown unsynced.
    public var isTimed: Bool

    public init(cues: [TranscriptCue], isTimed: Bool) {
        self.cues = cues
        self.isTimed = isTimed
    }

    /// Index of the cue to highlight at `time`: the latest cue that has started. Nil for untimed transcripts
    /// and before the first cue. O(log n).
    public func cueIndex(at time: TimeInterval) -> Int? {
        guard isTimed, let first = cues.first, time >= first.start else { return nil }
        var lo = 0, hi = cues.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if cues[mid].start <= time { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }
}

public enum TranscriptParser {
    /// Parses SRT, WebVTT (with `<v Speaker>` voice tags), Podcasting 2.0 JSON, HTML or plain text.
    /// Timed cues are sorted by start. Throws `FeedError.malformed` for unreadable JSON.
    public static func parse(data: Data, format: TranscriptFormat) throws -> Transcript {
        let string = String(decoding: data, as: UTF8.self)
        let cues: [TranscriptCue]
        switch format {
        case .srt: cues = parseSRT(string)
        case .vtt: cues = parseVTT(string)
        case .json: cues = try parseJSON(data)
        case .html, .plain:
            cues = HTMLText.plainText(format == .html ? string : string.replacingOccurrences(of: "\n", with: "\n\n"))
                .components(separatedBy: "\n\n")
                .map { $0.replacingOccurrences(of: "\n", with: " ") }
                .filter { !$0.isEmpty }
                .map { untimedCue($0) }
        }
        let timed = format == .srt || format == .vtt || format == .json
        let ordered = timed ? cues.enumerated().sorted {
            $0.element.start != $1.element.start ? $0.element.start < $1.element.start : $0.offset < $1.offset
        }.map(\.element) : cues
        let numbered = ordered.enumerated().map { index, cue in
            var cue = cue
            cue.id = index
            return cue
        }
        return Transcript(cues: numbered, isTimed: timed)
    }

    // MARK: SRT

    static func parseSRT(_ s: String) -> [TranscriptCue] {
        blocks(s).compactMap { lines -> TranscriptCue? in
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = timing(lines[timingIndex]) else { return nil }
            let body = lines[(timingIndex + 1)...].joined(separator: " ")
            return cue(start: start, end: end, body: body, speaker: nil)
        }
    }

    // MARK: WebVTT

    static func parseVTT(_ s: String) -> [TranscriptCue] {
        blocks(s).compactMap { lines -> TranscriptCue? in
            guard let first = lines.first, !first.hasPrefix("WEBVTT"), !first.hasPrefix("NOTE"),
                  !first.hasPrefix("STYLE"), !first.hasPrefix("REGION"),
                  let timingIndex = lines.firstIndex(where: { $0.contains("-->") }),
                  let (start, end) = timing(lines[timingIndex]) else { return nil }
            let body = lines[(timingIndex + 1)...].joined(separator: " ")
            var speaker: String?
            // <v Speaker Name>text</v> or <v.class Speaker Name>
            if let r = body.range(of: #"<v(\.[^ \t>]+)*[ \t]+[^>]+>"#, options: .regularExpression) {
                let tag = body[r].dropFirst().dropLast()
                speaker = tag.split(separator: " ", maxSplits: 1).dropFirst().first
                    .map { HTMLEntities.decode(String($0)).trimmingCharacters(in: .whitespaces) }
            }
            return cue(start: start, end: end, body: body, speaker: speaker)
        }
    }

    // MARK: JSON (Podcasting 2.0)

    private struct JSONFile: Decodable {
        struct Segment: Decodable {
            var speaker: String?
            var startTime: Double
            var endTime: Double
            var body: String
        }
        var segments: [Segment]
    }

    /// Word-level JSON transcripts are merged into sentences: consecutive segments from the same speaker join
    /// until a sentence ends, a gap of 1.5 s or more, or 240 characters.
    static func parseJSON(_ data: Data) throws -> [TranscriptCue] {
        let file: JSONFile
        do {
            file = try JSONDecoder().decode(JSONFile.self, from: data)
        } catch {
            throw FeedError.malformed("Not a JSON transcript")
        }
        var cues: [TranscriptCue] = []
        for seg in file.segments.sorted(by: { $0.startTime < $1.startTime }) {
            let text = seg.body.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            let speaker = seg.speaker.map { $0.trimmingCharacters(in: .whitespaces) }.flatMap { $0.isEmpty ? nil : $0 }
            if var last = cues.last, last.speaker == speaker,
               !(last.text.hasSuffix(".") || last.text.hasSuffix("?") || last.text.hasSuffix("!")),
               seg.startTime - last.end < 1.5, last.text.count < 240 {
                last.text += (text.first.map { ",.;:!?".contains($0) } ?? false) ? text : " " + text
                last.end = max(last.end, seg.endTime)
                cues[cues.count - 1] = last
            } else {
                cues.append(TranscriptCue(start: seg.startTime, end: seg.endTime, speaker: speaker, text: text))
            }
        }
        return cues
    }

    // MARK: Helpers

    private static func blocks(_ s: String) -> [[String]] {
        let normalised = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        return normalised.components(separatedBy: "\n\n").map {
            $0.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }.filter { !$0.isEmpty }
    }

    private static func timing(_ line: String) -> (TimeInterval, TimeInterval)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        let startRaw = parts[0].trimmingCharacters(in: .whitespaces)
        // VTT cue settings may follow the end time: "00:01.000 --> 00:04.000 align:start"
        let endRaw = parts[1].trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        guard let a = TimeParsing.cueTimestamp(startRaw), let b = TimeParsing.cueTimestamp(endRaw) else { return nil }
        return (a, b)
    }

    private static func cue(start: TimeInterval, end: TimeInterval, body: String, speaker: String?) -> TranscriptCue? {
        var text = HTMLText.collapseSpaces(HTMLEntities.decode(
            body.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)))
        guard !text.isEmpty else { return nil }
        var speaker = speaker
        if speaker == nil, let (name, rest) = speakerPrefix(text) {
            speaker = name
            text = rest
        }
        return TranscriptCue(start: start, end: end, speaker: speaker, text: text)
    }

    private static func untimedCue(_ line: String) -> TranscriptCue {
        if let (name, rest) = speakerPrefix(line) {
            return TranscriptCue(start: 0, end: 0, speaker: name, text: rest)
        }
        return TranscriptCue(start: 0, end: 0, text: line)
    }

    /// The "Speaker: text" convention: up to four capitalised words without digits before a colon.
    private static func speakerPrefix(_ text: String) -> (String, String)? {
        guard let colon = text.firstIndex(of: ":"), text.distance(from: text.startIndex, to: colon) <= 32 else { return nil }
        let candidate = text[..<colon].trimmingCharacters(in: .whitespaces)
        let rest = text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard !candidate.isEmpty, !rest.isEmpty, candidate.split(separator: " ").count <= 4,
              candidate.first?.isUppercase == true, !candidate.contains(where: \.isNumber) else { return nil }
        return (candidate, rest)
    }
}
