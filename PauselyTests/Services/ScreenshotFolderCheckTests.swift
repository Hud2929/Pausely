import XCTest
@testable import Pausely

/// What the screenshot importer reads in real screenshots, without adding anything to the app: every picture in a folder
/// goes through the same text reader (`ScreenshotOCR`) and parser (`ScreenshotParser`) the app uses, and each row is
/// printed. Run by `scripts/statement_import_check.sh <folder>`, which sets `PAUSELY_SCREENSHOT_CHECK_DIR`; skipped
/// otherwise. On the simulator the folder is on this Mac; on an iPhone (`DEVICE=`) it is a path inside the app's own
/// container (`tmp/importcheck`), which this test empties when `PAUSELY_SCREENSHOT_CHECK_REMOVE=1`. Nothing is uploaded.
final class ScreenshotFolderCheckTests: XCTestCase {

    func testPrintsWhatTheImporterReadsInAFolder() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let folder = environment["PAUSELY_SCREENSHOT_CHECK_DIR"], !folder.isEmpty else {
            throw XCTSkip("Run by scripts/statement_import_check.sh")
        }
        // A path that is not absolute is inside the app's container: where the script put the pictures on an iPhone.
        let folderURL = folder.hasPrefix("/") ? URL(fileURLWithPath: folder)
            : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(folder, isDirectory: true)
        if environment["PAUSELY_SCREENSHOT_CHECK_REMOVE"] == "1" {
            addTeardownBlock { try? FileManager.default.removeItem(at: folderURL) }
        }
        let currency = environment["PAUSELY_SCREENSHOT_CHECK_CURRENCY"].flatMap { $0.isEmpty ? nil : $0 } ?? "USD"
        // `PAUSELY_SCREENSHOT_CHECK_NOW=2026-11-29` reads every picture as on that day (noon), so "Today" and "in 6 days"
        // read the same from one run to the next.
        let now = environment["PAUSELY_SCREENSHOT_CHECK_NOW"].flatMap(Self.noon(of:)) ?? Date()
        // `PAUSELY_SCREENSHOT_CHECK_TIMES=1` also prints how long the reader and the parser took on each picture.
        let showsTimes = environment["PAUSELY_SCREENSHOT_CHECK_TIMES"] == "1"
        let showsRawText = environment["PAUSELY_SCREENSHOT_CHECK_RAW"] == "1"
        // `PAUSELY_SCREENSHOT_CHECK_DUMP=<folder>` also writes what the reader saw in each picture, with where each run
        // of text sits, as `<picture>.json`; a folder of those files is read again without the reader (a `.json` in
        // the checked folder stands for its picture), so a change to the parser is checked against the same text. On an
        // iPhone the script passes `print`: each file is printed as one `IMPORTCHECKDUMP <name> <base64>` line instead.
        let dumpSetting = environment["PAUSELY_SCREENSHOT_CHECK_DUMP"] ?? ""
        let printsDump = dumpSetting == "print"
        let dump = dumpSetting.isEmpty || printsDump ? nil : URL(fileURLWithPath: dumpSetting)
        let pictures = try FileManager.default
            .contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)
            .filter { ["png", "jpg", "jpeg", "heic", "json"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertFalse(pictures.isEmpty, "no pictures in \(folder)")

        for picture in pictures {
            let clock = ContinuousClock()
            let readStart = clock.now
            let observations = picture.pathExtension.lowercased() == "json"
                ? try Self.observations(from: Data(contentsOf: picture))
                : try await ScreenshotOCR.recognizeText(in: Data(contentsOf: picture))
            let readTime = clock.now - readStart
            if let dump {
                try Self.json(observations).write(to: dump.appendingPathComponent(picture.lastPathComponent + ".json"))
            }
            if printsDump {
                print("IMPORTCHECKDUMP \(picture.lastPathComponent).json \(try Self.json(observations).base64EncodedString())")
            }
            let pictureCurrency = currency == "auto" ? Self.currency(forPictureNamed: picture.lastPathComponent) : currency
            let parseStart = clock.now
            let items = ScreenshotParser.parse(pages: [observations], defaultCurrency: pictureCurrency, now: now)
            let parseTime = clock.now - parseStart
            print("IMPORTCHECK \(picture.lastPathComponent) (\(pictureCurrency)): \(items.count) rows")
            if showsTimes {
                print("IMPORTCHECK   time: read \(Self.seconds(readTime)) s, parse \(Self.seconds(parseTime)) s, memory \(Self.footprintMB()) MB")
            }
            for item in items {
                // R20: "likely" starts ticked; "listed" is on the first slip but left for the person to tick.
                let state = item.isCancelled ? "ended"
                    : ScreenshotImportSupport.readyToTick(item) ? "likely"
                    : ScreenshotImportSupport.isLikely(item) ? "listed" : "other charge"
                print("IMPORTCHECK   [\(state)] \(StatementCorpus.describe([item], calendar: .billing))")
            }
            if showsRawText {
                print("IMPORTCHECK   read: \(observations.map(\.text))")
            }
        }
    }

    private static func noon(of day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.billing.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// The app's memory footprint, as iOS counts it against the app's limit.
    private static func footprintMB() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    private static func seconds(_ duration: Duration) -> String {
        String(format: "%.3f", Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18)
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
