import Foundation
import InglenookCore

/// Changing whose device this is, and what is done with Just me things kept aside (`OwnerChange`). Every screen comes
/// through here, so nothing changes before the phone's owner has agreed. Whoever is holding an open Inglenook may not be
/// them.
extension AppModel {
    /// Marks someone as you on this device. False when the phone's owner didn't agree, and then nothing has changed.
    func chooseOwner(_ id: FamilyProfile.ID) async -> Bool {
        guard await goesAhead(vault.ownerChange(to: id), OwnerChange.reason) else { return false }
        update { $0.chooseOwner(id) }
        return true
    }

    /// Asked before any profile is deleted, by hand or by taking back what AI added. Only your own needs the phone's owner.
    func mayDeleteProfile(_ id: FamilyProfile.ID) async -> Bool {
        await goesAhead(vault.ownerChange(deleting: id), OwnerChange.deleteProfileReason)
    }

    /// Why a profile wasn't deleted.
    func deleteRefusal(_ id: FamilyProfile.ID) -> String { whyProfileStays(id) ?? OwnerChange.refused }

    /// Why this profile can't be deleted now, or nil when it can.
    func whyProfileStays(_ id: FamilyProfile.ID) -> String? {
        guard vault.ownerChange(deleting: id) == .keptAside, let name = vault.profiles.profile(id)?.name else { return nil }
        return OwnerChange.staysWords(name)
    }

    /// Asked before a copy is taken in, when it would change who you are here or put away what is marked Just me.
    func mayRestore(_ copy: Vault) async -> Bool {
        await goesAhead(vault.ownerChange(restoring: copy), OwnerChange.restoreReason)
    }

    /// For the question before a profile is deleted: that it asks for the phone's owner, or nothing.
    func asksFirst(deleting id: FamilyProfile.ID) -> String {
        vault.ownerChange(deleting: id) == .asksOwner ? OwnerChange.asksFirst : ""
    }

    /// Asked before a profile is made an adult's or a child's. Only your own needs the phone's owner.
    func mayMake(_ id: FamilyProfile.ID, _ stage: FamilyProfile.Stage) async -> Bool {
        await goesAhead(vault.ownerChange(making: id, stage), OwnerChange.stageReason)
    }

    /// Adult or child, in someone's profile. False when the phone's owner didn't agree, and then nothing has changed.
    func setStage(_ stage: FamilyProfile.Stage, for id: FamilyProfile.ID) async -> Bool {
        guard await mayMake(id, stage) else { return false }
        update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == id }) else { return }
            vault.profiles.people[index].stage = stage
            vault.profiles.people[index].stageIsGuessed = nil
        }
        return true
    }

    /// Asked before two entries in People are made one person. Only with you as one of them.
    func ownerAgreesToJoin(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) async -> Bool {
        await goesAhead(vault.ownerChange(joining: one, other), OwnerChange.reason)
    }

    private func goesAhead(_ change: OwnerChange, _ reason: String) async -> Bool {
        switch change {
        case .nothing, .free: true
        case .keptAside: false
        case .asksOwner: await ownerAgreesWhileOpen(to: reason)
        }
    }

    /// "They're mine", for Just me things nobody is known to have written.
    func claimJustMe() async -> Bool {
        guard await ownerAgreesWhileOpen(to: OwnerChange.claimReason) else { return false }
        update { $0.claimJustMe() }
        return true
    }

    /// Deletes what is kept aside, after the person's own second tap.
    func deleteJustMeAside() async -> Bool {
        guard await ownerAgreesWhileOpen(to: OwnerChange.deleteReason) else { return false }
        update { $0.deleteJustMeAside() }
        return true
    }

    /// Agreed, with Inglenook open the whole time: a yes given as it locked changes nothing.
    private func ownerAgreesWhileOpen(to reason: String) async -> Bool {
        guard state == .unlocked else { return false }
        let mark = openMark
        return await ownerAgrees(to: reason) && stillOpen(mark)
    }
}

#if DEBUG
/// "-InglenookSeedJustMeAside" beside "-InglenookSeedBoard" and "-InglenookSeedFirsts": the first marked Just me is kept
/// aside, and nothing says whose it is. In a UI test's throwaway vault only (rule 7).
enum JustMeSeed {
    static let isOn = FirstsSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedJustMeAside")

    static func vault(_ vault: Vault) -> Vault {
        var nobodys = vault
        nobodys.profiles.owner = nil
        var aside = vault
        aside.firsts = nobodys.forAnotherDevice().firsts
        return aside
    }
}
#endif
