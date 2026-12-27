#if canImport(CloudKit)
import CloudKit
import Foundation
import InglenookCore

// The family's iCloud zone, as `FamilyTransport` (docs/plans/family.md, step 5.4). Thin on purpose:
// joining, sealing, merging and keys are in `InglenookCore` and tested there with a fake iCloud.
//
// Not used yet. The app has no iCloud entitlement or container until Michael has set them up on
// Apple's developer site, and Family is still `planned` in `ConnectorManifest`, so it can't be
// switched on. When it is wired in:
// - make it only through `make(policy:...)`, which gives nothing while Family is off, so a fresh
//   install contacts nothing and no transport exists until the user switches Family on;
// - use the development CloudKit environment only, until Michael says yes to production;
// - write `FamilySyncReport.sentLog(at:)` to the Sent log after every sync (rule 1);
// - keep the replica in the vault, and sync only while Inglenook is unlocked (rule 10).
//
// Fetching, saving, deleting and converting records are in `SealedZoneCloudKit`, shared with one
// person's own "Devices" zone. This keeps only the share.

final class FamilyCloudKitTransport: FamilyTransport, @unchecked Sendable {
    static let containerIdentifier = SealedZoneCloudKit.containerIdentifier
    static let zoneName = SealedZoneKind.family.zoneName

    /// The organiser's family lives in their private database; everyone else's in their shared one.
    enum Side {
        case organiser
        case participant(CKRecordZone.ID)
    }

    private let zone: SealedZoneCloudKit
    private let isOrganiser: Bool
    private var container: CKContainer { zone.container }
    private var database: CKDatabase { zone.database }
    private var zoneID: CKRecordZone.ID { zone.zoneID }

    private init(side: Side) {
        let container = CKContainer(identifier: Self.containerIdentifier)
        switch side {
        case .organiser:
            zone = SealedZoneCloudKit(kind: .family, container: container, database: container.privateCloudDatabase,
                                      zoneID: CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName))
            isOrganiser = true
        case .participant(let zoneID):
            zone = SealedZoneCloudKit(kind: .family, container: container, database: container.sharedCloudDatabase, zoneID: zoneID)
            isOrganiser = false
        }
    }

    /// The only way to make one: nothing while Family is off, or while the build has more than one
    /// device switched off (`MultiDevice`).
    static func make(policy: AccessPolicy, side: Side) -> FamilyCloudKitTransport? {
        guard MultiDevice.allows(.family, switchedOn: policy.allows(.read, on: .family)) else { return nil }
        return FamilyCloudKitTransport(side: side)
    }

    // MARK: Making and joining the family

    /// The organiser's zone and its share, made when they tap Invite. No one may join by the link
    /// alone: the share's public permission is none, so only the people invited are added.
    func prepareShare() async throws -> CKShare {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: [])
        let share = CKShare(recordZoneID: zoneID)
        share.publicPermission = .none
        share[CKShare.SystemFieldKey.title] = "Inglenook family" as CKRecordValue
        let results = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .ifServerRecordUnchanged)
        guard case .success(let saved as CKShare)? = results.saveResults[share.recordID] else {
            throw FamilyTransportError.offline
        }
        return saved
    }

    /// Accepts the share the other adult tapped, and returns the zone their phone syncs.
    static func accept(_ metadata: CKShare.Metadata) async throws -> CKRecordZone.ID {
        let container = CKContainer(identifier: containerIdentifier)
        let share = try await container.accept(metadata)
        return share.recordID.zoneID
    }

    // MARK: FamilyTransport, through the sealed zone

    func fetchChanges(since token: Data?) async throws -> FamilyChanges { try await zone.fetchChanges(since: token) }
    func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord { try await zone.save(record) }
    func delete(recordNamed name: String) async throws { try await zone.delete(recordNamed: name) }
    func accountReference() async throws -> String { try await zone.accountReference() }

    func removeParticipant(_ accountReference: String) async throws {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        do {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
            guard let share = try await database.record(for: shareID) as? CKShare else { return }
            for participant in share.participants where participant.userIdentity.userRecordID?.recordName == accountReference {
                share.removeParticipant(participant)
            }
            _ = try await database.modifyRecords(saving: [share], deleting: [], savePolicy: .ifServerRecordUnchanged)
        } catch {
            throw zone.mapped(error)
        }
    }

    /// A participant deleting the shared zone takes them off the share.
    func leave() async throws {
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw zone.mapped(error) }
    }

    /// The organiser deleting the zone ends the family for everyone.
    func stop() async throws {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw zone.mapped(error) }
    }
}
#endif
