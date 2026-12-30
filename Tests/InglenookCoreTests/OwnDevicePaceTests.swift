import Foundation
import Testing
@testable import InglenookCore

/// Own devices hearing from each other while Inglenook is open. Invented names only (rule 7).
@Suite struct OwnDevicePaceTests {
    @Test func aLookFindsWhatAnotherDeviceSentAndNothingElse() async throws {
        let zone = FakePrivateZone(account: "sam")
        var (phone, pad) = try await OwnDevicesTests.inStep(zone)
        try await phone.sync()
        try await pad.sync()
        #expect(await OwnDeviceSync.look(pad.state, over: pad.client) == .quiet)

        phone.remember("Percy likes pears")
        try await phone.sync()
        #expect(await OwnDeviceSync.look(pad.state, over: pad.client) == .news)
        // Looking takes nothing in: the sync does.
        #expect(!pad.memory.contains("Percy likes pears"))
        try await pad.sync()
        #expect(pad.memory.contains("Percy likes pears"))
        #expect(await OwnDeviceSync.look(pad.state, over: pad.client) == .quiet)
    }

    @Test func aLookSaysWhenICloudCannotBeReachedAndWhenTheZoneIsGone() async throws {
        let zone = FakePrivateZone(account: "sam")
        let (phone, pad) = try await OwnDevicesTests.inStep(zone)
        await zone.setOffline("Sam's iPhone", true)
        #expect(await OwnDeviceSync.look(phone.state, over: phone.client) == .unreachable)
        await zone.deleteZone()
        #expect(await OwnDeviceSync.look(pad.state, over: pad.client) == .news)
    }

    @Test func onlyWhatTravelsCountsAsAChangeToSend() async throws {
        #expect(!Vault().hasChangesToSync)
        let zone = FakePrivateZone(account: "sam")
        var (phone, _) = try await OwnDevicesTests.inStep(zone)
        try await phone.sync()
        #expect(!phone.vault.hasChangesToSync)

        // The sync's own line in the Sent log stays on this device, so it can't start another sync.
        phone.vault.record(EgressRecord(date: Date(), host: "example.org", purpose: "Test", sources: [], bytesSent: 1, outcome: .answered))
        #expect(!phone.vault.hasChangesToSync)

        phone.remember("Robin is allergic to nuts")
        #expect(phone.vault.hasChangesToSync)
        try await phone.sync()
        #expect(!phone.vault.hasChangesToSync)
    }

    @Test func aRunOfChangesGoesTogetherAndNeverWaitsLong() {
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(OwnDevicePace.untilSend(firstChange: first, now: first) == 3)
        #expect(OwnDevicePace.untilSend(firstChange: first, now: first.addingTimeInterval(10)) == 3)
        #expect(OwnDevicePace.untilSend(firstChange: first, now: first.addingTimeInterval(14)) == 1)
        #expect(OwnDevicePace.untilSend(firstChange: first, now: first.addingTimeInterval(40)) == 0)
    }

    @Test func itLooksLessOftenWhenNothingComesOrICloudIsAway() {
        var pace = OwnDevicePace()
        #expect(pace.untilNextLook(joining: false) == 20)
        #expect(pace.untilNextLook(joining: true) == 5)
        for _ in 0..<15 { pace.looked(.quiet) }
        #expect(pace.untilNextLook(joining: false) == 60)
        pace.looked(.news)
        #expect(pace.untilNextLook(joining: false) == 20)
        pace.looked(.unreachable)
        #expect(pace.untilNextLook(joining: true) == 40)
        for _ in 0..<20 { pace.looked(.unreachable) }
        #expect(pace.untilNextLook(joining: false) == 300)
        pace.looked(.quiet)
        #expect(pace.untilNextLook(joining: false) == 20)
    }
}
