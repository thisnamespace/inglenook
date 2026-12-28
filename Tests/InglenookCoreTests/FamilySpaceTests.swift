import Foundation
import Testing
@testable import InglenookCore

/// Stage 3: what a phone does when iCloud says the family's space isn't there, or wants to check who
/// is asking. Invented family: Sam (organiser) and Alex, with Ella and Noah.
@Suite("Family space gone")
struct FamilySpaceTests {
    static let now = FamilyJoiningTests.now
    static func days(_ count: Double) -> Date { now.addingTimeInterval(count * 86_400) }

    @Test func nothingIsWipedWhenTheSpaceGoesAndItCarriesOnWhenItIsBack() async throws {
        var phones = try await FamilyWiringTests.phones()
        let alex = try #require(phones.alex.replica?.memberID)
        await phones.cloud.setHidden(true)
        try phones.alex.replica?.share(.fact(SharedFact(text: "Swimming is at 4", sharedBy: alex)))
        let report = await phones.alex.sync(over: phones.alexClient, marks: .none, now: Self.now)
        #expect(report.spaceGone && !report.ended && !report.offline)
        #expect(phones.alex.phase == .member && phones.alex.endedNotice == nil)
        #expect(phones.alex.spaceGoneNotice == FamilyRules.spaceGoneNotice)
        #expect(phones.alex.replica?.members.count == 4)

        // Still gone a week later: the 30 days count from the first time.
        _ = await phones.alex.sync(over: phones.alexClient, marks: .none, now: Self.days(7))
        #expect(phones.alex.replica?.spaceGoneSince == Self.now)

        await phones.cloud.setHidden(false)
        await phones.syncAlex()
        await phones.syncSam()
        #expect(phones.alex.spaceGoneNotice == nil)
        #expect(phones.alex.replica?.waitingToSend == 0)
        #expect(phones.sam.replica?.facts.map(\.text) == ["Swimming is at 4"])
    }

    @Test func whatWasSharedIsClearedAfterThirtyDaysAndNotBefore() async throws {
        var phones = try await FamilyWiringTests.phones()
        await phones.cloud.setHidden(true)
        await phones.syncAlex()
        let kept = phones.alex.clearIfSpaceLongGone(now: Self.days(29))
        #expect(!kept)
        #expect(phones.alex.replica?.members.count == 4)
        // It outlives the app being closed.
        phones.alex = try JSONDecoder().decode(FamilyState.self, from: JSONEncoder().encode(phones.alex))
        let cleared = phones.alex.clearIfSpaceLongGone(now: Self.days(30))
        #expect(cleared)
        #expect(phones.alex.endedNotice == FamilyRules.spaceClearedNotice)
        #expect(phones.alex.replica?.entries.isEmpty == true && phones.alex.replica?.keys.isEmpty == true)
    }

    @Test func itCanBeClearedAtOnceAndOnlyWhileTheSpaceIsGone() async throws {
        var phones = try await FamilyWiringTests.phones()
        phones.alex.clearGoneSpace()
        #expect(phones.alex.phase == .member)
        await phones.cloud.setHidden(true)
        await phones.syncAlex()
        phones.alex.clearGoneSpace()
        #expect(phones.alex.endedNotice == FamilyRules.spaceClearedNotice)
        #expect(phones.alex.spaceGoneNotice == nil)
    }

    @Test func aSpaceThatDoesNotListThisPhoneIsNotItsFamilys() async throws {
        var family = try await FamilyJoiningTests.family()
        family.alex.replica.spaceWent(at: Self.now)
        let other = FamilyChanges(records: [FamilyDeviceKeyRecord(deviceID: UUID(), publicKey: FamilyDeviceKey().publicKey).cloudRecord], token: nil)
        let back = family.alex.replica.spaceCameBack(other)
        #expect(!back)
        #expect(family.alex.replica.spaceGoneSince == Self.now)
        #expect(family.alex.replica.members.count == 4)
    }

    @Test func anItemMissingFromICloudIsSentAgain() async throws {
        var family = try await FamilyJoiningTests.family()
        let sam = try #require(family.sam.replica.memberID)
        let fact = SharedFact(text: "Bins go out on Thursday", sharedBy: sam)
        try family.sam.replica.share(.fact(fact))
        await family.sam.sync()
        try await family.sam.client.delete(recordNamed: FamilyItem.fact(fact).recordName)
        await family.sam.sync()
        await family.alex.sync()
        #expect(family.alex.replica.facts == [fact])
    }

    @Test func aCheckOfWhoYouAreWipesNothingAndSyncingWaits() async throws {
        var phones = try await FamilyWiringTests.phones()
        let alex = try #require(phones.alex.replica?.memberID)
        await phones.cloud.setUnverified("alex", true)
        try phones.alex.replica?.share(.fact(SharedFact(text: "Swimming is at 4", sharedBy: alex)))
        let report = await phones.alex.sync(over: phones.alexClient, marks: .none, now: Self.now)
        #expect(report.needsVerification && !report.ended && !report.spaceGone && !report.offline)
        #expect(phones.alex.verificationNotice == FamilyRules.verificationNotice)
        #expect(phones.alex.spaceGoneNotice == nil)
        #expect(phones.alex.replica?.members.count == 4 && phones.alex.replica?.waitingToSend == 1)

        await phones.cloud.setUnverified("alex", false)
        await phones.syncAlex()
        #expect(phones.alex.verificationNotice == nil)
        #expect(phones.alex.replica?.waitingToSend == 0)
    }

    @Test func leavingOrStoppingAFamilyWhoseSpaceHasGoneStillEndsIt() async throws {
        var phones = try await FamilyWiringTests.phones()
        await phones.cloud.setHidden(true)
        _ = try await phones.alex.leave(over: phones.alexClient, now: Self.now)
        #expect(phones.alex.endedNotice == FamilyRules.departure.notice)
        _ = try await phones.sam.leave(over: phones.samClient, now: Self.now)
        #expect(phones.sam.endedNotice == FamilyRules.stoppedNotice)
    }

    /// One person's own zone, where iCloud wants to check who they are.
    struct Unverified: SealedZoneTransport {
        func fetchChanges(since token: Data?) async throws -> FamilyChanges { throw SealedTransportError.needsVerification }
        func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { throw SealedTransportError.needsVerification }
        func delete(recordNamed name: String) async throws { throw SealedTransportError.needsVerification }
        func accountReference() async throws -> String { throw SealedTransportError.needsVerification }
    }

    @Test func aCheckOfWhoYouAreDoesNotStopOwnDevices() async throws {
        let zone = FakePrivateZone(account: "sam")
        var state = OwnDeviceState(deviceName: "Sam's iPhone")
        _ = await OwnDeviceSync.run(&state, local: [:], over: zone.client(device: "iphone"), now: Self.now)
        #expect(state.phase == .member)
        let report = await OwnDeviceSync.run(&state, local: [:], over: Unverified(), now: Self.now)
        #expect(report.offline && !report.stopped)
        #expect(state.phase == .member)
    }
}
