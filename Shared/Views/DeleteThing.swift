import InglenookCore
import SwiftUI

// Deleting something of Inglenook's own (`Deletion`, Pip's decision, 2 Jan 2027). One tap, with Undo at the foot of the screen
// and 30 days in Recently deleted. It asks first only where `AppModel.asksFirst` says why: it is on someone else's phone too,
// or it can't be put back.

/// Deletes `things` as soon as there are any, or asks first and then does.
private struct DeletesThings: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var things: [Deletion]
    let after: () -> Void
    @State private var why: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: things) { _, new in
                guard !new.isEmpty else { return }
                if let reason = new.lazy.compactMap(model.asksFirst).first { why = reason } else { go() }
            }
            // An alert, so there is a Cancel on an iPhone too (Michael, 29 Dec 2026).
            .alert(things.count > 1 ? "Delete them?" : "Delete it?", isPresented: Binding(get: { why != nil }, set: { if !$0 { why = nil } }), presenting: why) { _ in
                Button("Cancel", role: .cancel) { things = [] }
                Button("Delete", role: .destructive, action: go)
            } message: { Text($0) }
    }

    private func go() {
        let gone = things
        things = []
        why = nil
        // The page closes first: some show nothing once their thing has gone.
        after()
        model.delete(gone)
    }
}

extension View {
    /// Deletes what is put in `things`, asking first only where it has to. For a swipe or a menu on a row.
    func deletesThings(_ things: Binding<[Deletion]>, after: @escaping () -> Void = {}) -> some View {
        modifier(DeletesThings(things: things, after: after))
    }
}

/// Delete, at the foot of a thing's own page.
struct DeleteThingButton: View {
    let title: String
    let what: Deletion
    let after: () -> Void
    @State private var things: [Deletion] = []

    init(_ title: String, _ what: Deletion, after: @escaping () -> Void = {}) {
        self.title = title
        self.what = what
        self.after = after
    }

    var body: some View {
        DangerButton(title) { things = [what] }
            .accessibilityHint(DeletedThings.beside)
            .deletesThings($things, after: after)
    }
}
