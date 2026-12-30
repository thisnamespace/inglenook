import Foundation
import Testing
@testable import InglenookCore

/// What is marked Just me, when the vault becomes someone else's. Invented family: Sam and Robin, with Ella (rule 7).
@Suite("Just me, and whose it is")
struct JustMeAsideTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let sam = FamilyProfile(name: "Sam"), robin = FamilyProfile(name: "Robin")
    static let ella = FamilyProfile(name: "Ella", stage: .child)

    /// Sam's phone: a first, a question and a story of each sort, one of them Just me.
    static func samsPhone() throws -> Vault {
        var vault = Vault.fresh
        vault.profiles.people = [sam, robin, ella]
        vault.profiles.owner = sam.id
        try vault.firsts.add("Sang to the ducks", on: "2027-01-10", for: ella.id, now: now, calendar: calendar)
        try vault.firsts.add("CANARY first", on: "2027-01-11", for: ella.id, justMe: true, now: now, calendar: calendar)
        try vault.firsts.ask("CANARY question", to: .doctor, about: ella.id, justMe: true, now: now)
        let ellas = try vault.stories.start("Ella's story", of: [ella.id], profiles: vault.profiles, now: now)
        try vault.stories.add(StoryMoment.Draft(when: "2027-01-10", words: "Waved at the bus"), to: ellas.id, now: now, calendar: calendar)
        try vault.stories.add(StoryMoment.Draft(when: "2027-01-11", words: "CANARY moment", justMe: true), to: ellas.id, now: now, calendar: calendar)
        let own = try vault.stories.start("CANARY story", of: [sam.id], profiles: vault.profiles, now: now)
        try vault.stories.add(StoryMoment.Draft(when: "2027-01-12", words: "CANARY in it"), to: own.id, now: now, calendar: calendar)
        return vault
    }

    /// Every word of the firsts and the stories that a screen or an answer could read.
    static func read(_ vault: Vault) -> Set<String> {
        let firsts = vault.firsts, stories = vault.stories
        return Set(firsts.firsts.map { $0.line } + firsts.questions.map { $0.text } + stories.stories.map { $0.title } + stories.moments.map { $0.words })
    }

    static let shared: Set<String> = ["Sang to the ducks", "Ella's story", "Waved at the bus"]

    @Test func aCopyOpenedBySomeoneElseKeepsItOutOfSight() throws {
        let sams = try Self.samsPhone(), copy = sams.forAnotherDevice()
        #expect(copy.forAnotherDevice() == copy)
        var phone = Vault.fresh
        phone.profiles.ensureOwner(now: Self.now)
        phone = phone.restoring(copy)
        #expect(Self.read(phone) == Self.shared)
        #expect(phone.justMeAside.map { $0.name } == ["Sam"])
        // Robin says who they are, and nobody can claim what is known to be Sam's.
        phone.chooseOwner(Self.robin.id)
        phone.claimJustMe()
        #expect(Self.read(phone) == Self.shared && phone.justMeAside.count == 1)
        // It was Sam's new phone all along: all of it is back.
        phone.chooseOwner(Self.sam.id)
        #expect(Self.read(phone) == Self.read(sams) && phone.justMeAside.isEmpty)
        phone.chooseOwner(Self.robin.id)
        #expect(Self.read(phone) == Self.shared)
    }

    @Test func yourOwnCopyComesBackWhole() throws {
        let sams = try Self.samsPhone()
        let back = sams.restoring(sams.forAnotherDevice())
        #expect(Self.read(back) == Self.read(sams) && back.justMeAside.isEmpty)
        // Through the file as well, with nothing taken for lost.
        let sealed = try VaultBackup.seal(sams, passphrase: "correct horse battery", rounds: 1_000)
        let opened = try VaultBackup.open(sealed, passphrase: "correct horse battery")
        #expect(Self.read(opened) == Self.shared && Self.read(sams.restoring(opened)) == Self.read(sams))
    }

    /// A copy from before the writer was noted has nobody's name on them, so it asks.
    @Test func anOlderCopyAsksWhoseTheyAre() throws {
        let sams = try Self.samsPhone()
        var older = sams
        older.profiles.owner = nil
        var phone = sams.restoring(older)
        #expect(Self.read(phone) == Self.shared)
        #expect(phone.justMeAside.map { $0.person } == [nil])
        phone.claimJustMe()
        #expect(Self.read(phone) == Self.read(sams) && phone.justMeAside.isEmpty)
    }

    /// The "Me" every phone starts with was this person all along.
    @Test func pickingYourselfHidesNothing() throws {
        var vault = Vault.fresh
        vault.profiles.people = [Self.sam, Self.ella]
        vault.profiles.ensureOwner(now: Self.now)
        try vault.firsts.add("Took a step", on: "2027-01-10", for: Self.ella.id, justMe: true, now: Self.now, calendar: Self.calendar)
        vault.chooseOwner(Self.sam.id)
        #expect(Self.read(vault) == ["Took a step"] && vault.justMeAside.isEmpty)
    }

    @Test func deletingAStoryLeavesWhatSomeoneElseKeptInIt() throws {
        var phone = try Self.samsPhone()
        phone.chooseOwner(Self.robin.id)
        let story = try #require(phone.stories.stories.first)
        phone.stories.delete(story.id)
        phone.firsts.deleteAll()
        #expect(Self.read(phone).isEmpty && phone.justMeAside.count == 1)
        phone.chooseOwner(Self.sam.id)
        let back = try #require(phone.stories.story(story.id))
        #expect(back.justMe && phone.stories.moments(in: nil, of: story.id).map { $0.words } == ["CANARY moment"])
        #expect(Self.read(phone) == ["CANARY first", "CANARY question", "Ella's story", "CANARY moment", "CANARY story", "CANARY in it"])
        // Deleted on its own, it is gone.
        phone.chooseOwner(Self.robin.id)
        phone.deleteJustMeAside()
        phone.chooseOwner(Self.sam.id)
        #expect(Self.read(phone).isEmpty)
    }

    @Test func aFirstMadeJustMeTakesItsMomentWithIt() throws {
        var vault = try Self.samsPhone()
        let story = try #require(vault.stories.stories.first), first = try #require(vault.firsts.firsts.first)
        let suggestions = vault.stories.suggestions(for: story.id, from: vault.storyHoldings, now: Self.now, calendar: Self.calendar)
        for suggestion in suggestions { try vault.stories.keep(suggestion, in: story.id, now: Self.now) }
        let source = "first|" + first.id.uuidString
        let before = try #require(vault.stories.moments.first { $0.source == source })
        #expect(!before.justMe)
        var book = vault.firsts
        try book.change(first.id, line: first.line, words: first.words, on: first.day, kind: first.kind, for: first.childID, justMe: true, now: Self.now,
                        calendar: Self.calendar)
        vault.setFirsts(book, now: Self.now)
        let after = try #require(vault.stories.moments.first { $0.source == source })
        #expect(after.justMe && after.at > before.at)
        #expect(vault.stories.moments.contains { $0.words == "Waved at the bus" && !$0.justMe })
    }

    // MARK: What else a copy and a part that can't be read leave

    @Test func aCopyBringsNoSwitchForAHome() {
        var vault = Vault.fresh
        for id in [ConnectorID.homeLink, .homeControl, .homeAbilities] { vault.policy.set(Grant(access: .readWrite), for: id) }
        let restored = Vault.fresh.restoring(vault)
        for id in [ConnectorID.homeLink, .homeControl, .homeAbilities] { #expect(restored.policy.grant(for: id) == .off, "\(id)") }
    }

    @Test func aLimitThatCannotBeReadIsNoticedAndTheOthersHold() throws {
        var vault = Vault.fresh
        vault.costs.setLimits(CostLimits(month: 5_000_000), for: .claude)
        vault.costs.setLimits(CostLimits(month: 7_000_000), for: .gemini)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        var costs = try #require(json["costs"] as? [String: Any]), limits = try #require(costs["limits"] as? [String: Any])
        limits[BrainKind.gemini.rawValue] = ["month": ["later": true]]
        costs["limits"] = limits
        json["costs"] = costs
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: json))
        #expect(read.vault.costs.limits(for: .claude).month == 5_000_000)
        #expect(read.lost == ["costs"] && VaultLoss.sections["costs"] == "Spending limits")
        for part in ["sizing", "placeWords", "whatIUse"] { #expect(VaultLoss.sections[part] != nil, "\(part)") }
        var opened = read.vault
        opened.unreadSections = read.lost
        #expect(!opened.readsAll(of: "stories", "costs") && opened.readsAll(of: "stories", "profiles"))
    }

    // MARK: Changing who you are

    /// A phone just set up, with "Me" as Inglenook made it and the family's names added.
    static func freshPhone() -> Vault {
        var phone = Vault.fresh
        phone.profiles.ensureOwner(now: now)
        phone.profiles.people += [sam, robin, ella]
        return phone
    }

    @Test func sayingWhoYouAreOnANewPhoneNeedsNoCheckAndOnlyOnce() {
        var phone = Self.freshPhone()
        #expect(phone.ownerChange(to: Self.robin.id) == .free)
        phone.chooseOwner(Self.robin.id)
        #expect(phone.ownerChange(to: Self.sam.id) == .asksOwner)
        #expect(phone.ownerChange(to: Self.ella.id) == .asksOwner)
        // Yourself again, and nobody at all, change nothing.
        #expect(phone.ownerChange(to: Self.robin.id) == .nothing)
        #expect(phone.ownerChange(to: UUID()) == .nothing)
    }

    @Test func anythingMarkedJustMeAsksFirstWhoeverYouAre() throws {
        var first = Self.freshPhone()
        try first.firsts.add("Clapped", on: "2027-01-10", for: Self.ella.id, now: Self.now, calendar: Self.calendar)
        #expect(!first.holdsJustMe && first.ownerChange(to: Self.sam.id) == .free)
        try first.firsts.add("Said moon", on: "2027-01-11", for: Self.ella.id, justMe: true, now: Self.now, calendar: Self.calendar)
        #expect(first.holdsJustMe && first.ownerChange(to: Self.sam.id) == .asksOwner)

        var question = Self.freshPhone()
        try question.firsts.ask("Is it a cold?", to: .doctor, about: Self.ella.id, justMe: true, now: Self.now)
        #expect(question.ownerChange(to: Self.sam.id) == .asksOwner)

        // Out of sight counts too: a copy of Sam's opened on a new phone.
        var copy = Vault.fresh
        copy.profiles.ensureOwner(now: Self.now)
        copy = copy.restoring(try Self.samsPhone().forAnotherDevice())
        #expect(copy.holdsJustMe && !copy.justMeAside.isEmpty)
        #expect(copy.ownerChange(to: Self.sam.id) == .asksOwner && copy.ownerChange(to: Self.robin.id) == .asksOwner)
    }

    @Test func aMeWithAnythingInItOrNobodyMarkedAsksFirst() throws {
        var renamed = Self.freshPhone()
        let me = try #require(renamed.profiles.owner)
        let index = try #require(renamed.profiles.people.firstIndex { $0.id == me })
        renamed.profiles.people[index].name = "Juno"
        #expect(renamed.ownerChange(to: Self.sam.id) == .asksOwner)
        // Your own profile deleted leaves nobody marked. Picking someone else then still asks.
        var gone = Self.freshPhone()
        gone.chooseOwner(Self.sam.id)
        _ = gone.profiles.remove(Self.sam.id)
        gone.profiles.owner = nil
        #expect(gone.ownerChange(to: Self.robin.id) == .asksOwner)
    }

    @Test func deletingYourOwnProfileAsksFirstAndAnyoneElsesDoesNot() throws {
        var phone = Self.freshPhone()
        let me = try #require(phone.profiles.owner)
        #expect(phone.ownerChange(deleting: me) == .free)
        #expect(phone.ownerChange(deleting: Self.sam.id) == .nothing && phone.ownerChange(deleting: UUID()) == .nothing)
        phone.chooseOwner(Self.ella.id)
        #expect(phone.ownerChange(deleting: Self.ella.id) == .asksOwner)
        #expect(phone.ownerChange(deleting: Self.sam.id) == .nothing)
    }

    /// Your profile deleted, what you marked Just me is out of sight for whoever is next, and Undo brings it back.
    @Test func deletingYourOwnProfilePutsYoursAside() throws {
        let whole = try Self.samsPhone()
        var phone = whole
        let gone = phone.profiles.remove(Self.sam.id)
        let removed = try #require(gone)
        phone.settleDeletedOwner()
        #expect(phone.profiles.owner == nil && Self.read(phone) == Self.shared)
        var undone = phone
        undone.restoreProfile(removed)
        #expect(undone.profiles.owner == Self.sam.id && Self.read(undone) == Self.read(whole) && undone.justMeAside.isEmpty)
        // The new "Me", and then Robin, see none of it.
        phone.profiles.ensureOwner(now: Self.now)
        phone.chooseOwner(Self.robin.id)
        #expect(Self.read(phone) == Self.shared && phone.justMeAside.map { $0.person } == [nil])
        // With nobody deleted it changes nothing.
        var same = whole
        same.settleDeletedOwner()
        #expect(same == whole)
    }

    @Test func aProfileStaysWhileItsJustMeThingsAreKept() throws {
        var phone = try Self.samsPhone()
        phone.chooseOwner(Self.robin.id)
        #expect(phone.ownerChange(deleting: Self.sam.id) == .keptAside && phone.ownerChange(deleting: Self.ella.id) == .nothing)
        phone.deleteJustMeAside()
        #expect(phone.ownerChange(deleting: Self.sam.id) == .nothing)
        #expect(OwnerChange.staysWords("Sam").contains("Sam"))
    }

    @Test func aCopyThatChangesWhoYouAreAsksFirst() throws {
        // A new phone takes any copy.
        var new = Vault.fresh
        new.profiles.ensureOwner(now: Self.now)
        let sams = try Self.samsPhone().forAnotherDevice()
        #expect(new.ownerChange(restoring: sams) == .free)
        // Your own copy leaves you as you are.
        var ellas = Self.freshPhone()
        ellas.chooseOwner(Self.ella.id)
        #expect(ellas.ownerChange(restoring: ellas.forAnotherDevice()) == .nothing)
        // One without you in it, and one that has you as an adult.
        #expect(ellas.ownerChange(restoring: Vault.fresh) == .asksOwner)
        var older = ellas.forAnotherDevice()
        let index = try #require(older.profiles.people.firstIndex { $0.id == Self.ella.id })
        older.profiles.people[index].stage = .adult
        #expect(ellas.ownerChange(restoring: older) == .asksOwner)
        // What is marked Just me here would be replaced.
        let own = try Self.samsPhone()
        #expect(own.ownerChange(restoring: own.forAnotherDevice()) == .asksOwner)
    }

    @Test func makingYourselfAnAdultOrAChildAsksFirst() throws {
        var phone = Self.freshPhone()
        let me = try #require(phone.profiles.owner)
        #expect(phone.ownerChange(making: me, .child) == .free && phone.ownerChange(making: me, .adult) == .nothing)
        phone.chooseOwner(Self.ella.id)
        #expect(phone.ownerChange(making: Self.ella.id, .adult) == .asksOwner)
        // As it is already, and anyone else.
        #expect(phone.ownerChange(making: Self.ella.id, .child) == .nothing)
        #expect(phone.ownerChange(making: Self.sam.id, .child) == .nothing)
        // An untouched Me with something marked Just me asks for both.
        var marked = Self.freshPhone()
        try marked.firsts.add("Said moon", on: "2027-01-11", for: Self.ella.id, justMe: true, now: Self.now, calendar: Self.calendar)
        let mine = try #require(marked.profiles.owner)
        #expect(marked.ownerChange(making: mine, .child) == .asksOwner && marked.ownerChange(deleting: mine) == .asksOwner)
    }

    @Test func whatItAsksReadsPlainly() {
        for words in [OwnerChange.reason, OwnerChange.claimReason, OwnerChange.deleteReason, OwnerChange.deleteProfileReason, OwnerChange.stageReason,
                      OwnerChange.asksFirst, OwnerChange.refused, OwnerChange.restoreReason, OwnerChange.copyLine, OwnerChange.staysWords("Sam")] {
            #expect(!words.isEmpty && !words.contains("\u{2014}"))
        }
        #expect(OwnerChange.refused.contains("nothing has changed"))
    }
}
