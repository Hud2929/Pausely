import XCTest
@testable import Pausely

/// What the screenshot importer reads in real screenshots, without adding anything to the app: every picture in a folder
/// goes through the same text reader (`ScreenshotOCR`) and parser (`ScreenshotParser`) the app uses, and each row is
/// printed. Run by `scripts/statement_import_check.sh <folder>`, which sets `PAUSELY_SCREENSHOT_CHECK_DIR`; skipped
/// otherwise. The pictures are read on this Mac and nothing is uploaded.
final class ScreenshotFolderCheckTests: XCTestCase {

    func testPrintsWhatTheImporterReadsInAFolder() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["PAUSELY_SCREENSHOT_CHECK_DIR"], !folder.isEmpty else {
            throw XCTSkip("Run by scripts/statement_import_check.sh")
        }
        let currency = environment["PAUSELY_SCREENSHOT_CHECK_CURRENCY"].flatMap { $0.isEmpty ? nil : $0 } ?? "USD"
        let showsRawText = environment["PAUSELY_SCREENSHOT_CHECK_RAW"] == "1"
        // `PAUSELY_SCREENSHOT_CHECK_DUMP=<folder>` also writes what the reader saw in each picture, with where each run
        // of text sits, as `<picture>.json`; a folder of those files is read again without the reader (a `.json` in
        // the checked folder stands for its picture), so a change to the parser is checked against the same text.
        let dump = environment["PAUSELY_SCREENSHOT_CHECK_DUMP"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let pictures = try FileManager.default
            .contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "jpeg", "heic", "json"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(pictures.isEmpty, "no pictures in \(folder)")

        for picture in pictures {
            let observations = picture.pathExtension.lowercased() == "json"
                ? try Self.observations(from: Data(contentsOf: picture))
                : try await ScreenshotOCR.recognizeText(in: Data(contentsOf: picture))
            if let dump {
                try Self.json(observations).write(to: dump.appendingPathComponent(picture.lastPathComponent + ".json"))
            }
            let pictureCurrency = currency == "auto" ? Self.currency(forPictureNamed: picture.lastPathComponent) : currency
            let items = ScreenshotParser.parse(pages: [observations], defaultCurrency: pictureCurrency)
            print("IMPORTCHECK \(picture.lastPathComponent) (\(pictureCurrency)): \(items.count) rows")
            for item in items {
                let state = item.isCancelled ? "ended" : (ScreenshotImportSupport.isLikely(item) ? "likely" : "other charge")
                print("IMPORTCHECK   [\(state)] \(StatementCorpus.describe([item], calendar: .billing))")
            }
            if showsRawText {
                print("IMPORTCHECK   read: \(observations.map(\.text))")
            }
        }
    }

    private static func json(_ observations: [ScreenshotParser.TextObservation]) throws -> Data {
        let runs = observations.map { run -> [String: Any] in
            let box = run.boundingBox
            return ["text": run.text, "x": box.minX, "y": box.minY, "w": box.width, "h": box.height]
        }
        return try JSONSerialization.data(withJSONObject: runs, options: [.prettyPrinted])
    }

    private static func observations(from data: Data) throws -> [ScreenshotParser.TextObservation] {
        let runs = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] ?? []
        return runs.compactMap { run in
            guard let text = run["text"] as? String, let x = run["x"] as? Double, let y = run["y"] as? Double,
                  let w = run["w"] as? Double, let h = run["h"] as? Double else { return nil }
            return ScreenshotParser.TextObservation(text: text, boundingBox: CGRect(x: x, y: y, width: w, height: h))
        }
    }

    /// With the currency "auto", a picture named `<country>_…` is read with that country's money as its default,
    /// which is what the app does with the phone's own currency (`gb_monzo_1.jpg` is read as pounds).
    private static func currency(forPictureNamed name: String) -> String {
        let country = name.split(separator: "_").first.map(String.init)?.lowercased() ?? ""
        let byCountry = ["us": "USD", "gb": "GBP", "ca": "CAD", "au": "AUD", "de": "EUR", "fr": "EUR", "es": "EUR",
                         "mx": "MXN", "jp": "JPY", "sa": "SAR", "ae": "AED", "in": "INR"]
        return byCountry[country] ?? "USD"
    }
}
