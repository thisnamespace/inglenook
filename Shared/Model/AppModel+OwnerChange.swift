import Foundation
import InglenookCore

/// Changing whose device this is, and what is done with Just me things kept aside (`OwnerChange`). Every screen comes
/// through here, so nothing changes before the phone's owner has agreed. Whoever is holding an open Inglenook may not be
/// them.
extension AppModel {
    /// Marks someone as you on this device. False when the phone's owner didn't agree, and then nothing has changed.
    func chooseOwner(_ id: FamilyProfile.ID) async -> Bool {
        switch vault.ownerChange(to: id) {
        case .nothing: return true
        case .free: break
        case .asksOwner: guard await ownerAgreesWhileOpen(to: OwnerChange.reason) else { return false }
        }
        update { $0.chooseOwner(id) }
        return true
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
