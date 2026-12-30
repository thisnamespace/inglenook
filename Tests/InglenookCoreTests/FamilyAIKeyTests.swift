import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

/// The family's AI key between two adults' phones, with a fake iCloud: who gets it, who never does, which key pays, and
/// the month's limit. Invented family: Sam and Alex, with Ella and Noah (rule 7). Every key is invented.
@Suite("Family AI key")
struct FamilyAIKeyTests {
    static let now = FamilyJoiningTests.now
    static let familyKey = "family-key-canary-0001", samsOwn = "sams-own-canary-0002", alexsOwn = "alexs-own-canary-0003"
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    static let dollar = 1_000_000

    struct Phone {
        var vault: Vault
        let client: FakeICloud.Client

        /// What `AppModel.syncFamily` does with the key: say what was spent, sync, take in.
        mutating func sync(at date: Date = FamilyAIKeyTests.now) async {
            var family = vault.family!
            family.shareAISpend(vault.familyKey, now: date, calendar: FamilyAIKeyTests.utc)
            _ = await family.sync(over: client, marks: .none, now: date)
            vault.family = family
            vault.settleFamilyAIKey(now: date, calendar: FamilyAIKeyTests.utc)
        }

        mutating func add(_ key: String = FamilyAIKeyTests.familyKey, month: Int = 100) throws {
            try vault.addFamilyAIKey(key, for: .claude, month: month * FamilyAIKeyTests.dollar, now: FamilyAIKeyTests.now)
        }

        /// One question, counted against the key that paid for it.
        mutating func spend(_ dollars: Int, at date: Date = FamilyAIKeyTests.now) throws {
            let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: key, system: "", user: "Hello")
            let use = CostUse(at: date, day: CostDay(date, calendar: FamilyAIKeyTests.utc), what: .questions, kind: .claude, model: "claude-sonnet-5-5",
                              tokensIn: 1, tokensOut: 1, cost: dollars * FamilyAIKeyTests.dollar)
            vault.countUse(use, familyKeyID: vault.familyAIKeyID(in: request, kind: .claude), keyMark: "aabbccdd", deviceName: "A phone")
        }

        var key: String? { vault.brainKey(for: .claude, now: FamilyAIKeyTests.now, calendar: FamilyAIKeyTests.utc) }
        var payer: KeyPayer? { vault.keyPayer(for: .claude, now: FamilyAIKeyTests.now, calendar: FamilyAIKeyTests.utc) }
        var shown: FamilyAIKey? { vault.familyAIKey(now: FamilyAIKeyTests.now, calendar: FamilyAIKeyTests.utc) }

        /// Whether a text is anywhere in what this phone keeps, with the family's records opened.
        func holds(_ text: String) throws -> Bool {
            let records = vault.family?.replica.map { Array($0.entries.values) } ?? []
            for entry in records where String(decoding: try entry.record.encoded(), as: UTF8.self).contains(text) { return true }
            return String(decoding: try JSONEncoder().encode(vault), as: UTF8.self).contains(text)
        }

        func stop(byItself: Bool = false) -> CostStop? {
            let job = CostJob(BrainSettings(kind: .claude), guess: CostEstimate.question(characters: 40), byItself: byItself)
            return vault.costStop(job, now: FamilyAIKeyTests.now, calendar: FamilyAIKeyTests.utc)
        }
    }

    static func phone(_ replica: FamilyReplica, _ client: FakeICloud.Client) -> Phone {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .family)
        vault.family = FamilyState(replica: replica)
        return Phone(vault: vault, client: client)
    }

    static func phones() async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        let joined = try await FamilyJoiningTests.family()
        return (phone(joined.sam.replica, joined.sam.client), phone(joined.alex.replica, joined.alex.client), joined.cloud)
    }

    /// Sam's key on both phones, and Alex has said yes to using it.
    static func shared(month: Int = 100) async throws -> (sam: Phone, alex: Phone, cloud: FakeICloud) {
        var (sam, alex, cloud) = try await phones()
        try sam.add(month: month)
        await sam.sync()
        await alex.sync()
        alex.vault.agreeToFamilyKey(for: .claude)
        return (sam, alex, cloud)
    }

    // MARK: Who gets it

    @Test func aPersonsOwnKeyIsStillRefusedAndTheFamilysIsItsOwnThing() {
        for sharer in [FamilyRules.Sharer.user, .assistant] { #expect(FamilyRules.mayShare(.brainKey, by: sharer) != .allowed) }
        #expect(FamilyRules.mayShare(.familyAIKey, by: .user) == .allowed)
        #expect(FamilyRules.mayShare(.familyAIKey, by: .assistant) != .allowed)
        #expect(FamilyRules.content(of: .aiKey) == .familyAIKey)
    }

    @Test func aFreshInstallHasNone() {
        #expect(Vault.fresh.familyKey == .none)
        #expect(Vault.fresh.familyAIKey(now: Self.now, calendar: Self.utc) == nil)
        for kind in BrainKind.allCases { #expect(Vault.fresh.keyPayer(for: kind) == nil && Vault.fresh.brainKey(for: kind) == nil) }
        #expect(!MultiDevice.inThisBuild)
    }

    @Test func theOtherApprovedAdultGetsItAndICloudCannotReadIt() async throws {
        let (sam, alex, cloud) = try await Self.shared()
        #expect(sam.key == Self.familyKey && alex.key == Self.familyKey)
        #expect(sam.payer == .family && alex.payer == .family)
        let shown = try #require(alex.shown)
        #expect(shown.kind == .claude && shown.addedBy == "Sam" && !shown.isMine)
        #expect(shown.addedAt == Self.now && shown.month == 100 * Self.dollar)
        #expect(sam.shown?.isMine == true)
        for payload in await cloud.payloads {
            #expect(payload.range(of: Data(Self.familyKey.utf8)) == nil)
            #expect(payload.range(of: Data(Data(Self.familyKey.utf8).base64EncodedString().utf8)) == nil)
        }
    }

    /// A phone that has accepted the invite and hasn't been let in reads the zone and can open nothing in it.
    @Test func aPhoneStillWaitingNeverGetsIt() async throws {
        let cloud = FakeICloud(owner: "sam")
        let started = try FamilyReplica.start(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone", accountReference: "sam", now: Self.now)
        var sam = Self.phone(started, cloud.client("sam"))
        try sam.add()
        await sam.sync()
        await cloud.accept("robin")
        var robin = Self.phone(FamilyReplica.joining(memberName: "Robin", deviceName: "Robin's iPhone"), cloud.client("robin"))
        await robin.sync()
        try robin.vault.family?.replica?.requestToJoin()
        await robin.sync()
        await sam.sync()
        await robin.sync()
        #expect(robin.vault.family?.phase == .joining)
        #expect(robin.key == nil && robin.shown == nil)
        #expect(robin.vault.family?.replica?.entries["aikey"] == nil)

        // Once both have compared the code, it comes with everything else.
        let join = try #require(sam.vault.family?.replica?.pendingJoins.first)
        let code = try #require(robin.vault.family?.replica?.safetyCode)
        let matches = robin.vault.family?.replica?.confirmSafetyCode(code)
        #expect(matches == true)
        try sam.vault.family?.replica?.approve(join, as: .newAdult(.blue), codeCompared: true, now: Self.now)
        await sam.sync()
        await robin.sync()
        robin.vault.agreeToFamilyKey(for: .claude)
        #expect(robin.key == Self.familyKey)
    }

    @Test func aChildsPhoneNeverHasIt() async throws {
        var (sam, alex, _) = try await Self.phones()
        let child = try alex.vault.profiles.addProfile(named: "Percy", stage: .child)
        alex.vault.profiles.owner = child.id
        try sam.add()
        await sam.sync()
        await alex.sync()
        #expect(alex.key == nil && alex.shown == nil)
        #expect(alex.vault.family?.replica?.entries["aikey"] == nil)
        #expect(throws: FamilyReplicaError.self) { try alex.add("another-family-canary") }
    }

    @Test func withFamilyOffItIsNotUsed() async throws {
        var (_, alex, _) = try await Self.shared()
        alex.vault.policy.set(.off, for: .family)
        #expect(alex.key == nil && alex.shown == nil)
    }

    // MARK: Never a person's own

    @Test func theSameTextAsAnyOfTheirOwnIsRefused() async throws {
        var (sam, alex, _) = try await Self.phones()
        sam.vault.setBrainKey(Self.samsOwn, for: .claude)
        sam.vault.setBrainKey("sams-other-canary-0004", for: .openAI)
        for own in [Self.samsOwn, "  \(Self.samsOwn)\n", "sams-other-canary-0004"] {
            #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.sameAsYours)) { try sam.add(own) }
        }
        #expect(sam.shown == nil)
        try sam.add()
        await sam.sync()
        await alex.sync()
        // Everything that reached Alex's phone, opened: the family's key, and neither of Sam's own.
        let family = try alex.holds(Self.familyKey)
        #expect(family)
        for own in [Self.samsOwn, "sams-other-canary-0004"] {
            let holds = try alex.holds(own)
            #expect(!holds)
        }
    }

    @Test func thereIsNoOtherWayToShareOne() async throws {
        var (sam, _, _) = try await Self.phones()
        let me = try #require(sam.vault.family?.replica?.memberID)
        let item = FamilyItem.aiKey(.key(SharedAIKey(kind: .claude, key: Self.samsOwn, addedBy: me, addedAt: Self.now, month: Self.dollar)))
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.itsOwnScreen)) { try sam.vault.family?.replica?.share(item) }
        #expect(sam.vault.family?.replica?.entries["aikey"] == nil)
    }

    @Test func theFamilysIsNeverSavedAsSomeonesOwn() async throws {
        var (sam, _, _) = try await Self.shared()
        sam.vault.setBrainKey(" \(Self.familyKey) ", for: .claude)
        #expect(sam.vault.ownBrainKey(for: .claude) == nil && sam.vault.brainKeys.isEmpty)
        #expect(sam.vault.isFamilyAIKey(Self.familyKey) && !sam.vault.isFamilyAIKey(Self.samsOwn) && !sam.vault.isFamilyAIKey(""))
    }

    @Test(arguments: ["", "short", "has a space in the middle of it", "caf\u{E9}-key-canary-000000"])
    func whatIsNotAKeyIsRefused(typed: String) async throws {
        var (sam, _, _) = try await Self.phones()
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.notAKey)) { try sam.add(typed) }
    }

    @Test func theFamilyHasOneAtATime() async throws {
        var (sam, alex, _) = try await Self.shared()
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.oneAtATime)) { try sam.add("another-family-canary") }
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.oneAtATime)) { try alex.add("another-family-canary") }
    }

    // MARK: Where it never is

    @Test func noCopyAndNoneOfTheirOtherDevicesHasIt() async throws {
        var (sam, alex, _) = try await Self.shared()
        try alex.spend(3)
        await alex.sync()
        await sam.sync()
        for phone in [sam, alex] {
            let copy = phone.vault.forAnotherDevice()
            #expect(copy.familyKey == .none && copy.family == nil && copy.brainKey(for: .claude) == nil)
            #expect(!String(decoding: try JSONEncoder().encode(copy), as: UTF8.self).contains(Self.familyKey))
            for (section, data) in try phone.vault.ownDeviceRecords() {
                #expect(!String(decoding: data, as: UTF8.self).contains(Self.familyKey), "\(section)")
            }
        }
        // Putting a copy back leaves it as it was here.
        let restored = alex.vault.restoring(alex.vault)
        #expect(restored.familyKey == alex.vault.familyKey)
        #expect(restored.brainKey(for: .claude, now: Self.now, calendar: Self.utc) == Self.familyKey)
    }

    @Test func printedOrDumpedItDoesNotSayTheKey() async throws {
        let (sam, _, _) = try await Self.shared()
        let item = try #require(sam.vault.family?.replica?.entries["aikey"]?.record.item)
        var dumped = ""
        dump(item, to: &dumped)
        for text in [String(describing: item), String(reflecting: item), "\(item)", dumped] {
            #expect(!text.contains(Self.familyKey), "It says the key")
        }
        let shown = try #require(sam.shown)
        #expect(!String(reflecting: shown).contains(Self.familyKey))
    }

    @Test func theSentLogSaysOnlyThatSomethingSealedWent() async throws {
        var (sam, _, _) = try await Self.phones()
        try sam.add()
        var family = try #require(sam.vault.family)
        let report = await family.sync(over: sam.client, marks: .none, now: Self.now)
        let line = try #require(report.sentLog(at: Self.now))
        #expect(line.purpose.hasPrefix("Family: ") && line.purpose.contains("sealed item") && line.sentText == nil)
        #expect(!String(decoding: try JSONEncoder().encode(line), as: UTF8.self).contains(Self.familyKey))
    }

    // MARK: Getting it switches nothing on

    @Test func havingItChangesNoBrainModelAccessOrConsent() async throws {
        var (sam, alex, _) = try await Self.phones()
        let before = alex.vault
        try sam.add()
        await sam.sync()
        await alex.sync()
        #expect(alex.vault.brain == before.brain && alex.vault.brain == .onDevice)
        #expect(alex.vault.brainChoices == before.brainChoices && alex.vault.policy == before.policy && alex.vault.sizing == before.sizing)
        #expect(alex.vault.networkGuard.allowedHosts == before.networkGuard.allowedHosts)
        #expect(alex.vault.needsCloudConsent(for: BrainSettings(kind: .claude)))
    }

    /// Claude chosen and agreed to long ago, on a phone whose own key has gone since: it asks again before it works.
    @Test func aBrainThatHadNoKeyAsksAgainBeforeTheFamilysMakesItWork() async throws {
        var (sam, alex, _) = try await Self.phones()
        let claude = BrainSettings(kind: .claude)
        alex.vault.brain = claude
        let summary = try #require(ConsentBook.summary(policy: alex.vault.policy, settings: claude))
        alex.vault.agree(to: summary, at: Self.now)
        #expect(!alex.vault.needsCloudConsent(for: claude))
        try sam.add()
        await sam.sync()
        await alex.sync()
        #expect(alex.vault.needsCloudConsent(for: claude))
        // Asked once for a key, not at every sync.
        alex.vault.agree(to: summary, at: Self.now)
        await alex.sync()
        #expect(!alex.vault.needsCloudConsent(for: claude))
    }

    /// With no key of their own nothing is sent with the family's until they say yes, for any feature, and then it is.
    @Test func theFamilysIsUsedOnlyAfterAYes() async throws {
        var (sam, alex, _) = try await Self.phones()
        try sam.add()
        #expect(sam.key == Self.familyKey)
        await sam.sync()
        await alex.sync()
        #expect(alex.payer == .family && alex.key == nil)
        #expect(BrainRouting.configured(in: alex.vault).contains(.claude))
        #expect(FamilyKeyWords.pays(for: .claude, in: alex.vault, now: Self.now, calendar: Self.utc)?.contains("Sam added it") == true)
        let claude = BrainSettings(kind: .claude)
        let summary = try #require(ConsentBook.summary(policy: alex.vault.policy, settings: claude))
        alex.vault.agree(to: summary, at: Self.now)
        #expect(alex.key == Self.familyKey && !alex.vault.needsCloudConsent(for: claude))
    }

    /// Their own key is deleted while it pays: the family's waits for a yes before it takes over.
    @Test func deletingTheirOwnMovesNothingToTheFamilys() async throws {
        var (sam, alex, _) = try await Self.phones()
        let claude = BrainSettings(kind: .claude)
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        let summary = try #require(ConsentBook.summary(policy: alex.vault.policy, settings: claude))
        alex.vault.agree(to: summary, at: Self.now)
        try sam.add()
        await sam.sync()
        await alex.sync()
        alex.vault.choosePayer(.family, for: .claude)
        alex.vault.choosePayer(.own, for: .claude)
        #expect(!alex.vault.needsCloudConsent(for: claude))
        alex.vault.setBrainKey(nil, for: .claude)
        #expect(alex.key == nil && alex.vault.needsCloudConsent(for: claude))
        // A key of their own again is theirs to use at once.
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        #expect(alex.payer == .own && alex.key == Self.alexsOwn)
    }

    // MARK: Which key pays

    @Test func someoneWithTheirOwnStaysOnItUntilTheyChoose() async throws {
        var (sam, alex, _) = try await Self.phones()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        try sam.add()
        await sam.sync()
        await alex.sync()
        #expect(alex.payer == .own && alex.key == Self.alexsOwn && alex.vault.hasKeyChoice(for: .claude))
        alex.vault.choosePayer(.family, for: .claude)
        #expect(alex.key == Self.familyKey)
        alex.vault.choosePayer(.own, for: .claude)
        #expect(alex.key == Self.alexsOwn)
        // Another company's brain has nothing to do with it.
        #expect(alex.vault.keyPayer(for: .openAI) == nil)
    }

    @Test func addingTheirOwnMovesNothingToIt() async throws {
        var (_, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        #expect(alex.payer == .family && alex.key == Self.familyKey)
        #expect(alex.vault.ownBrainKey(for: .claude) == Self.alexsOwn)
    }

    @Test func whenTheFamilysGoesTheirOwnWaitsToBeChosen() async throws {
        var (sam, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        await sam.sync()
        await alex.sync()
        #expect(alex.key == nil && alex.payer == nil && alex.vault.waitsForOwnKey(.claude))
        let why = alex.vault.missingKey(for: .claude) as? FamilyKeyStopped
        #expect(why == FamilyKeyStopped(kind: .claude, why: .gone, hasOwn: true))
        // Out of the family altogether, it still waits.
        alex.vault.family = nil
        alex.vault.settleFamilyAIKey(now: Self.now, calendar: Self.utc)
        #expect(alex.key == nil && alex.vault.waitsForOwnKey(.claude))
        let used = alex.vault.useOwnKeyForNow(for: .claude, now: Self.now, calendar: Self.utc)
        #expect(used && alex.key == Self.alexsOwn && alex.payer == .own)
    }

    @Test func withNoneOfTheirOwnThereIsNothingToWaitFor() async throws {
        var (sam, alex, _) = try await Self.shared()
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        await sam.sync()
        await alex.sync()
        let why = alex.vault.missingKey(for: .claude) as? BrainError
        #expect(why == BrainError.missingAPIKey)
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        #expect(alex.payer == .own)
    }

    @Test func theirOwnStandsInUntilTheNextMonthAndNoLonger() async throws {
        var (_, alex, _) = try await Self.shared()
        let none = alex.vault.useOwnKeyForNow(for: .claude, now: Self.now, calendar: Self.utc)
        #expect(!none && alex.payer == .family)
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        let used = alex.vault.useOwnKeyForNow(for: .claude, now: Self.now, calendar: Self.utc)
        #expect(used && alex.key == Self.alexsOwn)
        #expect(alex.vault.ownKeyStandsInUntil(.claude, now: Self.now, calendar: Self.utc)?.words == "1 February")
        let february = Self.now.addingTimeInterval(17 * 86_400)
        #expect(alex.vault.keyPayer(for: .claude, now: february, calendar: Self.utc) == .family)
        #expect(alex.vault.ownKeyStandsInUntil(.claude, now: february, calendar: Self.utc) == nil)
    }

    // MARK: Taking it away

    @Test func whoeverAddedItTakesItFromEveryone() async throws {
        var (sam, alex, cloud) = try await Self.shared()
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        await sam.sync()
        await alex.sync()
        for phone in [sam, alex] {
            #expect(phone.key == nil && phone.shown == nil)
            let holds = try phone.holds(Self.familyKey)
            #expect(!holds)
            #expect(phone.vault.familyKey.gone == .claude)
        }
        #expect(await cloud.records["aikey"] != nil)
        // Another may be added, and it reaches the other phone.
        try sam.add("second-family-canary")
        await sam.sync()
        await alex.sync()
        // Another key is another yes.
        #expect(alex.key == nil && alex.vault.asksBeforeFamilyKey(.claude, now: Self.now, calendar: Self.utc) && alex.vault.familyKey.gone == nil)
        alex.vault.agreeToFamilyKey(for: .claude)
        #expect(alex.key == "second-family-canary")
    }

    @Test func anyoneElseDeletesItFromTheirOwnPhoneAlone() async throws {
        var (sam, alex, _) = try await Self.shared()
        try alex.spend(5)
        await alex.sync()
        await sam.sync()
        try alex.vault.deleteFamilyAIKey(now: Self.now)
        #expect(alex.key == nil && alex.vault.familyKey.wasDeletedHere)
        let alexHolds = try alex.holds(Self.familyKey)
        #expect(!alexHolds)
        // A change to it, or to the family's keys, doesn't bring it back.
        try sam.vault.setFamilyAIKeyMonth(50 * Self.dollar, now: Self.now)
        try sam.vault.family?.replica?.changeKeys()
        await sam.sync()
        await alex.sync()
        await sam.sync()
        #expect(alex.key == nil && sam.key == Self.familyKey)
        #expect(alex.vault.family?.replica?.entries["aikey"] == nil)
        // What it had spent still counts, there and once the key is back.
        #expect(sam.shown?.spent == 5 * Self.dollar)
        alex.vault.askForFamilyAIKeyAgain()
        #expect(alex.key == nil && alex.vault.familyKey.asksAgain)
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.oneAtATime)) { try alex.add("another-family-canary") }
        await alex.sync()
        #expect(alex.key == Self.familyKey && alex.shown?.month == 50 * Self.dollar && alex.shown?.spent == 5 * Self.dollar)
    }

    @Test func onlyWhoeverAddedItSetsTheLimit() async throws {
        var (_, alex, _) = try await Self.shared()
        #expect(throws: FamilyReplicaError.refused(FamilyKeyWords.onlyWhoeverAdded)) {
            try alex.vault.setFamilyAIKeyMonth(500 * Self.dollar, now: Self.now)
        }
        #expect(alex.shown?.month == 100 * Self.dollar)
    }

    /// Whoever leaves, and whoever added it: the one who left may have kept it, so nobody goes on using it.
    @Test(arguments: [true, false])
    func anAdultLeavingTakesItFromEveryPhone(leaverAddedIt: Bool) async throws {
        var (sam, alex, _) = try await Self.phones()
        if leaverAddedIt { try alex.add() } else { try sam.add() }
        for _ in 0..<2 {
            await alex.sync()
            await sam.sync()
        }
        sam.vault.agreeToFamilyKey(for: .claude)
        alex.vault.agreeToFamilyKey(for: .claude)
        #expect(sam.key == Self.familyKey && alex.key == Self.familyKey)
        var family = try #require(alex.vault.family)
        _ = try await family.leave(over: alex.client, now: Self.now)
        alex.vault.family = family
        alex.vault.settleFamilyAIKey(now: Self.now, calendar: Self.utc)
        await sam.sync()
        for phone in [sam, alex] {
            #expect(phone.key == nil)
            let holds = try phone.holds(Self.familyKey)
            #expect(!holds)
        }
        #expect(sam.vault.familyKey.gone == .claude)
    }

    /// The organiser deleted their own copy. The family's key still goes from everyone when an adult does.
    @Test func aPhoneWithNoCopyCanStillTakeItBack() async throws {
        var (sam, alex, _) = try await Self.phones()
        try alex.add()
        await alex.sync()
        await sam.sync()
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        #expect(sam.vault.family?.replica?.entries["aikey"] == nil && sam.vault.family?.replica?.aiKeyCompany == .claude)
        let holds = try sam.holds(Self.familyKey)
        #expect(!holds)

        var removing = sam
        let gran = FamilyMember(name: "Gran", colour: .green, devices: [FamilyDevice(name: "Gran's iPhone", publicKey: FamilyDeviceKey().publicKey)])
        try removing.vault.family?.replica?.share(.member(gran), now: Self.now)
        try removing.vault.family?.replica?.remove(gran.id, now: Self.now)
        #expect(removing.vault.family?.replica?.entries["aikey"]?.record.deleted == true)

        sam.vault.family?.replica?.takeBackAIKey(now: Self.now)
        await sam.sync()
        await alex.sync()
        #expect(alex.key == nil && alex.vault.familyKey.gone == .claude)
        #expect(sam.vault.family?.replica?.aiKeyCompany == nil && !sam.vault.familyKey.wasDeletedHere)
    }

    @Test func anAdultRemovedLosesItAsSoonAsTheirPhoneCanTell() async throws {
        var (sam, alex, _) = try await Self.shared()
        let gone = try #require(alex.vault.family?.replica?.memberID)
        try sam.vault.family?.replica?.remove(gone)
        #expect(sam.key == nil)
        await sam.sync()
        await alex.sync()
        #expect(alex.vault.family?.spaceGoneNotice != nil)
        let alexHolds = try alex.holds(Self.familyKey)
        #expect(alex.key == nil && !alexHolds)
        // One made since is the family's, and stays.
        try sam.add("second-family-canary")
        await sam.sync()
        await sam.sync()
        #expect(sam.key == "second-family-canary")
    }

    @Test func whileTheSpaceIsOutOfReachOnlyWhoeverAddedItKeepsIt() async throws {
        var (sam, alex, cloud) = try await Self.shared()
        try alex.spend(2)
        await alex.sync()
        await cloud.setHidden(true)
        await sam.sync()
        await alex.sync()
        #expect(sam.key == Self.familyKey && alex.key == nil)
        #expect(alex.vault.familyKey.gone == nil)
        await cloud.setHidden(false)
        await alex.sync()
        await sam.sync()
        #expect(alex.key == Self.familyKey && alex.shown?.spent == 2 * Self.dollar && sam.shown?.spent == 2 * Self.dollar)
    }

    // MARK: What it costs

    @Test func eachPhoneCountsItsOwnAndOnlyATotalIsShared() async throws {
        var (sam, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        try sam.spend(3)
        try alex.spend(1)
        try alex.spend(1)
        #expect(alex.vault.costs.uses.isEmpty && !alex.vault.costs.hasCounted)
        await alex.sync()
        await sam.sync()
        await alex.sync()
        #expect(sam.shown?.spenders.map(\.cost) == [3 * Self.dollar, 2 * Self.dollar])
        #expect(alex.shown?.spenders.map(\.name) == ["Alex", "Sam"] && alex.shown?.spenders.first?.isYou == true)
        #expect(alex.shown?.spent == 5 * Self.dollar)
        // The whole of what Sam's phone was told of Alex's spending.
        let device = try #require(alex.vault.family?.replica?.deviceID)
        let record = try #require(sam.vault.family?.replica?.entries["aispend.\(device.uuidString)"]?.record)
        let json = try JSONSerialization.jsonObject(with: record.encoded()) as? [String: Any]
        let told = (json?["aiKey"] as? [String: Any])?["spent"] as? [String: Any]
        let fields = try #require(told?["_0"] as? [String: Any])
        #expect(Set(fields.keys) == ["keyID", "deviceID", "month", "cents"])
        #expect(fields["month"] as? String == "2027-01" && fields["cents"] as? Int == 200)

        // On their own key, it is their own book, and the family hears nothing of it.
        alex.vault.choosePayer(.own, for: .claude)
        try alex.spend(7)
        #expect(alex.vault.costs.uses.count == 1 && alex.shown?.spent == 5 * Self.dollar)
    }

    @Test func theMonthsLimitHoldsAcrossThePhones() async throws {
        var (sam, alex, _) = try await Self.shared()
        try sam.spend(60)
        try alex.spend(41)
        #expect(sam.stop() == nil && alex.stop() == nil)
        await sam.sync()
        await alex.sync()
        await sam.sync()
        let next = try #require(CostDay(key: "2027-02-01"))
        #expect(alex.stop() == .familyMonth(amount: 100 * Self.dollar, next: next, isMine: false, hasOwn: false))
        #expect(sam.stop() == .familyMonth(amount: 100 * Self.dollar, next: next, isMine: true, hasOwn: false))
        #expect(alex.stop(byItself: true) != nil)
        // It starts again with the month.
        let february = Self.now.addingTimeInterval(17 * 86_400)
        let job = CostJob(BrainSettings(kind: .claude), guess: CostEstimate.question(characters: 40))
        #expect(alex.vault.costStop(job, now: february, calendar: Self.utc) == nil)
    }

    /// Going over is for whoever pays. Anyone else is offered their own key, and only if they have one.
    @Test func onlyWhoeverPaysMayGoOver() {
        let next = CostDay(year: 2027, month: 2, day: 1)
        func choices(mine: Bool, own: Bool, asker: CostAsker = .owner) -> [CostChoice] {
            CostGate.choices(.familyMonth(amount: 1, next: next, isMine: mine, hasOwn: own), asker: asker, onDevice: true)
        }
        #expect(choices(mine: true, own: false) == [.raise, .once, .onDevice, .notNow])
        #expect(choices(mine: false, own: false) == [.onDevice, .notNow])
        #expect(choices(mine: false, own: true) == [.ownKey, .onDevice, .notNow])
        #expect(choices(mine: false, own: true, asker: .child) == [.onDevice, .notNow])
        // A plain yes never spends their own money.
        let stop = CostStop.familyMonth(amount: 1, next: next, isMine: false, hasOwn: true)
        #expect(CostGate.choice(said: "yes please", to: stop, choices: choices(mine: false, own: true)) == nil)
        #expect(CostGate.choice(said: "Use my own key", to: stop, choices: choices(mine: false, own: true)) == .ownKey)
        #expect(CostGate.choice(said: "no, not my own key", to: stop, choices: choices(mine: false, own: true)) == .notNow)
    }

    @Test func theirOwnKeyKeepsItsOwnLimit() async throws {
        var (_, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        alex.vault.costs.setLimits(CostLimits(month: 10 * Self.dollar), for: .claude)
        alex.vault.choosePayer(.own, for: .claude)
        try alex.spend(11)
        guard case .month(let amount, _)? = alex.stop() else {
            Issue.record("Their own limit didn't stop it")
            return
        }
        #expect(amount == 10 * Self.dollar)
        alex.vault.choosePayer(.family, for: .claude)
        #expect(alex.stop() == nil)
    }

    @Test func spendingOnAnOldKeyIsNotCountedToTheNext() async throws {
        var (sam, alex, _) = try await Self.shared()
        try alex.spend(9)
        await alex.sync()
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        try sam.add("second-family-canary")
        for _ in 0..<2 {
            await sam.sync()
            await alex.sync()
        }
        #expect(sam.shown?.spent == 0 && alex.shown?.spent == 0)
    }

    // MARK: When it has run out

    static let refusals: [(BrainKind, Int, String, Bool)] = [
        (.claude, 400, "{\"type\":\"error\",\"error\":{\"type\":\"invalid_request_error\",\"message\":\"Your credit balance is too low to access the API.\"}}", true),
        (.claude, 400, "You have reached your specified API usage limits.", true),
        (.claude, 402, "", true),
        (.claude, 429, "{\"error\":{\"type\":\"rate_limit_error\",\"message\":\"Too many requests\"}}", false),
        (.claude, 400, "messages: text content blocks must be non-empty", false),
        (.claude, 401, "invalid x-api-key", false),
        (.openAI, 429, "{\"error\":{\"message\":\"You exceeded your current quota\",\"type\":\"insufficient_quota\"}}", true),
        (.openAI, 429, "{\"error\":{\"code\":\"api_key_spend_limit_exceeded\"}}", true),
        (.openAI, 429, "{\"error\":{\"code\":\"rate_limit_exceeded\"}}", false),
        (.gemini, 429, "Your project has exceeded its monthly spending cap.", true),
        (.gemini, 429, "Your prepayment credits are depleted.", true),
        (.gemini, 429, "You exceeded your current quota, please try again in 20s", false),
        (.gemini, 500, "credit balance", false)
    ]

    @Test(arguments: refusals)
    func runningOutIsToldFromBeingBusy(kind: BrainKind, status: Int, message: String, ranOut: Bool) {
        #expect(KeyRunOut.isWhy(BrainError.provider(status: status, message: message), kind: kind) == ranOut)
    }

    @Test func aFamilyKeyThatHasRunOutSaysSoAndMovesNothing() async throws {
        var (_, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        let request = try BrainRequest.make(settings: BrainSettings(kind: .claude), apiKey: alex.key, system: "", user: "Hello")
        let id = alex.vault.familyAIKeyID(in: request, kind: .claude)
        #expect(id != nil)
        let refused = BrainError.provider(status: 402, message: "")
        let said = alex.vault.familyKeyError(refused, familyKeyID: id, kind: .claude, now: Self.now, calendar: Self.utc)
        let stopped = said as? FamilyKeyStopped
        #expect(stopped == FamilyKeyStopped(kind: .claude, why: .ranOut, hasOwn: true))
        #expect(SendOutcome.of(said) == .refused)
        #expect(BrainRouting.reason(said, brain: BrainSettings(kind: .claude)).contains("What it costs is yours"))
        #expect(alex.payer == .family && alex.vault.familyKey.ranOut == "2027-01-15")
        // Their own key running out is told as it always was.
        let own = alex.vault.familyKeyError(refused, familyKeyID: nil, kind: .claude, now: Self.now, calendar: Self.utc) as? BrainError
        #expect(own == refused)
        // An answer later says it works again.
        try alex.spend(1)
        #expect(alex.vault.familyKey.ranOut == nil)
    }

    @Test func aRequestIsCountedAgainstTheKeyItWentWith() async throws {
        let (_, alex, _) = try await Self.shared()
        for kind in [BrainKind.claude, .openAI, .gemini] {
            let request = try BrainRequest.make(settings: BrainSettings(kind: kind), apiKey: "a-key-\(kind.rawValue)", system: "", user: "Hello")
            #expect(BrainRequest.key(in: request, kind: kind) == "a-key-\(kind.rawValue)")
            #expect(alex.vault.familyAIKeyID(in: request, kind: kind) == nil)
        }
    }

    // MARK: Kept, and read back

    @Test func anOlderVaultOpensWithNone() throws {
        var older = Vault()
        older.setBrainKey(Self.samsOwn, for: .claude)
        var whole = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(older)) as? [String: Any])
        #expect(whole["familyKey"] != nil)
        whole["familyKey"] = nil
        let opened = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: whole))
        #expect(opened.familyKey == .none)
        #expect(opened.keyPayer(for: .claude) == .own && opened.brainKey(for: .claude) == Self.samsOwn)
    }

    @Test func itIsAllThereAfterTheVaultIsSealedAndOpened() async throws {
        var (_, alex, _) = try await Self.shared()
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        try alex.spend(4)
        let key = VaultCrypto.newKey()
        let opened = try VaultCrypto.open(VaultCrypto.seal(alex.vault, key: key), key: key)
        #expect(opened.familyKey == alex.vault.familyKey)
        #expect(opened.brainKey(for: .claude, now: Self.now, calendar: Self.utc) == Self.familyKey)
        #expect(opened.familyAIKey(now: Self.now, calendar: Self.utc) == alex.shown)
    }

    /// A key for a company this version doesn't know is held as it came, and nothing is made of it.
    @Test func oneFromANewerVersionIsHeldAndNotUsed() throws {
        let record = FamilyRecord(item: FamilyModelTests.items.first { $0.recordName == "aikey" }!, counter: 1, deviceID: FamilyModelTests.phone)
        let text = String(decoding: try record.encoded(), as: UTF8.self).replacingOccurrences(of: "\"claude\"", with: "\"nextai\"")
        #expect(throws: FamilyModelError.unknownKind("aiKey")) { try FamilyRecord.decode(Data(text.utf8)) }
    }

    // MARK: Words

    @Test func theScreensSayAPhoneMayHaveKeptItAndOpenNothing() {
        for kind in BrainKind.allCases where kind.usesYourKey {
            #expect(FamilyKeyWords.mayHaveKept(kind).contains("may have kept it"))
            #expect(FamilyKeyWords.leaving(kind).contains(FamilyKeyWords.company(kind)))
            let words = FamilyKeyWords.making(kind) + FamilyKeyWords.deleting(kind) + [FamilyKeyWords.limiting(kind), FamilyKeyWords.setOneThere(kind)]
            for line in words { #expect(!line.contains("://") && !line.contains("\u{2014}")) }
            #expect(FamilyKeyWords.setOneThere(kind).contains("truly holds"))
        }
        #expect(FamilyKeyWords.seen(by: ["Sam"]).hasPrefix("Sam can see one figure"))
    }

    @Test func whichKeyPaysIsSaidOnlyWhereTheFamilysComesIntoIt() async throws {
        var (sam, alex, _) = try await Self.shared()
        #expect(FamilyKeyWords.pays(for: .openAI, in: alex.vault, now: Self.now, calendar: Self.utc) == nil)
        #expect(FamilyKeyWords.pays(for: .claude, in: alex.vault, now: Self.now, calendar: Self.utc)?.contains("The family's key pays") == true)
        alex.vault.setBrainKey(Self.alexsOwn, for: .claude)
        _ = alex.vault.useOwnKeyForNow(for: .claude, now: Self.now, calendar: Self.utc)
        #expect(FamilyKeyWords.pays(for: .claude, in: alex.vault, now: Self.now, calendar: Self.utc)?.contains("until 1 February") == true)
        try sam.vault.deleteFamilyAIKey(now: Self.now)
        await sam.sync()
        await alex.sync()
        #expect(FamilyKeyWords.pays(for: .claude, in: alex.vault, now: Self.now, calendar: Self.utc)?.contains("it has gone") == true)
    }
}
