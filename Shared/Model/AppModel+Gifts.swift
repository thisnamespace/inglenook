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
        let birthdays = events.filter { NudgeBuilder.isBirthday($0, birthdayCalendarIDs: ids) }
            .map { CalendarBirthday(title: $0.title, date: $0.start) }
        return GiftPrompts.due(vault.gifts, calendarBirthdays: birthdays).first
    }

    /// Someone's collections, by their profile or, without one, their name.
    func collections(for profile: FamilyProfile) -> [ItemCollection] {
        vault.collections.collections.filter { $0.profileID == profile.id || ($0.profileID == nil && $0.owner == profile.name) }
    }
}
