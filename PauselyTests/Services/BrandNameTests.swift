import XCTest
@testable import Pausely

/// "Pausely" is never hyphenated or split across lines (2026-11-29). German hyphenates long lines by itself ("Pau-sely"),
/// so in every translation the name's letters are joined by word joiners: nothing to see, and no place for a line to
/// break the name. English keeps the name as written, which is how its keys are matched.
final class BrandNameTests: XCTestCase {

    private static let joined = "Pausely".map(String.init).joined(separator: "\u{2060}")

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    /// Every value a catalog shows in a language other than English, wherever it sits (plural and device variations too).
    private func translations(in file: String) throws -> [(key: String, language: String, value: String)] {
        let url = root.appendingPathComponent(file)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: url.path), "source tree not available")
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let strings = json?["strings"] as? [String: [String: Any]] ?? [:]
        var found: [(String, String, String)] = []
        func walk(_ node: Any, key: String, language: String) {
            guard let node = node as? [String: Any] else { return }
            if let unit = node["stringUnit"] as? [String: Any], let value = unit["value"] as? String { found.append((key, language, value)) }
            for (name, child) in node where name != "stringUnit" { walk(child, key: key, language: language) }
        }
        for (key, entry) in strings {
            for (language, localization) in entry["localizations"] as? [String: Any] ?? [:] where language != "en" {
                walk(localization, key: key, language: language)
            }
        }
        return found
    }

    func testNoTranslationLeavesTheNameBreakable() throws {
        for file in ["Pausely/Localizable.xcstrings", "PauselyWidget/Localizable.xcstrings", "Pausely/InfoPlist.xcstrings"] {
            let all = try translations(in: file)
            XCTAssertTrue(all.contains { $0.value.contains(Self.joined) }, "\(file): the name is in its translations")
            for entry in all where entry.value.contains("Pausely") {
                XCTFail("\(file) \(entry.language) \"\(entry.key)\": \(entry.value)")
            }
        }
    }

    func testTheJoinedNameIsTheNameOnceTheJoinersAreGone() {
        XCTAssertEqual(Self.joined.replacingOccurrences(of: "\u{2060}", with: ""), "Pausely")
        XCTAssertEqual(AddressText.plain(Self.joined), "Pausely", "read and compared as the name")
    }
}
