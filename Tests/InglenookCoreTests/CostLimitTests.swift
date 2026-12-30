import Foundation
import Testing
@testable import InglenookCore

/// The month's amount shared over its days, the forecast, and what happens at a limit. Everything is invented (rule 7).
@Suite("Limits by cost")
struct CostLimitTests {
    static let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    static let dollar = 1_000_000

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, calendar: Calendar = CostLimitTests.london) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// A book with $100 for Claude, and these dollars spent on these days.
    static func book(_ limits: CostLimits = CostLimits(month: 100 * CostLimitTests.dollar), spent: [(Date, Double)] = [],
                     calendar: Calendar = CostLimitTests.london) -> CostBook {
        var book = CostBook.empty
        book.setLimits(limits, for: .claude)
        for (when, dollars) in spent { spend(dollars, at: when, in: &book, calendar: calendar) }
        return book
    }

    static func spend(_ dollars: Double, at when: Date, in book: inout CostBook, calendar: Calendar = CostLimitTests.london, on: String = "Sam's iPhone") {
        let use = CostUse(at: when, day: CostDay(when, calendar: calendar), what: .questions, kind: .claude, model: "claude-sonnet-5-5", tokensIn: 1, tokensOut: 1,
                          cost: Int((dollars * Double(dollar)).rounded()))
        book.record(use, keyMark: "aabbccdd", deviceName: on)
    }

    static let guess = CostEstimate.question(characters: 40)
    static let claude = BrainSettings(kind: .claude)

    private func stop(_ book: CostBook, _ now: Date, job: CostJob = CostJob(CostLimitTests.claude, guess: CostLimitTests.guess), asker: CostAsker = .owner) -> CostStop? {
        CostGate.stop(job, book: book, asker: asker, now: now, calendar: Self.london)
    }

    // MARK: Days and months

    @Test func daysAreCountedRight() {
        #expect(CostDay(year: 1970, month: 1, day: 1).number == 0)
        #expect(CostDay(year: 2026, month: 12, day: 30).adding(3).key == "2027-01-02")
        #expect(CostDay(year: 2028, month: 2, day: 28).adding(1).key == "2028-02-29")
        #expect(CostDay(key: "2026-02-29") == nil && CostDay(key: "2026-1-1")?.key == "2026-01-01")
        for number in stride(from: -40_000, through: 40_000, by: 97) {
            #expect(CostDay(key: CostDay(number: number).key)?.number == number)
        }
        #expect(CostDay(year: 2027, month: 1, day: 19).words == "19 January")
    }

    @Test(arguments: [(2027, 1, 31, 1, 31), (2027, 2, 15, 1, 28), (2028, 2, 15, 1, 29), (2027, 4, 30, 1, 30), (2027, 3, 14, 15, 28), (2027, 3, 15, 15, 31)])
    func eachMonthIsItsOwnLength(year: Int, month: Int, day: Int, startDay: Int, length: Int) {
        let holding = CostMonth(holding: CostDay(year: year, month: month, day: day), startDay: startDay)
        #expect(holding.length == length)
    }

    @Test func aMonthWithoutTheStartDayStartsOnItsLast() {
        let february = CostMonth(holding: CostDay(year: 2027, month: 2, day: 28), startDay: 31)
        #expect(february.first.key == "2027-02-28" && february.next.key == "2027-03-31")
        let january = CostMonth(holding: CostDay(year: 2027, month: 2, day: 27), startDay: 31)
        #expect(january.first.key == "2027-01-31" && january.next.key == "2027-02-28")
        // Over the end of a year.
        #expect(CostMonth(holding: CostDay(year: 2027, month: 1, day: 3), startDay: 20).first.key == "2026-12-20")
    }

    // MARK: Today's share

    @Test func theShareIsWhatIsLeftOverTheDaysLeft() {
        let first = Self.book().standing(.claude, now: Self.at(2027, 1, 1), calendar: Self.london)
        #expect(first.share == 100 * Self.dollar / 31)
        // A quiet day leaves a little more, and a busy one a little less.
        let quiet = Self.book(spent: [(Self.at(2027, 1, 1), 1)]).standing(.claude, now: Self.at(2027, 1, 2), calendar: Self.london)
        #expect(quiet.share == 99 * Self.dollar / 30)
        let busy = Self.book(spent: [(Self.at(2027, 1, 1), 40)]).standing(.claude, now: Self.at(2027, 1, 2), calendar: Self.london)
        #expect(busy.share == 2 * Self.dollar)
        // The last day has all that is left.
        let last = Self.book(spent: [(Self.at(2027, 1, 5), 90)]).standing(.claude, now: Self.at(2027, 1, 31), calendar: Self.london)
        #expect(last.share == 10 * Self.dollar)
    }

    @Test func theShareDoesNotMoveWhileItIsUsed() {
        var book = Self.book()
        let morning = book.standing(.claude, now: Self.at(2027, 1, 10, 8), calendar: Self.london).share
        Self.spend(2, at: Self.at(2027, 1, 10, 9), in: &book)
        Self.spend(5, at: Self.at(2027, 1, 10, 10), in: &book)
        #expect(book.standing(.claude, now: Self.at(2027, 1, 10, 22), calendar: Self.london).share == morning)
    }

    @Test func whatIsLeftOverGoesWithTheMonth() {
        let book = Self.book(CostLimits(month: 100 * Self.dollar, startDay: 15), spent: [(Self.at(2027, 1, 14), 99)])
        #expect(book.standing(.claude, now: Self.at(2027, 1, 14), calendar: Self.london).spent.cost == 99 * Self.dollar)
        let next = book.standing(.claude, now: Self.at(2027, 1, 15), calendar: Self.london)
        #expect(next.spent.cost == 0 && next.share == 100 * Self.dollar / 31)
    }

    /// The clocks go forward on 28 March 2027 and back on 31 October: a day is still a day.
    @Test func aClockChangeIsStillOneDay() {
        let spring = Self.book().standing(.claude, now: Self.at(2027, 3, 28, 0), calendar: Self.london)
        #expect(spring.month.length == 31 && spring.month.left(from: spring.today) == 4 && spring.today.key == "2027-03-28")
        let late = Self.book().standing(.claude, now: Self.at(2027, 10, 31, 23), calendar: Self.london)
        #expect(late.today.key == "2027-10-31" && late.share == 100 * Self.dollar)
    }

    /// Something counted in London and looked at in New York is counted once, on the day it was.
    @Test func movingTimeZoneCountsNothingTwice() {
        var newYork = Self.london
        newYork.timeZone = TimeZone(identifier: "America/New_York")!
        let early = Self.at(2027, 1, 10, 2)
        let book = Self.book(spent: [(early, 3)])
        // It is still the 9th in New York: what was used on the 10th in London is in the month, and not in today.
        let there = book.standing(.claude, now: early.addingTimeInterval(60), calendar: newYork)
        #expect(there.today.key == "2027-01-09" && there.spentToday.cost == 0)
        let later = book.standing(.claude, now: Self.at(2027, 1, 10, 20), calendar: newYork)
        #expect(later.today.key == "2027-01-10" && later.spentToday.cost == 3 * Self.dollar && later.spent.cost == 3 * Self.dollar)
    }

    // MARK: The forecast

    @Test func aFewDaysAreNotEnoughToSay() {
        let book = Self.book(spent: [(Self.at(2027, 1, 4), 5)])
        #expect(book.standing(.claude, now: Self.at(2027, 1, 5), calendar: Self.london).forecast == .notYet)
        #expect(Self.book().standing(.claude, now: Self.at(2027, 1, 20), calendar: Self.london).forecast == .notYet)
        #expect(CostWords.forecast(.notYet, amount: 100 * Self.dollar).hasPrefix("Not enough days yet to say"))
    }

    @Test func itSaysWhenTheMonthRunsOut() {
        // $6 a day for seven days: $58 left after the 8th's nothing, which is nine days and a bit more.
        var book = Self.book(spent: (1...7).map { (Self.at(2027, 1, $0), 6.0) })
        let now = Self.at(2027, 1, 8)
        #expect(book.standing(.claude, now: now, calendar: Self.london).forecast == .runsOut(CostDay(year: 2027, month: 1, day: 18)))
        #expect(CostWords.forecast(.runsOut(CostDay(year: 2027, month: 1, day: 18)), amount: 100 * Self.dollar) == "At this rate, the month's $100 runs out on 18 January.")
        // A dear day counts as soon as it is dearer than the rest.
        Self.spend(30, at: now, in: &book)
        guard case .runsOut(let sooner) = book.standing(.claude, now: now, calendar: Self.london).forecast else { return #expect(Bool(false), "It should run out") }
        #expect(sooner < CostDay(year: 2027, month: 1, day: 18))
    }

    @Test func aQuietMonthLasts() {
        let book = Self.book(spent: (1...7).map { (Self.at(2027, 1, $0), 1.0) })
        #expect(book.standing(.claude, now: Self.at(2027, 1, 8), calendar: Self.london).forecast == .lasts)
        // A week of nothing, too.
        #expect(book.standing(.claude, now: Self.at(2027, 1, 25), calendar: Self.london).forecast == .lasts)
        #expect(CostWords.forecast(.lasts, amount: 100 * Self.dollar) == "At this rate, you'd still finish the month under $100.")
    }

    // MARK: At a limit

    @Test func nothingIsAskedUntilThereIsAnAmount() {
        let book = Self.book(CostLimits(), spent: [(Self.at(2027, 1, 10), 500)])
        #expect(stop(book, Self.at(2027, 1, 10)) == nil)
        #expect(CostLimits().questionLimit == nil && CostLimits().conversationLimit == nil)
    }

    @Test func atTodaysShareItAsksAndCarryOnLastsTheDay() throws {
        let now = Self.at(2027, 1, 1)
        var book = Self.book(spent: [(now, 3.3)])
        let asked = try #require(stop(book, now))
        #expect(asked == .today(share: 3_225_806, amount: 100 * Self.dollar, forecast: .notYet))
        #expect(CostWords.title(asked) == "You've used today's $3.23. Carry on?")
        #expect(CostGate.choices(asked, onDevice: true) == [.once, .forToday, .onDevice, .notNow])
        #expect(!CostGate.choices(asked, onDevice: false).contains(.onDevice))
        book.carryOn(.claude, now: now, calendar: Self.london)
        #expect(stop(book, now) == nil)
        // Tomorrow it asks again.
        Self.spend(10, at: Self.at(2027, 1, 2), in: &book)
        #expect(stop(book, Self.at(2027, 1, 2)) != nil)
    }

    @Test func theMonthsAmountStopsWhateverWasAgreedForToday() throws {
        let now = Self.at(2027, 1, 20)
        var book = Self.book(spent: [(Self.at(2027, 1, 3), 100)])
        book.carryOn(.claude, now: now, calendar: Self.london)
        let asked = try #require(stop(book, now))
        #expect(asked == .month(amount: 100 * Self.dollar, next: CostDay(year: 2027, month: 2, day: 1)))
        #expect(CostGate.choices(asked, onDevice: true) == [.raise, .once, .onDevice, .notNow])
        #expect(CostWords.detail(asked) == "It starts again on 1 February.")
        book.setLimits(CostLimits(month: 150 * Self.dollar), for: .claude)
        #expect(stop(book, now) == nil)
    }

    @Test func aLongConversationSaysSoOnceAndThenLater() throws {
        let now = Self.at(2027, 1, 5), book = Self.book()
        var job = CostJob(Self.claude, guess: Self.guess, conversation: 1_500_000)
        let asked = try #require(stop(book, now, job: job))
        #expect(CostWords.title(asked) == "This conversation has used $1.50.")
        #expect(CostGate.choices(asked, onDevice: true) == [.newConversation, .thisConversation])
        job.conversationAgreed = CostGate.agreed(after: job.conversation)
        #expect(stop(book, now, job: job) == nil)
        job.conversation = 3_100_000
        #expect(stop(book, now, job: job) != nil)
    }

    @Test func aBigJobSaysRoughlyHowMuchFirst() throws {
        let book = Self.book(), now = Self.at(2027, 1, 5)
        let job = CostJob(Self.claude, guess: CostEstimate.collection(things: 60, upTo: WebSearch.mostInAnAnswer))
        guard case .costly(let least, let most) = try #require(stop(book, now, job: job)) else { return #expect(Bool(false), "It should say what it costs") }
        #expect(least < most)
        #expect(CostWords.title(.costly(least: 400_000, most: 1_200_000)) == "This will probably cost $0.40 to $1.20. Go ahead?")
        // An ordinary question never does.
        #expect(stop(book, now) == nil)
        // Nor when the person switched that off.
        #expect(stop(Self.book(CostLimits(month: 100 * Self.dollar, question: .off)), now, job: job) == nil)
    }

    @Test func whatNobodyTappedForNeverGoesPast() throws {
        let now = Self.at(2027, 1, 1)
        var book = Self.book(spent: [(now, 3.22)])
        // Under the share, but it wouldn't fit in what is left.
        let skill = CostJob(Self.claude, guess: CostEstimate.question(characters: 2_000), byItself: true)
        #expect(stop(book, now) == nil)
        let waits = try #require(stop(book, now, job: skill))
        #expect(!CostWords.waiting(waits).contains("$"))
        // Carry on for today is for what the person asks, not for this.
        book.carryOn(.claude, now: now, calendar: Self.london)
        #expect(stop(book, now, job: skill) != nil)
    }

    @Test func aModelWithNoPriceIsAskedAbout() throws {
        let now = Self.at(2027, 1, 5), settings = BrainSettings(kind: .claude, model: "claude-someday-9")
        var book = Self.book()
        let asked = try #require(stop(book, now, job: CostJob(settings, guess: Self.guess)))
        #expect(asked == .noPrice(model: "claude-someday-9"))
        #expect(CostGate.choices(asked, onDevice: false).first == .givePrice)
        book.setPrice(TypedPrice(input: Self.dollar, output: 2 * Self.dollar), for: "claude-someday-9", kind: .claude)
        #expect(stop(book, now, job: CostJob(settings, guess: Self.guess)) == nil)
    }

    @Test func brainsThatCostNothingAreNeverStopped() {
        let book = Self.book(spent: [(Self.at(2027, 1, 1), 100)])
        for kind in [BrainKind.onDevice, .privateCloud, .ollama] {
            #expect(stop(book, Self.at(2027, 1, 1), job: CostJob(BrainSettings(kind: kind), guess: Self.guess)) == nil)
        }
    }

    @Test func theQuietLineComesOnce() {
        let now = Self.at(2027, 1, 1)
        var book = Self.book(spent: [(now, 2)])
        let early = book.warnOnce(.claude, now: now, calendar: Self.london)
        #expect(!early)
        Self.spend(0.7, at: now, in: &book)
        let first = book.warnOnce(.claude, now: now, calendar: Self.london), again = book.warnOnce(.claude, now: now, calendar: Self.london)
        #expect(first && !again)
        #expect(CostWords.mostUsed(book.standing(.claude, now: now, calendar: Self.london)) == "You've used $2.70 of today's $3.23.")
    }

    // MARK: Who may go over

    static let stops: [CostStop] = [
        .month(amount: 100_000_000, next: CostDay(year: 2027, month: 2, day: 1)), .today(share: 3_200_000, amount: 100_000_000, forecast: .lasts),
        .conversation(used: 1_500_000), .costly(least: 400_000, most: 1_200_000), .noPrice(model: "claude-someday-9")
    ]

    @Test(arguments: stops)
    func aChildIsNeverOfferedMoney(stop: CostStop) {
        let words = [CostWords.title(stop, asker: .child), CostWords.detail(stop, asker: .child), CostWords.spoken(stop, asker: .child), CostWords.waiting(stop, asker: .child)]
        for said in words {
            #expect(!said.contains { $0 == "$" || $0.isNumber }, "\(said)")
            #expect(!["cost", "cent", "spend", "price", "money", "dollar", "raise"].contains { said.lowercased().contains($0) }, "\(said)")
        }
        let over: Set<CostChoice> = [.once, .forToday, .raise, .givePrice, .thisConversation, .askOwner]
        #expect(over.isDisjoint(with: CostGate.choices(stop, asker: .child, onDevice: true)))
        #expect(CostGate.choices(stop, asker: .child, onDevice: true).contains(.onDevice))
    }

    @Test func aChildsDeviceIsAChilds() throws {
        var vault = Vault()
        #expect(vault.costAsker == .owner)
        let percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.profiles.owner = percy.id
        #expect(vault.costAsker == .child)
        // What an adult agreed for the day doesn't let a child carry on.
        let now = Self.at(2027, 1, 1)
        var book = Self.book(spent: [(now, 50)])
        book.carryOn(.claude, now: now, calendar: Self.london)
        #expect(stop(book, now) == nil && stop(book, now, asker: .child) != nil)
    }

    @Test func anotherAdultGoesByWhatTheOwnerAllows() {
        // A quarter of $3.22 is about 80 cents, so a dollar is past theirs and not past the owner's.
        let now = Self.at(2027, 1, 1), book = Self.book(spent: [(now, 1)])
        #expect(self.stop(book, now) == nil && self.stop(book, now, asker: .adult(part: 25, goingOver: .askMe)) != nil)
        let stop = Self.stops[1]
        #expect(CostGate.choices(stop, asker: .adult(part: 25, goingOver: .yes), onDevice: true) == [.once, .onDevice, .notNow])
        #expect(CostGate.choices(stop, asker: .adult(part: 25, goingOver: .askMe), onDevice: false) == [.askOwner, .notNow])
        #expect(CostGate.choices(stop, asker: .adult(part: 25, goingOver: .no), onDevice: false) == [.notNow])
    }

    // MARK: By voice

    @Test(arguments: [("Yes, carry on", CostChoice.forToday), ("yes", .forToday), ("OK, go ahead", .forToday), ("just this one", .once), ("No, not now", .notNow),
                      ("no thanks", .notNow), ("use the AI on this phone", .onDevice)])
    func aSpokenAnswerIsHeard(said: String, choice: CostChoice) {
        #expect(CostGate.choice(said: said, to: Self.stops[1], choices: CostGate.choices(Self.stops[1], onDevice: true)) == choice)
    }

    @Test(arguments: ["please add milk to the list", "ok what's on tomorrow", "yes and book the vet", "how much is a Lego set", ""])
    func anotherQuestionIsNotAYes(said: String) {
        #expect(CostGate.choice(said: said, to: Self.stops[1], choices: CostGate.choices(Self.stops[1], onDevice: true)) == nil)
    }

    @Test func aYesNeverRaisesAnything() {
        #expect(CostGate.choice(said: "yes, carry on", to: Self.stops[0], choices: CostGate.choices(Self.stops[0], onDevice: true)) == .once)
        #expect(CostGate.choice(said: "yes, carry on", to: Self.stops[2], choices: CostGate.choices(Self.stops[2], onDevice: true)) == .thisConversation)
        #expect(CostGate.choice(said: "start a new one", to: Self.stops[2], choices: CostGate.choices(Self.stops[2], onDevice: true)) == .newConversation)
        #expect(CostGate.choice(said: "yes", to: Self.stops[1], choices: CostGate.choices(Self.stops[1], asker: .child, onDevice: false)) == nil)
    }

    // MARK: Amounts

    @Test func amountsReadAsAPersonWritesThem() {
        #expect(CostWords.dollars(3_200_000) == "$3.20" && CostWords.dollars(100_000_000) == "$100" && CostWords.dollars(1_234_500_000) == "$1,234.50")
        #expect(CostWords.dollars(9_000) == "under 1 cent" && CostWords.dollars(0) == "$0" && CostWords.dollars(1_996_000) == "$2")
        #expect(CostWords.price(0.125) == "$0.125" && CostWords.price(2.5) == "$2.50" && CostWords.price(4) == "$4")
        #expect(CostLimits.amount(typed: "$75") == 75_000_000 && CostLimits.amount(typed: " 7.50 ") == 7_500_000 && CostLimits.amount(typed: ".5") == 500_000)
        for wrong in ["", "0", "-5", "lots", "1e9", "99999999", "."] { #expect(CostLimits.amount(typed: wrong) == nil, "\(wrong)") }
    }

    @Test func theSmallerLimitsComeFromTheMonths() {
        #expect(CostLimits(month: 100 * Self.dollar).questionLimit == 250_000 && CostLimits(month: 100 * Self.dollar).conversationLimit == 1_500_000)
        #expect(CostLimits(month: 20 * Self.dollar).questionLimit == 50_000 && CostLimits(month: 20 * Self.dollar).conversationLimit == 300_000)
        #expect(CostLimits(month: Self.dollar).questionLimit == 20_000)
        #expect(CostLimits(month: 20 * Self.dollar, question: .amount(Self.dollar)).questionLimit == Self.dollar)
        #expect(CostLimits(month: 20 * Self.dollar, conversation: .off).conversationLimit == nil)
    }

    // MARK: Web search

    @Test func theOldCountsStandInUntilThereIsAnAmount() {
        var vault = Vault()
        vault.webSearch = WebSearchSettings(perQuestion: 2, perDay: 5, agreedAt: Self.at(2027, 1, 1))
        vault.webSearch.count(5, on: Self.at(2027, 1, 1), calendar: Self.london)
        #expect(vault.searchLimits.left(on: Self.at(2027, 1, 1), calendar: Self.london) == 0)
        vault.costs.setLimits(CostLimits(month: 20 * Self.dollar), for: .claude)
        #expect(vault.searchLimits.allowance(on: Self.at(2027, 1, 1), calendar: Self.london) == WebSearch.mostInAnAnswer)
        // The old choice is still there if the amount is taken off.
        vault.costs.setLimits(CostLimits(), for: .claude)
        #expect(vault.searchLimits.perQuestion == 2 && vault.searchLimits.perDay == 5)
    }

    @Test func noAnswerRunsMoreThanTheHardStop() {
        let wide = WebSearchSettings(perQuestion: 10, perDay: 200)
        #expect(wide.allowance(on: Self.at(2027, 1, 1), calendar: Self.london) == WebSearch.mostInAnAnswer)
    }
}
