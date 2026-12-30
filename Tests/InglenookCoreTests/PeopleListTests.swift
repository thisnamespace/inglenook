import Foundation
import Testing
@testable import InglenookCore

/// One list of people. A vault from before there was one is joined up without losing anyone or making two people one.
/// Every name is invented (rule 7).
@Suite("One list of people")
struct PeopleListTests {
    private static func reopened(_ vault: Vault) throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)) }

    private static func vault(_ people: [String], tags: [String: String]) throws -> Vault {
        var vault = Vault.fresh
        for name in people { try vault.profiles.addProfile(named: name) }
        vault.personTags = tags
        return vault
    }

    // MARK: Joining

    @Test func aNameOnACalendarBecomesAPerson() throws {
        var vault = try Self.vault(["Sam"], tags: ["a": "Ella", "b": "Sam", "c": "Ella"])
        let sam = vault.profiles.people[0]
        let changed = vault.joinPeople()
        #expect(changed && vault.profiles.people.map(\.name) == ["Sam", "Ella"])
        // The person there already is the same one, and the calendars are as they were.
        #expect(vault.profiles.people[0] == sam)
        #expect(vault.personTags == ["a": "Ella", "b": "Sam", "c": "Ella"])
        #expect(vault.calendars(of: vault.profiles.people[1].id) == ["a", "c"] && vault.person(ofCalendar: "b")?.id == sam.id)
        // Nobody has said whether Ella is an adult or a child, so People asks.
        #expect(vault.profiles.people[1].stageIsGuessed == true && sam.stageIsGuessed == nil)
        #expect(vault.everyone == ["Sam", "Ella"] && vault.calendarNameQuestions.isEmpty)
        // At every later unlock there is nothing to do.
        var again = try Self.reopened(vault)
        let twice = again.joinPeople()
        #expect(!twice && again == vault)
    }

    @Test func aPersonIsJoinedOnlyWhereItIsTheSameNameAndCouldBeNobodyElse() throws {
        var vault = try Self.vault(["Isabel", "Sam Okafor", "Zoe"], tags: ["a": "Izzy", "b": "Sam", "c": "Zoë", "d": " isabel "])
        let isabel = vault.profiles.people[0].id
        let added = vault.profiles.people[0].addAlsoCalled("Izzy")
        #expect(added)
        vault.joinPeople()
        // Capitals and spaces are the same name. A nickname, a first name and an accent may be someone else.
        #expect(vault.personTags["d"] == "Isabel")
        #expect(vault.profiles.people.count == 3)
        #expect(vault.calendarNameQuestions.map(\.name) == ["Izzy", "Sam", "Zoë"])
        #expect(vault.calendarNameQuestions[0].people == [isabel])
        #expect(vault.personTags["a"] == "Izzy" && vault.personTags["b"] == "Sam" && vault.personTags["c"] == "Zoë")
    }

    @Test func twoWhoCouldBothBeMeantAreAskedAbout() throws {
        var vault = try Self.vault(["Sam", "Sam Reed"], tags: ["a": "Sam"])
        vault.joinPeople()
        let question = try #require(vault.calendarNameQuestions.first)
        #expect(question.people == vault.profiles.people.map(\.id))
        let reed = vault.profiles.people[1].id
        try vault.answer("Sam", .person(reed))
        #expect(vault.personTags == ["a": "Sam Reed"] && vault.calendarNameQuestions.isEmpty)
        #expect(vault.profiles.people.map(\.name) == ["Sam", "Sam Reed"])
    }

    @Test func anAnswerIsKeptSoItIsAskedOnce() throws {
        var vault = try Self.vault(["Sam", "Sam Reed"], tags: ["a": "Sam", "b": "Family", "c": "Isabel", "d": "Sam and Isabel"])
        vault.joinPeople()
        #expect(vault.calendarNameQuestions.map(\.name) == ["Family", "Sam", "Sam and Isabel"])
        try vault.answer("Sam", .person(vault.profiles.people[0].id))
        try vault.answer("Family", .notOnePerson)
        try vault.answer("Sam and Isabel", .notOnePerson)
        vault = try Self.reopened(vault)
        vault.joinPeople()
        #expect(vault.calendarNameQuestions.isEmpty)
        // Nobody is made of a family, and the calendar keeps its name.
        #expect(vault.profiles.people.map(\.name) == ["Sam", "Sam Reed", "Isabel"])
        #expect(vault.personTags["b"] == "Family" && vault.everyone.contains("Family"))
    }

    /// What was said shows in What Inglenook knows, and can be asked again from there (rule 6).
    @Test func whatWasSaidAboutANameCanBeForgotten() throws {
        var vault = try Self.vault(["Sam", "Sam Reed"], tags: ["a": "Sam"])
        try vault.answer("Sam", .person(vault.profiles.people[0].id))
        #expect(vault.profiles.answeredNames == ["Sam"] && vault.calendarNameQuestions.isEmpty)
        vault.profiles.forgetAnsweredNames()
        #expect(vault.calendarNameQuestions.map(\.name) == ["Sam"] && vault.personTags == ["a": "Sam"])
        #expect(try OutsideClearingSourceTests.source("Shared/Views/ProfilesView.swift").contains("forgetAnsweredNames()"))
    }

    @Test func someoneNewWithTheSameFirstNameIsAddedOnlyWhenSaid() throws {
        var vault = try Self.vault(["Sam Reed"], tags: ["a": "Sam"])
        vault.joinPeople()
        #expect(vault.profiles.people.count == 1)
        try vault.answer("Sam", .someoneNew(.child))
        #expect(vault.profiles.people.map(\.name) == ["Sam Reed", "Sam"] && vault.profiles.people[1].stage == .child)
        #expect(vault.calendarNameQuestions.isEmpty && vault.person(ofCalendar: "a")?.name == "Sam")
    }

    @Test func aVisitorIsNeverMadeFamily() throws {
        var vault = try Self.vault([], tags: ["a": "Gran"])
        try vault.visitors.add(named: "Gran", kind: .grandparent)
        vault.joinPeople()
        #expect(vault.profiles.people.isEmpty && vault.calendarNameQuestions.map(\.name) == ["Gran"])
    }

    /// Someone this version couldn't read isn't someone missing: making them again would leave two.
    @Test func nobodyIsMadeWhilePeopleCouldntAllBeRead() throws {
        var vault = try Self.vault([], tags: ["a": "Ella"])
        vault.unreadSections = ["profiles"]
        let changed = vault.joinPeople()
        #expect(!changed && vault.profiles.people.isEmpty)
        #expect(vault.calendarNameQuestions.map(\.name) == ["Ella"])
    }

    @Test func aFullListLeavesTheNameToAskAbout() throws {
        var vault = try Self.vault((1...ProfileBook.maxProfiles).map { "Person\($0)" }, tags: ["a": "Ella"])
        vault.joinPeople()
        #expect(vault.profiles.people.count == ProfileBook.maxProfiles && vault.personTags == ["a": "Ella"])
        #expect(vault.calendarNameQuestions.map(\.name) == ["Ella"])
    }

    // MARK: Older vaults

    @Test func aVaultFromBeforeThereWasOneListOpens() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.vault(["Sam"], tags: ["a": "Ella"]))) as? [String: Any])
        var book = try #require(json["profiles"] as? [String: Any])
        // Neither field was there, and neither is written until it is used.
        #expect(book["answeredNames"] == nil)
        let people = try #require(book["people"] as? [[String: Any]])
        #expect(people[0]["stageIsGuessed"] == nil)
        var vault = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(vault.profiles.answeredNames.isEmpty)
        vault.joinPeople()
        #expect(vault.profiles.people.map(\.name) == ["Sam", "Ella"])
        // One that can't be read doesn't stop the vault opening.
        book["answeredNames"] = 7
        json["profiles"] = book
        let odd = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(odd.profiles.people.map(\.name) == ["Sam"] && odd.profiles.answeredNames.isEmpty)
    }

    /// The invented household's vault, as each older build wrote it: everyone is there after joining, with all they had.
    @Test func theHouseholdKeepsEveryone() throws {
        let saved = try FileManager.default.contentsOfDirectory(at: HouseholdTests.folder.appendingPathComponent("Vaults"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(!saved.isEmpty)
        for file in saved {
            let before = try JSONDecoder().decode(Vault.self, from: Data(contentsOf: file))
            var after = before
            after.joinPeople()
            for person in before.profiles.people { #expect(after.profiles.people.contains(person), "\(file.lastPathComponent): \(person.name)") }
            #expect(Set(after.personTags.keys) == Set(before.personTags.keys))
            #expect(after.stars == before.stars && after.checkIns == before.checkIns)
            for name in before.people { #expect(after.everyone.contains(name), "\(file.lastPathComponent): \(name)") }
        }
    }

    // MARK: One page each

    @Test func anotherNameGoesEverywhereTheyAre() throws {
        var vault = try Self.vault(["Ella", "Sam"], tags: ["a": "Ella", "b": "Sam"])
        let ella = vault.profiles.people[0].id
        vault.checkIns = [CheckIn(subject: .own(question: "Teeth?"), person: "Ella", start: 480, lastAsk: 540, created: Date(timeIntervalSince1970: 0))]
        vault.stars = StarBook(on: true, people: ["Ella"])
        let earned = vault.stars.award(for: "chore", person: "Ella", on: Date(timeIntervalSince1970: 1_800_000_000), calendar: Calendar(identifier: .gregorian))
        #expect(earned != nil)
        vault.stickers.setAsks(true, for: "Ella")
        vault.collections.collections = [ItemCollection(name: "Shells", owner: "Ella", profileID: ella)]
        vault.gifts.addPerson(named: "Ella", profiles: vault.profiles)
        try vault.renamePerson(ella, to: "Isabel")
        #expect(vault.personTags == ["a": "Isabel", "b": "Sam"] && vault.checkIns[0].person == "Isabel")
        #expect(vault.stars.people == ["Isabel"] && vault.stars.awards[0].person == "Isabel")
        #expect(vault.stickers.people == ["Isabel"] && vault.collections.collections[0].owner == "Isabel")
        #expect(vault.gifts.people.map(\.name) == ["Isabel"] && vault.calendars(of: ella) == ["a"])
        // Someone else's name is refused, and nothing changes.
        let before = vault
        #expect(throws: ProfileError.nameTaken("sam")) { try vault.renamePerson(ella, to: "sam") }
        #expect(throws: ProfileError.emptyName) { try vault.renamePerson(ella, to: "  ") }
        #expect(vault == before)
    }

    @Test func deletingSomeoneTakesTheirNameOffTheirCalendars() throws {
        var vault = try Self.vault(["Ella", "Sam"], tags: ["a": "Ella", "b": "Sam"])
        let ella = vault.profiles.people[0].id
        _ = vault.profiles.remove(ella)
        let taken = vault.takeNameOff("Ella")
        #expect(taken == ["a": "Ella"] && vault.personTags == ["b": "Sam"])
        // So the next unlock doesn't make them again.
        let changed = vault.joinPeople()
        #expect(!changed && vault.everyone == ["Sam"])
        // Never while someone else has the name.
        let kept = vault.takeNameOff("Sam")
        #expect(kept.isEmpty && vault.personTags == ["b": "Sam"])
    }

    @Test func aCalendarCalledMeGoesToWhoeverIsYou() throws {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        vault.personTags = ["a": "Me"]
        vault.joinPeople()
        #expect(vault.profiles.people.count == 1)
        let sam = try vault.profiles.addProfile(named: "Sam")
        vault.chooseOwner(sam.id)
        #expect(vault.personTags == ["a": "Sam"] && vault.profiles.people.map(\.name) == ["Sam"])
    }

    @Test func theFamilyWithNoGiftIdeasIsOfferedByName() throws {
        var vault = try Self.vault(["Ella", "Sam", "Robin"], tags: [:])
        vault.profiles.owner = vault.profiles.people[2].id
        vault.gifts.addPerson(named: "Sam", profiles: vault.profiles)
        #expect(vault.familyWithoutGifts.map(\.name) == ["Ella"])
    }

    // MARK: Where home is

    @Test func theTownComesFromTheAddressAndNeverTheStreet() {
        #expect(HomeArea.inAddress("14 Larch Grove, Sampleton, LS6 1AA") == "LS6")
        #expect(HomeArea.inAddress("14 Larch Grove, Sampleton") == "Sampleton")
        #expect(HomeArea.inAddress("14 Larch Grove, Sampleton, United Kingdom") == "Sampleton")
        for address in ["Flat 2, 14 Larch Grove", "The Barn, Larch Grove", "14 Larch Grove", "Sampleton", "", "LS6"] {
            #expect(HomeArea.inAddress(address) == nil, "\(address)")
        }
    }
}
