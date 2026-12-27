import Foundation

/// The family as this device holds it, in the vault (stage 3, switched off in this build): its copy
/// of the family's zone and what the user chose to share. Nil on a vault that never joined a
/// family. It belongs to this device, so an encrypted copy never carries it (`Vault.forAnotherDevice`).
public struct FamilyState: Codable, Sendable, Equatable {
    public var replica: FamilyReplica?
    public var sharing: FamilySharingChoices

    public init(replica: FamilyReplica? = nil, sharing: FamilySharingChoices = FamilySharingChoices()) {
        self.replica = replica
        self.sharing = sharing
    }

    /// The replica isn't `Equatable`: two states are the same when they encode the same.
    public static func == (lhs: FamilyState, rhs: FamilyState) -> Bool {
        guard lhs.sharing == rhs.sharing else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(lhs.replica)) == (try? encoder.encode(rhs.replica))
    }
}
