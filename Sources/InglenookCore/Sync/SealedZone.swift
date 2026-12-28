import Foundation

// The shared format for sealed records in iCloud (stage 3, 27 Dec 2026). Two zones use it:
// - "Family", shared with the family's other adults (`FamilyReplica`, `FamilyTransport`);
// - "Devices", in one person's private database, never shared, which keeps their own iPhone,
//   iPad and Mac in step.
//
// Both carry only `FamilyCloudRecord`s: items sealed with AES-GCM under a key that only approved
// devices hold, keys wrapped with HPKE for one device, public keys and join requests. Apple sees
// record names, sizes and times, never the contents. The two zones use different record types and
// different key labels (`SealedKeyPurpose`), so nothing from one opens in the other.

public enum SealedZoneKind: String, Sendable, Hashable, CaseIterable, Codable {
    case family
    case ownDevices

    /// The CloudKit zone's name.
    public var zoneName: String {
        switch self {
        case .family: "Family"
        case .ownDevices: "Devices"
        }
    }

    /// Which key labels its keys and safety code use.
    public var keyPurpose: SealedKeyPurpose {
        switch self {
        case .family: .family
        case .ownDevices: .ownDevices
        }
    }

    /// The record types it holds.
    public var recordTypes: [FamilyCloudRecord.RecordType] { FamilyCloudRecord.RecordType.held(in: self) }

    /// The record type a sealed item has in this zone, sealed into its associated data.
    public var itemType: FamilyCloudRecord.RecordType {
        switch self {
        case .family: .item
        case .ownDevices: .deviceItem
        }
    }
}

/// One record as iCloud stores it, in either zone.
public typealias SealedCloudRecord = FamilyCloudRecord
/// What changed in a zone since a token.
public typealias SealedChanges = FamilyChanges
/// `offline`, `serverRecordChanged`, and `familyEnded`, which for a private zone means the zone is
/// gone (deleted from another device, or the account changed). `needsVerification` is about a share,
/// so one person's own devices only wait on it, as they do offline.
public typealias SealedTransportError = FamilyTransportError

/// A sealed zone in iCloud. CloudKit runs the network requests itself, so they pass no
/// `NetworkGuard` host; each sync is listed in the Sent log instead. An implementation exists only
/// while `MultiDevice.allows` says yes.
public protocol SealedZoneTransport: Sendable {
    func fetchChanges(since token: Data?) async throws -> FamilyChanges
    /// Saves the record if the server's copy still has `record.tag`, or, with no tag, only if there
    /// is none. Returns it with its new tag, or throws `serverRecordChanged` with the server's copy.
    func save(_ record: FamilyCloudRecord) async throws -> FamilyCloudRecord
    func delete(recordNamed name: String) async throws
    /// An opaque reference to this device's iCloud account. Never shown.
    func accountReference() async throws -> String
}
