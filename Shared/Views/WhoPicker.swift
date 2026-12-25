import InglenookCore
import SwiftUI

/// Who an event or reminder is for, on its form. Choosing a person picks the calendar or list
/// that is theirs, and Everyone one that is no one's. Choosing a calendar by hand shows whose it
/// is here. A person with no calendar of their own leaves the calendar as it was, and the form's
/// footer says so. Read from the names already given to calendars and lists: nothing is kept.
struct WhoPicker: View {
    let matcher: FormWhoMatcher
    @Binding var calendarID: String
    @Binding var unmatched: FormWho?
    /// The device's default calendar or list, taken for Everyone when it is no one's.
    let preferred: String?

    var body: some View {
        // Only once the family has people: Everyone alone says nothing.
        if !matcher.people.isEmpty {
            whoRow
        }
    }

    private var shown: FormWho { unmatched ?? matcher.who(forCalendar: calendarID) }

    private var whoRow: some View {
        // A name handed to the form that is no one in the family is still offered, so the row shows it.
        let choices = matcher.choices.contains(shown) ? matcher.choices : matcher.choices + [shown]
        return Picker("Who", selection: Binding(get: { shown }, set: choose)) {
            ForEach(choices, id: \.self) { who in
                Text(who.label).tag(who)
            }
        }
    }

    private func choose(_ who: FormWho) {
        if let id = matcher.calendar(for: who, current: calendarID, preferred: preferred) {
            calendarID = id
            unmatched = nil
        } else {
            unmatched = who
        }
    }
}
