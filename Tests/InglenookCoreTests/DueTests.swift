import Foundation
import Testing
@testable import InglenookCore

/// Renewals, subscriptions, library loans and lending, decided over plain values. Every date,
/// name and price here is invented.
@Suite("Due and lent")
struct DueTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 15 Mar 2027, 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_805_112_000)

    static func day(_ days: Int) -> Date { now.addingTimeInterval(Double(days) * 86_400) }

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
    }

    static func item(_ id: String, _ title: String, _ kind: DueKind, in days: Int? = nil, since: Int? = nil,
                     lead: Int? = nil, price: Price? = nil, service: String? = nil, count: Int? = nil) -> DueItem {
        DueItem(id: id, title: title, due: days.map(day), since: since.map(day),
                extras: DueExtras(kind: kind, leadDays: lead, price: price, service: service, count: count))
    }

    func lines(_ items: [DueItem]) -> [DueLine] { DueRules.comingUp(items, now: Self.now, calendar: Self.utc) }

    // MARK: When something shows

    @Test func anItemShowsFromItsKindsLeadTime() {
        let shown = lines([
            Self.item("mot", "MOT", .mot, in: 30), Self.item("mot-far", "Other car's MOT", .mot, in: 31),
            Self.item("passport", "Sam's passport", .passport, in: 90), Self.item("books", "Library books", .library, in: 3)
        ])
        #expect(shown.map(\.id) == ["mot", "passport"])
    }

    @Test func thePersonsOwnLeadTimeWins() {
        #expect(lines([Self.item("books", "Library books", .library, in: 5, lead: 7)]).map(\.id) == ["books"])
        #expect(lines([Self.item("mot", "MOT", .mot, in: 20, lead: 7)]).isEmpty)
    }

    @Test func soonestComesFirst() {
        let shown = lines([
            Self.item("c", "Insurance", .insurance, in: 9), Self.item("a", "Library books", .library, in: 0),
            Self.item("b", "Film trial", .trial, in: 1)
        ])
        #expect(shown.map(\.id) == ["a", "b", "c"])
    }

    @Test func aPassedDateStaysUntilItIsTickedOff() {
        let shown = lines([Self.item("books", "Library books", .library, in: -3)])
        #expect(shown.map(\.text) == ["Library books: due back 3 days ago"])
        #expect(shown.first?.days == -3)
    }

    // MARK: Wording

    @Test func eachKindHasItsOwnWords() {
        #expect(lines([Self.item("1", "MOT", .mot, in: 23)]).first?.text == "MOT runs out in 23 days")
        #expect(lines([Self.item("2", "Film trial", .trial, in: 1)]).first?.text == "Film trial ends tomorrow")
        #expect(lines([Self.item("3", "Music", .subscription, in: 0)]).first?.text == "Music renews today")
        #expect(lines([Self.item("4", "Library books", .library, in: 2)]).first?.text == "Library books: due back in 2 days")
        #expect(lines([Self.item("5", "Travel cot from Priya", .borrowed, in: -1)]).first?.text == "Travel cot from Priya: due back yesterday")
    }

    @Test func aTrialSaysWhatItWillCost() {
        let trial = Self.item("t", "Film trial", .trial, in: 2, price: Price(pence: 999, period: .monthly))
        #expect(lines([trial]).first?.detail == "£9.99 a month after that.")
    }

    @Test func aLoanSaysHowManyThings() {
        #expect(lines([Self.item("b", "Library books", .library, in: 1, count: 6)]).first?.detail == "6 things.")
        #expect(lines([Self.item("b", "Library book", .library, in: 1, count: 1)]).first?.detail == nil)
    }

    // MARK: The MOT

    /// gov.uk: "If your MOT runs out on 15 May, the earliest you can get an MOT to keep the same
    /// renewal date for next year is 16 April."
    @Test func theEarliestMOTMatchesGovUK() throws {
        let earliest = try #require(DueRules.motEarliest(runsOut: Self.date(2027, 5, 15), calendar: Self.utc))
        #expect(Self.utc.component(.year, from: earliest) == 2027)
        #expect(Self.utc.component(.month, from: earliest) == 4)
        #expect(Self.utc.component(.day, from: earliest) == 16)
    }

    /// gov.uk's other example: due on 5 October, earliest 6 September.
    @Test func theEarliestMOTMatchesGovUKsSecondExample() throws {
        let earliest = try #require(DueRules.motEarliest(runsOut: Self.date(2020, 10, 5), calendar: Self.utc))
        #expect(Self.utc.component(.month, from: earliest) == 9)
        #expect(Self.utc.component(.day, from: earliest) == 6)
    }

    @Test func anMOTsLineSaysWhenATestKeepsTheDate() {
        let mot = DueItem(id: "mot", title: "MOT", due: Self.date(2027, 4, 10), extras: DueExtras(kind: .mot))
        #expect(lines([mot]).first?.detail == "A test from 11 March keeps the same date for next year.")
    }

    // MARK: Lent and borrowed

    @Test func somethingLentWithNoDateIsMentionedAfterFourWeeks() {
        let shown = lines([
            Self.item("drill", "Drill, lent to Tom", .lent, since: -36), Self.item("book", "Cookbook, lent to Priya", .lent, since: -20),
            Self.item("ladder", "Ladder from next door", .borrowed, since: -70)
        ])
        #expect(shown.map(\.text) == ["Ladder from next door: here for 10 weeks", "Drill, lent to Tom: gone for 5 weeks"])
        #expect(shown.allSatisfy { $0.days == nil })
    }

    @Test func datedThingsComeBeforeWhatIsLent() {
        let shown = lines([Self.item("drill", "Drill, lent to Tom", .lent, since: -36), Self.item("mot", "MOT", .mot, in: 20)])
        #expect(shown.map(\.id) == ["mot", "drill"])
    }

    // MARK: Waiting on someone

    @Test func somethingWaitedForIsMentionedAfterThreeDays() {
        let shown = lines([
            Self.item("quote", "Plumber's quote", .waiting, since: -6), Self.item("form", "Reply from school", .waiting, since: -2),
            Self.item("drill", "Drill, lent to Tom", .lent, since: -36)
        ])
        #expect(shown.map(\.text) == ["Plumber's quote: waiting 6 days", "Drill, lent to Tom: gone for 5 weeks"])
    }

    @Test func aDateOnSomethingWaitedForIsTheDayToChase() {
        #expect(lines([Self.item("quote", "Plumber's quote", .waiting, in: 0)]).first?.text == "Plumber's quote: chase today")
        #expect(lines([Self.item("quote", "Plumber's quote", .waiting, in: -2)]).first?.text == "Plumber's quote: meant to chase 2 days ago")
        #expect(lines([Self.item("quote", "Plumber's quote", .waiting, in: 1)]).isEmpty)
        #expect(DueKind.waiting.list == .waiting)
        #expect(DueList.named("waiting on") == .waiting)
    }

    // MARK: The briefing line

    @Test func countsOnlyNeverSaysWhat() {
        let shown = lines([Self.item("mot", "MOT", .mot, in: 3), Self.item("books", "Library books", .library, in: 1)])
        #expect(DueRules.briefingLine(shown, level: .summary) == "2 things due this week")
        #expect(DueRules.briefingLine(shown, level: .details) == "Library books: due back tomorrow, and 1 more due this week")
        #expect(DueRules.briefingLine(shown, level: .off) == nil)
    }

    @Test func nothingThisWeekSaysNothing() {
        let far = lines([Self.item("passport", "Sam's passport", .passport, in: 60), Self.item("drill", "Drill, lent to Tom", .lent, since: -36)])
        #expect(far.count == 2)
        #expect(DueRules.briefingLine(far, level: .details) == nil)
    }

    // MARK: Lists and extras

    @Test func eachKindHasItsList() {
        #expect(DueKind.mot.list == .renewals)
        #expect(DueKind.trial.list == .renewals)
        #expect(DueKind.library.list == .library)
        #expect(DueKind.borrowed.list == .lending)
        #expect(DueList.named(" library ") == .library)
        #expect(DueList.named("Shopping") == nil)
        #expect(DueList.lending.assumedKind == .lent)
    }

    @Test func extrasSurviveTheVaultAndANewerKindStillShows() throws {
        let extras = DueExtras(kind: .subscription, leadDays: 7, price: Price(pence: 1099, period: .monthly), service: "Tunes", group: .music, count: nil)
        #expect(try JSONDecoder().decode(DueExtras.self, from: JSONEncoder().encode(extras)) == extras)
        let newer = try JSONDecoder().decode(DueExtras.self, from: Data(#"{"kind":"warranty","leadDays":10}"#.utf8))
        #expect(newer.kind == .renewal)
        #expect(newer.leadDays == 10)
    }

    // MARK: From Reminders, and back

    static func reminder(_ id: String, _ title: String, list: String, done: Bool = false) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: day(3), listID: "l-" + list, listTitle: list, isDone: done)
    }

    @Test func remindersInTheFourListsBecomeItemsWithTheirNotes() {
        let items = DueRules.items(in: [
            Self.reminder("mot", "MOT", list: "Renewals and subscriptions"), Self.reminder("books", "Library books", list: "Library"),
            Self.reminder("drill", "Drill, lent to Tom", list: "Lent and borrowed"), Self.reminder("quote", "Plumber's quote", list: "Waiting on"),
            Self.reminder("milk", "Buy milk", list: "Shopping"), Self.reminder("old", "Old loan", list: "Library", done: true)
        ], extras: ["mot": DueExtras(kind: .mot)], created: ["drill": Self.day(-36)])
        #expect(items.map(\.id) == ["mot", "books", "drill", "quote"])
        #expect(items.map(\.kind) == [.mot, .library, .lent, .waiting])
        #expect(items.first { $0.id == "drill" }?.since == Self.day(-36))
    }

    @Test func aNewItemRepeatsAsOftenAsItComesRound() {
        #expect(DueRules.repeats(for: DueExtras(kind: .mot)) == .yearly)
        #expect(DueRules.repeats(for: DueExtras(kind: .insurance)) == .yearly)
        #expect(DueRules.repeats(for: DueExtras(kind: .subscription, price: Price(pence: 999, period: .monthly))) == .monthly)
        #expect(DueRules.repeats(for: DueExtras(kind: .subscription, price: Price(pence: 9900, period: .yearly))) == .yearly)
        #expect(DueRules.repeats(for: DueExtras(kind: .subscription)) == .never)
        for once in [DueKind.passport, .trial, .library, .lent, .borrowed, .waiting] {
            #expect(DueRules.repeats(for: DueExtras(kind: once)) == .never)
        }
    }

    @Test func aNoteGoesWhenItsReminderHasGone() {
        let extras = ["mot": DueExtras(kind: .mot), "gone": DueExtras(kind: .library)]
        #expect(DueRules.stale(extras, existing: ["mot", "milk"]) == ["gone"])
        #expect(DueRules.stale(extras, existing: ["mot", "gone"]).isEmpty)
    }

    // MARK: What subscriptions cost

    static func sub(_ id: String, _ title: String, service: String?, pence: Int? = nil, _ period: BillingPeriod = .monthly) -> DueItem {
        DueItem(id: id, title: title, due: nil,
                extras: DueExtras(kind: .subscription, price: pence.map { Price(pence: $0, period: period) }, service: service))
    }

    @Test func pricesReadAsPounds() {
        #expect(Price.pounds(999) == "£9.99")
        #expect(Price.pounds(6300) == "£63")
        #expect(Price.pounds(1205) == "£12.05")
        #expect(Price(pence: 999, period: .monthly).text == "£9.99 a month")
        #expect(SubscriptionReview.overAYear(Price(pence: 999, period: .monthly)) == "£9.99 a month is £119.88 a year")
        #expect(SubscriptionReview.overAYear(Price(pence: 9900, period: .yearly)) == nil)
    }

    @Test func theTotalSpreadsYearlyOnesAcrossTheYear() {
        let total = SubscriptionReview.total([
            Self.sub("a", "Music", service: "Tunes", pence: 1000), Self.sub("b", "Storage", service: "Cloudbox", pence: 12000, .yearly),
            Self.sub("c", "News", service: "Daily Paper"), Self.item("trial", "Film trial", .trial, in: 2, price: Price(pence: 999, period: .monthly))
        ])
        #expect(total == "3 subscriptions, about £20 a month, £240 a year. 1 has no price yet.")
        #expect(SubscriptionReview.total([Self.item("mot", "MOT", .mot, in: 3)]) == nil)
    }

    // MARK: Bringing subscriptions together

    @Test func theSameServiceTwiceIsFound() {
        let found = SubscriptionReview.findings([
            Self.sub("a", "Sam's Spotify", service: "Spotify", pence: 1199), Self.sub("b", "Alex's Spotify", service: " spotify ", pence: 1199),
            Self.sub("c", "Storage", service: "Cloudbox", pence: 299)
        ])
        #expect(found.map(\.kind) == [.paidTwice])
        #expect(found.first?.itemIDs == ["a", "b"])
        #expect(found.first?.text.hasPrefix("Spotify is paid for 2 times.") == true)
    }

    @Test func twoServicesForTheSameThingAreFound() {
        let found = SubscriptionReview.findings([
            Self.sub("a", "Music", service: "Spotify"), Self.sub("b", "More music", service: "Apple Music"),
            Self.sub("c", "Films", service: "Netflix"), Self.sub("d", "Gym", service: "Corner Gym")
        ])
        #expect(found.map(\.text) == ["2 music subscriptions: Apple Music, Spotify. Worth checking whether you use them all."])
    }

    @Test func aFindingNeverUsesTheRemindersTitle() {
        let found = SubscriptionReview.findings([
            Self.sub("a", "Sam's music", service: "Spotify"), Self.sub("b", "Alex's music", service: "Spotify"),
            Self.sub("c", "Priya's music", service: "Tidal")
        ])
        #expect(found.count == 2)
        #expect(found.allSatisfy { !$0.text.contains("Sam") && !$0.text.contains("Alex") && !$0.text.contains("Priya") })
    }

    @Test func thePersonsOwnGroupBeatsTheGuess() {
        var mine = Self.sub("a", "Radio", service: "Corner Radio")
        mine = DueItem(id: mine.id, title: mine.title, due: nil, extras: DueExtras(kind: .subscription, service: "Corner Radio", group: .music))
        let found = SubscriptionReview.findings([mine, Self.sub("b", "Music", service: "Spotify")])
        #expect(found.map(\.kind) == [.sameGroup])
    }

    @Test func servicesNobodyKnowsAreNeverCalledAnOverlap() {
        #expect(SubscriptionGroup.guess(for: "Corner Gym") == .other)
        #expect(SubscriptionReview.findings([Self.sub("a", "Gym", service: "Corner Gym"), Self.sub("b", "Veg box", service: "Green Box")]).isEmpty)
    }

    // MARK: What a brain may be asked

    @Test func theQuestionCarriesServicesAndPricesAndNoNamesOrDates() throws {
        let question = try #require(SubscriptionReview.question([
            Self.sub("a", "Sam's music", service: "Spotify", pence: 1199), Self.sub("b", "Alex's films", service: "Netflix", pence: 1099),
            Self.item("mot", "MOT for Sam's car", .mot, in: 3), Self.item("drill", "Drill, lent to Tom", .lent, since: -36)
        ]))
        #expect(question.contains("- Spotify: £11.99 a month"))
        #expect(question.contains("- Netflix: £10.99 a month"))
        for hidden in ["Sam", "Alex", "Tom", "MOT", "Drill", "2027"] {
            #expect(!question.contains(hidden), "The question shows \(hidden)")
        }
    }

    @Test func oneSubscriptionIsNothingToAskAbout() {
        #expect(SubscriptionReview.question([Self.sub("a", "Music", service: "Spotify", pence: 1199)]) == nil)
        #expect(SubscriptionReview.question([Self.sub("a", "Music", service: nil), Self.sub("b", "Films", service: " ")]) == nil)
    }
}

/// Reading captured text for things that are due. Every letter, receipt and list here is invented.
@Suite("Due and lent: reading a capture")
struct DueReaderTests {
    static let utc = DueTests.utc
    /// 15 Mar 2027, 12:00 UTC.
    static let now = DueTests.now

    func read(_ text: String) -> [DueProposal] { DueReader.read(text, now: Self.now, calendar: Self.utc) }

    func day(_ date: Date?) -> String {
        guard let date else { return "none" }
        let parts = Self.utc.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    @Test func anMOTReminderLetterBecomesAnMOT() {
        let found = read("""
        Sample Garage
        Your vehicle's MOT expires on 10 April 2027.
        Call us to book.
        """)
        #expect(found.map(\.kind) == [.mot])
        #expect(found.first?.title == "MOT")
        #expect(day(found.first?.due) == "2027-4-10")
        #expect(found.first?.from == "Your vehicle's MOT expires on 10 April 2027.")
    }

    @Test func anInsuranceLetterSaysWhichKind() {
        let found = read("Sample Insurance Ltd\nYour car insurance policy renews on 2 May 2027.\nYour renewal price is £412.50.")
        #expect(found.map(\.title) == ["Car insurance"])
        #expect(found.first?.kind == .insurance)
        #expect(day(found.first?.due) == "2027-5-2")
    }

    @Test func aPassportsExpiryIsRead() {
        let found = read("Passport\nDate of expiry 14/08/2027")
        #expect(found.map(\.kind) == [.passport])
        #expect(found.first?.title == "Passport")
        #expect(day(found.first?.due) == "2027-8-14")
    }

    @Test func textThatNamesNoKindNeedsPlainRenewalWords() {
        let found = read("Your renewal date is 1 June 2027")
        #expect(found.map(\.kind) == [.renewal])
        #expect(found.first?.title == "Renewal")
        #expect(day(found.first?.due) == "2027-6-1")
        #expect(read("Homework is due on Friday 19 March").isEmpty)
    }

    @Test func aMembershipWithANameIsReadAsASubscription() {
        let found = read("Sample Club\nMembership renewal date: 1 June 2027")
        #expect(found.map(\.kind) == [.subscription])
        #expect(found.first?.title == "Sample Club")
        #expect(day(found.first?.due) == "2027-6-1")
    }

    @Test func aLibraryReceiptBecomesOneLoanWithTheSoonestDate() {
        let found = read("""
        Sample Town Library
        The Invented Bear   Due 05/04/2027
        A Made-up Atlas     Due 29/03/2027
        Stories Nobody Wrote  Due 05/04/2027
        Thank you for borrowing
        """)
        #expect(found.count == 1)
        #expect(found.first?.title == "Library books")
        #expect(found.first?.extras.count == 3)
        #expect(day(found.first?.due) == "2027-3-29")
    }

    @Test func aReceiptsOwnCountIsUsed() {
        let found = read("Sample Library loans\n6 items due back 01/04/2027")
        #expect(found.first?.extras.count == 6)
        #expect(read("Sample Library\n1 item due 01/04/2027").first?.title == "Library book")
    }

    @Test func aListOfSubscriptionsBecomesOneProposalEach() {
        let found = read("""
        Subscriptions
        Tunes
        Individual (Monthly) £10.99
        Renews 3 April
        Cloudbox
        200 GB £29.99 a year
        Next billing date 20 June 2027
        Film Club
        Free trial, then £7.99
        Trial ends 17 March
        """)
        #expect(found.map(\.title) == ["Tunes", "Cloudbox", "Film Club trial"])
        #expect(found.map(\.kind) == [.subscription, .subscription, .trial])
        #expect(found.map { $0.extras.service ?? "" } == ["Tunes", "Cloudbox", "Film Club"])
        #expect(found.map { $0.extras.price?.text ?? "" } == ["£10.99 a month", "£29.99 a year", "£7.99 a month"])
        #expect(found.map { day($0.due) } == ["2027-4-3", "2027-6-20", "2027-3-17"])
    }

    @Test func aListIsStillAListWithOtherWordsOnTheScreen() {
        let found = read("""
        Tunes
        Renews 3 April
        Cloudbox
        Renews 20 June
        Read our privacy policy. Insurance for your devices is sold separately.
        """)
        #expect(found.map(\.title) == ["Tunes", "Cloudbox"])
        #expect(found.map(\.kind) == [.subscription, .subscription])
    }

    @Test func aDateWithNoYearIsTheNextOne() {
        let found = read("Tunes\nRenews 3 January")
        #expect(day(found.first?.due) == "2028-1-3")
    }

    @Test func textWithNothingDueProposesNothing() {
        #expect(read("Swimming is on Tuesday at 5pm. Bring a towel.").isEmpty)
        #expect(read("").isEmpty)
    }

    @Test func pricesAreReadWithTheirPeriod() {
        #expect(DueReader.price(in: "£9.99 per month") == Price(pence: 999, period: .monthly))
        #expect(DueReader.price(in: "Annual plan £120") == Price(pence: 12000, period: .yearly))
        #expect(DueReader.price(in: "£3 weekly") == Price(pence: 300, period: .weekly))
        #expect(DueReader.price(in: "no price here") == nil)
    }
}
