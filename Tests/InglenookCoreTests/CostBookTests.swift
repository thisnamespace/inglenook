import Foundation
import Testing
@testable import InglenookCore

/// What is kept of spending, for how long, and how two devices on one key add up. Everything is invented (rule 7).
@Suite("What the keys cost, as it is kept")
struct CostBookTests {
    static let now = CostLimitTests.at(2027, 1, 20)
    static let calendar = CostLimitTests.london

    private func sum(_ book: CostBook, _ kind: BrainKind = .claude) -> CostSum {
        let today = CostDay(Self.now, calendar: Self.calendar)
        return book.sum(kind, from: today.adding(-500), before: today.adding(1))
    }

    @Test func aVaultFromBeforeOpensWithNothingCounted() throws {
        let old = Data(#"{"version":1,"webSearch":{"kind":"claude","perQuestion":2,"perDay":10,"agreedAt":0}}"#.utf8)
        let vault = try JSONDecoder().decode(Vault.self, from: old)
        #expect(vault.costs == .empty && vault.costs.limits(for: .claude) == CostLimits())
        // The counts chosen before are carried over, and still hold.
        #expect(vault.searchLimits.perQuestion == 2 && vault.searchLimits.perDay == 10)
    }

    @Test func itComesBackAsItWas() throws {
        var book = CostLimitTests.book(CostLimits(month: 20_000_000, startDay: 12, question: .amount(100_000), conversation: .off), spent: [(Self.now, 1.25)])
        book.setPrice(TypedPrice(input: 1, output: 2), for: "claude-someday-9", kind: .claude)
        book.carryOn(.claude, now: Self.now, calendar: Self.calendar)
        var vault = Vault()
        vault.costs = book
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.costs == book)
    }

    /// Nothing of what was asked is kept, or could be: these are all the fields a use has.
    @Test func nothingOfAQuestionIsKept() throws {
        let book = CostBook.empty
        let use = book.use(AnswerUsage(input: 10, output: 5), for: .questions, askedFor: "claude-sonnet-5-5", kind: .claude, at: Self.now, calendar: Self.calendar)
        let fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(use)) as? [String: Any])
        #expect(Set(fields.keys) == ["id", "at", "day", "what", "kind", "model", "tokensIn", "tokensOut", "searches", "cost", "isEstimate"])
        #expect(CostBook.mark(of: "sk-ant-not-real")?.count == 8 && CostBook.mark(of: " ") == nil)
    }

    @Test func singleUsesAndDaysGoWhenTheirTimeIsUp() {
        let calendar = Self.calendar
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: Self.now)! }
        var book = CostLimitTests.book(spent: [(ago(420), 1), (ago(300), 2), (ago(36), 4), (ago(34), 8), (Self.now, 16)])
        book.dropOld(now: Self.now, calendar: calendar)
        #expect(book.uses.map(\.cost) == [16_000_000, 8_000_000])
        #expect(sum(book).cost == 30_000_000, "The day over 13 months old should have gone, and no other")
        // An older day loses the model and nothing else.
        let old = CostDay(ago(300), calendar: calendar)
        #expect(book.byModel(.claude, from: old, before: old.adding(1)).map(\.of) == [""])
        #expect(book.byFeature(.claude, from: old, before: old.adding(1)).map(\.of) == [.questions])
        let again = book
        book.dropOld(now: Self.now, calendar: calendar)
        #expect(book == again)
    }

    @Test func clearLeavesTheLimitsAndNothingElse() {
        var book = CostLimitTests.book(spent: [(Self.now, 5)])
        book.clear(now: Self.now)
        #expect(!book.hasCounted && sum(book) == CostSum())
        #expect(book.limits(for: .claude).month == 100_000_000)
    }

    @Test func itIsAddedUpByWhatItWasFor() {
        var book = CostBook.empty
        for (what, cost, model) in [(CostFeature.questions, 3_400_000, "claude-sonnet-5-5"), (.collections, 1_200_000, "claude-opus-5-6"), (.webSearch, 600_000, "claude-sonnet-5-5")] {
            book.record(CostUse(at: Self.now, day: CostDay(Self.now, calendar: Self.calendar), what: what, kind: .claude, model: model, tokensIn: 1, tokensOut: 1, cost: cost),
                        keyMark: nil, deviceName: "")
        }
        let today = CostDay(Self.now, calendar: Self.calendar)
        let lines = book.byFeature(.claude, from: today, before: today.adding(1)).map { "\($0.of.name) \(CostWords.sum($0.sum))" }
        #expect(lines == ["Questions $3.40", "Collections $1.20", "Web searches $0.60"])
        #expect(book.byModel(.claude, from: today, before: today.adding(1)).map(\.of) == ["claude-sonnet-5-5", "claude-opus-5-6"])
        #expect(sum(book, .openAI) == CostSum(), "One key's use isn't another's")
    }

    @Test func aCheaperModelIsSuggestedOnlyWhenItWouldClearlyHelp() throws {
        let book = CostLimitTests.book(spent: [(Self.now, 4)])
        let line = try #require(CostWords.cheaper(.claude, book: book, offered: ["claude-sonnet-5-5", "claude-haiku-5-5"], now: Self.now, calendar: Self.calendar))
        #expect(line.contains("Questions: $4 this month") && line.contains("Haiku"))
        #expect(CostWords.cheaper(.claude, book: book, offered: ["claude-sonnet-5-5"], now: Self.now, calendar: Self.calendar) == nil, "Not one the key can't use")
        let little = CostLimitTests.book(spent: [(Self.now, 0.5)])
        #expect(CostWords.cheaper(.claude, book: little, offered: ["claude-haiku-5-5"], now: Self.now, calendar: Self.calendar) == nil)
    }

    // MARK: Two devices

    private func twoDevices() throws -> (phone: Vault, iPad: Vault) {
        var phone = Vault(), iPad = Vault()
        phone.costs = CostLimitTests.book()
        CostLimitTests.spend(2, at: Self.now, in: &phone.costs, on: "Sam's iPhone")
        CostLimitTests.spend(3, at: Self.now, in: &iPad.costs, on: "Sam's iPad")
        return (phone, iPad)
    }

    /// Each sends its part, and takes in the other's joined to its own, as a sync does.
    private func sync(_ one: inout Vault, from other: Vault, base: Vault?) throws {
        let mine = JSONValue(data: try one.ownDeviceRecords()[.costs]), theirs = JSONValue(data: try other.ownDeviceRecords()[.costs])
        var combine = OwnDeviceCombine(mineWins: true, joining: base == nil)
        let both = combine.combine(base: JSONValue(data: try base?.ownDeviceRecords()[.costs]), mine: mine, theirs: theirs)
        try one.applyOwnDeviceRecords([.costs: try #require(both?.data)])
    }

    @Test func twoDevicesAddUpAndNothingCountsTwice() throws {
        var (phone, iPad) = try twoDevices()
        try sync(&phone, from: iPad, base: nil)
        try sync(&iPad, from: phone, base: nil)
        #expect(sum(phone.costs).cost == 5_000_000 && sum(iPad.costs).cost == 5_000_000)
        #expect(iPad.costs.limits(for: .claude).month == 100_000_000, "The limit goes with them")
        // Again, with nothing new: still the same.
        let base = phone
        try sync(&phone, from: iPad, base: base)
        try sync(&iPad, from: phone, base: base)
        #expect(sum(phone.costs).cost == 5_000_000 && sum(iPad.costs).cost == 5_000_000)
        // Both used at once, each counted once.
        CostLimitTests.spend(1, at: Self.now, in: &phone.costs, on: "Sam's iPhone")
        CostLimitTests.spend(1, at: Self.now, in: &iPad.costs, on: "Sam's iPad")
        try sync(&phone, from: iPad, base: base)
        try sync(&iPad, from: phone, base: base)
        #expect(sum(phone.costs).cost == 7_000_000 && sum(iPad.costs).cost == 7_000_000)
        // Single uses stay where they were made.
        #expect(phone.costs.uses.count == 2 && iPad.costs.uses.count == 2)
        #expect(CostWords.devices(phone.costs.counted(for: .claude)) == ["Counted: Sam's iPhone (this one), Sam's iPad."])
    }

    @Test func anotherKeyIsAnotherBill() throws {
        var (phone, iPad) = try twoDevices()
        let use = CostUse(at: Self.now, day: CostDay(Self.now, calendar: Self.calendar), what: .questions, kind: .claude, model: "claude-sonnet-5-5", tokensIn: 1, tokensOut: 1, cost: 1)
        iPad.costs.record(use, keyMark: "11223344", deviceName: "Sam's iPad")
        try sync(&phone, from: iPad, base: nil)
        #expect(sum(phone.costs).cost == 2_000_000)
        #expect(CostWords.devices(phone.costs.counted(for: .claude)) == ["Counted on this device only.", "Sam's iPad uses another key, so it isn't counted."])
    }

    @Test func clearReachesTheOtherDevice() throws {
        var (phone, iPad) = try twoDevices()
        try sync(&phone, from: iPad, base: nil)
        try sync(&iPad, from: phone, base: nil)
        let base = phone
        phone.costs.clear(now: Self.now.addingTimeInterval(60))
        try sync(&iPad, from: phone, base: base)
        #expect(!iPad.costs.hasCounted && iPad.costs.uses.isEmpty)
        // What it uses after that counts again.
        CostLimitTests.spend(1, at: Self.now.addingTimeInterval(120), in: &iPad.costs, on: "Sam's iPad")
        let cleared = phone
        try sync(&phone, from: iPad, base: cleared)
        #expect(sum(phone.costs).cost == 1_000_000)
    }

    @Test func aCopyPutOnANewPhoneIsNotThatPhone() throws {
        let (phone, _) = try twoDevices()
        let copy = phone.forAnotherDevice()
        #expect(copy.costs.device == nil && copy.costs.uses.isEmpty)
        var new = Vault().restoring(copy)
        CostLimitTests.spend(1, at: Self.now, in: &new.costs, on: "Sam's new iPhone")
        #expect(new.costs.devices.count == 2, "The new phone writes under a name of its own")
        // Put back on the phone it came from, nothing is counted again.
        #expect(phone.restoring(copy).costs == phone.costs)
    }

    // MARK: An answer's own cost

    @Test func anAnswerKeepsWhatItCost() throws {
        var kept = KeptExchange(question: "A name for a goldfish?", reply: "Biscuit")
        #expect(kept.spent == CostSum() && kept.cost == nil)
        kept.spent = CostSum(uses: 1, cost: 12_345)
        let back = try JSONDecoder().decode(KeptExchange.self, from: JSONEncoder().encode(kept))
        #expect(back.spent.cost == 12_345)
        #expect(CostWords.answer(back.spent) == "This cost $0.01, from what the answer said it used.")
        #expect(CostWords.answer(CostSum()) == nil)
        #expect(CostWords.answer(CostSum(uses: 1, unpriced: 1))?.contains("isn't known") == true)
    }

    /// No notification, widget, Siri answer or Board has an amount: nothing that draws one names what is kept.
    @Test func nothingOutsideInglenookNamesIt() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "ShareExtension", "Sources/InglenookCore/Briefing"])
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared"]).filter { $0.path.contains("Board") || $0.path.contains("Scheduler") || $0.path.contains("Nudges") }
        #expect(files.count > 10)
        for file in files {
            for word in ["CostBook", "CostWords", "CostStanding", ".costs"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
        // Nor is any brain told of it.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Skills", "Sources/InglenookCore/Connector", "Shared/Brain"]) {
            for word in ["CostBook", "CostWords", ".costs"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
    }
}
