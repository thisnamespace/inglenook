import Foundation
import InglenookCore

/// People who visit (Michael, 29 Dec 2026). Plain code on what the vault holds and the calendar read live.
/// Nothing about a visitor goes to a brain, the widget, a notification, Siri or another device.
extension AppModel {
    /// The home day's one card about a visit, or nil.
    var visitCard: VisitCard? {
        guard state == .unlocked, !vault.visitors.people.isEmpty else { return nil }
        return vault.visitCard(events: visitEvents, now: HomeClock.now, calendar: .current)
    }

    /// The card a home with visitors off it still has: an allergy warning, or nil.
    var visitWarning: VisitCard? {
        guard state == .unlocked, !vault.visitors.people.isEmpty else { return nil }
        return vault.visitWarning(now: HomeClock.now, calendar: .current)
    }

    /// The next week's events, or none with Calendars off.
    private var visitEvents: [FamilyEvent] { vault.policy.allows(.read, on: .calendar) ? events : [] }

    /// Events that may mean this visitor is coming.
    func visitOffers(for id: Visitor.ID) -> [VisitOffer] {
        vault.visitOffers(in: visitEvents, now: HomeClock.now, calendar: .current).filter { $0.visitorID == id }
    }

    /// The last three months of events, read live to count the days someone came. Held only by the page asking.
    func pastEventsForVisits(now: Date = Date()) -> [FamilyEvent] {
        guard vault.policy.learning.mode(for: .visits) != .off,
              let start = Calendar.current.date(byAdding: .day, value: -VisitorBook.lookBackDays, to: now) else { return [] }
        return events(from: start, to: now)
    }

    /// Gets ready for a visit on the user's tap, and says what was done.
    func getReady(_ id: Visit.ID, adding names: [String], eating: Set<String>) -> String {
        var added: [String] = []
        update { added = $0.getReady(id, adding: names, eating: eating) }
        syncMealsOutside()
        switch added.count {
        case 0: return "Ready. Nothing was added to the shopping list."
        case 1: return "Added \(added[0]) to the shopping list."
        default: return "Added \(added.count) things to the shopping list."
        }
    }

    // MARK: From Ask. Reached only after `ActionValidator` (rule 4).

    /// The card's words for a visit a brain put forward, or why it can't be shown.
    func visitSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            return .success(try VisitBuild(from: action.arguments, book: vault.visitors, now: Date(), calendar: .current)
                .sentence(calendar: .current))
        } catch {
            return .failure(PastedRefusal("\(who) \((error as? VisitBuild.Problem)?.reason ?? "sent a visit Inglenook can't read")"))
        }
    }

    /// Puts the visit down, once it was confirmed. Getting ready for it is offered separately, for a tap of its own.
    func performVisit(_ action: ProposedAction) throws -> String {
        do {
            let build = try VisitBuild(from: action.arguments, book: vault.visitors, now: Date(), calendar: .current)
            var book = vault.visitors
            try book.coming(build.visitor.id, on: build.day, now: Date(), calendar: .current)
            update { $0.visitors = book }
            return build.done(calendar: .current)
        } catch let problem as VisitBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }
}
