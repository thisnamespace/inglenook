import InglenookCore
import SwiftUI

// An event opened from anywhere on Home: to read, change, move off a clash or delete. The same wherever it is
// opened, so nothing can be done to it in one place and not in another (30 Dec 2026).

private struct OpensEvents: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var viewing: FamilyEvent?
    /// The clashes of the day on show, when it is outside the week Inglenook holds.
    let clashes: [Clash]?
    let mayDelete: Bool
    /// The form to open once the sheet that shows the event has closed: Edit, or a new time for a clash.
    @State private var next: EditorSeed?
    @State private var editor: EditorSeed?
    /// Asked for on the form, and asked about once the form has closed.
    @State private var deleteNext: FamilyEvent?
    @State private var deleting: FamilyEvent?

    func body(content: Content) -> some View {
        content
            .sheet(item: $viewing, onDismiss: {
                if let seed = next {
                    next = nil
                    editor = seed
                }
            }) { event in
                EventDetailView(event: event, onEdit: model.canChange(event) ? { next = EditorSeed(editing: event) } : nil,
                                clashes: clashes, onMove: { next = $0 })
                    .talksInFront()
            }
            .sheet(item: $editor, onDismiss: {
                if let event = deleteNext {
                    deleteNext = nil
                    deleting = event
                }
            }) { seed in
                EventEditorView(seed: seed, onDelete: delete(seed)).talksInFront()
            }
            .asksToDelete($deleting)
    }

    private func delete(_ seed: EditorSeed) -> (() -> Void)? {
        guard mayDelete, let event = seed.existing else { return nil }
        return { deleteNext = event }
    }
}

/// Deleting an event always takes a second tap: a shared calendar loses it on every device too. Then what
/// happened, at the foot of the screen, with Undo: Apple's Calendar has no bin.
private struct AsksToDeleteEvent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var deleting: FamilyEvent?
    /// After a delete or its Undo, for a screen that holds a week of its own.
    let after: () -> Void
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            // An alert, as Erase is, so there is a Cancel on an iPhone too.
            .alert("Delete \(deleting?.title ?? "event")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                   presenting: deleting) { event in
                Button("Cancel", role: .cancel) {}
                // The same event in several calendars: one card offers every copy Inglenook may
                // change, and still waits for this tap (rule 4).
                let copies = event.changeableCopies.count
                if copies > 1 {
                    Button("Delete all \(copies) copies", role: .destructive) { delete(event, allCopies: true) }
                }
                let repeats = model.eventRepeats(id: event.id)
                Button(copies > 1 ? "Delete only from \(event.calendarTitle.isEmpty ? "this calendar" : event.calendarTitle)"
                       : repeats ? EventSpan.thisEvent.title(deleting: true) : "Delete event", role: .destructive) { delete(event) }
                // A repeating event: this and later ones, from the calendar it is in. No Undo follows.
                if repeats {
                    Button(EventSpan.futureEvents.title(deleting: true), role: .destructive) { delete(event, span: .futureEvents) }
                }
            } message: { event in
                Text(reach(of: event))
            }
            .resultBanner($message, undo: undo)
    }

    private func delete(_ event: FamilyEvent, allCopies: Bool = false, span: EventSpan = .thisEvent) {
        Task {
            message = await model.deleteEvent(event, allCopies: allCopies, span: span)
            after()
        }
    }

    /// Undo, while the banner is still the one about the event just deleted.
    private var undo: (() -> Void)? {
        guard let deleted = model.deletedEvent, deleted.message == message else { return nil }
        return {
            Task {
                let result = await model.undoDeleteEvent()
                after()
                message = result
            }
        }
    }

    /// Where a delete reaches. What happens to a series is said only for an event that is one of a
    /// series, and copies in calendars Inglenook can't change are said to stay.
    private func reach(of event: FamilyEvent) -> String {
        var text: String
        if event.changeableCopies.count > 1 {
            text = "It's in \(EventRowStyle.list(event.changeableCopies.map(\.calendarTitle))). It goes from each calendar you choose, on every device that shares it."
        } else {
            text = "It goes from \(event.calendarTitle.isEmpty ? "its calendar" : event.calendarTitle), on every device that shares it."
        }
        let fixed = event.fixedCopies.map(\.calendarTitle).filter { !$0.isEmpty }
        if !fixed.isEmpty {
            text += " \(EventRowStyle.list(fixed)) can't be changed from here, so \(fixed.count == 1 ? "its copy stays" : "their copies stay")."
        }
        if model.eventRepeats(id: event.id) { text += " " + EventSpan.question(deleting: true, changesRepeat: false) }
        return text
    }
}

extension View {
    /// Opens the event set here to read, with Edit, Move on a clash, and Delete on its form.
    /// - Parameter mayDelete: false where there is no room at the foot for what was deleted and its Undo.
    func opensEvents(_ viewing: Binding<FamilyEvent?>, clashes: [Clash]? = nil, mayDelete: Bool = true) -> some View {
        modifier(OpensEvents(viewing: viewing, clashes: clashes, mayDelete: mayDelete))
    }

    /// Asks before the event set here is deleted, then says what happened, with Undo.
    func asksToDelete(_ deleting: Binding<FamilyEvent?>, after: @escaping () -> Void = {}) -> some View {
        modifier(AsksToDeleteEvent(deleting: deleting, after: after))
    }
}
