import Foundation
import InglenookCore

/// Chore stars. Plain code on the vault: no brain sees totals, rewards or awards (decision 4, 14 Dec
/// 2026; a brain may suggest a new chore's stars, 27 Dec 2026), and
/// Inglenook never suggests a reward or buys one.
extension AppModel {
    /// Awards a ticked chore's stars, once a day, when its person collects them.
    func awardStars(for reminder: FamilyReminder, at date: Date = Date()) {
        var book = vault.stars
        // Asked for before the star is written, unless its tick already asked: a chore finished with its timer.
        if !stickerDesk.asked.contains(reminder.id) { askForSticker(reminder, at: date) }
        guard let award = book.award(for: reminder.id, person: reminder.person, on: date, calendar: .current) else { return }
        update { $0.setStars(book) }
        lastStar = award
    }

    /// Takes back the stars of the last tick.
    func undoStar(_ award: StarAward) {
        setStars { $0.undoAward(choreID: award.choreID, day: award.day) }
        if lastStar?.id == award.id { lastStar = nil }
    }

    func setStars(_ change: (inout StarBook) -> Void) {
        var book = vault.stars
        change(&book)
        guard book != vault.stars else { return }
        update { $0.setStars(book) }
    }

    /// Trades a child's stars for a reward, once the phone's owner agrees with Face ID or the
    /// passcode: the child may be the one holding it. Nil when they didn't, or there aren't enough.
    func tradeStars(for reward: StarReward, by person: String) async -> StarTrade? {
        guard vault.stars.needed(for: reward, by: person) == 0 else { return nil }
        if !isUITest {
            guard await KeyVault.ownerAgrees(to: "Let \(person) trade \(StarWords.count(reward.stars)) for \(reward.name)") else { return nil }
        }
        // It may have locked, or the list may have changed, while Face ID was asked for.
        guard state == .unlocked else { return nil }
        var book = vault.stars
        guard let trade = book.trade(reward.id, for: person, on: Date(), calendar: .current) else { return nil }
        update { $0.setStars(book) }
        return trade
    }

    /// "17, 3 more for Cinema trip", "12", or nil when this person doesn't collect stars. What is
    /// left comes first, as on the child's own screen.
    func starLine(for person: String?) -> String? {
        guard let person, vault.stars.collects(person) else { return nil }
        let book = vault.stars
        if let left = book.left(for: person) {
            return "\(book.total(for: person)), \(left)"
        }
        return "\(book.total(for: person))"
    }

    /// The chores of people who collect stars, for setting what each is worth.
    var starChores: [FamilyReminder] {
        reminders.filter { $0.isChore && vault.stars.collects($0.person) }
            .sorted { ($0.person ?? "", $0.title) < ($1.person ?? "", $1.title) }
    }
}
