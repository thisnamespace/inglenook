import Foundation

// More than one device: one person's own devices kept in step through their own iCloud, and a
// family's devices through a shared zone. Both are built and tested with fake devices, and both are
// switched off in this build (run order, 27 Dec 2026): nothing may make a CloudKit container
// while this says no. A container made without the iCloud entitlement stops the app, and the
// entitlement waits for Michael's yes.

public enum MultiDevice {
    /// False until the entitlements, the container and the README rows have Michael's yes.
    public static let inThisBuild = false

    /// One person's own devices only, for Michael to try on his own iPhone and iPad (29 Dec 2026).
    /// A Debug build for iOS is the only one that carries the iCloud entitlement, so it is the only
    /// one this is true in: the Mac app and a Release build would stop at the first container.
    /// Family joining stays off everywhere. Each device still starts with it off, in Settings.
    public static let ownDevicesInThisBuild: Bool = {
        #if DEBUG && os(iOS)
        return true
        #else
        return false
        #endif
    }()

    /// Set only in a Debug build, from the launch argument `-InglenookMultiDevice YES`, for the
    /// two-simulator test against CloudKit's development environment. A Release build never
    /// reads the argument.
    nonisolated(unsafe) public static var debugOverride = false

    /// Whether syncing may start for this zone: only if the build allows it and the user switched
    /// it on. Every CloudKit adapter asks this before making a container.
    public static func allows(_ zone: SealedZoneKind, switchedOn: Bool) -> Bool {
        guard switchedOn else { return false }
        return inThisBuild || debugOverride || (zone == .ownDevices && ownDevicesInThisBuild)
    }
}

extension ConnectorManifest {
    /// Whether its screen lets the user switch it on. A planned source can't be, except Family in a
    /// build that lets families sync: only the two-simulator test's `-InglenookMultiDevice YES` today
    /// (29 Dec 2026). Without it, Family's screen said "switched off" with nothing to switch on.
    public var isSwitchable: Bool {
        status == .ready || (id == .family && MultiDevice.allows(.family, switchedOn: true)) || ([.homeLink, .homeControl, .homeAbilities].contains(id) && HomeLink.isShown)
    }
}
