import Foundation
@testable import InglenookCore
import Testing

/// Adding up a month. Every bank, shop and figure here is invented.
@Suite("Money: a month's breakdown") struct MonthBreakdownTests {
    static func day(_ year: Int, _ month: Int, _ day: Int) -> StatementDay { StatementDay(year: year, month: month, day: day)! }

    /// November and December of one invented account, read as one file.
    static let twoMonths = """
    Date,Type,Description,Paid out,Paid in,Balance
    01/11/2026,BGC,ACME WIDGETS SALARY,,2000.00,3000.00
    02/11/2026,DD,HEARTHSTONE ENERGY,85.00,,2915.00
    06/11/2026,DEB,STREAMLY.COM,9.99,,2905.01
    10/11/2026,DEB,CORNER SHOP,30.00,,2875.01
    20/11/2026,DEB,PUZZLEBOX MONTHLY,4.99,,2870.02
    01/12/2026,BGC,ACME WIDGETS SALARY,,2000.00,4870.02
    02/12/2026,DD,HEARTHSTONE ENERGY,91.50,,4778.52
    06/12/2026,DEB,STREAMLY.COM,9.99,,4768.53
    07/12/2026,DEB,STREAMLY.COM,9.99,,4758.54
    08/12/2026,DEB,CORNER SHOP,12.40,,4746.14
    09/12/2026,DEB,CORNER SHOP REFUND,,2.40,4748.54
    09/12/2026,DEB,CAFE BY THE HARBOUR,6.40,,4742.14
    10/12/2026,CPT,CASH WITHDRAWAL,40.00,,4702.14
    12/12/2026,FPO,PUFFIN CARD PAYMENT,200.00,,4502.14
    20/12/2026,DEB,PUZZLEBOX MONTHLY,4.99,,4497.15
    """

    static func payments() throws -> [Payment] {
        let read = TransferRule.standard(and: ["Puffin Card"]).apply(to: try StatementReader.read(csv: twoMonths))
        return PaymentDedupe.merge(Payment.from(read))
    }

    @Test func guessesFromKindAndWords() {
        func guess(_ payee: String, _ kind: PaymentKind = .card) -> MoneyCategory {
            PayeeRules.guess(Payment(origin: .bill("x"), day: Self.day(2026, 12, 1), payee: payee, pence: -100, kind: kind))
        }
        #expect(guess("CORNER SHOP") == .groceries)
        #expect(guess("CAFE BY THE HARBOUR") == .eatingOut)
        #expect(guess("HEARTHSTONE ENERGY", .directDebit) == .household)
        #expect(guess("NETFLIX.COM") == .subscriptions)
        #expect(guess("WILLOW LANE DENTIST") == .health)
        #expect(guess("BOOKSHOP ON THE QUAY") == .leisure)
        #expect(guess("CASH WITHDRAWAL", .cash) == .cash)
        #expect(guess("PUFFIN CARD PAYMENT", .transfer) == .transfers)
        #expect(guess("ACME WIDGETS SALARY", .moneyIn) == .moneyIn)
        #expect(guess("QWERTY HOLDINGS") == .other)
    }

    @Test func aMonthByCategoryAgainstTheMonthBefore() throws {
        let december = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12))
        #expect(MonthBreakdown.months(in: try Self.payments()) == [MoneyMonth(year: 2026, month: 11), MoneyMonth(year: 2026, month: 12)])
        let byCategory = Dictionary(uniqueKeysWithValues: december.categories.map { ($0.category, $0) })
        #expect(byCategory[.household]?.pence == 9_150)
        #expect(byCategory[.groceries]?.pence == 1_000, "The refund comes off")
        #expect(byCategory[.groceries]?.count == 1)
        #expect(byCategory[.cash]?.pence == 4_000)
        #expect(byCategory[.transfers] == nil, "Paying off the card isn't spending")
        #expect(december.spent == 9_150 + 1_000 + 640 + 4_000 + 1_998 + 499)
        #expect(december.moneyIn == 200_000)
        #expect(december.spentBefore == 8_500 + 999 + 3_000 + 499)
        #expect(december.categories.first?.category == .household)
        #expect(byCategory[.groceries]?.text(previous: december.month.previous) == "Food shopping: £10, 1 payment, £20 less than November 2026")
        #expect(byCategory[.cash]?.text(previous: december.month.previous) == "Cash: £40, 1 payment, £40 more than November 2026")
    }

    @Test func aMonthWithNothingBeforeItSaysNoChange() throws {
        let november = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 11))
        #expect(november.spentBefore == nil)
        #expect(november.categories.allSatisfy { $0.before == nil })
        #expect(november.categories.first { $0.category == .household }?.text(previous: november.month.previous) == "Home and bills: £85, 1 payment")
    }

    @Test func risesAndPaymentsTakenTwice() throws {
        let december = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12))
        #expect(december.rises.map(\.text) == ["HEARTHSTONE ENERGY went up from £85 to £91.50."])
        #expect(december.doubles.map(\.text) == ["STREAMLY.COM took £9.99 twice, 6 Dec and 7 Dec. Worth checking it wasn't taken twice by mistake."])
    }

    @Test func subscriptionsNotInBills() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        let streamly = DueItem(id: "tv", title: "Films", due: calendar.date(from: DateComponents(year: 2027, month: 1, day: 6)),
                               extras: DueExtras(kind: .subscription, price: Price(pence: 999, period: .monthly), service: "Streamly"))
        let december = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12), bills: [streamly], calendar: calendar)
        #expect(december.unlistedSubscriptions.map(\.payee) == ["PUZZLEBOX MONTHLY"], "Same amount a month apart, and not in Bills")
        #expect(december.bills.matched.map(\.found.payee) == ["STREAMLY.COM"])
        let nothingListed = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12))
        #expect(Set(nothingListed.unlistedSubscriptions.map(\.payee)) == ["STREAMLY.COM", "PUZZLEBOX MONTHLY"])
    }

    @Test func aMonthStillRunningSaysHowFarIn() throws {
        let december = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12), today: Self.day(2026, 12, 27))
        #expect(december.soFar?.text == "£172.87 so far, 27 of 31 days in.")
        #expect(MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 11), today: Self.day(2026, 12, 27)).soFar == nil)
    }

    @Test func thePersonsOwnCategoryWinsForTheSitting() throws {
        let december = MonthBreakdown.build(try Self.payments(), month: MoneyMonth(year: 2026, month: 12),
                                            corrections: ["cafe by harbour": .leisure])
        #expect(december.categories.first { $0.category == .leisure }?.pence == 640)
        #expect(december.categories.first { $0.category == .eatingOut } == nil)
    }

    @Test func monthsHaveNames() {
        #expect(MoneyMonth(year: 2026, month: 12).label == "December 2026")
        #expect(MoneyMonth(year: 2027, month: 1).previous == MoneyMonth(year: 2026, month: 12))
        #expect(MoneyMonth(year: 2028, month: 2).days == 29)
    }
}

@Suite("Money: words for the screen") struct MoneyTextTests {
    @Test func amountsDaysAndSpans() throws {
        #expect(MoneyText.pounds(-123_456) == "£1,234.56")
        #expect(MoneyText.payment(-1_240) == "£12.40 out")
        #expect(MoneyText.payment(240) == "£2.40 in")
        #expect(MoneyText.day(StatementDay(year: 2026, month: 12, day: 2)!) == "2 Dec 2026")
        let statement = try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV)
        #expect(MoneyText.span(statement) == "1 Dec 2026 to 10 Dec 2026, 7 lines")
    }
}
