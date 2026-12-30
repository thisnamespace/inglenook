import Foundation
import InglenookCore

/// The days that matter: what a letter or an email asks for, held against the calendar as it is now
/// (`EventMatcher`). Read live, and nothing of it is kept (rule 6).
extension AppModel {
    /// The event something found is about, or nil with Calendars off or nothing like it in the four weeks either side.
    func eventMatching(_ found: FoundDay) -> EventMatch? {
        guard state == .unlocked, vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return nil }
        let calendar = Calendar.current, day = calendar.startOfDay(for: found.start)
        guard let from = calendar.date(byAdding: .day, value: -EventMatcher.furthestDays, to: day),
              let to = calendar.date(byAdding: .day, value: EventMatcher.furthestDays + 1, to: day) else { return nil }
        return EventMatcher.match(found, in: events(from: from, to: to), people: vault.people,
                                  repeats: { self.eventRepeats(id: $0.id) }, calendar: calendar)
    }

    /// Changes this phone's evenings, and brings what is waiting to come into line.
    func setEvening(_ change: (inout EveningSettings) -> Void) {
        var evening = vault.daysThatMatter.evening
        change(&evening)
        guard evening != vault.daysThatMatter.evening else { return }
        let asks = evening.tomorrowAt != nil && vault.daysThatMatter.evening.tomorrowAt == nil && !isUITest
        update { $0.daysThatMatter.evening = evening }
        Task {
            // The line is a notification, so iOS asks the first time.
            if asks { _ = await BriefingScheduler.requestPermission() }
            await syncBriefing()
        }
    }

    // MARK: For a sitter

    var sitterPage: SitterPage {
        SitterPage(sheet: vault.daysThatMatter.sitter, profiles: vault.profiles.people, now: Date(), calendar: .current)
    }

    /// Shows the sheet and nothing else. Whatever was being said or listened to stops first, since it isn't for them.
    func showSitter(_ page: SitterPage) {
        AnswerSpeaker.shared.stop()
        #if os(iOS)
        Task { await HandsFreeCall.shared.end() }
        #endif
        closeMoney()
        dayDesk.sitter = page
    }

    /// The only way out of it: Inglenook locks, so what comes next is Face ID and not the family's things.
    func endSitter() {
        lockNow()
        #if DEBUG
        lockForTest()
        #endif
        dayDesk.sitter = nil
    }

    /// Tonight's line about tomorrow, at the level it would come at.
    var tomorrowPreview: String? {
        TomorrowLine.text(evening: Date(), events: eventsForOthers, level: vault.lockScreenSettings.level, calendar: .current)
    }

    /// Tomorrow's booked visits, for the line on Home the day before.
    var visitsTomorrow: [FamilyEvent] {
        guard vault.policy.allows(.read, on: .calendar),
              let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) else { return [] }
        return BookedVisits.on(tomorrow, in: events, calendar: .current)
    }
}
