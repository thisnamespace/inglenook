import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// How one person's devices settle a part of the vault changed on two of them (stage 3, switched off
// in this build). Each part is one sealed `DeviceItem` carrying a counter and the id of the device
// that wrote it. The zone refuses a copy sealed without seeing the one there, so the second device to
// send takes that one in first, combines the two in its own vault (`OwnDeviceCombine`), and sends the
// result: nothing either entered is dropped, and both end up the same. The counter tells a newer copy
// from an old one put back. The list of approved devices is settled by the counter alone.

/// Settles two versions of one sealed item, the same way the family's items are settled.
public enum OwnDeviceMerge {
    public typealias Stamp = FamilyMerge.Stamp
    public typealias Winner = FamilyMerge.Winner

    public static func resolve(local: Stamp, server: Stamp) -> Winner {
        FamilyMerge.resolve(local: local, server: server)
    }

    /// What to send for a part changed here: the zone's copy with only this device's changes made to
    /// it. `view` is what the vault held when it was last in step with that copy.
    static func sending(_ here: Data, view: Data, zone: Data) -> Data {
        if Vault.sameJSON(view, zone) { return here }
        guard let base = JSONValue(data: view), let mine = JSONValue(data: here), let theirs = JSONValue(data: zone) else { return here }
        for whole in [false, true] {
            var combine = OwnDeviceCombine(mineWins: true, whole: whole)
            guard let data = combine.combine(base: base, mine: mine, theirs: theirs)?.data else { continue }
            return Vault.sameJSON(data, zone) ? zone : data
        }
        return here
    }

    /// A short fingerprint of one part as this device holds it, so a change here shows.
    static func digest(_ data: Data?) -> Data? {
        data.map { Data(SHA256.hash(data: $0)) }
    }

    /// Skills from another device arrive waiting for a tap here (rule 4): one that is approved
    /// there and isn't approved here comes in as proposed, so nothing starts running on this
    /// device because it was approved on another.
    static func skillsArriving(_ data: Data, over current: [Skill]) throws -> Data {
        guard var incoming = try? JSONDecoder().decode([Skill].self, from: data) else {
            throw OwnDeviceSectionError.unreadable(.skills)
        }
        let here = Dictionary(current.map { ($0.id, $0.status) }, uniquingKeysWith: { first, _ in first })
        var changed = false
        for index in incoming.indices where incoming[index].status == .approved && here[incoming[index].id] != .approved {
            incoming[index].status = .proposed
            changed = true
        }
        guard changed else { return data }
        return try JSONEncoder().encode(incoming)
    }
}

/// What is sealed into each `DeviceItem`: the stamp, and the part of the vault or the approved
/// device as JSON. Apple sees only the box.
struct OwnDeviceItem: Codable, Sendable, Equatable {
    static let currentVersion = 1
    /// The largest sealed item sent. Larger parts are refused with a reason and stay on this
    /// device; nothing splits them yet.
    static let maxSealedBytes = 512 * 1024

    var version: Int
    var counter: UInt64
    var deviceID: UUID
    var deleted: Bool
    var revivedFrom: UInt64?
    var body: Data?
    /// When its writer noted the change, for two changes to the same detail.
    var at: Date?

    init(counter: UInt64, deviceID: UUID, deleted: Bool, revivedFrom: UInt64?, body: Data?, at: Date? = nil) {
        self.at = at
        version = Self.currentVersion
        self.counter = counter
        self.deviceID = deviceID
        self.deleted = deleted
        self.revivedFrom = revivedFrom
        self.body = body
    }

    var stamp: FamilyMerge.Stamp {
        FamilyMerge.Stamp(counter: counter, deviceID: deviceID, deleted: deleted, revivedFrom: revivedFrom)
    }

    enum Problem: Error { case newerVersion, unreadable }

    private struct VersionOnly: Decodable { var version: Int }

    static func decode(_ data: Data) throws -> OwnDeviceItem {
        guard let version = try? JSONDecoder().decode(VersionOnly.self, from: data).version else { throw Problem.unreadable }
        guard version <= currentVersion else { throw Problem.newerVersion }
        guard let item = try? FamilyJSON.decoder.decode(OwnDeviceItem.self, from: data) else { throw Problem.unreadable }
        return item
    }

    func encoded() -> Data { FamilyJSON.encode(self) }
}

extension Vault {
    /// Takes in one part that arrived from another of this person's devices. A delete puts the part
    /// back to how a new install has it. Skills arrive as proposed (`OwnDeviceMerge.skillsArriving`).
    /// Throws `OwnDeviceSectionError` and changes nothing when the part won't fit this version.
    public mutating func applyOwnDeviceArrival(_ section: OwnDeviceSection, body: Data?) throws {
        guard var data = try body ?? Vault.fresh.ownDeviceRecords()[section] else { return }
        if section == .skills { data = try OwnDeviceMerge.skillsArriving(data, over: skills) }
        let before = skills
        try applyOwnDeviceRecords([section: data])
        // One that asks this phone's own home never left, so the other device has no say in it.
        if section == .skills { putBackHomeRoutines(from: before) }
    }
}
