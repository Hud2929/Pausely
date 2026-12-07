import SwiftUI
import UIKit

extension View {
    /// "Done" over the keyboard, for a form. It puts the keyboard away whichever field has it.
    /// Put it inside the form's navigation: on a page that holds its own, from outside, it is never shown.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { Keyboard.putAway() }
                    .foregroundStyle(Color.inkText)
            }
        }
    }
}

/// The keyboard, whichever field holds it.
///
/// Each form's "Done" used to let go of the fields the form keeps focus for (the name, the amount)
/// and nothing else. `InkTextField` keeps its own focus, so with "Billed to" or "Notes" typed in,
/// Done did nothing (the owner, 2026-12-06: "the dead 'done' button in adding subscriptions").
/// Asking whichever field has the keyboard to let go reaches every field, and SwiftUI clears the
/// form's own focus with it.
@MainActor
enum Keyboard {
    static func putAway() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}
