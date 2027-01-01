import Foundation
import Testing
@testable import InglenookCore

/// Every record is signed by the device that wrote it. Invented family: Sam (organiser), Alex and Robin, with Ella and Noah.
@Suite("Who wrote a family record")
struct FamilySignatureTests {
    static let now = FamilyJoiningTests.now

    private static func fact(_ text: String, by member: UUID) -> SharedFact { SharedFact(text: text, sharedBy: member) }

    @Test func everyRecordIsSignedByItsWriter() async throws {
        var family = try await FamilyJoiningTests.family()
        try family.alex.replica.share(.fact(Self.fact("Bins go out on Thursday", by: try #require(family.alex.replica.memberID))))
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Bins go out on Thursday"])
        let key = try #require(family.sam.replica.currentKey)
        for record in await family.cloud.records.values.map(\.record) where record.type == .item {
            let signed = try FamilySignedRecord(reading: key.open(record.payload, recordName: record.name, recordType: FamilyReplica.itemType))
            #expect(try FamilyRecord.decode(signed.record).deviceID == signed.signer)
            let signer = try #require(family.sam.replica.signingKey(of: signed.signer))
            #expect(signed.isSigned(named: record.name, with: signer))
            #expect(!signed.isSigned(named: record.name + "x", with: signer))
        }
    }

    @Test func aRecordNobodySignedIsNotTakenInAndOursGoesOverIt() async throws {
        var family = try await FamilyJoiningTests.family()
        let sam = try #require(family.sam.replica.memberID), ours = Self.fact("Bins go out on Thursday", by: sam)
        try family.sam.replica.share(.fact(ours))
        await family.sam.sync()
        await family.alex.sync()
        var changed = ours
        changed.text = "Bins go out on Sunday"
        let forged = FamilyRecord(item: .fact(changed), counter: 7, deviceID: family.sam.replica.deviceID, author: sam, at: Self.now)
        await family.cloud.plant(try FamilyKeyChangeTests.sealed(forged, with: try #require(family.sam.replica.currentKey)))
        await family.alex.sync()
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.facts.map(\.text) == [ours.text])
        #expect(family.alex.replica.facts.map(\.text) == [ours.text])
        #expect(family.sam.replica.waitingToSend == 0 && family.alex.replica.waitingToSend == 0)
    }

    /// Alex holds the family key, and still can't write as Sam: not with Sam's device, nor with Sam's name on Alex's own.
    @Test func nobodyInTheFamilyCanWriteAsAnother() async throws {
        var family = try await FamilyJoiningTests.family()
        let robin = try await ThirdAdult.joined(&family)
        let sam = try #require(family.sam.replica.memberID), alexsPhone = family.alex.replica.deviceID, samsPhone = family.sam.replica.deviceID
        for (text, device, signer) in [("One", samsPhone, alexsPhone), ("Two", samsPhone, samsPhone), ("Three", alexsPhone, alexsPhone)] {
            let record = FamilyRecord(item: .fact(Self.fact(text, by: sam)), counter: 1, deviceID: device, author: sam, at: Self.now)
            var signed = try FamilySignedRecord(record.encoded(), named: record.name, by: family.alex.replica.deviceKey(), deviceID: alexsPhone)
            signed.signer = signer
            let key = try #require(family.alex.replica.currentKey)
            await family.cloud.plant(FamilyCloudRecord(name: record.name, type: .item,
                                                       payload: try key.seal(signed.encoded, recordName: record.name, recordType: FamilyReplica.itemType)))
        }
        var robins = robin
        await robins.sync()
        await family.sam.sync()
        #expect(robins.replica.facts.isEmpty && family.sam.replica.facts.isEmpty)
    }

    /// What someone shared before they left is vouched for when it is sealed again, so a phone that joins later still has it.
    @Test func whatSomeoneWhoLeftSharedStillReachesANewPhone() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID)
        try family.alex.replica.share(.fact(Self.fact("The gate sticks in the rain", by: alex)))
        await family.alex.sync()
        await family.sam.sync()
        try family.sam.replica.remove(alex)
        await family.sam.sync()
        await family.sam.sync()
        var robin = try await ThirdAdult.asking(family)
        try await ThirdAdult.letIn(&robin, by: &family.sam)
        await family.sam.sync()
        await robin.sync()
        await robin.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["The gate sticks in the rain"])
        #expect(robin.replica.facts.map(\.text) == ["The gate sticks in the rain"])
    }

    /// Sealed again under a new key by someone else, it still says who wrote it.
    @Test func aChangeOfKeysKeepsTheWritersSignature() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID), fact = Self.fact("Bins go out on Thursday", by: alex)
        try family.alex.replica.share(.fact(fact))
        await family.alex.sync()
        await family.sam.sync()
        await family.cloud.setOffline("alex", true)
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        let name = FamilyItem.fact(fact).recordName
        let box = try #require(await family.cloud.records[name]?.record.payload), key = try #require(family.sam.replica.currentKey)
        let signed = try FamilySignedRecord(reading: key.open(box, recordName: name, recordType: FamilyReplica.itemType))
        #expect(key.epoch == 2 && signed.signer == family.alex.replica.deviceID)
        #expect(signed.isSigned(named: name, with: try #require(family.sam.replica.signingKey(of: signed.signer))))
    }

    /// A newer version may put in something this one doesn't read. It goes on as it was signed.
    @Test func whatThisVersionDoesNotReadStaysInWhatWasSigned() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID)
        let record = FamilyRecord(item: .fact(Self.fact("Bins go out on Thursday", by: alex)), counter: 1, deviceID: family.alex.replica.deviceID, author: alex, at: Self.now)
        var fields = try #require(try JSONSerialization.jsonObject(with: record.encoded()) as? [String: Any])
        fields["later"] = "something new"
        let bytes = try JSONSerialization.data(withJSONObject: fields, options: .sortedKeys)
        await family.cloud.plant(try family.alex.replica.planted(bytes, named: record.name))
        await family.sam.sync()
        // Kept across a lock too.
        family.sam.replica = try JSONDecoder().decode(FamilyReplica.self, from: JSONEncoder().encode(family.sam.replica))
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        let box = try #require(await family.cloud.records[record.name]?.record.payload), key = try #require(family.sam.replica.currentKey)
        #expect(try FamilySignedRecord(reading: key.open(box, recordName: record.name, recordType: FamilyReplica.itemType)).record == bytes)
    }

    /// Either of a device's keys swapped on the way changes the code both people read.
    @Test func theCodeCoversTheSigningKeyToo() throws {
        let phone = FamilyDeviceKey(), other = FamilyDeviceKey()
        let good = FamilyIdentity.of(publicKey: phone.publicKey, signingKey: phone.signingPublicKey)
        #expect(phone.signingPublicKey.count == 32 && phone.signingPublicKey != phone.publicKey)
        #expect(good != FamilyIdentity.of(publicKey: phone.publicKey, signingKey: other.signingPublicKey))
        #expect(good != FamilyIdentity.of(publicKey: other.publicKey, signingKey: phone.signingPublicKey))
        #expect(good != FamilyIdentity.of(publicKey: phone.publicKey, signingKey: nil))
        #expect(try FamilySafetyCode.digits(for: [good]) != FamilySafetyCode.digits(for: [phone.publicKey]))
    }

    /// Once a phone knows a device's signing key, no later record gives that device another.
    @Test func aDevicesSigningKeyIsNeverChanged() async throws {
        var family = try await FamilyJoiningTests.family()
        let phone = family.alex.replica.deviceID, before = try #require(family.sam.replica.signingKey(of: phone))
        var alex = try #require(family.alex.replica.me)
        alex.devices[0].signingKey = FamilyDeviceKey().signingPublicKey
        let counter = try #require(family.alex.replica.entries[FamilyItem.member(alex).recordName]?.record.counter) + 1
        await family.cloud.plant(try family.alex.replica.planted(FamilyRecord(item: .member(alex), counter: counter, deviceID: phone, author: alex.id, at: Self.now)))
        await family.sam.sync()
        #expect(family.sam.replica.signingKey(of: phone) == before)
    }
}
