import SwiftUI
import UniformTypeIdentifiers

/// Everything Inglenook copies goes this way: to this device only, not the person's others, and gone after a
/// while (security review, 28 Dec 2026).
@MainActor
enum Clipboard {
    static func copy(_ text: String, for seconds: TimeInterval = 120) {
        #if os(iOS)
        UIPasteboard.general.setItems([[UTType.plainText.identifier: text]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(seconds)])
        #else
        let board = NSPasteboard.general
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(text, forType: .string)
        // Clipboard managers that follow this mark don't keep it.
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        // A Mac's clipboard has no time limit of its own. Cleared only if nothing else was copied since.
        let count = board.changeCount
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if NSPasteboard.general.changeCount == count { NSPasteboard.general.clearContents() }
        }
        #endif
    }
}
