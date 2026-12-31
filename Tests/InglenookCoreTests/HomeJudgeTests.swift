import Foundation
import Testing
@testable import InglenookCore

// What Home shows: the day and at most three cards, two in the evening and none once it is quiet. Every name and date is
// invented (rule 7).

@Suite("Home, judged")
struct HomeJudgeTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// Tuesday 12 January 2027.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute)) ?? .distantPast
    }

    private func judge(_ cards: [HomeCard], choices: HomeLayout = .standard, leans: [HomeCardID: HomeLean] = [:], said: Set<String> = [], taken: Int = 0,
                       _ moment: HomeMoment = .day, now: Date? = nil, after last: HomeDeck? = nil) -> HomeDeck {
        HomeJudge.choose(cards, choices: choices, leans: leans, said: said, taken: taken, moment: moment, now: now ?? at(10), after: last)
    }
    private func chose(_ choice: HomeChoice, _ ids: HomeCardID...) -> HomeLayout {
        var layout = HomeLayout.standard
        for id in ids { layout.choose(choice, for: id) }
        return layout
    }

    private let gift = HomeCard(.aside(.gifts), .worthKnowing, reason: "There is a present to think about.")
    private let toDos = HomeCard(.part(.toDos), .due, when: .today, reason: "2 things are due today.")
    private let eat = HomeCard(.aside(.dinnerTonight), .decision, when: .today, reason: "No dinner is planned for tonight.")
    private let clash = HomeCard(.aside(.clashes), .decision, when: .tomorrow, reason: "Two things clash tomorrow.")
    private let bag = HomeCard(.aside(.packing), .due, when: .beforeLeaving, reason: "It is what to take before you go.")
    private let emails = HomeCard(.aside(.mailDates), .decision, reason: "There is something in your emails to look at.")
    private let shopping = HomeCard(.part(.shopping), .canWait, reason: "There are 6 things to buy.")
    private let aims = HomeCard(.part(.aims), .canWait, reason: "It is your family aim.")

    // MARK: Made-up days

    @Test("A school morning: what is due today, and nothing about next week")
    func schoolMorning() {
        let bins = HomeCard(.part(.toDos), .due, when: .today, reason: "It is due today.")
        let deck = judge([gift, shopping, aims, bins, emails], now: at(7, 40))
        #expect(deck.first.isEmpty)
        #expect(deck.cards.first == .part(.toDos))
        #expect(!deck.cards.contains(.part(.shopping)) && !deck.cards.contains(.part(.aims)))
        #expect(deck.cards.count <= 3)
    }

    @Test("A quiet Sunday: nothing is made up to fill the space, until something is opened then most weeks")
    func quietSunday() {
        let sunday = at(10, day: 10)
        let deck = judge([shopping, aims], now: sunday)
        #expect(deck.shown.isEmpty && deck.rest == [.part(.shopping), .part(.aims)] && !deck.somethingWaits)
        #expect(judge([shopping, aims], leans: [.part(.shopping): .forward], now: sunday).cards == [.part(.shopping)])
        #expect(judge([]).shown.isEmpty)
    }

    @Test("An evening: two at most, about tonight or tomorrow, or something to decide while there is time")
    func evening() {
        let bins = HomeCard(.part(.toDos), .due, when: .today, reason: "It is due today.")
        let deck = judge([gift, shopping, emails, bins], .evening, now: at(19, 30))
        #expect(deck.cards == [.part(.toDos), .aside(.mailDates)])
        #expect(deck.rest == [.aside(.gifts), .part(.shopping)])
        #expect(judge([gift], .evening).shown.isEmpty)
    }

    @Test("A bill day: the bill goes over everything but leaving, and never says an amount")
    func billDay() throws {
        let bill = try #require(HomeCard.bills(next: at(0), reminderID: "car", now: at(9), calendar: calendar))
        let deck = judge([gift, emails, clash, bill, bag], now: at(9))
        #expect(deck.cards == [.aside(.packing), .part(.bills), .aside(.clashes)])
        #expect(!bill.reason.contains("£"))
    }

    @Test("A day out: what to take is first, and it goes once you have left")
    func dayOut() {
        let pack = HomeCard.packing(day: at(0), leaveAt: 9 * 60 + 40, isDone: false, now: at(8), calendar: calendar)
        #expect(judge([toDos, eat, pack], now: at(8)).cards.first == .aside(.packing))
        #expect(!judge([toDos, eat, pack], now: at(9, 41)).cards.contains(.aside(.packing)))
    }

    // MARK: How many

    @Test("Three and no more, and the rest under one line")
    func three() {
        let deck = judge([toDos, gift, eat, clash, aims, shopping])
        #expect(deck.cards == [.part(.toDos), .aside(.dinnerTonight), .aside(.clashes)])
        #expect(deck.rest == [.aside(.gifts), .part(.aims), .part(.shopping)])
        #expect(deck.moreCount == 3 && HomeDeck.moreLine(deck.moreCount) == "3 more when you want them")
        #expect(HomeDeck.moreLine(1) == "1 more when you want it")
    }

    @Test("Everything at once and it is still three")
    func many() {
        var cards = HomePart.allCases.map { HomeCard(.part($0), .due, when: .today, reason: "Now.") }
        cards += HomeAside.allCases.map { HomeCard(.aside($0), .due, when: .today, reason: "Now.") }
        let deck = judge(cards)
        #expect(deck.shown.count == 3)
        #expect(Set(deck.shown + deck.rest).count == cards.count)
        #expect(judge(cards, .evening).shown.count == 2)
        #expect(judge(cards, .quiet).shown.isEmpty)
    }

    // MARK: What helps most now

    @Test("Before leaving, then today, then tomorrow. In each, what is due, then a decision, then what is only useful now")
    func order() {
        let play = HomeCard(.aside(.lookBack), .now, when: .today, reason: "It is a birthday today.")
        #expect(judge([play, gift, clash, eat, toDos, bag]).cards == [.aside(.packing), .part(.toDos), .aside(.dinnerTonight)])
        #expect(judge([gift, clash, play]).cards == [.aside(.lookBack), .aside(.clashes), .aside(.gifts)])
    }

    @Test("The sooner of two goes first, and a time already past counts for nothing")
    func byWhen() {
        func card(_ aside: HomeAside, by: Date?) -> HomeCard { HomeCard(.aside(aside), .due, when: .today, reason: "", by: by) }
        let deck = judge([card(.covers, by: at(20)), card(.mailDates, by: at(9)), card(.statement, by: at(18))])
        #expect(deck.cards == [.aside(.statement), .aside(.covers), .aside(.mailDates)])
    }

    @Test("Something that has waited for days goes behind what is new")
    func doesNotClimb() {
        let old = HomeCard(.aside(.mailDates), .worthKnowing, reason: "", since: at(9, day: 5))
        let new = HomeCard(.aside(.skills), .worthKnowing, reason: "", since: at(9))
        #expect(judge([old, new, gift]).cards == [.aside(.skills), .aside(.gifts), .aside(.mailDates)])
    }

    // MARK: Said once

    @Test("Two cards never say the same thing, and the day says its own")
    func saidOnce() {
        let bill = HomeCard(.part(.bills), .due, when: .today, reason: "", says: [HomeCard.reminder("tax")])
        let list = HomeCard(.part(.toDos), .due, when: .today, reason: "", by: at(12), says: [HomeCard.reminder("tax"), HomeCard.reminder("milk")])
        let deck = judge([bill, list, gift])
        #expect(deck.cards == [.part(.toDos), .aside(.gifts)] && deck.rest.isEmpty)
        let visit = HomeCard(.aside(.visitTomorrow), .worthKnowing, when: .tomorrow, reason: "", says: [HomeCard.event("museum")])
        #expect(judge([visit, gift], said: [HomeCard.event("museum")]).cards == [.aside(.gifts)])
        #expect(judge([visit], said: [HomeCard.event("other")]).cards == [.aside(.visitTomorrow)])
    }

    // MARK: What must be seen

    @Test("What must be seen is first at any hour, whatever was chosen or learned, and takes a place")
    func must() {
        let asking = HomeCard.checkIns(asking: 1, open: 2), today = HomeCard.clash(at: at(16), now: at(10), calendar: calendar)
        let tablet = HomeCard.checkIns(asking: 0, open: 1, missedMedicine: 1)
        #expect(asking.mustShow && today.mustShow && tablet.mustShow)
        for id in [HomeCardID.part(.checkIns), .aside(.clashes)] {
            let off = chose(.never, .part(.checkIns), .aside(.clashes))
            let deck = judge([toDos, asking, today], choices: off, leans: [id: .back], .quiet)
            #expect(Set(deck.first) == [.part(.checkIns), .aside(.clashes)] && deck.cards.isEmpty)
        }
        #expect(judge([toDos, eat, gift, asking]).first == [.part(.checkIns)])
        #expect(judge([toDos, eat, gift, asking]).cards == [.part(.toDos), .aside(.dinnerTonight)])
        // Four that must be seen are four, and nothing else.
        let timer = HomeCard(.aside(.timer), .due, when: .today, reason: "", mustShow: true)
        let allergy = HomeCard(.part(.visitors), .due, when: .today, reason: "", mustShow: true)
        let deck = judge([toDos, timer, allergy, asking, today])
        #expect(deck.first.count == 4 && deck.cards.isEmpty)
        // A change waiting for a tap takes a place too.
        #expect(judge([toDos, eat, gift], taken: 1).cards == [.part(.toDos), .aside(.dinnerTonight)])
        #expect(judge([toDos], taken: 3).cards.isEmpty)
        // Not a clash on another day, nor a note about what the family sees.
        #expect(!HomeCard.clash(at: at(16, day: 13), now: at(10), calendar: calendar).mustShow)
        #expect(HomeCard.covers(asking: 1).mustShow && !HomeCard.covers(asking: 0).mustShow)
    }

    @Test("Only what must be seen, is for today and is still ahead goes over the day. The rest is the first card under it")
    func theDayComesFirst() {
        func allergy(_ when: HomeCard.When, by: Date? = nil) -> HomeCard {
            HomeCard(.part(.visitors), .due, when: when, reason: "There is an allergy to know about.", by: by, mustShow: true)
        }
        let today = judge([toDos, eat, clash, allergy(.today, by: at(14))])
        #expect(today.first == [.part(.visitors)] && today.cards == [.part(.toDos), .aside(.dinnerTonight)])
        // They have come, or they come another day.
        for later in [allergy(.today, by: at(9)), allergy(.tomorrow), allergy(.anytime)] {
            let deck = judge([toDos, eat, clash, later])
            #expect(deck.first.isEmpty && deck.cards == [.part(.visitors), .part(.toDos), .aside(.dinnerTonight)])
            #expect(deck.must == [.part(.visitors)])
        }
        // It is there once Home is quiet too.
        let night = judge([toDos, allergy(.tomorrow)], .quiet, now: at(22, 15))
        #expect(night.first.isEmpty && night.cards == [.part(.visitors)])
        // But nothing about another day, which waits with the rest of Home until morning.
        let later = judge([toDos, allergy(.anytime), .covers(asking: 1)], .quiet, now: at(22, 15))
        #expect(later.shown.isEmpty && later.must.isEmpty)
        #expect(Set(later.rest) == [.part(.visitors), .aside(.covers), .part(.toDos)])
        // A question about what the family sees waits under the day.
        #expect(judge([toDos, .covers(asking: 1)]).cards == [.aside(.covers), .part(.toDos)])
        // What was done while away leads the cards that are chosen between, over one always there.
        let away = HomeCard(.aside(.away), .decision, when: .today, reason: "Something you started has finished.", leads: true)
        let deck = judge([toDos, shopping, away, allergy(.tomorrow)], choices: chose(.always, .part(.shopping)))
        #expect(deck.cards == [.part(.visitors), .aside(.away), .part(.shopping)])
    }

    @Test("A visitor's allergy is for the day they come, until they come, and for a day with a dish they can't have")
    func visitorsAllergy() throws {
        let gran = Visitor(name: "Gran", kind: .grandparent, allergies: [ProfileTag(text: "nuts")])
        func plan(_ day: String, meals: MealBook = .empty) -> VisitPlan {
            VisitPlan(visit: Visit(visitorID: gran.id, day: day, lastDay: "2027-01-14", arrives: 14 * 60), visitor: gran, book: meals)
        }
        func over(_ plan: VisitPlan, _ hour: Int) -> Bool {
            let card = HomeCard.allergy(plan, now: at(hour), calendar: calendar)
            return card.mustShow && card.goesOverTheDay(now: at(hour))
        }
        #expect(over(plan("2027-01-12"), 10) && !over(plan("2027-01-12"), 15) && !over(plan("2027-01-13"), 10))
        #expect(HomeCard.allergy(plan("2027-01-13"), now: at(10), calendar: calendar).when == .tomorrow)
        // Here since yesterday, with nut roast tonight.
        var meals = MealBook.empty
        let roast = Recipe(title: "Nut roast", serves: 4, ingredients: [Ingredient(name: "walnuts", amount: 100, unit: .gram)])
        try meals.save(roast)
        meals.plan.add(Dish(recipeID: roast.id, title: "Nut roast", eaters: []), on: "2027-01-12", at: .dinner)
        #expect(over(plan("2027-01-11", meals: meals), 15) && !over(plan("2027-01-11"), 15))
    }

    // MARK: What was chosen and learned

    @Test("Always is there and first, more fills a place that is free, less waits until it is due, never is gone")
    func chosen() {
        let cards = [toDos, eat, gift, shopping, aims]
        #expect(judge(cards, choices: chose(.always, .part(.aims))).cards == [.part(.aims), .part(.toDos), .aside(.dinnerTonight)])
        #expect(judge(cards, choices: chose(.always, .part(.aims)), .quiet).cards.isEmpty)
        // Four asked for are four: nobody's choice is left out for want of a place.
        let four = chose(.always, .part(.aims), .part(.shopping), .aside(.gifts), .part(.toDos))
        #expect(judge(cards, choices: four).cards.count == 4)
        #expect(judge([gift, shopping], choices: chose(.more, .part(.shopping))).cards == [.aside(.gifts), .part(.shopping)])
        #expect(judge([toDos, eat, clash, shopping], choices: chose(.more, .part(.shopping))).cards.contains(.part(.shopping)) == false)
        let less = judge(cards, choices: chose(.less, .aside(.gifts), .part(.toDos)))
        #expect(less.cards == [.part(.toDos), .aside(.dinnerTonight)] && less.rest.contains(.aside(.gifts)))
        let never = judge(cards, choices: chose(.never, .part(.toDos)))
        #expect(!never.shown.contains(.part(.toDos)) && !never.rest.contains(.part(.toDos)))
    }

    @Test("Learning only chooses between cards of the same kind and time, and the person's choice wins")
    func learned() {
        let skill = HomeCard(.aside(.skills), .worthKnowing, reason: "")
        #expect(judge([gift, skill]).cards == [.aside(.gifts), .aside(.skills)])
        #expect(judge([gift, skill], leans: [.aside(.skills): .forward]).cards == [.aside(.skills), .aside(.gifts)])
        #expect(judge([gift, skill], leans: [.aside(.gifts): .back]).cards == [.aside(.skills)])
        // It can't lift what can wait over what is due.
        #expect(judge([toDos, shopping], leans: [.part(.shopping): .forward]).cards == [.part(.toDos), .part(.shopping)])
        // Nor hold back what is due.
        #expect(judge([toDos], leans: [.part(.toDos): .back]).cards == [.part(.toDos)])
        #expect(judge([gift, skill], choices: chose(.less, .aside(.skills)), leans: [.aside(.skills): .forward]).cards == [.aside(.gifts)])
    }

    @Test("Every card can say why it is there")
    func why() {
        #expect(HomeJudge.why(gift, choice: nil) == "There is a present to think about.")
        #expect(HomeJudge.why(shopping, choice: .always) == "You chose always to show it.")
        #expect(HomeJudge.why(shopping, choice: .more).hasPrefix("There are 6 things to buy. You asked for more"))
        #expect(HomeJudge.why(gift, choice: .less).contains("less of this"))
        #expect(HomeJudge.why(.checkIns(asking: 1, open: 1), choice: .less) == "A check-in is asking now. Things like this always come first.")
        #expect(HomeJudge.why(shopping, choice: nil, learned: "You open it.") == "There are 6 things to buy. You open it.")
    }

    // MARK: While it is on screen

    @Test("What was just dealt with keeps its place, and nothing jumps into the gap")
    func dealtWith() {
        let before = judge([toDos, eat, clash, gift])
        let after = judge([eat, clash, gift], after: before)
        #expect(after.cards == before.cards && after.answered == [.part(.toDos)] && after.rest == [.aside(.gifts)])
        // Worked out again it is the same.
        #expect(judge([eat, clash, gift], after: after) == after)
        // The next time Home opens, the next thing has the place.
        #expect(judge([eat, clash, gift]).cards == [.aside(.dinnerTonight), .aside(.clashes), .aside(.gifts)])
        // It doesn't outlast its part of the day, nor being put away by hand.
        #expect(judge([eat], .evening, after: before).cards == [.aside(.dinnerTonight)])
        let off = before.keeping { $0 != .part(.toDos) }
        #expect(judge([eat, clash, gift], after: off).cards == [.aside(.dinnerTonight), .aside(.clashes), .aside(.gifts)])
    }

    @Test("One dealt with under more keeps its place there and isn't counted")
    func dealtWithUnderMore() {
        let before = judge([toDos, eat, clash, gift, shopping])
        #expect(before.rest == [.aside(.gifts), .part(.shopping)] && before.moreCount == 2)
        let after = judge([toDos, eat, clash, shopping], after: before)
        #expect(after.rest == [.aside(.gifts), .part(.shopping)] && after.moreCount == 1)
    }

    // MARK: Parts of the day

    @Test("The evening starts at six, or when this phone goes quiet, and the day at five")
    func moments() {
        func moment(_ hour: Int, _ minute: Int = 0, quiet: Int = 22 * 60) -> HomeMoment {
            HomeMoment(at(hour, minute), evening: EveningSettings(quietFrom: quiet), calendar: calendar)
        }
        #expect(moment(17, 59) == .day && moment(18) == .evening && moment(21, 59) == .evening && moment(22) == .quiet)
        #expect(moment(0) == .quiet && moment(4, 59) == .quiet && moment(5) == .day)
        let halfFive = 17 * 60 + 30
        #expect(moment(17, 29, quiet: halfFive) == .day && moment(17, 30, quiet: halfFive) == .quiet)
    }

    @Test("The picture at the top is the morning, the day, the evening or the night")
    func scenes() {
        func scene(_ moment: HomeMoment, _ hour: Int) -> HomeScene { HomeScene(moment, now: at(hour), calendar: calendar) }
        #expect(scene(.day, 7) == .morning && scene(.day, 11) == .day && scene(.evening, 19) == .evening && scene(.quiet, 23) == .night)
        #expect(!HomeScene.morning.isDark && !HomeScene.day.isDark && HomeScene.evening.isDark && HomeScene.night.isDark)
    }

    @Test("The warm line never says there is nothing when something waits")
    func warm() {
        for moment in HomeMoment.allCases {
            for hasEvents in [true, false] {
                for isOver in [true, false] {
                    for hasCards in [true, false] {
                        let line = HomeQuiet.line(hasEvents: hasEvents, isOver: isOver, hasCards: hasCards, somethingWaits: true, moment: moment)
                        #expect(line == nil || line == "Nothing that can't wait.")
                    }
                }
            }
        }
        #expect(HomeQuiet.line(hasEvents: true, isOver: true, hasCards: true, somethingWaits: false, moment: .evening) == "Nothing else tonight.")
        #expect(HomeQuiet.line(hasEvents: false, isOver: true, hasCards: false, somethingWaits: false, moment: .day) == "Nothing needs you. Enjoy it.")
    }

    // MARK: What each is worth

    private func reminder(_ id: String, due: Date?, hasTime: Bool = false, isDone: Bool = false) -> FamilyReminder {
        FamilyReminder(id: id, title: "Job \(id)", due: due, dueHasTime: hasTime, listID: "home", isDone: isDone)
    }

    @Test("To-dos need you today or the day after, and then they wait")
    func toDoCard() throws {
        let now = at(10)
        #expect(HomeCard.toDos([], now: now, calendar: calendar) == nil)
        let today = try #require(HomeCard.toDos([reminder("a", due: at(0)), reminder("b", due: at(15), hasTime: true)], now: now, calendar: calendar))
        #expect(today.kind == .due && today.reason == "2 things are due today." && today.by == at(15))
        #expect(today.says == ["reminder:a", "reminder:b"])
        let late = try #require(HomeCard.toDos([reminder("a", due: at(0, day: 11))], now: now, calendar: calendar))
        #expect(late.kind == .due && late.reason == "It was left from yesterday.")
        let old = try #require(HomeCard.toDos([reminder("a", due: at(0, day: 2))], now: now, calendar: calendar))
        #expect(old.kind == .canWait)
        #expect(judge([old]).shown.isEmpty && judge([old]).somethingWaits)
        let done = try #require(HomeCard.toDos([reminder("a", due: at(0), isDone: true)], now: now, calendar: calendar))
        #expect(done.kind == .canWait && !judge([done]).somethingWaits)
    }

    @Test("A bill needs you the day before and the day, and one a month away isn't on Home")
    func billCard() {
        func card(_ next: Date?) -> HomeCard? { HomeCard.bills(next: next, reminderID: "tax", now: at(10), calendar: calendar) }
        #expect(card(at(0))?.kind == .due && card(at(0, day: 13))?.when == .tomorrow)
        #expect(card(at(0, day: 14))?.kind == .canWait && card(at(0, day: 14))?.reason == "A bill or renewal is due in 2 days.")
        #expect(card(nil) == nil && card(at(0, day: 28)) == nil)
    }

    @Test("Someone coming, the house, no dinner, the shopping and the bag")
    func otherCards() {
        func visit(_ day: Int, ready: Bool = false) -> HomeCard { HomeCard.visit(on: at(0, day: day), isReady: ready, now: at(10), calendar: calendar) }
        #expect(visit(12).kind == .due && visit(12, ready: true).kind == .now)
        #expect(visit(13).when == .tomorrow && visit(15).kind == .worthKnowing)
        #expect(HomeCard.house(low: 0, due: 0, washingToday: false).kind == .canWait)
        #expect(HomeCard.house(low: 2, due: 1, washingToday: true).kind == .worthKnowing)
        #expect(HomeCard.noDinner(now: at(9), calendar: calendar).kind == .worthKnowing && HomeCard.noDinner(now: at(15), calendar: calendar).kind == .decision)
        #expect(HomeCard.shopping(toBuy: 0) == nil && HomeCard.shopping(toBuy: 1)?.reason == "There is 1 thing to buy.")
        #expect(HomeCard.packing(day: at(0, day: 13), leaveAt: nil, isDone: false, now: at(19), calendar: calendar).when == .tomorrow)
    }
}
