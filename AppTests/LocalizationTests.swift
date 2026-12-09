import Foundation
import Testing
@testable import GlassRadio

/// Every string in every catalog has Greek and Mexican Spanish, with the same format specifiers as English.
@Suite("Localisation")
struct LocalizationTests {
    static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    static let catalogs = ["App/Resources/Localizable.xcstrings", "App/Resources/AppShortcuts.xcstrings",
                           "App/Resources/InfoPlist.xcstrings", "Widgets/Resources/Localizable.xcstrings",
                           "TV/Resources/Localizable.xcstrings"]

    static func specifiers(_ s: String) -> [String] {
        let regex = /%(\d+\$)?(lld|ld|d|@|f|\.\d+f)|\$\{[A-Za-z]+\}/
        return s.matches(of: regex).map { m in
            String(s[m.range]).replacing(/\d+\$/, with: "")
        }.sorted()
    }

    @Test(arguments: catalogs)
    func complete(_ path: String) throws {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(json["strings"] as? [String: [String: Any]])
        #expect(strings.count > 0)
        for (key, entry) in strings where (entry["extractionState"] as? String) != "stale" {
            let locs = entry["localizations"] as? [String: [String: Any]] ?? [:]
            let english = ((locs["en"]?["stringUnit"] as? [String: Any])?["value"] as? String) ?? key
            for lang in ["el", "es-MX"] {
                let value = (locs[lang]?["stringUnit"] as? [String: Any])?["value"] as? String
                #expect(value?.isEmpty == false, "\(path): “\(key)” has no \(lang) translation")
                if let value { #expect(Self.specifiers(value) == Self.specifiers(english), "\(path): “\(key)” \(lang) specifiers differ") }
            }
        }
    }

}
