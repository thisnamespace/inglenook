import Foundation

// A person's own devices share their check-ins and the answers. Asked on every one of them, each
// question would come two or three times over, so one device asks and the others only show it, where it
// can still be answered. The device that made a check-in asks it, until its owner picks another in the
// check-in's own screen. One whose device has been taken out is taken on by those that are left, so a
// check-in never goes quiet by itself.

extension Vault {
    /// The devices in step, by the text a check-in names them with. Nil when this device keeps to itself.
    private var devicesInStep: (mine: String, all: Set<String>)? {
        guard let own = ownDevices, own.isInStep, own.adopted else { return nil }
        let all = Set(own.approvedDevices.map(\.id.uuidString))
        let mine = own.deviceID.uuidString
        return all.contains(mine) ? (mine, all) : nil
    }

    /// Whether this device is the one that asks. True whenever there is any doubt: asked twice is
    /// better than not asked.
    public func asksHere(_ checkIn: CheckIn) -> Bool {
        guard let devices = devicesInStep, let chosen = checkIn.asksOn, chosen != CheckIn.everyDevice else { return true }
        return chosen == devices.mine || !devices.all.contains(chosen)
    }

    /// The name of the device that asks, when it isn't this one.
    public func deviceThatAsks(_ checkIn: CheckIn) -> String? {
        guard !asksHere(checkIn) else { return nil }
        return ownDevices?.otherDevices.first { $0.id.uuidString == checkIn.asksOn }?.name
    }

    /// Takes on the check-ins no device in step asks yet: those made here, and those of a device that
    /// has gone. Done before a sync, so the others hear of it. Two devices that take the same one settle
    /// it as they do any change.
    /// - Returns: whether anything changed.
    @discardableResult
    public mutating func claimCheckIns() -> Bool {
        guard let devices = devicesInStep else { return false }
        var changed = false
        for index in checkIns.indices {
            if let chosen = checkIns[index].asksOn, chosen == CheckIn.everyDevice || devices.all.contains(chosen) { continue }
            checkIns[index].asksOn = devices.mine
            changed = true
        }
        return changed
    }
}
