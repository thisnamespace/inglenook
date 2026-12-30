import Foundation
import Testing
@testable import InglenookCore

/// "Sampleton is a place": a word web search's shield took for a name, put right by the user. Names and places
/// are invented, and nothing here is anyone's.
@Suite("Words that are places")
struct PlaceWordsTests {
    static let now = ShieldFamily.now

    /// Ella, a child, and Robin, whose device it is. Ottilie is in Gift ideas, and a calendar is Sam's.
    static func vault() throws -> Vault {
        var vault = Vault.fresh
        _ = try vault.profiles.addProfile(named: "Ella", stage: .child)
        let robin = try vault.profiles.addProfile(named: "Robin Pipwell")
        vault.profiles.owner = robin.id
        vault.profiles.homeArea = "Larch Grove"
        vault.gifts.people.append(GiftPerson(name: "Auntie Ottilie"))
        vault.personTags = ["calendar-1": "Sam"]
        return vault
    }

    static func clean(_ query: String, _ vault: Vault, pointing found: [ShieldFinding] = []) async -> ShieldOutcome {
        await WebSearchShield.clean(query, people: vault.webSearchPeople(query: query, now: now, calendar: ShieldFamily.calendar), places: vault.webSearchPlaces,
                                    now: now, calendar: ShieldFamily.calendar, ownWords: true, placeWords: vault.webSearchPlaceWords) { _ in ShieldModelResult(found: found) }
    }

    /// Why a search was held back, or nil when it wasn't.
    static func held(_ query: String, _ vault: Vault, pointing found: [ShieldFinding] = []) async -> ShieldBlock? {
        if case .blocked(let block) = await clean(query, vault, pointing: found) { return block }
        return nil
    }

    /// What was sent, or nil when it was held back.
    static func sent(_ query: String, _ vault: Vault, pointing found: [ShieldFinding] = []) async -> String? {
        if case .ready(let search) = await clean(query, vault, pointing: found) { return search.text }
        return nil
    }

    // MARK: Marking one

    /// Apple's on-device model can take a town for somebody.
    @Test func aPlaceTheModelTookForANameIsAskedAboutOnce() async throws {
        var vault = try Self.vault()
        let query = "Things to do in Sampleton?", found = [ShieldFinding("in Sampleton", .otherName)]
        let block = try #require(await Self.held(query, vault, pointing: found))
        #expect(block.fallback == nil && block.heldNames == ["Sampleton"])
        let words = vault.heldWords(block)
        #expect(words == [HeldWord(text: "Sampleton", refusal: nil)])
        #expect(PlaceWords.offer(words) == "If Sampleton is a place, tap to say so and I'll check the search again.")
        vault.markPlace("Sampleton")
        // Checked again from the start, and the next search doesn't ask.
        #expect(await Self.sent(query, vault, pointing: found) == query)
        #expect(await Self.sent("What's Sampleton's best cafe", vault, pointing: [ShieldFinding("Sampleton's", .otherName)]) == "What's Sampleton's best cafe")
    }

    /// Plain code can hear a place as a family name said slightly wrong.
    @Test func aPlaceNearAFamilyNameIsToo() async throws {
        var vault = try Self.vault()
        let query = "What's the weather in Elba today?"
        let block = try #require(await Self.held(query, vault))
        #expect(block.reason == .subjectHeldBack([.name]) && vault.heldWords(block) == [HeldWord(text: "Elba", refusal: nil)])
        vault.markPlace("elba")
        #expect(await Self.sent(query, vault) == query)
        // The family name itself is still taken out, beside the place and on its own.
        #expect(await Self.sent("goggles for Ella in Elba", vault) == "goggles for a child in Elba")
        #expect(await Self.held("What's the weather in Ella today?", vault) != nil)
    }

    @Test func onlyThatWordAndOnlyAsAName() async throws {
        var vault = try Self.vault()
        vault.markPlace("Sampleton")
        // Another word, a longer name with it in, and the same word pointed at as something else.
        #expect(await Self.held("Things to do in Thornbury?", vault, pointing: [ShieldFinding("Thornbury", .otherName)]) != nil)
        #expect(await Self.held("Who is Karen Sampleton?", vault, pointing: [ShieldFinding("Karen Sampleton", .otherName)]) != nil)
        #expect(await Self.held("Times for Sampleton?", vault, pointing: [ShieldFinding("Sampleton", .workplace)]) != nil)
        // Every other check still runs.
        #expect(await Self.held("opening times for Sampleton Primary", vault) != nil)
        let withoutThePhone = try #require(await Self.sent("cafes in Sampleton, call 07700 900123", vault))
        #expect(!withoutThePhone.contains("900123"))
    }

    // MARK: What can't be

    @Test func aNameTheFamilyKnowsCanNeverBeMarked() throws {
        var vault = try Self.vault()
        for name in ["Ella", "ella", "Ella's", "Ellas", "Robin", "Pipwell", "Port Ella", "Ottilie", "Sam"] {
            #expect(vault.placeRefusal(name) == .someonesName, "\(name)")
            vault.markPlace(name)
        }
        #expect(vault.placeWords == .none)
        #expect(PlaceWords.Refusal.someonesName.message(for: "Ella").contains("name of someone you know"))
    }

    @Test func aVisitorsNameCanNeverBeMarked() throws {
        var vault = try Self.vault()
        #expect(vault.placeRefusal("Percy") == nil)
        _ = try vault.visitors.add(named: "Uncle Percy", family: vault.familyNames)
        #expect(vault.placeRefusal("Percy") == .someonesName)
    }

    @Test func aNumberAnAddressAnEmailOrAPhoneNumberCanNeverBe() throws {
        var vault = try Self.vault()
        for detail in ["14 Larch Grove", "Larch Grove", "Sampleton 2", "LS6", "LS6 2QT", "07700 900123", "sam@example.com", "bram at example dot com",
                       "oh seven seven double oh nine double oh one two three", "Elm Road", "", "?"] {
            #expect(vault.placeRefusal(detail) == .detail, "\(detail)")
            vault.markPlace(detail)
        }
        #expect(vault.placeWords == .none)
    }

    @Test func aFamilyNameHeldBackSaysWhyAndOffersNothing() async throws {
        let vault = try Self.vault()
        let block = try #require(await Self.held("how much is it for Ella", vault))
        let words = vault.heldWords(block)
        #expect(words == [HeldWord(text: "Ella", refusal: .someonesName)] && PlaceWords.offer(words) == nil)
        // An address held back is no word at all here: the reason already says so.
        let address = try #require(await Self.held("What's the weather at 14 Larch Grove today?", vault))
        #expect(vault.heldWords(address).isEmpty)
    }

    /// Someone given the name later comes first: the word stops counting, though it is still listed.
    @Test func aNameAddedLaterWins() async throws {
        var vault = try Self.vault()
        vault.markPlace("Elba")
        #expect(vault.webSearchPlaceWords.words == ["Elba"])
        _ = try vault.profiles.addProfile(named: "Elba")
        #expect(vault.webSearchPlaceWords == .none && vault.placeWords.words == ["Elba"])
        #expect(await Self.held("What's the weather in Elba today?", vault) != nil)
    }

    // MARK: Where it counts

    /// A question to a brain off the device is labelled as before, for a name in the family and for one the
    /// on-device model points at.
    @Test func theCloudShieldNeverHearsOfIt() async throws {
        var vault = try Self.vault()
        vault.markPlace("Sampleton")
        let shield = try #require(vault.cloudShield(for: .claude, now: Self.now, calendar: ShieldFamily.calendar))
        let out = try await shield.clean(CloudWords(question: "Is Ella with Sampleton on Friday?")) { _ in ShieldModelResult(found: [ShieldFinding("Sampleton", .otherName)]) }
        #expect(!out.words.question.contains("Ella") && !out.words.question.contains("Sampleton"))
        let source = try OutsideClearingSourceTests.source("Sources/InglenookCore/Shield/CloudShield.swift")
        #expect(!source.lowercased().contains("placewords"))
    }

    /// The weather looks up a marked place as it did, and still holds back a family name.
    @Test func theWeatherHoldsBackOnlyTheFamilysNames() throws {
        var vault = try Self.vault()
        vault.markPlace("Elba")
        func read(_ text: String) -> WeatherAsk? {
            WeatherAsk.read(text, people: vault.webSearchPeople(query: text, now: Self.now, calendar: ShieldFamily.calendar), area: "", address: nil,
                            now: Self.now, calendar: ShieldFamily.calendar)
        }
        guard case .look(let question) = read("What's the weather in Elba today?") else {
            Issue.record("Elba was held back")
            return
        }
        #expect(question.place == "Elba")
        guard case .held(.name(_), home: _) = read("What's the weather in Ella today?") else {
            Issue.record("a family name was looked up")
            return
        }
    }

    // MARK: Kept

    @Test func theyAreKeptOnceAndCanBeDeleted() throws {
        var vault = try Self.vault()
        for word in ["Sampleton", "Market Sampleton", "sampleton"] { vault.markPlace(word) }
        #expect(vault.placeWords.words == ["sampleton", "Market Sampleton"])
        let opened = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(opened.placeWords == vault.placeWords)
        vault.placeWords.remove("Sampleton")
        #expect(vault.placeWords.words == ["Market Sampleton"])
        // Not in what your own devices send each other, and nothing outside the lock.
        #expect(OwnDeviceSection(rawValue: "placeWords") == nil)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains("Sampleton"))
    }

    @Test func anOlderVaultOpensWithNone() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        for value in [nil, "later", ["words": "later"]] as [Any?] {
            json["placeWords"] = value
            #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).placeWords == .none)
        }
        json["placeWords"] = ["words": ["Sampleton", 7, ""]] as [String: Any]
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).placeWords.words == ["Sampleton"])
    }
}
