import Foundation
import Testing
@testable import InglenookCore

// What Home shows: the day and at most two other things, one in the evening and none once it is quiet. Every name and
// date is invented (rule 7).

@Suite("Home, calmer")
struct HomeDeckTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// Tuesday 12 January 2027.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute)) ?? .distantPast
    }
    private let day: [HomePart] = [.week, .today, .coming]

    private func arrange(_ cards: [HomeCard], pinned: Set<HomePart> = [], above: Set<HomePart> = [], said: Set<String> = [], taken: Int = 0,
                         _ moment: HomeMoment = .day, now: Date? = nil, after last: HomeDeck? = nil) -> HomeDeck {
        HomeDeck.arrange(cards, day: day, pinned: pinned, pinnedAbove: above, said: said, taken: taken, moment: moment, now: now ?? at(10), after: last)
    }

    private let gift = HomeCard(.aside(.gifts), .worthKnowing, reason: "A birthday")
    private let toDos = HomeCard(.part(.toDos), .needsYouToday, when: .today, reason: "2 due today")
    private let dinner = HomeCard(.part(.meals), .happeningToday, when: .today, reason: "Tonight's dinner")
    private let clash = HomeCard(.aside(.clashes), .needsYouToday, when: .tomorrow, reason: "A clash tomorrow")
    private let bag = HomeCard(.aside(.packing), .needsYouToday, when: .beforeLeaving, reason: "To take")
    private let shopping = HomeCard(.part(.shopping), .canWait, reason: "Waits")
    private let aims = HomeCard.undeclared(.aims)

    // MARK: How many

    @Test("The day and two other things, and the rest under one line")
    func two() {
        let deck = arrange([toDos, gift, dinner, clash, aims, shopping])
        #expect(deck.day == day)
        #expect(deck.shown == [.part(.toDos), .part(.meals)])
        #expect(deck.rest == [.aside(.gifts), .aside(.clashes), .part(.aims), .part(.shopping)])
        // Three, and the tiles as one.
        #expect(deck.moreCount == 4)
        #expect(HomeDeck.moreLine(deck.moreCount, moment: .day) == "4 more when you want them")
        #expect(HomeDeck.moreLine(1, moment: .day) == "1 more when you want it")
        // With nothing Around the house in use, and nothing else, there is no line at all.
        #expect(HomeDeck.arrange([], day: day, hasTiles: false, moment: .day, now: at(10)).moreCount == 0)
    }

    @Test("Eighteen things and it is still two")
    func many() {
        var cards = HomePart.allCases.filter { !day.contains($0) }.map { HomeCard(.part($0), .needsYouToday, when: .today, reason: "Now") }
        cards += HomeAside.allCases.map { HomeCard(.aside($0), .needsYouToday, when: .today, reason: "Now") }
        let deck = arrange(cards)
        #expect(deck.shown.count == 2)
        #expect(Set(deck.shown + deck.rest).count == cards.count)
        #expect(arrange(cards, .evening).shown.count == 1)
        #expect(arrange(cards, .quiet).shown.isEmpty)
    }

    @Test("What can wait is never put forward, so a quiet day is the day")
    func quietDay() {
        let deck = arrange([aims, shopping])
        #expect(deck.shown.isEmpty && deck.day == day && !deck.somethingWaits)
        #expect(deck.rest == [.part(.aims), .part(.shopping)])
        #expect(arrange([]).shown.isEmpty)
    }

    // MARK: What helps most now

    @Test("Before leaving, then today, then tomorrow, then anything else")
    func order() {
        #expect(arrange([gift, clash, toDos, bag]).above == [.aside(.packing)])
        #expect(arrange([gift, clash, toDos, bag]).below == [.part(.toDos)])
        #expect(arrange([gift, clash]).shown == [.aside(.clashes), .aside(.gifts)])
        #expect(arrange([gift, dinner, clash]).shown == [.part(.meals), .aside(.clashes)])
    }

    @Test("The sooner of two goes first, and a time already past counts for nothing")
    func byWhen() {
        func card(_ aside: HomeAside, by: Date?) -> HomeCard { HomeCard(.aside(aside), .needsYouToday, when: .today, reason: "", by: by) }
        #expect(arrange([card(.covers, by: nil), card(.mailDates, by: at(15)), card(.statement, by: at(12))]).shown == [.aside(.statement), .aside(.mailDates)])
        #expect(arrange([card(.covers, by: at(20)), card(.mailDates, by: at(9)), card(.statement, by: at(18))]).shown == [.aside(.statement), .aside(.covers)])
    }

    @Test("Something that has waited for days goes behind what is new")
    func doesNotClimb() {
        let old = HomeCard(.aside(.mailDates), .worthKnowing, reason: "", since: at(9, day: 5))
        let new = HomeCard(.aside(.skills), .worthKnowing, reason: "", since: at(9))
        #expect(arrange([old, new, gift]).shown == [.aside(.skills), .aside(.gifts)])
    }

    @Test("A card goes when it stops mattering")
    func until() {
        let tonight = HomeCard(.part(.meals), .happeningToday, when: .today, reason: "", until: at(21))
        #expect(arrange([tonight], now: at(20, 59)).shown == [.part(.meals)])
        let after = arrange([tonight], now: at(21))
        #expect(after.shown.isEmpty && after.rest.isEmpty)
    }

    @Test("A question about what the family sees always shows, and a note about it needn't")
    func coversWait() {
        let asking = HomeCard.covers(asking: 1), told = HomeCard.covers(asking: 0)
        #expect(asking.mustShow && !told.mustShow)
        #expect(arrange([toDos, dinner, asking], .quiet).shown == [.aside(.covers)])
        #expect(arrange([told], .quiet).shown.isEmpty)
    }

    // MARK: Said once

    @Test("Two cards never say the same thing, and a tile is still a way in")
    func saidOnce() {
        let bill = HomeCard(.part(.bills), .needsYouToday, when: .today, reason: "", says: [HomeCard.reminder("tax")])
        let list = HomeCard(.part(.toDos), .needsYouToday, when: .today, reason: "", by: at(12), says: [HomeCard.reminder("tax"), HomeCard.reminder("milk")])
        var deck = arrange([bill, list, gift])
        #expect(deck.shown == [.part(.toDos), .aside(.gifts)])
        #expect(deck.rest == [.part(.bills)] && deck.repeated == [.part(.bills)])
        // The day says its own events, so a line about one of them isn't said again anywhere.
        let visit = HomeCard(.aside(.visitTomorrow), .worthKnowing, when: .tomorrow, reason: "", says: [HomeCard.event("museum")])
        deck = arrange([visit, gift], said: [HomeCard.event("museum")])
        #expect(deck.shown == [.aside(.gifts)] && deck.rest.isEmpty)
        #expect(arrange([visit], said: [HomeCard.event("other")]).shown == [.aside(.visitTomorrow)])
    }

    @Test("The line under the date leaves out what a card on show says")
    func summary() {
        let parts = [TodaySummary.Part(text: "3 things on", target: .events), TodaySummary.Part(text: "1 to-do overdue", target: .overdue),
                     TodaySummary.Part(text: "Soup for dinner", target: .meals), TodaySummary.Part(text: "MOT runs out tomorrow", target: .bills)]
        let left = TodaySummary.unsaid(parts, beside: [.part(.toDos), .part(.meals)])
        #expect(left.map(\.text) == ["3 things on", "MOT runs out tomorrow"])
        #expect(TodaySummary.unsaid(parts, beside: []) == parts)
    }

    // MARK: Always, and kept there

    @Test("What always shows is over the day whatever the hour, and takes a place")
    func must() {
        let asking = HomeCard.checkIns(asking: 1, open: 2)
        var deck = arrange([toDos, dinner, asking])
        #expect(deck.above == [.part(.checkIns)] && deck.below == [.part(.toDos)])
        deck = arrange([toDos, asking], .quiet)
        #expect(deck.above == [.part(.checkIns)] && deck.below.isEmpty)
        // Three that always show are three, and nothing else.
        let timer = HomeCard(.aside(.timer), .needsYouToday, when: .today, reason: "", mustShow: true)
        let allergy = HomeCard(.part(.visitors), .needsYouToday, when: .today, reason: "", mustShow: true)
        #expect(arrange([toDos, timer, allergy, asking]).shown.count == 3)
        // A change waiting for a tap takes one too.
        #expect(arrange([toDos, dinner], taken: 1).shown == [.part(.toDos)])
        #expect(arrange([toDos, dinner], taken: 3).shown.isEmpty)
    }

    @Test("What was pinned is always there and counts, under the day or over it as it was put")
    func pinned() {
        #expect(arrange([toDos, dinner, aims], pinned: [.aims]).below == [.part(.toDos), .part(.aims)])
        let two = arrange([toDos, dinner, aims, shopping], pinned: [.aims, .shopping], above: [.shopping])
        #expect(two.above == [.part(.shopping)] && two.below == [.part(.aims)])
        #expect(two.rest == [.part(.toDos), .part(.meals)])
        #expect(two.somethingWaits)
        // Three pinned are three: nobody's choice is left out for want of a place.
        #expect(arrange([toDos, aims, shopping, dinner], pinned: [.aims, .shopping, .meals]).shown.count == 3)
        #expect(arrange([toDos, aims], pinned: [.aims], .evening).shown == [.part(.aims)])
        #expect(arrange([toDos, aims], pinned: [.aims], .quiet).shown.isEmpty)
    }

    // MARK: Joining

    @Test("A part that doesn't say what it is worth waits under more")
    func undeclared() {
        for part in HomePart.allCases where !day.contains(part) {
            let deck = arrange([.undeclared(part)])
            #expect(deck.shown.isEmpty && deck.rest == [.part(part)], "\(part)")
        }
    }

    // MARK: Evenings

    @Test("Evenings have the day with no week, and one thing about tonight or tomorrow")
    func evening() {
        let deck = arrange([gift, clash, shopping], .evening)
        #expect(deck.day == [.today, .coming])
        #expect(deck.shown == [.aside(.clashes)])
        #expect(deck.rest == [.part(.week), .aside(.gifts), .part(.shopping)])
        #expect(arrange([gift], .evening).shown.isEmpty)
    }

    @Test("Once it is quiet only tomorrow's line is left, and the day is under one more")
    func quiet() {
        let deck = arrange([toDos, gift, bag], .quiet)
        #expect(deck.day.isEmpty && deck.shown.isEmpty)
        #expect(deck.rest.prefix(3) == [.part(.week), .part(.today), .part(.coming)])
        #expect(HomeDeck.moreLine(deck.moreCount, moment: .quiet) == "The rest of Home")
    }

    @Test("The evening starts at six, or when this phone goes quiet, and the day at five")
    func moments() {
        func moment(_ hour: Int, _ minute: Int = 0, quiet: Int = 22 * 60) -> HomeMoment {
            HomeMoment(at(hour, minute), evening: EveningSettings(quietFrom: quiet), calendar: calendar)
        }
        #expect(moment(17, 59) == .day)
        #expect(moment(18) == .evening)
        #expect(moment(21, 59) == .evening)
        #expect(moment(22) == .quiet)
        #expect(moment(0) == .quiet)
        #expect(moment(4, 59) == .quiet)
        #expect(moment(5) == .day)
        let halfFive = 17 * 60 + 30
        #expect(moment(17, 29, quiet: halfFive) == .day)
        #expect(moment(17, 30, quiet: halfFive) == .quiet)
        #expect(moment(20, 30, quiet: 20 * 60 + 30) == .quiet)
    }

    @Test("The one line is about tomorrow, and in the small hours about the day that has begun")
    func night() {
        let ballet = FamilyEvent(id: "ballet", title: "Ballet", start: at(16, day: 13), end: at(17, day: 13), calendarID: "home")
        var night = HomeNight(events: [ballet], now: at(22, 30), calendar: calendar)
        #expect(night.title == "Tomorrow" && night.day == at(0, day: 13))
        #expect(night.line == "Starts with Ballet at 16:00.")
        night = HomeNight(events: [ballet], now: at(1, day: 13), calendar: calendar)
        #expect(night.title == "Today" && night.day == at(0, day: 13) && night.line.contains("Ballet"))
        #expect(HomeNight(events: [], now: at(23), calendar: calendar).line == "Nothing on. Sleep well.")
        // Not read is not free.
        #expect(!HomeNight(events: nil, now: at(23), calendar: calendar).line.contains("Nothing on"))
    }

    @Test("The warm line never says there is nothing when something waits")
    func warm() {
        for moment in HomeMoment.allCases {
            for hasEvents in [true, false] {
                for isOver in [true, false] {
                    let waiting = HomeQuiet.line(hasEvents: hasEvents, isOver: isOver, somethingWaits: true, moment: moment)
                    #expect(waiting == "Nothing that can't wait.")
                    let line = HomeQuiet.line(hasEvents: hasEvents, isOver: isOver, somethingWaits: false, moment: moment)
                    #expect(!line.isEmpty && !line.contains("\u{2014}"))
                }
            }
        }
    }

    // MARK: While it is on screen

    @Test("What was just dealt with keeps its place, and nothing jumps into the gap")
    func dealtWith() {
        let before = arrange([toDos, dinner, gift])
        #expect(before.shown == [.part(.toDos), .part(.meals)])
        let after = arrange([dinner, gift], after: before)
        #expect(after.shown == [.part(.toDos), .part(.meals)] && after.answered == [.part(.toDos)])
        #expect(after.rest == [.aside(.gifts)])
        // Worked out again it is the same.
        #expect(arrange([dinner, gift], after: after) == after)
        // The next time home opens, the next thing has the place.
        #expect(arrange([dinner, gift]).shown == [.part(.meals), .aside(.gifts)])
        // It doesn't outlast its part of the day.
        #expect(arrange([dinner, gift], .evening, after: before).shown == [.part(.meals)])
    }

    @Test("One taken off home keeps no place, and neither does a tile with nothing left in it")
    func takenOff() {
        let before = arrange([toDos, dinner, gift])
        let off = before.keeping { $0 != .part(.toDos) }
        #expect(arrange([dinner, gift], after: off).shown == [.part(.meals), .aside(.gifts)])
        #expect(arrange([toDos, gift], after: before).shown == [.part(.toDos), .aside(.gifts)])
    }

    @Test("One dealt with under more keeps its place there and isn't counted")
    func dealtWithUnderMore() {
        let before = arrange([toDos, dinner, gift, clash])
        #expect(before.rest == [.aside(.gifts), .aside(.clashes)] && before.moreCount == 3)
        let after = arrange([toDos, dinner, clash], after: before)
        #expect(after.rest == [.aside(.gifts), .aside(.clashes)] && after.moreCount == 2)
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
        #expect(today.kind == .needsYouToday && today.reason == "2 due today" && today.by == at(15))
        #expect(today.says == ["reminder:a", "reminder:b"])
        let late = try #require(HomeCard.toDos([reminder("a", due: at(0, day: 11))], now: now, calendar: calendar))
        #expect(late.kind == .needsYouToday && late.reason == "Left from yesterday")
        let old = try #require(HomeCard.toDos([reminder("a", due: at(0, day: 2))], now: now, calendar: calendar))
        #expect(old.kind == .canWait)
        #expect(arrange([old]).shown.isEmpty && arrange([old]).somethingWaits)
        let done = try #require(HomeCard.toDos([reminder("a", due: at(0), isDone: true)], now: now, calendar: calendar))
        #expect(done.kind == .canWait && !arrange([done]).somethingWaits)
    }

    @Test("A bill needs you the day before and the day, and never says an amount")
    func billCard() {
        func card(_ next: Date?) -> HomeCard { HomeCard.bills(next: next, reminderID: "tax", now: at(10), calendar: calendar) }
        #expect(card(at(0)).kind == .needsYouToday && card(at(0)).when == .today)
        #expect(card(at(0, day: 13)).when == .tomorrow)
        #expect(card(at(0, day: 14)).kind == .canWait && card(nil).kind == .canWait)
        #expect(!card(at(0)).reason.contains("£"))
    }

    @Test("Someone coming, the house, dinner and the bag")
    func otherCards() {
        func visit(_ day: Int, ready: Bool = false) -> HomeCard { HomeCard.visit(on: at(0, day: day), isReady: ready, now: at(10), calendar: calendar) }
        #expect(visit(12).kind == .needsYouToday && visit(12, ready: true).kind == .happeningToday)
        #expect(visit(13).when == .tomorrow && visit(15).kind == .worthKnowing)
        #expect(HomeCard.house(low: 0, due: 0, washingToday: false).kind == .canWait)
        #expect(HomeCard.house(low: 2, due: 1, washingToday: true).kind == .worthKnowing)
        func dinner(_ hour: Int, planned: Bool) -> HomeCard { HomeCard.dinner(isPlanned: planned, now: at(hour), calendar: calendar) }
        #expect(dinner(9, planned: false).kind == .worthKnowing && dinner(15, planned: false).kind == .needsYouToday)
        #expect(dinner(9, planned: true).id == .part(.meals) && dinner(9, planned: true).until == at(21))
        let bag = HomeCard.packing(day: at(0), leaveAt: 10 * 60 + 30, isDone: false, now: at(9), calendar: calendar)
        #expect(bag.when == .beforeLeaving && bag.until == at(10, 30))
        #expect(HomeCard.packing(day: at(0, day: 13), leaveAt: nil, isDone: false, now: at(19), calendar: calendar).when == .tomorrow)
    }
}
