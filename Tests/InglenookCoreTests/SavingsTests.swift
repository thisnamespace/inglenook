import Foundation
import Testing
@testable import InglenookCore

/// "If you see Apple £4.99 every 21st, ask what it is", and where money might be saved (Michael, 29 Dec 2026).
@Suite("Money: regular payments and savings")
struct SavingsTests {
    static func day(_ month: Int, _ day: Int) -> StatementDay { StatementDay(year: 2026, month: month, day: day)! }

    static func card() throws -> [Statement] {
        try ["October", "November", "December"].map {
            let file = HouseholdTests.folder.appendingPathComponent("More statements/Sparrow card \($0).csv")
            return try StatementReader.read(csv: String(contentsOf: file, encoding: .utf8))
        }
    }

    static func payments() throws -> [Payment] { PaymentDedupe.merge(try card().flatMap(Payment.from)) }

    static func bill(_ title: String, _ pence: Int, _ kind: DueKind = .subscription, words: String? = nil, use: SubscriptionUse? = nil, was: Int? = nil) -> DueItem {
        DueItem(id: title, title: title, due: nil, extras: DueExtras(
            kind: kind, price: Price(pence: pence, period: .monthly), service: kind == .subscription ? title : nil,
            was: was.map { Price(pence: $0, period: .monthly) }, onStatement: words, use: use))
    }

    // MARK: What are these?

    @Test func appleAtTwoPricesIsAskedAboutTwice() throws {
        let found = RegularPayments.unnamed(in: try Self.payments(), bills: [])
        #expect(found.map(\.payee) == ["GYM ON THE HILL", "TUNEBOX MUSIC", "APPLE.COM/BILL", "APPLE.COM/BILL"], "The dearest first")
        let apple = found.filter(\.isVague)
        #expect(apple.map(\.pence) == [1_099, 499] && apple.allSatisfy { $0.isByAmount && $0.suggestedName.isEmpty })
        #expect(apple.last?.text == "£4.99 a month, around the 21st. Seen 3 times.")
        #expect(apple.last?.next == StatementDay(year: 2027, month: 1, day: 21))
        // One thing whose price rose stays one thing, at what it costs now.
        let music = try #require(found.first { $0.payee == "TUNEBOX MUSIC" })
        #expect(music.pence == 1_199 && !music.isByAmount && music.suggestedName == "Tunebox music")
    }

    @Test func onceNamedItIsKnown() throws {
        let payments = try Self.payments()
        let cloud = Self.bill("iCloud storage", 499, words: "apple bill")
        let left = RegularPayments.unnamed(in: payments, bills: [cloud])
        #expect(left.filter(\.isVague).map(\.pence) == [1_099], "The other Apple payment is still asked about")
        // And it is found on the statement, under its own name, with nothing said to be missing.
        let dated = DueItem(id: cloud.id, title: cloud.title, due: Self.day(12, 21).date(in: .current), extras: cloud.extras)
        let month = MonthBreakdown.build(payments, month: MoneyMonth(Self.day(12, 1)), bills: [dated])
        #expect(month.bills.matched.map(\.found.pence) == [-499] && month.bills.neverAppeared.isEmpty)
    }

    @Test func aBillWithoutTheWordsIsKnownByNameAndPrice() throws {
        let payments = try Self.payments()
        #expect(!RegularPayments.unnamed(in: payments, bills: [Self.bill("Gym", 3_200)]).contains { $0.payee.hasPrefix("GYM") })
        // "Apple TV" at £8.99 isn't the £4.99 one, though both say Apple.
        #expect(RegularPayments.unnamed(in: payments, bills: [Self.bill("Apple TV", 899)]).filter(\.isVague).map(\.pence) == [499])
    }

    @Test func whatIsntRegularIsntAskedAgain() throws {
        let payments = try Self.payments()
        var kept = MoneyMonths()
        let gym = try #require(RegularPayments.unnamed(in: payments, bills: []).first)
        kept.settle(gym)
        #expect(!kept.isEmpty && kept.settledCount == 1)
        let back = try JSONDecoder().decode(MoneyMonths.self, from: JSONEncoder().encode(kept))
        #expect(!RegularPayments.unnamed(in: payments, bills: [], isSettled: back.isSettled).contains(gym))
        // Nothing about it can be read from what is kept.
        let words = String(decoding: try JSONEncoder().encode(kept), as: UTF8.self).lowercased()
        for word in ["gym on", "hill", "3200"] { #expect(!words.contains(word)) }
        // It goes into the locked store with the rest, and can be asked about again.
        var store = MoneyStore()
        store.absorb(kept)
        #expect(store.months?.isSettled(gym) == true)
        kept.forgetSettled()
        #expect(kept.isEmpty && !kept.isSettled(gym))
    }

    @Test func ordinaryShoppingIsntAskedAbout() throws {
        let csv = """
        Date,Type,Description,Paid out,Paid in,Balance
        01/11/2026,DEB,SUPERMARKET,50.00,,950.00
        10/11/2026,DEB,SHOE SHOP,45.00,,905.00
        12/11/2026,DD,MEADOW COUNCIL TAX,162.00,,743.00
        20/11/2026,DEB,SHOE SHOP,45.00,,698.00
        22/11/2026,CPT,CASH WITHDRAWAL,40.00,,658.00
        01/12/2026,DEB,SUPERMARKET,50.00,,608.00
        22/12/2026,CPT,CASH WITHDRAWAL,40.00,,568.00
        """
        let found = RegularPayments.unnamed(in: Payment.from(try StatementReader.read(csv: csv)), bills: [])
        #expect(found.map(\.payee) == ["MEADOW COUNCIL TAX"], "A Direct Debit counts from the first; the weekly shop never does")
        #expect(found.first?.isByArrangement == true)
    }

    @Test func thePeriodNeedsEveryGapToAgree() {
        func period(_ days: [StatementDay]) -> BillingPeriod? {
            RegularPayments.period(of: days.map { Payment(origin: .bill("x"), day: $0, payee: "X", pence: -100, kind: .card) })
        }
        #expect(period([Self.day(1, 31), Self.day(2, 28), Self.day(3, 31)]) == .monthly)
        #expect(period([Self.day(1, 1), Self.day(2, 1), Self.day(2, 14)]) == nil)
        #expect(period([Self.day(1, 1), Self.day(1, 8)]) == nil && period([Self.day(1, 1), Self.day(1, 8), Self.day(1, 15), Self.day(1, 22)]) == .weekly)
        #expect(period([Self.day(1, 15), Self.day(4, 15)]) == .quarterly && period([Self.day(1, 1)]) == nil)
    }

    // MARK: Where you could save

    @Test func onlyWhatThePersonSaysIsUnusedIsAddedUp() {
        let ideas = Savings.fromBills([Self.bill("Netflix", 1_499, use: .unused), Self.bill("Disney", 899, use: .using), Self.bill("Now TV", 999),
                                       Self.bill("Broadband", 3_500, .bill, was: 3_200)])
        #expect(Savings.headline(ideas) == "What you're not using comes to £179.88 a year.")
        #expect(ideas.map(\.kind) == [.unused, .overlap, .rise])
        #expect(ideas[1].text.contains("Disney, Now TV") && !ideas[1].text.contains("Netflix"), "One already said to be unused is dealt with")
        #expect(ideas[2].text == "Broadband costs £36 a year more than it did.")
        #expect(Savings.headline(Savings.fromBills([Self.bill("Netflix", 1_499, use: .unsure)])) == nil)
    }

    @Test func aCategoryOverTheUsualIsSaidFromWholeMonthsOnly() throws {
        var kept = MoneyMonths()
        func month(_ number: Int, eating: Int) throws {
            let last = MoneyMonth(Self.day(number, 1)).days
            let lines = [(1, "SUPERMARKET", 20_000), (15, "PIZZA PARLOUR", eating), (last, "SUPERMARKET", 10_000)]
            try kept.keep(Statement(layout: "", lines: lines.enumerated().map { StatementLine(id: $0.offset, day: Self.day(number, $0.element.0), description: $0.element.1, pence: -$0.element.2, kind: .card) }), as: "Joint")
        }
        try month(9, eating: 4_000)
        try month(11, eating: 9_000)
        let today = Self.day(12, 5)
        #expect(Savings.fromMonths(kept, today: today).isEmpty, "One month before it doesn't make a usual")
        try month(10, eating: 5_000)
        #expect(Savings.fromMonths(kept, today: today).map(\.text) == ["Eating out: £90 in November 2026, £45 more than your usual £45."])
        #expect(Savings.average(kept, today: today)?.hasPrefix("Over 3 whole months, about £360 a month goes out.") == true)
        #expect(Savings.bars(kept, today: today).map(\.month.month) == [9, 10, 11])
    }

    @Test func feesAndSmallAmountsOftenAreSaid() throws {
        var kept = MoneyMonths()
        for statement in try Self.card() { try kept.keep(statement, as: "Sparrow card") }
        #expect(Savings.fromMonths(kept, today: Self.day(12, 29)).contains { $0.kind == .fees && $0.text == "Fees and interest came to £12 in the 3 months you have in." })
        let often = Savings.smallAndOften(try Self.payments(), in: MoneyMonth(Self.day(12, 1)))
        #expect(often.map(\.text) == ["STATION COFFEE: 6 times in December 2026, £22.60 in all."])
        #expect(Savings.smallAndOften(try Self.payments(), in: MoneyMonth(Self.day(11, 1))).isEmpty)
    }

    // MARK: A better deal

    @Test func theWordsSentHoldNothingOfTheFamilys() {
        func words(_ title: String, _ kind: DueKind = .bill) -> String { DealSearch.words(for: Self.bill(title, 3_217, kind)) }
        #expect(words("Harbour Broadband for Ottilie") == "best value home broadband deals UK")
        #expect(words("Sam's phone") == "best value SIM only phone plans UK")
        #expect(words("Ella's Netflix", .subscription) == "Netflix UK plans and prices, and cheaper alternatives")
        #expect(words("Car insurance, the blue one", .insurance) == "cheaper car insurance UK, how to compare")
        #expect(words("Ottilie's flute lessons").isEmpty && words("Council tax").isEmpty)
        for title in ["Harbour Broadband for Ottilie", "Sam's phone", "Ella's Netflix"] {
            for word in ["Ottilie", "Sam", "Ella", "Harbour", "32"] { #expect(!words(title).contains(word)) }
        }
        #expect(DealSearch.problem("broadband under £30") != nil && DealSearch.problem("  ") != nil && DealSearch.problem("home broadband") == nil)
    }

    @Test func aFoundPriceIsSetAgainstWhatIsPaidOnlyWhenItIsPlain() {
        #expect(DealSearch.price(in: "£24.99 a month") == Price(pence: 2_499, period: .monthly))
        #expect(DealSearch.price(in: "from £1,020/yr") == Price(pence: 102_000, period: .yearly))
        for unclear in ["£24.99", "£20 a month then £35 a month", "Free", "£5 a week or a month", "$20 a month"] { #expect(DealSearch.price(in: unclear) == nil, "\(unclear)") }
        let paying = Price(pence: 3_499, period: .monthly)
        #expect(DealSearch.against("£24.99 a month", paying: paying) == "About £120 a year less than you pay.")
        #expect(DealSearch.against("£34.50 a month", paying: paying) == "About what you pay.")
        #expect(DealSearch.against("£50 a month", paying: paying) == "Dearer than what you pay.")
        #expect(DealSearch.against("£24.99 a month", paying: nil) == nil && DealSearch.against(nil, paying: paying) == nil)
    }

    /// The search is handed words and never a bill, so a price can't go with them.
    @Test func theSearchIsNeverHandedABill() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Deals.swift")
        #expect(source.contains("func lookForDeal(_ words: String) async") && source.contains("ownWords: false"))
        for word in ["DueItem", "Price(", "extras", "billNotes", "moneyMonths", "Statement"] { #expect(!source.contains(word), "It mentions \(word)") }
    }

    /// Neither file may hand a figure to a brain, the web or anything outside the lock.
    @Test func noneOfItGoesAnywhere() throws {
        for path in ["Sources/InglenookCore/Money/Savings.swift", "Sources/InglenookCore/Money/RegularPayments.swift", "Shared/Views/MoneySavingsView.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in ["InlineAsk", "ContextItem", "GuardedHTTP", "WebSearch", "UNUserNotification", "LockScreen"] { #expect(!source.contains(word), "\(path) mentions \(word)") }
        }
    }
}
