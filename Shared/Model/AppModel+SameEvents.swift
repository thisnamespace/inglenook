import Foundation
import InglenookCore

/// The same event in several calendars, shown once (`SameEvent`), and subscribed calendars that
/// hold the same events, of which Inglenook uses one (`HolidayCalendars`). Both change only what
/// Inglenook shows, so neither waits for a tap: nothing in Calendar changes. The choice of hidden
/// calendars is kept in the vault as identifiers only, and listed in Settings, Calendars (rule 6).
extension AppModel {
    /// Compares the subscribed calendars, once a day at most, and hides any that hold the same
    /// events as another. One the family showed again stays shown. A calendar no longer on the
    /// device is dropped from the choice.
    func chooseHolidayCalendars(now: Date = Date()) {
        guard state == .unlocked, vault.policy.grant(for: .calendar).access >= .read else { return }
        #if DEBUG
        if isUITest { return }
        #endif
        if let last = holidayCalendarsChecked, Calendar.current.isDate(last, inSameDayAs: now) { return }
        holidayCalendarsChecked = now
        let facts = sources.holidayCalendarFacts(now: now, personTags: vault.personTags)
        guard !facts.calendars.isEmpty else { return }
        var next = vault.hiddenCalendars
        next.keepOnly(Set(facts.calendars.map(\.id)))
        // A calendar with a person is theirs, and is never hidden by itself.
        next.adopt(HolidayCalendars.choose(facts.calendars, events: facts.events, personTags: vault.personTags))
        if next != vault.hiddenCalendars { update { $0.hiddenCalendars = next } }
    }

    /// The hidden calendars, by title, each with the title of the one kept in its place. Read live.
    var hiddenCalendarRows: [HiddenCalendarRow] {
        let titles = sources.eventCalendarTitles()
        return vault.hiddenCalendars.hidden
            .map { HiddenCalendarRow(id: $0.key, title: titles[$0.key] ?? "A calendar", keptTitle: titles[$0.value] ?? "another calendar") }
            .sorted { ($0.title, $0.id) < ($1.title, $1.id) }
    }

    /// The one note about calendars just hidden: "Using UK Holidays, and hiding Bank Holidays and
    /// Holidays in the UK here, which have the same holidays." Nil once told.
    var hiddenCalendarsNote: String? {
        let ids = vault.hiddenCalendars.toTell.filter { vault.hiddenCalendars.hidden[$0] != nil }
        guard !ids.isEmpty else { return nil }
        let titles = sources.eventCalendarTitles()
        let hidden = ids.map { titles[$0] ?? "a calendar" }
        let kept = Set(ids.compactMap { vault.hiddenCalendars.hidden[$0] }).map { titles[$0] ?? "another calendar" }.sorted()
        let these = hidden.count == 1 ? "It has" : "They have"
        return "Inglenook is using \(EventRowStyle.list(kept)) and hiding \(EventRowStyle.list(hidden.sorted())) here. "
            + "\(these) the same events. Nothing in Calendar has changed."
    }

    /// Undo on the note: every calendar it told of is shown again.
    func undoHiddenCalendars() async {
        update { $0.hiddenCalendars.undoNote() }
        await refresh()
    }

    /// OK on the note.
    func hiddenCalendarsTold() {
        update { $0.hiddenCalendars.told() }
    }

    /// Show again, in Settings, Calendars.
    func showCalendarAgain(_ id: String) async {
        update { $0.hiddenCalendars.showAgain(id) }
        await refresh()
    }
}

/// A calendar hidden in Inglenook, as Settings lists it.
struct HiddenCalendarRow: Identifiable, Hashable {
    let id: String
    let title: String
    let keptTitle: String
}
