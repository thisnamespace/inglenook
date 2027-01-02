import InglenookCore
import SwiftUI

/// Deleting a reminder always takes a second tap, as it does for an event: iOS doesn't say whether its list is shared, and a
/// shared list loses it on everyone's phone (rule 4).
/// From its row or its form, the same question. What happened is said by `AppModel.deleteReminder`, with Undo.
private struct AsksToDeleteReminder: ViewModifier {
    @Environment(AppModel.self) private var model
    let reminder: FamilyReminder?
    @Binding var isAsking: Bool
    let delete: () -> Void

    func body(content: Content) -> some View {
        // An alert, not a dialog: on an iPhone a dialog has no Cancel.
        content.alert("Delete \(reminder?.title ?? "reminder")?", isPresented: $isAsking) {
            Button("Cancel", role: .cancel) {}
            Button("Delete reminder", role: .destructive, action: delete)
        } message: {
            Text(reach)
        }
    }

    private var reach: String {
        guard let reminder else { return "" }
        let list = reminder.listTitle.isEmpty ? "its list" : reminder.listTitle
        let text = "It goes from \(list), on every device that shares it."
        let all = reminder.repeats == .never ? text : text + " It repeats, and every repeat goes with it."
        return all + (model.saysNoCopyKept ? " Inglenook can't save just now, so it can't be put back later." : " " + DeletedThings.beside)
    }
}

extension View {
    /// Asks before `reminder` is deleted, and calls `delete` once that is said. Nil for a form with none to delete.
    func asksToDelete(_ reminder: FamilyReminder?, isAsking: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        modifier(AsksToDeleteReminder(reminder: reminder, isAsking: isAsking, delete: delete))
    }
}
