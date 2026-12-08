import Foundation

/// The song or programme a station is announcing right now.
public struct TrackInfo: Equatable, Hashable, Sendable, Codable {
    public var artist: String?
    public var title: String
    /// The text exactly as the station sent it.
    public var raw: String

    public init(artist: String? = nil, title: String, raw: String? = nil) {
        self.artist = artist; self.title = title; self.raw = raw ?? [artist, title].compactMap { $0 }.joined(separator: " - ")
    }

    /// "Artist – Title", or the title alone.
    public var displayText: String { [artist, title].compactMap { $0 }.joined(separator: " – ") }
}

/// Parses Shoutcast/Icecast in-stream ("ICY") metadata.
///
/// A metadata block looks like `StreamTitle='Artist - Title';StreamUrl='https://…';`, padded with NUL bytes to a
/// multiple of 16. Stations use the `Artist - Title` convention loosely: some send only a title or a slogan, some
/// put quotes or semicolons inside the title, some send Latin-1 instead of UTF-8.
public enum ICYMetadata {
    /// Decodes the bytes of one metadata block (without the length byte), trying UTF-8, then Windows-1252/Latin-1.
    public static func string(from block: Data) -> String {
        let trimmed = block.prefix { $0 != 0 }
        if let s = String(data: trimmed, encoding: .utf8) { return s }
        if let s = String(data: trimmed, encoding: .windowsCP1252) { return s }
        return String(decoding: trimmed, as: UTF8.self)
    }

    /// The key/value fields of a metadata string. Values may contain `'` and `;` as long as the closing `';` is
    /// followed by another `Key=` or the end of the string.
    public static func fields(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(text)
        while let eq = rest.range(of: "='") {
            let key = rest[rest.startIndex..<eq.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: "; \n\r\t"))
            var valueStart = eq.upperBound
            var end: Range<Substring.Index>?
            // Find a `';` that is followed by end-of-string or another `Key='`.
            var searchFrom = valueStart
            while let candidate = rest.range(of: "';", range: searchFrom..<rest.endIndex) {
                let after = rest[candidate.upperBound...]
                let next = after.trimmingCharacters(in: .whitespaces)
                if next.isEmpty || next.range(of: #"^[A-Za-z_]+='"#, options: .regularExpression) != nil {
                    end = candidate
                    break
                }
                searchFrom = candidate.upperBound
            }
            let valueEnd: Substring.Index
            if let end {
                valueEnd = end.lowerBound
                rest = rest[end.upperBound...]
            } else {
                // Unterminated: take everything, minus a trailing quote.
                var tail = rest[valueStart...]
                if tail.hasSuffix("'") { tail = tail.dropLast() }
                valueEnd = tail.endIndex
                rest = rest[rest.endIndex...]
            }
            if valueStart > valueEnd { valueStart = valueEnd }
            if !key.isEmpty { result[key] = String(text[valueStart..<valueEnd]) }
        }
        return result
    }

    /// The track in a metadata string, or nil when the station sent nothing useful.
    public static func track(from text: String) -> TrackInfo? {
        let fields = fields(text)
        let rawTitle = fields["StreamTitle"] ?? (fields.isEmpty ? text : nil)
        guard let rawTitle else { return nil }
        return track(fromTitle: rawTitle)
    }

    /// Splits a StreamTitle value ("Artist - Title") into artist and title.
    public static func track(fromTitle value: String) -> TrackInfo? {
        let cleaned = value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—|")))
        guard !cleaned.isEmpty, !isPlaceholder(cleaned) else { return nil }
        for separator in [" - ", " – ", " — ", " | "] {
            if let r = cleaned.range(of: separator) {
                let artist = cleaned[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                let title = cleaned[r.upperBound...].trimmingCharacters(in: .whitespaces)
                if !artist.isEmpty, !title.isEmpty { return TrackInfo(artist: artist, title: title, raw: value) }
            }
        }
        return TrackInfo(artist: nil, title: cleaned, raw: value)
    }

    /// Values some servers send when there is no title.
    static func isPlaceholder(_ s: String) -> Bool {
        let lower = s.lowercased()
        return ["unknown", "unknown - unknown", "-", "n/a", "null", "undefined", "advert", "adbreak", "ad break"].contains(lower)
            || lower.hasPrefix("adw_ad") || lower == "untitled"
    }
}

/// Splits an ICY stream (`icy-metaint` audio bytes, then one length byte ×16, then metadata) into audio and
/// metadata. Feed it bytes as they arrive; it keeps its place across chunks.
public struct ICYDemuxer: Sendable {
    public let metaInterval: Int
    private var audioRemaining: Int
    private var metaRemaining = 0
    private var expectingLength = false
    private var metaBuffer = Data()

    public init(metaInterval: Int) {
        self.metaInterval = max(1, metaInterval)
        self.audioRemaining = max(1, metaInterval)
    }

    /// Returns the audio bytes in `chunk` and the metadata strings completed by it.
    public mutating func consume(_ chunk: Data) -> (audio: Data, metadata: [String]) {
        var audio = Data()
        var metadata: [String] = []
        var index = chunk.startIndex
        while index < chunk.endIndex {
            if expectingLength {
                metaRemaining = Int(chunk[index]) * 16
                index += 1
                expectingLength = false
                metaBuffer.removeAll(keepingCapacity: true)
                if metaRemaining == 0 { audioRemaining = metaInterval }
            } else if metaRemaining > 0 {
                let n = min(metaRemaining, chunk.endIndex - index)
                metaBuffer.append(chunk[index..<(index + n)])
                index += n
                metaRemaining -= n
                if metaRemaining == 0 {
                    let text = ICYMetadata.string(from: metaBuffer)
                    if !text.isEmpty { metadata.append(text) }
                    audioRemaining = metaInterval
                }
            } else {
                let n = min(audioRemaining, chunk.endIndex - index)
                audio.append(chunk[index..<(index + n)])
                index += n
                audioRemaining -= n
                if audioRemaining == 0 { expectingLength = true }
            }
        }
        return (audio, metadata)
    }

    /// Builds one metadata block (length byte + padded text), for test servers.
    public static func block(for text: String) -> Data {
        var body = Data(text.utf8)
        let padded = (body.count + 15) / 16 * 16
        body.append(Data(count: padded - body.count))
        return Data([UInt8(min(255, padded / 16))]) + body
    }
}

/// When to try a dropped stream again: 1, 2, 4, 8, 16, then every 30 seconds, with a little jitter so many listeners
/// don't hammer a recovering server at once. Gives up after `maxAttempts`.
public struct ReconnectPolicy: Sendable, Equatable {
    public var maxAttempts: Int
    public var baseDelay: TimeInterval
    public var maxDelay: TimeInterval
    public var jitter: Double

    public init(maxAttempts: Int = 8, baseDelay: TimeInterval = 1, maxDelay: TimeInterval = 30, jitter: Double = 0.2) {
        self.maxAttempts = maxAttempts; self.baseDelay = baseDelay; self.maxDelay = maxDelay; self.jitter = jitter
    }

    /// Delay before attempt `attempt` (1-based), or nil when it's time to give up. `random` is in 0...1.
    public func delay(forAttempt attempt: Int, random: Double = 0.5) -> TimeInterval? {
        guard attempt >= 1, attempt <= maxAttempts else { return nil }
        let exponential = min(maxDelay, baseDelay * pow(2, Double(attempt - 1)))
        let spread = exponential * jitter * (random * 2 - 1)
        return max(0.1, min(maxDelay, exponential + spread))
    }
}
