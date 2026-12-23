import Foundation
import InglenookCore

// Keeping your place across a lock (Michael's decision, 23 Dec 2026). See `KeptPlace`.
extension AppModel {
    /// After Face ID: puts the kept place back and deletes it from the vault. One over a day old is
    /// deleted unread. One that can't be put back now, because Photos is off, waits in What Inglenook
    /// knows until it can, until it expires, or until it is cleared there.
    func restoreKeptPlace() async {
        guard let kept = vault.keptPlace else { return }
        guard !kept.isExpired(now: Date()), let place = kept.cleanUp else {
            forgetKeptPlace()
            return
        }
        guard vault.policy.allows(.read, on: .photos), photos.allowed else { return }
        await cleanup.restore(place, scanKey: kept.scanKey)
        forgetKeptPlace()
        reopenCleanUp = true
    }

    /// Settings, What Inglenook knows: Clear.
    func forgetKeptPlace() {
        guard vault.keptPlace != nil else { return }
        update { $0.keptPlace = nil }
    }
}
