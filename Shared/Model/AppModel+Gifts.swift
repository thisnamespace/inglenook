import Foundation
import InglenookCore

/// Gift ideas and collections (Michael, 26 Dec 2026). Both are the family's own entries, in the vault
/// only. No brain, notification, widget or Mac app is given either.
extension AppModel {
    /// The first birthday or Christmas worth a word, from the birthdays added here and the calendar's,
    /// read live. Nil with none, or once each was put away.
    var giftPrompt: GiftPrompt? {
        guard state == .unlocked, !vault.gifts.people.isEmpty else { return nil }
        let ids = sources.birthdayCalendarIDs()
        // Three weeks ahead: the week that is held would leave no time to get anything.
        let birthdays = (dayDesk.occasions + events).filter { NudgeBuilder.isBirthday($0, birthdayCalendarIDs: ids) }
            .map { CalendarBirthday(title: $0.title, date: $0.start) }
        return GiftPrompts.due(vault.gifts, calendarBirthdays: birthdays, now: HomeClock.now).first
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
            return ((build.all.isEmpty ? "Corrected names in " : "Added to ") + "\(build.owner.name)'s \(build.name). It's on their page in People.", .restoreCollection(id: made.id, before: made.before))
        } catch let problem as CollectionBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }
}
