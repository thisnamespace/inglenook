import Foundation
import Testing
@testable import InglenookCore

/// One person's own devices kept in step through their private "Devices" zone (stage 3, switched
/// off in this build), with a fake zone. Invented names only (rule 7).
@Suite struct OwnDevicesTests {
    /// One of Sam's devices: its vault, and its way to the zone.
    struct Device {
        var vault: Vault
        let client: FakePrivateZone.Client
        /// What this device has said changed here.
        var news: [String] = []

        init(_ name: String, zone: FakePrivateZone, vault: Vault = Vault()) {
            self.vault = vault
            self.vault.ownDevices = OwnDeviceState(deviceName: name)
            client = zone.client(device: name)
        }

        var state: OwnDeviceState { vault.ownDevices! }

        /// What the app does: sync, and again at once if something was combined here.
        @discardableResult
        mutating func sync(now: Date = Date()) async throws -> OwnDeviceSyncReport {
            var report = try await syncOnce(now: now)
            for _ in 0..<3 where !report.offline && state.hasCombined { report.sends += try await syncOnce(now: now).sends }
            return report
        }

        /// One sync: take in what arrived, and write the Sent log line.
        mutating func syncOnce(now: Date) async throws -> OwnDeviceSyncReport {
            let ready = try #require(vault.readyToSync())
            var state = ready.state
            let local = ready.local
            let report = await OwnDeviceSync.run(&state, local: local, setup: vault.setupValues(), over: client, now: now)
            vault.ownDevices = state
            OwnDeviceSync.applyArrivals(to: &vault, now: now)
            news += OwnDeviceSync.applySetup(to: &vault, now: now)
            if let line = report.sentLog(at: Date()) { vault.record(line) }
            return report
        }

        mutating func remember(_ text: String) {
            vault.memory.append(MemoryItem(text: text, origin: .user))
        }

        var memory: [String] { vault.memory.map(\.text).sorted() }
    }

    static func samsVault() -> Vault {
        var vault = Vault()
        vault.setBrainKey("sk-test-canary", for: .claude)
        vault.homeAssistantToken = "ha-token-canary"
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        return vault
    }

    /// Sam's iPhone starts, Sam's iPad joins and is approved after the codes are compared.
    static func inStep(_ zone: FakePrivateZone, phone: Vault = samsVault()) async throws -> (Device, Device) {
        var phone = Device("Sam's iPhone", zone: zone, vault: phone)
        var pad = Device("Sam's iPad", zone: zone)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        let code = try #require(pad.state.safetyCode)
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(code)
        #expect(confirmed)
        try phone.vault.ownDevices!.approve(join, code: code)
        try await phone.sync()
        try await pad.sync()
        return (phone, pad)
    }

    // MARK: Starting

    @Test func aFreshInstallHasNoStateAndSendsNothing() async throws {
        let vault = Vault()
        #expect(vault.ownDevices == nil)
        #expect(MultiDevice.allows(.ownDevices, switchedOn: vault.ownDevices != nil) == false)
        let zone = FakePrivateZone(account: "sam")
        #expect(await zone.records.isEmpty)
    }

    @Test func theFirstDeviceMakesTheKeyAndSealsEverything() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        let report = try await phone.sync()
        #expect(phone.state.phase == .member)
        #expect(phone.state.epoch == 1)
        #expect(phone.state.approvedDevices.map(\.name) == ["Sam's iPhone"])
        #expect(phone.state.waitingToSend == 0)
        let records = await zone.records
        #expect(records["section.memory"]?.record.type == .deviceItem)
        #expect(records["epoch.1"] != nil)
        #expect(report.sends.contains { $0.type == .deviceItem })
        // Nothing more goes once everything is there.
        let again = try await phone.sync()
        #expect(again.sends.isEmpty)
        #expect(again.sentLog(at: Date()) == nil)
    }

    @Test func anOldStateShapeStillOpens() throws {
        let key = FamilyDeviceKey()
        let id = UUID()
        let old = "{\"deviceID\":\"\(id.uuidString)\",\"deviceKeyRaw\":\"\(key.rawRepresentation.base64EncodedString())\"}"
        let state = try JSONDecoder().decode(OwnDeviceState.self, from: Data(old.utf8))
        #expect(state.deviceID == id)
        #expect(state.phase == .starting)
        #expect(state.deviceName.isEmpty)
        let again = try JSONDecoder().decode(OwnDeviceState.self, from: JSONEncoder().encode(state))
        #expect(again == state)
    }

    // MARK: Joining

    @Test func aNewDeviceJoinsComparesTheCodeAndOpensTheMemory() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        var pad = Device("Sam's iPad", zone: zone)
        try await phone.sync()
        try await pad.sync()
        #expect(pad.state.phase == .joining)
        let padCode = try #require(pad.state.safetyCode)
        #expect(OwnDeviceState.digits(padCode).count == 40)
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        #expect(join.title == "Sam's iPad wants to keep in step")
        #expect(phone.state.safetyCode(for: join) == padCode)
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(padCode)
        #expect(confirmed)
        try phone.vault.ownDevices!.approve(join, code: padCode)
        try await phone.sync()
        try await pad.sync()
        #expect(pad.state.phase == .member)
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
        #expect(Set(pad.state.approvedDevices.map(\.name)) == ["Sam's iPhone", "Sam's iPad"])
        #expect(pad.state.approvedDevices.first?.name == "Sam's iPad")
        try await phone.sync()
        #expect(phone.state.otherDevices.map(\.name) == ["Sam's iPad"])
        // In step, nothing goes back and forth.
        #expect(try await pad.sync().sends.isEmpty)
        #expect(try await phone.sync().sends.isEmpty)
    }

    @Test func aWrongCodeIsRefused() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        var pad = Device("Sam's iPad", zone: zone)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        let wrong = String(repeating: "1", count: 40)
        #expect(throws: OwnDeviceError.self) { try phone.vault.ownDevices!.approve(join, code: wrong) }
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(wrong)
        #expect(confirmed == false)
        #expect(phone.state.otherDevices.isEmpty)

        // Someone else's key slipped in as a request gives a different code from the iPad's.
        let stranger = FamilyDeviceKey()
        let fake = OwnDevicePendingJoin(deviceID: UUID(), publicKey: stranger.publicKey, name: "Sam's iPad")
        let padCode = try #require(pad.state.safetyCode)
        #expect(throws: OwnDeviceError.self) { try phone.vault.ownDevices!.approve(fake, code: padCode) }
    }

    @Test func aDeviceThatHasNotComparedTheCodeOpensNothing() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        var pad = Device("Sam's iPad", zone: zone)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        try phone.vault.ownDevices!.approve(join, code: try #require(pad.state.safetyCode))
        try await phone.sync()
        try await pad.sync()
        #expect(pad.state.phase == .joining)
        #expect(pad.vault.memory.isEmpty)
        // Once compared, the key it already has opens.
        let confirmed = pad.vault.ownDevices!.confirmSafetyCode(try #require(pad.state.safetyCode))
        #expect(confirmed)
        try await pad.sync()
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
    }

    @Test func twoFirstDevicesAtOnceEndWithOneKey() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        var pad = Device("Sam's iPad", zone: zone)
        // The iPad found the zone empty a moment ago, and the iPhone got there first.
        try pad.vault.ownDevices!.found()
        try await phone.sync()
        try await pad.sync()
        #expect(phone.state.phase == .member)
        #expect(pad.state.phase == .joining)
        #expect(pad.state.safetyCode != nil)
        #expect(await zone.records["section.memory"] != nil)
        try await phone.sync()
        #expect(phone.state.pendingJoins.count == 1)
    }

    // MARK: Merging

    @Test func offlineEditsBothSurviveInDifferentPartsAndInTheSameOne() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        await zone.setOffline("Sam's iPhone", true)
        await zone.setOffline("Sam's iPad", true)
        phone.remember("Ottilie's swimming moved to Wednesday")
        pad.vault.personTags["Ottilie"] = "swimming"
        #expect(try await phone.sync().offline)
        #expect(try await pad.sync().offline)
        await zone.setOffline("Sam's iPhone", false)
        await zone.setOffline("Sam's iPad", false)
        try await phone.sync()
        try await pad.sync()
        try await phone.sync()
        #expect(phone.memory == ["Ottilie swims on Tuesdays", "Ottilie's swimming moved to Wednesday"])
        #expect(pad.memory == phone.memory)
        #expect(phone.vault.personTags["Ottilie"] == "swimming")

        // The same part changed on both while offline: both end with both changes.
        await zone.setOffline("Sam's iPhone", true)
        await zone.setOffline("Sam's iPad", true)
        phone.remember("Ottilie has a cold")
        pad.remember("Ottilie's goggles are in the car")
        try await phone.sync()
        try await pad.sync()
        await zone.setOffline("Sam's iPhone", false)
        await zone.setOffline("Sam's iPad", false)
        try await pad.sync()
        try await phone.sync()
        try await pad.sync()
        #expect(phone.memory == pad.memory)
        #expect(phone.memory.contains("Ottilie has a cold") && phone.memory.contains("Ottilie's goggles are in the car"))
        #expect(try await phone.sync().sends.isEmpty)
        #expect(try await pad.sync().sends.isEmpty)
    }

    @Test func aDeleteBeatsAnEditMadeWithoutSeeingIt() async throws {
        let edit = OwnDeviceMerge.Stamp(counter: 9, deviceID: UUID())
        let delete = OwnDeviceMerge.Stamp(counter: 3, deviceID: UUID(), deleted: true)
        #expect(OwnDeviceMerge.resolve(local: edit, server: delete) == .server)
        #expect(OwnDeviceMerge.resolve(local: delete, server: edit) == .local)

        // Through the zone, with one part gone on the iPhone and changed on the iPad.
        let zone = FakePrivateZone(account: "sam")
        let (phone, pad) = try await Self.inStep(zone)
        var phoneState = phone.state, padState = pad.state
        var phoneLocal = try phone.vault.ownDeviceRecords(), padLocal = try pad.vault.ownDeviceRecords()
        phoneLocal[.memory] = nil
        padLocal[.memory] = Data("[]".utf8)
        await zone.setOffline("Sam's iPhone", true)
        await zone.setOffline("Sam's iPad", true)
        _ = await OwnDeviceSync.run(&phoneState, local: phoneLocal, over: phone.client)
        _ = await OwnDeviceSync.run(&padState, local: padLocal, over: pad.client)
        await zone.setOffline("Sam's iPhone", false)
        await zone.setOffline("Sam's iPad", false)
        _ = await OwnDeviceSync.run(&padState, local: padLocal, over: pad.client)
        _ = await OwnDeviceSync.run(&phoneState, local: phoneLocal, over: phone.client)
        _ = await OwnDeviceSync.run(&padState, local: padLocal, over: pad.client)
        #expect(phoneState.sections["section.memory"]?.deleted == true)
        #expect(padState.sections["section.memory"]?.deleted == true)
        #expect(padState.arrivals.contains { $0.section == .memory && $0.body == nil })

        // A delete arriving puts the part back to empty.
        var vault = pad.vault
        vault.ownDevices = padState
        OwnDeviceSync.applyArrivals(to: &vault)
        #expect(vault.memory.isEmpty)
    }

    // MARK: Removing

    @Test func aRemovedDeviceCannotOpenNewItems() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        var mac = Device("Sam's Mac", zone: zone)
        try await mac.sync()
        try await phone.sync()
        let join = try #require(phone.state.pendingJoins.first)
        let code = try #require(mac.state.safetyCode)
        let confirmed = mac.vault.ownDevices!.confirmSafetyCode(code)
        #expect(confirmed)
        try phone.vault.ownDevices!.approve(join, code: code)
        try await phone.sync()
        try await mac.sync()
        try await pad.sync()
        #expect(mac.memory == ["Ottilie swims on Tuesdays"])
        #expect(pad.state.otherDevices.count == 2)

        // The Mac's keys as they were, kept by someone who ignores being removed.
        let macKeys = mac.state.keys
        try pad.vault.ownDevices!.remove(mac.state.deviceID)
        try await pad.sync()
        #expect(pad.state.epoch == 2)
        try await phone.sync()
        #expect(phone.state.epoch == 2)
        phone.remember("Ottilie's new school starts in March")
        try await phone.sync()
        try await pad.sync()
        #expect(pad.memory.contains("Ottilie's new school starts in March"))

        let box = try #require(await zone.records["section.memory"]?.record.payload)
        #expect(try FamilyKey.epoch(of: box) == 2)
        for (epoch, raw) in macKeys {
            let key = try FamilyKey(epoch: epoch, rawRepresentation: raw)
            #expect(throws: (any Error).self) { try key.open(box, recordName: "section.memory", recordType: "DeviceItem") }
        }
        try await mac.sync()
        #expect(mac.state.stoppedNotice != nil)
        #expect(mac.state.keys.isEmpty)
        // What it held stays on it.
        #expect(mac.memory == ["Ottilie swims on Tuesdays"])
        #expect(pad.state.otherDevices.map(\.name) == ["Sam's iPhone"])
    }

    @Test func switchingOffTakesThisDeviceOffTheList() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        var state = pad.state
        let result = await OwnDeviceSync.leave(&state, over: pad.client)
        #expect(result.reached)
        try await phone.sync()
        #expect(phone.state.otherDevices.isEmpty)
        // The device left changes the key, so the iPad's copy opens nothing new.
        #expect(phone.state.epoch == 2)
    }

    // MARK: What leaves the device

    @Test func sealedBytesNeverHoldTheCanaries() async throws {
        let zone = FakePrivateZone(account: "sam")
        _ = try await Self.inStep(zone)
        let bytes = await zone.payloads
        #expect(!bytes.isEmpty)
        for payload in bytes {
            let text = String(decoding: payload, as: UTF8.self)
            for canary in ["Ottilie swims", "sk-test-canary", "ha-token-canary", "Sam's iPad", "Sam's iPhone"] {
                #expect(!text.contains(canary), "\(canary) left the device readable")
                #expect(!text.contains(Data(canary.utf8).base64EncodedString().dropLast(4)), "\(canary) left the device in base64")
            }
        }
    }

    @Test func deviceOnlyFieldsNeverLeave() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phoneVault = Self.samsVault()
        phoneVault.localConnectorEnabled = true
        phoneVault.record(EgressRecord(host: "api.example.invalid", purpose: "canary-sent-line", sources: [.memory], bytesSent: 12))
        let (phone, pad) = try await Self.inStep(zone, phone: phoneVault)
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
        // The person's own AI keys go to their approved devices (31 Dec 2026). No other token or password does.
        #expect(pad.vault.brainKey(for: .claude) == "sk-test-canary")
        #expect(pad.vault.homeAssistantToken.isEmpty)
        #expect(pad.vault.localConnectorEnabled == false)
        #expect(!pad.vault.ledger.contains { $0.purpose == "canary-sent-line" })
        #expect(pad.vault.policy == Vault().policy)
        #expect(pad.state.deviceID != phone.state.deviceID)
        #expect(pad.state.deviceKeyRaw != phone.state.deviceKeyRaw)
    }

    @Test func theSentLogLineHasSizesAndNoContents() async throws {
        let zone = FakePrivateZone(account: "sam")
        var phone = Device("Sam's iPhone", zone: zone, vault: Self.samsVault())
        let report = try await phone.sync()
        let line = try #require(report.sentLog(at: Date()))
        #expect(line.host == "iCloud (CloudKit)")
        #expect(line.bytesSent == report.bytesSent)
        #expect(line.bytesSent > 0)
        #expect(line.sentText == nil)
        #expect(line.purpose.hasPrefix("Your devices: "))
        #expect(!line.purpose.contains("Ottilie"))
        #expect(!line.purpose.contains("memory"))
        #expect(phone.vault.ledger.first?.host == "iCloud (CloudKit)")
        #expect(line.sources == [.ownDevices])
    }

    /// Your devices is a source of its own (Michael's answer 84, 27 Dec 2026): planned, so it can't
    /// be switched on, off by default, with no host for `NetworkGuard`, and shown to no brain.
    @Test func yourDevicesIsAPlannedSourceOfItsOwn() {
        let manifest = ConnectorManifest.manifest(for: .ownDevices)
        #expect(manifest.name == "Your devices")
        #expect(manifest.status == .planned)
        #expect(manifest.hosts.isEmpty && !manifest.userSuppliedHost)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none)
        #expect(manifest.writes.contains("sealed") && manifest.writes.contains("iCloud"))
        #expect(Vault().policy.grant(for: .ownDevices).access == .off)
        #expect(!MultiDevice.inThisBuild)
    }

    @Test func aPartTooLargeIsRefusedWithAReasonAndKept() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = Vault()
        let long = String(repeating: "Ottilie likes long walks. ", count: 400)
        for index in 0..<60 { vault.memory.append(MemoryItem(text: "\(index) \(long)", origin: .user)) }
        var phone = Device("Sam's iPhone", zone: zone, vault: vault)
        try await phone.sync()
        #expect(phone.state.refusedReasons.contains { $0.hasPrefix("memory: Too large") })
        #expect(await zone.records["section.memory"] == nil)
        #expect(phone.vault.memory.count == 60)
        #expect(await zone.records["section.skills"] != nil)
    }

    // MARK: Held, never lost

    static func plantItem(_ zone: FakePrivateZone, state: OwnDeviceState, name: String, plain: Data) async throws {
        let key = try #require(state.currentKey)
        let box = try key.seal(plain, recordName: name, recordType: OwnDeviceState.itemType)
        let existing = await zone.records[name]?.record.tag
        await zone.plant(FamilyCloudRecord(name: name, type: .deviceItem, payload: box, tag: existing))
    }

    @Test func aNewerVersionsRecordIsHeld() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        let newer = Data("{\"version\":2,\"counter\":99,\"deviceID\":\"\(UUID().uuidString)\",\"deleted\":false,\"shape\":\"new\"}".utf8)
        try await Self.plantItem(zone, state: phone.state, name: "section.memory", plain: newer)
        try await Self.plantItem(zone, state: phone.state, name: "section.somethingNew", plain: newer)
        try await pad.sync()
        #expect(pad.state.newerVersion == ["section.memory", "section.somethingNew"])
        #expect(pad.state.updateNote == OwnDeviceSync.updateNote)
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
        // A change here to a part held from a newer version waits, rather than replace it.
        pad.remember("Ottilie's lesson is at four")
        try await pad.sync()
        let planted = try #require(await zone.records["section.memory"]?.record.payload)
        let opened = try #require(pad.state.currentKey).open(planted, recordName: "section.memory", recordType: "DeviceItem")
        #expect(opened == newer)
    }

    @Test func aPartThatWontApplyIsHeldAndNothingIsLost() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        let item = OwnDeviceItem(counter: 50, deviceID: phone.state.deviceID, deleted: false, revivedFrom: nil,
                                 body: Data("{\"not\":\"a list\"}".utf8))
        try await Self.plantItem(zone, state: phone.state, name: "section.memory", plain: item.encoded())
        try await pad.sync()
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
        #expect(pad.state.updateNote != nil)
        #expect(pad.state.sections["section.memory"]?.unreadable == true)
        #expect(pad.state.sections["section.memory"]?.arrived == item.body)
        // Tried again next time, still held.
        try await pad.sync()
        #expect(pad.state.sections["section.memory"]?.arrivedWaiting == true)
        #expect(pad.memory == ["Ottilie swims on Tuesdays"])
    }

    @Test func signedOutCountsAsOfflineAndNothingIsLost() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        await zone.signOut(true)
        phone.remember("Ottilie's library books are due Friday")
        let report = try await phone.sync()
        #expect(report.offline)
        #expect(report.sentLog(at: Date()) == nil)
        #expect(phone.state.waitingToSend > 0)
        #expect(phone.state.phase == .member)
        await zone.signOut(false)
        try await phone.sync()
        #expect(phone.state.waitingToSend == 0)
        try await pad.sync()
        #expect(pad.memory.contains("Ottilie's library books are due Friday"))
    }

    @Test func aSkillFromAnotherDeviceArrivesProposed() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await Self.inStep(zone)
        let skill = Skill(draft: SkillDraft(name: "Swimming kit", instruction: "Remind me to pack Ottilie's swimming kit"),
                          status: .approved, origin: .user)
        phone.vault.skills.append(skill)
        try await phone.sync()
        try await pad.sync()
        #expect(pad.vault.skills.map(\.status) == [.proposed])
        #expect(pad.vault.skills.first?.id == skill.id)
        // The iPad doesn't send the proposal back over the iPhone's approval.
        #expect(try await pad.sync().sends.isEmpty)
        try await phone.sync()
        #expect(phone.vault.skills.map(\.status) == [.approved])
        // Approved on the iPad too, it stays approved on both.
        SkillBook.approve(skill.id, now: Date(), in: &pad.vault.skills)
        try await pad.sync()
        try await phone.sync()
        #expect(phone.vault.skills.map(\.status) == [.approved])
        #expect(pad.vault.skills.map(\.status) == [.approved])
    }

    @Test func familyRecordsInTheDevicesZoneAreIgnored() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (_, pad) = try await Self.inStep(zone)
        let familyKey = FamilyKey(epoch: 1)
        let box = try familyKey.seal(Data("[]".utf8), recordName: "item.fact.1", recordType: "Item")
        await zone.plant(FamilyCloudRecord(name: "item.fact.1", type: .item, payload: box))
        await zone.plant(FamilyCloudRecord(name: "key.1.\(pad.state.deviceID.uuidString)", type: .wrappedKey, payload: Data("{}".utf8)))
        await zone.plant(FamilyCloudRecord(name: "device.\(UUID().uuidString)", type: .deviceKey,
                                           payload: FamilyJSON.encode(FamilyDeviceKeyRecord(deviceID: UUID(), publicKey: FamilyDeviceKey().publicKey))))
        await zone.plant(FamilyCloudRecord(name: "join.\(UUID().uuidString)", type: .joinRequest, payload: Data("{}".utf8)))
        let before = pad.state
        try await pad.sync()
        #expect(pad.state.held.isEmpty)
        #expect(pad.state.newerVersion.isEmpty)
        #expect(pad.state.joins.isEmpty)
        #expect(pad.state.zoneDeviceKeys == before.zoneDeviceKeys)
        #expect(pad.state.keys == before.keys)
        #expect(pad.state.phase == .member)
    }

    @Test func aDeviceThatLostEveryOtherCanStartAgain() async throws {
        let zone = FakePrivateZone(account: "sam")
        _ = try await Self.inStep(zone)
        // Both lost. A new Mac, restored from the encrypted copy, can't be approved by anyone.
        var vault = Vault()
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        var mac = Device("Sam's Mac", zone: zone, vault: vault)
        try await mac.sync()
        #expect(mac.state.phase == .joining)
        try mac.vault.ownDevices!.startOver()
        try await mac.sync()
        #expect(mac.state.phase == .member)
        #expect(mac.state.epoch == 2)
        #expect(mac.state.approvedDevices.map(\.name) == ["Sam's Mac"])
        let box = try #require(await zone.records["section.memory"]?.record.payload)
        #expect(try FamilyKey.epoch(of: box) == 2)
        #expect(try await mac.sync().sends.isEmpty)
    }
}

@Suite struct OwnDevicesBackupLineTests {
    @Test func theBackupLineSaysSoOnlyWhenOn() {
        #expect(EncryptedCopyReminder.vaultBackupLine(ownDevicesOn: false) == EncryptedCopyReminder.vaultBackupLine)
        let on = EncryptedCopyReminder.vaultBackupLine(ownDevicesOn: true)
        #expect(on.contains("sealed in your iCloud, opened only on your devices"))
        #expect(!on.contains("—"))
    }
}
