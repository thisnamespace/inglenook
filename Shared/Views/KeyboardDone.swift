import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Puts the keyboard away, whatever has it. Nothing on a Mac.
@MainActor
func putKeyboardAway() {
    #if os(iOS)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #endif
}

/// The input mode of whatever the person is typing in: a language, such as "en-GB", or "dictation" while the keyboard
/// dictates. Nil when iOS doesn't say, and on a Mac. Newer keyboards dictate and type at once and may go on giving the
/// language, so only "dictation" means anything (`PasteGuess`).
@MainActor
func keyboardInputMode() -> String? {
    #if os(iOS)
    UIResponder.answered = nil
    UIApplication.shared.sendAction(#selector(UIResponder.answersForInglenook), to: nil, from: nil, for: nil)
    return UIResponder.answered?.textInputMode?.primaryLanguage
    #else
    return nil
    #endif
}

#if os(iOS)
extension UIResponder {
    /// The first responder, as an action sent to nobody finds it.
    fileprivate static weak var answered: UIResponder?

    @objc fileprivate func answersForInglenook() { UIResponder.answered = self }
}
#endif

extension View {
    /// A Done button above a number pad, which has no return key: without it, the keys covered the
    /// rows below until the form was scrolled (a bill's Notice, simulator check, 28 Dec 2026).
    /// Once for each form, never on each field: two fields with it showed two buttons (30 Dec 2026).
    func numberPadDone() -> some View {
        #if os(iOS)
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done", action: putKeyboardAway)
            }
        }
        #else
        self
        #endif
    }
}
