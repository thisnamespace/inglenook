import Foundation
import InglenookCore

// The family's settings in the app (stage 3, switched off in this build). The rules are in
// `InglenookCore` (`FamilySettings`, `FamilySettingsHere`): this reads the reminders they need, syncs
// after a change, and keeps the week's name outside the lock up to date.
extension AppModel {
    /// Only while the build allows Family, it is switched on and this phone is in one. Nothing about the
    /// family's settings shows otherwise.
    var familySettingsAvailable: Bool {
        FamilyState.mayUseICloud(policy: vault.policy) && vault.family?.phase == .member && vault.family?.endedNotice == nil
    }

    /// This phone's id for each chore, by the identifier every phone knows it by. Never one in an Only
    /// me list, so what it is worth stays here.
    private var familyChores: [String: String] {
        Dictionary(reminders.filter { $0.isChore && !vault.onlyMe.isPrivate($0) }.compactMap { chore in
            chore.externalID.map { ($0, chore.id) }
        }, uniquingKeysWith: { first, _ in first })
    }

    /// After a sync, and before the family is forgotten.
    func settleFamilySettings() {
        guard vault.family?.replica != nil else { return }
        let chores = familyChores
        changeSettings { $0.settleFamilySettings(chores: chores) }
    }

    /// The user taps Share: this phone's setting becomes the family's (rule 4).
    func shareFamilySetting(_ key: FamilySettingKey) async -> String? {
        let chores = familyChores
        return await sendingSettings { try $0.shareFamilySetting(key, chores: chores) }
    }

    func undoFamilySetting(_ key: FamilySettingKey) async -> String? {
        let chores = familyChores
        return await sendingSettings { try $0.undoFamilySetting(key, chores: chores) }
    }

    func useFamilySetting(_ key: FamilySettingKey) {
        let chores = familyChores
        changeSettings { $0.useFamilySetting(key, chores: chores) }
    }

    func useOwnSetting(_ key: FamilySettingKey) { changeSettings { $0.useOwnSetting(key) } }

    func forgetOwnSetting(_ key: FamilySettingKey) { changeSettings { $0.forgetOwnSetting(key) } }

    /// The user taps Use this address. It is written down and nothing more: no request is made, and the
    /// source stays off until they connect it with a token of their own.
    func takeFamilyHomeAddress() -> String? {
        var copy = vault
        if let problem = copy.takeFamilyHomeAddress() { return problem }
        let host = copy.homeAssistantHost
        update { $0.homeAssistantHost = host }
        return nil
    }

    private func sendingSettings(_ change: (inout Vault) throws -> Void) async -> String? {
        guard familySettingsAvailable else { return FamilyWords.off }
        do { try changeSettings(change) } catch { return FamilyWords.words(for: error) }
        await syncFamily()
        return nil
    }

    private func changeSettings(_ change: (inout Vault) throws -> Void) rethrows {
        var copy = vault
        try change(&copy)
        guard copy != vault else { return }
        let week = vault.weekCycle, changed = copy
        update { $0 = changed }
        // The week's name goes outside only at the briefing level this phone chose, as ever.
        if changed.weekCycle != week { Task { await syncBriefing() } }
    }
}
