import Foundation
import InglenookCore

// Stage 3: more than one device (27 Dec 2026). One person's own devices kept in step through their
// own iCloud (`AppModel+OwnDevices`), and the family's devices (`AppModel+Family`). Both are
// switched off in this build: `MultiDevice.allows` says no, so neither makes a CloudKit container.
extension AppModel {
    /// After unlocking and on coming back to the foreground, never while locked (rule 10).
    func syncDevicesIfOn() {
        #if DEBUG
        // Only for the two-simulator test against CloudKit's development environment.
        if UserDefaults.standard.bool(forKey: "InglenookMultiDevice") { MultiDevice.debugOverride = true }
        #endif
        guard !isUITest, state == .unlocked else { return }
        syncOwnDevicesIfOn()
        syncFamilyIfOn()
    }
}
