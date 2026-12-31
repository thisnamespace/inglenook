import Foundation
import InglenookCore

/// The encrypted copy for moving to a new phone. The vault's key never leaves this device, so the
/// copy is sealed with a passphrase the person chooses, and goes only where they save it.
extension AppModel {
    /// Seals what may travel with the passphrase. Brain keys, the Sent log and the rest of what
    /// belongs to this device stay behind (`Vault.forAnotherDevice`). Stretching the passphrase
    /// takes a second or two, so it runs off the main thread.
    func makeEncryptedCopy(passphrase: String) async throws -> Data {
        var travelling = vault.forAnotherDevice()
        // With the money lock on, prices go in only while it is open: the passphrase guards them then.
        // Each note keeps where its amounts are, so a copy restored on this device finds them again.
        travelling.due = billNotes
        // The same for monthly totals and budgets.
        travelling.moneyMonths = moneyMonths ?? .empty
        return try await Task.detached(priority: .userInitiated) {
            try VaultBackup.seal(travelling, passphrase: passphrase)
        }.value
    }

    /// True when Settings should suggest a new encrypted copy: there is something to keep, and no
    /// copy has been saved from this device for a while.
    var encryptedCopyDue: Bool {
        EncryptedCopyReminder.isDue(last: vault.lastEncryptedCopyAt,
                                    hasSomethingToKeep: EncryptedCopyReminder.hasSomethingToKeep(vault))
    }

    /// The save sheet says the copy was saved: remember when, for Settings.
    func encryptedCopySaved(at date: Date = Date()) {
        guard state == .unlocked else { return }
        update { $0.lastEncryptedCopyAt = date }
    }

    /// Opens a copy and takes it in, keeping this device's own keys and logs. Returns what
    /// happened, in words. Nothing changes unless the file opens.
    func restoreEncryptedCopy(_ file: Data, passphrase: String) async -> (message: String, restored: Bool) {
        let copy: Vault
        do {
            copy = try await Task.detached(priority: .userInitiated) {
                try VaultBackup.open(file, passphrase: passphrase)
            }.value
        } catch {
            return (error.localizedDescription, false)
        }
        guard state == .unlocked else {
            return ("Inglenook locked before the copy was read, so nothing was changed. Unlock and try again.", false)
        }
        guard await mayRestore(copy) else { return (OwnerChange.refused, false) }
        update { $0 = $0.restoring(copy) }
        // iOS's own permissions don't travel. Each source the copy had on asks iOS here, and is
        // switched off again if iOS says no. Capture makes this device its own inbox key.
        for id in [ConnectorID.calendar, .reminders, .photos, .capture] {
            let grant = vault.policy.grant(for: id)
            if grant.access > .off { await setGrant(grant, for: id) }
        }
        await refresh()
        var message = "Restored. AI keys aren't in a copy, so add yours again in Settings, AI."
        if !vault.personTags.isEmpty {
            message += " Check who each calendar and list belongs to in Settings, People and invites: iOS names them differently on each device."
        }
        if let mine = vault.profiles.ownerProfile, ProfileBook.isUntouchedPlaceholder(mine), vault.profiles.people.count > 1 {
            message += " Which profile is you doesn't travel in a copy, so pick yours in Settings, People and invites."
        }
        if vault.justMeAside.contains(where: { $0.person == nil }) {
            message += " Firsts and stories marked Only me are out of sight until you say whose it is, in Settings, Privacy, What Inglenook knows."
        }
        return (message, true)
    }
}
