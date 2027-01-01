import Foundation
import Testing
@testable import InglenookCore

@Suite("Week names")
struct WeekCycleTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }

    var newYork: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.firstWeekday = 1
        return calendar
    }

    func date(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text)!
    }

    // Monday 7 December 2026 is a Week A.
    var cycle: WeekCycle { WeekCycle(anchor: "2026-12-07", on: true) }

    @Test func theAnchorWeekHasTheFirstName() {
        #expect(cycle.name(on: date("2026-12-07T09:00:00Z"), calendar: london) == "Week A")
        #expect(cycle.name(on: date("2026-12-11T15:00:00Z"), calendar: london) == "Week A")
        // Sunday still belongs to the week that started on Monday.
        #expect(cycle.name(on: date("2026-12-13T20:00:00Z"), calendar: london) == "Week A")
    }

    @Test func theNextWeekHasTheSecondName() {
        #expect(cycle.name(on: date("2026-12-14T09:00:00Z"), calendar: london) == "Week B")
        #expect(cycle.name(on: date("2026-12-21T09:00:00Z"), calendar: london) == "Week A")
    }

    @Test func aDateAYearOnAcrossTheClockChange() {
        // 52 weeks on is an even number of weeks, so Week A again, after two clock changes.
        #expect(cycle.name(on: date("2027-12-06T09:00:00Z"), calendar: london) == "Week A")
        #expect(cycle.name(on: date("2027-06-14T09:00:00Z"), calendar: london) == "Week B")
    }

    @Test func aDateBeforeTheAnchor() {
        #expect(cycle.name(on: date("2026-11-30T09:00:00Z"), calendar: london) == "Week B")
        #expect(cycle.name(on: date("2026-11-23T09:00:00Z"), calendar: london) == "Week A")
        #expect(cycle.name(on: date("2025-12-08T09:00:00Z"), calendar: london) == "Week A")
        #expect(cycle.name(on: date("2025-12-15T09:00:00Z"), calendar: london) == "Week B")
    }

    @Test func aWeekStartsOnMondayInAUSCalendarToo() {
        // Every week runs Monday to Sunday, so Sunday 13 December still ends Week A.
        #expect(cycle.name(on: date("2026-12-12T17:00:00Z"), calendar: newYork) == "Week A")
        #expect(cycle.name(on: date("2026-12-13T17:00:00Z"), calendar: newYork) == "Week A")
        #expect(cycle.name(on: date("2026-12-14T17:00:00Z"), calendar: newYork) == "Week B")
    }

    @Test func threeNames() {
        let three = WeekCycle(names: ["Mum", "Dad", "Gran"], anchor: "2026-12-07", on: true)
        let names = [0, 1, 2, 3, -1].map { weeks in
            three.name(on: date("2026-12-09T12:00:00Z").addingTimeInterval(Double(weeks) * 7 * 86_400), calendar: london)
        }
        #expect(names == ["Mum", "Dad", "Gran", "Mum", "Gran"])
    }

    @Test func reAnchoringMakesThisWeekTheChosenName() {
        let now = date("2027-01-13T09:00:00Z")
        #expect(cycle.name(on: now, calendar: london) == "Week B")
        let moved = cycle.anchored(to: now, name: "Week A", calendar: london)
        #expect(moved.name(on: now, calendar: london) == "Week A")
        #expect(moved.name(on: now.addingTimeInterval(7 * 86_400), calendar: london) == "Week B")
        #expect(moved.on)

        let three = WeekCycle(names: ["Mum", "Dad", "Gran"], anchor: "2026-12-07", on: true)
        let gran = three.anchored(to: now, name: "Gran", calendar: london)
        #expect(gran.name(on: now, calendar: london) == "Gran")
        #expect(gran.name(on: now.addingTimeInterval(7 * 86_400), calendar: london) == "Mum")
    }

    @Test func anUnknownNameLeavesTheCycleAlone() {
        #expect(cycle.anchored(to: date("2027-01-06T09:00:00Z"), name: "Week Z", calendar: london) == cycle)
    }

    @Test func namesAreTidied() {
        let long = WeekCycle(names: ["  A very long name for a week  ", "Line one\nline two", "", "Four", "Five"])
        #expect(long.names == ["A very long name for", "Line one line two", "Week C", "Four"])
        #expect(long.names.map(\.count).max() ?? 0 <= WeekCycle.maxNameLength)
        #expect(WeekCycle(names: ["Only one"]).names == ["Only one", "Week B"])
        #expect(WeekCycle(names: []).names == ["Week A", "Week B"])
    }

    @Test func aFreshCycleIsOff() {
        #expect(!WeekCycle().on)
        #expect(!Vault.fresh.weekCycle.on)
        #expect(cycle.nameIfOn(on: date("2026-12-07T09:00:00Z"), calendar: london) == "Week A")
        #expect(WeekCycle.off.nameIfOn(on: date("2026-12-07T09:00:00Z"), calendar: london) == nil)
    }

    @Test func aVaultSavedBeforeWeekNamesStillOpens() throws {
        let key = VaultCrypto.newKey()
        var vault = Vault()
        vault.weekCycle = cycle
        let sealed = try VaultCrypto.seal(vault, key: key)
        #expect(try VaultCrypto.open(sealed, key: key).weekCycle == cycle)

        let json = try JSONEncoder().encode(Vault())
        var object = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        object.removeValue(forKey: "weekCycle")
        let older = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(Vault.self, from: older).weekCycle == .off)
    }

    // MARK: Outside the lock

    func settings(_ level: BriefingLevel, cycle: WeekCycle) -> LockScreenSettings {
        LockScreenSettings.make(briefing: BriefingSettings(level: level), calendarReadable: true,
                                personTags: ["sam": "Sam"], weekCycle: cycle)
    }

    @Test func theLockScreenFileCarriesTheNamesOnlyAtDetails() {
        #expect(settings(.details, cycle: cycle).weekCycle == cycle)
        #expect(settings(.summary, cycle: cycle).weekCycle == nil)
        #expect(settings(.off, cycle: cycle).weekCycle == nil)
        #expect(settings(.details, cycle: .off).weekCycle == nil)
    }

    @Test func summaryNeverCarriesTheName() throws {
        var vault = Vault()
        vault.weekCycle = WeekCycle(names: ["With Mum", "With Dad"], anchor: "2026-12-07", on: true)
        vault.briefing = BriefingSettings(level: .summary)
        vault.policy.set(Grant(access: .read), for: .calendar)
        let outside = vault.lockScreenSettings
        let data = try JSONEncoder().encode(outside)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(!text.contains("With Mum"))
        #expect(!text.contains("With Dad"))

        let now = date("2026-12-14T09:00:00Z")
        let board = try #require(WidgetBoardBuilder.build(now: now, events: [], level: .summary, calendar: london,
                                                          weekCycle: vault.weekCycle))
        #expect(board.weekName == nil)
        let briefing = try #require(BriefingBuilder.build(for: now, events: [], level: .summary, calendar: london,
                                                          weekCycle: vault.weekCycle))
        #expect(!briefing.body.contains("With"))
    }

    @Test func detailsShowsTheName() throws {
        let now = date("2026-12-14T09:00:00Z")
        let board = try #require(WidgetBoardBuilder.build(now: now, events: [], level: .details, calendar: london,
                                                          weekCycle: cycle))
        #expect(board.weekName == "Week B")
        let briefing = try #require(BriefingBuilder.build(for: now, events: [], level: .details, calendar: london,
                                                          weekCycle: cycle))
        #expect(briefing.lines == ["It's Week B", "Nothing on."])
        let plain = try #require(BriefingBuilder.build(for: now, events: [], level: .details, calendar: london))
        #expect(plain.lines == ["Nothing on."])
    }
}
