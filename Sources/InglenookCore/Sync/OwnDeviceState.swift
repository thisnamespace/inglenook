import Foundation

/// One person's own devices kept in step, as this device holds it in the vault (stage 3, switched
/// off in this build). Nil until the user switches it on. It belongs to this device, so an
/// encrypted copy never carries it (`Vault.forAnotherDevice`). Filled in by feat/own-devices.
public struct OwnDeviceState: Codable, Sendable, Equatable {
    /// This device's id in the zone.
    public var deviceID: UUID
    /// This device's private key (`FamilyDeviceKey.rawRepresentation`), never synced.
    public var deviceKeyRaw: Data
    /// CloudKit's change token for the "Devices" zone.
    public var changeToken: Data?

    public init(deviceID: UUID = UUID(), deviceKeyRaw: Data = FamilyDeviceKey().rawRepresentation, changeToken: Data? = nil) {
        self.deviceID = deviceID
        self.deviceKeyRaw = deviceKeyRaw
        self.changeToken = changeToken
    }
}
