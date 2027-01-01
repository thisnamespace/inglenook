import Foundation
import Testing
@testable import InglenookCore

/// What a family met reading their first statements (30 Dec 2026): two payments to one place, statements read before
/// the money lock, refunds, card numbers in names, and amounts still on a screen once money locks. All of it invented.
@Suite("Money: rough edges") struct MoneyEdgesTests {
    static func day(_ month: Int, _ day: Int, year: Int = 2026) -> StatementDay { StatementDay(year: year, month: month, day: day)! }

    // MARK: Two regular payments to one place

    /// A bill as every screen reads it once money has locked: its price is out of sight.
    static func locked(_ title: String, due: StatementDay?, words: String? = "apple bill") -> DueItem {
        let extras = DueExtras(kind: .subscription, price: Price(pence: 499, period: .monthly), service: title, onStatement: words)
        return DueItem(id: title, title: title, due: due?.date(in: .current), extras: MoneyStore.hiding(["a": extras])["a"] ?? extras)
    }

    static func apple(_ bills: [DueItem]) throws -> [Int] {
        RegularPayments.unnamed(in: try SavingsTests.payments(), bills: bills).filter(\.isVague).map(\.pence)
    }

    /// On an iPhone, naming Apple's £4.99 took the £10.99 off the list as well: money had locked itself, so the bill's
    /// price wasn't known, and it was taken to be both.
    @Test func namingOneOfTwoLeavesTheOtherWithMoneyLocked() throws {
        #expect(try Self.apple([]) == [1_099, 499])
        let cloud = Self.locked("iCloud storage", due: Self.day(1, 21, year: 2027))
        #expect(cloud.extras.price == nil)
        #expect(try Self.apple([cloud]) == [1_099])
        // A weekend moves it by a day or two.
        #expect(try Self.apple([Self.locked("iCloud storage", due: Self.day(1, 23, year: 2027))]) == [1_099])
        #expect(try Self.apple([cloud, Self.locked("Apple TV", due: Self.day(1, 5, year: 2027))]).isEmpty)
        // Known by its name alone, it is still one of them.
        #expect(try Self.apple([Self.locked("Apple TV", due: Self.day(1, 5, year: 2027), words: nil)]) == [499])
        // With no price and no date there is nothing to tell them apart by, so neither goes without a word.
        #expect(try Self.apple([Self.locked("iCloud storage", due: nil)]) == [1_099, 499])
    }

    /// Two taken within days of each other: one bill is the nearer of them, not both.
    @Test func oneBillIsNeverTwoPayments() {
        let payments = SavingsTests.paid("APPLE.COM/BILL", 1_099, [Self.day(10, 5), Self.day(11, 5), Self.day(12, 5)])
            + SavingsTests.paid("APPLE.COM/BILL", 499, [Self.day(10, 8), Self.day(11, 8), Self.day(12, 8)])
        let left = RegularPayments.unnamed(in: payments, bills: [Self.locked("iCloud storage", due: Self.day(1, 8, year: 2027))])
        #expect(left.map(\.pence) == [1_099])
    }

    // MARK: Statements read before the money lock

    static let names = ["Joint account", "Puffin card"]
    static func joint() throws -> [Statement] { try ["Joint account November.csv", "Joint account December.csv"].map(HouseholdTests.statement) }
    static func puffin() throws -> [Statement] { try ["Puffin card November.csv", "Puffin card December.txt"].map(HouseholdTests.statement) }

    /// The lock takes in the totals, which are all there was: no payment was kept. Reading each statement again brings
    /// its payments, and counts nothing twice.
    @Test func readingThemAgainBringsThePaymentsAndCountsNothingTwice() throws {
        var before = MoneyMonths()
        before.setBudget(40_000, for: .groceries)
        try before.keepAll(Self.joint(), as: Self.names[0], beside: Self.names)
        try before.keepAll(Self.puffin(), as: Self.names[1], beside: Self.names)
        var store = MoneyStore()
        store.absorb(before)
        #expect(store.payments == nil && store.months == before)

        let december = MoneyMonth(Self.day(12, 1)), november = december.previous, today = Self.day(1, 5, year: 2027)
        func page(_ month: MoneyMonth) throws -> MoneyMonthPage { MoneyMonthPage(try #require(store.months), month: month, today: today) }
        func without(_ month: MoneyMonth) throws -> [String] { (store.payments ?? .empty).withoutPayments(in: month, kept: try #require(store.months)) }
        let was = [try page(november), try page(december)]
        #expect(was.map(\.spent) == [191_878, 202_427])
        #expect(try without(december) == Self.names)

        // One account of the two: the month's payments aren't all of it, and it says whose are missing.
        try store.keepAll(Self.joint(), as: Self.names[0], beside: Self.names)
        #expect(try without(december) == ["Puffin card"])
        #expect(try without(november) == ["Puffin card"])
        let kept = try #require(store.months), book = try #require(store.payments)
        #expect(book.showsEach(in: december, kept: kept) && !book.hasEach(in: december, kept: kept))
        let halfway = [try page(november), try page(december)]
        #expect(halfway == was)

        try store.keepAll(Self.puffin(), as: Self.names[1], beside: Self.names)
        #expect(try without(december).isEmpty)
        #expect(try without(november).isEmpty)
        #expect(store.payments?.payments.count == 51 && store.months?.parts.count == before.parts.count)
        let after = [try page(november), try page(december)]
        #expect(after == was, "The totals are what they were")
        let all = try #require(store.payments).all(accounts: Self.names)
        let looked = SpendingMonth(all, month: december, bills: [], kept: try #require(store.months))
        #expect(looked.spent == 202_427, "And its payments add up to them")

        // A third time, nothing changes.
        let full = store
        try store.keepAll(Self.joint(), as: Self.names[0], beside: Self.names)
        #expect(Set(store.payments?.payments.map(\.id) ?? []) == Set(full.payments?.payments.map(\.id) ?? []))
        let third = [try page(november), try page(december)]
        #expect(third == was)
        // Every payment deleted and the totals kept is the same case.
        store.payments = nil
        #expect(try without(december) == Self.names)
    }

    /// A fingerprint kept by an older build still knows its statement, refunds and all.
    @Test func aStatementKeptBeforeIsStillKnown() {
        let statement = Statement(layout: "", lines: [
            StatementLine(id: 0, day: Self.day(12, 8), description: "GREENGROCER", pence: -1_875, kind: .card),
            StatementLine(id: 1, day: Self.day(12, 9), description: "GREENGROCER REFUND", pence: 450, kind: .refund)
        ])
        #expect(StatementFingerprint(statement).value == "fe3fe7b8ca126870d3345d58f128a779310cedbfaf40937773efb487745975df")
    }

    // MARK: Names and refunds

    @Test(arguments: [("CORNER SHOP card ending 1111", "CORNER SHOP"), ("CARD ENDING 1111 CORNER SHOP", "CORNER SHOP"), ("GREENGROCER REFUND", "GREENGROCER"),
                      ("REFUND FROM HEARTHSTONE", "HEARTHSTONE"), ("SHOE SHOP - REFUND", "SHOE SHOP"), ("BIRTHDAY CARD SHOP", "BIRTHDAY CARD SHOP"),
                      ("THE HUB 0042", "THE HUB 0042"), ("REFUND", "REFUND"), ("", "")])
    func aPlaceIsNamedWithoutTheCardOrTheRefund(words: String, name: String) {
        #expect(PlaceName.shown(words) == name)
    }

    @Test func aRefundIsSaidUnderThePlaceItCameFrom() throws {
        #expect(PaymentKey.payee("GREENGROCER REFUND") == "greengrocer" && PaymentKey.payee("REFUND") == "refund")
        let work = StatementWork(statements: try Self.joint(), accounts: Self.names, kept: .empty, corrections: [:], bills: [], month: nil, today: nil)
        let greengrocer = try #require(work.places.first { $0.key == "greengrocer" })
        #expect(greengrocer.name == "GREENGROCER" && greengrocer.pence == 1_425)
        #expect(greengrocer.text == "£14.25, once, after £4.50 refunded")
        #expect(work.places.contains { $0.name == "CORNER SHOP" })
        for place in work.places {
            for words in [" 0 times", "REFUND", "card ending"] { #expect(!(place.name + place.text).contains(words), "\(place.name), \(place.text)") }
        }
    }

    @Test func aMonthWithNothingButARefundSaysSo() throws {
        let back = [Payment(origin: .bill("a"), day: Self.day(12, 9), payee: "SHOE SHOP REFUND", pence: 3_000, kind: .refund)]
        let month = MonthBreakdown.build(back, month: MoneyMonth(Self.day(12, 1)))
        #expect(month.headline == "£30 more came back than was spent.")
        #expect(month.categories.first?.text(previous: month.month.previous) == "Shopping: £30 came back")
        #expect(StatementWork.places(back, categories: [:]).map(\.text) == ["£30 refunded"])
        #expect(SpendingMonth.history(of: "shoe shop", in: back).map(\.text) == ["£30 refunded"])
        #expect(MoneyText.payment(3_000, from: .shopping) == "£30 refunded" && MoneyText.payment(3_000, from: .moneyIn) == "£30 in")
        let interest = [Payment(origin: .bill("b"), day: Self.day(12, 9), payee: "INTEREST", pence: 125, kind: .fee)]
        #expect(StatementWork.places(interest, categories: [:]).map(\.text) == ["£1.25 paid in"], "Nobody calls interest a refund")
    }

    @Test func aPlaceSortedTakesItsRefundsWithIt() {
        var kept = MoneyMonths()
        kept.sort(PaymentKey.payee("THE HUB"), as: .eatingOut)
        let back = Payment(origin: .bill("a"), day: Self.day(12, 9), payee: "THE HUB REFUND", pence: 500, kind: .refund)
        #expect(kept.learned(for: [back]) == ["hub": .eatingOut])
    }

    @Test func aMonthWithNothingSpentIsNotCalledPlanned() {
        #expect(PlannedSplit(planned: 0, unplanned: 0).text == "Nothing spent.")
    }

    // MARK: A better deal

    @Test func aBetterDealIsOnlyOfferedWhereThereIsSomeoneElseToBuyFrom() {
        func offered(_ title: String, _ kind: DueKind = .bill) -> Bool { DealSearch.hasDeals(SavingsTests.bill(title, 1_000, kind)) }
        for title in ["Council tax", "MEADOW COUNCIL TAX", "TV licence", "Car tax", "School dinners", "Childcare vouchers", "Tax-Free Childcare", "Parking fine",
                      "Library fines", "Thames Water", "Nursery fees", "Student loan", "Rent"] { #expect(!offered(title), "\(title)") }
        for title in ["Harbour Broadband", "Sam's phone", "Energy", "Gym", "Fine Wine Club", "Taxi account", "School trip insurance"] { #expect(offered(title), "\(title)") }
        #expect(offered("Netflix", .subscription) && offered("The car", .insurance))
        // The person's own name for it, with the statement's words beside it.
        #expect(!DealSearch.hasDeals(SavingsTests.bill("The monthly one", 16_200, .bill, words: "meadow council tax")))
    }

    // MARK: The screens, read from their source

    /// Each screen that holds amounts of its own is covered while money is locked. A new one belongs here.
    @Test func amountsAreCoveredOnceMoneyLocks() throws {
        for (path, screens) in ["Shared/Views/StatementView.swift": 3, "Shared/Views/MoneySpendingViews.swift": 3, "Shared/Views/MoneyMonthsViews.swift": 1,
                                "Shared/Views/DealLookView.swift": 1, "Shared/Views/SpentViews.swift": 1, "Shared/Views/BillsView.swift": 1] {
            let source = try OutsideClearingSourceTests.source(path)
            #expect(source.components(separatedBy: ".coversMoney(").count - 1 == screens, "\(path)")
        }
        // A link's screen goes when its row does, and these rows go as money locks: they open by a `MoneyDoor`.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) {
            for screen in ["SpendingGroupView(", "SpendingPlaceView(", "DealLookView(", "SpentPaymentView("] {
                #expect(!file.source.contains("NavigationLink { \(screen)"), "\(file.path) opens \(screen) by a link")
            }
        }
    }

    /// A list keeps its rows' words where VoiceOver can find them, whatever is over the list, so an amount goes from the words.
    @Test func aCoveredStatementsRowsHaveNoAmount() throws {
        let statement = try OutsideClearingSourceTests.source("Shared/Views/StatementView.swift")
        for words in ["month.headline", "soFar.text", "detail", "total.text(previous: month.month.previous)", "place.text",
                      "place.name", "name", "MoneyText.span(statement)", "statement.layout", "check.text"] {
            #expect(statement.contains("model.moneyWords(\(words))"), "\(words)")
        }
        // Found by the accessibility test of the covered statement: the header was still there for VoiceOver.
        #expect(statement.contains(#"SectionHeader(model.moneyWords(statement.isCard"#))
        let regular = try OutsideClearingSourceTests.source("Shared/Views/MoneySavingsView.swift")
        #expect(regular.contains("model.moneyWords(regular.text)") && regular.contains("model.moneyWords(regular.place)"))
    }

    /// Two PIN fields each with a Done showed two of them above the keys.
    @Test func thePINHasOneDone() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Views/MoneyLockViews.swift")
        let field = try #require(source.components(separatedBy: "private struct MoneySecretField").last)
        #expect(!field.contains("numberPadDone") && source.components(separatedBy: ".numberPadDone()").count - 1 == 2)
    }
}
