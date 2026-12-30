import Foundation
import Testing
@testable import InglenookCore

/// Stories between two parents' phones, with a fake iCloud. Invented family: Sam and Alex, with Ella and Noah (rule 7).
@Suite("Stories, shared between the parents")
struct FamilyStoriesSharingTests {
    static let now = FamilyJoiningTests.now
    static let calendar = StickersTests.london
    static let today = "2027-01-15"

    struct Phone {
        var vault: Vault
        let client: FakeICloud.Client

        /// What `AppModel.syncFamily` does with them: share, sync, take in.
        mutating func sync(at date: Date = FamilyStoriesSharingTests.now) async {
            let people = FamilyAimPeople(vault.profiles), snapshot = vault.stories
            var family = vault.family!
            family.shareStories(snapshot, people: people, now: date)
            await family.sync(over: client, marks: .none, now: date)
            family.receiveStories(into: &vault.stories, sharedFrom: snapshot, people: people)
            vault.family = family
        }

        func id(_ name: String) -> UUID { vault.profiles.people.first { $0.name == name }!.id }

        mutating func start(_ title: String, of names: [String], isFamily: Bool = false) throws -> UUID {
            try vault.stories.start(title, of: names.map { id($0) }, isFamily: isFamily, profiles: vault.profiles, now: FamilyStoriesSharingTests.now).id
        }

        @discardableResult
        mutating func add(_ words: String, to story: UUID, justMe: Bool = false, picture: StoryPicture? = nil) throws -> UUID {
            let draft = StoryMoment.Draft(when: FamilyStoriesSharingTests.today, words: words, picture: picture, justMe: justMe)
            return try vault.stories.add(draft, to: story, now: FamilyStoriesSharingTests.now, calendar: FamilyStoriesSharingTests.calendar).id
        }

        var words: [String] { vault.stories.moments.map(\.words).sorted() }
        var titles: [String] { vault.stories.stories.map(\.title).sorted() }
    }

    static func later(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    static func phones(sharing: Bool = true) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client, _ owner: String) throws -> Phone {
            var vault = Vault.fresh
            vault.family = FamilyState(replica: replica)
            for member in replica.members { try FamilyMatch.add(member, to: &vault.profiles, now: now) }
            vault.profiles.owner = vault.profiles.people.first { $0.name == owner }?.id
            vault.family?.setSharingStories(sharing)
            return Phone(vault: vault, client: client)
        }
        return (try phone(joined.sam.replica, joined.sam.client, "Sam"), try phone(joined.alex.replica, joined.alex.client, "Alex"), joined.cloud)
    }

    static func settle(_ sam: inout Phone, _ alex: inout Phone) async {
        for _ in 0..<3 {
            await sam.sync()
            await alex.sync()
        }
    }

    static func sent(_ cloud: FakeICloud, _ phone: Phone) async throws -> [String: FamilyRecord] {
        try await FamilyWiringTests.openedRecords(cloud, with: phone.vault.family!).filter { $0.key.hasPrefix(SharedStories.prefix) }
    }

    @Test func aChildsStoryIsBothParents() async throws {
        var (sam, alex, _) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        try sam.add("Sang to the ducks", to: story)
        await Self.settle(&sam, &alex)
        #expect(alex.titles == ["Ella's story"] && alex.words == ["Sang to the ducks"])
        let theirs = try #require(alex.vault.stories.stories.first)
        #expect(theirs.people == [alex.id("Ella")] && theirs.fromOther && StoryRules.mayChange(theirs, profiles: alex.vault.profiles))
        // Both add to it, and nothing is lost.
        try alex.add("Waved at the bus", to: story)
        await Self.settle(&sam, &alex)
        #expect(sam.words == ["Sang to the ducks", "Waved at the bus"])
    }

    /// The picture stays on the phone it is on, and so does what is quiet, and who has died.
    @Test func aPictureNeverTravels() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        let ducks = try sam.add("Sang to the ducks", to: story, picture: StoryPicture(.photos, id: "CANARY-photo"))
        try sam.add("", to: story, picture: StoryPicture(.photos, id: "CANARY-only"))
        try sam.add("CANARY words", to: story, justMe: true)
        try sam.vault.stories.remember("CANARY name")
        sam.vault.stories.setQuiet(ducks, true, now: Self.now)
        await Self.settle(&sam, &alex)
        #expect(alex.words == ["Sang to the ducks"] && alex.vault.stories.moments[0].picture == nil && !alex.vault.stories.moments[0].isQuiet)
        #expect(alex.vault.stories.remembered.isEmpty)
        for (name, record) in try await Self.sent(cloud, sam) {
            #expect(!String(decoding: try record.encoded(), as: UTF8.self).contains("CANARY"), "\(name)")
        }
        // Reworded there, it keeps its picture here, and is still quiet.
        try alex.vault.stories.reword(ducks, "Sang to the swans", now: Self.later(2), calendar: Self.calendar)
        await Self.settle(&sam, &alex)
        let here = try #require(sam.vault.stories.moment(ducks))
        #expect(here.words == "Sang to the swans" && here.picture?.id == "CANARY-photo" && here.isQuiet)
    }

    @Test func anAdultsOwnStaysTheirsUntilTheyShareIt() async throws {
        var (sam, alex, cloud) = try await Self.phones()
        let mine = try sam.start("Sam's story", of: ["Sam"])
        try sam.add("Learned to juggle", to: mine)
        await Self.settle(&sam, &alex)
        let nothing = try await Self.sent(cloud, sam)
        #expect(alex.titles.isEmpty && nothing.isEmpty)
        try sam.vault.stories.change(mine, title: "Sam's story", justMe: false, now: Self.later(1))
        await Self.settle(&sam, &alex)
        #expect(alex.words == ["Learned to juggle"])
        let theirs = try #require(alex.vault.stories.stories.first)
        #expect(!StoryRules.mayChange(theirs, profiles: alex.vault.profiles))
        // Put away there, it stays away, and is taken from nobody.
        alex.vault.stories.delete(theirs.id)
        await Self.settle(&sam, &alex)
        #expect(alex.titles.isEmpty && sam.titles == ["Sam's story"] && sam.words == ["Learned to juggle"])
    }

    @Test func oneAboutAnotherAdultIsRefused() async throws {
        let (sam, _, _) = try await Self.phones()
        let replica = try #require(sam.vault.family?.replica), me = try #require(replica.memberID)
        let alex = try #require(replica.members.first { $0.role == .adult && $0.id != me }?.id)
        func decision(_ people: [UUID], isFamily: Bool = false) -> FamilyRuleDecision {
            let story = SharedStory(id: UUID(), whose: SharedStoryOf(memberIDs: people, isFamily: isFamily), title: "A story", from: nil, until: nil, chapters: [], at: Self.now)
            return FamilyShareGate.check(.stories(.story(story)), me: me, members: replica.members, choices: FamilySharingChoices(stories: true))
        }
        #expect(decision([alex]) != .allowed && decision([]) != .allowed)
        #expect(decision([me]) == .allowed && decision([], isFamily: true) == .allowed)
    }

    @Test func aHealthDetailStaysHere() async throws {
        var (sam, alex, _) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        try sam.add("Her eczema cleared up at last", to: story)
        try sam.add("Sang to the ducks", to: story)
        await Self.settle(&sam, &alex)
        #expect(alex.words == ["Sang to the ducks"] && sam.words.count == 2)
    }

    @Test func aDeleteGoesFromBothAndTakingAChildOutOfPeopleTakesNothing() async throws {
        var (sam, alex, _) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        let ducks = try sam.add("Sang to the ducks", to: story)
        try sam.add("Waved at the bus", to: story)
        await Self.settle(&sam, &alex)
        alex.vault.stories.takeOut(ducks)
        await Self.settle(&sam, &alex)
        #expect(sam.words == ["Waved at the bus"])
        alex.vault.profiles.people.removeAll { $0.name == "Ella" }
        await Self.settle(&sam, &alex)
        #expect(sam.words == ["Waved at the bus"] && alex.vault.stories.leftBehind(profiles: alex.vault.profiles).count == 1)
        sam.vault.stories.delete(story)
        await Self.settle(&sam, &alex)
        #expect(sam.titles.isEmpty && alex.words.count <= 1)
    }

    /// What was kept to the phone it was written on stays there, as that person's alone.
    @Test func aStoryDeletedThereLeavesWhatIsJustMeHere() async throws {
        var (sam, alex, _) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        try sam.add("Sang to the ducks", to: story)
        await Self.settle(&sam, &alex)
        try alex.add("Cried at the seagulls", to: story, justMe: true)
        await Self.settle(&sam, &alex)
        sam.vault.stories.delete(story)
        await Self.settle(&sam, &alex)
        #expect(sam.titles.isEmpty && sam.words.isEmpty)
        let kept = try #require(alex.vault.stories.story(story))
        #expect(alex.words == ["Cried at the seagulls"] && kept.justMe && !kept.fromOther)
    }

    /// A copy from last week lacks what was added since, and nobody deleted that.
    @Test func restoringAnOlderCopyTakesNothingFromTheOtherPhone() async throws {
        var (sam, alex, _) = try await Self.phones()
        let story = try sam.start("Ella's story", of: ["Ella"])
        try sam.add("Sang to the ducks", to: story)
        await Self.settle(&sam, &alex)
        let copy = sam.vault.forAnotherDevice()
        try sam.add("Waved at the bus", to: story)
        await Self.settle(&sam, &alex)
        sam.vault = sam.vault.restoring(copy)
        #expect(sam.words == ["Sang to the ducks"])
        await Self.settle(&sam, &alex)
        #expect(alex.words == ["Sang to the ducks", "Waved at the bus"] && sam.words == alex.words)
    }

    @Test func offOnEitherPhoneNothingGoes() async throws {
        var (sam, alex, cloud) = try await Self.phones(sharing: false)
        let story = try sam.start("Ella's story", of: ["Ella"])
        try sam.add("Sang to the ducks", to: story)
        await Self.settle(&sam, &alex)
        let nothing = try await Self.sent(cloud, sam)
        #expect(alex.titles.isEmpty && nothing.isEmpty)
    }

    /// Family itself can't be switched on in this build, whatever is chosen here, and a brain can never share one.
    @Test func itSitsBehindFamilysOwnSwitch() throws {
        #expect(!MultiDevice.inThisBuild && ConnectorManifest.manifest(for: .family).status == .planned)
        #expect(!FamilySharingChoices().stories && FamilyRules.mayShare(.story, by: .assistant) != .allowed)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(FamilyState(sharing: FamilySharingChoices(aims: true)))) as? [String: Any])
        object["sharing"] = ["aims": true]
        let back = try JSONDecoder().decode(FamilyState.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(back.sharing.aims && !back.sharing.stories && back.storiesKnown == nil)
    }
}
