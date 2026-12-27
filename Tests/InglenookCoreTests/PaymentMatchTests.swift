import Foundation
@testable import InglenookCore
import Testing

/// Counting payments once and checking a statement against Bills. Everything here is invented.
@Suite("Money: matching payments") struct PaymentMatchTests {
    static func day(_ year: Int, _ month: Int, _ day: Int) -> StatementDay { StatementDay(year: year, month: month, day: day)! }

    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    static func bill(_ id: String, _ title: String, _ kind: DueKind = .bill, service: String? = nil,
                     pence: Int?, _ period: BillingPeriod = .monthly, due: Date?) -> DueItem {
        DueItem(id: id, title: title, due: due,
                extras: DueExtras(kind: kind, price: pence.map { Price(pence: $0, period: period) }, service: service))
    }

    // MARK: Days

    @Test func daysCountAcrossMonthsAndYears() {
        #expect(Self.day(2026, 12, 30).days(to: Self.day(2027, 1, 2)) == 3)
        #expect(Self.day(2028, 2, 28).adding(days: 1) == Self.day(2028, 2, 29))
        #expect(Self.day(2027, 2, 28).adding(days: 1) == Self.day(2027, 3, 1))
        #expect(Self.day(2027, 1, 31).adding(months: 1) == Self.day(2027, 2, 28))
        #expect(Self.day(2026, 12, 15).adding(months: -12) == Self.day(2025, 12, 15))
        let start = Self.day(2026, 1, 1)
        for offset in stride(from: -800, through: 800, by: 37) {
            #expect(start.adding(days: offset).days(to: start) == -offset)
        }
        #expect(StatementDay(Self.date(2026, 12, 27), calendar: Self.calendar) == Self.day(2026, 12, 27))
    }

    // MARK: Counting once

    static let december = """
    Date,Description,Amount,Balance
    01/12/2026,DD HEARTHSTONE ENERGY,-85.00,915.00
    03/12/2026,CORNER SHOP,-5.00,910.00
    03/12/2026,CORNER SHOP,-5.00,905.00
    20/12/2026,CAFE BY THE HARBOUR,-6.40,898.60
    """

    /// The same account, exported from 15 December: the last three lines of December again, and more.
    static let overlapping = """
    Date,Description,Amount,Balance
    20/12/2026,CAFE BY THE HARBOUR,-6.40,898.60
    02/01/2027,DD HEARTHSTONE ENERGY,-85.00,813.60
    """

    /// Someone else's account, with a five pound spend at the same shop on the same day.
    static let partners = """
    Date,Description,Amount,Balance
    03/12/2026,CORNER SHOP,-5.00,95.00
    04/12/2026,BOOKSHOP ON THE QUAY,-12.00,83.00
    05/12/2026,STREAMLY,-9.99,73.01
    """

    @Test func anOverlapIsCountedOnce() throws {
        let payments = Payment.from(try StatementReader.read(csv: Self.december)) + Payment.from(try StatementReader.read(csv: Self.overlapping))
        let merged = PaymentDedupe.merge(payments)
        #expect(merged.count == 5)
        #expect(merged.filter { $0.payee == "CAFE BY THE HARBOUR" }.count == 1)
        #expect(merged.filter { $0.payee == "CORNER SHOP" }.count == 2, "Two coffees on one day are two payments")
        #expect(merged.map(\.day) == merged.map(\.day).sorted())
    }

    @Test func anotherAccountIsNeverMergedAway() throws {
        let payments = Payment.from(try StatementReader.read(csv: Self.december)) + Payment.from(try StatementReader.read(csv: Self.partners))
        #expect(PaymentDedupe.merge(payments).count == 7)
    }

    // MARK: Against Bills

    static let statement = """
    Date,Type,Description,Paid out,Paid in,Balance
    01/12/2026,DD,NORTHTOWN COUNCIL,142.00,,858.00
    02/12/2026,DD,HEARTHSTONE ENERGY,91.50,,766.50
    06/12/2026,DD,STREAMLY.COM,9.99,,756.51
    08/12/2026,DD,KESTREL MOBILE,15.00,,741.51
    12/12/2026,DD,SWIMSCHOOL LTD,32.00,,709.51
    14/12/2026,DEB,CORNER SHOP,4.20,,705.31
    """

    @Test func eachBillIsFoundOrSaidNotToBe() throws {
        let read = try StatementReader.read(csv: Self.statement)
        let bills = [
            Self.bill("tax", "Council tax", pence: 14_200, due: Self.date(2027, 1, 1)),
            Self.bill("energy", "Energy", service: "Hearthstone Energy", pence: 8_500, due: Self.date(2027, 1, 2)),
            Self.bill("tv", "Films", .subscription, service: "Streamly", pence: 999, due: Self.date(2027, 1, 4)),
            Self.bill("phone", "Phone", pence: 1_500, due: Self.date(2027, 1, 9)),
            Self.bill("water", "Water", service: "Riverside Water", pence: 3_800, due: Self.date(2027, 1, 10)),
            Self.bill("car", "Car insurance", .insurance, pence: 40_000, .yearly, due: Self.date(2027, 3, 3)),
            Self.bill("trial", "Trial", .trial, service: "Puzzlebox", pence: 499, due: Self.date(2026, 12, 10)),
            Self.bill("gym", "Gym", pence: nil, due: Self.date(2027, 1, 5))
        ]
        let expected = PaymentMatch.expected(from: bills, from: read.first!, to: read.last!, calendar: Self.calendar)
        #expect(expected.map(\.origin) == [.bill("tax"), .bill("energy"), .bill("tv"), .bill("phone"), .bill("water")])
        #expect(expected.map(\.day) == [Self.day(2026, 12, 1), Self.day(2026, 12, 2), Self.day(2026, 12, 4), Self.day(2026, 12, 9), Self.day(2026, 12, 10)])

        let result = PaymentMatch.reconcile(expected: expected, found: Payment.from(read))
        #expect(result.matched.map(\.expected.origin) == [.bill("tax"), .bill("tv")])
        #expect(result.matched.map(\.found.payee) == ["NORTHTOWN COUNCIL", "STREAMLY.COM"])
        #expect(result.unsure.map(\.expected.origin) == [.bill("energy"), .bill("phone")])
        #expect(result.unsure.map(\.reason) == [.amountDiffers, .payeeDiffers])
        #expect(result.neverAppeared.map(\.origin) == [.bill("water")])
        #expect(result.addedFromStatement.map(\.payee) == ["SWIMSCHOOL LTD"])
    }

    @Test func oneLineMatchesOneBill() throws {
        let read = try StatementReader.read(csv: Self.statement)
        let twice = [
            Self.bill("a", "Films", .subscription, service: "Streamly", pence: 999, due: Self.date(2026, 12, 6)),
            Self.bill("b", "Films again", .subscription, service: "Streamly", pence: 999, due: Self.date(2026, 12, 6))
        ]
        let expected = PaymentMatch.expected(from: twice, from: read.first!, to: read.last!, calendar: Self.calendar)
        let result = PaymentMatch.reconcile(expected: expected, found: Payment.from(read))
        #expect(result.matched.count == 1)
        #expect(result.neverAppeared.count == 1)
    }

    @Test func aWeeklyBillExpectsEachWeek() {
        let days = PaymentMatch.occurrences(of: Self.day(2027, 1, 5), every: .weekly, from: Self.day(2026, 12, 1), to: Self.day(2026, 12, 31))
        #expect(days == [Self.day(2026, 12, 1), Self.day(2026, 12, 8), Self.day(2026, 12, 15), Self.day(2026, 12, 22), Self.day(2026, 12, 29)])
        let quarterly = PaymentMatch.occurrences(of: Self.day(2027, 3, 31), every: .quarterly, from: Self.day(2026, 1, 1), to: Self.day(2026, 12, 31))
        #expect(quarterly == [Self.day(2026, 3, 31), Self.day(2026, 6, 30), Self.day(2026, 9, 30), Self.day(2026, 12, 31)])
    }

    @Test func aTransferIsNeverABill() throws {
        let read = TransferRule.standard(and: ["Puffin Card"]).apply(to: try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV))
        let card = [Self.bill("card", "Card", service: "Puffin Card", pence: 20_000, due: Self.date(2026, 12, 7))]
        let expected = PaymentMatch.expected(from: card, from: read.first!, to: read.last!, calendar: Self.calendar)
        #expect(PaymentMatch.reconcile(expected: expected, found: Payment.from(read)).matched.isEmpty)
    }
}
