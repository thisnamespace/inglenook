import Foundation
import InglenookCore

/// What home has to show now, for home itself and for the notes in Edit home. Plain code on what is held
/// already (rule 12): nothing new is read, and only the arrangement is kept (`HomeLayout`).
extension AppModel {
    /// Today's to-dos and the late ones, with a tick still on show until its moment is over.
    func homeToDos(now: Date) -> [FamilyReminder] {
        let board = toDoBoard()
        return ticks.listed(board.items(.overdue) + board.items(.today), now: now)
    }

    func aroundTheHouse(now: Date) -> AroundTheHouse {
        AroundTheHouse(aroundTheHouseState, now: now, calendar: .current)
    }

    /// Every part with something to show, on home or not.
    func homeHolds(house: AroundTheHouse, now: Date) -> Set<HomePart> {
        // Today always says something, if only that there is nothing on.
        var parts: Set<HomePart> = [.today]
        if vault.policy.allows(.read, on: .calendar) {
            parts.insert(.week)
            let day = HomeDay(WeekStrip.events(events, on: Calendar.current.startOfDay(for: now), calendar: .current), now: now)
            if HomeAhead(after: day, events: events, now: now, calendar: .current) != nil { parts.insert(.coming) }
        }
        if !homeToDos(now: now).isEmpty { parts.insert(.toDos) }
        if !checkInsToday.isEmpty { parts.insert(.checkIns) }
        if visitCard != nil { parts.insert(.visitors) }
        if !houseNow(now: now).isEmpty { parts.insert(.house) }
        if !aimsShowing(now: now).isEmpty || hasStepsFromOthers(now: now) { parts.insert(.aims) }
        if stepsOn || standingOn { parts.insert(.movement) }
        if extraSupport.has(.sitWithMe) || (extraSupport.has(.roughDay) && !roughDayProposal(now: now).isEmpty) { parts.insert(.support) }
        return parts.union(house.rows.map { HomePart($0.feature) })
    }
}
