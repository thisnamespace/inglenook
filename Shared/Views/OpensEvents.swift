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

    func body(content: Content) -> some View {
        content
            .sheet(item: $viewing) { event in
                EventDetailView(event: event, mayChange: model.canChange(event), clashes: clashes,
                                onDelete: mayDelete ? { model.delete($0) } : nil)
                    .talksInFront()
            }
    }
}

/// An event to delete, once the person has said yes to it, and how much of it.
struct EventDelete {
    let event: FamilyEvent
    /// Each copy of it, where it is in several calendars Inglenook may change.
    var allCopies = false
    /// For one that repeats: only this one, or this and later ones.
    var span: EventSpan = .thisEvent
}

/// Deleting an event always takes a second tap: a shared calendar loses it on every device too. It is asked over
/// wherever Delete was tapped, so Cancel leaves you there.
private struct AsksToDeleteEvent: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var deleting: FamilyEvent?
    let delete: (EventDelete) -> Void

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
                    Button("Delete all \(copies) copies", role: .destructive) { delete(EventDelete(event: event, allCopies: true)) }
                }
                let repeats = model.eventRepeats(id: event.id)
                Button(copies > 1 ? "Delete only from \(event.calendarTitle.isEmpty ? "this calendar" : event.calendarTitle)"
                       : repeats ? EventSpan.thisEvent.title(deleting: true) : "Delete event", role: .destructive) { delete(EventDelete(event: event)) }
                // A repeating event: this and later ones, from the calendar it is in. No Undo follows.
                if repeats {
                    Button(EventSpan.futureEvents.title(deleting: true), role: .destructive) { delete(EventDelete(event: event, span: .futureEvents)) }
                }
            } message: { event in
                Text(reach(of: event))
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
        let asked = event.changeableCopies.count > 1 ? event.changeableCopies.map(\.id) : [event.id]
        if let back = model.whatComesBack(asked) { text += " " + back }
        return text
    }
}

extension View {
    /// Opens the event set here to read, with Edit, Move on a clash, and Delete. The screen has `saysWhatHappened` too,
    /// for what was saved or deleted there.
    /// - Parameter mayDelete: false where there is no room at the foot for what was deleted and its Undo.
    func opensEvents(_ viewing: Binding<FamilyEvent?>, clashes: [Clash]? = nil, mayDelete: Bool = true) -> some View {
        modifier(OpensEvents(viewing: viewing, clashes: clashes, mayDelete: mayDelete))
    }

    /// Asks before the event set here is deleted, and calls `delete` with how much of it once that is said.
    func asksToDelete(_ deleting: Binding<FamilyEvent?>, delete: @escaping (EventDelete) -> Void) -> some View {
        modifier(AsksToDeleteEvent(deleting: deleting, delete: delete))
    }
}
