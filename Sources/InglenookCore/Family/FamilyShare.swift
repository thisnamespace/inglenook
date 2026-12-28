import Foundation

// Who is on the family's iCloud share, and who comes off it when someone goes (stage 3, switched off
// in this build). Plain code: the app's CloudKit code only reads the share and saves it.
//
// Which account a phone came in with is never taken from what that phone says about itself. iCloud
// stamps each record with the account that wrote it, so a join request's account is the one iCloud
// names (`FamilyCloudRecord.creator`), and it counts only once the organiser's phone has found it on
// the share too.

/// Someone on the family's share, as iCloud lists them.
public struct FamilyParticipant: Sendable, Hashable {
    public enum Standing: Sendable, Hashable {
        /// The person who made the family. Never taken off.
        case owner
        /// Sent the invite, and hasn't opened it yet.
        case invited
        /// Opened the invite, so their account can reach the zone.
        case joined
    }

    /// Their iCloud account, an opaque reference that is never shown. Nil when iCloud doesn't say.
    public var account: String?
    public var standing: Standing

    public init(account: String?, standing: Standing) {
        self.account = account
        self.standing = standing
    }
}

/// An adult's device, and the account it came in with, if that is known.
struct FamilyDeviceAccount: Sendable, Hashable {
    var id: UUID
    var account: String?
}

enum FamilyShareRules {
    /// The list always has its owner. One without was not read properly, and decides nothing.
    static func isWhole(_ participants: [FamilyParticipant]) -> Bool {
        participants.contains { $0.standing == .owner }
    }

    private static func accounts(_ participants: [FamilyParticipant], _ standing: FamilyParticipant.Standing) -> Set<String> {
        Set(participants.filter { $0.standing == standing }.compactMap(\.account))
    }

    /// The account each approved device came in with, checked against the share.
    /// - Parameters:
    ///   - devices: approved devices, each with the account iCloud says wrote its join request.
    ///   - known: what was matched before, which stands.
    ///   - asking: accounts with a join request that nobody has answered yet.
    static func match(_ devices: [FamilyDeviceAccount], known: [UUID: String], participants: [FamilyParticipant],
                      asking: Set<String>) -> [UUID: String] {
        guard isWhole(participants) else { return known }
        let joined = accounts(participants, .joined), owner = accounts(participants, .owner)
        var result = known
        for device in devices where result[device.id] == nil {
            if let account = device.account, joined.contains(account) || owner.contains(account) { result[device.id] = account }
        }
        // One device and one account left over: they belong together.
        let left = devices.filter { result[$0.id] == nil }
        let free = joined.subtracting(result.values).subtracting(asking)
        if left.count == 1, free.count == 1, let account = free.first { result[left[0].id] = account }
        return result
    }

    /// Whom to take off the share once some devices have gone. Everyone else stays on it:
    /// - the owner, always;
    /// - any account a remaining adult's device came in with, even if a device that went used it too;
    /// - anyone invited who hasn't opened the invite, and anyone who has asked to join and waits for
    ///   an answer: they aren't in the family yet, so they have nothing to do with who left;
    /// - an account nothing is known about, which is someone who opened the invite and hasn't asked yet.
    ///
    /// Only when the account of a device that went isn't known does that last one go too: it may be
    /// theirs. Even then it stays if a remaining adult's account isn't known either, since it may be
    /// that adult's.
    static func toTakeOff(_ participants: [FamilyParticipant], staying: [FamilyDeviceAccount], leaving: [FamilyDeviceAccount],
                          asking: Set<String>) -> Set<String> {
        guard isWhole(participants), !leaving.isEmpty else { return [] }
        let joined = accounts(participants, .joined)
        let kept = accounts(participants, .owner).union(staying.compactMap(\.account))
        var off = joined.intersection(leaving.compactMap(\.account))
        if leaving.contains(where: { $0.account == nil }), staying.allSatisfy({ $0.account != nil }) {
            off.formUnion(joined.subtracting(asking))
        }
        return off.subtracting(kept)
    }

    /// The devices that went and need nothing more: their account is known, so it is off the share
    /// now, or nobody is left on it whose account isn't known. The rest are looked at again.
    static func settled(_ participants: [FamilyParticipant], staying: [FamilyDeviceAccount], leaving: [FamilyDeviceAccount],
                        takenOff: Set<String>, asking: Set<String>) -> Set<UUID> {
        guard isWhole(participants) else { return [] }
        let unknown = accounts(participants, .joined).subtracting(takenOff).subtracting(asking).subtracting(staying.compactMap(\.account))
        return Set(leaving.filter { $0.account != nil || unknown.isEmpty }.map(\.id))
    }
}
