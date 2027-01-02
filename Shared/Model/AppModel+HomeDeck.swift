import Foundation
import InglenookCore

/// What each thing on Home is worth just now, for `HomeJudge` to choose between. Plain code on what is held already
/// (rule 12): nothing new is read or sent. How a new card joins is at the top of `HomeCard.swift`.
extension AppModel {
    /// What Home's own day holds, worked out once for the whole screen.
    struct HomeToday {
        let now: Date
        let moment: HomeMoment
        let events: [FamilyEvent]
        /// The day's rows, with what belongs to each.
        let rows: [HomeDayRow]
        /// What comes next, by day, once nothing more is on.
        let ahead: HomeAhead?
        /// The plan for the day that is coming, once Home has gone quiet.
        let night: HomeNight?
        let headline: HomeHeadline
        let toDo: [FamilyReminder]
    }

    /// Not read is not free, so nothing is said of a day the calendar couldn't be read for.
    var homeReadsCalendar: Bool { vault.policy.allows(.read, on: .calendar) && !systemRefusesCalendars }

    /// Whose Home it is, by name, so their own things don't carry it. Nil until they have one.
    var homeOwner: FamilyProfile? {
        vault.profiles.ownerProfile.flatMap { $0.name == ProfileBook.ownerPlaceholderName ? nil : $0 }
    }

    func homeToday(now: Date) -> HomeToday {
        let calendar = Calendar.current, moment = homeMoment(now: now), reads = homeReadsCalendar, me = homeOwner?.name
        let today = reads ? WeekStrip.events(events, on: calendar.startOfDay(for: now), calendar: calendar) : []
        let needs = EventNeeds.needs(on: now, events: today, facts: vault.memory, people: vault.people, calendar: calendar)
        let showsDinner = !vault.homeLayout.isNever(.meals) && vault.whatIUse.uses(anyOf: HomePart.meals.areas)
        let dinner = showsDinner
            ? meals.homeDinner(on: MealDay.stamp(now, calendar: calendar), people: mealPeople, isMorning: calendar.component(.hour, from: now) < 12) : nil
        let rows = HomeDayRows.rows(today, needs: needs, people: vault.profiles.people, me: me, dinner: dinner, now: now, calendar: calendar)
        // In the evening the sentence at the top has tomorrow, and at night its plan is under it.
        let ahead = reads && moment == .day ? HomeAhead(after: HomeDay(today, now: now), events: events, now: now, calendar: calendar) : nil
        let night = reads && moment == .quiet
            ? HomeNight(events: events, people: vault.profiles.people, me: me, now: now, calendar: calendar) { day, on in
                EventNeeds.needs(on: day, events: on, facts: vault.memory, people: vault.people, calendar: calendar)
            } : nil
        let headline = HomeHeadline(moment: moment, events: reads ? events : nil, leaveBy: homeLeaveBy, me: me, now: now, calendar: calendar,
                                    time: { $0.formatted(.dateTime.hour().minute()) })
        return HomeToday(now: now, moment: moment, events: today, rows: rows, ahead: ahead, night: night, headline: headline, toDo: homeToDos())
    }

    private var homeLeaveBy: [String: Date] {
        #if DEBUG
        if HomeDaySeed.isOn { return HomeDaySeed.leaveBy(now: HomeClock.now) }
        #endif
        return leaveByTimes
    }

    /// Today's to-dos and the late ones. One just ticked stays, struck through, until Reminders has it.
    private func homeToDos() -> [FamilyReminder] {
        let board = toDoBoard()
        return board.items(.overdue) + board.items(.today)
    }

    func homeMoment(now: Date) -> HomeMoment {
        HomeShot.moment ?? HomeMoment(now, evening: vault.daysThatMatter.evening, calendar: .current)
    }

    func homeScene(now: Date) -> HomeScene { HomeShot.scene ?? HomeScene(homeMoment(now: now), now: now, calendar: .current) }

    /// The one line of weather, by day and while something is still to come this evening.
    func homeWeather(now: Date) -> String? {
        weather(on: now).map { WeatherSentence.line($0, now: now, calendar: .current) }
    }

    // MARK: The cards

    /// - Parameters:
    ///   - taken: places used by a change waiting for a tap over the day.
    ///   - last: how Home stood a moment ago, while it is on screen.
    func homeDeck(_ today: HomeToday, cards: [HomeCard], taken: Int = 0, after last: HomeDeck? = nil) -> HomeDeck {
        let layout = vault.homeLayout, use = vault.whatIUse
        // The day's own events are said by the day, and what comes next by what is coming.
        // So does whatever the sentence at the top is about.
        var said = Set(today.events.map { HomeCard.event($0.id) })
        if let ahead = today.ahead { said.formUnion(ahead.events.map { HomeCard.event($0.id) }) }
        if let night = today.night { said.formUnion(night.events.map { HomeCard.event($0.id) }) }
        if let id = today.headline.eventID { said.insert(HomeCard.event(id)) }
        let before = last?.keeping { id in
            layout.choice(for: id) != .never && (layout.choice(for: id) == .always || use.uses(anyOf: Self.areas(of: id)))
        }
        let hasProblem = saveProblem != nil || openedPreviousVault || !vault.unreadNames.isEmpty
        // What matters most has a place of its own, so its card isn't said twice.
        return HomeJudge.choose(cards.filter { !layout.isSaidByAPick($0) }, choices: layout, leans: vault.homeHabits.leans(at: homeTime(now: today.now), mode: homeLearning), said: said,
                                taken: taken + (hasProblem ? 1 : 0), moment: today.moment, now: today.now, after: before)
    }

    private static func areas(of id: HomeCardID) -> Set<HelpArea> {
        switch id {
        case .part(let part): part.areas
        case .aside(let aside): aside.areas
        }
    }

    /// Everything Home could say, in its own order: what this person has a hand with, and what they asked for.
    func homeCards(_ today: HomeToday) -> [HomeCard] {
        let layout = vault.homeLayout, use = vault.whatIUse
        var cards = partCards(today)
        let said = Set(cards.map(\.id))
        // Asked for, so it is there with nothing to say too.
        for part in HomePart.allCases where layout.asksFor(part) && part != .meals && !said.contains(.part(part)) && homeCanShow(part) {
            cards.append(.asked(for: part))
        }
        return (cards + asideCards(today)).filter { card in
            card.mustShow || layout.choice(for: card.id) == .always || use.uses(anyOf: Self.areas(of: card.id))
        }
    }

    /// Whether a part has a card to draw with nothing in it. The rest draw nothing until there is something.
    private func homeCanShow(_ part: HomePart) -> Bool { part.feature != nil || part == .toDos }

    /// The parts with something to say. One that isn't here is on its own page, unless it was asked for.
    private func partCards(_ today: HomeToday) -> [HomeCard] {
        let now = today.now, calendar = Calendar.current
        var cards: [HomeCard] = []
        // Judged on all of them, so one past the few with a row still counts.
        if let toDos = HomeCard.toDos(today.toDo, now: now, calendar: calendar) { cards.append(toDos) }
        let checkIns = checkInsToday
        if !checkIns.isEmpty {
            cards.append(.checkIns(asking: checkInsAskingNow.count, open: checkIns.count { checkInState($0, now: now).takesDone },
                                   missedMedicine: missedMedicines(now: now).count))
        }
        if case .ready(let plan)? = visitWarning {
            cards.append(.allergy(plan, now: now, calendar: calendar))
        } else if let card = visitCard {
            switch card {
            case .ready(let plan):
                let day = MealDay.date(plan.visit.day, calendar: calendar) ?? now
                cards.append(.visit(on: day, isReady: plan.visit.isReady || plan.toAdd.isEmpty, now: now, calendar: calendar))
            case .offer:
                cards.append(HomeCard(.part(.visitors), .decision, reason: "Someone may be coming."))
            }
        }
        let house = houseNow(now: now)
        if !house.isEmpty { cards.append(.house(low: house.low.count, due: house.due.count, washingToday: house.tip != nil)) }
        if !aimsShowing(now: now).isEmpty || hasStepsFromOthers(now: now) {
            cards.append(HomeCard(.part(.aims), .canWait, reason: "Your family has an aim going."))
        }
        if stepsOn || standingOn { cards.append(HomeCard(.part(.movement), .canWait, reason: "You have steps or standing on.")) }
        if let shopping = HomeCard.shopping(toBuy: meals.list.items.count { !$0.ticked }) { cards.append(shopping) }
        let bill = homeNextBill(now: now)
        if let bills = HomeCard.bills(next: bill?.due, reminderID: bill?.id, now: now, calendar: calendar) { cards.append(bills) }
        let isSitting = SitWithMeSession.shared.phase != .idle
        if isSitting || extraSupport.has(.sitWithMe) || extraSupport.has(.nowView) || (extraSupport.has(.roughDay) && !roughDayProposal(now: now).isEmpty) {
            cards.append(.support(isSitting: isSitting))
        }
        return cards
    }

    /// The soonest bill or renewal from today on.
    func homeNextBill(now: Date) -> DueItem? { BillsPage.build(dueItems, now: now, calendar: .current).next }

    /// The medicines whose last ask has gone with nobody marking them.
    func missedMedicines(now: Date) -> [CheckIn] {
        checkInsToday.filter { vault.checkInLog.isMissedMedicine($0, now: now, calendar: .current) }
    }

    /// What Home shows of itself, each while there is something in it.
    private func asideCards(_ today: HomeToday) -> [HomeCard] {
        let now = today.now, calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        var cards: [HomeCard] = []
        if taskTimer != nil { cards.append(HomeCard(.aside(.timer), .due, when: .today, reason: "You set a timer.", mustShow: true)) }
        if vault.sitterToday(now: now, calendar: calendar) != nil {
            cards.append(HomeCard(.aside(.sitter), .now, when: .today, reason: "A sitter comes today.", until: midnight))
        }
        if offersMorning(now: now) { cards.append(HomeCard(.aside(.goodMorning), .now, when: .beforeLeaving, reason: "You switched on hearing the day each morning.")) }
        if let outing = outingToPack(now: now), let pack = outing.pack {
            cards.append(.packing(day: MealDay.date(outing.day, calendar: calendar) ?? now, leaveAt: outing.leaveAt,
                                  isDone: pack.allSatisfy(\.isIn), now: now, calendar: calendar))
        }
        if let away = HomeCard.away(awayRows) { cards.append(away) }
        if vault.whatIUse.isOffered || vault.whatIUse.isPartWay(vault.policy) {
            cards.append(HomeCard(.aside(.whatIUse), .decision, reason: "You can choose what you want a hand with."))
        } else if !vault.supportsToOffer.isEmpty {
            cards.append(HomeCard(.aside(.whatIUse), .canWait, reason: "There are buttons that go with what you chose."))
        }
        if !dayDesk.asks.isEmpty || dayDesk.note != nil {
            cards.append(.covers(asking: dayDesk.asks.count))
        }
        if let clash = homeClashes(now: now).first {
            cards.append(.clash(at: max(clash.first.start, clash.second.start), now: now, calendar: calendar))
        }
        let visits = visitsTomorrow
        if !visits.isEmpty {
            cards.append(HomeCard(.aside(.visitTomorrow), .worthKnowing, when: .tomorrow, reason: "Something is booked tomorrow.",
                                  says: Set(visits.map { HomeCard.event($0.id) })))
        }
        if let occasion = occasionsToSort.first {
            let when = HomeCard.When.on(occasion.date, now: now, calendar: calendar)
            cards.append(HomeCard(.aside(.occasions), when == .tomorrow ? .due : .worthKnowing, when: when, reason: "There is a day to get ready for."))
        }
        if let ran = skillResultsShown.map(\.ran).max() { cards.append(HomeCard(.aside(.skills), .worthKnowing, reason: "One of your skills has run.", since: ran)) }
        if savedDetails.waiting > 0 {
            cards.append(HomeCard(.aside(.mailDates), .decision, reason: "You asked Siri to hand something over."))
        } else if !mail.finds.isEmpty || savedEmails.waiting > 0 || !savedEmails.things.isEmpty {
            cards.append(HomeCard(.aside(.mailDates), .decision, reason: "There is something in your emails to look at."))
        }
        if offersDinnerTonight { cards.append(.noDinner(now: now, calendar: calendar)) }
        if dinnerToAsk() != nil || leftoverOnHome != nil { cards.append(HomeCard(.aside(.afterDinner), .now, when: .today, reason: "You have had dinner.")) }
        if outingToAsk(now: now) != nil || likeToOffer != nil || dislikeToOffer != nil {
            cards.append(HomeCard(.aside(.outing), .worthKnowing, reason: "You had a day out."))
        }
        if craftBook.toAsk(now: now, calendar: calendar) != nil { cards.append(HomeCard(.aside(.craft), .canWait, reason: "You made something.")) }
        if giftPrompt != nil { cards.append(HomeCard(.aside(.gifts), .worthKnowing, reason: "There is a present to think about.")) }
        if let visit = questionsVisit(now: now) {
            let when = MealDay.date(visit.day, calendar: calendar).map { HomeCard.When.on($0, now: now, calendar: calendar) } ?? .anytime
            cards.append(HomeCard(.aside(.questions), when == .today ? .due : .worthKnowing, when: when == .today ? .beforeLeaving : when,
                                  reason: "You have questions to ask at an appointment."))
        }
        if birthdayLookBack(now: now) != nil { cards.append(HomeCard(.aside(.lookBack), .now, when: .today, reason: "It is a birthday today.")) }
        if nextWeekAsking(now: now) != nil { cards.append(HomeCard(.aside(.nextWeek), .decision, reason: "It is the evening you chose for one question.")) }
        if vault.statementReminder.shows(on: StatementDay(now, calendar: calendar)) {
            cards.append(HomeCard(.aside(.statement), .canWait, reason: "It is time to share a statement."))
        }
        if hiddenCalendarsNote != nil { cards.append(HomeCard(.aside(.hiddenCalendars), .worthKnowing, reason: "Some calendars were hidden.")) }
        if !extraSupport.asked, vault.supportsToOffer.isEmpty {
            cards.append(HomeCard(.aside(.extraSupport), .canWait, reason: "There is one question about extra help."))
        }
        // Last of all, and never as Home goes quiet or on a day that is hard already.
        if nextThing(now: now) != nil { cards.append(HomeCard(.aside(.nextThing), .worthKnowing, reason: "It may be of use, from what you have done here.")) }
        return cards
    }

    /// Clashes still to come, today's first and then any on another day, the soonest first.
    func homeClashes(now: Date) -> [Clash] {
        guard homeReadsCalendar else { return [] }
        return clashes.filter { max($0.first.start, $0.second.start) > now || ($0.first.end > now && $0.second.end > now) }
            .sorted { (max($0.first.start, $0.second.start), $0.id) < (max($1.first.start, $1.second.start), $1.id) }
    }

    // MARK: Why, and what it learns

    /// What a card says when it is held.
    func homeWhy(_ card: HomeCard, now: Date) -> String {
        HomeJudge.why(card, choice: vault.homeLayout.choice(for: card.id), learned: vault.homeHabits.why(card.id, at: homeTime(now: now), mode: homeLearning))
    }

    var homeLearning: LearningMode { vault.policy.learning.mode(for: .home) }

    private func homeTime(now: Date) -> HomeTime? { HomeTime(now, moment: homeMoment(now: now), calendar: .current) }

    /// Home has just come on screen: what was learned since is taken in now, and never while someone looks at it.
    func homeOpened(now: Date) {
        dropSettledLeftover()
        settleNextThing(now: now)
        changeHomeHabits { $0.settle(homeLearning, choices: vault.homeLayout, now: now, calendar: .current) }
    }

    /// These were in front as it opened. Counted by kind and time of the week, and nothing about what was in them.
    func homeSaw(_ deck: HomeDeck, now: Date) {
        guard homeLearning != .off, let time = homeTime(now: now) else { return }
        let cards = deck.cards.filter { !deck.must.contains($0) && vault.homeLayout.choice(for: $0) == nil }
        changeHomeHabits { $0.saw(cards, at: time, now: now, calendar: .current) }
    }

    /// A card was opened, or something on it was tapped.
    func homeUsed(_ id: HomeCardID, now: Date = HomeClock.now) {
        guard homeLearning != .off, id.isCounted, vault.homeLayout.choice(for: id) == nil, let time = homeTime(now: now) else { return }
        changeHomeHabits { $0.opened(id, at: time, now: now, calendar: .current) }
    }

    /// The change to ask about, with the switch at Ask me.
    func homeOffer(now: Date) -> HomeLearned? {
        homeLearning == .askMe ? vault.homeHabits.offer(choices: vault.homeLayout, now: now, calendar: .current) : nil
    }

    /// Only written when a count changed.
    func changeHomeHabits(_ change: (inout HomeHabits) -> Void) {
        var habits = vault.homeHabits
        change(&habits)
        if habits != vault.homeHabits { update { $0.homeHabits = habits } }
    }

    // MARK: Swapping dinner

    /// Puts the best other dinner in tonight's place, and says what it swapped. Nil where there is nothing to swap or
    /// nothing saved that fits, and never one nobody could check for an allergy.
    func swapTonightsDinner(passing passed: Set<String>, now: Date = HomeClock.now) -> (swap: DinnerSwap, picked: String, needsLabels: Bool)? {
        let day = MealDay.stamp(now, calendar: .current)
        guard let old = meals.swappableDinner(on: day), let idea = dinnerToPick(for: day, instead: old, passed: passed.union(meals.picks(of: old))) else { return nil }
        var swap: DinnerSwap?
        setMeals { swap = $0.swapDinner(for: idea) }
        return swap.map { (swap: $0, picked: idea.pick, needsLabels: MealCheck.allergyMatters(for: [idea.dish], people: mealPeople)) }
    }

    func takeBack(_ swap: DinnerSwap) { setMeals { $0.takeBack(swap) } }
}

/// How a test opens Home. UI tests were written for a Home with everything on it, at whatever hour they run, so in test
/// mode it is daytime with the rest open unless a test asks otherwise: "-InglenookHomeCalm day" is Home as a person
/// finds it, and "morning", "evening" and "quiet" are the other parts of the day. Each has its own time on an invented
/// Tuesday, for Home, what is on and the weather alike.
enum HomeShot {
    #if DEBUG
    private static let isTest = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
    private static let asked: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard isTest, let flag = arguments.firstIndex(of: "-InglenookHomeCalm") else { return nil }
        return flag + 1 < arguments.count ? arguments[flag + 1] : "day"
    }()
    static var moment: HomeMoment? { isTest ? asked.flatMap(HomeMoment.init(rawValue:)) ?? .day : nil }
    static var scene: HomeScene? {
        guard isTest else { return nil }
        return asked == "quiet" ? .night : asked.flatMap(HomeScene.init(rawValue:)) ?? .day
    }
    static var startsOpen: Bool { isTest && asked == nil }
    static var isEvening: Bool { asked == "evening" }

    /// The time on that Tuesday, which goes on from there, or nil for the real one (`HomeClock`).
    static var time: Date? { opened.map { $0.addingTimeInterval(Date().timeIntervalSince(launched)) } }
    private static let launched = Date()
    private static let opened: Date? = asked.flatMap(at)

    /// Tuesday 5 January 2027.
    private static func at(_ part: String) -> Date? {
        let time: (hour: Int, minute: Int) = switch part {
        case "morning": (7, 50)
        case "evening": (18, 30)
        case "quiet": (22, 15)
        default: (13, 0)
        }
        return Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: time.hour, minute: time.minute))
    }
    #else
    static var moment: HomeMoment? { nil }
    static var scene: HomeScene? { nil }
    static var startsOpen: Bool { false }
    #endif
}
