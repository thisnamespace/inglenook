import Foundation

// Whose device this is, and who may change it (Michael's decision, 30 Dec 2026). "You are" in Settings, People decides
// whose Just me things show here, so changing it asks for the phone's owner first, with Face ID, Touch ID or the
// passcode. So does claiming or deleting Just me things kept aside. Deleting your own profile, or making yourself an adult
// or a child, changes who this device is for as well, so each asks too. The app asks in one place
// (`AppModel+OwnerChange.swift`), and what needs it is decided here.

public enum OwnerChange: Sendable, Equatable {
    /// Who you are stays as it is.
    case nothing
    /// A new phone, where nobody has said who they are yet.
    case free
    /// The phone's owner agrees first.
    case asksOwner

    /// What Face ID, Touch ID or the passcode is asked for, as iOS shows it.
    public static let reason = "Change who you are in Inglenook"
    public static let claimReason = "Put back what was marked Just me"
    public static let deleteReason = "Delete what someone marked Just me"

    public static let deleteProfileReason = "Delete your own profile"
    public static let stageReason = "Change whether you're an adult or a child"

    /// Under a question about deleting your own profile.
    public static let asksFirst = " It asks for Face ID, Touch ID or your passcode first."

    /// When it was cancelled, or didn't work.
    public static let refused = "That wasn't confirmed, so nothing has changed."
}

extension Vault {
    /// Whether anything here is marked Just me, by whoever's device this is or by someone it is kept aside for.
    public var holdsJustMe: Bool {
        if !firsts.others.isEmpty || !stories.others.isEmpty { return true }
        if firsts.firsts.contains(where: { $0.justMe }) || firsts.questions.contains(where: { $0.justMe }) { return true }
        return stories.stories.contains { $0.justMe } || stories.moments.contains { $0.justMe }
    }

    /// Free on a new phone only: while "Me" is as Inglenook made it, and nothing is marked Just me.
    private var changeOfOwner: OwnerChange {
        guard let owner = profiles.ownerProfile, ProfileBook.isUntouchedPlaceholder(owner), !holdsJustMe else { return .asksOwner }
        return .free
    }

    /// What marking this person as you takes.
    public func ownerChange(to id: FamilyProfile.ID) -> OwnerChange {
        guard profiles.profile(id) != nil, profiles.owner != id else { return .nothing }
        return changeOfOwner
    }

    /// What deleting this profile takes. Anyone's but your own leaves who you are alone.
    public func ownerChange(deleting id: FamilyProfile.ID) -> OwnerChange {
        profiles.ownerProfile?.id == id ? changeOfOwner : .nothing
    }

    /// What making this person an adult or a child takes.
    public func ownerChange(making id: FamilyProfile.ID, _ stage: FamilyProfile.Stage) -> OwnerChange {
        guard let owner = profiles.ownerProfile, owner.id == id, owner.stage != stage else { return .nothing }
        return changeOfOwner
    }
}
