import Foundation
import Testing
@testable import InglenookCore

/// One question a week (agreed by Michael, 30 Dec 2026). Invented family: Sam, whose device it is, and Ella, with
/// Ottilie (rule 7).
@Suite("One question a week")
struct NextWeekTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027, at 08:00.
    static let friday = Date(timeIntervalSince1970: 1_800_000_000)

    static func at(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let day = calendar.date(byAdding: .day, value: days, to: friday)!
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day)!
    }

    /// On since Friday, for Sunday evenings at seven. Sunday is two days on.
    static func on() -> NextWeekBook {
        var book = NextWeekBook.off
        book.turn(on: true, now: friday, calendar: calendar)
        return book
    }

    static func event(_ title: String, _ day: Int, id: String? = nil) -> FamilyEvent {
        FamilyEvent(id: id ?? title, title: title, start: at(day, 16), end: at(day, 17), calendarID: "c")
    }

    static func offers(_ words: String, events: [FamilyEvent] = []) -> [NextWeekOffer] {
        NextWeekOffers.offers(for: words, events: events, adults: ["Ella": ["Els"]], now: friday, calendar: calendar)
    }

    // MARK: When

    @Test func offUntilSwitchedOnAndThenOnTheEveningChosen() {
        #expect(Vault.fresh.nextWeek == .off && !NextWeekBook.off.isOn && !NextWeekBook.off.notifies)
        #expect(NextWeekBook.off.asking(now: Self.at(2, 20), calendar: Self.calendar) == nil)
        var book = Self.on()
        #expect(book.asking(now: Self.at(2, 18, 59), calendar: Self.calendar) == nil)
        #expect(book.asking(now: Self.at(2, 19), calendar: Self.calendar) == .question)
        // For whoever opens it a day or two later, and then it is let go.
        #expect(book.asking(now: Self.at(4, 9), calendar: Self.calendar) == .question)
        #expect(book.asking(now: Self.at(5, 9), calendar: Self.calendar) == nil)
        book.choose(weekday: 6, minutes: 20 * 60)
        #expect(book.asking(now: Self.at(0, 20), calendar: Self.calendar) == .question)
        book.choose(weekday: 9, minutes: 3 * 60)
        #expect(book.weekday == 6 && book.minutes == 17 * 60, "An evening, and not three in the morning")
    }

    @Test func switchedOnTheDayAfterItWaitsForNextWeek() {
        var book = NextWeekBook.off
        book.turn(on: true, now: Self.at(3, 9), calendar: Self.calendar)
        #expect(book.asking(now: Self.at(3, 10), calendar: Self.calendar) == nil)
        #expect(book.asking(now: Self.at(9, 19), calendar: Self.calendar) == .question)
    }

    @Test func askedOnceAWeekWhateverIsSaid() throws {
        var skipped = Self.on()
        skipped.skip(now: Self.at(2, 20), calendar: Self.calendar)
        #expect(skipped.asking(now: Self.at(3, 9), calendar: Self.calendar) == nil && skipped.answer == nil)
        #expect(skipped.asking(now: Self.at(9, 19), calendar: Self.calendar) == .question)
        var answered = Self.on()
        try answered.keep("fewer clubs", now: Self.at(2, 20), calendar: Self.calendar)
        #expect(answered.asking(now: Self.at(2, 21), calendar: Self.calendar) == nil)
    }

    @Test func theWeekAfterItAsksOnceWhetherItHelped() throws {
        var book = Self.on()
        try book.keep("  fewer clubs\n", now: Self.at(2, 20), calendar: Self.calendar)
        guard case .helped(let last)? = book.asking(now: Self.at(9, 19), calendar: Self.calendar) else { Issue.record("It didn't ask"); return }
        #expect(last.words == "fewer clubs" && NextWeekWords.helped(last) == "Last week you said \u{201C}fewer clubs\u{201D}. Did it help?")
        // Whatever is said to that, the answer goes, nothing takes its place, and this week's question follows.
        book.forgetAnswer()
        #expect(book.answer == nil && book.asking(now: Self.at(9, 19), calendar: Self.calendar) == .question)
    }

    /// Said on the Friday, by itself: Sunday isn't a week later, so neither question comes.
    @Test func anAnswerSaidEarlyIsThisWeeks() throws {
        var book = Self.on()
        try book.keep("a big shop", now: Self.friday, calendar: Self.calendar)
        #expect(book.asking(now: Self.at(2, 19), calendar: Self.calendar) == nil)
        #expect(book.asking(now: Self.at(9, 19), calendar: Self.calendar) != nil)
    }

    @Test func anAnswerNobodyCameBackToGoes() throws {
        var book = Self.on()
        try book.keep("a big shop", now: Self.at(2, 20), calendar: Self.calendar)
        #expect(book.tidied(now: Self.at(16, 9), calendar: Self.calendar) == book)
        #expect(book.tidied(now: Self.at(17, 9), calendar: Self.calendar).answer == nil)
        book.turn(on: false, now: Self.at(3, 9), calendar: Self.calendar)
        #expect(book == .off, "Off takes the answer with it")
        #expect(throws: NextWeekProblem.off) { try book.keep("x", now: Self.friday, calendar: Self.calendar) }
        var on = Self.on()
        #expect(throws: NextWeekProblem.noWords) { try on.keep(" . ", now: Self.friday, calendar: Self.calendar) }
        #expect(throws: NextWeekProblem.tooLong) { try on.keep(String(repeating: "a", count: 201), now: Self.friday, calendar: Self.calendar) }
    }

    // MARK: No scores

    /// One answer, and nothing about whether it helped, how anyone is, or the other adult.
    @Test func thereIsNowhereToKeepAScore() throws {
        #expect(Mirror(reflecting: NextWeekBook.off).children.compactMap(\.label)
                == ["isOn", "weekday", "minutes", "notifies", "since", "settled", "answer"])
        #expect(Mirror(reflecting: NextWeekAnswer(evening: "2027-01-17", words: "x")).children.compactMap(\.label) == ["evening", "words"])
        let views = try OutsideClearingSourceTests.source("Shared/Views/NextWeekViews.swift")
        for word in ["import Charts", "Chart(", "Gauge(", "ProgressView(", "StarBar("] { #expect(!views.contains(word), "\(word)") }
    }

    // MARK: The notification

    @Test func aNotificationOnlyForWhoeverAskedForOne() throws {
        var book = Self.on()
        func next(_ level: BriefingLevel = .details, room: Int = 5) -> MovementNudge? { book.nudge(level: level, room: room, now: Self.friday, calendar: Self.calendar) }
        #expect(next() == nil)
        book.notifies = true
        try book.keep("CANARY", now: Self.friday, calendar: Self.calendar)
        let nudge = try #require(next())
        #expect(nudge.fire == Self.at(2, 19) && nudge.kind == .nextWeek)
        // The same words at every level, and never what was said.
        #expect(next(.summary) == nudge && next(.off) == nil && next(room: 0) == nil)
        #expect(!(nudge.title + nudge.body).contains("CANARY"))
        #expect(LockScreenItem(notificationID: LockScreenItem.movementPrefix + nudge.key) == .nudge)
        #expect(NotificationPreview.nextWeek.placeholder == "A gentle nudge")
    }

    // MARK: What it could become

    @Test func anEventItNamesCanBeMovedOrTakenOut() {
        let events = [Self.event("Swimming lesson", 4), Self.event("Choir practice", 5), Self.event("Robin's party", 1)]
        #expect(Self.offers("not having swimming", events: events) == [
            .drop(eventID: "Swimming lesson", title: "Swimming lesson", day: "Tuesday"), .move(eventID: "Swimming lesson", title: "Swimming lesson", day: "Tuesday")
        ])
        #expect(Self.offers("Moving choir earlier", events: events).first == .move(eventID: "Choir practice", title: "Choir practice", day: "Wednesday"))
        // A day in the words has to be the event's.
        #expect(!Self.offers("no swimming on Thursday", events: events).contains { if case .drop = $0 { true } else { false } })
        #expect(NextWeekOffer.drop(eventID: "x", title: "Swimming lesson", day: "Tuesday").title == "Take Swimming lesson out of Tuesday")
    }

    @Test func aJobForTheOtherAdultAndNeverForAChild() {
        #expect(Self.offers("If Ella did the bins") == [.job("The bins", person: "Ella")])
        #expect(Self.offers("Els could pick Ottilie up on Monday") == [.job("Pick Ottilie up on Monday", person: "Ella")])
        #expect(Self.offers("If Ella picked Ottilie up") == [.job("Pick Ottilie up", person: "Ella")])
        #expect(!Self.offers("If Ottilie slept").contains { if case .job = $0 { true } else { false } })
        #expect(!Self.offers("If Ella wasn't away").contains { if case .job = $0 { true } else { false } })
    }

    @Test func otherwiseAToDoOrNothing() {
        #expect(Self.offers("Planning the meals on Sunday") == [.toDo("Plan the meals on Sunday")])
        #expect(Self.offers("If I ordered the shopping early") == [.toDo("Order the shopping early")])
        for words in ["Nothing", "not really", "I don't know", "Nothing I can think of."] { #expect(NextWeekOffers.isNothing(words) && Self.offers(words).isEmpty, "\(words)") }
    }

    // MARK: Not a planning matter

    @Test(arguments: ["I can't cope", "I'm so overwhelmed", "Not feeling so alone", "I'm struggling", "I feel like I'm falling apart", "I'm burnt out"])
    func wordsAboutHowTheyAreAreNotPlanned(words: String) {
        #expect(NextWeekStrain.spots(words), "\(words)")
        #expect(Self.offers(words).isEmpty)
    }

    @Test(arguments: ["fewer clubs", "a big shop on Sunday", "Struggling less with the car seat", "If Ella did the bins", "an early night"])
    func anOrdinaryAnswerIs(words: String) {
        #expect(!NextWeekStrain.spots(words), "\(words)")
    }

    /// Words `DistressCheck` spots show its card, before anything is kept, and the softer ones keep nothing either.
    @Test func supportComesFirst() throws {
        let views = try OutsideClearingSourceTests.source("Shared/Views/NextWeekViews.swift")
        let keep = try #require(OutsideClearingSourceTests.body(of: "    private func keep()", in: views))
        let check = try #require(keep.range(of: "DistressCheck.spots(words)")), kept = try #require(keep.range(of: "answerToNextWeek(words)"))
        #expect(check.lowerBound < kept.lowerBound && keep.contains("EatingSupport.spots(words)"))
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+NextWeek.swift")
        let answer = try #require(OutsideClearingSourceTests.body(of: "    func answerToNextWeek(", in: app))
        let strain = try #require(answer.range(of: "return .hard")), stores = try #require(answer.range(of: "book.keep("))
        #expect(strain.lowerBound < stores.lowerBound)
        #expect(NextWeekWords.someoneToTalkTo.contains("116 123"))
    }

    // MARK: In the conversation

    @Test func askedForAndAnsweredOutLoud() {
        #expect(NextWeekAsk.read("Ask me about next week", after: nil) == .ask)
        #expect(NextWeekAsk.read("Next week would be easier if we had fewer clubs", after: nil) == .answer("if we had fewer clubs"))
        #expect(NextWeekAsk.read("fewer clubs", after: nil) == nil, "Only just after the question")
        #expect(NextWeekAsk.read("fewer clubs", after: .question) == .answer("fewer clubs"))
        #expect(NextWeekAsk.read("not this week", after: .question) == .skip)
        // Something else, asked instead, goes on as usual.
        for other in ["What's on tomorrow?", "Add milk to the shopping list", "Turn the lights off"] { #expect(NextWeekAsk.read(other, after: .question) == nil, "\(other)") }
        let last = NextWeekAsking.helped(NextWeekAnswer(evening: "2027-01-10", words: "x"))
        #expect(NextWeekAsk.read("Yes, a bit", after: last) == .helped && NextWeekAsk.read("not really", after: last) == .helped)
        #expect(NextWeekAsk.read("What's on today?", after: last) == nil)
    }

    /// Read here before a brain could be asked, not kept with the conversation, and a brain asked only on a tap.
    @Test func anAnswerIsThatAdultsOwn() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: app))
        let here = try #require(say.range(of: "answerNextWeek(asked")), asked = try #require(say.range(of: "try await ask(asked"))
        #expect(here.lowerBound < asked.lowerBound)
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel+NextWeek.swift")
        for word in ["InlineAsk", "GuardedHTTP", "ask(prompt", "remember(question"] { #expect(!model.contains(word), "\(word)") }
        #expect(model.contains("keepHere(id, nextWeek: turn)") && model.contains("state == .unlocked && isGrownUpsDevice"))
        let views = try OutsideClearingSourceTests.source("Shared/Views/NextWeekViews.swift")
        #expect(views.components(separatedBy: "ask.start(").count == 2 && views.contains("Button(\"Ask for ideas\""))
        #expect(views.components(separatedBy: "ShareLink(").count == 2)
    }

    // MARK: The vault

    @Test func anOlderVaultOpensAndNothingTravels() throws {
        var vault = Vault.fresh
        vault.nextWeek = Self.on()
        vault.nextWeek.notifies = true
        try vault.nextWeek.keep("CANARY", now: Self.at(2, 20), calendar: Self.calendar)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().nextWeek == vault.nextWeek)
        json["nextWeek"] = nil
        #expect(try opened().nextWeek == .off)
        json["nextWeek"] = "later"
        #expect(try opened().nextWeek == .off)
        json["nextWeek"] = ["isOn": true, "weekday": 12, "minutes": 5] as [String: Any]
        let odd = try opened().nextWeek
        #expect(odd.isOn && odd.weekday == 1 && odd.minutes == 17 * 60)

        #expect(vault.forAnotherDevice().nextWeek == .off && vault.restoring(.fresh).nextWeek == vault.nextWeek)
        vault.briefing = BriefingSettings(level: .details)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let devices = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!outside.contains("CANARY") && !devices.contains("CANARY") && OwnDeviceSection(rawValue: "nextWeek") == nil)
        for kind in FamilyItemKind.allCases { #expect(!kind.rawValue.lowercased().contains("week")) }
    }

    @Test func theBoardTheHomeAndTheWidgetNeverNameIt() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "ShareExtension", "Shared/Briefing", "Shared/Intents", "Shared/Brain", "Sources/InglenookCore/Briefing",
                                                            "Sources/InglenookCore/Brain", "Sources/InglenookCore/Connector", "Sources/InglenookCore/HomeLink",
                                                            "Sources/InglenookCore/Family"])
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") || $0.path.contains("HomeLink") }
        #expect(files.count > 50)
        for file in files {
            for word in ["NextWeekBook", "vault.nextWeek", "NextWeekAnswer", "NextWeekHomeSection"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
    }
}
