import Foundation
import Testing
@testable import InglenookCore

/// One new thing at a time on Home, with invented people and dates.
@Suite("One new thing at a time")
struct NextThingTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }
    /// A Monday, at 9 in the morning.
    private let monday = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!

    private func day(_ days: Int) -> Date { Self.calendar.date(byAdding: .day, value: days, to: monday)! }

    private func facts(_ vault: Vault, on days: Int = 0, places: Set<FeaturePlace> = Set(FeaturePlace.allCases), reminders: [FamilyReminder] = [],
                       bills: Int = 0, hasBudget: Bool? = false, events: [FamilyEvent]? = nil) -> NextThingFacts {
        NextThingFacts(vault: vault, places: places, reminders: reminders, bills: bills, hasBudget: hasBudget, events: events,
                       now: day(days), calendar: Self.calendar)
    }

    private func picking(_ places: [FeaturePlace]) -> Vault {
        var vault = Vault()
        places.forEach { vault.homeLayout.togglePick($0) }
        return vault
    }

    /// Home opened on a day, and what it then offers.
    private func open(_ vault: inout Vault, on days: Int, bills: Int = 0) -> NextThing? {
        vault.nextThings.settle(facts(vault, on: days, bills: bills))
        return vault.nextThings.showing(facts(vault, on: days, bills: bills))
    }

    private func event(from start: Date, hours: Double) -> FamilyEvent {
        FamilyEvent(id: "1", title: "Swimming", start: start, end: start.addingTimeInterval(hours * 3600), calendarID: "a")
    }

    @Test("Nothing on the first day, then what matters most, in order, one a day")
    func startsWithWhatMatters() {
        var vault = picking([.house, .stars])
        #expect(open(&vault, on: 0) == nil)
        #expect(open(&vault, on: 1) == .picked(.house))
        #expect(open(&vault, on: 1) == .picked(.house))
        vault.nextThings.answer(.no)
        #expect(open(&vault, on: 1) == nil)
        #expect(open(&vault, on: 2) == .picked(.stars))
    }

    @Test("After the first week there is one a week at most")
    func slowsDown() {
        var vault = picking([.house, .stars, .books])
        _ = open(&vault, on: 0)
        #expect(open(&vault, on: 8) == .picked(.house))
        vault.nextThings.answer(.yes)
        #expect(open(&vault, on: 14) == nil)
        #expect(open(&vault, on: 15) == .picked(.stars))
    }

    @Test("No thanks means never again, and neither is the same feature offered for another reason")
    func noIsNo() {
        var vault = picking([.meals])
        vault.meals.list.items = (0..<3).map { GroceryItem(name: "Thing \($0)", addedAt: day(-10)) }
        _ = open(&vault, on: 0)
        #expect(open(&vault, on: 1) == .picked(.meals))
        vault.nextThings.answer(.no)
        for later in 2...13 { #expect(open(&vault, on: later) == nil) }
        #expect(open(&vault, on: 14) == .outside)
    }

    @Test("One nobody answers goes after a week, and doesn't come back")
    func goesByItself() {
        var vault = picking([.house])
        _ = open(&vault, on: 0)
        #expect(open(&vault, on: 1) == .picked(.house))
        #expect(open(&vault, on: 7) == .picked(.house))
        #expect(open(&vault, on: 8) == nil)
        #expect(vault.nextThings.listings == ["The house: not answered"])
        #expect(open(&vault, on: 9) == nil)
    }

    @Test("What is set up already isn't offered, and goes if it is set up meanwhile")
    func notWhatIsStarted() {
        var vault = picking([.stars, .house])
        vault.stars.on = true
        _ = open(&vault, on: 0)
        #expect(open(&vault, on: 1) == .picked(.house))
        vault.gifts.people = [GiftPerson(name: "Gran")]
        vault.homeLayout.togglePick(.house)
        #expect(open(&vault, on: 1) == nil)
        #expect(vault.nextThings.listings == ["The house: not answered"])
    }

    @Test("Each has its own reason")
    func reasons() {
        var vault = Vault()
        #expect(facts(vault).useful.isEmpty)

        func late(_ days: Int, _ repeats: ReminderRepeat) -> FamilyReminder {
            FamilyReminder(id: "1", title: "Water the plants", due: day(-days), listID: "a", repeats: repeats)
        }
        #expect(facts(vault, reminders: [late(2, .daily)]).useful == [.checkIn])
        #expect(facts(vault, reminders: [late(14, .weekly)]).useful == [.checkIn])
        #expect(facts(vault, reminders: [late(1, .daily), late(13, .weekly), late(30, .never)]).useful.isEmpty)

        #expect(facts(vault, bills: 3).useful == [.budget])
        #expect(facts(vault, bills: 2).useful.isEmpty)
        #expect(facts(vault, bills: 3, hasBudget: true).useful.isEmpty)
        #expect(facts(vault, bills: 3, hasBudget: nil).useful.isEmpty)

        vault.meals.list.items = (0..<3).map { GroceryItem(name: "Thing \($0)", addedAt: day(-7)) }
        #expect(facts(vault).useful == [.dinners])
        vault.meals.list.items = (0..<3).map { GroceryItem(name: "Thing \($0)", fromPlan: true, addedAt: day(-7)) }
        #expect(facts(vault).useful.isEmpty)

        vault.profiles.people = [FamilyProfile(name: "Percy", stage: .child, birthMonth: 2)]
        #expect(facts(vault).useful == [.gifts])
        vault.profiles.people = [FamilyProfile(name: "Robin", stage: .adult, birthMonth: 2)]
        #expect(facts(vault).useful.isEmpty)
    }

    @Test("A weekend is only free when the calendar has been read and has nothing in it")
    func freeWeekends() {
        let vault = Vault(), wednesday = event(from: day(2), hours: 1)
        #expect(facts(vault, on: 1, events: [wednesday]).useful == [.daysOut])
        #expect(facts(vault, on: 0, events: [wednesday]).useful.isEmpty)
        #expect(facts(vault, on: 5, events: [wednesday]).useful.isEmpty)
        #expect(facts(vault, on: 1, events: []).useful.isEmpty)
        #expect(facts(vault, on: 1, events: nil).useful.isEmpty)
        #expect(facts(vault, on: 1, events: [wednesday, event(from: day(6), hours: 1)]).useful.isEmpty)
        #expect(facts(vault, on: 1, events: [event(from: day(4), hours: 48)]).useful.isEmpty)
        #expect(facts(vault, on: 1, events: [event(from: day(7), hours: 1)]).useful == [.daysOut])
    }

    @Test("Nothing from an area left out, for a feature this device hasn't got, or with a figure while numbers are hidden")
    func staysInBounds() {
        var vault = Vault()
        vault.whatIUse.begin()
        HelpArea.allCases.forEach { vault.whatIUse.tick($0, $0 == .meals) }
        vault.whatIUse.confirm()
        vault.whatIUse.finish()
        #expect(facts(vault, bills: 3).useful.isEmpty)

        var picked = picking([.healthPlan, .firsts, .books])
        #expect(facts(picked, places: [.healthPlan, .books]).useful == [.picked(.healthPlan), .picked(.books)])
        picked.healthPlan.numbersHidden = true
        #expect(facts(picked).useful == [.picked(.firsts), .picked(.books)])
    }

    @Test("A budget offer waits while money is locked")
    func waitsForMoney() {
        var vault = Vault()
        _ = open(&vault, on: 0)
        #expect(open(&vault, on: 1, bills: 3) == .budget)
        let locked = facts(vault, on: 2, bills: 3, hasBudget: nil)
        vault.nextThings.settle(locked)
        #expect(vault.nextThings.showing(locked) == nil)
        #expect(open(&vault, on: 3, bills: 3) == .budget)
    }

    @Test("It is kept on this device, comes back as it was, and can be cleared")
    func isKept() throws {
        var vault = picking([.house])
        _ = open(&vault, on: 0)
        _ = open(&vault, on: 1)
        vault.nextThings.answer(.no)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.nextThings == vault.nextThings && back.nextThings.listings == ["The house: no thanks"])
        #expect(vault.forAnotherDevice().nextThings.isEmpty)
        vault.nextThings.clear(now: day(2))
        #expect(vault.nextThings.isEmpty && open(&vault, on: 2) == nil)
        #expect(open(&vault, on: 3) == .picked(.house))
    }

    @Test("Every one has its words, and is found again by its name")
    func words() {
        for thing in FeaturePlace.allCases.map(NextThing.picked) + NextThing.others {
            #expect(NextThing(id: thing.id) == thing)
            #expect(!thing.title.isEmpty && thing.line.hasSuffix("."))
            #expect(!thing.opensGuide || thing.place != nil)
        }
        #expect(NextThing(id: "something new") == nil)
    }
}
