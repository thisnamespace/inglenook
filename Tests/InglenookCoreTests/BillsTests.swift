import Foundation
import Testing
@testable import InglenookCore

/// Bills and renewals: the list, what the widget may say, the notices and the passport check.
/// Every name, date and price is invented.
@Suite("Bills and renewals")
struct BillsTests {
    static let utc: Calendar = DueTests.utc
    /// Friday 1 January 2027, 12:00 UTC.
    static let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 12))!

    static func date(_ month: Int, _ day: Int, year: Int = 2027, hour: Int = 0) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    static func item(_ title: String, _ kind: DueKind, _ due: Date?, price: Price? = nil, lead: Int? = nil) -> DueItem {
        DueItem(id: title, title: title, due: due, extras: DueExtras(kind: kind, leadDays: lead, price: price))
    }

    static let tax = item("Council tax", .bill, date(1, 5), price: Price(pence: 18_250, period: .monthly))
    static let mot = item("MOT", .mot, date(3, 20))
    static let films = item("Film service", .subscription, date(1, 28), price: Price(pence: 999, period: .monthly))
    static let gas = item("Boiler cover", .insurance, date(12, 30, year: 2026), price: Price(pence: 24_000, period: .yearly))
    static let all = [mot, films, tax, gas, item("Rent review", .renewal, nil), item("Library books", .library, date(1, 2))]

    @Test func theListIsByDateWithTheNextOneFirst() {
        let page = BillsPage.build(Self.all, now: Self.now, calendar: Self.utc)
        #expect(page.next?.title == "Council tax")
        #expect(page.sections.map(\.kind) == [.past, .month, .later, .undated])
        #expect(page.sections.map { $0.items.map(\.title) } == [["Boiler cover"], ["Council tax", "Film service"], ["MOT"], ["Rent review"]])
        #expect(BillsPage.build([], now: Self.now, calendar: Self.utc).isEmpty)
    }

    @Test func datesReadAsAPersonSaysThem() {
        func when(_ date: Date) -> String { Bills.when(date, now: Self.now, calendar: Self.utc) }
        #expect(when(Self.date(1, 1)) == "Today")
        #expect(when(Self.date(1, 2)) == "Tomorrow")
        #expect(when(Self.date(1, 8)) == "Friday 8 January, in 7 days")
        #expect(when(Self.date(12, 31, year: 2026)) == "31 December 2026, yesterday")
        #expect(when(Self.date(12, 29, year: 2026)) == "29 December 2026, 3 days ago")
    }

    @Test func theTotalSpreadsEachPriceOverTheYear() {
        // 182.50 x 12 + 9.99 x 12 + 240 = 2549.88 a year.
        #expect(Bills.total(Self.all) == "About £212.49 a month, £2,549.88 a year, for the 3 with a price.")
        #expect(Bills.total([Self.mot]) == nil)
        #expect(Bills.total([Self.item("Film trial", .trial, Self.date(1, 9), price: Price(pence: 999, period: .monthly))]) == nil)
        #expect(Bills.money(123_456_700) == "£1,234,567")
        #expect(Bills.money(5) == "£0.05")
    }

    @Test func anAmountIsReadAsTyped() {
        #expect(Bills.pence(from: "9.99") == 999)
        #expect(Bills.pence(from: "£1,200") == 120_000)
        #expect(Bills.pence(from: "12.5") == 1_250)
        #expect(Bills.pence(from: ".50") == 50)
        for wrong in ["", ".", "ten", "1.2.3", "9.999", "-4", "£"] { #expect(Bills.pence(from: wrong) == nil) }
    }

    @Test func aPriceRiseIsSaid() {
        let before = DueExtras(kind: .subscription, price: Price(pence: 999, period: .monthly))
        let after = Bills.priced(before, Price(pence: 1_099, period: .monthly))
        #expect(Bills.rise(after) == "Up from £9.99 a month")
        // Saving it again with the same price keeps what it was.
        #expect(Bills.rise(Bills.priced(after, after.price)) == "Up from £9.99 a month")
        #expect(Bills.rise(Bills.priced(after, Price(pence: 899, period: .monthly))) == nil)
        #expect(Bills.rise(before) == nil)
    }

    @Test func aBillPaidEveryThreeMonthsRepeats() {
        #expect(DueRules.repeats(for: DueExtras(kind: .bill, price: Price(pence: 4_000, period: .quarterly))) == .quarterly)
        #expect(ReminderRepeat.quarterly.label == "Every 3 months")
        let bill = FamilyReminder(id: "a", title: "Water", listID: "l", listTitle: DueList.renewals.title, repeats: .quarterly)
        // It comes round, but it is nobody's chore, so it earns no star and is never "overdue chores".
        #expect(!bill.isChore)
        #expect(FamilyReminder(id: "b", title: "Bins", listID: "l", listTitle: "Home", repeats: .weekly).isChore)
    }

    @Test func aNoteFollowsTheReminderFromPhoneToPhone() {
        var reminder = FamilyReminder(id: "this-phone", title: "Water", due: Self.date(1, 9), listID: "l",
                                      listTitle: "Bills and renewals", externalID: "everywhere")
        let notes = ["everywhere": DueExtras(kind: .bill)]
        #expect(DueRules.items(in: [reminder], extras: notes).first?.kind == .bill)
        reminder.id = "another-id"
        #expect(DueRules.items(in: [reminder], extras: notes).first?.kind == .bill)
    }

    // MARK: Outside the lock

    /// The amount is the one thing that must never leave the vault for the widget.
    @Test func theWidgetNeverHasAnAmount() throws {
        for level in BriefingLevel.allCases {
            let outside = BillsBoard.outside(Self.all, level: level, now: Self.now, calendar: Self.utc)
            let text = String(decoding: try JSONEncoder().encode(outside), as: UTF8.self)
            #expect(!text.contains("18250") && !text.contains("price") && !text.contains("pence") && !text.contains("£"))
            if level != .details { #expect(!text.contains("Council")) }
        }
        #expect(BillsBoard.outside(Self.all, level: .off, now: Self.now, calendar: Self.utc) == nil)
        #expect(BillsBoard.outside([Self.gas], level: .details, now: Self.now, calendar: Self.utc) == nil)
    }

    @Test func theWidgetSaysWhatIsNextAtEachLevel() throws {
        let names = try #require(BillsBoard.outside(Self.all, level: .details, now: Self.now, calendar: Self.utc))
        #expect(names.map(\.title) == ["Council tax", "Film service", "MOT"])
        let board = BillsBoard.build(names, level: .details, now: Self.now, calendar: Self.utc)
        #expect(board.lines.map { "\($0.title), \($0.when)" } == ["Council tax, Tuesday", "Film service, 28 January", "MOT, 20 March"])
        let counts = try #require(BillsBoard.outside(Self.all, level: .summary, now: Self.now, calendar: Self.utc))
        let counted = BillsBoard.build(counts, level: .summary, now: Self.now, calendar: Self.utc)
        #expect(counted.lines.isEmpty)
        #expect(counted.count == "1 bill due this week")
        // A few days later, with Inglenook not opened, the paid one has gone by and the next moves up.
        let later = BillsBoard.build(names, level: .details, now: Self.date(1, 27, hour: 9), calendar: Self.utc)
        #expect(later.lines.first?.title == "Film service")
        #expect(later.lines.first?.when == "Tomorrow")
        #expect(BillsBoard.build([], level: .summary, now: Self.now, calendar: Self.utc).count == "Nothing due this week")
    }

    // MARK: Notices

    @Test func aNoticeComesOnceWhenItsLeadTimeStarts() {
        let briefing = BriefingSettings(level: .details, hour: 7, minute: 30)
        let cover = Self.item("Home cover", .insurance, Self.date(2, 20), price: Price(pence: 30_000, period: .yearly))
        let nudges = BillNudges.build([Self.tax, cover, Self.mot], briefing: briefing, now: Self.now, calendar: Self.utc)
        // 3 days before the 5th, 28 before 20 February, and 30 before 20 March.
        #expect(nudges.map(\.fire) == [Self.date(1, 2, hour: 7).addingTimeInterval(1800), Self.date(1, 23, hour: 7).addingTimeInterval(1800),
                                       Self.date(2, 18, hour: 7).addingTimeInterval(1800)])
        #expect(nudges[0].body == "Council tax is due in 3 days.")
        #expect(nudges[1].body == "Home cover runs out in 28 days. Compare prices first.")
        #expect(!nudges.contains { $0.body.contains("£") })
        let counts = BillNudges.build([Self.tax], briefing: BriefingSettings(level: .summary), now: Self.now, calendar: Self.utc)
        #expect(counts.map(\.body) == ["1 bill or renewal is coming up"])
        #expect(BillNudges.build([Self.tax], briefing: .off, now: Self.now, calendar: Self.utc).isEmpty)
        // One already inside its lead time is on the list, and has no notice left to send.
        #expect(BillNudges.build([Self.item("Rent", .bill, Self.date(1, 3))], briefing: briefing, now: Self.now, calendar: Self.utc).isEmpty)
    }

    @Test func severalOnOneMorningAreOneNotice() {
        let bills = ["Gas", "Phone", "Water", "Rent"].map { Self.item($0, .bill, Self.date(1, 9)) }
        let nudges = BillNudges.build(bills, briefing: BriefingSettings(level: .details), now: Self.now, calendar: Self.utc)
        #expect(nudges.count == 1)
        #expect(nudges.first?.body.hasSuffix("and 1 more") == true)
    }

    @Test func theSwitchStartsOff() throws {
        #expect(!NudgeSettings().isOn(.bills))
        #expect(Vault.fresh.due.isEmpty)
        #expect(LockScreenSettings.off.bills == nil)
    }

    @Test func theNotesAreKeptInTheVault() throws {
        var vault = Vault.fresh
        vault.due["a"] = DueExtras(kind: .bill, price: Price(pence: 4_000, period: .quarterly), compareFirst: true)
        let again = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(again.due == vault.due)
    }

    // MARK: Passports

    static func event(_ title: String, _ from: Date, _ to: Date) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: from, end: to, isAllDay: true, calendarID: "c", calendarTitle: "Home")
    }

    @Test func aTripTooCloseToAPassportsDateIsSaid() throws {
        let spain = Self.event("Holiday in Spain", Self.date(7, 20), Self.date(8, 5))
        func warning(_ runsOut: Date, _ events: [FamilyEvent]) -> String? {
            PassportCheck.warning(runsOut: runsOut, events: events, now: Self.now, calendar: Self.utc)
        }
        let close = try #require(warning(Self.date(8, 24), [spain]))
        #expect(close.hasPrefix("Holiday in Spain ends 4 August 2027, 20 days before this passport runs out."))
        #expect(close.contains("gov.uk"))
        let after = try #require(warning(Self.date(7, 1), [spain]))
        #expect(after.contains("after this passport runs out"))
        #expect(warning(Self.date(6, 1, year: 2028), [spain]) == nil)
        // Not a trip, or over already.
        #expect(warning(Self.date(8, 24), [Self.event("School holidays", Self.date(7, 20), Self.date(9, 1)),
                                           Self.event("Dentist", Self.date(7, 20), Self.date(7, 21)),
                                           Self.event("Holiday in Wales", Self.date(12, 1, year: 2026), Self.date(12, 5, year: 2026))]) == nil)
    }
}
