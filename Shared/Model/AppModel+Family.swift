import Foundation
import InglenookCore

// The family's devices, through the family's shared zone. Filled in by feat/family-wiring.
extension AppModel {
    func syncFamilyIfOn() {
        guard MultiDevice.allows(.family, switchedOn: vault.family != nil && vault.policy.allows(.read, on: .family)) else { return }
    }
}
