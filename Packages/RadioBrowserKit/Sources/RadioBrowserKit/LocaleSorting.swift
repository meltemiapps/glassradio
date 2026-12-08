import Foundation

/// Locale-aware ordering, alphabetical index letters and accent-blind matching for station, country and genre names.
///
/// - English (U.K.): A–Z; accented letters file under their base letter (É under E).
/// - Greek: Α–Ω first, then A–Z; tonos and dialytika are ignored for the index (Ά under Α).
/// - Spanish (Mexico): A–N, **Ñ**, O–Z; Ñ is its own letter, other accents are folded (Á under A).
/// - Anything that doesn't start with a letter files under "#", shown last.
public enum LocaleSorting {
    public static let otherSection = "#"

    static let latin = (UnicodeScalar("A").value...UnicodeScalar("Z").value).compactMap { UnicodeScalar($0).map { String(Character($0)) } }
    static let greek = ["Α", "Β", "Γ", "Δ", "Ε", "Ζ", "Η", "Θ", "Ι", "Κ", "Λ", "Μ", "Ν", "Ξ", "Ο", "Π", "Ρ", "Σ", "Τ", "Υ", "Φ", "Χ", "Ψ", "Ω"]

    static func isSpanish(_ locale: Locale) -> Bool { locale.language.languageCode?.identifier == "es" }
    static func isGreek(_ locale: Locale) -> Bool { locale.language.languageCode?.identifier == "el" }

    /// The index letters for a locale, in display order (without "#").
    public static func alphabet(for locale: Locale) -> [String] {
        var latinLetters = latin
        if isSpanish(locale), let n = latinLetters.firstIndex(of: "N") { latinLetters.insert("Ñ", at: n + 1) }
        return isGreek(locale) ? greek + latinLetters : latinLetters + greek
    }

    /// The index letter a name files under.
    public static func section(for name: String, locale: Locale) -> String {
        guard let first = name.trimmingCharacters(in: .whitespacesAndNewlines).first(where: { !$0.isPunctuation && !$0.isSymbol && $0 != "\"" }),
              first.isLetter else { return otherSection }
        let upper = String(first).uppercased(with: locale)
        if isSpanish(locale), upper == "Ñ" { return "Ñ" }
        let folded = upper.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: locale).uppercased(with: locale)
        // Final sigma and other variants fold onto the index letter.
        let letter = folded == "ς" || folded == "Σ" ? "Σ" : folded
        return alphabet(for: locale).contains(letter) ? letter : otherSection
    }

    /// Compares two names as people of that locale expect (ICU collation, numbers in numeric order).
    public static func areInIncreasingOrder(_ a: String, _ b: String, locale: Locale) -> Bool {
        let aKey = sectionOrder(section(for: a, locale: locale), locale: locale)
        let bKey = sectionOrder(section(for: b, locale: locale), locale: locale)
        if aKey != bKey { return aKey < bKey }
        return a.compare(b, options: [.caseInsensitive, .numeric], range: nil, locale: locale) == .orderedAscending
    }

    static func sectionOrder(_ section: String, locale: Locale) -> Int {
        alphabet(for: locale).firstIndex(of: section) ?? Int.max
    }

    public static func sorted<T>(_ items: [T], by name: (T) -> String, locale: Locale = .current) -> [T] {
        items.sorted { areInIncreasingOrder(name($0), name($1), locale: locale) }
    }

    /// Groups names into index sections, in index order, each section sorted. Empty sections are left out.
    public static func sections<T>(_ items: [T], by name: (T) -> String, locale: Locale = .current) -> [(letter: String, items: [T])] {
        var buckets: [String: [T]] = [:]
        for item in items { buckets[section(for: name(item), locale: locale), default: []].append(item) }
        let order = alphabet(for: locale) + [otherSection]
        return order.compactMap { letter in
            guard let group = buckets[letter], !group.isEmpty else { return nil }
            return (letter, sorted(group, by: name, locale: locale))
        }
    }

    /// Case- and accent-blind matching ("atenas" finds "Atenas", "αθηνα" finds "Αθήνα"), also against a Latin
    /// transliteration so "athena" finds "Αθήνα".
    public static func matches(_ text: String, query: String) -> Bool {
        let q = fold(query)
        guard !q.isEmpty else { return true }
        if fold(text).contains(q) { return true }
        if let latin = Transliteration.latin(text) { return fold(latin).contains(q) }
        return false
    }

    public static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Latin-script readings of names in other scripts ("Ράδιο Πειραιάς" → "Radio Peiraias").
public enum Transliteration {
    /// The name in Latin letters without accents, or nil when it is already Latin (nothing to add).
    public static func latin(_ s: String) -> String? {
        guard s.unicodeScalars.contains(where: { $0.properties.isAlphabetic && !$0.isASCIILetterOrLatin }) else { return nil }
        guard let t = s.applyingTransform(.toLatin, reverse: false)?.applyingTransform(.stripDiacritics, reverse: false) else { return nil }
        return t == s ? nil : t
    }
}

private extension Unicode.Scalar {
    var isASCIILetterOrLatin: Bool {
        // Latin blocks: Basic Latin through Latin Extended Additional.
        (0x0000...0x024F).contains(value) || (0x1E00...0x1EFF).contains(value)
    }
}

/// Country and language names in the listener's language, from the system's own tables.
public enum DirectoryNames {
    public static func countryName(code: String, fallback: String, locale: Locale = .current) -> String {
        guard code.count == 2 else { return fallback }
        return locale.localizedString(forRegionCode: code) ?? fallback
    }

    /// The directory lists languages by English name in lower case ("greek"). Shows the listener's own name for it
    /// when the system knows the language, otherwise the directory's name capitalised.
    public static func languageName(_ directoryName: String, code: String? = nil, locale: Locale = .current) -> String {
        if let code, !code.isEmpty, let name = locale.localizedString(forLanguageCode: code) {
            return name.capitalized(with: locale)
        }
        if let code = englishLanguageCodes[directoryName.lowercased()], let name = locale.localizedString(forLanguageCode: code) {
            return name.capitalized(with: locale)
        }
        return directoryName.capitalized(with: locale)
    }

    /// The directory's English language name for the listener's language ("el" → "greek"), for default queries.
    public static func directoryLanguage(for code: String) -> String? {
        englishLanguageCodes.first { $0.value == code }?.key
    }

    /// Codes for the directory's most common English language names.
    static let englishLanguageCodes: [String: String] = [
        "english": "en", "greek": "el", "spanish": "es", "german": "de", "french": "fr", "italian": "it",
        "portuguese": "pt", "dutch": "nl", "russian": "ru", "polish": "pl", "turkish": "tr", "arabic": "ar",
        "chinese": "zh", "japanese": "ja", "korean": "ko", "hindi": "hi", "swedish": "sv", "norwegian": "nb",
        "danish": "da", "finnish": "fi", "czech": "cs", "hungarian": "hu", "romanian": "ro", "bulgarian": "bg",
        "serbian": "sr", "croatian": "hr", "ukrainian": "uk", "hebrew": "he", "persian": "fa", "catalan": "ca",
        "basque": "eu", "galician": "gl", "irish": "ga", "welsh": "cy", "indonesian": "id", "thai": "th",
        "vietnamese": "vi", "malay": "ms", "tagalog": "tl", "swahili": "sw", "albanian": "sq", "slovak": "sk",
        "slovenian": "sl", "lithuanian": "lt", "latvian": "lv", "estonian": "et", "icelandic": "is", "maltese": "mt"
    ]
}
