import Foundation
@testable import InglenookCore
import Testing
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Payments as you spend (Michael, 26 Dec 2026). Every shop, card and figure here is invented (rule 7).

private enum Spent {
    static let calendar = BillsTests.utc
    static let december = MoneyMonth(year: 2026, month: 12)

    static func day(_ number: Int, month: Int = 12) -> StatementDay { StatementDay(year: 2026, month: month, day: number)! }

    /// Noon on a day of December 2026, and so many seconds on.
    static func at(_ number: Int, _ seconds: TimeInterval = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: number, hour: 12))!.addingTimeInterval(seconds)
    }

    static func paid(_ number: Int, _ place: String, _ pence: Int, written: String? = nil, card: String? = nil, seconds: TimeInterval = 0) -> SpentPayment {
        SpentPayment(at: at(number, seconds), day: day(number), place: place, pence: pence, written: written, card: card)
    }

    static func statement(_ lines: [(Int, String, Int)], month: Int = 12) -> Statement {
        Statement(layout: "", lines: lines.enumerated().map { index, line in
            StatementLine(id: index, day: day(line.0, month: month), description: line.1, pence: line.2, kind: line.2 > 0 ? .refund : .card)
        })
    }

    static func store(_ payments: [SpentPayment]) -> MoneyStore {
        var store = MoneyStore()
        store.takeIn(payments)
        return store
    }

    static func spent(_ store: MoneyStore, _ month: MoneyMonth = december, today: StatementDay = day(30), isSaving: Bool = true) -> MoneyMonthPage {
        let kept = store.months ?? .empty, book = store.payments ?? .empty
        return MoneyMonthPage(kept, month: month, today: today, soFar: book.soFar(kept: kept, bills: [], isSaving: isSaving))
    }

    static func left(_ store: MoneyStore) -> [String] { (store.payments?.spent ?? []).map(\.place) }
}

@Suite("Payments as you spend: reading an amount") struct SpentAmountTests {
    static let pounds: [(String, Int)] = [
        ("£4.99", 499), ("4,99", 499), ("4.99 GBP", 499), ("GBP 4.99", 499), ("GBP4.99", 499), ("4.99", 499), ("£4.9", 490), ("12", 1_200),
        ("£1,234.56", 123_456), ("1.234,56 GBP", 123_456), ("£1,234", 123_400), ("£ 4.99", 499), ("£\u{00A0}4.99", 499), ("99p", 99), ("£.50", 50),
        ("-£4.99", -499), ("£-4.99", -499), ("\u{2212}£4.99", -499), ("(£4.99)", -499), ("£0.00", 0)
    ]

    @Test(arguments: pounds) func poundsHoweverTheyAreWritten(text: String, pence: Int) {
        #expect(SpentAmount.read(text) == .pounds(pence))
    }

    /// Kept as written: no rate is guessed, and "1.234" could be either.
    @Test(arguments: ["€4.99", "$12", "US$12.00", "12.00 EUR", "¥500", "CHF 5.20", "1.234", "£1,23,456.00"]) func anythingElseKeepsItsWords(text: String) {
        #expect(SpentAmount.read(text) == .other(text))
    }

    @Test(arguments: ["", " ", "free", "£"]) func noFigureIsNoAmount(text: String) {
        #expect(SpentAmount.read(text) == nil)
    }
}

@Suite("Payments as you spend: the quiet inbox") struct SpentInboxTests {
    let key = CaptureInbox.newPrivateKey()
    let folder: QuietInboxFolder
    let now = Date()

    init() throws {
        folder = QuietInboxFolder(root: FileManager.default.temporaryDirectory.appendingPathComponent("spent-\(UUID().uuidString)"))
        try folder.capture.publish(key.publicKey)
    }

    private func save(_ amount: String = "£4.20", _ place: String = "Coffee cart", at date: Date? = nil) -> QuietInbox.Refusal? {
        folder.savePayment(amount: amount, place: place, card: "Puffin card", now: date ?? now, calendar: Spent.calendar)
    }

    @Test func offUntilItIsSwitchedOn() throws {
        #expect(save() == .paymentsOff)
        #expect(folder.paymentsWaiting().isEmpty && folder.missedPayments() == 0)
        try folder.setTakesPayments(true, now: now)
        #expect(save() == nil)
        #expect(folder.paymentsWaiting().count == 1)
        // Settings from before payments could be saved are still read, and they are off.
        #expect(try JSONDecoder().decode(QuietInbox.Limits.self, from: Data(#"{"maxItems":20,"days":2}"#.utf8)) == QuietInbox.Limits(maxItems: 20, days: 2))
    }

    @Test func onlyCapturesKeyOpensItAndNothingShowsOutside() throws {
        try folder.setTakesPayments(true, now: now)
        #expect(save("£4.20", "Quillfeather Books") == nil)
        let file = try #require(folder.paymentsWaiting().first)
        let sealed = String(decoding: try Data(contentsOf: file.url), as: UTF8.self)
        for word in ["Quillfeather", "420", "4.20", "Puffin"] { #expect(!sealed.contains(word)) }
        #expect(!file.url.lastPathComponent.contains("Quillfeather"))
        let one = try #require(folder.payments(with: key, now: now).payments.first)
        #expect(one.place == "Quillfeather Books" && one.pence == -420 && one.card == "Puffin card" && !one.byHand)
        // Reading leaves the file until the payment is safely saved.
        #expect(folder.paymentsWaiting().count == 1)
        folder.removePayments(folder.payments(with: key, now: now).files)
        #expect(folder.paymentsWaiting().isEmpty)
    }

    @Test func itIsNeverACapturedNote() throws {
        try folder.setTakesPayments(true, now: now)
        #expect(save() == nil)
        #expect(folder.waiting().isEmpty)
        #expect(folder.noticeIfDue(now: now) == nil, "a payment sends no notification")
        #expect(folder.put(text: "Swimming kit for Friday", now: now) == nil)
        #expect(folder.noticeIfDue(now: now) == "1 thing is saved for Inglenook.")
        let read = folder.drain(with: key, now: now)
        #expect(read.items.map(\.text) == ["Swimming kit for Friday"])
        #expect(folder.paymentsWaiting().count == 1, "Capture leaves it for money")
        // Nor would either be read as the other.
        let payment = try #require(folder.paymentsWaiting().first), sealed = try Data(contentsOf: payment.url)
        #expect(throws: (any Error).self) { try CaptureInbox.open(sealed, with: key) }
    }

    @Test func theSameLimitsAndTheMissedAreCounted() throws {
        try folder.setLimits(QuietInbox.Limits(maxItems: 10, days: 1, payments: true), now: now)
        for number in 1...6 { #expect(folder.put(text: "Note \(number)", now: now) == nil) }
        for number in 1...4 { #expect(save("£\(number)") == nil) }
        #expect(save("£5") == .full)
        #expect(folder.put(text: "Note 7", now: now) == .full)
        #expect(folder.missedPayments() == 1 && folder.missed() == 1, "each kind has a count of its own")
        #expect(folder.deleteExpired(now: now.addingTimeInterval(86_400 + 60)) == 10)
        #expect(folder.missedPayments() == 5, "one that went unread is said too")
        folder.clearMissedPayments()
        #expect(folder.missedPayments() == 0)
    }

    @Test func switchingEitherOffDeletesThem() throws {
        try folder.setTakesPayments(true, now: now)
        #expect(save() == nil)
        try folder.setTakesPayments(false, now: now)
        #expect(folder.paymentsWaiting().isEmpty && save() == .paymentsOff)
        try folder.setTakesPayments(true, now: now)
        #expect(save() == nil)
        folder.capture.erase()
        #expect(folder.paymentsWaiting().isEmpty && !folder.limits().payments)
        #expect(save() == .paymentsOff, "Capture off turns it off")
    }

    @Test func whatCannotBeKeptSaysSoAndNeverWhatItWas() throws {
        try folder.setTakesPayments(true, now: now)
        #expect(save("", "Coffee cart") == .noAmount)
        #expect(save("£0.00", "Coffee cart") == .noAmount)
        #expect(save("£5", "Your verification code is 482913") == .securityCode)
        #expect(folder.paymentsWaiting().isEmpty)
        // A card number is cut, and a name with more digits than a card's last four loses them.
        #expect(folder.savePayment(amount: "£5", place: "Shop 4111 1111 1111 1111", card: "Card 12345678", now: now, calendar: Spent.calendar) == nil)
        let one = try #require(folder.payments(with: key, now: now).payments.first)
        #expect(!one.place.contains("4111") && one.card == "Card")
    }

    /// The action never opens Inglenook, never says or shows what was paid, and puts up no notification.
    @Test func theActionGivesNothingBack() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Intents/SavePaymentIntent.swift")
        #expect(source.contains("openAppWhenRun = false"))
        for word in ["ProvidesDialog", "dialog:", "UNUserNotification", "QuietNotice", "print(", "Logger", "requestValue"] { #expect(!source.contains(word), "It mentions \(word)") }
        for refusal in [QuietInbox.Refusal.paymentsOff, .full, .noAmount, .securityCode, .notWritten] {
            #expect(!refusal.message.contains { $0.isNumber } && !refusal.message.contains("£"))
        }
    }
}

@Suite("Payments as you spend: waiting for the money lock") struct SpentWaitingTests {
    static func lock() throws -> MoneyLock {
        let key = StoreLock.newKey()
        return MoneyLock(lock: try StoreLock(key, store: .money, kind: .pin, secret: "482915", deviceSecret: StoreLock.newKey(), rounds: 10),
                         recovery: try StoreRecovery(key, store: .money, code: RecoveryCode()), biometrics: false)
    }

    @Test func theVaultHoldsThemOnlySealed() throws {
        var store = MoneyStore(), lock = try Self.lock()
        #expect(throws: (any Error).self, "No key, no place to wait") { try lock.wait([Spent.paid(3, "Coffee cart", -420)], missed: 0) }
        lock.paymentsKey = store.makePaymentsKey()
        let again = store.makePaymentsKey()
        #expect(again == lock.paymentsKey, "Made once")
        try lock.wait([Spent.paid(3, "Quillfeather Books", -98_765)], missed: 1)
        try lock.wait([Spent.paid(4, "Coffee cart", -420)], missed: 0)
        #expect(lock.paymentsWaitingCount == 2)

        var vault = Vault()
        vault.moneyLock = lock
        let written = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        for word in ["Quillfeather", "98765", "Coffee cart"] { #expect(!written.contains(word), "\(word) can be read in the vault") }
        #expect(vault.forAnotherDevice().moneyLock == nil, "Nor do they travel in a copy")
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).moneyLock == lock)

        store.takeIn(lock)
        #expect(Spent.left(store) == ["Quillfeather Books", "Coffee cart"] && store.payments?.missed == 1)
        // The vault's copy went only after the file was saved, so it may be taken in twice.
        store.takeIn(lock)
        #expect(store.payments?.spent.count == 2)
        lock.clearPaymentsWaiting()
        #expect(!lock.hasPaymentsWaiting && lock.paymentsKey != nil)

        // Another store can't open them, and says how many were lost.
        var other = MoneyStore()
        _ = other.makePaymentsKey()
        try lock.wait([Spent.paid(5, "Coffee cart", -420)], missed: 0)
        other.takeIn(lock)
        #expect(other.payments?.spent.isEmpty == true && other.payments?.missed == 1)
    }

    @Test func anOlderLockStoreAndBookStillOpen() throws {
        let lock = try Self.lock()
        #expect(!String(decoding: try JSONEncoder().encode(lock), as: UTF8.self).contains("payments"))
        #expect(try JSONDecoder().decode(MoneyLock.self, from: JSONEncoder().encode(lock)) == lock)
        var store = MoneyStore()
        try store.keepAll([Spent.statement([(3, "CORNER SHOP", -500)])], as: "Joint account")
        let written = try JSONEncoder().encode(store.payments ?? .empty)
        var book = try #require(try JSONSerialization.jsonObject(with: written) as? [String: Any])
        book["spent"] = nil
        book["missed"] = nil
        let older = try JSONDecoder().decode(PaymentBook.self, from: JSONSerialization.data(withJSONObject: book))
        #expect(older.payments.count == 1 && older.payments.first?.note == nil && older.spent.isEmpty && older.missed == 0)
        #expect(!String(decoding: try JSONEncoder().encode(MoneyStore()), as: UTF8.self).contains("paymentsKey"))
    }

    /// Only the file that opens the money lock, and the one for this, can change what is behind it.
    @Test func theyGoNowhereElse() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Spent.swift")
        for word in ["GuardedHTTP", "UNUserNotification", "LockScreen", "ContextItem", "InlineAsk", "print("] { #expect(!source.contains(word), "It mentions \(word)") }
        for path in ["Shared/Views/SpentViews.swift", "Sources/InglenookCore/Money/SpentPayment.swift", "Sources/InglenookCore/Money/SpentMatch.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in ["GuardedHTTP", "UNUserNotification", "LockScreen", "BrainFeature", "InlineAsk"] { #expect(!source.contains(word), "\(path) mentions \(word)") }
        }
    }
}

@Suite("Payments as you spend: against a statement") struct SpentMatchTests {
    @Test func theStatementTakesItsPlaceAndKeepsWhatWasSaid() throws {
        var store = Spent.store([Spent.paid(10, "Costa Coffee", -420, card: "Puffin card")])
        let id = try #require(store.payments?.spent.first?.id)
        store.changePayments { $0.setNote("  Coffee with Gran ", for: id) }
        store.sort(["costa coffee": .leisure], bills: [])
        #expect(Spent.spent(store).spent == 420)
        #expect(Spent.spent(store).rows.map(\.category) == [.leisure])

        let statement = Spent.statement([(9, "CORNER SHOP", -500), (12, "COSTA COFFEE 43012 NORTHTOWN", -420), (28, "CORNER SHOP", -600)])
        try store.keepAll([statement], as: "Puffin card")
        #expect(Spent.left(store).isEmpty && store.payments?.payments.count == 3)
        let page = Spent.spent(store)
        #expect(page.spent == 1_520 && page.notOnStatement == 0)
        #expect(page.rows.first { $0.category == .leisure }?.pence == 420, "The kind of place goes with it")
        let line = try #require(store.payments?.payments.first { $0.pence == -420 })
        #expect(line.payee == "COSTA COFFEE 43012 NORTHTOWN" && line.day == Spent.day(12) && line.note == "Coffee with Gran")
        #expect(store.payments?.notes == ["kept:\(line.id)": "Coffee with Gran"])

        // The same statement again: nothing is lost, and the same payment coming back isn't counted.
        try store.keepAll([statement], as: "Puffin card")
        #expect(store.payments?.payments.first { $0.pence == -420 }?.note == "Coffee with Gran")
        store.takeIn([SpentPayment(id: id, at: Spent.at(10), day: Spent.day(10), place: "Costa Coffee", pence: -420, card: "Puffin card")])
        #expect(Spent.left(store).isEmpty && Spent.spent(store).spent == 1_520)
    }

    @Test func twoCoffeesOnADayStayTwo() throws {
        let coffees = [Spent.paid(10, "Coffee cart", -420), Spent.paid(10, "Coffee cart", -420, seconds: 7_200)]
        var both = Spent.store(coffees), one = both
        #expect(both.payments?.spent.count == 2 && Spent.spent(both).spent == 840)
        try both.keepAll([Spent.statement([(11, "COFFEE CART", -420), (11, "COFFEE CART", -420)])], as: "Puffin card")
        #expect(Spent.left(both).isEmpty && Spent.spent(both).spent == 840)
        // Only one has landed: the other goes on counting, and takes its own line when that comes.
        try one.keepAll([Spent.statement([(11, "COFFEE CART", -420)])], as: "Puffin card")
        #expect(Spent.left(one).count == 1 && Spent.spent(one).spent == 840)
        try one.keepAll([Spent.statement([(12, "COFFEE CART", -420)])], as: "Puffin card")
        #expect(Spent.left(one).isEmpty && Spent.spent(one).spent == 840)
    }

    @Test func anAutomationThatRunsTwiceCountsOnce() {
        let first = Spent.paid(10, "Coffee cart", -420, card: "Puffin card")
        let again = Spent.paid(10, "Coffee cart", -420, card: "Puffin card", seconds: 40), later = Spent.paid(10, "Coffee cart", -420, card: "Puffin card", seconds: 600)
        #expect(Spent.store([first, again]).payments?.spent.count == 1)
        #expect(Spent.store([first, later]).payments?.spent.count == 2)
        #expect(Spent.store([first, Spent.paid(10, "Coffee cart", -430, card: "Puffin card", seconds: 40)]).payments?.spent.count == 2)
        // In two goes, as when Inglenook was opened between them.
        var store = Spent.store([first])
        store.takeIn([again])
        #expect(store.payments?.spent.count == 1)
    }

    @Test(arguments: [(9, false), (10, true), (15, true), (16, false)]) func theDayIsFromTheSameToFiveLater(landed: Int, isSame: Bool) throws {
        var store = Spent.store([Spent.paid(10, "Coffee cart", -420)])
        try store.keepAll([Spent.statement([(landed, "COFFEE CART", -420)])], as: "Puffin card")
        #expect(Spent.left(store).isEmpty == isSame)
    }

    static let places: [(String, String, Bool)] = [
        ("Tesco", "TESCO STORES 2231", true), ("Sainsbury's", "SAINSBURYS S/MKT", true), ("McDonald\u{2019}s", "MCDONALDS 1140", true),
        ("Co-op", "COOP GROUP FOOD", true), ("Marks & Spencer", "M&S SIMPLY FOOD", true), ("Harbour Cafe", "SUMUP *HARBOUR CAFE", true),
        ("Harbour Cafe", "SUMUP *BAKERY", false), ("Coffee cart", "CORNER SHOP", false), ("Payment", "CARD PAYMENT TO UK LTD", false)
    ]

    @Test(arguments: places) func placesAreAlikeByTheirNames(place: String, line: String, isAlike: Bool) {
        #expect((SpentPlace.likeness(place, line) > 0) == isAlike)
    }

    /// A card known to be another account's never takes this one's line.
    @Test func theCardsAccountHasToFit() throws {
        var store = MoneyStore()
        try store.keepAll([Spent.statement([(1, "CORNER SHOP", -500)])], as: "Puffin card")
        store.takeIn([Spent.paid(10, "Coffee cart", -420, card: "Puffin card")])
        try store.keepAll([Spent.statement([(11, "COFFEE CART", -420)])], as: "Joint account")
        #expect(Spent.left(store) == ["Coffee cart"])
        try store.keepAll([Spent.statement([(2, "CORNER SHOP", -300), (12, "COFFEE CART", -420)])], as: "Puffin card")
        #expect(Spent.left(store).isEmpty)
        #expect(Spent.spent(store).spent == 500 + 420 + 300 + 420)
    }

    /// With no such name, the account is known by where three of the card's payments were.
    @Test func aCardIsKnownByWhereItsPaymentsWere() throws {
        var store = MoneyStore()
        store.takeIn((1...3).map { Spent.paid($0, "Coffee cart", -100 * $0, card: "Everyday Visa") })
        try store.keepAll([Spent.statement((1...3).map { ($0, "COFFEE CART", -100 * $0) })], as: "Joint account")
        #expect(store.payments?.knownAccounts(["Joint account", "Puffin card"]) == ["everyday visa": "Joint account"])
        #expect(Spent.store([Spent.paid(1, "Coffee cart", -100, card: "Visa 1111")]).payments?.knownAccounts(["Puffin 1111", "Joint 2222"]) == ["visa 1111": "Puffin 1111"])
    }

    @Test func anotherNameIsAskedAboutAndCountedOnce() throws {
        var store = Spent.store([Spent.paid(10, "Quayside Gifts", -2_310, card: "Puffin card")])
        try store.keepAll([Spent.statement([(9, "CORNER SHOP", -500), (11, "HARBOUR TRADING LTD", -2_310)])], as: "Puffin card")
        let maybe = try #require(store.payments?.maybes(accounts: ["Puffin card"]).first)
        #expect(maybe.text == "£23.10 at Quayside Gifts on 10 Dec, and HARBOUR TRADING LTD on 11 Dec on Puffin card's statement.")
        #expect(Spent.spent(store).spent == 2_810, "Once, until the person says")
        var two = store
        two.changePayments { $0.areTwo(maybe) }
        #expect(two.payments?.maybes(accounts: ["Puffin card"]).isEmpty == true && Spent.spent(two).spent == 5_120)
        two.takeIn([Spent.paid(20, "Bakery", -100)])
        #expect(two.payments?.spent.count == 2, "It isn't matched behind their back")
        store.isSame(maybe, bills: [])
        #expect(Spent.left(store).isEmpty && Spent.spent(store).spent == 2_810)
    }

    @Test func twoWeeksOnItIsAskedAbout() throws {
        var store = Spent.store([Spent.paid(5, "Clothing store", -3_400)])
        func asked(_ today: Int) -> Int { store.payments?.unmatched(kept: store.months ?? .empty, today: Spent.day(today)).count ?? 0 }
        #expect(asked(30) == 0, "No statement covers it yet")
        try store.keepAll([Spent.statement([(1, "CORNER SHOP", -500), (8, "CORNER SHOP", -500)])], as: "Puffin card")
        #expect(asked(30) == 0, "It may still land after the 8th")
        try store.keepAll([Spent.statement([(9, "CORNER SHOP", -500), (28, "CORNER SHOP", -500)])], as: "Puffin card")
        #expect(asked(18) == 0 && asked(19) == 1)
        #expect(Spent.spent(store).spent == 5_400, "It counts until they say")
        let id = try #require(store.payments?.spent.first?.id)
        var kept = store
        kept.changePayments { $0.keep(id) }
        #expect(kept.payments?.unmatched(kept: kept.months ?? .empty, today: Spent.day(30)).isEmpty == true && Spent.spent(kept).spent == 5_400)
        store.changePayments { $0.remove(id) }
        #expect(Spent.spent(store).spent == 2_000)
    }

    /// A refund to the card, and an amount in euros, which counts only once a statement has it in pounds.
    @Test func refundsAndOtherMoney() throws {
        var store = Spent.store([Spent.paid(3, "Clothing store", -3_400), Spent.paid(6, "Clothing store", 3_400), Spent.paid(7, "Cafe du Port", 0, written: "€12.00")])
        #expect(store.payments?.spent.map(\.amountText) == ["£34", "£34 back", "€12.00"])
        #expect(Spent.spent(store).spent == 0 && Spent.spent(store).notOnStatement == 2)
        try store.keepAll([Spent.statement([(4, "CLOTHING STORE", -3_400), (8, "CLOTHING STORE", 3_400), (9, "CAFE DU PORT NICE", -1_043)])], as: "Puffin card")
        #expect(Spent.left(store).isEmpty && Spent.spent(store).spent == 1_043)
    }

    @Test func deletingAMonthTakesThemToo() throws {
        var store = Spent.store([Spent.paid(10, "Coffee cart", -420)])
        store.takeIn([SpentPayment(at: Spent.at(1), day: Spent.day(28, month: 11), place: "Bakery", pence: -300)])
        store.delete(Spent.december)
        #expect(Spent.left(store) == ["Bakery"])
    }
}

@Suite("Payments as you spend: the month so far") struct SpentMonthTests {
    @Test func theMonthIsUpToDateToToday() throws {
        var store = Spent.store([Spent.paid(29, "Coffee cart", -420), Spent.paid(30, "Greengrocer", -640)])
        try store.keepAll([Spent.statement([(1, "CORNER SHOP", -500), (20, "CORNER SHOP", -600)])], as: "Puffin card")
        let page = Spent.spent(store)
        #expect(page.spent == 2_160 && page.headline == "£21.60 spent so far.")
        #expect(page.upToDate == "Up to date to today, 30 Dec. £10.60 of it isn't on a statement yet (2 payments).")
        #expect(Set(page.rows.map(\.category)) == [.groceries, .eatingOut])
        let kept = try #require(store.months), book = try #require(store.payments)
        let looked = SpendingMonth(book.everything(accounts: kept.accounts), month: Spent.december, bills: [], kept: kept)
        #expect(looked.spent == page.spent, "The month and its payments say the same")
        #expect(looked.payments.count { $0.origin.isSpent } == 2 && book.showsEach(in: Spent.december, kept: kept))
        // The statements' own totals aren't touched, so nothing is there twice when theirs arrives.
        #expect(kept.parts(in: Spent.december).reduce(0) { $0 + $1.pence(.groceries) } == 1_100)
        #expect(MoneyMonthPage(kept, month: Spent.december, today: Spent.day(30)).upToDate == nil)
    }

    @Test func aMonthWithNothingButPaymentsAndAQuietOne() {
        let store = Spent.store([Spent.paid(30, "Coffee cart", -420)])
        let page = Spent.spent(store)
        #expect(!page.isEmpty && page.isSoFar && page.accounts.isEmpty && page.spent == 420)
        #expect(store.payments?.showsEach(in: Spent.december, kept: .empty) == true)
        let later = Spent.spent(store, today: StatementDay(year: 2027, month: 1, day: 3)!)
        #expect(later.isSoFar && later.upToDate == "£4.20 of it isn't on a statement yet (1 payment).")
        let quiet = Spent.spent(MoneyStore())
        #expect(quiet.isEmpty && quiet.rows.isEmpty && quiet.upToDate == "Up to date to today, 30 Dec.")
        #expect(Spent.spent(MoneyStore(), isSaving: false).upToDate == nil)
    }

    @Test func aBudgetNearlySpentIsSaidOnThePage() {
        func lines(_ pence: Int, today: Int = 19) -> [String] {
            var months = MoneyMonths()
            months.setBudget(4_000, for: .eatingOut)
            var store = MoneyStore()
            store.absorb(months)
            store.takeIn([Spent.paid(10, "Coffee cart", -pence)])
            return Spent.spent(store, today: Spent.day(today)).budgetLines
        }
        #expect(lines(3_100).isEmpty)
        #expect(lines(3_400) == ["Eating out is near its budget: £34 of £40, with 12 days to go."])
        #expect(lines(4_420, today: 30) == ["Eating out is £4.20 over the £40 you planned, with 1 day to go."])
        #expect(lines(4_000, today: 31) == ["Eating out is near its budget: £40 of £40, on the last day."])
        for words in lines(9_000) { for scold in ["!", "should", "too much", "overspent", "careful"] { #expect(!words.contains(scold)) } }
    }

    /// Said on the month's page and nowhere else.
    @Test func noBudgetGoesOutside() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared", "Widget"]) where file.source.contains("budgetLines") || file.source.contains("upToDate") {
            #expect(file.path.hasSuffix("MoneyMonthsViews.swift"), "\(file.path) shows a budget")
        }
    }
}

@Suite("Payments as you spend: typed by hand") struct SpentTypedTests {
    static let sentences: [(String, String, Int, Int)] = [
        ("I spent £12 at the butcher's", "Butcher's", -1_200, 30),
        ("£4.50 Costa", "Costa", -450, 30),
        ("12.50 at Tesco yesterday", "Tesco", -1_250, 29),
        ("paid 8 pounds for parking in Northtown on Monday", "Parking in Northtown", -800, 28),
        ("2 coffees £7.40 at Harbour Cafe on 12 December", "Harbour Cafe", -740, 12),
        ("£5 refund from Hearthstone", "Hearthstone", 500, 30),
        ("Just Eat £18.20", "Just Eat", -1_820, 30)
    ]

    @Test(arguments: sentences) func aSentenceIsRead(text: String, place: String, pence: Int, day: Int) {
        guard case let .payment(one) = SpentTyped.read(text, now: Spent.at(30), calendar: Spent.calendar) else {
            Issue.record("\(text) wasn't read")
            return
        }
        #expect(one.place == place && one.pence == pence && one.day == Spent.day(day) && one.byHand)
    }

    @Test func whatCannotBeAddedSaysWhy() {
        func read(_ text: String) -> SpentTyped.Reading { SpentTyped.read(text, now: Spent.at(30), calendar: Spent.calendar) }
        #expect(read("the butcher's") == .noAmount)
        #expect(read("I spent £12") == .noPlace)
        #expect(read("£20 cash at the market") == .cash, "It was counted when it was taken out")
        for reading in [SpentTyped.Reading.noAmount, .noPlace, .cash] { #expect(reading.problem?.isEmpty == false) }
        guard case let .payment(euros) = read("€8 at Cafe du Port") else { Issue.record("Euros weren't read"); return }
        #expect(euros.written == "€8" && euros.pence == 0)
    }

    @Test func oneThatIsThereAlreadyIsSaid() throws {
        var store = Spent.store([Spent.paid(30, "Butcher", -1_200, card: "Puffin card")])
        guard case let .payment(typed) = SpentTyped.read("£12 at the butcher's", now: Spent.at(30), calendar: Spent.calendar) else { Issue.record("It wasn't read"); return }
        #expect(store.payments?.alreadyThere(typed) == "£12 at Butcher is saved already, for 30 Dec.")
        #expect(store.payments?.alreadyThere(Spent.paid(30, "Bakery", -1_200)) == nil)
        try store.keepAll([Spent.statement([(30, "BUTCHER ON THE GREEN", -1_200)])], as: "Puffin card")
        #expect(store.payments?.alreadyThere(typed)?.contains("is on Puffin card's statement already") == true)
        // Typed the day after without saying so, and on the statement already: it takes that line.
        var late = MoneyStore()
        try late.keepAll([Spent.statement([(29, "BUTCHER ON THE GREEN", -1_200)])], as: "Puffin card")
        late.takeIn([typed])
        #expect(Spent.left(late).isEmpty)
    }
}
