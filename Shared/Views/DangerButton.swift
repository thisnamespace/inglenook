import SwiftUI

/// A row in a list or a form that deletes, clears or takes something away: `Button(_:role:)` with `.destructive`, in the
/// brand's own red. The system's red falls short of the 4.5 to 1 on a card that a line of this size needs, and the
/// accessibility audit says so. Dialogs, alerts, menus and swipes draw their own, so they keep the plain button.
struct DangerButton: View {
    @Environment(\.isEnabled) private var isEnabled
    private let title: String
    private let sharesRow: Bool
    private let action: @MainActor () -> Void

    /// - Parameter sharesRow: it is one of several things in its row, with a tap of its own, so it has the height for one.
    init(_ title: String, sharesRow: Bool = false, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.sharesRow = sharesRow
        self.action = action
    }

    var body: some View {
        Button(role: .destructive, action: action) {
            // Its own colour stays when the button is off, so that is said here.
            let words = Text(title).foregroundStyle(isEnabled ? Brand.danger : Brand.inkMuted)
            if sharesRow { words.tapHeight() } else { words }
        }
    }
}

extension View {
    /// For the words of a button with other things in its row, inside its label: 44 points to tap. The same frame put on
    /// the button itself makes room round it and leaves only the words to tap.
    func tapHeight() -> some View {
        frame(minHeight: 44).contentShape(Rectangle())
    }
}
