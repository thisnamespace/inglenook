#if canImport(CloudKit)
import CloudKit
import Foundation
import InglenookCore

// One sealed zone in iCloud, as `SealedZoneTransport` (stage 3, 27 Dec 2026): the family's zone
// (`FamilyCloudKitTransport`) and one person's own "Devices" zone both use it. Thin on purpose:
// joining, sealing, merging and keys are in `InglenookCore` and tested there with fakes.
//
// Never made while `MultiDevice.allows` says no: a CKContainer without the iCloud entitlement
// stops the app, and the entitlement waits for Michael's yes. Development environment only until
// he says yes to production. Each sync writes its Sent log line (rule 1), and syncs run only
// while Inglenook is unlocked (rule 10).
//
// Every record holds one opaque field, `box`, in `encryptedValues`, so devices with Advanced Data
// Protection get Apple's encryption on top of Inglenook's own. A record's change tag travels as its
// archived system fields, which CloudKit needs to check a save against the server's copy.

final class SealedZoneCloudKit: SealedZoneTransport, @unchecked Sendable {
    static let containerIdentifier = "iCloud.com.thisnamespace.inglenook"
    static let field = "box"

    let kind: SealedZoneKind
    let container: CKContainer
    let database: CKDatabase
    let zoneID: CKRecordZone.ID

    /// Only `FamilyCloudKitTransport` and the own-device adapter make one, after `MultiDevice.allows`.
    init(kind: SealedZoneKind, container: CKContainer, database: CKDatabase, zoneID: CKRecordZone.ID) {
        self.kind = kind
        self.container = container
        self.database = database
        self.zoneID = zoneID
    }

    /// This person's own zone in their private database.
    static func privateZone(_ kind: SealedZoneKind) -> SealedZoneCloudKit {
        let container = CKContainer(identifier: containerIdentifier)
        return SealedZoneCloudKit(kind: kind, container: container, database: container.privateCloudDatabase,
                                  zoneID: CKRecordZone.ID(zoneName: kind.zoneName, ownerName: CKCurrentUserDefaultName))
    }

    /// Makes the zone if it isn't there yet.
    func makeZone() async throws {
        do { _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: []) } catch { throw mapped(error) }
    }

    /// Deletes the zone and everything in it.
    func deleteZone() async throws {
        do { _ = try await database.modifyRecordZones(saving: [], deleting: [zoneID]) } catch { throw mapped(error) }
    }

    // MARK: SealedZoneTransport

    func fetchChanges(since token: Data?) async throws -> FamilyChanges {
        var records: [FamilyCloudRecord] = []
        var deletions: [String] = []
        var serverToken = token.flatMap(Self.unarchiveToken)
        var more = true
        do {
            while more {
                let changes = try await database.recordZoneChanges(inZoneWith: zoneID, since: serverToken)
                for result in changes.modificationResultsByID.values {
                    if case .success(let modification) = result, let record = sealedRecord(modification.record) {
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
            throw mapped(error)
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
                return sealedRecord(saved) ?? record
            case .failure(let error)?:
                throw error
            case nil:
                throw FamilyTransportError.offline
            }
        } catch {
            throw mapped(error)
        }
    }

    func delete(recordNamed name: String) async throws {
        do {
            _ = try await database.modifyRecords(saving: [], deleting: [CKRecord.ID(recordName: name, zoneID: zoneID)])
        } catch let error as CKError where error.code == .unknownItem {
            return
        } catch {
            throw mapped(error)
        }
    }

    func accountReference() async throws -> String {
        do { return try await container.userRecordID().recordName } catch { throw mapped(error) }
    }

    // MARK: Converting

    /// A record of this zone's types only. Anything else in the zone is ignored.
    func sealedRecord(_ record: CKRecord) -> FamilyCloudRecord? {
        guard let type = FamilyCloudRecord.RecordType(rawValue: record.recordType), kind.recordTypes.contains(type),
              let payload = record.encryptedValues[Self.field] as? Data else { return nil }
        // Who wrote a family join request, as iCloud says, so the organiser's phone knows their account.
        let creator = type == .joinRequest ? record.creatorUserRecordID?.recordName : nil
        return FamilyCloudRecord(name: record.recordID.recordName, type: type, payload: payload, tag: Self.archiveSystemFields(record),
                                 creator: creator)
    }

    func mapped(_ error: Error) -> Error {
        if let mapped = error as? FamilyTransportError { return mapped }
        guard let error = error as? CKError else { return FamilyTransportError.offline }
        switch error.code {
        case .serverRecordChanged:
            if let server = error.serverRecord, let record = sealedRecord(server) {
                return FamilyTransportError.serverRecordChanged(record)
            }
            return FamilyTransportError.offline
        case .zoneNotFound, .userDeletedZone:
            return FamilyTransportError.familyEnded
        case .participantMayNeedVerification:
            // The zone is still there. One person's own zone has no participants, and only waits.
            return FamilyTransportError.needsVerification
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
