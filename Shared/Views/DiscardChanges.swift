import SwiftUI

/// A form with typed changes asks before they are thrown away. Cancel asks first, and a swipe down
/// is held while anything differs from how the form opened. With nothing changed, Cancel just
/// closes, as before. The words are the recipe form's, which asked first.
private struct AsksBeforeDiscarding: ViewModifier {
    let hasChanges: Bool
    @Binding var isAsking: Bool
    let discard: () -> Void

    func body(content: Content) -> some View {
        content
            .interactiveDismissDisabled(hasChanges)
            .confirmationDialog("Discard what you changed?", isPresented: $isAsking, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive, action: discard)
                Button("Keep editing", role: .cancel) {}
            }
    }
}

extension View {
    /// Holds a swipe down while `hasChanges`, and asks Discard changes or Keep editing while
    /// `isAsking`. Cancel sets `isAsking` when there are changes, and calls `discard` when there
    /// are none.
    func asksBeforeDiscarding(_ hasChanges: Bool, isAsking: Binding<Bool>, discard: @escaping () -> Void) -> some View {
        modifier(AsksBeforeDiscarding(hasChanges: hasChanges, isAsking: isAsking, discard: discard))
    }
}

/// Cancel on a form: closes at once with nothing changed, and asks first with changes.
struct DiscardingCancelButton: View {
    let hasChanges: Bool
    @Binding var isAsking: Bool
    let discard: () -> Void

    var body: some View {
        Button("Cancel") {
            if hasChanges { isAsking = true } else { discard() }
        }
    }
}
