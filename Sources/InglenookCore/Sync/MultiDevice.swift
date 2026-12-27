import Foundation

// More than one device: one person's own devices kept in step through their own iCloud, and a
// family's devices through a shared zone. Both are built and tested with fake devices, and both are
// switched off in this build (run order, 27 Dec 2026): nothing may make a CloudKit container
// while this says no. A container made without the iCloud entitlement stops the app, and the
// entitlement waits for Michael's yes.

public enum MultiDevice {
    /// False until the entitlements, the container and the README rows have Michael's yes.
    public static let inThisBuild = false

    /// Set only in a Debug build, from the launch argument `-InglenookMultiDevice YES`, for the
    /// two-simulator test against CloudKit's development environment. A Release build never
    /// reads the argument.
    nonisolated(unsafe) public static var debugOverride = false

    /// Whether syncing may start for this zone: only if the build allows it and the user switched
    /// it on. Every CloudKit adapter asks this before making a container.
    public static func allows(_ zone: SealedZoneKind, switchedOn: Bool) -> Bool {
        (inThisBuild || debugOverride) && switchedOn
    }
}
