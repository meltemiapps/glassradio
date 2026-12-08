import Foundation

enum TimeParsing {
    /// Parses "3600", "59:30", "1:02:03", "1:02:03.5".
    static func duration(_ raw: String) -> TimeInterval? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let parts = s.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count <= 3 else { return nil }
        var total: TimeInterval = 0
        for part in parts {
            guard let value = Double(part.trimmingCharacters(in: .whitespaces)), value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total
    }

    /// Parses a cue timestamp used by SRT ("00:01:02,500") and WebVTT ("01:02.500", "00:01:02.500").
    static func cueTimestamp(_ raw: String) -> TimeInterval? {
        duration(raw.replacingOccurrences(of: ",", with: "."))
    }
}

/// Parses feed dates: RFC 822 with the usual real-world variations (missing or non-English day names,
/// one-digit days, two-digit years, missing seconds, `GMT`/`UT`/`EST`/`+0200`/`+02:00` zones) and ISO 8601
/// (with or without fractional seconds, `Z` or an offset, date only). A missing zone is read as UTC.
///
/// Not thread-safe: create one per parse.
final class DateParser {
    private let rfc822: [DateFormatter]
    private let iso: [ISO8601DateFormatter]
    private let isoLocal: [DateFormatter]

    init() {
        func formatter(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.timeZone = TimeZone(secondsFromGMT: 0)
            f.dateFormat = format
            return f
        }
        rfc822 = [
            "d MMM yyyy HH:mm:ss Z", "d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm Z", "d MMM yyyy HH:mm zzz",
            "d MMM yyyy HH:mm:ss", "d MMM yyyy HH:mm",
            "d MMMM yyyy HH:mm:ss Z", "d MMM yyyy",
        ].map(formatter)
        let isoOptions: [ISO8601DateFormatter.Options] = [
            [.withInternetDateTime, .withFractionalSeconds],
            [.withInternetDateTime],
        ]
        iso = isoOptions.map {
            let f = ISO8601DateFormatter()
            f.formatOptions = $0
            return f
        }
        isoLocal = ["yyyy-MM-dd'T'HH:mm:ss.SSS", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd"].map(formatter)
    }

    func date(_ raw: String) -> Date? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.first?.isNumber == true, s.count >= 10, s[s.index(s.startIndex, offsetBy: 4)] == "-" {
            return isoDate(s)
        }
        // RFC 822. Drop a leading day name, in any language ("Mon,", "Lun.", "Δευ,").
        if let comma = s.firstIndex(of: ","), s[..<comma].allSatisfy({ $0.isLetter || $0 == "." }) {
            s = String(s[s.index(after: comma)...])
        } else if let space = s.firstIndex(of: " "), s[..<space].allSatisfy(\.isLetter) {
            s = String(s[s.index(after: space)...])
        }
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        // Two-digit years (RFC 822 proper): "05 Jan 26" is 2026; 70–99 are the 1900s.
        if let r = s.range(of: #"^\d{1,2} [A-Za-z]+ \d{2} "#, options: .regularExpression) {
            let yy = s[s.index(r.upperBound, offsetBy: -3)..<s.index(before: r.upperBound)]
            let century = (Int(yy) ?? 0) >= 70 ? "19" : "20"
            s.replaceSubrange(s.index(r.upperBound, offsetBy: -3)..<s.index(r.upperBound, offsetBy: -3), with: century)
        }
        // "UT" and "Z" are valid RFC 822 zones that DateFormatter does not read.
        if s.hasSuffix(" UT") || s.hasSuffix(" Z") {
            s = s.replacingOccurrences(of: #" (UT|Z)$"#, with: " +0000", options: .regularExpression)
        }
        for f in rfc822 {
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    private func isoDate(_ s: String) -> Date? {
        for f in iso {
            if let d = f.date(from: s) { return d }
        }
        // Offsets without a colon ("+0200") and other near-misses.
        let colonised = s.replacingOccurrences(of: #"([+-]\d{2})(\d{2})$"#, with: "$1:$2", options: .regularExpression)
        if colonised != s {
            for f in iso {
                if let d = f.date(from: colonised) { return d }
            }
        }
        for f in isoLocal {
            if let d = f.date(from: s) { return d }
        }
        return nil
    }
}
