import Foundation
import Testing
@testable import InglenookCore

/// One person who is in People twice is suggested, and joined only on a yes. Every name is invented (rule 7).
@Suite("The same person in People twice")
struct SamePersonTests {
    /// A new phone: "Me", and Robin and Ella from their calendars' names.
    private static func newPhone() throws -> (vault: Vault, me: UUID, robin: UUID, ella: UUID) {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        vault.personTags = ["a": "Robin", "b": "Robin", "c": "Ella"]
        vault.joinPeople()
        return (vault, try #require(vault.profiles.owner), try #require(vault.profiles.resolve("Robin")).id, try #require(vault.profiles.resolve("Ella")).id)
    }

    private static func vault(_ names: String...) throws -> Vault {
        var vault = Vault.fresh
        for name in names { try vault.profiles.addProfile(named: name) }
        return vault
    }

    // MARK: Suggesting

    @Test func aNewPhoneAsksWhichOneIsYou() throws {
        var (vault, me, robin, ella) = try Self.newPhone()
        #expect(vault.samePersonQuestions == [.you(me: me, choices: [ella, robin])])
        // The empty "Me" isn't shown as someone else meanwhile, and nobody has been joined.
        #expect(vault.peopleToList.map(\.name) == ["Ella", "Robin"] && vault.profiles.people.count == 3)
        #expect(vault.likelyYou(among: [robin, ella], clues: .none) == nil)
        // The device's own calendar says who it is likely to be.
        let clues = SamePersonClues(titles: [:], usualCalendars: ["a"])
        #expect(vault.likelyYou(among: [robin, ella], clues: clues) == robin)
        #expect(vault.whySame(me, robin, clues: clues) == "New events on this device go in Robin's calendar.")
        #expect(vault.whySame(me, ella, clues: clues) == nil)
        #expect(vault.likelyYou(among: [robin, ella], clues: SamePersonClues(titles: ["d": "ella.reed@example.com"], usualCalendars: ["d"])) == ella)
        // Two it could be is nobody in particular.
        #expect(vault.likelyYou(among: [robin, ella], clues: SamePersonClues(usualCalendars: ["a", "c"])) == nil)
        // A child isn't asked about beside an adult.
        let index = try #require(vault.profiles.people.firstIndex { $0.id == ella })
        vault.profiles.people[index].stage = .child
        vault.profiles.people[index].stageIsGuessed = nil
        #expect(vault.samePersonQuestions == [.you(me: me, choices: [robin])])
    }

    @Test func aNoIsRememberedAndCanBeForgotten() throws {
        var (vault, me, robin, ella) = try Self.newPhone()
        vault.keepApart(me, robin)
        vault.keepApart(ella, me)
        vault = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(vault.samePersonQuestions.isEmpty && vault.peopleToList.map(\.name) == ["Me", "Ella", "Robin"])
        #expect(vault.profiles.keptApartNames == ["Me and Robin", "Ella and Me"])
        vault.profiles.forgetAnsweredNames()
        #expect(vault.samePersonQuestions.count == 1)
    }

    @Test func namesThatCouldBeOnePersonAreSuggested() throws {
        for (one, other, asks) in [("Sam", "Sam Reed", true), ("Nick", "Nicholas", true), ("Nick Reed", "Nicholas Reed", true),
                                   ("Nick Reed", "Nicholas Okafor", false), ("Sam Reed", "Sam Okafor", false), ("Ella", "Percy", false)] {
            let vault = try Self.vault(one, other)
            #expect(!vault.samePersonQuestions.isEmpty == asks, "\(one) and \(other)")
            #expect(vault.profiles.people.count == 2)
        }
    }

    @Test func whatIsPlainlyTwoPeopleIsRefusedAndNeverSuggested() throws {
        func refusal(_ change: (inout Vault) -> Void) throws -> SamePersonProblem? {
            var vault = try Self.vault("Sam", "Sam Reed")
            change(&vault)
            let before = vault, ids = vault.profiles.people.map(\.id)
            #expect(vault.samePersonQuestions.isEmpty)
            var found: SamePersonProblem?
            do { try vault.join(ids[0], ids[1]) } catch { found = error as? SamePersonProblem }
            #expect(vault == before)
            return found
        }
        #expect(try refusal { $0.profiles.people[1].stage = .child } == .stages)
        #expect(try refusal { $0.profiles.people[0].birthYear = 1980; $0.profiles.people[1].birthYear = 1950 } == .birthdays)
        #expect(try refusal { $0.profiles.people[0].memberID = UUID(); $0.profiles.people[1].memberID = UUID() } == .family)
        #expect(try refusal { $0.unreadSections = ["profiles"] } == .unread)
        var vault = try Self.vault("Sam", "Sam Reed")
        for index in 0...1 { vault.profiles.people[index].notes = String(repeating: index == 0 ? "a" : "b", count: 150) }
        #expect(vault.whyNotSame(vault.profiles.people[0].id, vault.profiles.people[1].id) == .notes)
        #expect(vault.whyNotSame(vault.profiles.people[0].id, UUID()) == .gone)
    }

    // MARK: Joining

    @Test func youAndYourCalendarBecomeOne() throws {
        var (vault, me, robin, _) = try Self.newPhone()
        #expect(vault.ownerChange(joining: robin, me) == .free)
        #expect(vault.joinWords(robin, me)?.title == "Is Robin you?")
        try vault.join(robin, me)
        #expect(vault.profiles.people.map(\.name) == ["Robin", "Ella"] && vault.profiles.owner == me)
        #expect(vault.calendars(of: me) == ["a", "b"] && vault.samePersonQuestions.isEmpty && vault.calendarNameQuestions.isEmpty)
        #expect(vault.profiles.ownerProfile?.alsoCalled == [])
        // The next unlock doesn't make a second one again.
        var again = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        let changed = again.joinPeople()
        let isNew = again.profiles.ensureOwner()
        #expect(!changed && !isNew && again.profiles.people.count == 2)
    }

    @Test func somethingAlreadyFilledInUnderMeIsKept() throws {
        var (vault, me, robin, _) = try Self.newPhone()
        try vault.profiles.addTag("running", to: .likes, for: me)
        try vault.profiles.addTag("nuts", to: .allergies, for: robin)
        try vault.profiles.addTag("Running", to: .likes, for: robin)
        // Filled in, it shows, it is still asked about, and changing who you are asks the phone's owner.
        #expect(vault.peopleToList.count == 3 && vault.samePersonQuestions.count == 1)
        #expect(vault.ownerChange(joining: me, robin) == .asksOwner)
        try vault.join(me, robin)
        let you = try #require(vault.profiles.ownerProfile)
        #expect(you.name == "Robin" && you.likes.map(\.text) == ["running"] && you.allergies.map(\.text) == ["nuts"])
    }

    /// Everything either had is the one person's, wherever it is kept, and Undo gives each theirs back.
    @Test func everythingFollowsAndUndoPutsItBack() throws {
        var vault = try Self.vault("Sam", "Sam Reed", "Ella")
        let sam = vault.profiles.people[0].id, reed = vault.profiles.people[1].id, ella = vault.profiles.people[2].id
        vault.profiles.people[0].noKnownAllergies = true
        try vault.profiles.addTag("eggs", to: .allergies, for: reed)
        vault.personTags = ["a": "Sam", "b": "Sam Reed", "c": "Ella"]
        vault.meals.plan.set([Dish(title: "Soup", eaters: [sam, reed, ella], portions: [sam: 1, reed: 2, ella: 0.5]), Dish(title: "Pie", eaters: [reed])],
                             on: "2027-01-04", at: .dinner)
        let food = PersonTracking(picks: [], sources: [GoodSource.allCases[0]])
        vault.meals.tracking.set(food, for: vault.profiles.people[1])
        var outing = Outing(place: OutingPlace(name: "Larch Wood", kind: .allCases[0]), day: "2026-12-05", who: [reed, sam, ella])
        outing.rate(.loved, for: reed)
        vault.outings.set(outing)
        vault.gifts = GiftBook(people: [GiftPerson(name: "Sam", profileID: sam), GiftPerson(name: "Sam Reed", profileID: reed, birthday: GiftBirthday(day: 3, month: 4))], ideas: [])
        vault.gifts.ideas = [GiftIdea(personID: vault.gifts.people[0].id, what: "Scarf"), GiftIdea(personID: vault.gifts.people[1].id, what: "Lamp")]
        vault.eventOwners.set(reed, for: "event", wholeSeries: true)
        vault.storyFriends.setLeaveOut(["storms"], for: sam)
        vault.storyFriends.setLeaveOut(["spiders"], for: reed)
        vault.storyFriends.setLeaveOut(["dogs"], for: ella)
        vault.stars = StarBook(on: true, people: ["Sam", "Sam Reed"])
        vault.wishes.add("Kite", for: reed)
        let before = vault

        let joined = try vault.join(reed, sam)
        #expect(joined.person == sam && vault.profiles.people.map(\.name) == ["Sam", "Ella"])
        let one = vault.profiles.people[0]
        #expect(one.alsoCalled == ["Sam Reed"] && one.allergies.map(\.text) == ["eggs"] && !one.noKnownAllergies)
        #expect(vault.personTags == ["a": "Sam", "b": "Sam", "c": "Ella"])
        let dishes = vault.meals.plan.meals[0].dishes
        #expect(dishes[0].eaters == [sam, ella] && dishes[0].portions == [sam: 1, ella: 0.5] && dishes[1].eaters == [sam])
        #expect(vault.meals.tracking.tracking(for: one).sources == food.sources)
        #expect(vault.outings.outings[0].who == [sam, ella] && vault.outings.outings[0].rating(for: sam) == .loved)
        #expect(vault.gifts.people.count == 1 && vault.gifts.people[0].birthday?.day == 3 && vault.gifts.ideas(for: vault.gifts.people[0].id).map(\.what) == ["Scarf", "Lamp"])
        #expect(vault.eventOwners.entry(for: "event")?.profile == sam && vault.stars.people == ["Sam"])
        #expect(Set(vault.storyFriends.leaveOut[sam] ?? []) == ["storms", "spiders"] && vault.storyFriends.leaveOut[ella] == ["dogs"])
        #expect(vault.wishes.open(for: sam).map(\.what) == ["Kite"])
        // Nothing anywhere still names who has gone.
        #expect(!String(decoding: try JSONEncoder().encode(vault), as: UTF8.self).contains(reed.uuidString))

        // Something else changed meanwhile stays. Something of theirs that changed refuses, and changes nothing.
        vault.readAnswersAloud.toggle()
        var changed = vault
        changed.personTags["z"] = "Ella"
        let held = changed
        #expect(throws: SamePersonProblem.changedSince) { try changed.undo(joined) }
        #expect(changed == held)
        try vault.undo(joined)
        #expect(vault.readAnswersAloud != before.readAnswersAloud)
        vault.readAnswersAloud.toggle()
        #expect(vault == before)
    }

    @Test func sizesOfBothAreKeptOnce() throws {
        var vault = try Self.vault("Sam", "Sam Reed")
        for index in 0...1 { vault.profiles.people[index].stage = .child }
        let sam = vault.profiles.people[0].id, reed = vault.profiles.people[1].id
        let now = Date(timeIntervalSince1970: 1_800_000_000), calendar = Calendar(identifier: .gregorian)
        vault.house.changeClothes {
            $0.note("9", what: WornSize.shoes, for: reed, now: now, calendar: calendar)
            $0.note("Age 5", what: WornSize.coat, for: reed, now: now, calendar: calendar)
            $0.note("10", what: WornSize.shoes, for: sam, now: now, calendar: calendar)
        }
        try vault.join(sam, reed)
        let clothes = vault.house.clothes.child(sam)
        #expect(vault.house.clothes.children.count == 1 && clothes.sizes.count == 2)
        #expect(clothes.size(WornSize.shoes)?.size.contains("10") == true && clothes.size(WornSize.coat) != nil)
    }

    /// What someone marked Only me comes into view only for the phone's owner, who has agreed.
    @Test func whatIsOnlyMeStaysOutOfSightUntilItIsYou() throws {
        var vault = try Self.vault("Sam", "Sam Reed", "Robin")
        let sam = vault.profiles.people[0].id, reed = vault.profiles.people[1].id
        vault.profiles.owner = reed
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        try vault.firsts.ask("Ask about sleep", to: .allCases[0], justMe: true, now: now)
        vault.chooseOwner(vault.profiles.people[2].id)
        #expect(vault.keepsAside(for: reed) && vault.firsts.questions.isEmpty)
        // Between two others it stays aside.
        var others = vault
        try others.join(sam, reed)
        #expect(others.firsts.questions.isEmpty && others.keepsAside(for: sam))
        // As you, it takes the phone's owner, and says so first.
        vault.profiles.owner = sam
        #expect(vault.ownerChange(joining: sam, reed) == .asksOwner)
        #expect(vault.joinWords(sam, reed)?.message.contains("marked Only me will show here") == true)
        try vault.join(sam, reed)
        #expect(vault.firsts.questions.count == 1)
    }

    // MARK: Calendars

    @Test func calendarsNamedByAnEmailOrAnotherNameAreOffered() throws {
        var vault = try Self.vault("Robin", "Ella")
        vault.profiles.people[0].alsoCalled = ["Robin Reed"]
        let found = vault.peopleFound(in: ["a": "robin.reed@example.com", "b": "Robin Reed", "c": "Ella", "d": "team@example.com", "e": "Football"])
        #expect(found.map(\.name) == ["Ella", "Robin"] && found[1].calendars == ["a", "b"] && found[1].person == vault.profiles.people[0].id)
        // An offer, and nothing more.
        #expect(vault.personTags.isEmpty)
    }

    @Test func someoneFoundInTheCalendarsCanBeYou() throws {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        let found = try #require(vault.peopleFound(in: ["a": "Robin"]).first)
        #expect(vault.mayFindYou)
        try vault.addAsYou(found)
        #expect(vault.profiles.people.map(\.name) == ["Robin"] && vault.profiles.ownerProfile?.name == "Robin" && !vault.mayFindYou)
        #expect(vault.personTags == ["a": "Robin"])
    }

    /// The invented household, as each older build wrote it, joins with nothing lost.
    @Test func theHouseholdCanBeJoined() throws {
        let saved = try FileManager.default.contentsOfDirectory(at: HouseholdTests.folder.appendingPathComponent("Vaults"), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        #expect(!saved.isEmpty)
        for file in saved {
            let before = try JSONDecoder().decode(Vault.self, from: Data(contentsOf: file))
            let adults = before.profiles.people.filter { $0.stage == .adult }
            guard adults.count > 1, before.whyNotSame(adults[0].id, adults[1].id) == nil else { continue }
            var after = before
            let joined = try after.join(adults[0].id, adults[1].id)
            #expect(after.profiles.people.count == before.profiles.people.count - 1, "\(file.lastPathComponent)")
            try after.undo(joined)
            #expect(after == before, "\(file.lastPathComponent)")
        }
    }
}
