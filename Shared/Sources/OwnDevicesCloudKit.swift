#if canImport(CloudKit)
import CloudKit
import Foundation
import InglenookCore

// One person's own "Devices" zone in their private iCloud database, as `SealedZoneTransport`
// (stage 3, approved by Michael on 26 Dec 2026). Thin on purpose: joining, sealing, merging and
// keys are in `InglenookCore` (`OwnDeviceState`, `OwnDeviceSync`) and tested there with a fake zone.
//
// - Made only through `make(switchedOn:)`, which gives nothing while `MultiDevice.allows` says no:
//   a CKContainer without the iCloud entitlement stops the app, and the entitlement waits for
//   Michael's yes. A fresh install makes none.
// - The zone is never shared. Each record holds one sealed box (`SealedZoneCloudKit`).
// - Each sync writes `OwnDeviceSyncReport.sentLog(at:)` to the Sent log (rule 1), and runs only
//   while Inglenook is unlocked (rule 10).

final class OwnDevicesCloudKit: SealedZoneTransport, @unchecked Sendable {
    private let zone: SealedZoneCloudKit

    private init(zone: SealedZoneCloudKit) {
        self.zone = zone
    }

    /// The person's own zone, or nil unless this build allows it and they switched it on.
    static func make(switchedOn: Bool) -> OwnDevicesCloudKit? {
        guard MultiDevice.allows(.ownDevices, switchedOn: switchedOn) else { return nil }
        return OwnDevicesCloudKit(zone: .privateZone(.ownDevices))
    }

    /// Makes the zone if it isn't there yet: the first device to switch on does this.
    func makeZone() async throws { try await zone.makeZone() }

    func fetchChanges(since token: Data?) async throws -> FamilyChanges { try await zone.fetchChanges(since: token) }
    func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { try await zone.save(record) }
    func delete(recordNamed name: String) async throws { try await zone.delete(recordNamed: name) }
    func accountReference() async throws -> String { try await zone.accountReference() }
}
#endif
