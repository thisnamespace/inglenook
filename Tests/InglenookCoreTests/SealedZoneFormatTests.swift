import Foundation
import Testing
@testable import InglenookCore

/// Stage 3's shared ground: the build switch, the two zones, the key labels and which parts of the
/// vault may travel between one person's own devices. Invented names only (rule 7).
@Suite struct SealedZoneFormatTests {
    @Test func switchedOffInThisBuild() {
        #expect(MultiDevice.inThisBuild == false)
        #expect(MultiDevice.debugOverride == false)
        for zone in SealedZoneKind.allCases {
            #expect(MultiDevice.allows(zone, switchedOn: true) == false)
        }
    }

    @Test func zonesHoldTheirOwnTypes() {
        let family = Set(SealedZoneKind.family.recordTypes)
        let own = Set(SealedZoneKind.ownDevices.recordTypes)
        #expect(family.isDisjoint(with: own))
        #expect(family.union(own) == Set(FamilyCloudRecord.RecordType.allCases))
        #expect(SealedZoneKind.family.zoneName == "Family")
        #expect(SealedZoneKind.ownDevices.zoneName == "Devices")
        #expect(family.contains(SealedZoneKind.family.itemType))
        #expect(own.contains(SealedZoneKind.ownDevices.itemType))
    }

    @Test func oldVaultOpensWithNeither() throws {
        let old = try JSONEncoder().encode(Vault())
        var object = try #require(JSONSerialization.jsonObject(with: old) as? [String: Any])
        object["family"] = nil
        object["ownDevices"] = nil
        let vault = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(vault.family == nil)
        #expect(vault.ownDevices == nil)
    }

    @Test func aCopyCarriesNeitherAndARestoreKeepsThisDevices() throws {
        var vault = Vault()
        vault.family = FamilyState(sharing: FamilySharingChoices(meals: true))
        vault.ownDevices = OwnDeviceState()
        let copy = vault.forAnotherDevice()
        #expect(copy.family == nil)
        #expect(copy.ownDevices == nil)
        let restored = vault.restoring(copy)
        #expect(restored.family == vault.family)
        #expect(restored.ownDevices == vault.ownDevices)
        let decoded = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(decoded.ownDevices == vault.ownDevices)
        #expect(decoded.family?.sharing.meals == true)
    }

    @Test func aKeyWrappedForOneUseDoesNotOpenAsTheOther() throws {
        let a = FamilyDeviceKey(), b = FamilyDeviceKey()
        let idA = UUID(), idB = UUID()
        let key = FamilyKey(epoch: 1)
        let own = try key.wrap(forDevice: idB, publicKey: b.publicKey, by: a, senderDeviceID: idA, purpose: .ownDevices)
        let family = try key.wrap(forDevice: idB, publicKey: b.publicKey, by: a, senderDeviceID: idA)
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try own.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey)
        }
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try family.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey, purpose: .ownDevices)
        }
        _ = try own.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey, purpose: .ownDevices)
        _ = try family.unwrap(with: b, deviceID: idB, sender: idA, senderPublicKey: a.publicKey)
    }

    @Test func safetyCodesDifferByUse() throws {
        let keys = [FamilyDeviceKey().publicKey, FamilyDeviceKey().publicKey]
        let family = try FamilySafetyCode.digits(for: keys)
        let own = try FamilySafetyCode.digits(for: keys, purpose: .ownDevices)
        #expect(family != own)
        #expect(own.count == 40)
        #expect(try FamilySafetyCode.digits(for: keys, purpose: .family) == family)
    }

    @Test func aBoxMovedBetweenZonesFails() throws {
        let key = FamilyKey(epoch: 3)
        let box = try key.seal(Data("Ottilie swims on Tuesdays".utf8), recordName: "section.memory",
                               recordType: SealedZoneKind.ownDevices.itemType.rawValue)
        #expect(throws: FamilyCryptoError.cannotOpen) {
            try key.open(box, recordName: "section.memory", recordType: SealedZoneKind.family.itemType.rawValue)
        }
    }

    @Test func theFamilyIgnoresOwnDeviceRecordsInItsZone() async throws {
        let cloud = FakeICloud(owner: "sam")
        var phone = FakePhone(replica: FamilyReplica(deviceID: UUID(), deviceKeyRaw: FamilyDeviceKey().rawRepresentation,
                                                     isOrganiser: true, phase: .member),
                              client: cloud.client("sam"))
        await cloud.plant(FamilyCloudRecord(name: "section.memory", type: .deviceItem, payload: Data([1, 2, 3])))
        await phone.sync()
        #expect(phone.replica.entries.isEmpty)
        #expect(phone.replica.held.isEmpty)
    }

    // MARK: What travels between one person's devices

    static func fullVault() throws -> Vault {
        var vault = Vault()
        vault.setBrainKey("sk-test-canary", for: .claude)
        vault.homeAssistantToken = "ha-token-canary"
        vault.record(EgressRecord(host: "api.example.invalid", purpose: "canary-sent-line", sources: [.memory], bytesSent: 12))
        vault.captureInboxKey = Data("capture-key-canary".utf8)
        vault.localConnectorEnabled = true
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        let me = try vault.profiles.addProfile(named: "Ottilie", stage: .child)
        vault.profiles.owner = me.id
        vault.family = FamilyState(sharing: FamilySharingChoices(meals: true))
        vault.ownDevices = OwnDeviceState()
        return vault
    }

    @Test func nothingThatBelongsToThisDeviceTravels() throws {
        let records = try Self.fullVault().ownDeviceRecords()
        let all = records.values.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "\n")
        for canary in ["sk-test-canary", "ha-token-canary", "canary-sent-line", "Y2FwdHVyZS1rZXktY2FuYXJ5", "deviceKeyRaw", "replica"] {
            #expect(!all.contains(canary), "\(canary) left the device")
        }
        #expect(all.contains("Ottilie swims on Tuesdays"))
        let never: Set<String> = ["policy", "brain", "brainChoices", "brainModels", "brainKeys", "homeAssistantToken", "ledger",
                                  "actionLog", "cloudConsents", "captureInboxKey", "localConnectorEnabled", "taskTimer",
                                  "keptPlace", "keptThread", "conversations", "family", "ownDevices", "webSearch"]
        #expect(never.isDisjoint(with: OwnDeviceSection.allCases.map(\.rawValue)))
    }

    @Test func everySectionIsAVaultKey() throws {
        let keys = Set(try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.fullVault())) as? [String: Any]).keys)
        for section in OwnDeviceSection.allCases {
            #expect(keys.contains(section.rawValue), "\(section) is not a vault key")
            #expect(OwnDeviceSection(recordName: section.recordName) == section)
        }
    }

    @Test func sectionsArriveOnAnotherDeviceAndYouStayYou() throws {
        let from = try Self.fullVault()
        var other = Vault()
        let mine = try other.profiles.addProfile(named: "Bram")
        other.profiles.owner = mine.id
        try other.applyOwnDeviceRecords(from.ownDeviceRecords())
        #expect(other.memory.map(\.text) == ["Ottilie swims on Tuesdays"])
        #expect(other.brainKey(for: .claude) == nil)
        #expect(other.homeAssistantToken.isEmpty)
        #expect(other.ownDevices == nil)
        // Bram's own profile went with the arriving book, so a new "Me" is marked for him to pick.
        #expect(other.profiles.owner != nil)
        #expect(other.profiles.owner != from.profiles.owner)
    }

    @Test func anUnreadableSectionChangesNothing() throws {
        var vault = try Self.fullVault()
        let before = vault
        #expect(throws: OwnDeviceSectionError.unreadable(.memory)) {
            try vault.applyOwnDeviceRecords([.memory: Data("{\"not\":\"a list\"}".utf8)])
        }
        #expect(vault == before)
        #expect(throws: OwnDeviceSectionError.unreadable(.skills)) {
            try vault.applyOwnDeviceRecords([.skills: Data("not json".utf8)])
        }
        #expect(vault == before)
    }

    @Test func aRoundTripChangesNothing() throws {
        var vault = try Self.fullVault()
        let before = vault
        try vault.applyOwnDeviceRecords(vault.ownDeviceRecords())
        #expect(vault == before)
    }

    @Test func thePrivateZoneFakeKeepsDevicesApart() async throws {
        let zone = FakePrivateZone(account: "sam")
        let phone = zone.client(device: "Sam's iPhone"), pad = zone.client(device: "Sam's iPad")
        _ = try await phone.save(FamilyCloudRecord(name: "section.memory", type: .deviceItem, payload: Data([1])))
        await zone.setOffline("Sam's iPad", true)
        await #expect(throws: FamilyTransportError.offline) { try await pad.fetchChanges(since: nil) }
        await zone.setOffline("Sam's iPad", false)
        #expect(try await pad.fetchChanges(since: nil).records.count == 1)
        await zone.signOut(true)
        await #expect(throws: FamilyTransportError.offline) { try await phone.fetchChanges(since: nil) }
    }
}
