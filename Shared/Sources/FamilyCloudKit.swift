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
// Every record holds one opaque field, `box`, in `encryptedValues`, so phones with Advanced Data
// Protection get Apple's encryption on top of Inglenook's own. A record's change tag travels as its
// archived system fields, which CloudKit needs to check a save against the server's copy.

final class FamilyCloudKitTransport: FamilyTransport, @unchecked Sendable {
    static let containerIdentifier = "iCloud.com.thisnamespace.inglenook"
    static let zoneName = "Family"
    static let field = "box"

    /// The organiser's family lives in their private database; everyone else's in their shared one.
    enum Side {
        case organiser
        case participant(CKRecordZone.ID)
    }

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private let isOrganiser: Bool

    private init(side: Side) {
        container = CKContainer(identifier: Self.containerIdentifier)
        switch side {
        case .organiser:
            database = container.privateCloudDatabase
            zoneID = CKRecordZone.ID(zoneName: Self.zoneName, ownerName: CKCurrentUserDefaultName)
            isOrganiser = true
        case .participant(let zone):
            database = container.sharedCloudDatabase
            zoneID = zone
            isOrganiser = false
        }
    }

    /// The only way to make one: nothing while Family is off.
    static func make(policy: AccessPolicy, side: Side) -> FamilyCloudKitTransport? {
        guard policy.allows(.read, on: .family) else { return nil }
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

    // MARK: FamilyTransport

    func fetchChanges(since token: Data?) async throws -> FamilyChanges {
        var records: [FamilyCloudRecord] = []
        var deletions: [String] = []
        var serverToken = token.flatMap(Self.unarchiveToken)
        var more = true
        do {
            while more {
                let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: serverToken)
                for result in changes.modificationResultsByID.values {
                    if case .success(let modification) = result, let record = Self.familyRecord(modification.record) {
                        records.append(record)
                    }
                }
                deletions += changes.deletions.map(\.recordID.recordName)
                serverToken = changes.changeToken
                more = changes.moreComing
            }
        } catch let error as CKError where error.code == .changeTokenExpired && token != nil {
            return try await fetchChanges(since: nil)
        } catch {
            throw Self.mapped(error)
        }
        return FamilyChanges(records: records, deletions: deletions, token: serverToken.flatMap(Self.archiveToken))
    }

    func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord {
        let ckRecord = record.tag.flatMap(Self.unarchiveSystemFields)
            ?? CKRecord(recordType: record.type.rawValue, recordID: CKRecord.ID(recordName: record.name, zoneID: zoneID))
        ckRecord.encryptedValues[Self.field] = record.payload
        do {
            let results = try await database.modifyRecords(saving: [ckRecord], deleting: [], savePolicy: .ifServerRecordUnchanged)
            switch results.saveResults[ckRecord.recordID] {
            case .success(let saved)?:
                return Self.familyRecord(saved) ?? record
            case .failure(let error)?:
                throw error
            case nil:
                throw FamilyTransportError.offline
            }
        } catch {
            throw Self.mapped(error)
        }
    }

    func delete(recordNamed name: String) async throws {
        do {
            _ = try await database.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: name, zoneID: zoneID)])
        } catch let error as CKError where error.code == .unknownItem {
            return
        } catch {
            throw Self.mapped(error)
        }
    }

    func accountReference() async throws -> String {
        do { return try await container.userRecordID().recordName } catch { throw Self.mapped(error) }
    }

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
            throw Self.mapped(error)
        }
    }

    /// A participant deleting the shared zone takes them off the share.
    func leave() async throws {
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw Self.mapped(error) }
    }

    /// The organiser deleting the zone ends the family for everyone.
    func stop() async throws {
        guard isOrganiser else { throw FamilyTransportError.familyEnded }
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw Self.mapped(error) }
    }

    // MARK: Converting

    static func familyRecord(_ record: CKRecord) -> FamilyCloudRecord? {
        guard let type = FamilyCloudRecord.RecordType(rawValue: record.recordType),
              let payload = record.encryptedValues[field] as? Data else { return nil }
        return FamilyCloudRecord(name: record.recordID.recordName, type: type, payload: payload, tag: archiveSystemFields(record))
    }

    static func mapped(_ error: Error) -> Error {
        if let mapped = error as? FamilyTransportError { return mapped }
        guard let error = error as? CKError else { return FamilyTransportError.offline }
        switch error.code {
        case .serverRecordChanged:
            if let server = error.serverRecord, let record = familyRecord(server) {
                return FamilyTransportError.serverRecordChanged(record)
            }
            return FamilyTransportError.offline
        case .zoneNotFound, .userDeletedZone, .participantMayNeedVerification:
            return FamilyTransportError.familyEnded
        default:
            // Network, account, quota and rate limits: everything waits for the next sync.
            return FamilyTransportError.offline
        }
    }

    static func archiveSystemFields(_ record: CKRecord) -> String {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData.base64EncodedString()
    }

    static func unarchiveSystemFields(_ tag: String) -> CKRecord? {
        guard let data = Data(base64Encoded: tag), let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }

    static func archiveToken(_ token: CKServerChangeToken) -> Data? {
        try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true)
    }

    static func unarchiveToken(_ data: Data) -> CKServerChangeToken? {
        try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }
}
#endif
