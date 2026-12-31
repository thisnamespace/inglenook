import Foundation
import Testing
@testable import InglenookCore

/// The setup one person's devices share (31 Dec 2026), with a fake zone and two or three devices. Invented names
/// only (rule 7).
@Suite struct SharedSetupTests {
    typealias Device = OwnDevicesTests.Device

    /// The new device asks, the codes are compared, and it is approved.
    static func join(_ other: inout Device, to phone: inout Device) async throws {
        try await other.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        let code = try #require(other.state.safetyCode)
        let confirmed = other.vault.ownDevices!.confirmSafetyCode(code)
        #expect(confirmed)
        try phone.vault.ownDevices!.approve(join, code: code)
        try await phone.sync()
        try await other.sync()
    }

    static func phoneVault() -> Vault {
        var vault = OwnDevicesTests.samsVault()
        vault.brain = BrainSettings(kind: .claude)
        vault.policy.set(Grant(access: .read, cloudVisibility: .summary), for: .calendar)
        vault.policy.learning.set(.off, for: .ask)
        vault.setBrain(BrainChoice(kind: .onDevice), for: .mealIdeas)
        vault.app.keepConversations = .oneHour
        return vault
    }

    static func pair(_ zone: FakePrivateZone, pad: Vault = Vault()) async throws -> (Device, Device) {
        var phone = Device("Sam's iPhone", zone: zone, vault: phoneVault())
        var tablet = Device("Sam's iPad", zone: zone, vault: pad)
        try await phone.sync()
        try await join(&tablet, to: &phone)
        return (phone, tablet)
    }

    static func setUpPad() -> Vault {
        var vault = Vault()
        vault.brain = BrainSettings(kind: .openAI)
        return vault
    }

    /// What the zone holds, opened as an approved device would.
    static func opened(_ zone: FakePrivateZone, by device: Device) async throws -> String {
        let key = try #require(device.state.currentKey)
        var all = ""
        for stored in await zone.records.values where stored.record.type == .deviceItem {
            let plain = try key.open(stored.record.payload, recordName: stored.record.name, recordType: "DeviceItem")
            all += String(decoding: plain, as: UTF8.self) + "\n"
            // Parts are JSON inside JSON, so read them too.
            if let item = try? FamilyJSON.decoder.decode(OwnDeviceItem.self, from: plain), let body = item.body {
                all += String(decoding: body, as: UTF8.self) + "\n"
            }
        }
        return all
    }

    // MARK: A new device, and one already used

    @Test func aNewDeviceTakesTheWholeSetupWithNothingToAsk() async throws {
        let (phone, pad) = try await Self.pair(FakePrivateZone(account: "sam"))
        #expect(!pad.state.isChoosingSetup)
        #expect(pad.vault.brain == phone.vault.brain)
        #expect(pad.vault.policy.grant(for: .calendar) == phone.vault.policy.grant(for: .calendar))
        #expect(pad.vault.policy.learning.mode(for: .ask) == .off)
        #expect(pad.vault.brain(for: .mealIdeas).kind == .onDevice)
        #expect(pad.vault.app.keepConversations == .oneHour)
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        #expect(pad.vault.cloudConsents.isEmpty)
        #expect(pad.news.isEmpty)
        #expect(pad.vault.setupHere.aside == nil)
    }

    @Test func aDeviceAlreadySetUpAsksBeforeAnythingChanges() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone, pad: Self.setUpPad())
        #expect(pad.state.isChoosingSetup)
        #expect(pad.vault.brain.kind == .openAI)
        #expect(pad.vault.brainKey(for: .claude) == nil)
        try await pad.sync()
        try await phone.sync()
        #expect(phone.vault.brain.kind == .claude)
        let choice = try #require(pad.vault.setupChoice())
        #expect(choice.others == ["Sam's iPhone"])
        #expect(choice.othersLastUsed != nil)
        #expect(choice.changes.contains("Which AI answers"))
        #expect(!choice.changes.joined().contains("canary"))
    }

    /// The zone's records as they stand, by name and change tag.
    static func tags(_ zone: FakePrivateZone) async -> [String: String] {
        await zone.records.mapValues { $0.record.tag ?? "" }
    }

    @Test(arguments: [false, true])
    func goingBackToHowThisDeviceWasLeavesTheGroupAsItIs(threeDevices: Bool) async throws {
        let zone = FakePrivateZone(account: "sam")
        var own = Self.setUpPad()
        own.setBrainKey("sk-pads-own-canary", for: .openAI)
        var (phone, pad) = try await Self.pair(zone, pad: own)
        var mac = Device("Sam's Mac", zone: zone)
        if threeDevices {
            try await Self.join(&mac, to: &phone)
        }
        pad.vault.chooseSetup(keepMine: false)
        try await pad.sync()
        try await phone.sync()
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        #expect(pad.vault.setupKeysGoingBackRemoves == [.claude])
        let aside = try #require(pad.vault.setupHere.aside)
        #expect(aside.wasThisDevice && aside.goBackTitle(device: "iPad") == "Go back to how this iPad was")

        // As the app does: stop syncing, then put it back.
        var leaving = pad.state
        let result = await OwnDeviceSync.leave(&leaving, over: pad.client)
        #expect(result.reached)
        pad.vault.ownDevices = nil
        let sent = await Self.tags(zone)
        pad.vault.goBackSetup()
        pad.vault.noteSetupChange()
        #expect(OwnDeviceSync.applySetup(to: &pad.vault).isEmpty)
        let nothingToSend = pad.vault.readyToSync() == nil
        let after = await Self.tags(zone)
        #expect(nothingToSend)
        #expect(after == sent)

        #expect(pad.vault.brain.kind == .openAI)
        #expect(pad.vault.policy.grant(for: .calendar).access == .off)
        #expect(pad.vault.brainKey(for: .openAI) == "sk-pads-own-canary")
        #expect(pad.vault.brainKey(for: .claude) == nil)
        #expect(pad.vault.setupHere.aside == nil)
        try await phone.sync()
        #expect(phone.vault.brain.kind == .claude)
        #expect(phone.vault.brainKey(for: .claude) == "sk-test-canary")
        if threeDevices {
            try await mac.sync()
            #expect(mac.vault.brain.kind == .claude)
            #expect(mac.vault.brainKey(for: .claude) == "sk-test-canary")
        }
    }

    @Test func aKeyTypedHereAfterJoiningIsNotTakenAway() async throws {
        var (_, pad) = try await Self.pair(FakePrivateZone(account: "sam"), pad: Self.setUpPad())
        pad.vault.chooseSetup(keepMine: false)
        pad.vault.setBrainKey("sk-typed-on-the-pad", for: .claude)
        #expect(pad.vault.setupKeysGoingBackRemoves.isEmpty)
        pad.vault.goBackSetup()
        #expect(pad.vault.ownDevices == nil)
        #expect(pad.vault.brainKey(for: .claude) == "sk-typed-on-the-pad")
    }

    @Test(arguments: [false, true])
    func goingBackToHowTheOthersWereChangesThemToo(threeDevices: Bool) async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone, pad: Self.setUpPad())
        var mac = Device("Sam's Mac", zone: zone)
        if threeDevices {
            try await Self.join(&mac, to: &phone)
        }
        pad.vault.chooseSetup(keepMine: true)
        try await pad.sync()
        try await phone.sync()
        #expect(phone.vault.brain.kind == .openAI)
        #expect(pad.vault.setupHere.aside?.wasThisDevice == false)
        #expect(pad.vault.setupKeysGoingBackRemoves.isEmpty)
        pad.vault.goBackSetup()
        #expect(pad.vault.ownDevices != nil)
        #expect(pad.vault.brain.kind == .claude)
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        try await pad.sync()
        try await phone.sync()
        #expect(phone.vault.brain.kind == .claude)
        if threeDevices {
            try await mac.sync()
            #expect(mac.vault.brain.kind == .claude)
        }
    }

    @Test func keepingThisDevicesSetupChangesTheOthersAndSaysSoOnce() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone, pad: Self.setUpPad())
        pad.vault.chooseSetup(keepMine: true)
        #expect(pad.vault.brain.kind == .openAI)
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        #expect(pad.vault.setupHere.aside?.wasThisDevice == false)
        try await pad.sync()
        try await phone.sync()
        #expect(phone.vault.brain.kind == .openAI)
        #expect(phone.news.count == 1 && phone.news[0].hasPrefix("Changed on Sam's iPad: "))
        try await phone.sync()
        #expect(phone.news.count == 1)
    }

    @Test func theSetAsideSetupGoesAfterSevenDays() {
        var vault = Vault()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        vault.setupHere.aside = SetupAside(at: start, wasThisDevice: true, values: [:])
        vault.expireSetupAside(now: start.addingTimeInterval(6 * 86_400))
        #expect(vault.setupHere.aside != nil)
        vault.expireSetupAside(now: start.addingTimeInterval(7 * 86_400))
        #expect(vault.setupHere.aside == nil)
    }

    // MARK: Changes on two and three devices

    @Test func theNewestChangeWinsWhicheverSyncsFirst() async throws {
        for phoneFirst in [true, false] {
            var (phone, pad) = try await Self.pair(FakePrivateZone(account: "sam"))
            let start = Date().addingTimeInterval(100)
            phone.vault.app.keepConversations = .oneDay
            phone.vault.noteSetupChange(now: start)
            pad.vault.app.keepConversations = .oneWeek
            pad.vault.noteSetupChange(now: start.addingTimeInterval(60))
            if phoneFirst {
                try await phone.sync()
                try await pad.sync()
                try await phone.sync()
            } else {
                try await pad.sync()
                try await phone.sync()
                try await pad.sync()
            }
            #expect(phone.vault.app.keepConversations == .oneWeek)
            #expect(pad.vault.app.keepConversations == .oneWeek)
        }
    }

    @Test func mergingGivesTheSameBookInEveryOrder() {
        let one = UUID(), two = UUID(), three = UUID()
        func book(_ device: UUID, _ at: Int64, _ value: String) -> SetupBook {
            var book = SetupBook()
            book.entries["keep"] = SetupEntry(value: .string(value), at: at, device: device)
            book.entries["own." + value] = SetupEntry(value: .bool(true), at: at, device: device)
            book.seen[device.uuidString] = at
            return book
        }
        let books = [book(one, 5, "a"), book(two, 9, "b"), book(three, 9, "c")]
        var results: [SetupBook] = []
        for order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
            var merged = SetupBook()
            for index in order { merged.merge(books[index]) }
            merged.merge(books[order[0]])
            results.append(merged)
        }
        for result in results { #expect(result == results[0]) }
        #expect(results[0].entries.count == 4)
    }

    @Test func aChangeOnOneOfThreeReachesTheOthers() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone)
        var mac = Device("Sam's Mac", zone: zone)
        try await Self.join(&mac, to: &phone)
        try await pad.sync()
        mac.vault.policy.set(Grant(access: .readWrite, approvals: ["calendar.create": .never]), for: .calendar)
        mac.vault.noteSetupChange()
        try await mac.sync()
        try await phone.sync()
        try await pad.sync()
        #expect(phone.vault.policy.grant(for: .calendar).access == .readWrite)
        #expect(pad.vault.policy.grant(for: .calendar) == mac.vault.policy.grant(for: .calendar))
        #expect(pad.news.last?.hasPrefix("Changed on Sam's Mac: ") == true)
    }

    // MARK: Leaving, rejoining and removing

    @Test func leavingKeepsEverythingAndRejoiningAsksAgain() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone)
        var leaving = pad.state
        let result = await OwnDeviceSync.leave(&leaving, over: pad.client)
        #expect(result.reached)
        pad.vault.ownDevices = nil
        #expect(pad.vault.brain.kind == .claude && pad.vault.brainKey(for: .claude) == "sk-test-canary")
        pad.vault.brain = BrainSettings(kind: .openAI)
        pad.vault.noteSetupChange()
        #expect(OwnDeviceSync.applySetup(to: &pad.vault).isEmpty)
        try await phone.sync()
        pad.vault.ownDevices = OwnDeviceState(deviceName: "Sam's iPad")
        try await Self.join(&pad, to: &phone)
        #expect(pad.state.isChoosingSetup)
        #expect(pad.vault.brain.kind == .openAI)
    }

    @Test func aRemovedDeviceGetsNothingNew() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone)
        try phone.vault.ownDevices!.remove(pad.state.deviceID)
        try await phone.sync()
        phone.vault.setBrainKey("sk-newer-canary", for: .claude)
        phone.vault.noteSetupChange()
        try await phone.sync()
        try await pad.sync()
        #expect(pad.state.stoppedNotice != nil)
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
    }

    // MARK: Keys and tokens

    @Test func keysAreSealedForApprovedDevicesOnly() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.phoneVault())
        try await phone.sync()
        var stranger = Device("Sam's iPad", zone: zone)
        try await stranger.sync()
        try await stranger.sync()
        #expect(stranger.vault.brainKey(for: .claude) == nil)
        for payload in await zone.payloads {
            #expect(!String(decoding: payload, as: UTF8.self).contains("sk-test-canary"))
        }
    }

    @Test func noOtherTokenOrPasswordIsEverSent() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = try SealedZoneFormatTests.fullVault()
        vault.ownDevices = nil
        var phone = Device("Sam's iPhone", zone: zone, vault: vault)
        try await phone.sync()
        let sent = try await Self.opened(zone, by: phone)
        #expect(sent.contains("sk-test-canary"))
        for canary in ["ha-token-canary", "google-refresh-canary", "google-access-canary", "canary-sent-line", "capture-key-canary"] {
            #expect(!sent.contains(canary), "\(canary) was sent")
        }
    }

    @Test func withSharingOffNoKeyIsCarriedAndNoneIsDeleted() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone)
        phone.vault.setupHere.shareKeys = false
        phone.vault.noteSetupChange()
        try await phone.sync()
        try await pad.sync()
        #expect(!pad.vault.setupHere.shareKeys)
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        let sent = try await Self.opened(zone, by: phone)
        #expect(!sent.contains("sk-test-canary"))
        phone.vault.setBrainKey("sk-only-here", for: .claude)
        phone.vault.noteSetupChange()
        try await phone.sync()
        try await pad.sync()
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
    }

    @Test func aKeyDeletedOnOneIsDeletedOnTheOthers() async throws {
        var (phone, pad) = try await Self.pair(FakePrivateZone(account: "sam"))
        phone.vault.setBrainKey(nil, for: .claude)
        phone.vault.noteSetupChange()
        try await phone.sync()
        try await pad.sync()
        #expect(pad.vault.brainKey(for: .claude) == nil)
    }

    // MARK: Forged, old, foreign and newer records

    @Test func onlyACurrentRecordFromAnApprovedDeviceIsTaken() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.pair(zone)
        let first = try #require(await zone.records["setup"]?.record)
        phone.vault.app.keepConversations = .oneWeek
        phone.vault.noteSetupChange()
        try await phone.sync()
        try await pad.sync()
        #expect(pad.vault.app.keepConversations == .oneWeek)

        // An older copy put back changes nothing.
        await zone.plant(first)
        try await pad.sync()
        #expect(pad.vault.app.keepConversations == .oneWeek)

        var book = SetupBook()
        book.entries["keep"] = SetupEntry(value: .string(ConversationKeep.thirtyDays.rawValue), at: .max / 2, device: UUID())
        let current = try #require(phone.state.currentKey)
        func record(_ version: Int, from: UUID, key: FamilyKey) throws -> FamilyCloudRecord {
            let plain = try JSONEncoder().encode(SetupRecord(version: version, from: from, book: book))
            return FamilyCloudRecord(name: "setup", type: .deviceItem, payload: try key.seal(plain, recordName: "setup", recordType: "DeviceItem"))
        }
        // Sealed with another key, written by a device that was never approved, and from a newer version.
        let forged = try record(1, from: phone.state.deviceID, key: FamilyKey(epoch: current.epoch))
        let foreign = try record(1, from: UUID(), key: current)
        let newer = try record(2, from: phone.state.deviceID, key: current)
        for planted in [forged, foreign, newer] {
            await zone.plant(planted)
            try await pad.sync()
            #expect(pad.vault.app.keepConversations == .oneWeek)
        }
    }

    @Test func anUnknownSourceOrLevelIsHeldAndNeverWidened() async throws {
        var (_, pad) = try await Self.pair(FakePrivateZone(account: "sam"))
        let other = UUID()
        pad.vault.ownDevices!.setup.book.entries["source.teleport.access"] = SetupEntry(value: .string("readWrite"), at: .max / 2, device: other)
        pad.vault.ownDevices!.setup.book.entries["source.calendar.access"] = SetupEntry(value: .string("everything"), at: .max / 2, device: other)
        OwnDeviceSync.applySetup(to: &pad.vault)
        #expect(pad.vault.policy.grant(for: .calendar).access == .read)
        #expect(pad.state.setup.book.entries["source.teleport.access"] != nil)
        #expect(pad.state.setup.book.entries["source.calendar.access"]?.value == .string("everything"))
    }

    @Test func aSourceThatNeedsThePersonStaysOffUntilTheyFinishIt() async throws {
        var (phone, pad) = try await Self.pair(FakePrivateZone(account: "sam"))
        phone.vault.policy.set(Grant(access: .read), for: .photos)
        phone.vault.noteSetupChange()
        try await phone.sync()
        // As the app does, without the helper's sync, which needs nothing.
        var state = pad.state
        let local = try pad.vault.ownDeviceRecords()
        _ = await OwnDeviceSync.run(&state, local: local, setup: pad.vault.setupValues(), over: pad.client)
        pad.vault.ownDevices = state
        OwnDeviceSync.applySetup(to: &pad.vault, needing: [.photos])
        #expect(pad.vault.policy.grant(for: .photos).access == .off)
        #expect(pad.vault.setupToFinish == [.photos])
        #expect(pad.vault.setupGrant(for: .photos).access == .read)
        // Finishing it, or iOS already allowing it, doesn't change what the others have.
        try await pad.sync()
        #expect(pad.vault.policy.grant(for: .photos).access == .read)
        try await phone.sync()
        #expect(phone.vault.policy.grant(for: .photos).access == .read)
    }

    // MARK: Older vaults, and the lists

    @Test func anOlderVaultOpens() throws {
        var vault = Vault()
        vault.ownDevices = OwnDeviceState()
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        object["setupHere"] = nil
        var state = try #require(object["ownDevices"] as? [String: Any])
        state["setup"] = nil
        object["ownDevices"] = state
        let old = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.setupHere.shareKeys && old.setupHere.aside == nil)
        #expect(old.ownDevices?.setup == SetupState())
    }

    @Test func everyVaultFieldIsASectionOrInOneList() {
        let sections = Set(OwnDeviceSection.allCases.map(\.rawValue))
        for key in [Vault.CodingKeys.moneyMonths, .moneyLock, .healthPlan, .movement, .foodLog] { #expect(VaultSync.staysHere[key] != nil, "\(key) stays on each device") }
        let lists = [VaultSync.shared, VaultSync.byHand, VaultSync.staysHere]
        for key in Vault.CodingKeys.allCases {
            let count = lists.filter { $0[key] != nil }.count
            #expect(count == (sections.contains(key.rawValue) ? 0 : 1), "\(key.rawValue) is in \(count) lists")
        }
        for list in lists {
            for reason in list.values { #expect(!reason.isEmpty) }
        }
    }
}
