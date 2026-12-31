import Foundation
import Testing
@testable import InglenookCore

/// What Home learns from what is opened: counts only, one change a week, and nothing that must be seen. Dates are invented.
@Suite("Home, getting better")
struct HomeHabitsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    private let saturday = HomeTime(weekday: 7, part: .morning)
    private let list = HomeCardID.part(.shopping), gifts = HomeCardID.aside(.gifts)
    /// 09:30 on a Saturday, some weeks and days after 9 January 2027.
    private func at(week: Int, day: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: 9 + week * 7 + day, hour: 9, minute: 30)) ?? .distantPast
    }
    private func opened(_ card: HomeCardID, weeks: Range<Int>, in habits: HomeHabits = .empty) -> HomeHabits {
        var habits = habits
        for week in weeks { habits.opened(card, at: saturday, now: at(week: week), calendar: calendar) }
        return habits
    }
    private func seen(_ card: HomeCardID, weeks: Range<Int>, in habits: HomeHabits = .empty) -> HomeHabits {
        var habits = habits
        for week in weeks { habits.saw([card], at: saturday, now: at(week: week), calendar: calendar) }
        return habits
    }
    private func settled(_ habits: HomeHabits, _ mode: LearningMode = .learnAndShow, choices: HomeLayout = .standard, on date: Date) -> HomeHabits {
        var habits = habits
        habits.settle(mode, choices: choices, now: date, calendar: calendar)
        return habits
    }

    // MARK: Counting

    @Test("A time of the week is a weekday and a part of the day, and nothing is counted at night")
    func times() {
        #expect(HomeTime(at(week: 0), moment: .day, calendar: calendar) == saturday && saturday.words == "Saturday mornings")
        #expect(HomeTime(at(week: 0), moment: .evening, calendar: calendar)?.words == "Saturday evenings")
        #expect(HomeTime(at(week: 0), moment: .quiet, calendar: calendar) == nil)
    }

    @Test("Counted once each time of the week, however often Home is opened")
    func once() {
        var habits = seen(list, weeks: 0..<1)
        habits = seen(list, weeks: 0..<1, in: habits)
        #expect(habits.listings == ["Shopping list, Saturday mornings: opened 0 of 1 time"])
        habits = opened(list, weeks: 0..<2, in: habits)
        #expect(habits.listings == ["Shopping list, Saturday mornings: opened 2 of 2 times"])
    }

    @Test("Only counts are kept: a kind of card, a weekday, a part of the day, which week, and whether it was opened")
    func onlyCounts() throws {
        let habits = settled(opened(list, weeks: 0..<4), on: at(week: 4))
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(habits)) as? [String: Any])
        #expect(Set(json.keys).isSubset(of: ["tallies", "learned", "refused", "changedOn", "untold"]))
        let tally = try #require((json["tallies"] as? [[String: Any]])?.first)
        #expect(Set(tally.keys) == ["card", "time", "week", "isOpened"] && tally["card"] as? String == "shopping")
        let learned = try #require((json["learned"] as? [[String: Any]])?.first)
        #expect(Set(learned.keys) == ["card", "time", "lean", "times"])
    }

    @Test("Never health, money, check-ins or how anyone is coping")
    func neverCounted() {
        let never: [HomeCardID] = [.part(.movement), .part(.money), .part(.bills), .part(.checkIns), .part(.support), .aside(.statement), .aside(.nextWeek),
                                   .aside(.covers), .aside(.sitter), .aside(.questions), .aside(.extraSupport), .aside(.timer)]
        for card in never { #expect(!card.isCounted, "\(card.title)") }
        var habits = HomeHabits.empty
        habits.saw(never, at: saturday, now: at(week: 0), calendar: calendar)
        #expect(habits == .empty)
    }

    // MARK: Learning

    @Test("Opened three weeks out of a few it comes forward, at that time of the week only, and says why")
    func comesForward() throws {
        #expect(settled(opened(list, weeks: 0..<2), on: at(week: 2)).learned.isEmpty)
        let habits = settled(opened(list, weeks: 0..<3), on: at(week: 3))
        let one = try #require(habits.learned.first)
        #expect(one.words == "Shopping list comes forward on Saturday mornings, since you opened it then 3 times.")
        #expect(habits.leans(at: saturday, mode: .learnAndShow) == [list: .forward])
        #expect(habits.leans(at: HomeTime(weekday: 1, part: .morning), mode: .learnAndShow).isEmpty && habits.leans(at: nil, mode: .learnAndShow).isEmpty)
        #expect(habits.why(list, at: saturday, mode: .learnAndShow) == "You opened it on Saturday mornings 3 times, so it comes forward then.")
        // Opened three times in eight isn't a habit.
        let now = seen(list, weeks: 3..<8, in: opened(list, weeks: 0..<3))
        #expect(settled(now, on: at(week: 7, day: 1)).learned.isEmpty)
    }

    @Test("In front five weeks and never opened it waits, but not something that is of use just by being read")
    func movesBack() {
        #expect(settled(seen(gifts, weeks: 0..<4), on: at(week: 4)).learned.isEmpty)
        #expect(settled(seen(gifts, weeks: 0..<5), on: at(week: 5)).learned.map(\.lean) == [.back])
        #expect(settled(seen(.part(.house), weeks: 0..<8), on: at(week: 8)).learned.isEmpty)
    }

    @Test("One change a week at most, told once for two days")
    func oneAWeek() throws {
        var habits = HomeHabits.empty
        // Week by week, as it happens: a count from a week still to come is dropped.
        for week in 0..<4 { habits = opened(.part(.house), weeks: week..<(week + 1), in: opened(list, weeks: week..<(week + 1), in: habits)) }
        habits = settled(habits, on: at(week: 4))
        #expect(habits.learned.count == 1)
        let news = try #require(habits.news(now: at(week: 4), calendar: calendar))
        #expect(news == habits.learned.first)
        #expect(settled(habits, on: at(week: 4, day: 6)).learned.count == 1)
        #expect(habits.news(now: at(week: 4, day: 1), calendar: calendar) != nil && habits.news(now: at(week: 4, day: 2), calendar: calendar) == nil)
        var read = habits
        read.putNewsAway()
        #expect(read.news(now: at(week: 4), calendar: calendar) == nil && read.learned.count == 1)
        #expect(settled(habits, on: at(week: 5)).learned.count == 2)
    }

    @Test("Undo takes it back for good")
    func undone() throws {
        var habits = settled(opened(list, weeks: 0..<4), on: at(week: 4))
        habits.refuse(try #require(habits.learned.first), now: at(week: 4), calendar: calendar)
        #expect(habits.learned.isEmpty && habits.news(now: at(week: 4), calendar: calendar) == nil)
        habits = opened(list, weeks: 5..<9, in: habits)
        #expect(settled(habits, on: at(week: 9)).learned.isEmpty)
    }

    @Test("It fades once it isn't opened then any more")
    func fades() {
        let habits = settled(opened(list, weeks: 0..<3), on: at(week: 3))
        #expect(settled(habits, on: at(week: 5)).learned.count == 1)
        let later = seen(list, weeks: 4..<12, in: habits)
        #expect(settled(later, on: at(week: 12)).learned.isEmpty)
    }

    @Test("Off learns nothing and uses nothing. Ask me asks, and changes nothing until a yes")
    func switches() throws {
        let counted = opened(list, weeks: 0..<4)
        #expect(settled(counted, .off, on: at(week: 4)) == counted)
        var habits = settled(counted, .askMe, on: at(week: 4))
        #expect(habits.learned.isEmpty)
        let offer = try #require(habits.offer(choices: .standard, now: at(week: 4), calendar: calendar))
        #expect(offer.question == "Put Shopping list in front on Saturday mornings? You opened it then 4 times.")
        habits.accept(offer, now: at(week: 4), calendar: calendar)
        #expect(habits.learned == [offer] && habits.news(now: at(week: 4), calendar: calendar) == nil)
        #expect(habits.offer(choices: .standard, now: at(week: 4), calendar: calendar) == nil)
        #expect(habits.leans(at: saturday, mode: .off).isEmpty && habits.leans(at: saturday, mode: .askMe).count == 1)
    }

    @Test("What the person chose for a card is never learned over")
    func choiceWins() {
        var choices = HomeLayout.standard
        choices.choose(.less, for: list)
        #expect(settled(opened(list, weeks: 0..<4), choices: choices, on: at(week: 4)).learned.isEmpty)
    }

    // MARK: The vault

    @Test("An older vault opens with nothing counted and the switch at Ask me, and a damaged one still opens")
    func olderVault() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        json["homeHabits"] = nil
        func open() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        let old = try open()
        #expect(old.homeHabits == .empty && old.policy.learning.mode(for: .home) == .askMe)
        json["homeHabits"] = ["tallies": 4, "learned": [["card": 1]], "changedOn": "soon"]
        #expect(try open().homeHabits == .empty)
        json["homeHabits"] = 7
        #expect(try open().homeHabits == .empty)
    }

    @Test("It comes back from the vault as it was, and stays on this device")
    func kept() throws {
        var vault = Vault.fresh
        vault.homeHabits = settled(opened(list, weeks: 0..<4), on: at(week: 4))
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).homeHabits == vault.homeHabits)
        #expect(vault.forAnotherDevice().homeHabits == .empty)
        #expect(vault.restoring(.fresh).homeHabits == vault.homeHabits)
        // A choice made comes back too.
        vault.policy.learning.set(.learnAndShow, for: .home)
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).policy.learning.mode(for: .home) == .learnAndShow)
        vault.policy.learning.set(.off, for: .home)
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).policy.learning.mode(for: .home) == .off)
    }
}
