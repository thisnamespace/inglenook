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

    static func paid(_ payee: String, _ pence: Int, _ days: [StatementDay], kind: PaymentKind = .card) -> [Payment] {
        days.map { Payment(origin: .bill("\(payee)\($0)"), day: $0, payee: payee, pence: -pence, kind: kind) }
    }

    @Test func whatComesRoundIsReadFromTheNewestBack() {
        func found(_ payments: [Payment]) -> [RegularPayment] { RegularPayments.find(in: payments) }
        #expect(found(Self.paid("FLUTE", 1_800, [Self.day(1, 31), Self.day(2, 28), Self.day(3, 31)])).map(\.period) == [.monthly])
        #expect(found(Self.paid("FLUTE", 1_800, [Self.day(1, 1), Self.day(1, 8)])).isEmpty, "Twice in a fortnight isn't a habit")
        #expect(found(Self.paid("FLUTE", 1_800, [1, 8, 15, 22].map { Self.day(1, $0) })).map(\.period) == [.weekly])
        #expect(found(Self.paid("FLUTE", 1_800, [Self.day(1, 15), Self.day(4, 15)])).map(\.period) == [.quarterly])
        // Stopped for the summer and started again: three since are enough, two aren't.
        let spring = [Self.day(1, 5), Self.day(2, 5), Self.day(3, 5)]
        #expect(found(Self.paid("FLUTE", 1_800, spring + [Self.day(9, 5), Self.day(10, 5)])).isEmpty)
        #expect(found(Self.paid("FLUTE", 1_800, spring + [Self.day(9, 5), Self.day(10, 5), Self.day(11, 5)])).map(\.times) == [3])
        // One that stopped long ago isn't asked about, once later statements are in.
        #expect(found(Self.paid("FLUTE", 1_800, spring) + Self.paid("SHOE SHOP", 4_500, [Self.day(11, 20)])).isEmpty)
    }

    // MARK: Years of statements

    /// Two accounts at one bank, a month to a statement, for `months` months up to November 2026.
    static func years(_ months: Int) -> [Statement] {
        var statements: [Statement] = []
        var month = MoneyMonth(day(11, 1))
        for back in 0..<months {
            for (account, base) in [("RIVER", 0), ("HILL", 5_000_000)] {
                func on(_ number: Int) -> StatementDay { StatementDay(year: month.year, month: month.month, day: number)! }
                let food = 30_000 + (month.month == 12 ? 40_000 : 0) + (back < 12 ? 6_000 : 0)
                let paid: [(Int, String, Int)] = [(1, "SUPERMARKET", food), (9, "\(account) BROADBAND", 3_000), (15, "THE HUB", 2_500), (month.days, "PIZZA PARLOUR", 4_000)]
                let spent = paid.reduce(0) { $0 + $1.2 }, closing = base + back * 1_000_000
                var balance = closing + spent
                let opening = balance
                let lines = paid.enumerated().map { index, line -> StatementLine in
                    balance -= line.2
                    return StatementLine(id: index, day: on(line.0), description: line.1, pence: -line.2, balance: balance, kind: .card)
                }
                statements.append(Statement(layout: "Hearthstone", lines: lines, opening: opening, closing: closing))
            }
            month = month.previous
        }
        return statements
    }

    @Test func aYearOfAnAccountIsNamedOnceAndTwoAccountsStayApart() throws {
        let plain = Self.years(3).map { Statement(layout: $0.layout, lines: $0.lines) }
        for group in StatementAccounts.grouped(plain) {
            let days = group.map { plain[$0].first! }
            #expect(Set(days).count == days.count && days == days.sorted(), "No two for the same days")
        }
        #expect(StatementAccounts.grouped(plain).flatMap { $0 }.sorted() == Array(plain.indices), "None is left out")
        // One account alone, whatever order the files came in, and a card beside it.
        let card = try Self.card()
        #expect(StatementAccounts.grouped([card[2], card[0], card[1]]) == [[1, 2, 0]])
        let joint = try ["Joint account November.csv", "Joint account December.csv"].map(HouseholdTests.statement)
        #expect(StatementAccounts.grouped([joint[1], card[0], joint[0], card[1]]).map(Set.init) == [[0, 2], [1, 3]])
    }

    @Test func manyAreKeptAtOnceAndOnesAlreadyInArePassedOver() throws {
        let river = Self.years(24).enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        var kept = MoneyMonths()
        let done = try kept.keepAll(river, as: "River account")
        #expect(done.months == 24 && done.skipped == 0 && kept.months.count == 24)
        #expect(done.text == "Kept 24 months for River account, December 2024 to November 2026.")
        let again = try kept.keepAll(river, as: "River account")
        #expect(kept.months.count == 24 && again.months + again.skipped >= 24, "Twice doesn't count twice")
        let december = MoneyMonth(StatementDay(year: 2025, month: 12, day: 1)!)
        #expect(kept.parts(in: december).count == 1)
        var other = MoneyMonths()
        #expect(throws: MoneyMonths.Problem.noName) { try other.keepAll(river, as: " ") }
        #expect(other.isEmpty)
    }

    @Test func twoYearsSayWhatIsUsual() throws {
        let river = Self.years(24).enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)
        var kept = MoneyMonths()
        try kept.keepAll(river, as: "River account")
        let lines = MoneyHabits.lines(kept, today: Self.day(12, 29))
        #expect(lines.contains("Food shopping is usually about £360 a month."))
        #expect(lines.contains("Food shopping is about £60 a month up on a year ago."))
        #expect(lines.contains("December was your dearest month, about £400 more than most."))
        #expect(lines.contains { $0.hasPrefix("January is next. Last year it came to £") })
        var few = MoneyMonths()
        try few.keepAll(Array(river.prefix(2)), as: "River account")
        #expect(MoneyHabits.lines(few, today: Self.day(12, 29)).isEmpty, "Two months are no habit")
    }

    @Test func aPlaceSortedOnceIsKnownNextTime() throws {
        var kept = MoneyMonths()
        kept.sort("hub", as: .eatingOut)
        let written = String(decoding: try JSONEncoder().encode(kept), as: UTF8.self).lowercased()
        #expect(!kept.isEmpty && !written.contains("hub\""))
        let back = try JSONDecoder().decode(MoneyMonths.self, from: JSONEncoder().encode(kept))
        func work(_ kept: MoneyMonths) -> StatementWork {
            StatementWork(statements: Array(Self.years(2).prefix(1)), accounts: [], kept: kept, corrections: [:], bills: [], month: nil, today: nil)
        }
        #expect(work(.empty).unsorted.map(\.payee) == ["THE HUB"] && work(back).unsorted.isEmpty)
        #expect(work(back).month?.categories.first { $0.category == .eatingOut }?.pence == 6_500)
        #expect(work(back).places.map(\.payee) == ["SUPERMARKET", "PIZZA PARLOUR", "RIVER BROADBAND", "THE HUB"])
        // Chosen again, the newest choice stands; forgotten, it is Other again.
        kept.sort("hub", as: .leisure)
        #expect(kept.sortedCount == 1 && kept.learned(for: Self.paid("THE HUB", 1, [Self.day(1, 1)])) == ["hub": .leisure])
        kept.forgetSorted()
        #expect(kept.isEmpty)
    }

    @Test func threeYearsOfTwoAccountsTakeAMoment() {
        let started = ContinuousClock.now
        let work = StatementWork(statements: Self.years(36), accounts: [], kept: .empty, corrections: [:], bills: [], month: nil, today: nil)
        #expect(work.months.count == 36 && work.regular.map(\.payee).sorted() == ["HILL BROADBAND", "RIVER BROADBAND"])
        #expect(ContinuousClock.now - started < .seconds(20))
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
