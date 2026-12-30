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
