import UIKit
import XCTest
@testable import Pausely

/// What the app copies stays on this device and leaves the clipboard after ten minutes, and nothing in the app
/// writes to the clipboard any other way.
@MainActor
final class PrivateClipboardTests: XCTestCase {

    func testCopiedTextStaysOnThisDeviceAndExpires() throws {
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let options = PrivateClipboard.options(now: now)
        XCTAssertEqual(options[.localOnly] as? Bool, true, "Universal Clipboard would hand it to a nearby Mac")
        XCTAssertEqual(options[.expirationDate] as? Date, now.addingTimeInterval(600))

        let board = try XCTUnwrap(UIPasteboard(name: UIPasteboard.Name("PrivateClipboardTests-\(UUID().uuidString)"), create: true))
        defer { UIPasteboard.remove(withName: board.name) }
        PrivateClipboard.copy("Subject\n\nCancel my plan", to: board, now: Date())
        XCTAssertEqual(board.string, "Subject\n\nCancel my plan")

        PrivateClipboard.copy("Gone", to: board, now: Date().addingTimeInterval(-PrivateClipboard.lifetime - 1))
        XCTAssertNil(board.string, "past its expiry, nothing is left to paste")
    }

    func testNothingElseWritesToTheClipboard() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = root.appendingPathComponent("Pausely")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: app.path), "Sources aren't readable from this test run")
        var writers: [String] = []
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" {
            if try String(contentsOf: file, encoding: .utf8).contains("UIPasteboard") {
                writers.append(file.lastPathComponent)
            }
        }
        XCTAssertEqual(writers, ["PrivateClipboard.swift"])
    }
}
