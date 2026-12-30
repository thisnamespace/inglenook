import Foundation
import InglenookCore

/// What each thing on Home is worth just now, for `HomeDeck` to choose between. Plain code on what is held already
/// (rule 12): nothing new is read, sent or kept. How a new card joins is at the top of `HomeCard.swift`.
extension AppModel {
    /// What the stage's own day holds, worked out once for the whole screen.
    struct HomeToday {
        let now: Date
        let events: [FamilyEvent]
        let ahead: HomeAhead?
        let toDo: [FamilyReminder]
        let house: AroundTheHouse
    }

    func homeToday(now: Date) -> HomeToday {
        let calendar = Calendar.current, calendarOn = vault.policy.allows(.read, on: .calendar)
        let today = calendarOn ? WeekStrip.events(events, on: calendar.startOfDay(for: now), calendar: calendar) : []
        let ahead = calendarOn ? HomeAhead(after: HomeDay(today, now: now), events: events, now: now, calendar: calendar) : nil
        return HomeToday(now: now, events: today, ahead: ahead, toDo: homeToDos(now: now), house: aroundTheHouse(now: now))
    }

    func homeMoment(now: Date) -> HomeMoment {
        HomeShot.moment ?? HomeMoment(now, evening: vault.daysThatMatter.evening, calendar: .current)
    }

    /// The parts on Home with something to show, of what this person has a hand with.
    func homeDrawn(_ today: HomeToday) -> Set<HomePart> {
        vault.homeLayout.drawn(with: homeHolds(house: today.house, now: today.now), using: vault.whatIUse)
    }

    /// - Parameters:
    ///   - taken: places used by a change waiting for a tap over the day.
    ///   - last: how Home stood a moment ago, while it is on screen.
    func homeDeck(_ today: HomeToday, drawn: Set<HomePart>, taken: Int = 0, after last: HomeDeck? = nil) -> HomeDeck {
        let layout = vault.homeLayout
        let day = layout.parts.filter { !$0.canBePinned && drawn.contains($0) }
        // The day's own events are said by the day, and what comes next by what is coming.
        var said = Set(day.contains(.today) ? today.events.map { HomeCard.event($0.id) } : [])
        if day.contains(.coming), let ahead = today.ahead { said.formUnion(ahead.events.map { HomeCard.event($0.id) }) }
        let use = vault.whatIUse
        let before = last?.keeping { id in
            switch id {
            case .part(let part): layout.isShown(part) && (layout.isPinned(part) || use.uses(anyOf: part.areas))
            case .aside(let aside): use.uses(anyOf: aside.areas)
            }
        }
        let hasProblem = saveProblem != nil || openedPreviousVault || !vault.unreadNames.isEmpty
        return HomeDeck.arrange(homeCards(today, drawn: drawn), day: day, pinned: layout.kept, pinnedAbove: layout.keptAboveToday,
                                said: said, taken: taken + (hasProblem ? 1 : 0),
                                hasTiles: HouseFeature.allCases.contains { use.uses(anyOf: $0.areas) }, moment: homeMoment(now: today.now),
                                now: today.now, after: before)
    }

    /// Everything Home could say, the parts first and in the person's own order.
    private func homeCards(_ today: HomeToday, drawn: Set<HomePart>) -> [HomeCard] {
        let declared = Dictionary(partCards(today).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var cards = vault.homeLayout.parts.filter { $0.canBePinned && drawn.contains($0) }.map { declared[.part($0)] ?? .undeclared($0) }
        // Taken off Home, or never chosen, these two still show for what can't wait (`HomeLayout.alwaysShown`).
        if !drawn.contains(.checkIns), !checkInsAskingNow.isEmpty { cards.append(.checkIns(asking: 1, open: 1)) }
        if !drawn.contains(.visitors), visitWarning != nil { cards.append(Self.allergyCard) }
        return cards + asideCards(today).filter { card in
            guard case .aside(let aside) = card.id else { return true }
            return card.mustShow || vault.whatIUse.uses(anyOf: aside.areas)
        }
    }

    private static let allergyCard = HomeCard(.part(.visitors), .needsYouToday, when: .today, reason: "An allergy to know about", mustShow: true)

    /// The parts that say what they are worth. One missing here waits under "more".
    private func partCards(_ today: HomeToday) -> [HomeCard] {
        let now = today.now, calendar = Calendar.current
        var cards: [HomeCard] = []
        if let toDos = HomeCard.toDos(vault.homeLayout.toDoRows(today.toDo), now: now, calendar: calendar) { cards.append(toDos) }
        let checkIns = checkInsToday
        if !checkIns.isEmpty {
            cards.append(.checkIns(asking: checkInsAskingNow.count, open: checkIns.count { checkInState($0, now: now).takesDone }))
        }
        if visitWarning != nil {
            cards.append(Self.allergyCard)
        } else if let card = visitCard {
            switch card {
            case .ready(let plan):
                let day = MealDay.date(plan.visit.day, calendar: calendar) ?? now
                cards.append(.visit(on: day, isReady: plan.visit.isReady || plan.toAdd.isEmpty, now: now, calendar: calendar))
            case .offer:
                cards.append(HomeCard(.part(.visitors), .worthKnowing, reason: "Someone may be coming"))
            }
        }
        let house = houseNow(now: now)
        cards.append(.house(low: house.low.count, due: house.due.count, washingToday: house.tip != nil))
        if aroundTheHouseState.tonight != nil { cards.append(.dinner(isPlanned: true, now: now, calendar: calendar)) }
        let bill = BillsPage.build(dueItems, now: now, calendar: calendar).next
        cards.append(.bills(next: bill?.due, reminderID: bill?.id, now: now, calendar: calendar))
        return cards
    }

    /// What has no place of its own in Edit home, each while there is something in it.
    private func asideCards(_ today: HomeToday) -> [HomeCard] {
        let now = today.now, calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        var cards: [HomeCard] = []
        if taskTimer != nil { cards.append(HomeCard(.aside(.timer), .needsYouToday, when: .today, reason: "A timer you set", mustShow: true)) }
        if vault.sitterToday(now: now, calendar: calendar) != nil {
            cards.append(HomeCard(.aside(.sitter), .happeningToday, when: .today, reason: "A sitter comes today", until: midnight))
        }
        // Switched on by hand to be there each morning, so it is.
        if offersMorning(now: now) { cards.append(HomeCard(.aside(.goodMorning), .happeningToday, when: .beforeLeaving, reason: "The day, read out", mustShow: true)) }
        if let outing = outingToPack(now: now), let pack = outing.pack {
            cards.append(.packing(day: MealDay.date(outing.day, calendar: calendar) ?? now, leaveAt: outing.leaveAt,
                                  isDone: pack.allSatisfy(\.isIn), now: now, calendar: calendar))
        }
        if vault.whatIUse.isOffered || vault.whatIUse.isPartWay(vault.policy) {
            cards.append(HomeCard(.aside(.whatIUse), .worthKnowing, reason: "Choose what you want a hand with"))
        } else if !vault.supportsToOffer.isEmpty {
            cards.append(HomeCard(.aside(.whatIUse), .canWait, reason: "Buttons that go with what you chose"))
        }
        if !dayDesk.asks.isEmpty || dayDesk.note != nil {
            cards.append(.covers(asking: dayDesk.asks.count))
        }
        if let clash = homeClashes(today).min(by: { $0.second.start < $1.second.start }) {
            let when = HomeCard.When.on(clash.second.start, now: now, calendar: calendar)
            cards.append(HomeCard(.aside(.clashes), when == .anytime ? .worthKnowing : .needsYouToday, when: when, reason: "Two things clash this week"))
        }
        let visits = visitsTomorrow
        if !visits.isEmpty {
            cards.append(HomeCard(.aside(.visitTomorrow), .worthKnowing, when: .tomorrow, reason: "Something booked tomorrow",
                                  says: Set(visits.map { HomeCard.event($0.id) })))
        }
        if let occasion = occasionsToSort.first {
            let when = HomeCard.When.on(occasion.date, now: now, calendar: calendar)
            cards.append(HomeCard(.aside(.occasions), when == .tomorrow ? .needsYouToday : .worthKnowing, when: when, reason: "A day to get ready for"))
        }
        if let ran = skillResultsShown.map(\.ran).max() { cards.append(HomeCard(.aside(.skills), .worthKnowing, reason: "From your skills", since: ran)) }
        if savedDetails.waiting > 0 {
            cards.append(HomeCard(.aside(.mailDates), .needsYouToday, reason: "Something you asked Siri to hand over"))
        } else if !mail.finds.isEmpty || savedEmails.waiting > 0 || !savedEmails.things.isEmpty {
            cards.append(HomeCard(.aside(.mailDates), .worthKnowing, reason: "Something in your emails"))
        }
        if offersDinnerTonight { cards.append(.dinner(isPlanned: false, now: now, calendar: calendar)) }
        if dinnerToAsk() != nil { cards.append(HomeCard(.aside(.afterDinner), .happeningToday, when: .today, reason: "After dinner")) }
        if outingToAsk(now: now) != nil || likeToOffer != nil || dislikeToOffer != nil {
            cards.append(HomeCard(.aside(.outing), .worthKnowing, reason: "How a day out was"))
        }
        if craftBook.toAsk(now: now, calendar: calendar) != nil { cards.append(HomeCard(.aside(.craft), .canWait, reason: "How something you made was")) }
        if giftPrompt != nil { cards.append(HomeCard(.aside(.gifts), .worthKnowing, reason: "A present to think about")) }
        if let visit = questionsVisit(now: now) {
            let when = MealDay.date(visit.day, calendar: calendar).map { HomeCard.When.on($0, now: now, calendar: calendar) } ?? .anytime
            cards.append(HomeCard(.aside(.questions), when == .today ? .needsYouToday : .worthKnowing, when: when == .today ? .beforeLeaving : when,
                                  reason: "Questions to ask at an appointment"))
        }
        if birthdayLookBack(now: now) != nil { cards.append(HomeCard(.aside(.lookBack), .happeningToday, when: .today, reason: "A birthday today")) }
        if nextWeekAsking(now: now) != nil { cards.append(HomeCard(.aside(.nextWeek), .worthKnowing, reason: "One question about next week")) }
        if vault.statementReminder.shows(on: StatementDay(now, calendar: calendar)) {
            cards.append(HomeCard(.aside(.statement), .canWait, reason: "Time to share a statement"))
        }
        if hiddenCalendarsNote != nil { cards.append(HomeCard(.aside(.hiddenCalendars), .worthKnowing, reason: "Some calendars were hidden")) }
        if !SetupStep.toCarryOn(in: vault).isEmpty {
            cards.append(HomeCard(.aside(.startHere), .canWait, reason: "Set-up you left"))
        }
        if !extraSupport.asked, vault.supportsToOffer.isEmpty { cards.append(HomeCard(.aside(.extraSupport), .canWait, reason: "One question about extra help")) }
        return cards
    }

    /// Clashes on another day, less any the rows of the day say for themselves.
    func homeClashes(_ today: HomeToday) -> [Clash] {
        guard vault.policy.allows(.read, on: .calendar) else { return [] }
        let shown = today.events + (vault.homeLayout.isShown(.coming) ? today.ahead?.events ?? [] : [])
        return WeekStrip.clashesElsewhere(clashes, shown: shown)
    }

    /// Why a part of Home is, or isn't, in front of you now. For the notes in Edit home.
    func homeReasons(now: Date) -> [HomePart: String] {
        let today = homeToday(now: now), drawn = homeDrawn(today)
        let deck = homeDeck(today, drawn: drawn)
        var reasons: [HomePart: String] = [:]
        for card in homeCards(today, drawn: drawn) {
            guard let part = card.id.homePart else { continue }
            reasons[part] = deck.shown.contains(card.id) ? "In front now: \(card.reason.prefix(1).lowercased() + card.reason.dropFirst())" : "Under more"
        }
        return reasons
    }
}

/// How a test opens Home. UI tests were written for a Home with everything on it, at whatever hour they run, so in test
/// mode it is daytime with the rest open unless a test asks otherwise: "-InglenookHomeCalm day" is Home as a person
/// finds it, and "evening" and "quiet" are the other two parts of the day.
enum HomeShot {
    #if DEBUG
    private static let isTest = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
    private static let asked: HomeMoment? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard isTest, let flag = arguments.firstIndex(of: "-InglenookHomeCalm") else { return nil }
        return flag + 1 < arguments.count ? HomeMoment(rawValue: arguments[flag + 1]) ?? .day : .day
    }()
    static var moment: HomeMoment? { isTest ? asked ?? .day : nil }
    static var startsOpen: Bool { isTest && asked == nil }
    #else
    static var moment: HomeMoment? { nil }
    static var startsOpen: Bool { false }
    #endif
}
