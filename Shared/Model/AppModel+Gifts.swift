import Foundation
import InglenookCore

/// Gift ideas and collections (Michael, 26 Dec 2026). Both are the family's own entries, in the vault
/// only. No brain, notification, widget or Mac app is given either.
extension AppModel {
    /// The first birthday or Christmas worth a word, from the birthdays added here and the calendar's,
    /// read live. Nil with none, or once each was put away.
    var giftPrompt: GiftPrompt? {
        guard state == .unlocked, !vault.gifts.people.isEmpty else { return nil }
        return GiftPrompts.due(vault.gifts, calendarBirthdays: calendarBirthdays, now: HomeClock.now).first
    }

    /// The birthdays on the calendar in the next three weeks: the week that is held would leave no time to get anything.
    private var calendarBirthdays: [CalendarBirthday] {
        let ids = sources.birthdayCalendarIDs()
        return (dayDesk.occasions + events).filter { NudgeBuilder.isBirthday($0, birthdayCalendarIDs: ids) }
            .map { CalendarBirthday(title: $0.title, date: $0.start) }
    }

    /// Someone's birthday as the calendar has it, for their page of ideas when none was added there. Read live, never kept.
    func birthdayOnCalendar(of person: GiftPerson) -> Date? {
        GiftPrompts.onCalendar(person, in: vault.gifts, birthdays: calendarBirthdays, now: HomeClock.now)
    }

    /// Someone's collections, by their profile or, without one, their name.
    func collections(for profile: FamilyProfile) -> [ItemCollection] {
        vault.collections.collections.filter { $0.profileID == profile.id || ($0.profileID == nil && $0.owner == profile.name) }
    }

    /// Adds what a brain drafted for a collection, once it was confirmed. Reached only after
    /// `ActionValidator` (rule 4).
    func performCollection(_ action: ProposedAction) throws -> (message: String, undo: UndoStep?) {
        do {
            let build = try CollectionBuild(from: action.arguments, profiles: vault.profiles)
            var book = vault.collections
            let made = try build.apply(to: &book)
            update { $0.collections = book }
            return ((build.all.isEmpty ? "Corrected names in " : "Added to ") + "\(Possessive.of(build.owner.name)) \(build.name). It's on their page in People.", .restoreCollection(id: made.id, before: made.before))
        } catch let problem as CollectionBuild.Problem {
            throw DeviceSourceError.invalid("The AI \(problem.reason).")
        }
    }
}
