import Foundation

// How family records travel (docs/plans/family.md, step 5.4). The app's CloudKit code implements
// `FamilyTransport` over the family's own iCloud zone; the tests use a fake iCloud. Everything above
// it, joining, sealing, merging and keys, is plain code here, so it is tested on Linux too.
//
// The transport only ever carries:
// - items sealed with the family key (`Item`);
// - the family key wrapped for one device with HPKE (`WrappedKey`);
// - a device's public key, so a joining phone can work out the safety code (`DeviceKey`);
// - a joining phone's request, its names sealed to each approved device (`JoinRequest`);
// - a random number, changed each time a phone writes in the family's chat (`ChatBell`).
// Apple sees the records' names, sizes and times, never what is in them.

/// One record as iCloud stores it.
public struct FamilyCloudRecord: Codable, Sendable, Hashable {
    public enum RecordType: String, Codable, Sendable, CaseIterable {
        case item = "Item"
        case wrappedKey = "WrappedKey"
        case deviceKey = "DeviceKey"
        case joinRequest = "JoinRequest"
        /// Says that something was written in the family's chat, and nothing about it (`FamilyReplica.chatBell`).
        case chatBell = "ChatBell"
        // One person's own devices, in their private "Devices" zone (`SealedZoneKind.ownDevices`).
        // The family never reads these, and the record type is sealed into each item, so a box
        // moved from one zone to the other fails to open.
        case deviceItem = "DeviceItem"
        case deviceWrappedKey = "DeviceWrappedKey"
        case devicePublicKey = "DevicePublicKey"
        case deviceJoin = "DeviceJoin"

        /// The types each zone holds. Anything else found in a zone is ignored.
        public static func held(in zone: SealedZoneKind) -> [RecordType] {
            switch zone {
            case .family: [.item, .wrappedKey, .deviceKey, .joinRequest, .chatBell]
            case .ownDevices: [.deviceItem, .deviceWrappedKey, .devicePublicKey, .deviceJoin]
            }
        }
    }

    public var name: String
    public var type: RecordType
    /// A sealed box for an item; the record's JSON for the others, which hold nothing readable.
    public var payload: Data
    /// The server's change tag as this phone last saw it. Nil to create a record that must not
    /// exist yet.
    public var tag: String?
    /// On a join request, the iCloud account that wrote it, as the server says (never as the phone
    /// that wrote it says). Nil on everything else.
    public var creator: String?

    public init(name: String, type: RecordType, payload: Data, tag: String? = nil, creator: String? = nil) {
        self.name = name
        self.type = type
        self.payload = payload
        self.tag = tag
        self.creator = creator
    }
}

/// What changed in the zone since a token.
public struct FamilyChanges: Sendable {
    public var records: [FamilyCloudRecord]
    public var deletions: [String]
    /// Hand back on the next fetch. Opaque: CloudKit's server change token in the app.
    public var token: Data?

    public init(records: [FamilyCloudRecord], deletions: [String] = [], token: Data?) {
        self.records = records
        self.deletions = deletions
        self.token = token
    }
}

public enum FamilyTransportError: Error, Equatable, Sendable {
    /// The server has a newer copy, handed back to merge (CloudKit's `serverRecordChanged`).
    case serverRecordChanged(FamilyCloudRecord)
    /// No connection, or iCloud is signed out. Nothing is lost: changes wait for the next sync.
    case offline
    /// The zone isn't there for this account: it was stopped or deleted, or this account was taken
    /// off it. iCloud can say so for a moment by mistake too, so nothing is wiped on it alone.
    case familyEnded
    /// iCloud wants to check who this person is before it lets them reach the share. Nothing is
    /// lost: everything waits until they have.
    case needsVerification
}

/// The family's iCloud zone. CloudKit runs the network requests itself, so they pass no
/// `NetworkGuard` host; each send is listed in the Sent log instead (`FamilySyncReport.sentLog`).
/// An implementation exists only while Family is switched on.
/// The family's share adds removing, leaving and stopping to a sealed zone (`SealedZoneTransport`).
public protocol FamilyTransport: SealedZoneTransport {
    /// The organiser reads who is on the share, its owner included, from the share itself. Throws
    /// when it can't be read, so nobody is ever taken off on a guess.
    func participants() async throws -> [FamilyParticipant]
    /// The organiser takes these accounts off the share. Never its owner.
    func removeParticipants(_ accounts: Set<String>) async throws
    /// This account leaves the share.
    func leave() async throws
    /// The organiser deletes the family's zone, which ends it for everyone.
    func stop() async throws
}
