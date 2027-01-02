import Foundation
import Testing
@testable import InglenookCore

// Web search's shield. Every name, number and place here is invented (rule 7).

/// The invented family the cases in `scripts/shield/cases.txt` talk about.
enum ShieldFamily {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!

    static func person(_ name: String, _ stage: FamilyProfile.Stage, born: (Int, Int)? = nil, also: [String] = [],
                       likes: [String] = [], allergies: [String] = [], access: [String] = [], notes: String = "") -> FamilyProfile {
        var profile = FamilyProfile(name: name, stage: stage, birthMonth: born?.1, birthYear: born?.0,
                                    allergies: allergies.map { ProfileTag(text: $0) }, likes: likes.map { ProfileTag(text: $0) },
                                    access: access.map { ProfileTag(text: $0) }, notes: notes)
        profile.alsoCalled = also
        return profile
    }

    static let book = ProfileBook(people: [
        person("Samuel Okafor", .adult, born: (1984, 3), also: ["Sam", "Sammy"], likes: ["cycling"]),
        person("Rose Okafor", .adult, born: (1986, 5), also: ["Rosie"], likes: ["gardening"]),
        person("Isla Okafor", .child, born: (2017, 6), also: ["Izzy"], likes: ["swimming", "Lego", "drawing"],
               allergies: ["peanuts"], notes: "Goes to Hillside Primary"),
        person("William Okafor", .child, born: (2020, 2), also: ["Will", "Billy"], likes: ["dinosaurs"], access: ["ear defenders"]),
        person("Daisy Okafor", .child, born: (2014, 9), likes: ["horses"]),
        person("Theodore Okafor", .child, born: (2023, 1), also: ["Theo", "Teddy"], likes: ["trains"]),
        person("James Mensah", .adult, also: ["Grandad James"]),
        person("Aoife Brennan", .adult, born: (1990, 11), also: ["Eefa"])
    ], homeArea: "LS6")

    static let places = ["LS6", "14 Larch Grove, Leeds LS6 2QT"]

    static func people(level: CloudVisibility = .summary, query: String = "") -> [ShieldPerson] {
        ShieldPeople.make(book: book, otherNames: ["Priya"], level: level, query: query, now: now, calendar: calendar)
    }

    /// Every name and nickname as a word, folded.
    static let nameWords: Set<String> = {
        let all = book.people.flatMap { [$0.name] + $0.alsoCalled } + ["Priya"]
        // "Grandad" in "Grandad James" is a word, not a name.
        return Set(all.flatMap { SearchShield.words(in: $0) }.map(SearchShield.folded)).subtracting(["grandad"])
    }()

    static func scrub(_ text: String, ownWords: Bool = false) -> ShieldedText {
        SearchShield.scrub(text, people: people(query: text), places: places, now: now, calendar: calendar, ownWords: ownWords)
    }
}

struct ShieldCase {
    var text: String
    var gone: [String]
    var model: [String]
    var keep: [String]

    /// The cases file, shared with the Mac tool that measures Apple's on-device model.
    static let all: [ShieldCase] = {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("scripts/shield/cases.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).compactMap { line in
            let line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            func list(_ i: Int) -> [String] {
                guard parts.count > i else { return [] }
                return parts[i].split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            }
            return ShieldCase(text: parts[0], gone: list(1), model: list(2), keep: list(3))
        }
    }()
}

@Suite("Web search shield, step 1 and step 3")
struct SearchShieldTests {
    static func digits(_ text: String) -> String { text.filter(\.isNumber) }
    static func compact(_ text: String) -> String { SearchShield.folded(text).filter { !$0.isWhitespace } }

    /// What is wrong with one case's output, or nothing.
    static func problems(_ c: ShieldCase, _ output: String) -> [String] {
        var problems: [String] = []
        // Each word as written and without "'s", so "Sammie's" counts as "Sammie".
        let written = SearchShield.words(in: output).map(SearchShield.folded)
        let words = Set(written + written.map { SearchShield.stripPossessive($0, allowBareS: false).0 })
        let kept = Set(c.keep.flatMap { SearchShield.words(in: $0) }.map(SearchShield.folded))
        // A search the person typed keeps its health words, once nobody is named (rule 8, agreed 2 Jan 2027).
        for gone in c.gone where !SearchShield.hasPersonalHealth(gone) {
            let goneDigits = digits(gone)
            if goneDigits.count >= 4 {
                // Spoken digits are counted too, so "seven seven double oh" can't slip through as words.
                if digits(SearchShield.spokenDetailsWritten(output)).contains(goneDigits) { problems.append("kept \(gone)") }
            } else if gone.contains(where: \.isNumber) || gone.contains(" ") || gone.contains("@") {
                if compact(output).contains(compact(gone)) { problems.append("kept \(gone)") }
            } else if words.contains(SearchShield.folded(gone)) {
                problems.append("kept \(gone)")
            }
        }
        for word in words.intersection(ShieldFamily.nameWords).subtracting(kept) { problems.append("kept the name \(word)") }
        for keep in c.keep where !SearchShield.folded(output).contains(SearchShield.folded(keep)) { problems.append("lost \(keep)") }
        let found = SearchShield.check(output, people: ShieldFamily.people(), places: ShieldFamily.places,
                                       now: ShieldFamily.now, calendar: ShieldFamily.calendar, ownWords: true)
        if !found.isEmpty { problems.append("step 3 found \(found)") }
        return problems
    }

    @Test func atLeastTwoHundredInventedRequests() {
        #expect(ShieldCase.all.count >= 200)
    }

    @Test func noKnownNameOrContactDetailGetsThrough() {
        var failures: [String] = []
        for c in ShieldCase.all {
            // Every case is a search the user typed or said, so a price in it stays.
            let output = ShieldFamily.scrub(c.text, ownWords: true).text
            let found = Self.problems(c, output)
            if !found.isEmpty { failures.append("\"\(c.text)\" → \"\(output)\": \(found.joined(separator: ", "))") }
        }
        #expect(failures.isEmpty, Comment(rawValue: "\(failures.count) of \(ShieldCase.all.count):\n" + failures.joined(separator: "\n")))
    }

    @Test func stepThreePassesWhatStepOneMade() {
        for c in ShieldCase.all {
            let output = ShieldFamily.scrub(c.text).text
            #expect(SearchShield.check(output, people: ShieldFamily.people(), places: ShieldFamily.places,
                                       now: ShieldFamily.now, calendar: ShieldFamily.calendar).isEmpty, "\(c.text)")
        }
    }

    @Test func stepThreeFindsWhatStepOneTakesOut() {
        let people = ShieldFamily.people()
        func found(_ text: String) -> [ShieldDetail] {
            SearchShield.check(text, people: people, places: ShieldFamily.places, now: ShieldFamily.now, calendar: ShieldFamily.calendar)
        }
        #expect(found("goggles for Isla") == [.name])
        #expect(found("goggles for Isler") == [.name])
        #expect(found("plumbers near LS6 2QT") == [.postcode])
        #expect(found("call 07700 900123") == [.phone])
        #expect(found("mail info@example.com") == [.email])
        #expect(found("born 3 June 2017") == [.birthDate])
        #expect(found("account 31926819") == [.accountNumber])
        #expect(found("a locksmith for 9 Oak Road") == [.address])
        #expect(found("a 9-year-old who likes swimming") == [])
    }

    // MARK: Names

    @Test func oneLetterOffNeverReplacesAnOrdinaryWord() {
        let james = ShieldFamily.scrub("board games for James").text
        #expect(james.contains("games"))
        #expect(!james.contains("James"))
        #expect(ShieldFamily.scrub("Games Workshop paints for James").text.hasPrefix("Games Workshop"))
        let daisy = ShieldFamily.scrub("dairy free chocolate for Daisy").text
        #expect(daisy.contains("dairy"))
        #expect(!daisy.contains("Daisy"))
        #expect(ShieldFamily.scrub("Dairy Milk advent calendar").text == "Dairy Milk advent calendar")
        #expect(ShieldFamily.scrub("Isle of Wight ferry").text == "Isle of Wight ferry")
    }

    @Test func exactNamesAreAlwaysReplacedEvenOrdinaryWords() {
        // Rose is a name in this family, so "rose" goes wherever it is said, flower or not.
        let rose = ShieldFamily.scrub("a rose bush for Rose").text
        #expect(!SearchShield.words(in: rose).map(SearchShield.folded).contains("rose"))
        #expect(!SearchShield.words(in: ShieldFamily.scrub("will needs wellies").text).map(SearchShield.folded).contains("will"))
        #expect(!ShieldFamily.scrub("DAISY WANTS BOOTS").text.lowercased().contains("daisy"))
    }

    @Test func aNameHeardSlightlyWrongIsReplaced() {
        for heard in ["Isler", "Samual", "Willam", "Theodor", "Izzie", "Okafur", "Aoifa", "Priyah", "Brenan"] {
            let text = ShieldFamily.scrub("a present for \(heard)").text
            #expect(!text.contains(heard), "\(heard) → \(text)")
        }
    }

    @Test func aNameHeardAsAnOrdinaryWordIsLeftForStepTwo() {
        // Speech that turns Isla into "isle" can't be told from the word by plain code.
        #expect(ShieldFamily.scrub("Isle needs new goggles").text == "Isle needs new goggles")
    }

    @Test func possessivesKeepTheirShape() {
        #expect(ShieldFamily.scrub("Isla's school shoes").text == "The 9-year-old's school shoes")
        #expect(ShieldFamily.scrub("school shoes for Izzy").text == "school shoes for a 9-year-old")
        #expect(ShieldFamily.scrub("the Okafors' kettle").text == "the family's kettle")
        #expect(ShieldFamily.scrub("a rose bush").text == "a 40-year-old bush")
    }

    @Test func aSecondMentionIsShort() {
        #expect(ShieldFamily.scrub("a present for Isla, Izzy loves it").text
                == "a present for a 9-year-old who likes swimming and lego, the 9-year-old loves it")
    }

    @Test func theOwnersPlaceholderNameIsNotReplaced() {
        let book = ProfileBook(people: [FamilyProfile(name: "Me")])
        let people = ShieldPeople.make(book: book, level: .summary, query: "")
        #expect(people.isEmpty)
        #expect(SearchShield.scrub("find me trainers", people: people).text == "find me trainers")
    }

    // MARK: Descriptions

    @Test func aPersonIsDescribedNeverLabelled() {
        let people = ShieldFamily.people(query: "birthday present")
        let isla = people.first { $0.names.contains("Isla Okafor") }
        #expect(isla?.description == "a 9-year-old who likes swimming and lego")
        #expect(isla?.shortDescription == "the 9-year-old")
        #expect(!(isla?.description.contains("Child") ?? true))
        #expect(people.first { $0.names.contains("James Mensah") }?.description == "an adult")
        #expect(people.first { $0.names.contains("Theodore Okafor") }?.description == "a 3-year-old who likes trains")
        #expect(people.first { $0.names == ["Priya"] }?.description == "someone")
    }

    @Test func likesGoOnlyWhenTheyMatter() {
        let people = ShieldFamily.people(query: "school shoes")
        #expect(people.first { $0.names.contains("Isla Okafor") }?.description == "a 9-year-old")
    }

    @Test func belowAgesAndInterestsOnlyChildOrAdult() {
        let people = ShieldFamily.people(level: .none, query: "birthday present")
        #expect(people.first { $0.names.contains("Isla Okafor") }?.description == "a child")
        #expect(people.first { $0.names.contains("Samuel Okafor") }?.description == "an adult")
    }

    @Test func neverAllergiesAccessNeedsNotesOrSchool() {
        for person in ShieldFamily.people(level: .full, query: "birthday present ideas") {
            for word in ["peanut", "hillside", "primary", "ear defenders", "notes"] {
                #expect(!person.description.lowercased().contains(word))
            }
        }
    }

    @Test func aLikeWithANameOrDetailInItIsLeftOut() {
        let book = ProfileBook(people: [ShieldFamily.person("Isla Okafor", .child, born: (2017, 6),
                                                            likes: ["playing with Priya", "07700 900123", "swimming"])])
        let people = ShieldPeople.make(book: book, otherNames: ["Priya"], level: .summary, query: "present",
                                       now: ShieldFamily.now, calendar: ShieldFamily.calendar)
        #expect(people.first?.description == "a 9-year-old who likes swimming")
    }

    // MARK: Contact details

    @Test func spokenNumbersAreWrittenOnlyWhenTheyMakeANumber() {
        #expect(SearchShield.spokenDetailsWritten("oh seven seven double oh nine double oh one two three")
                == "07700900123")
        #expect(SearchShield.spokenDetailsWritten("one or two shoes") == "one or two shoes")
        #expect(SearchShield.spokenDetailsWritten("size 10 11 12 boots") == "size 10 11 12 boots")
    }

    @Test func aFutureDateStays() {
        #expect(ShieldFamily.scrub("book a table for 3 June 2027").text == "book a table for 3 June 2027")
    }

    @Test func everydaySearchesAreUntouched() {
        for text in ["any deals on air fryers", "B12 vitamins at Boots", "A4 paper 500 sheets cheapest",
                     "look up the M25 roadworks", "find me a 4 slice toaster under £40", "size 10 11 12 football boots"] {
            #expect(ShieldFamily.scrub(text, ownWords: true).text == text)
        }
    }

    @Test func removedKindsAreListed() {
        let result = ShieldFamily.scrub("Isla needs goggles, call 07700 900123 or email rose@example.com near LS6 2QT")
        #expect(result.removed == [.name, .postcode, .phone, .email])
        #expect(ShieldDetail.sentence(result.removed) == "a family name, a postcode, a phone number and an email address")
    }

    @Test func wordsLeftHangingAreTidied() {
        #expect(ShieldFamily.scrub("find me a window cleaner near LS6 2QT").text == "find me a window cleaner")
        #expect(ShieldFamily.scrub("what's on").text == "what's on")
    }

    // MARK: Nicknames in the profile

    @Test func alsoCalledIsKeptAndChecked() throws {
        var isla = FamilyProfile(name: "Isla", stage: .child)
        let added = isla.addAlsoCalled(" Izzy ")
        let twice = isla.addAlsoCalled("izzy")
        let ownName = isla.addAlsoCalled("Isla")
        let empty = isla.addAlsoCalled("")
        #expect(added && !twice && !ownName && !empty)
        #expect(isla.alsoCalled == ["Izzy"])
        let data = try JSONEncoder().encode(isla)
        #expect(try JSONDecoder().decode(FamilyProfile.self, from: data).alsoCalled == ["Izzy"])
        // A vault from before nicknames opens with none.
        let old = #"{"id":"6F1C8E0C-0D4B-4F5E-9C1A-2B3C4D5E6F70","name":"Isla"}"#
        #expect(try JSONDecoder().decode(FamilyProfile.self, from: Data(old.utf8)).alsoCalled == [])
    }
}

@Suite("Web search shield, the three steps together")
struct WebSearchShieldTests {
    actor Sends {
        var count = 0
        var texts: [String] = []
        func record(_ text: String) { count += 1; texts.append(text) }
    }

    static func clean(_ query: String, model: (@Sendable (String) async throws -> ShieldModelResult)?) async -> ShieldOutcome {
        await WebSearchShield.clean(query, people: ShieldFamily.people(query: query), places: ShieldFamily.places,
                                    now: ShieldFamily.now, calendar: ShieldFamily.calendar, model: model)
    }

    struct Refused: Error {}

    @Test func aGoodCleanIsSent() async throws {
        // "Ivy Lane" has no "school" for plain code to know it by; the model finds it.
        let outcome = await Self.clean("Ivy Lane uniform for Isla") { text in
            // The model sees family members only as "my child" or "a relative", never with an age.
            #expect(text == "Ivy Lane uniform for my child")
            return ShieldModelResult(found: [ShieldFinding("Ivy Lane", .school)])
        }
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == "school uniform for a 9-year-old")
        #expect(search.removed == [.name, .school])
        #expect(search.removed == [.name, .school])
        #expect(search.byModel)
        let sends = Sends()
        let sent = try await WebSearchShield.send(outcome) { search in await sends.record(search.text); return true }
        #expect(sent == true)
        #expect(await sends.count == 1)
    }

    @Test func nothingIsSentWithoutTheModel() async throws {
        let outcome = await Self.clean("goggles for Isla", model: nil)
        guard case .blocked(let block) = outcome else { Issue.record("sent"); return }
        #expect(block.reason == .modelUnavailable)
        #expect(block.spoken.hasSuffix("Skip it, or search anyway with names and contact details removed?"))
        let sends = Sends()
        let sent: Bool? = try await WebSearchShield.send(outcome) { _ in await sends.record(""); return true }
        #expect(sent == nil)
        #expect(await sends.count == 0)
    }

    @Test func nothingIsSentWhenTheModelFails() async throws {
        let outcome = await Self.clean("goggles for Isla") { _ in throw Refused() }
        guard case .blocked(let block) = outcome else { Issue.record("sent"); return }
        #expect(block.reason == .modelFailed)
        let sends = Sends()
        _ = try await WebSearchShield.send(outcome) { _ in await sends.record("") }
        #expect(await sends.count == 0)
    }

    @Test func theModelCanOnlyTakeWordsAway() async throws {
        // Words it "finds" that aren't in the search, or that would put a name back, change nothing.
        let outcome = await Self.clean("goggles for Isla") { _ in
            ShieldModelResult(found: [ShieldFinding("Isla", .otherName), ShieldFinding("Leeds Hillside Primary", .school),
                                      ShieldFinding("my child", .otherName), ShieldFinding("for", .other)])
        }
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == "goggles for a 9-year-old")
        #expect(search.removed == [.name])
    }

    @Test func nothingIsSentWhenTheModelFindsEverything() async throws {
        let outcome = await Self.clean("Ivy Lane") { _ in ShieldModelResult(found: [ShieldFinding("Ivy Lane", .workplace)]) }
        guard case .blocked(let block) = outcome else { Issue.record("sent"); return }
        #expect(block.reason == .nothingLeft)
        let sends = Sends()
        _ = try await WebSearchShield.send(outcome) { _ in await sends.record("") }
        #expect(await sends.count == 0)
    }

    @Test func takingDetailsOutReadsWell() {
        func take(_ text: String, _ found: [ShieldFinding]) -> String { WebSearchShield.removing(found, from: text).text }
        #expect(take("St Barnabas school jumper", [ShieldFinding("St Barnabas", .school)]) == "school jumper")
        #expect(take("Oakwood fees", [ShieldFinding("Oakwood", .school)]) == "school fees")
        #expect(take("Priya's birthday flowers", [ShieldFinding("Priya", .otherName)]) == "someone's birthday flowers")
        #expect(take("a 40-year-old works at Barclays, commuter bike", [ShieldFinding("Barclays", .workplace)])
                == "a 40-year-old works, commuter bike")
        #expect(take("insulin cool bag", [ShieldFinding("insulin", .health)]) == "cool bag")
        #expect(take("parking near Leeds General Infirmary", [ShieldFinding("near Leeds General Infirmary", .workplace)]) == "parking")
    }

    @Test func theLastCheckStopsWhatStepTwoPutTogether() async throws {
        // Two short numbers step 1 rightly leaves. The model takes out the word between them, and
        // the last check finds a phone number. No word was added, so only step 3 can catch it.
        let outcome = await WebSearchShield.clean("boots size 07700 Isobel 900123", people: [], now: ShieldFamily.now,
                                                  calendar: ShieldFamily.calendar) { _ in
            ShieldModelResult(found: [ShieldFinding("Isobel", .workplace)])
        }
        guard case .blocked(let block) = outcome else { Issue.record("sent"); return }
        #expect(block.reason == .stillFound([.phone]))
        let sends = Sends()
        _ = try await WebSearchShield.send(outcome) { _ in await sends.record("") }
        #expect(await sends.count == 0)
    }

    @Test func searchAnywaySendsOnlyPlainCodesClean() async throws {
        let outcome = await Self.clean("goggles for Isla, call 07700 900123", model: nil)
        let sends = Sends()
        _ = try await WebSearchShield.send(outcome, anyway: true) { search in
            #expect(!search.byModel)
            await sends.record(search.text)
        }
        #expect(await sends.texts == ["goggles for a 9-year-old"])
        for text in await sends.texts {
            #expect(SearchShield.check(text, people: ShieldFamily.people(), places: ShieldFamily.places,
                                       now: ShieldFamily.now, calendar: ShieldFamily.calendar).isEmpty)
        }
    }

    @Test func nothingLeftMeansNothingSentEvenAnyway() async throws {
        let outcome = await Self.clean("07700 900123", model: nil)
        guard case .blocked(let block) = outcome else { Issue.record("sent"); return }
        #expect(block.reason == .nothingLeft)
        #expect(block.fallback == nil)
        #expect(block.spoken.hasSuffix("Nothing was sent."))
        let sends = Sends()
        _ = try await WebSearchShield.send(outcome, anyway: true) { _ in await sends.record("") }
        #expect(await sends.count == 0)
    }

    @Test func aHealthWordTheModelFindsGoesUnlessItDescribesAThing() async {
        let outcome = await Self.clean("sensory toys for Daisy") { _ in ShieldModelResult(found: [ShieldFinding("sensory", .health)]) }
        guard case .ready(let search) = outcome else { Issue.record("blocked"); return }
        #expect(search.text == "toys for a 12-year-old who likes horses")
        #expect(search.removed == [.name, .health])
        #expect(WebSearchShield.isSomeones("nut allergy", in: "restaurant for my child's nut allergy"))
        #expect(WebSearchShield.isSomeones("a nut allergy", in: "food allergy restaurant for my child's nut allergy"))
        #expect(WebSearchShield.describesAThing("sensory", in: "sensory friendly cinema for my child"))
        #expect(WebSearchShield.describesAThing("sensory friendly", in: "sensory friendly cinema"))
        #expect(!WebSearchShield.describesAThing("sensory", in: "sensory toys"))
        #expect(!WebSearchShield.describesAThing("sensory", in: "my child's sensory friendly routine"))
    }
}

/// Web search's shield leaves a price the user typed or said in Ask, and takes out every other
/// amount of money (Michael's answer 96, 27 Dec 2026). Every name and figure is invented.
@Suite("Amounts in a web search")
struct SearchAmountTests {
    static func clean(_ query: String, ownWords: Bool) async -> ShieldOutcome {
        await WebSearchShield.clean(query, people: ShieldFamily.people(query: query), places: ShieldFamily.places,
                                    now: ShieldFamily.now, calendar: ShieldFamily.calendar, ownWords: ownWords) { _ in
            ShieldModelResult(found: [])
        }
    }

    @Test(arguments: ["wellies size 12 under £20", "Is £45 a good price for wellies?", "4 slice toaster under 40 quid",
                      "school shoes for a tenner"])
    func aPriceTypedInASearchStays(_ query: String) async throws {
        let outcome = await Self.clean(query, ownWords: true)
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == query.trimmingCharacters(in: .punctuationCharacters) || search.text == query)
        #expect(!search.removed.contains(.amount))
        #expect(SearchShield.check(search.text, people: [], ownWords: true).isEmpty)
    }

    /// A search from Siri, a Shortcut, the context or one a brain wrote: no amount goes, and the
    /// words that priced it go with it.
    @Test(arguments: [("wellies size 12 under £20", "wellies size 12"), ("4 slice toaster under 40 quid", "4 slice toaster"),
                      ("school trip coach hire about £1,250.50 Leeds", "school trip coach hire Leeds"),
                      ("raincoat for a tenner", "raincoat"), ("pay $40 for goggles", "pay for goggles")])
    func anyOtherAmountGoes(_ query: String, _ sent: String) async throws {
        let outcome = await Self.clean(query, ownWords: false)
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == sent)
        #expect(search.removed.contains(.amount))
        #expect(!search.text.contains(where: { "£$€".contains($0) }))
    }

    /// Step 3 finds an amount left in a search that isn't the user's own, so it never goes.
    @Test func stepThreeFindsAnAmount() {
        #expect(SearchShield.check("wellies under £20", people: []) == [.amount])
        #expect(SearchShield.check("wellies under £20", people: [], ownWords: true).isEmpty)
    }

    /// Weights and times are not amounts, in either.
    @Test func weightsAndTimesStay() {
        for text in ["a pound of mince", "2 pounds of potatoes", "swimming at 12.30", "size 10 11 12 football boots"] {
            #expect(ShieldFamily.scrub(text).text == text)
        }
    }
}
