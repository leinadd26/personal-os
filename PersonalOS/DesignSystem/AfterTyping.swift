import SwiftUI
import UIKit

/// Runs a change that takes the text field being typed in off the screen.
///
/// The keyboard has to let go of the field first. If the field disappears while the system is still
/// updating its focus, UIKit aborts the app with an exception.
@MainActor
func afterTyping(_ isTyping: Bool, _ change: @escaping @MainActor () -> Void) {
    guard isTyping else { return change() }
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    Task {
        try? await Task.sleep(for: .milliseconds(150))
        change()
    }
}
