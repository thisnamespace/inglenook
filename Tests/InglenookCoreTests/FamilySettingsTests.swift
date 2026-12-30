import Foundation
import Testing
@testable import InglenookCore

/// The family's settings (Michael's yes, 29 Dec 2026): a closed list any adult may set, with Undo.
/// Invented family: Sam (organiser) and Alex, with Ella and Noah (rule 7).
@Suite("Family settings")
struct FamilySettingsTests {
    static let now = FamilyWiringTests.now
    static let shops = ShopRules(shops: [.tesco, .custom("Butcher")], rules: [.aisle(.meatAndFish, at: .custom("Butcher"))])
    static let weeks = WeekCycle(names: ["With Mum", "With Dad"], anchor: "2027-01-04", on: true)
    /// As Home Assistant and the AI companies write them, with nothing real in them.
    static let secrets = ["eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJpbnZlbnRlZDEyMyJ9.c2lnbmF0dXJlMTIzNDU2Nzg5MA",
                          "sk-invented-A1b2C3d4E5f6G7h8I9j0K1l2M3n4"]

    /// Two phones' whole vaults on one fake iCloud, with the children matched on both.
    struct Vaults {
        let cloud: FakeICloud
        var sam: Vault
        var alex: Vault
        let samClient: FakeICloud.Client
        let alexClient: FakeICloud.Client
        let ella: UUID

        mutating func syncSam(_ marks: FamilyOnlyMe = .none, chores: [String: String] = [:]) async {
            _ = await sam.family!.sync(over: samClient, marks: marks, now: FamilySettingsTests.now)
            sam.settleFamilySettings(chores: chores)
        }
        mutating func syncAlex(chores: [String: String] = [:]) async {
            _ = await alex.family!.sync(over: alexClient, marks: .none, now: FamilySettingsTests.now)
            alex.settleFamilySettings(chores: chores)
        }
    }

    static func vaults() async throws -> Vaults {
        let phones = try await FamilyWiringTests.phones()
        func vault(_ state: FamilyState) -> Vault {
            var vault = Vault.fresh
            vault.family = state
            vault.profiles.people = state.replica!.children.map { FamilyProfile(name: $0.name, memberID: $0.id) }
            return vault
        }
        return Vaults(cloud: phones.cloud, sam: vault(phones.sam), alex: vault(phones.alex),
                      samClient: phones.samClient, alexClient: phones.alexClient, ella: phones.ella.id)
    }

    // MARK: The closed list

    @Test func theListIsWhatMichaelSaidYesTo() {
        #expect(Set(FamilySettingKey.allCases.map(\.rawValue))
                == ["homeAddress", "shops", "cupboard", "starChildren", "rewards", "choreStars", "weekNames"])
        #expect(FamilySettingKey.allCases.filter { $0.taking == .offered } == [.homeAddress])
        for never in [FamilyRules.Content.signIn, .privateKey, .accessPolicy, .brainKey, .giftIdeas, .health, .onlyMe] {
            #expect(FamilyRules.mayShare(never, by: .user) != .allowed, "\(never)")
        }
        #expect(FamilyRules.mayShare(.familySetting, by: .assistant) != .allowed)
    }

    @Test(arguments: ["http://sam:invented@homeassistant.local:8123", "sam@homeassistant.local", "http://homeassistant.local:8123/?token=abc",
                      "homeassistant.local:8123/lovelace", "homeassistant.local#access_token=abc", "https://" + secrets[0], secrets[0], secrets[1],
                      "file://server/x", "http://home.example.org", "   ", ""])
    func anAddressWithMoreInItIsRefused(typed: String) throws {
        #expect(throws: FamilyModelError.self) { try SharedHomeAddress(typed: typed) }
        var vault = try Self.organiser()
        vault.homeAssistantHost = typed
        #expect(throws: FamilyReplicaError.self) { try vault.shareFamilySetting(.homeAddress) }
        #expect(vault.family?.replica?.familySetting(.homeAddress) == nil)
    }

    @Test(arguments: [("homeassistant.local:8123", "homeassistant.local:8123"), (" http://192.168.1.20:8123/ ", "192.168.1.20:8123"),
                      ("https://home.example.org", "https://home.example.org"), ("server.tail1234.ts.net", "server.tail1234.ts.net")])
    func aPlainAddressIsKeptAsAnAddress(typed: String, address: String) throws {
        let shared = try SharedHomeAddress(typed: typed)
        #expect(shared.address == address)
        try shared.validate()
    }

    static func organiser() throws -> Vault {
        var vault = Vault.fresh
        vault.family = try FamilyState.organiser(memberName: "Sam", colour: .teal, deviceName: "Sam's iPhone", now: now)
        return vault
    }

    @Test(arguments: secrets) func aTokenOrKeyInAnyWordsIsRefused(secret: String) throws {
        let short = String(secret.filter { $0.isLetter || $0.isNumber }.prefix(30))
        let values: [FamilySettingValue] = [
            .cupboard([secret]), .cupboard(["salt", "key " + short]),
            .rewards([SharedReward(id: "r1", name: short, stars: 5)]), .rewards([SharedReward(id: short, name: "Film", stars: 5)]),
            .shops(SharedShops(ShopRules(shops: [ShopID(rawValue: "custom:" + short)]))),
        ]
        for value in values {
            var vault = try Self.organiser()
            #expect(throws: FamilyReplicaError.refused("Tokens, passwords and sign-ins stay on this phone.")) {
                try vault.family?.replica?.setFamilySetting(value, now: Self.now)
            }
            // Nor can one be put in a record by hand.
            #expect(throws: FamilyModelError.self) {
                try FamilyRecord(item: .familySetting(SharedFamilySetting(value)), counter: 1, deviceID: UUID()).encoded()
            }
        }
    }

    @Test func nothingElseOfTheVaultIsInWhatIsSent() async throws {
        var phones = try await Self.vaults()
        phones.sam.homeAssistantHost = "homeassistant.local:8123"
        phones.sam.homeAssistantToken = "ha-token-canary"
        phones.sam.setBrainKey("brain-key-canary", for: .claude)
        phones.sam.policy = FamilyWiringTests.generousPolicy()
        phones.sam.memory = [MemoryItem(text: "memory-canary", origin: .user)]
        phones.sam.meals.shops = Self.shops
        phones.sam.meals.shops.rules.append(.item("item-canary", at: .tesco))
        phones.sam.meals.cupboard = ["olive oil", "salt"]
        phones.sam.weekCycle = Self.weeks
        phones.sam.stars.on = true
        phones.sam.stars.people = ["Ella"]
        phones.sam.stars.setReward(StarReward(name: "Choose the film", stars: 10, person: "Ella"))
        phones.sam.stars.setValue(3, for: "local-canary")
        phones.sam.stars.setGoal(StarGoal(person: "Ella", name: "goal-canary", target: 9), for: "Ella")
        for key in FamilySettingKey.allCases { try phones.sam.shareFamilySetting(key, chores: ["EXT-1": "local-canary"], now: Self.now) }
        await phones.syncSam(chores: ["EXT-1": "local-canary"])

        let records = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam.family!).filter { $0.key.hasPrefix("setting.") }
        #expect(records.count == FamilySettingKey.allCases.count)
        let sent = try records.values.map { String(decoding: try $0.encoded(), as: UTF8.self) }.joined()
        #expect(sent.contains("homeassistant.local:8123") && sent.contains("olive oil") && sent.contains("EXT-1"))
        for word in ["canary", "allowAndTell", "grants", "cloudVisibility"] { #expect(!sent.contains(word), "\(word)") }
        for payload in await phones.cloud.payloads { #expect(!String(decoding: payload, as: UTF8.self).contains("olive oil")) }
    }

    @Test func someonesHealthAndSomeoneNotMatchedStay() throws {
        var vault = try Self.organiser()
        try vault.family?.replica?.addChild(name: "Percy", colour: .pink, now: Self.now)
        vault.meals.cupboard = ["Percy's allergy milk"]
        #expect(throws: FamilyReplicaError.self) { try vault.shareFamilySetting(.cupboard) }
        // Percy isn't matched to a profile here, so whose reward it is can't be said.
        vault.stars.setReward(StarReward(name: "Cinema", stars: 20, person: "Percy"))
        #expect(throws: FamilyReplicaError.refused(FamilySettingWords.notMatched("Percy"))) { try vault.shareFamilySetting(.rewards) }
    }

    // MARK: Yours, else the family's, else the default

    @Test func theFamilysIsUsedWhereThisPhoneHasNoneAndYoursWins() async throws {
        var phones = try await Self.vaults()
        phones.sam.meals.shops = Self.shops
        phones.sam.weekCycle = Self.weeks
        phones.alex.weekCycle = WeekCycle(names: ["Early", "Late"], on: true)
        let own = phones.alex.weekCycle
        try phones.sam.shareFamilySetting(.shops, now: Self.now)
        try phones.sam.shareFamilySetting(.weekNames, now: Self.now)
        let policy = phones.alex.policy, brain = phones.alex.brain
        await phones.syncSam()
        await phones.syncAlex()

        #expect(phones.alex.meals.shops.shops == Self.shops.shops)
        #expect(phones.alex.meals.shops.rule(.aisle, Aisle.meatAndFish.rawValue)?.shops == [.custom("Butcher")])
        #expect(phones.alex.familySettingStanding(.shops) == .fromFamily)
        #expect(phones.alex.weekCycle == own && phones.alex.familySettingStanding(.weekNames) == .yours)
        #expect(phones.alex.familySettingStanding(.cupboard) == .notShared && phones.alex.meals.cupboard.isEmpty)
        let shown = try #require(phones.alex.family?.replica?.familySetting(.shops))
        #expect(shown.changedBy == "Sam" && shown.at == Self.now && !shown.byMe)
        // No grant, brain or lock changed.
        #expect(phones.alex.policy == policy && phones.alex.brain == brain && phones.alex.app == Vault.fresh.app)
        #expect(phones.alex.networkGuard.allowedHosts.isEmpty)

        // Alex takes the family's, and can go back.
        phones.alex.useFamilySetting(.weekNames)
        #expect(phones.alex.weekCycle == Self.weeks && phones.alex.keepsOwnSetting(.weekNames))
        phones.alex.useOwnSetting(.weekNames)
        #expect(phones.alex.weekCycle == own && phones.alex.familySettingStanding(.weekNames) == .yours)

        // Changing one that came from the family makes it Alex's, and Sam's next change leaves it.
        phones.alex.meals.shops.setUsed(.aldi, true)
        #expect(phones.alex.familySettingStanding(.shops) == .yours)
        phones.sam.meals.shops.setUsed(.lidl, true)
        try phones.sam.shareFamilySetting(.shops, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.meals.shops.shops.contains(.aldi) && !phones.alex.meals.shops.shops.contains(.lidl))
        #expect(phones.sam.familySettingStanding(.shops) == .fromFamily)
    }

    @Test func whatAPriceCheckSendsStaysEachPhonesOwn() async throws {
        var phones = try await Self.vaults()
        phones.sam.meals.shops = ShopRules(shops: [.tesco, .asda], rules: [ShopRule(subject: .nameBrands, shops: [.tesco, .asda], cheapest: true)])
        try phones.sam.shareFamilySetting(.shops, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.meals.shops.shops == [.tesco, .asda])
        #expect(phones.alex.meals.shops.rules.isEmpty)
        #expect(phones.alex.meals.priceChecks == Vault.fresh.meals.priceChecks)
        // Sam's own rule is still there, and stays after Alex changes the family's.
        phones.alex.meals.shops.setUsed(.lidl, true)
        try phones.alex.shareFamilySetting(.shops, now: Self.now)
        await phones.syncAlex()
        await phones.syncSam()
        #expect(phones.sam.meals.shops.shops == [.tesco, .asda, .lidl])
        #expect(phones.sam.meals.shops.rule(.nameBrands)?.cheapest == true)
        #expect(phones.sam.meals.shops.rule(.nameBrands)?.shops == [.tesco, .asda])
    }

    @Test func starsAndRewardsFindTheSameChildAndChoreOnEachPhone() async throws {
        var phones = try await Self.vaults()
        phones.alex.profiles.people = []
        phones.sam.stars.on = true
        phones.sam.stars.people = ["Ella"]
        let film = StarReward(name: "Choose the film", stars: 10, person: "Ella"), anyone = StarReward(name: "Baking", stars: 5)
        phones.sam.stars.setReward(film)
        phones.sam.stars.setReward(anyone)
        phones.sam.stars.setValue(4, for: "sam-1")
        let sams = ["EXT-1": "sam-1", "EXT-2": "sam-2"], alexs = ["EXT-1": "alex-9"]
        for key in [FamilySettingKey.starChildren, .rewards, .choreStars] { try phones.sam.shareFamilySetting(key, chores: sams, now: Self.now) }
        await phones.syncSam(chores: sams)
        await phones.syncAlex()
        // Ella isn't matched on Alex's phone yet, and no reminder has been read, so those parts wait.
        #expect(phones.alex.stars.on && phones.alex.stars.people.isEmpty)
        #expect(phones.alex.stars.rewards.map(\.name) == ["Baking"])
        #expect(phones.alex.familySettingStanding(.rewards) == .fromFamily)

        phones.alex.profiles.people = [FamilyProfile(name: "Ella", memberID: phones.ella)]
        await phones.syncAlex(chores: alexs)
        #expect(phones.alex.stars.people == ["Ella"])
        #expect(Set(phones.alex.stars.rewards) == [film, anyone])
        #expect(phones.alex.stars.value(of: "alex-9") == 4)
        #expect(phones.alex.stars.awards.isEmpty)
    }

    // MARK: Two adults, and Undo

    @Test func twoAdultsChangingTheSameSettingSettlesToOne() async throws {
        var phones = try await Self.vaults()
        phones.sam.meals.cupboard = ["salt"]
        phones.alex.meals.cupboard = ["olive oil"]
        try phones.sam.shareFamilySetting(.cupboard, now: Self.now)
        try phones.alex.shareFamilySetting(.cupboard, now: Self.now)
        for _ in 0..<2 {
            await phones.syncSam()
            await phones.syncAlex()
        }
        let sam = try #require(phones.sam.family?.replica?.familySetting(.cupboard)), alex = try #require(phones.alex.family?.replica?.familySetting(.cupboard))
        #expect(sam.setting == alex.setting && sam.stamp == alex.stamp)
        #expect(phones.sam.meals.cupboard == phones.alex.meals.cupboard)
        #expect([["salt"], ["olive oil"]].contains(phones.sam.meals.cupboard))
        #expect(await phones.cloud.records.keys.filter { $0.hasPrefix("setting.") }.count == 1)
    }

    @Test func eitherAdultUndoesAChangeAndUndoingTheFirstTakesItBack() async throws {
        var phones = try await Self.vaults()
        phones.sam.weekCycle = Self.weeks
        try phones.sam.shareFamilySetting(.weekNames, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        phones.alex.weekCycle.on = false
        try phones.alex.shareFamilySetting(.weekNames, now: Self.now)
        await phones.syncAlex()
        await phones.syncSam()
        #expect(!phones.sam.weekCycle.on)
        #expect(phones.sam.family?.replica?.familySetting(.weekNames)?.changedBy == "Alex")

        try phones.sam.undoFamilySetting(.weekNames, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.sam.weekCycle == Self.weeks && phones.alex.weekCycle == Self.weeks)
        #expect(phones.alex.family?.replica?.familySetting(.weekNames)?.changedBy == "Sam")

        // One set for the first time has nothing before it: Undo takes it back from the family. Alex goes
        // back to the default, and Sam, who set it, keeps it.
        phones.sam.meals.cupboard = ["salt"]
        try phones.sam.shareFamilySetting(.cupboard, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.meals.cupboard == ["salt"])
        try phones.alex.undoFamilySetting(.cupboard, now: Self.now)
        await phones.syncAlex()
        await phones.syncSam()
        #expect(phones.alex.meals.cupboard.isEmpty && phones.alex.familySettingStanding(.cupboard) == .notShared)
        #expect(phones.sam.meals.cupboard == ["salt"] && phones.sam.familySettingStanding(.cupboard) == .notShared)
        // And it can be shared again after.
        try phones.sam.shareFamilySetting(.cupboard, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        #expect(phones.alex.meals.cupboard == ["salt"])
    }

    @Test func leavingPutsBackWhatWasThere() async throws {
        var phones = try await Self.vaults()
        phones.sam.meals.cupboard = ["salt"]
        phones.sam.weekCycle = Self.weeks
        phones.alex.weekCycle = WeekCycle(names: ["Early", "Late"], on: true)
        let own = phones.alex.weekCycle
        for key in [FamilySettingKey.cupboard, .weekNames] { try phones.sam.shareFamilySetting(key, now: Self.now) }
        await phones.syncSam()
        await phones.syncAlex()
        phones.alex.useFamilySetting(.weekNames)
        _ = try await phones.alex.family!.leave(over: phones.alexClient, now: Self.now)
        phones.alex.settleFamilySettings()
        #expect(phones.alex.meals.cupboard.isEmpty && phones.alex.weekCycle == own)
    }

    // MARK: Home Assistant's address

    @Test func takingAnAddressInConnectsNothing() async throws {
        var phones = try await Self.vaults()
        phones.sam.homeAssistantHost = "http://homeassistant.local:8123/"
        phones.sam.homeAssistantToken = "ha-token-canary"
        try phones.sam.shareFamilySetting(.homeAddress, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        // Offered, and nothing here has changed.
        #expect(phones.alex.familySettingStanding(.homeAddress) == .offered("homeassistant.local:8123"))
        #expect(phones.alex.homeAssistantHost.isEmpty)

        let policy = phones.alex.policy
        let problem = phones.alex.takeFamilyHomeAddress()
        #expect(problem == nil)
        #expect(phones.alex.homeAssistantHost == "homeassistant.local:8123")
        #expect(phones.alex.familySettingStanding(.homeAddress) == .fromFamily)
        #expect(phones.alex.homeAssistantToken.isEmpty && phones.alex.policy == policy)
        #expect(phones.alex.policy.grant(for: .homeAssistant).access == .off)
        #expect(phones.alex.networkGuard.allowedHosts.isEmpty)
        #expect(phones.alex.ledger.isEmpty)
    }

    @Test func aSignInGoesOnlyToTheAddressItWasGivenFor() async throws {
        var phones = try await Self.vaults()
        phones.sam.homeAssistantHost = "homeassistant.local:8123"
        try phones.sam.shareFamilySetting(.homeAddress, now: Self.now)
        await phones.syncSam()
        phones.alex.homeAssistantHost = "192.168.1.20:8123"
        phones.alex.homeAssistantToken = "invented-token"
        await phones.syncAlex()
        let refusal = phones.alex.takeFamilyHomeAddress()
        #expect(refusal == FamilySettingWords.connected)
        #expect(phones.alex.homeAssistantHost == "192.168.1.20:8123")
    }

    // MARK: Children

    @Test func aChildNeverChangesOne() async throws {
        var phones = try await Self.vaults()
        phones.sam.meals.cupboard = ["salt"]
        try phones.sam.shareFamilySetting(.cupboard, now: Self.now)
        await phones.syncSam()
        await phones.syncAlex()
        // Refused at the gate.
        let members = phones.sam.family!.replica!.members
        let sweets = FamilyItem.familySetting(SharedFamilySetting(.cupboard(["sweets"])))
        #expect(FamilyShareGate.check(sweets, me: phones.ella, members: members) == .refused(FamilySettingWords.adultsOnly))

        // Written in a child's name behind the phones' backs: not taken in, and the family's goes over it.
        let key = try #require(phones.sam.family?.replica?.currentKey)
        let planted = FamilyRecord(item: sweets, counter: 50, deviceID: UUID(), author: phones.ella, at: Self.now)
        await phones.cloud.plant(FamilyCloudRecord(name: planted.name, type: .item,
                                                   payload: try key.seal(planted.encoded(), recordName: planted.name, recordType: FamilyReplica.itemType)))
        await phones.syncAlex()
        await phones.syncSam()
        #expect(phones.alex.meals.cupboard == ["salt"] && phones.sam.meals.cupboard == ["salt"])
        #expect(phones.alex.family?.replica?.familySetting(.cupboard)?.changedBy == "Sam")
        let record = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam.family!)[planted.name]
        #expect(record?.counter == 51 && record?.author == phones.sam.family?.replica?.memberID)
    }

    // MARK: Only me

    @Test func aChoreInAnOnlyMeListIsLeftOut() async throws {
        var phones = try await Self.vaults()
        phones.sam.stars.setValue(3, for: "sam-1")
        phones.sam.stars.setValue(2, for: "sam-2")
        try phones.sam.shareFamilySetting(.choreStars, chores: ["EXT-1": "sam-1", "EXT-PRIVATE": "sam-2"], now: Self.now)
        await phones.syncSam(FamilyOnlyMe(.none, privateReminders: ["EXT-PRIVATE"]), chores: ["EXT-1": "sam-1"])
        let records = try await FamilyWiringTests.openedRecords(phones.cloud, with: phones.sam.family!)
        #expect(records[SharedFamilySetting.recordName(.choreStars)]?.item == .familySetting(SharedFamilySetting(.choreStars(["EXT-1": 3]))))
        #expect(phones.sam.stars.value(of: "sam-2") == 2)
    }

    // MARK: Older and newer versions

    @Test func anOlderVaultOpens() throws {
        let old = #"{"version":1,"policy":{"grants":{}},"brain":{"kind":"onDevice","model":"system","ollamaHost":""},"homeAssistantHost":"","personTags":{},"skills":[],"memory":[],"ledger":[],"family":{"sharing":{"meals":true}}}"#
        var vault = try JSONDecoder().decode(Vault.self, from: Data(old.utf8))
        #expect(vault.family?.sharing.meals == true)
        #expect(vault.family?.settings == FamilySettingsHere())
        let changed = vault.settleFamilySettings()
        #expect(!changed)
        for key in FamilySettingKey.allCases { #expect(vault.familySettingStanding(key) == .notShared) }
    }

    @Test func whereASettingCameFromIsKeptInTheVault() async throws {
        var phones = try await Self.vaults()
        phones.sam.weekCycle = Self.weeks
        phones.sam.meals.shops = Self.shops
        phones.alex.meals.shops = ShopRules(shops: [.aldi])
        for key in [FamilySettingKey.weekNames, .shops] { try phones.sam.shareFamilySetting(key, now: Self.now) }
        await phones.syncSam()
        await phones.syncAlex()
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(phones.alex))
        #expect(back.family?.settings == phones.alex.family?.settings)
        #expect(back.familySettingStanding(.weekNames) == .fromFamily && back.familySettingStanding(.shops) == .yours)
        // A copy for another device carries nothing of the family's.
        #expect(phones.alex.forAnotherDevice().family == nil)
        // One a newer version kept is dropped alone.
        let newer = #"{"taken":{"briefingTime":{"stamp":"1"}},"mine":["shops","assistantName"]}"#
        #expect(try JSONDecoder().decode(FamilySettingsHere.self, from: Data(newer.utf8)).mine == [.shops])
    }

    @Test(arguments: [("assistantName", 1), ("weekNames", 2)])
    func aNewerVersionsSettingIsHeldAndNotLost(setting: String, format: Int) async throws {
        var phones = try await Self.vaults()
        let sam = try #require(phones.sam.family?.replica?.memberID), device = try #require(phones.sam.family?.replica?.deviceID)
        let key = try #require(phones.sam.family?.replica?.currentKey)
        let name = "setting." + FamilyItem.hashed(setting)
        let bytes = try JSONSerialization.data(withJSONObject: [
            "v": 1, "kind": "familySetting", "counter": 1, "device": device.uuidString, "deleted": false, "author": sam.uuidString,
            "familySetting": ["key": setting, "format": format, "value": ["text": "Ingle"]],
        ])
        await phones.cloud.plant(FamilyCloudRecord(name: name, type: .item, payload: try key.seal(bytes, recordName: name, recordType: FamilyReplica.itemType)))
        await phones.syncAlex()
        await phones.syncSam()
        #expect(phones.alex.family?.replica?.held[name] != nil)
        #expect(phones.alex.family?.replica?.updateNote != nil)
        #expect(phones.alex.weekCycle == Vault.fresh.weekCycle)
        if let known = FamilySettingKey(rawValue: setting) {
            #expect(phones.alex.family?.replica?.familySettingIsNewer(known) == true)
            #expect(throws: FamilyReplicaError.self) { try phones.alex.shareFamilySetting(known, now: Self.now) }
        }
        // It gets across a change of keys, word for word.
        try phones.sam.family?.replica?.changeKeys()
        await phones.syncSam()
        await phones.syncAlex()
        let stored = try #require(await phones.cloud.records[name]?.record.payload)
        let now = try #require(phones.sam.family?.replica?.currentKey)
        #expect(now.epoch > key.epoch)
        #expect(try now.open(stored, recordName: name, recordType: FamilyReplica.itemType) == bytes)
    }

    @Test func aLongSettingStillGoes() throws {
        let staples = (0..<MealBook.maxCupboardItems).map { "\($0) " + String(repeating: "é", count: 90) }
        var vault = try Self.organiser()
        try vault.family?.replica?.setFamilySetting(.cupboard(staples), now: Self.now)
        try vault.family?.replica?.setFamilySetting(.cupboard(staples.reversed()), now: Self.now)
        let shown = try #require(vault.family?.replica?.familySetting(.cupboard))
        // Too long to go beside the one before it, so there is nothing to go back to but none.
        #expect(shown.setting.previous == nil)
        #expect(try vault.family?.replica?.outgoingItems().isEmpty == false)
    }

    @Test func noneOfItIsAvailableInThisBuild() {
        #expect(!MultiDevice.inThisBuild)
        #expect(!FamilyState.mayUseICloud(policy: FamilyWiringTests.generousPolicy()))
    }
}
