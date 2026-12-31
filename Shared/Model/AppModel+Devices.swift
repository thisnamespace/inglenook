import Foundation
import InglenookCore

// Stage 3: more than one device (27 Dec 2026). One person's own devices kept in step through their
// own iCloud (`AppModel+OwnDevices`), and the family's devices (`AppModel+Family`). Both are
// off until switched on, and `MultiDevice.allows` says which build may: own devices in a Debug build
// for iOS (Michael trying it on his own, 29 Dec 2026), family in none.
extension AppModel {
    /// After unlocking and on coming back to the foreground, never while locked (rule 10).
    func syncDevicesIfOn() {
        #if DEBUG
        // Only for the two-simulator test against CloudKit's development environment.
        if UserDefaults.standard.bool(forKey: "InglenookMultiDevice") { MultiDevice.debugOverride = true }
        #endif
        guard !isUITest, state == .unlocked else { return }
        if vault.setupHere.aside?.isExpired(at: Date()) == true { update { $0.expireSetupAside() } }
        syncOwnDevicesIfOn()
        syncFamilyIfOn()
        syncStepsIfOn()
    }
}
