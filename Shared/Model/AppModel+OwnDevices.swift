import Foundation
import InglenookCore

// One person's own devices kept in step through their own iCloud, sealed (approved 26 Dec 2026).
// Filled in by feat/own-devices.
extension AppModel {
    func syncOwnDevicesIfOn() {
        guard MultiDevice.allows(.ownDevices, switchedOn: vault.ownDevices != nil) else { return }
    }
}
