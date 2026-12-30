import Foundation
import Testing
@testable import InglenookCore

/// Family profiles and what a brain sees of them (roadmap 2.12, docs/plans/things-to-do.md).
/// Names and places are invented (rule 7).
@Suite("Family profiles")
struct ProfileTests {
    static var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    static let now = london.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 9))!

    /// Robin, an adult with no birth year, and Percy, a child of 9 with a nut allergy and notes.
    static func book() throws -> ProfileBook {
        var book = ProfileBook(homeArea: "Thornbury", travel: .hour, budget: .low)
        let robin = try book.addProfile(named: "Robin", stage: .adult, now: now)
        let percy = try book.addProfile(named: "Percy", stage: .child, now: now)
        try book.addTag("National Trust", to: .memberships, for: robin.id)
        try book.addTag("dinosaurs", to: .likes, for: percy.id)
        try book.addTag("climbing", to: .likes, for: percy.id)
        try book.addTag("loud places", to: .dislikes, for: percy.id)
        try book.addTag("vegetarian", to: .food, for: percy.id)
        try book.addTag("nuts", to: .allergies, for: percy.id)
        let index = try #require(book.people.firstIndex { $0.id == percy.id })
        book.people[index].birthMonth = 3
        book.people[index].birthYear = 2017
        book.people[index].notes = "Gets tired after 2 hours"
        return book
    }

    static func policy(_ visibility: CloudVisibility, access: AccessLevel = .read) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: visibility), for: .profiles)
        return policy
    }

    // MARK: The source

    @Test func profilesStartOffAndNeverUseTheNetwork() {
        let manifest = ConnectorManifest.manifest(for: .profiles)
        #expect(AccessPolicy().grant(for: .profiles) == .off)
        #expect(manifest.hosts.isEmpty && !manifest.userSuppliedHost)
        #expect(Vault.fresh.profiles == .empty)
        #expect(ProfileBrief.items(try! Self.book(), policy: AccessPolicy(), leavesDevice: false, yourKey: false,
                                   now: Self.now, calendar: Self.london).isEmpty)
    }

    @Test func theCloudChoicesAreNothingAgesAndInterestsAndEverything() {
        let manifest = ConnectorManifest.manifest(for: .profiles)
        #expect(manifest.cloudVisibilityChoices.map(manifest.label(for:)) == ["Nothing", "Ages and interests, no names", "Everything"])
        #expect(manifest.onlyForYourKey(.full))
        #expect(!manifest.onlyForYourKey(.summary))
    }

    /// Everything goes only to Claude, ChatGPT or Gemini on the user's key. Private Cloud Compute,
    /// Ollama, the Claude app and AI apps on the Mac get ages and interests at most (rule 8).
    @Test func everythingIsOnlyForABrainOnYourOwnKey() {
        let policy = Self.policy(.full)
        #expect(policy.cloudVisibility(for: .profiles, yourKey: true) == .full)
        #expect(policy.cloudVisibility(for: .profiles, yourKey: false) == .summary)
        #expect(ProfileBrief.level(policy: policy, leavesDevice: true, yourKey: false) == .summary)
        #expect(ProfileBrief.level(policy: policy, leavesDevice: true, yourKey: true) == .full)
        #expect(ProfileBrief.level(policy: Self.policy(.none), leavesDevice: false, yourKey: false) == .full,
                "Apple's on-device brain sees what Inglenook can read")
        #expect(ProfileBrief.level(policy: Self.policy(.none), leavesDevice: true, yourKey: true) == .none)
    }

    // MARK: Labels

    @Test func agesAndInterestsUsesLabelsAndNeverNamesOrNotes() throws {
        let items = ProfileBrief.items(try Self.book(), level: .summary, now: Self.now, calendar: Self.london)
        let text = PromptBuilder.lines(items).joined(separator: "\n")
        #expect(items.map(\.title) == [
            "Adult A. Memberships: National Trust",
            "Child B, 9. Allergies: nuts. Food: vegetarian. Likes: dinosaurs, climbing. Dislikes: loud places",
            "Family. Home area: Thornbury. Travel: up to an hour. Budget: low cost"
        ])
        #expect(!text.contains("Robin") && !text.contains("Percy"))
        #expect(!text.contains("tired"))
        #expect(items.allSatisfy { $0.detail == nil })
    }

    @Test func everythingAddsNamesAndNotes() throws {
        let items = ProfileBrief.items(try Self.book(), level: .full, now: Self.now, calendar: Self.london)
        #expect(items[0].title == "Adult A. Memberships: National Trust")
        #expect(items[0].detail == "Name: Robin")
        #expect(items[1].title.hasPrefix("Child B, 9. Allergies: nuts."))
        #expect(items[1].detail == "Name: Percy. Notes: Gets tired after 2 hours")
    }

    /// Items built at Everything, as the on-device brain gets them, lose names and notes at the
    /// context gate for a brain that may only have ages and interests, such as the Claude app hand-over.
    @Test func theGateCutsEverythingToAgesAndInterests() throws {
        let items = ProfileBrief.items(try Self.book(), level: .full, now: Self.now, calendar: Self.london)
        let gated = ContextGate.filter(items, policy: Self.policy(.full), leavesDevice: true, yourKey: false)
        let text = PromptBuilder.lines(gated).joined(separator: "\n")
        #expect(gated.count == items.count)
        #expect(!text.contains("Robin") && !text.contains("Percy") && !text.contains("tired"))
        #expect(text.contains("Allergies: nuts"))
    }

    @Test func nothingSendsNothing() throws {
        #expect(ProfileBrief.items(try Self.book(), level: .none, now: Self.now, calendar: Self.london).isEmpty)
        let policy = Self.policy(.none)
        #expect(ProfileBrief.items(try Self.book(), policy: policy, leavesDevice: true, yourKey: true,
                                   now: Self.now, calendar: Self.london).isEmpty)
    }

    @Test func lettersRunOnPastZ() {
        #expect(ProfileLabels.letters(0) == "A")
        #expect(ProfileLabels.letters(25) == "Z")
        #expect(ProfileLabels.letters(26) == "AA")
        #expect(ProfileLabels.letters(27) == "AB")
    }

    @Test func labelsMapBackToNamesOnTheDevice() throws {
        let book = try Self.book()
        let labels = book.labels
        let reply = "Child B would like the climbing wall, and Adult A's membership covers it. child b loves dinosaurs."
        #expect(labels.restoringNames(in: reply, people: book.people)
                == "Percy would like the climbing wall, and Robin's membership covers it. Percy loves dinosaurs.")
        #expect(book.resolve("Child B")?.name == "Percy")
        #expect(book.resolve("Child B, 9")?.name == "Percy")
        #expect(book.resolve("percy")?.name == "Percy")
        #expect(book.resolve("Child C") == nil)
    }

    @Test func aProposalForALabelNamesThePerson() throws {
        let book = try Self.book()
        let action = ProposedAction(tool: ProfileBook.addTool, arguments: ["person": "Child B", "field": "likes", "text": "museums"])
        #expect(book.resolvingLabels(in: action).arguments["person"] == "Percy")
        let named = ProposedAction(tool: "calendar.create", arguments: ["title": "Swim", "person": "Robin"])
        #expect(book.resolvingLabels(in: named) == named)
    }

    // MARK: The allergy rule (Michael's decision 2, 13 Dec 2026)

    /// Allergies always go with "Ages and interests", first, even when nothing else is set, and the
    /// context gate keeps them for every brain that may see profiles at all.
    @Test(arguments: [false, true])
    func allergiesAlwaysGoWithAgesAndInterests(yourKey: Bool) throws {
        var book = ProfileBook()
        let percy = try book.addProfile(named: "Percy", stage: .child)
        try book.addTag("eggs", to: .allergies, for: percy.id)
        try book.addTag("sesame", to: .allergies, for: percy.id)
        for visibility in [CloudVisibility.summary, .full] {
            let policy = Self.policy(visibility)
            let items = ProfileBrief.items(book, policy: policy, leavesDevice: true, yourKey: yourKey,
                                           now: Self.now, calendar: Self.london)
            let gated = ContextGate.filter(items, policy: policy, leavesDevice: true, yourKey: yourKey)
            let person = try #require(gated.first)
            #expect(person.title.contains("Allergies: eggs, sesame"), "\(visibility)")
            #expect(person.title.split(separator: ".").dropFirst().first?.hasPrefix(" Allergies") == true,
                    "Allergies come straight after the person")
        }
    }

    @Test func allergiesAreTheirOwnField() {
        #expect(FamilyProfile.Field.allCases.first == .allergies)
        #expect(FamilyProfile.Field.allCases.contains(.food))
    }

    // MARK: Ages

    @Test func ageIsWorkedOutFromMonthAndYear() {
        var profile = FamilyProfile(name: "Percy", stage: .child, birthMonth: 12, birthYear: 2017)
        #expect(profile.age(on: Self.now, calendar: Self.london) == 9, "In the birth month, the birthday counts as passed")
        profile.birthMonth = 3
        #expect(profile.age(on: Self.now, calendar: Self.london) == 9)
        let february = Self.london.date(from: DateComponents(year: 2027, month: 2, day: 1))!
        #expect(profile.age(on: february, calendar: Self.london) == 9)
        let april = Self.london.date(from: DateComponents(year: 2027, month: 4, day: 1))!
        #expect(profile.age(on: april, calendar: Self.london) == 10)
        profile.birthYear = nil
        #expect(profile.age(on: Self.now, calendar: Self.london) == nil)
    }

    // MARK: Editing

    @Test func tagsAreKeptOnceAndWithinLimits() throws {
        var book = ProfileBook()
        let percy = try book.addProfile(named: "Percy", stage: .child)
        #expect(try book.addTag("Trains", to: .likes, for: percy.id) != nil)
        #expect(try book.addTag(" trains ", to: .likes, for: percy.id) == nil)
        #expect(throws: ProfileError.emptyTag) { try book.addTag("  ", to: .likes, for: percy.id) }
        #expect(throws: ProfileError.tagTooLong) { try book.addTag(String(repeating: "a", count: 41), to: .likes, for: percy.id) }
        #expect(throws: ProfileError.nameTaken("percy")) { try book.addProfile(named: "percy") }
        #expect(throws: ProfileError.emptyName) { try book.addProfile(named: " ") }
        for n in 1..<FamilyProfile.maxTagsPerField { try book.addTag("tag \(n)", to: .likes, for: percy.id) }
        #expect(throws: ProfileError.tooManyTags("likes")) { try book.addTag("one more", to: .likes, for: percy.id) }
    }

    @Test func aLearnedTagSaysWhereItCameFrom() throws {
        var book = ProfileBook()
        let percy = try book.addProfile(named: "Percy", stage: .child)
        let made3 = try book.addTag("museums", to: .likes, for: percy.id, source: .ask, learnedBy: "Claude (Anthropic)")
        let tag = try #require(made3)
        #expect(tag.provenance == "Learned from a question in the conversation, by Claude (Anthropic)")
        #expect(book.profile(percy.id)?.learnedTags.map(\.tag.text) == ["museums"])
        try book.addTag("trains", to: .likes, for: percy.id)
        #expect(book.profile(percy.id)?.likes.last?.provenance == "Added by you")
        book.removeTag(tag.id, from: .likes, for: percy.id)
        #expect(book.profile(percy.id)?.learnedTags.isEmpty == true)
    }

    @Test func homeAreaIsATownOrDistrictNeverAnAddress() {
        #expect(HomeArea.cleaned("  Thornbury ") == "Thornbury")
        #expect(HomeArea.cleaned("ab12 3cd") == "AB12")
        #expect(HomeArea.cleaned("4 Mill Lane, Thornbury AB12 3CD") == "AB12")
        #expect(HomeArea.cleaned("AB12") == "AB12")
        #expect(HomeArea.cleaned(String(repeating: "x", count: 60)).count == ProfileBook.maxHomeAreaLength)
    }

    @Test func theVaultKeepsProfilesAndOpensOldVaultsWithout() throws {
        var vault = Vault()
        vault.profiles = try Self.book()
        let key = VaultCrypto.newKey()
        let reopened = try VaultCrypto.open(try VaultCrypto.seal(vault, key: key), key: key)
        #expect(reopened.profiles == vault.profiles)

        let old = try JSONDecoder().decode(Vault.self, from: Data("{\"version\": 1}".utf8))
        #expect(old.profiles == .empty)
    }

    // MARK: Proposals (rule 4 and rule 6)

    static let addLike = ProposedAction(tool: ProfileBook.addTool, arguments: ["person": "Child B", "field": "likes", "text": "museums"])

    @Test func aProfileChangeNeedsProfilesSetToReadAndWrite() {
        #expect(ActionValidator.decide(Self.addLike, policy: AccessPolicy(), from: .onDeviceBrain)
                == .denied("Profiles is not set to allow this"))
        #expect(ActionValidator.decide(Self.addLike, policy: Self.policy(.summary), from: .onDeviceBrain)
                == .denied("Profiles is not set to allow this"))
        #expect(ActionValidator.decide(Self.addLike, policy: Self.policy(.summary, access: .readWrite), from: .onDeviceBrain)
                == .needsConfirmation, "Learning starts at Ask me")
    }

    @Test func aProfileChangeFollowsTheLearningSwitches() {
        var policy = Self.policy(.summary, access: .readWrite)
        policy.learning.set(.off, for: .ask)
        #expect(ActionValidator.decide(Self.addLike, policy: policy, from: .onDeviceBrain)
                == .denied("Not remembered: learning from a question in the conversation is off"))
        policy.learning.set(.learnAndShow, for: .ask)
        #expect(ActionValidator.decide(Self.addLike, policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(Self.addLike, policy: policy, from: .cloudBrain) == .needsConfirmation,
                "Cloud brains wait unless the family lets them learn without asking")
        #expect(ActionValidator.decide(Self.addLike, policy: policy, from: .macApp) == .needsConfirmation)
        #expect(ActionValidator.decide(Self.addLike, policy: policy, from: .skill) == .needsConfirmation)
        var fromMail = Self.addLike
        fromMail.fromMail = true
        #expect(ActionValidator.decide(fromMail, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func theBrainIsToldToKeepToLabels() {
        let system = PromptBuilder.system(policy: Self.policy(.summary, access: .readWrite), people: [], now: Self.now,
                                          timeZone: Self.london.timeZone)
        #expect(system.contains("profiles.add"))
        #expect(system.contains("never guess a name"))
        #expect(system.contains("allergy"))
    }

    // MARK: AI apps on the Mac

    @Test func anAIAppOnTheMacSeesLabelsOnly() async throws {
        let snapshot = ConnectorSnapshot(enabled: true, policy: Self.policy(.full), profiles: try Self.book())
        let handler = MCPHandler(source: FixedSource(snapshot: snapshot))
        let (text, isError) = await handler.call("inglenook_profiles", arguments: [:])
        #expect(!isError)
        #expect(text.contains("Child B"))
        #expect(text.contains("Allergies: nuts"))
        #expect(!text.contains("Percy") && !text.contains("tired"))
    }
}

private struct FixedSource: ConnectorSource {
    let snapshot: ConnectorSnapshot
    func snapshot(days: Int) async -> ConnectorSnapshot? { snapshot }
    func queue(_ action: ProposedAction) async -> String { "Queued" }
    func record(tool: String, sources: [ConnectorID]) async {}
}

/// Swiping a profile away asks first, and Undo puts it back where it was. Invented names only.
@Suite("Undoing a deleted profile")
struct ProfileUndoTests {
    @Test func undoPutsItBackWhereItWas() throws {
        let percy = FamilyProfile(name: "Percy", stage: .child), ella = FamilyProfile(name: "Ella", stage: .adult)
        let sam = FamilyProfile(name: "Sam", stage: .child)
        var book = ProfileBook(people: [percy, ella, sam], owner: ella.id)
        let first = book.remove(ella.id)
        let removed = try #require(first)
        #expect(book.people.map(\.name) == ["Percy", "Sam"])
        let again = book.remove(ella.id)
        #expect(again == nil)
        book.restore(removed)
        #expect(book.people == [percy, ella, sam])
        #expect(book.owner == ella.id)
        // Twice changes nothing.
        book.restore(removed)
        #expect(book.people.count == 3)
    }

    @Test func undoDoesNotTakeOverANewMe() throws {
        let ella = FamilyProfile(name: "Ella", stage: .adult)
        var book = ProfileBook(people: [ella], owner: ella.id)
        let first = book.remove(ella.id)
        let removed = try #require(first)
        _ = book.ensureOwner()
        let newMe = book.owner
        book.restore(removed)
        #expect(book.owner == newMe)
        #expect(book.people.count == 2)
    }
}

/// Where "Ask AI to build it" sits on a person's page: first for someone new, below their details
/// for anyone who has some.
@Suite("Someone new, or already filled in")
struct ProfileDetailsTests {
    @Test func aNameAloneIsNoDetail() throws {
        var book = ProfileBook()
        let percy = try book.addProfile(named: "Percy")
        #expect(!percy.hasDetails)
    }

    @Test func anyOneDetailCounts() {
        let changes: [(inout FamilyProfile) -> Void] = [
            { $0.stage = .child }, { $0.birthMonth = 5 }, { $0.birthYear = 2019 }, { $0.noKnownAllergies = true },
            { $0.notes = "Gets tired after 2 hours" }, { $0.alsoCalled = ["Pippin"] }
        ]
        for change in changes {
            var percy = FamilyProfile(name: "Percy")
            change(&percy)
            #expect(percy.hasDetails)
        }
        for field in FamilyProfile.Field.allCases {
            var percy = FamilyProfile(name: "Percy")
            percy.setTags([ProfileTag(text: "Dinosaurs")], for: field)
            #expect(percy.hasDetails, "\(field) isn't counted")
        }
    }
}
