import Foundation
@testable import InglenookCore
import Testing

/// Monthly totals and budgets (Michael, 27 Dec 2026). The four banks, every shop, account name and figure
/// here are invented, as in `StatementReaderTests`.
@Suite("Money: monthly totals and budgets") struct MoneyMonthsTests {
    static let november = MoneyMonth(year: 2026, month: 11), december = MoneyMonth(year: 2026, month: 12)
    static let january = StatementDay(year: 2027, month: 1, day: 5)!

    static func hearthstone() throws -> Statement { try StatementReader.read(csv: StatementReaderTests.hearthstoneCSV) }
    static func kestrel() throws -> Statement { try StatementReader.read(csv: StatementReaderTests.kestrelCSV) }
    static func northgate() throws -> Statement { try StatementReader.read(csv: StatementReaderTests.northgateCSV) }
    static func puffin() throws -> Statement { try StatementReader.read(csv: StatementReaderTests.puffinCSV) }
    static func twoMonths() throws -> Statement { try StatementReader.read(csv: MonthBreakdownTests.twoMonths) }

    /// A statement of card payments at the corner shop, one a day.
    static func shop(_ days: ClosedRange<Int>, month: Int = 12, pence: Int = 100) -> Statement {
        Statement(layout: "", lines: days.enumerated().map { index, day in
            StatementLine(id: index, day: StatementDay(year: 2026, month: month, day: day)!, description: "CORNER SHOP", pence: -pence, kind: .card)
        })
    }

    static func page(_ kept: MoneyMonths, _ month: MoneyMonth = december, today: StatementDay = january) -> MoneyMonthPage {
        MoneyMonthPage(kept, month: month, today: today)
    }

    static func pence(_ page: MoneyMonthPage, _ category: MoneyCategory) -> Int? { page.rows.first { $0.category == category }?.pence }

    /// All four banks for December, each under a name of its own.
    static func fourBanks() throws -> MoneyMonths {
        var kept = MoneyMonths()
        let names = ["Joint account", "Kestrel savings", "Northgate", "Puffin card"]
        for (statement, name) in zip([try hearthstone(), try kestrel(), try northgate(), try puffin()], names) {
            try kept.keep(statement, as: name, beside: names)
        }
        return kept
    }

    // MARK: Keeping

    @Test func fourAccountsAddUpWithRefundsOffAndTransfersOut() throws {
        let page = Self.page(try Self.fourBanks())
        #expect(page.accounts.map(\.name) == ["Joint account", "Kestrel savings", "Northgate", "Puffin card"])
        #expect(Self.pence(page, .household) == 103_500)
        #expect(Self.pence(page, .groceries) == 790, "The greengrocer's refund comes off")
        #expect(Self.pence(page, .cash) == 4_000)
        #expect(Self.pence(page, .health) == 4_500)
        #expect(Self.pence(page, .leisure) == 1_899)
        #expect(Self.pence(page, .eatingOut) == 640)
        #expect(Self.pence(page, .fees) == -125, "Interest came in")
        #expect(Self.pence(page, .transfers) == nil)
        // Neither the £200 paid to the card nor what moved in and out of savings is spent or earned.
        #expect(page.spent == 103_500 + 790 + 4_000 + 4_500 + 999 + 1_899 + 640 - 125)
        #expect(page.moneyIn == 250_000 + 2_000)
    }

    @Test func payingACardIsOnlyATransferOnceTheCardHasAName() throws {
        var alone = MoneyMonths()
        try alone.keep(Self.hearthstone(), as: "Joint account")
        #expect(Self.page(alone).spent == 103_500 + 790 + 4_000 + 20_000)
        // The card comes later: it says so, and the first statement shared again puts it right.
        let card = try alone.keep(Self.puffin(), as: "Puffin card")
        #expect(card.joinsOthers && card.text.contains("share that statement again"))
        let again = try alone.keep(Self.hearthstone(), as: "Joint account")
        #expect(again.again && !again.joinsOthers)
        #expect(Self.page(alone).spent == 103_500 + 790 + 4_000 + 1_899 + 640)
    }

    @Test(arguments: [("PUFFIN CARD PAYMENT", "Puffin card", true), ("DD PUFFIN CARD", "Puffin card", true),
                      ("TRANSFER TO JOINT ACCOUNT", "Joint account", true), ("KESTREL SAVINGS 4821", "Kestrel savings", true),
                      ("HEARTHSTONE ENERGY", "Hearthstone", false), ("CARD PAYMENT TO MAIN STREET CAFE", "Main", false),
                      ("CARD PAYMENT TO TESCO", "Tesco card", false), ("TESCO", "Tesco", false), ("PUFFIN BOOKSHOP", "Puffin card", false)])
    func onlyAPaymentToTheAccountItselfIsATransfer(line: String, account: String, isTransfer: Bool) {
        let statement = Statement(layout: "", lines: [
            StatementLine(id: 0, day: StatementDay(year: 2026, month: 12, day: 1)!, description: line, pence: -5_000, kind: .other)
        ])
        let marked = MoneyMonths.markingOwn(statement, accounts: [account])
        #expect((marked.lines[0].kind == .transfer) == isTransfer, "\(line) with \(account)")
    }

    @Test func theSameStatementNeverCountsTwice() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.hearthstone(), as: "Joint account")
        let before = Self.page(kept)
        let again = try kept.keep(Self.hearthstone(), as: " joint  ACCOUNT ")
        #expect(again.again && again.account == "Joint account")
        #expect(Self.page(kept) == before && kept.parts.count == 1)
        // Under another name too, whose totals would have been added to the first's.
        #expect(throws: MoneyMonths.Problem.alreadyIn("Joint account")) { try kept.keep(Self.hearthstone(), as: "Hearthstone") }
        #expect(kept.notice(keeping: try Self.hearthstone(), as: "Hearthstone") == "This statement is already in, as Joint account, so it isn't counted again.")
        #expect(Self.page(kept) == before)
    }

    @Test func aChangedCategoryIsTakenInWhenKeptAgain() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.puffin(), as: "Puffin card")
        try kept.keep(Self.puffin(), as: "Puffin card", corrections: ["cafe by harbour": .leisure])
        #expect(Self.pence(Self.page(kept), .leisure) == 1_899 + 640)
        #expect(Self.pence(Self.page(kept), .eatingOut) == nil)
    }

    @Test func aStatementOfTheSameAccountWithSharedDaysCountsEachDayOnce() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.shop(1...10), as: "Joint")
        // Part of it again: only the new days.
        let more = try kept.keep(Self.shop(8...20), as: "Joint")
        #expect(more.newDaysOnly && !more.tookPlace)
        #expect(Self.page(kept).spent == 2_000)
        #expect(Self.page(kept).accounts.map(\.days) == [[1...20]])
        // Nothing new in it.
        #expect(throws: MoneyMonths.Problem.nothingNew("Joint")) { try kept.keep(Self.shop(3...9), as: "Joint") }
        // The whole month, as at its end: it takes the place of both.
        #expect(kept.notice(keeping: Self.shop(1...31), as: "Joint")?.contains("take their place") == true)
        let whole = try kept.keep(Self.shop(1...31), as: "Joint")
        #expect(whole.tookPlace && !whole.newDaysOnly)
        #expect(Self.page(kept).spent == 3_100 && kept.parts.count == 1)
        // Another account has days of its own.
        try kept.keep(Self.shop(1...31, pence: 200), as: "Robin's")
        #expect(Self.page(kept).spent == 9_300)
    }

    @Test func daysBetweenTwoKeptBeforeAreFilledIn() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.shop(1...5), as: "Joint")
        try kept.keep(Self.shop(20...31), as: "Joint")
        #expect(Self.page(kept).accounts.map(\.days) == [[1...5, 20...31]])
        #expect(Self.page(kept).text(Self.page(kept).accounts[0]) == "Joint, 1 to 5 and 20 to 31 Dec")
        try kept.keep(Self.shop(3...25), as: "Joint")
        #expect(Self.page(kept).spent == 3_100)
        #expect(Self.page(kept).accounts.map(\.days) == [[1...31]])
    }

    @Test func aNameIsNeededAndNeverHoldsANumber() throws {
        var kept = MoneyMonths()
        #expect(throws: MoneyMonths.Problem.noName) { try kept.keep(Self.puffin(), as: "  ") }
        #expect(kept.notice(keeping: try Self.puffin(), as: "") == nil)
        for number in ["12345678", "Joint 12-34-56 12345678", "4111 1111 1111 1111"] {
            #expect(throws: MoneyMonths.Problem.numberInName) { try kept.keep(Self.puffin(), as: number) }
        }
        #expect(throws: MoneyMonths.Problem.longName) { try kept.keep(Self.puffin(), as: String(repeating: "a", count: 41)) }
        #expect(kept == .empty)
        try kept.keep(Self.puffin(), as: "Puffin 1111")
        #expect(kept.accounts == ["Puffin 1111"])
    }

    // MARK: What is kept

    /// Never a payment, a shop, an account number or a file: only what is listed here.
    @Test func onlyTotalsNamesDaysAndAFingerprintAreKept() throws {
        var kept = try Self.fourBanks()
        kept.setBudget(40_000, for: .groceries)
        let data = try JSONEncoder().encode(kept)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["parts", "budgets", "salts", "settled", "sorted"])
        let parts = try #require(object["parts"] as? [[String: Any]])
        #expect(parts.count == 4)
        for part in parts {
            #expect(Set(part.keys) == ["id", "account", "year", "monthNumber", "first", "last", "totals", "statement"])
            let totals = try #require(part["totals"] as? [String: Int])
            #expect(totals.keys.allSatisfy { MoneyCategory(rawValue: $0) != nil })
            #expect(totals["transfers"] == nil)
        }
        let text = String(decoding: data, as: UTF8.self).lowercased()
        for word in ["energy", "corner shop", "acme", "landlord", "greengrocer", "withdrawal", "willow", "dentist", "streamly", "alex",
                     "bookshop", "harbour", "salary", "ending", "description"] {
            #expect(!text.contains(word), "\(word) was kept")
        }
    }

    @Test func theFingerprintIsSaltedSoItMatchesNothingElsewhere() throws {
        var one = MoneyMonths(), other = MoneyMonths()
        try one.keep(Self.puffin(), as: "Puffin card")
        try other.keep(Self.puffin(), as: "Puffin card")
        #expect(one.parts[0].statement != other.parts[0].statement)
        #expect(one.parts[0].statement != StatementFingerprint(try Self.puffin()).value)
        // It goes with the month, so the statement can be kept afresh.
        one.delete(Self.december)
        #expect(one == .empty)
        try one.keep(Self.puffin(), as: "Another name")
        #expect(one.accounts == ["Another name"])
    }

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        var vault = Vault()
        vault.moneyMonths = try Self.fourBanks()
        vault.moneyMonths.setBudget(5_000, for: .eatingOut)
        vault.statementReminder.set(3, today: Self.january)
        let data = try JSONEncoder().encode(vault)
        let whole = try VaultCrypto.read(plain: data)
        #expect(whole.vault.moneyMonths == vault.moneyMonths && whole.vault.statementReminder == vault.statementReminder)
        #expect(whole.lost.isEmpty)
        var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["moneyMonths"] = nil
        object["statementReminder"] = nil
        let older = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(older.moneyMonths == .empty && older.statementReminder == .off)
        // Nothing is kept or switched on in a fresh install.
        #expect(Vault.fresh.moneyMonths == .empty && Vault.fresh.statementReminder == .off)
        #expect(!Vault.fresh.statementReminder.shows(on: Self.january))
    }

    /// A month this version can't read is noticed, and the file put aside, never dropped without a word.
    @Test func whatCannotBeReadIsNoticed() throws {
        var vault = Vault()
        vault.moneyMonths = try Self.fourBanks()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        var months = try #require(object["moneyMonths"] as? [String: Any])
        var parts = try #require(months["parts"] as? [[String: Any]])
        parts[0]["monthNumber"] = 13
        months["parts"] = parts
        object["moneyMonths"] = months
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: object))
        #expect(read.lost == ["moneyMonths"])
        #expect(read.vault.moneyMonths.parts.count == 3)
    }

    // MARK: A month's page

    @Test func aMonthAgainstTheOneBefore() throws {
        var kept = MoneyMonths()
        let done = try kept.keep(Self.twoMonths(), as: "Joint account", beside: ["Puffin card"])
        #expect(done.months == [Self.november, Self.december])
        #expect(done.text == "Kept November 2026 and December 2026 for Joint account.")
        #expect(kept.months == [Self.december, Self.november])
        let page = Self.page(kept)
        #expect(page.spent == 17_287 && page.spentBefore == 12_998)
        #expect(!page.isSoFar && page.whySoFar.isEmpty && page.isLikeForLike)
        #expect(page.headline == "£172.87 spent, £2,000 came in.")
        #expect(page.against == "£42.89 more than November 2026")
        let food = try #require(page.rows.first { $0.category == .groceries })
        #expect(page.amount(food) == "£10")
        #expect(page.against(food) == "£20 less than November 2026")
        let first = Self.page(kept, Self.november)
        #expect(first.spentBefore == nil && first.against == nil && first.rows.allSatisfy { $0.before == nil })
    }

    @Test func aMonthIsSoFarWhileAnAccountIsMissing() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.twoMonths(), as: "Joint account")
        try kept.keep(Self.shop(1...30, month: 11), as: "Puffin card")
        let page = Self.page(kept)
        #expect(page.missing == ["Puffin card"] && page.isSoFar && !page.isLikeForLike)
        #expect(page.whySoFar == ["Puffin card has no statement in for December 2026 yet."])
        #expect(page.headline.contains("spent so far"))
        // What the month before came to, and no difference made of it.
        #expect(page.against?.contains("in November 2026") == true)
        try kept.keep(Self.shop(1...31), as: "Puffin card")
        #expect(!Self.page(kept).isSoFar && Self.page(kept).isLikeForLike)
        // An account that was closed stops being looked for.
        try kept.keep(Self.shop(1...28, month: 9), as: "Old account")
        #expect(Self.page(kept, Self.november).missing == ["Old account"])
        #expect(Self.page(kept).missing.isEmpty)
    }

    @Test func aMonthIsSoFarWhileItRunsOrIsPartlyIn() throws {
        var kept = MoneyMonths()
        try kept.keep(Self.shop(1...10), as: "Joint")
        let running = Self.page(kept, today: StatementDay(year: 2026, month: 12, day: 12)!)
        #expect(running.whySoFar == ["December 2026 isn't over yet."])
        #expect(Self.page(kept).whySoFar == ["Joint is in for only part of the month."])
        #expect(Self.page(kept, Self.november).isEmpty)
        #expect(Self.page(kept, Self.november).rows.isEmpty && Self.page(kept, Self.november).whySoFar.isEmpty)
    }

    @Test func aBudgetSaysWhatIsLeftAndNothingElse() throws {
        var kept = MoneyMonths()
        kept.setBudget(40_000, for: .groceries)
        kept.setBudget(3_000, for: .cash)
        kept.setBudget(9_150, for: .household)
        kept.setBudget(2_500, for: .children)
        try kept.keep(Self.twoMonths(), as: "Joint account")
        let page = Self.page(kept)
        func left(_ category: MoneyCategory) -> String? { page.rows.first { $0.category == category }.flatMap(page.left) }
        #expect(left(.groceries) == "£390 left of £400")
        #expect(left(.cash) == "£10 over the £30 you planned")
        #expect(left(.household) == "All of the £91.50 you planned")
        #expect(left(.children) == "£25 left of £25", "A budget shows with nothing spent")
        #expect(left(.eatingOut) == nil)
        for words in page.rows.compactMap(page.left) {
            for scold in ["!", "should", "too much", "overspent", "bad", "careful", "try to"] { #expect(!words.lowercased().contains(scold)) }
        }
        let running = Self.page(kept, today: StatementDay(year: 2026, month: 12, day: 21)!)
        #expect(running.rows.first { $0.category == .groceries }.flatMap(running.left) == "£390 left of £400 so far")
        // Money coming in and transfers have none, and nothing takes one away.
        kept.setBudget(100, for: .moneyIn)
        kept.setBudget(100, for: .transfers)
        kept.setBudget(0, for: .cash)
        #expect(kept.budgeted == [.groceries, .household, .children])
    }

    @Test func billsDueInTheMonth() throws {
        let tax = BillsTests.item("Council tax", .bill, BillsTests.date(1, 5), price: Price(pence: 18_250, period: .monthly))
        let mot = BillsTests.item("MOT", .mot, BillsTests.date(1, 20))
        let trial = BillsTests.item("Film trial", .trial, BillsTests.date(1, 9), price: Price(pence: 999, period: .monthly))
        let january = MoneyMonth(year: 2027, month: 1)
        let due = MoneyMonthPage.due([mot, trial, tax], in: january, calendar: BillsTests.utc)
        #expect(due.map(\.text) == ["Council tax, 5 Jan, £182.50", "MOT, 20 Jan"])
        #expect(MoneyMonthPage.due([mot, tax], in: january.next, calendar: BillsTests.utc).map(\.text) == ["Council tax, 5 Feb, £182.50"])
    }

    // MARK: Deleting and exporting

    @Test func aMonthIsDeletedByItself() throws {
        var kept = MoneyMonths()
        kept.setBudget(1_000, for: .cash)
        try kept.keep(Self.twoMonths(), as: "Joint account")
        kept.delete(Self.november)
        #expect(kept.months == [Self.december] && kept.budget(.cash) == 1_000)
        try kept.keep(Self.twoMonths(), as: "Joint account")
        #expect(kept.months == [Self.december, Self.november] && kept.parts.count == 2)
    }

    @Test func theExportIsTheTotalsAndBudgets() throws {
        var kept = MoneyMonths()
        #expect(kept.exportCSV(today: Self.january) == "Month,Accounts,So far,Category,Amount in pounds,Budget in pounds\n")
        try kept.keep(Self.puffin(), as: "=Puffin, Sam's")
        try kept.keep(Self.kestrel(), as: "Kestrel savings")
        kept.setBudget(4_005, for: .leisure)
        let lines = kept.exportCSV(today: Self.january).split(separator: "\n").map(String.init)
        #expect(lines.contains("December 2026,\"'=Puffin, Sam's and Kestrel savings\",Yes,Days out and hobbies,18.99,"))
        #expect(lines.contains("December 2026,\"'=Puffin, Sam's and Kestrel savings\",Yes,Fees and interest,-1.25,"))
        #expect(lines.last == "Every month,,,Days out and hobbies,,40.05")
    }

    // MARK: Behind the money lock

    @Test func theyGoIntoTheLockedStoreAndOnlyThePINsKeyOpensIt() throws {
        var waiting = try Self.fourBanks()
        waiting.setBudget(5_000, for: .eatingOut)
        var store = MoneyStore()
        store.absorb(MoneyMonths.empty)
        #expect(store.months == nil)
        store.absorb(waiting)
        #expect(store.months == waiting)
        let key = StoreLock.newKey()
        let file = try LockedStoreFile.seal(store, store: .money, key: key)
        let visible = String(decoding: file, as: UTF8.self)
        #expect(!visible.contains("Joint account") && !visible.contains("groceries"))
        #expect(throws: LockedStoreError.cannotOpen) {
            try LockedStoreFile.open(MoneyStore.self, from: file, store: .money, key: StoreLock.newKey())
        }
        #expect(try LockedStoreFile.open(MoneyStore.self, from: file, store: .money, key: key).months == waiting)
        // Taken in again, as when the vault couldn't be cleared: still once.
        store.absorb(waiting)
        #expect(Self.page(try #require(store.months)).spent == Self.page(waiting).spent)
    }

    @Test func aStoreMadeBeforeThemStillOpens() throws {
        var store = MoneyStore()
        _ = store.absorb(["a": DueExtras(kind: .bill, price: Price(pence: 500, period: .monthly))])
        let text = String(decoding: try JSONEncoder().encode(store), as: UTF8.self)
        #expect(!text.contains("months"))
        #expect(try JSONDecoder().decode(MoneyStore.self, from: Data(text.utf8)) == store)
    }

    @Test func twoSetsComeTogetherWithNoDayTwiceAndNoneLost() throws {
        var locked = MoneyMonths(), waiting = MoneyMonths()
        try locked.keep(Self.shop(1...31), as: "Joint")
        try locked.keep(Self.shop(1...30, month: 11), as: "Joint")
        locked.setBudget(100, for: .cash)
        locked.setBudget(200, for: .health)
        // Kept while the lock was set aside.
        try waiting.keep(Self.shop(1...10), as: "joint")
        try waiting.keep(Self.puffin(), as: "Puffin card")
        waiting.setBudget(300, for: .cash)
        locked.merge(waiting)
        #expect(Self.page(locked).spent == 3_100 + 1_899 + 640)
        #expect(locked.months == [Self.december, Self.november])
        #expect(locked.budget(.cash) == 300 && locked.budget(.health) == 200)
        // Statements of either set are still known.
        #expect(throws: MoneyMonths.Problem.alreadyIn("Puffin card")) { try locked.keep(Self.puffin(), as: "Another") }
        #expect(throws: MoneyMonths.Problem.alreadyIn("Joint")) { try locked.keep(Self.shop(1...31), as: "Another") }
    }
}

/// None of it goes outside the lock, to another device or person, to a brain, or onto a screen others see.
@Suite("Money: where monthly totals never go") struct MoneyMonthsNeverTests {
    /// A vault with totals, a budget and a priced bill, all in figures nothing else would hold.
    static func vault() throws -> Vault {
        var vault = Vault()
        vault.briefing = BriefingSettings(level: .details)
        vault.moneyMonths.setBudget(76_543_219, for: .groceries)
        try vault.moneyMonths.keep(MoneyMonthsTests.shop(1...1, pence: 98_765_432), as: "Quillfeather account")
        return vault
    }

    static let figures = ["98765432", "987,654", "76543219", "765,432", "Quillfeather", "moneyMonths"]

    @Test func notOnTheLockScreenAWidgetOrAnotherOfYourDevices() throws {
        let vault = try Self.vault()
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let sent = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
        for figure in Self.figures {
            #expect(!outside.contains(figure), "\(figure) is outside the lock")
            #expect(!sent.contains(figure), "\(figure) went to another device")
        }
        let sections = OwnDeviceSection.allCases.map(\.rawValue)
        #expect(!sections.contains("moneyMonths") && !sections.contains("statementReminder") && !sections.contains("moneyLock"))
    }

    @Test func notAThingTheFamilyCanShare() {
        for kind in FamilyItemKind.allCases {
            for word in ["money", "budget", "price", "bill", "statement"] { #expect(!kind.rawValue.lowercased().contains(word), "\(kind)") }
        }
    }

    /// Home's summary, its tiles and the Board's week, with a bill that has a price.
    @Test func homeAndTheBoardShowNoAmount() throws {
        let tax = BillsTests.item("Council tax", .bill, WeekBoardTests.at(8, 0), price: Price(pence: 18_250, period: .monthly))
        let lines = DueRules.comingUp([tax], now: WeekBoardTests.now, calendar: WeekBoardTests.calendar)
        let summary = TodaySummary.parts(day: WeekBoardTests.now, now: WeekBoardTests.now, events: [], clashes: [], reminders: [], needs: [],
                                         dinner: nil, bills: lines, calendar: WeekBoardTests.calendar, time: { _ in "" }).map(\.text)
        let house = AroundTheHouse(AroundTheHouse.State(bills: 1, nextBill: AroundTheHouse.NextBill(title: tax.title, due: WeekBoardTests.at(8, 0))),
                                   now: WeekBoardTests.now, calendar: WeekBoardTests.calendar).rows.compactMap(\.value)
        let board = WeekBoardTests.board([], due: [tax])
        let words = summary + house + board.summary + board.days.flatMap(\.due)
        #expect(words.contains { $0.contains("Council tax") })
        for line in words { #expect(!line.contains("£") && !line.contains("182")) }
    }

    /// The only files that know of the totals. A brain, a tool, web search, the widget, the Board, home, the
    /// family and the lock screen are not among them, so none can be handed a figure. A new file here needs
    /// a reason.
    @Test func onlyTheseFilesCanReachThem() throws {
        let allowed: Set<String> = [
            "MoneyMonths.swift", "MoneyLock.swift", "Savings.swift", "MoneyHabits.swift", "StatementWork.swift", "PaymentBook.swift", "SpendingMonth.swift", "MoneySpendingViews.swift", "Vault.swift", "VaultOpening.swift",
            "AppModel+Money.swift", "AppModel+Backup.swift", "MoneyMonthsSeed.swift", "AppModel+BoardSeed.swift",
            // The invented family on a test simulator, in a debug build only.
            "TestHousehold.swift",
            // Payments saved as they are spent: matched to a statement and added to the month's page.
            "SpentPayment.swift", "SpentMatch.swift", "AppModel+Spent.swift", "SpentSeed.swift", "SpentViews.swift",
            // Money's own screen, which says the latest month and opens the rest.
            "MoneyView.swift",
            "MoneyMonthsViews.swift", "MoneySavingsView.swift", "StatementView.swift", "BillsView.swift", "SettingsView.swift", "SettingsScreen.swift",
            // Says by name that they stay on each device, and reads nothing.
            "VaultSync.swift",
            // Puts a half-typed budget back after a lock, once money is open again.
            "KeepsTyped.swift",
            // Help me choose, in Bills: a budget from the months there are, while money is open. Plain code.
            "EverydayGuides.swift", "HomeGuides.swift", "AppModel+SetupGuide.swift"
        ]
        let files = try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders)
        let naming = files.filter { $0.source.contains("moneyMonths") || $0.source.contains("MoneyMonth") && !$0.path.hasSuffix("/MonthBreakdown.swift") }
        #expect(naming.count >= 8, "The totals have moved: name their files here")
        for file in naming {
            let name = file.path.split(separator: "/").last.map(String.init) ?? ""
            #expect(allowed.contains(name), "\(file.path) can reach the monthly totals")
        }
        // Nor do their own files ask a brain, search the web or send anything.
        for file in naming where file.path.contains("MoneyMonths") || file.path.contains("Savings") || file.path.hasSuffix("StatementView.swift") || file.path.contains("Guide") {
            for word in ["BrainFeature", "InlineAsk", "ContextItem", "OnDeviceModel", "GuardedHTTP", "WebSearch", "UNUserNotification"] {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word)")
            }
        }
    }

    @Test func noToolTakesATotalOrABudget() {
        for tool in ToolDescriptor.all {
            for word in ["budget", "statement", "spending", "total"] { #expect(!tool.id.lowercased().contains(word), "\(tool.id)") }
            for name in tool.arguments.keys {
                for word in MoneyToolsTests.moneyWords + ["budget", "total"] where word != "pay" { #expect(!name.lowercased().contains(word), "\(tool.id) takes \(name)") }
            }
        }
    }
}

@Suite("Money: time to share a statement") struct StatementReminderTests {
    static func day(_ month: Int, _ day: Int) -> StatementDay { StatementDay(year: 2027, month: month, day: day)! }

    @Test func offUntilADayIsChosen() {
        var reminder = StatementReminder.off
        for day in 1...28 { #expect(!reminder.shows(on: Self.day(2, day))) }
        reminder.set(10, today: Self.day(2, 3))
        #expect(!reminder.shows(on: Self.day(2, 9)))
        #expect(reminder.shows(on: Self.day(2, 10)) && reminder.shows(on: Self.day(2, 16)))
        #expect(!reminder.shows(on: Self.day(2, 17)), "It goes by itself after a week")
        #expect(reminder.shows(on: Self.day(3, 10)))
        reminder.set(nil, today: Self.day(3, 10))
        #expect(reminder == .off || !reminder.shows(on: Self.day(3, 10)))
    }

    @Test func answeredItWaitsForTheNextMonth() {
        var reminder = StatementReminder()
        reminder.set(27, today: Self.day(1, 5))
        #expect(reminder.shows(on: Self.day(2, 1)), "Over the end of a month")
        reminder.answer(on: Self.day(2, 1))
        #expect(!reminder.shows(on: Self.day(2, 2)))
        #expect(reminder.shows(on: Self.day(2, 27)))
    }

    @Test func aDayAlreadyGoneStartsNextMonthAndTodayStartsNow() {
        var reminder = StatementReminder()
        reminder.set(3, today: Self.day(1, 5))
        #expect(!reminder.shows(on: Self.day(1, 5)) && reminder.shows(on: Self.day(2, 3)))
        reminder.set(5, today: Self.day(1, 5))
        #expect(reminder.shows(on: Self.day(1, 5)))
        reminder.set(31, today: Self.day(1, 5))
        #expect(reminder.day == 28, "Every month has it")
        #expect([1, 2, 3, 11, 21, 22, 23, 28].map(StatementReminder.label)
            == ["On the 1st", "On the 2nd", "On the 3rd", "On the 11th", "On the 21st", "On the 22nd", "On the 23rd", "On the 28th"])
    }
}
