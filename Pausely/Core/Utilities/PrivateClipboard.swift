import UIKit
import UniformTypeIdentifiers

/// Copying something personal (a cancellation email names the person and their account): it stays on this
/// device, so Universal Clipboard does not hand it to a nearby Mac or iPad, and it is gone from the clipboard
/// after ten minutes, long enough to paste it into Mail. The only way the app writes to the clipboard
/// (`PrivateClipboardTests` holds that).
@MainActor
enum PrivateClipboard {
    static let lifetime: TimeInterval = 10 * 60

    static func options(now: Date = Date()) -> [UIPasteboard.OptionsKey: Any] {
        [.localOnly: true, .expirationDate: now.addingTimeInterval(lifetime)]
    }

    static func copy(_ text: String, to pasteboard: UIPasteboard = .general, now: Date = Date()) {
        pasteboard.setItems([[UTType.utf8PlainText.identifier: text]], options: options(now: now))
    }
}
