import Foundation
import Testing
@testable import InglenookCore

/// A child's firsts, and questions to ask (agreed by Michael, 30 Dec 2026). Invented family: Sam and Ella, with
/// Ottilie and Juno (rule 7).
@Suite("Firsts, and questions to ask")
struct FirstsTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let today = "2027-01-15"

    static let sam = FamilyProfile(name: "Sam"), ella = FamilyProfile(name: "Ella")
    static let ottilie: FamilyProfile = {
        var child = FamilyProfile(name: "Ottilie", stage: .child)
        child.addAlsoCalled("Tilly")
        return child
    }()
    static let juno = FamilyProfile(name: "Juno", stage: .child)

    static func read(_ text: String, people: [FamilyProfile] = [sam, ella, ottilie], follows: Bool = false) -> FirstsAsk? {
        FirstsAsk.read(text, people: people, follows: follows, now: now, calendar: calendar)
    }

    static func kept(_ text: String, people: [FamilyProfile] = [sam, ella, ottilie]) -> FirstDraft? {
        if case .keep(let draft)? = read(text, people: people) { return draft }
        return nil
    }

    static func added(_ text: String) -> QuestionDraft? {
        if case .add(let draft)? = read(text) { return draft }
        return nil
    }

    static func isJudgement(_ text: String, follows: Bool = false) -> Bool {
        if case .cannotJudge? = read(text, follows: follows) { return true }
        return false
    }

    static func event(_ title: String, inDays days: Int, who: String? = nil) -> FamilyEvent {
        let start = now.addingTimeInterval(Double(days) * 86_400 + 3_600)
        return FamilyEvent(id: title, title: title, start: start, end: start.addingTimeInterval(1_800), calendarID: "c", person: who)
    }

    // MARK: Said

    @Test func aFirstIsOneLineAndADay() throws {
        let steps = try #require(Self.kept("Ottilie took her first steps today"))
        #expect(steps == FirstDraft(line: "Took her first steps", day: Self.today, childID: Self.ottilie.id))
        #expect(Self.kept("She said her first word yesterday")?.day == "2027-01-14")
        #expect(Self.kept("Tilly slept through the night")?.line == "Slept through the night")
        #expect(Self.kept("Ottilie\u{2019}s first tooth came through")?.line == "First tooth came through")
        #expect(Self.kept("Ottilie rolled over on Wednesday")?.day == "2027-01-13")
        #expect(Self.kept("Ottilie laughed for the first time 3 days ago")?.day == "2027-01-12")
        #expect(Self.kept("Ottilie crawled on 20 December")?.day == "2026-12-20")
        #expect(Self.kept("Add a first for Ottilie: laughed at the dog")?.line == "Laughed at the dog")
        #expect(Self.kept("Remember that Ottilie had her first swimming lesson yesterday")?.line == "Had her first swimming lesson")
    }

    @Test func whoseItWasIsNeverGuessed() throws {
        // Two children, and neither named.
        let either = try #require(Self.kept("She took her first steps", people: [Self.sam, Self.ottilie, Self.juno]))
        #expect(either.childID == nil)
        // Someone who isn't in People, beside the one child who is.
        let unknown = try #require(Self.kept("Juno took her first steps today"))
        #expect(unknown.childID == nil)
        #expect(Self.kept("Sam ran his first marathon") == nil)
    }

    @Test(arguments: ["Add Ottilie's first swimming lesson on Tuesday", "When is Ottilie's first day at school?", "Ottilie's first day at school is tomorrow",
                      "Ottilie had her bath first and then tea", "What's on today?", "Move swimming to Friday", "I had my first coffee", "Ottilie wants to swim",
                      "Put the first bin out", "Is it OK for Ottilie to go swimming?", "What should Ottilie eat tonight?", "Should Ottilie sleep at Gran's on Friday?",
                      "Where's Ottilie's blue coat?", "What presents are good for Ottilie at her age?", "Has Ottilie eaten yet?", "Is Ottilie's party late?",
                      "Is it normal for the boiler to bang?", "Is Ottilie at the normal time on Friday?", "Ask the doctor for an appointment", "Read me the news",
                      "Remind me to ask the doctor about the rash on Friday", "When did she last go to the dentist?", "Is this normal?"])
    func anOrdinaryQuestionGoesOnAsUsual(text: String) {
        #expect(Self.read(text) == nil, "\(text)")
    }

    @Test func aQuestionIsAddedForWhoeverItIsFor() throws {
        let naps = try #require(Self.added("Question for the health visitor: is she having enough naps?"))
        #expect(naps == QuestionDraft(text: "Is she having enough naps?", to: .healthVisitor, childID: Self.ottilie.id))
        let shoes = try #require(Self.added("Remind me to ask the nursery about her shoes"))
        #expect(shoes.text == "About her shoes" && shoes.to == .nursery)
        #expect(Self.added("I need to ask the doctor whether she can have eggs")?.to == .doctor)
        #expect(Self.added("Add how much milk she needs to my questions for the health visitor")?.text == "How much milk she needs")
        #expect(Self.added("Ask the GP about sleep")?.childID == nil)
    }

    @Test func readMeMyQuestions() {
        #expect(Self.read("Read me my questions") == .readOut(nil))
        #expect(Self.read("What are my questions for the health visitor?") == .readOut(.healthVisitor))
        #expect(Self.read("What did I want to ask the doctor?") == .readOut(.doctor))
        #expect(Self.read("Any questions for the nursery?") == .readOut(.nursery))
    }

    @Test func aLookBackAndAFind() throws {
        #expect(Self.read("What was Ottilie doing a year ago?") == .lookBack(Self.ottilie.id))
        guard case .find(let words, let child, let sure)? = Self.read("When did Ottilie take her first steps?") else { Issue.record("It wasn't read"); return }
        #expect(child == Self.ottilie.id && sure)
        var book = FirstsBook.empty
        try book.add("Took her first steps", on: "2027-01-02", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        try book.add("Slept through the night", on: "2027-01-03", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        #expect(book.find(words, of: Self.ottilie.id).map(\.line) == ["Took her first steps"])
        #expect(book.find("When did she walk?", of: Self.ottilie.id).map(\.line) == ["Took her first steps"])
        #expect(book.find("When did she go to school?", of: Self.ottilie.id).isEmpty)
        #expect(book.search("sle", of: Self.ottilie.id).map(\.line) == ["Slept through the night"])
        #expect(book.search("", kind: .moving, of: Self.ottilie.id).map(\.line) == ["Took her first steps"])
    }

    // MARK: Never judged

    @Test(arguments: ["Is it normal that Ottilie isn't walking yet?", "Should Ottilie be talking by now?", "Is she behind with talking?", "When should babies crawl?",
                      "Is it OK that she isn't talking yet?", "Is Ottilie taller than other children?", "What percentile is she on?", "Is it normal for a 2 year old to bite?",
                      "I'm worried about Ottilie's sleep", "Why isn't she walking yet?"])
    func isThisNormalIsNeverAnswered(text: String) {
        #expect(Self.isJudgement(text), "\(text)")
    }

    @Test func byItselfItNeedsAChildToBeAbout() {
        #expect(Self.isJudgement("Is this normal?", follows: true))
        #expect(!Self.isJudgement("Is this normal?"))
        #expect(FirstsAsk.read("Is this normal?", people: [Self.sam], follows: true, now: Self.now, calendar: Self.calendar) == nil)
    }

    @Test func itPointsToWhoCanHelpWith999First() throws {
        for words in [FirstsWords.cannotJudge, FirstsWords.cannotJudgeUrgent] {
            for who in ["health visitor", "GP", "NHS 111", "999", "can't judge"] { #expect(words.contains(who), "\(who)") }
        }
        guard case .cannotJudge(let question, let urgent)? = Self.read("She's gone blue and isn't breathing, what do I do?") else { Issue.record("It wasn't read"); return }
        #expect(urgent && question != nil)
        let nines = try #require(FirstsWords.cannotJudgeUrgent.range(of: "999")), ones = try #require(FirstsWords.cannotJudgeUrgent.range(of: "111"))
        #expect(nines.lowerBound < ones.lowerBound)
        #expect(FirstsWords.notUrgent.contains("999"))
    }

    /// Nothing Inglenook says or shows about a child is an age, an average, a comparison or what should have happened.
    @Test func noWordOfOursCompares() throws {
        let sources = try ["Sources/InglenookCore/Firsts/FirstsWords.swift", "Sources/InglenookCore/Firsts/Firsts.swift", "Shared/Views/FirstsViews.swift"]
            .map(OutsideClearingSourceTests.source)
        let quoted = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        for source in sources {
            for line in source.components(separatedBy: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for match in quoted.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                    let words = Range(match.range(at: 1), in: line).map { String(line[$0]).lowercased() } ?? ""
                    for bad in ["percentile", "average", "most children", "other children", "should have", "months old", "behind", "milestone", "on track", "developmental delay"] {
                        #expect(!words.contains(bad), "\(words)")
                    }
                }
            }
        }
        // Nor is there anywhere to put one.
        let first = ChildFirst(childID: UUID(), line: "x", day: Self.today, kind: .other, at: Self.now)
        #expect(Mirror(reflecting: first).children.compactMap(\.label) == ["id", "childID", "line", "day", "kind", "words", "justMe", "fromOther", "at"])
    }

    // MARK: The book

    @Test func keepingChangingAndTheLimits() throws {
        var book = FirstsBook.empty
        let first = try book.add("Took her first steps", on: Self.today, for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        #expect(first.kind == .moving && !first.justMe)
        // Said twice, or asked again in another conversation, it is one.
        let again = try book.add("took her first steps", on: Self.today, for: Self.ottilie.id, now: Self.now.addingTimeInterval(60), calendar: Self.calendar)
        #expect(again.id == first.id && book.firsts.count == 1)
        #expect(throws: FirstsProblem.dayToCome) { try book.add("Swam", on: "2027-01-16", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar) }
        #expect(throws: FirstsProblem.noChild) { try book.add("Swam", on: Self.today, for: nil, now: Self.now, calendar: Self.calendar) }
        #expect(throws: FirstsProblem.noLine) { try book.add(" . ", on: Self.today, for: Self.ottilie.id, now: Self.now, calendar: Self.calendar) }
        #expect(throws: FirstsProblem.lineTooLong) {
            try book.add(String(repeating: "a", count: 161), on: Self.today, for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        }
        try book.change(first.id, line: "Took three steps", words: "To Gran.", on: "2027-01-14", kind: .other, for: Self.ottilie.id, justMe: true,
                        now: Self.now, calendar: Self.calendar)
        let changed = try #require(book.first(first.id))
        #expect(changed.line == "Took three steps" && changed.words == "To Gran." && changed.kind == .other && changed.justMe && changed.at > first.at)
        book.delete(first.id)
        #expect(book.isEmpty)
    }

    @Test func aQuestionIsTickedAndHasRoomForTheAnswer() throws {
        var book = FirstsBook.empty
        let naps = try book.ask("Is she having enough naps?", to: .healthVisitor, about: Self.ottilie.id, now: Self.now)
        let lunch = try book.ask("What does she eat?", to: .nursery, now: Self.now.addingTimeInterval(1))
        try book.ask("Which cup?", to: .anyone, now: Self.now.addingTimeInterval(2))
        #expect(book.waiting(for: .healthVisitor).map(\.text) == ["Is she having enough naps?", "Which cup?"])
        #expect(book.waiting().count == 3)
        book.tick(naps.id, asked: true, now: Self.now, calendar: Self.calendar)
        #expect(book.question(naps.id)?.askedOn == Self.today && book.waiting(for: .healthVisitor).map(\.text) == ["Which cup?"])
        try book.change(naps.id, text: naps.text, to: .healthVisitor, about: Self.ottilie.id, answer: " Two is plenty. ", justMe: false, now: Self.now)
        #expect(book.asked.map(\.answer) == ["Two is plenty."])
        book.tick(naps.id, asked: false, now: Self.now, calendar: Self.calendar)
        #expect(book.question(naps.id)?.answer == "Two is plenty." && book.waiting().count == 3)
        book.delete(question: lunch.id)
        #expect(book.waiting(for: .nursery).map(\.text) == ["Which cup?"])
    }

    @Test func theQuestionsAreReadOut() throws {
        var book = FirstsBook.empty
        try book.ask("Is she having enough naps?", to: .healthVisitor, about: Self.ottilie.id, now: Self.now)
        try book.ask("When is Ottilie's next weigh-in?", to: .healthVisitor, about: Self.ottilie.id, now: Self.now.addingTimeInterval(1))
        let words = FirstsWords.read(book.waiting(for: .healthVisitor), for: .healthVisitor) { $0 == Self.ottilie.id ? "Ottilie" : nil }
        #expect(words == "2 questions for the health visitor.\nAbout Ottilie: Is she having enough naps?\nWhen is Ottilie's next weigh-in?")
        #expect(FirstsWords.read([], for: nil) { _ in nil } == "You have no questions waiting.")
    }

    // MARK: Before an appointment

    @Test func theyShowInTheDaysBeforeAnAppointment() throws {
        var book = FirstsBook.empty
        let events = [Self.event("Health visitor", inDays: 3)]
        #expect(book.visit(in: events, children: [Self.ottilie], now: Self.now, calendar: Self.calendar) == nil)
        for text in ["Naps?", "Milk?", "Shoes?"] { try book.ask(text, to: .healthVisitor, now: Self.now) }
        try book.ask("Lunch?", to: .nursery, now: Self.now)
        let visit = try #require(book.visit(in: events, children: [Self.ottilie], now: Self.now, calendar: Self.calendar))
        #expect(visit.line == "Health visitor on Monday: 3 questions" && visit.who == .healthVisitor)
        #expect(book.visit(in: [Self.event("Health visitor", inDays: 5)], children: [], now: Self.now, calendar: Self.calendar) == nil, "Not a week of it")
        // Not now is for that day only.
        book.dismiss(card: visit.id, now: Self.now, calendar: Self.calendar)
        #expect(book.visit(in: events, children: [Self.ottilie], now: Self.now, calendar: Self.calendar) == nil)
        #expect(book.visit(in: [Self.event("Health visitor", inDays: 1)], children: [], now: Self.now, calendar: Self.calendar)?.line == "Health visitor tomorrow: 3 questions")
    }

    @Test func onlyAnAppointmentCounts() {
        #expect(FirstsBook.who("HV visit") == .healthVisitor && FirstsBook.who("GP, 10 minutes") == .doctor)
        #expect(FirstsBook.who("Nursery parents' evening") == .nursery)
        for title in ["Nursery", "Swimming", "Hvac service", "Doctoral dinner"] { #expect(FirstsBook.who(title) == nil, "\(title)") }
    }

    @Test func anotherChildsAppointmentIsntForTheseQuestions() throws {
        var book = FirstsBook.empty
        try book.ask("Naps?", to: .doctor, about: Self.ottilie.id, now: Self.now)
        let children = [Self.ottilie, Self.juno]
        func visit(_ who: String?, _ title: String = "Doctor") -> QuestionVisit? {
            book.visit(in: [Self.event(title, inDays: 1, who: who)], children: children, now: Self.now, calendar: Self.calendar)
        }
        #expect(visit("Juno") == nil && visit("Ottilie") != nil && visit(nil) != nil)
        // A grown-up's own, unless it names the child.
        #expect(visit("Sam") == nil && visit("Sam", "Doctor for Ottilie") != nil)
    }

    // MARK: A look back

    @Test func aYearAgoComesOnATapOrOnTheBirthday() throws {
        var book = FirstsBook.empty
        try book.add("Laughed at the dog", on: "2026-01-20", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        try book.add("First smile", on: "2025-01-10", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        try book.add("Took her first steps", on: Self.today, for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        try book.add("Juno's own", on: "2026-01-15", for: Self.juno.id, now: Self.now, calendar: Self.calendar)
        let back = book.lookBack(at: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        #expect(back.map(\.first.line) == ["Laughed at the dog", "First smile"] && back.map(\.when) == ["A year ago", "2 years ago"])

        let children = [Self.ottilie, Self.juno]
        func birthday(_ gifts: GiftBook = .empty, _ calendarBirthdays: [CalendarBirthday] = [], in book: FirstsBook) -> FamilyProfile? {
            book.birthday(among: children, gifts: gifts, calendarBirthdays: calendarBirthdays, now: Self.now, calendar: Self.calendar)
        }
        #expect(birthday(in: book) == nil, "Not without a birthday")
        let typed = GiftBook(people: [GiftPerson(name: "Ottilie", profileID: Self.ottilie.id, birthday: GiftBirthday(day: 15, month: 1))])
        #expect(birthday(typed, in: book)?.name == "Ottilie")
        #expect(birthday(.empty, [CalendarBirthday(title: "Tilly's birthday", date: Self.now)], in: book)?.name == "Ottilie")
        #expect(birthday(.empty, [CalendarBirthday(title: "Tilly's birthday", date: Self.now.addingTimeInterval(86_400))], in: book) == nil)
        book.dismiss(card: FirstsBook.birthdayKey(Self.ottilie.id, now: Self.now, calendar: Self.calendar), now: Self.now, calendar: Self.calendar)
        #expect(birthday(typed, in: book) == nil)
    }

    // MARK: The vault

    static func filled() throws -> Vault {
        var vault = Vault.fresh
        vault.profiles.people = [sam, ottilie]
        vault.profiles.owner = sam.id
        try vault.firsts.add("CANARY-line", words: "CANARY-words", on: today, for: ottilie.id, now: now, calendar: calendar)
        try vault.firsts.ask("CANARY-question", to: .doctor, about: ottilie.id, now: now)
        return vault
    }

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        let vault = try Self.filled()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().firsts == vault.firsts)
        #expect(Vault.fresh.firsts == .empty)
        json["firsts"] = nil
        #expect(try opened().firsts == .empty)
        json["firsts"] = "later"
        #expect(try opened().firsts == .empty)
        // One kept by a newer version, of a kind this one hasn't got, is kept as something else.
        json["firsts"] = ["firsts": [["id": UUID().uuidString, "childID": Self.ottilie.id.uuidString, "line": "Whistled", "day": Self.today, "kind": "music"]]] as [String: Any]
        let newer = try opened()
        #expect(newer.firsts.firsts.map(\.kind) == [.other] && newer.firsts.firsts.first?.line == "Whistled")
    }

    @Test func oneThatCannotBeReadIsNoticed() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.filled())) as? [String: Any])
        json["firsts"] = ["firsts": [["line": "No day"]], "questions": [], "putAway": []] as [String: Any]
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: json))
        #expect(read.lost == ["firsts"] && VaultLoss.sections["firsts"] != nil)
    }

    /// An encrypted copy carries them, since losing a phone shouldn't lose them.
    @Test func aCopyCarriesThemButNotWhatWasPutAway() throws {
        var vault = try Self.filled()
        vault.firsts.dismiss(card: "ask|doctor|2027-01-16", now: Self.now, calendar: Self.calendar)
        let copy = vault.forAnotherDevice()
        #expect(copy.firsts.firsts == vault.firsts.firsts && copy.firsts.questions == vault.firsts.questions && copy.firsts.putAway.isEmpty)
        #expect(Vault.fresh.restoring(copy).firsts.firsts == vault.firsts.firsts)
    }

    // MARK: Where it never goes

    @Test func notOutsideTheLockOnAnotherDeviceOrToAnApp() throws {
        var vault = try Self.filled()
        vault.briefing = BriefingSettings(level: .details)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let devices = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!outside.contains("CANARY") && !devices.contains("CANARY"))
        #expect(OwnDeviceSection(rawValue: "firsts") == nil && NeverOutside.Kind.allCases.contains(.firsts))
        // What a brain is shown of the family, at its fullest.
        let brief = ProfileBrief.items(vault.profiles, level: .full, now: Self.now, calendar: Self.calendar)
        #expect(!brief.isEmpty && brief.allSatisfy { !"\($0)".contains("CANARY") })
        // No tool adds, reads or changes one, and nothing is learned from them.
        #expect(ToolDescriptor.all.allSatisfy { !$0.id.lowercased().contains("first") && !$0.id.lowercased().contains("question") })
        #expect(LearningSource.allCases.allSatisfy { !$0.rawValue.lowercased().contains("first") })
        #expect(ConnectorManifest.all.allSatisfy { !$0.name.lowercased().contains("firsts") })
    }

    /// No brain, connector, home, Board, widget, notification, Siri intent or learning code so much as names them.
    @Test func nothingThatCouldSendOrShowThemNamesThem() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "ShareExtension", "Shared/Briefing", "Shared/Intents", "Shared/Brain", "Shared/Capture",
                                                            "Sources/InglenookCore/Briefing", "Sources/InglenookCore/Brain", "Sources/InglenookCore/Connector",
                                                            "Sources/InglenookCore/HomeLink", "Sources/InglenookCore/Shield", "Sources/InglenookCore/Skills",
                                                            "Sources/InglenookCore/Access", "Sources/InglenookCore/WebSearch", "Sources/InglenookCore/Egress"])
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") || $0.path.contains("ChildFrame") || $0.path.contains("HomeLink") }
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).filter { file in
            ["Scheduler", "Nudges", "DockedBoard", "HomeLink", "HomeExtras", "HomeControl", "OwnDevices", "WebSearch"].contains { file.path.contains($0) }
        }
        #expect(files.count > 60)
        for file in files {
            for word in ["FirstsBook", "vault.firsts", "ChildFirst", "ChildQuestion", "FirstsAsk", "FirstsWords", "FirstsView", "QuestionsView"] {
                #expect(!file.source.contains(word), "\(file.path) names \(word)")
            }
        }
        // And the code that keeps them asks no brain and sends nothing.
        for path in ["Shared/Model/AppModel+Firsts.swift", "Shared/Views/FirstsViews.swift", "Shared/Views/PlainPaper.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in ["GuardedHTTP", "InlineAsk", "ask(asked", "OnDeviceBrain", "remember(question", "UNUserNotification"] { #expect(!source.contains(word), "\(path): \(word)") }
        }
    }

    /// What is said is read here before a brain could be asked, and the turn goes no further.
    @Test func aTurnAboutThemStaysHere() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: app))
        let kept = try #require(say.range(of: "answerFirsts(asked")), asked = try #require(say.range(of: "try await ask(asked"))
        let web = try #require(say.range(of: "answerFromWeb(asked"))
        #expect(kept.lowerBound < asked.lowerBound && kept.lowerBound < web.lowerBound)
        // Not kept with the conversation, not handed to the Claude app, and not offered for another conversation.
        #expect(app.contains("sawHealth: result.sawHealth || result.sawMail || result.staysHere"))
        #expect(app.contains("exchanges.last(where: { !$0.pasted && $0.result?.staysHere != true })"))
        #expect(app.contains("guard vault.conversations.picksUp, !staysHere(question)"))
        let thread = KeptThread(touchedAt: Self.now, exchanges: [KeptExchange(question: "Ottilie took her first steps", reply: "Kept.", sawHealth: true)])
        #expect(thread.exchanges.isEmpty)
        // "Search the web" isn't offered under one.
        #expect(try OutsideClearingSourceTests.source("Shared/Views/AskView.swift").contains("exchange.result?.staysHere != true, !exchange.pasted, model.vault.webSearchOn"))
        // A Shortcut's words wait for a tap (rule 4).
        #expect(try OutsideClearingSourceTests.source("Shared/Model/AppModel+Firsts.swift").contains("if handedOver { return finish(FirstsWords.handedOver, .which(draft)) }"))
    }

    @Test func onlyOnAGrownUpsDevice() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Firsts.swift")
        #expect(app.contains("vault.profiles.ownerProfile?.stage != .child") && app.contains("state == .unlocked && isGrownUpsDevice"))
        for part in ["func changeFirsts(", "func questionsVisit(", "func birthdayLookBack("] {
            let body = try #require(OutsideClearingSourceTests.body(of: part, in: app))
            #expect(body.contains("guard mayKeepFirsts"), "\(part)")
        }
    }

    // MARK: Paper

    @Test func whatIsPrintedOrSharedLeavesOutJustMe() throws {
        var book = FirstsBook.empty
        try book.add("Took her first steps", words: "To Gran.", on: "2027-01-02", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        try book.add("Slept through", on: "2027-01-01", for: Self.ottilie.id, justMe: true, now: Self.now, calendar: Self.calendar)
        try book.add("Said duck", on: "2026-12-30", for: Self.ottilie.id, now: Self.now, calendar: Self.calendar)
        let text = FirstsWords.paper(FirstsWords.mayLeave(book.firsts(of: Self.ottilie.id)), name: "Ottilie", calendar: Self.calendar)
        #expect(text == "Ottilie\n\nWednesday 30 December 2026\nSaid duck\n\nSaturday 2 January 2027\nTook her first steps\nTo Gran.")
        // Only ever from the person's own tap.
        let views = try OutsideClearingSourceTests.source("Shared/Views/FirstsViews.swift")
        #expect(views.components(separatedBy: "ShareLink(").count == 2 && views.components(separatedBy: "PlainPaper.print(").count == 2)
    }
}
