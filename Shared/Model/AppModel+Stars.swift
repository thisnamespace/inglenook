import Foundation
import InglenookCore

/// Chore stars. Plain code on the vault: no brain sees them (decision 4, 14 Dec 2026), and
/// Inglenook never suggests a reward or buys one.
extension AppModel {
    /// Awards a ticked chore's stars, once a day, when its person collects them.
    func awardStars(for reminder: FamilyReminder, at date: Date = Date()) {
        var book = vault.stars
        guard let award = book.award(for: reminder.id, person: reminder.person, on: date, calendar: .current) else { return }
        update { $0.stars = book }
        lastStar = award
    }

    /// Takes back the stars of the last tick.
    func undoStar(_ award: StarAward) {
        update { $0.stars.undoAward(choreID: award.choreID, day: award.day) }
        if lastStar?.id == award.id { lastStar = nil }
    }

    func setStars(_ change: (inout StarBook) -> Void) {
        var book = vault.stars
        change(&book)
        guard book != vault.stars else { return }
        update { $0.stars = book }
    }

    /// "★ 12 of 20: Cinema trip", "★ 12", or nil when this person doesn't collect stars.
    func starLine(for person: String?) -> String? {
        guard let person, vault.stars.collects(person) else { return nil }
        let book = vault.stars
        if let goal = book.goal(for: person), let progress = book.progress(for: person) {
            return "★ \(progress): \(goal.name)"
        }
        return "★ \(book.total(for: person))"
    }

    /// The chores of people who collect stars, for setting what each is worth.
    var starChores: [FamilyReminder] {
        reminders.filter { $0.isChore && vault.stars.collects($0.person) }
            .sorted { ($0.person ?? "", $0.title) < ($1.person ?? "", $1.title) }
    }
}
