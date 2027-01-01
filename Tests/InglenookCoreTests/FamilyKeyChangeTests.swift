import Foundation
import Testing
@testable import InglenookCore

/// A third adult for the fake family.
enum ThirdAdult {
    /// Robin opens the invite and asks to join. `stated` is the account Robin's phone gives itself.
    static func asking(_ family: FamilyJoiningTests.Family, stated: String = "robin") async throws -> FakePhone {
        await family.cloud.accept("robin")
        var robin = FakePhone(replica: FamilyReplica.joining(memberName: "Robin", deviceName: "Robin's iPhone", accountReference: stated),
                              client: family.cloud.client("robin"))
        await robin.sync()
        try robin.replica.requestToJoin()
        await robin.sync()
        return robin
    }

    /// Both people compare the code, and this phone lets Robin in. Nothing is sent yet.
    static func letIn(_ robin: inout FakePhone, by phone: inout FakePhone) async throws {
        await phone.sync()
        let join = try #require(phone.replica.pendingJoins.first { $0.details.memberName == "Robin" })
        let code = try #require(robin.replica.safetyCode)
        #expect(phone.replica.safetyCode(for: join) == code)
        let confirmed = robin.replica.confirmSafetyCode(code)
        #expect(confirmed)
        try phone.replica.approve(join, as: .newAdult(.green), codeCompared: true, now: FamilyJoiningTests.now)
    }

    static func joined(_ family: inout FamilyJoiningTests.Family, stated: String = "robin") async throws -> FakePhone {
        var robin = try await asking(family, stated: stated)
        try await letIn(&robin, by: &family.sam)
        await family.sam.sync()
        await robin.sync()
        await family.alex.sync()
        return robin
    }
}

/// Stage 3: what a change of keys does to items, members and phones that were offline.
/// Invented family: Sam (organiser), Alex and Robin, with Ella and Noah.
@Suite("Family key changes")
struct FamilyKeyChangeTests {
    static let now = FamilyJoiningTests.now

    /// A record sealed with this key, as someone who still holds it might write.
    static func sealed(_ record: FamilyRecord, with key: FamilyKey) throws -> FamilyCloudRecord {
        FamilyCloudRecord(name: record.name, type: .item,
                          payload: try key.seal(record.encoded(), recordName: record.name, recordType: FamilyReplica.itemType))
    }

    static func itemEpochs(_ cloud: FakeICloud) async throws -> Set<UInt32> {
        Set(try await cloud.records.values.map(\.record).filter { $0.type == .item }.map { try FamilyKey.epoch(of: $0.payload) })
    }

    // MARK: What is taken in

    @Test func anOlderCopyNeverReplacesANewerOne() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID)
        let fact = SharedFact(text: "Bins go out on Thursday", sharedBy: alex)
        try family.alex.replica.share(.fact(fact))
        await family.alex.sync()
        let older = try #require(await family.cloud.records[FamilyItem.fact(fact).recordName]?.record)
        try family.alex.replica.share(.fact(SharedFact(id: fact.id, text: "Bins go out on Friday", sharedBy: alex)))
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.waitingToSend == 0)

        await family.cloud.plant(older)
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Bins go out on Friday"])
        // Sam's phone put the newer one back.
        await family.alex.sync()
        #expect(family.alex.replica.facts.map(\.text) == ["Bins go out on Friday"])
        #expect(family.alex.replica.waitingToSend == 0)
    }

    @Test func anItemSealedWithAReplacedKeyIsHeldAndNotTakenIn() async throws {
        var family = try await FamilyJoiningTests.family()
        let old = try #require(family.sam.replica.currentKey)
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        await family.alex.sync()
        let fact = SharedFact(text: "The gate code is 4821", sharedBy: UUID())
        let late = try Self.sealed(FamilyRecord(item: .fact(fact), counter: 9, deviceID: UUID()), with: old)
        await family.cloud.plant(late)
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.facts.isEmpty && family.alex.replica.facts.isEmpty)
        #expect(family.sam.replica.held[late.name] != nil)
        #expect(await family.cloud.records[late.name] != nil)
    }

    @Test func aPhoneThatMissedTheChangeReadsItemsWithTheNewKeyOnly() async throws {
        var family = try await FamilyJoiningTests.family()
        let old = try #require(family.sam.replica.currentKey)
        await family.cloud.setOffline("alex", true)
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        // Written with the old key after the change, and in the same fetch as the new key.
        let fact = SharedFact(text: "The gate code is 4821", sharedBy: UUID())
        await family.cloud.plant(try Self.sealed(FamilyRecord(item: .fact(fact), counter: 9, deviceID: UUID()), with: old))
        await family.cloud.setOffline("alex", false)
        await family.alex.sync()
        #expect(family.alex.replica.epoch == 2)
        #expect(family.alex.replica.facts.isEmpty)
        #expect(family.alex.replica.members.count == 4)
    }

    @Test func aChoreGivenAgainAndThenChangedStaysOnAPhoneThatSawItTakenAway() async throws {
        var family = try await FamilyJoiningTests.family()
        let chore = ChoreAssignment(reminderExternalID: FamilyJoiningTests.chore, memberID: family.ella.id)
        try family.sam.replica.share(.chore(chore))
        await family.sam.sync()
        try family.sam.replica.unshare(.chore(chore))
        await family.sam.sync()
        await family.alex.sync()
        // Given again and changed again before Sam's phone looks.
        try family.alex.replica.share(.chore(chore))
        await family.alex.sync()
        try family.alex.replica.share(.chore(ChoreAssignment(reminderExternalID: FamilyJoiningTests.chore, memberID: family.noah.id)))
        await family.alex.sync()
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.chores.map(\.memberID) == [family.noah.id])
        #expect(family.alex.replica.chores.map(\.memberID) == [family.noah.id])
    }

    // MARK: Nothing is lost across a change

    @Test func unsentChangesGoAcrossUnderTheNewKey() async throws {
        var family = try await FamilyJoiningTests.family()
        let sam = try #require(family.sam.replica.memberID), alex = try #require(family.alex.replica.memberID)
        let shared = SharedFact(text: "Piano is at 5", sharedBy: sam)
        try family.sam.replica.share(.fact(shared))
        await family.sam.sync()
        await family.alex.sync()

        await family.cloud.setOffline("alex", true)
        try family.alex.replica.share(.fact(SharedFact(id: shared.id, text: "Piano is at 6", sharedBy: alex)))
        try family.alex.replica.share(.fact(SharedFact(text: "Football boots are in the car", sharedBy: alex)))
        await family.alex.sync()
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        await family.cloud.setOffline("alex", false)
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Football boots are in the car", "Piano is at 6"])
        #expect(family.alex.replica.waitingToSend == 0)
        #expect(try await Self.itemEpochs(family.cloud) == [2])
    }

    @Test func anItemSavedWithTheOldKeyDuringTheChangeIsSealedAgainByItsWriter() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID)
        try family.alex.replica.share(.fact(SharedFact(text: "Dentist on Friday", sharedBy: alex)))
        let outgoing = try #require(try family.alex.replica.outgoingItems().first)
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        // Alex's save lands after Sam's phone changed the keys, before Alex's phone knows.
        let saved = try await family.alex.client.save(outgoing.record)
        family.alex.replica.itemSaved(saved, stamp: outgoing.stamp)
        await family.sam.sync()
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.sam.replica.facts.map(\.text) == ["Dentist on Friday"])
        #expect(try await Self.itemEpochs(family.cloud) == [2])
        #expect(family.sam.replica.held.isEmpty)
    }

    @Test func someoneLetInWhileTheKeysChangedGetsTheNewKeyFromTheOrganiser() async throws {
        var family = try await FamilyJoiningTests.family()
        var robin = try await ThirdAdult.asking(family)
        try await ThirdAdult.letIn(&robin, by: &family.alex)
        // Sam's phone changes the keys before it hears of Robin.
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        await family.alex.sync()
        await robin.sync()
        await family.sam.sync()
        await robin.sync()
        #expect(robin.replica.epoch == 2)
        #expect(robin.replica.adults.map(\.name) == ["Alex", "Robin", "Sam"])
    }

    @Test func anAdultNotListedYetWhenAPhoneJoinsIsNotTakenForRemoved() async throws {
        var family = try await FamilyJoiningTests.family()
        var robin = try await ThirdAdult.asking(family)
        try await ThirdAdult.letIn(&robin, by: &family.sam)
        await family.sam.sync()
        // Alex's record reaches Robin's phone only in a later fetch.
        var changes = try await robin.client.fetchChanges(since: nil)
        let name = "member.\(try #require(family.alex.replica.memberID).uuidString)"
        let late = try #require(changes.records.first { $0.name == name })
        changes.records.removeAll { $0.name == name }
        robin.replica.held[name] = nil
        robin.replica.ingest(changes)
        #expect(robin.replica.adults.map(\.name) == ["Robin", "Sam"])
        robin.replica.ingest(FamilyChanges(records: [late], token: changes.token))
        #expect(robin.replica.adults.map(\.name) == ["Alex", "Robin", "Sam"])
        #expect(robin.replica.trusted[family.alex.replica.deviceID] != nil)
    }

    @Test func aPhoneThatNeverMetWhoChangedTheKeysGetsThemFromTheOrganiser() async throws {
        var family = try await FamilyJoiningTests.family()
        let alex = try #require(family.alex.replica.memberID)
        await family.cloud.setOffline("alex", true)
        try family.alex.replica.share(.fact(SharedFact(text: "Swimming is at 4", sharedBy: alex)))
        var robin = try await ThirdAdult.joined(&family)
        try robin.replica.changeKeys()
        await robin.sync()
        #expect(robin.replica.epoch == 2)
        await family.cloud.setOffline("alex", false)
        await family.alex.sync()
        await family.sam.sync()
        await family.alex.sync()
        await family.sam.sync()
        #expect(family.alex.replica.epoch == 2)
        #expect(family.alex.replica.adults.map(\.name) == ["Alex", "Robin", "Sam"])
        #expect(family.sam.replica.facts.map(\.text) == ["Swimming is at 4"])
    }

    // MARK: Removing an adult

    @Test func theAccountComesOffTheShareBeforeAnythingIsSent() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.clearLog()
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        #expect(family.sam.replica.keysNotice == "The keys haven't changed yet.")
        await family.sam.sync()
        let log = await family.cloud.log
        #expect(log.first == "off alex")
        #expect(log.contains("save epoch.2"))
        #expect(family.sam.replica.keysNotice == nil)
    }

    @Test func aRemovalThatCouldNotReachTheShareIsFinishedNextTime() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.clearLog()
        await family.cloud.setShareUnreadable(true)
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        try family.sam.replica.share(.fact(SharedFact(text: "New code for the gate", sharedBy: try #require(family.sam.replica.memberID))))
        #expect(await family.sam.sync().offline)
        // Alex can still reach the zone and holds the key, so nothing went.
        #expect(await family.cloud.log.isEmpty)
        #expect(family.sam.replica.epoch == 1)
        #expect(family.sam.replica.keysNotice != nil)

        // The app was closed meanwhile.
        family.sam.replica = try JSONDecoder().decode(FamilyReplica.self, from: JSONEncoder().encode(family.sam.replica))
        await family.cloud.setShareUnreadable(false)
        let finished = await family.sam.sync()
        #expect(!finished.offline)
        #expect(await family.cloud.participants.isEmpty)
        #expect(family.sam.replica.epoch == 2)
        #expect(try await Self.itemEpochs(family.cloud) == [2])
        #expect(family.sam.replica.keysNotice == nil)
    }

    @Test func aRemovalThatStoppedPartWayThroughTheKeysIsFinishedNextTime() async throws {
        var family = try await FamilyJoiningTests.family()
        var robin = try await ThirdAdult.joined(&family)
        await family.cloud.failSaves(of: ["key."])
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        #expect(await family.sam.sync().offline)
        #expect(await family.cloud.participants == ["robin"])
        #expect(family.sam.replica.keysNotice != nil)
        await family.cloud.failSaves(of: [])
        await family.sam.sync()
        await robin.sync()
        #expect(family.sam.replica.keysNotice == nil)
        #expect(robin.replica.epoch == 2)
        #expect(robin.replica.adults.map(\.name) == ["Robin", "Sam"])
        #expect(try await Self.itemEpochs(family.cloud) == [2])
    }

    @Test func aRemovedDeviceIsNeverTrustedAgain() async throws {
        var family = try await FamilyJoiningTests.family()
        var robin = try await ThirdAdult.joined(&family)
        let alex = try #require(family.alex.replica.me)
        let old = try #require(family.alex.replica.currentKey)
        let device = family.alex.replica.deviceID
        // One version crosses with the removal, made to outlast it.
        try family.sam.replica.remove(alex.id)
        await family.cloud.plant(try family.alex.replica.planted(FamilyRecord(item: .member(alex), counter: 50, deviceID: device, revivedFrom: 49), with: old))
        await family.sam.sync()
        await robin.sync()
        for replica in [family.sam.replica, robin.replica] {
            #expect(replica.adults.map(\.name) == ["Robin", "Sam"])
            #expect(replica.trusted[device] == nil && replica.liveDeviceKeys[device] == nil)
        }
        // Another comes later, still sealed with the old key.
        await family.cloud.plant(try family.alex.replica.planted(FamilyRecord(item: .member(alex), counter: 90, deviceID: device, revivedFrom: 89), with: old))
        await family.sam.sync()
        await robin.sync()
        for replica in [family.sam.replica, robin.replica] {
            #expect(replica.adults.map(\.name) == ["Robin", "Sam"])
            #expect(replica.trusted[device] == nil && replica.liveDeviceKeys[device] == nil)
        }
        #expect(family.sam.replica.epoch == 2 && robin.replica.epoch == 2)
    }

    @Test func aRecordWhoseStampCannotBeRightIsRefused() throws {
        let fact = FamilyItem.fact(SharedFact(text: "Bins go out on Thursday", sharedBy: UUID()))
        let outlasting = FamilyRecord(item: fact, counter: 3, deviceID: UUID(), revivedFrom: .max)
        #expect(throws: FamilyModelError.self) { try FamilyRecord.decode(outlasting.encoded()) }
        let last = FamilyRecord(item: fact, counter: .max, deviceID: UUID())
        #expect(throws: FamilyModelError.self) { try FamilyRecord.decode(last.encoded()) }
    }

    // MARK: Claims whose key never comes

    static func claim(_ epoch: String) -> FamilyCloudRecord {
        FamilyCloudRecord(name: "epoch.\(epoch)", type: .wrappedKey, payload: Data("{}".utf8))
    }

    @Test func aChangeByHandWaitsTwoSyncsForAClaimedKeyThenMovesPastIt() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.plant(Self.claim("2"))
        try family.sam.replica.changeKeys()
        for _ in 0..<2 {
            await family.sam.sync()
            #expect(family.sam.replica.epoch == 1)
        }
        await family.sam.sync()
        #expect(family.sam.replica.epoch == 3)
        await family.alex.sync()
        #expect(family.alex.replica.epoch == 3)
        #expect(family.alex.replica.members.count == 4)
    }

    @Test func leavingSomeoneOutNeverWaitsForAClaimedKey() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.plant(Self.claim("2"))
        try family.sam.replica.remove(try #require(family.alex.replica.memberID))
        await family.sam.sync()
        #expect(family.sam.replica.epoch == 3)
        #expect(family.sam.replica.keysNotice == nil)
        #expect(try await Self.itemEpochs(family.cloud) == [3])
    }

    @Test func aClaimFarAheadIsIgnored() async throws {
        var family = try await FamilyJoiningTests.family()
        await family.cloud.plant(Self.claim("4294967295"))
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        #expect(family.sam.replica.epoch == 2)
    }

    @Test func aClaimThatWentThroughWithItsAnswerLostStillCounts() async throws {
        var family = try await FamilyJoiningTests.family()
        try family.sam.replica.rotate(excluding: [])
        let claim = try #require(family.sam.replica.outbox["epoch.2"])
        _ = try await family.sam.client.save(claim)
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.epoch == 2 && family.alex.replica.epoch == 2)
        #expect(family.alex.replica.members.count == 4)
    }

    @Test func aPhoneClosedPartWayThroughAChangeGetsItsOwnKeyBack() async throws {
        var family = try await FamilyJoiningTests.family()
        let before = family.sam.replica
        try family.sam.replica.changeKeys()
        await family.sam.sync()
        // The vault was never saved with the new key in it.
        family.sam.replica = before
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.sam.replica.epoch == 2 && family.alex.replica.epoch == 2)
        #expect(family.sam.replica.members.count == 4)
    }
}
