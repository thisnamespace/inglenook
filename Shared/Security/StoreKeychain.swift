import Foundation
import InglenookCore
import LocalAuthentication
import Security

/// What a locked store (`LockedStore.swift`) keeps in this device's Keychain. Never in iCloud Keychain
/// or a backup, and gone if the device's passcode is switched off. The money lock uses it.
///
/// - The device's half of the wrapping key, without which a PIN opens nothing.
/// - The count of wrong tries, kept here so that putting back an old file gives no more of them.
/// - With Face ID on for the store, its key, which only Face ID or Touch ID gives up. The passcode
///   doesn't, and a face or finger added later doesn't: the PIN is asked for again.
struct StoreKeychain {
    let store: LockedStoreID

    private enum Item: String { case device, attempts, biometric }

    private func match(_ item: Item) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.thisnamespace.inglenook.store.\(store.rawValue)",
         kSecAttrAccount as String: item.rawValue,
         // On a Mac, items behind Touch ID need the iOS-style Keychain. iOS has no other.
         kSecUseDataProtectionKeychain as String: true]
    }

    // MARK: The device's half

    /// This device's secret for the store, or nil when there is none.
    func deviceSecret() throws -> Data? { try read(.device) }

    /// Makes the secret when the store is first locked. An existing one is kept: a new one would end
    /// every lock made with the old.
    func makeDeviceSecret() throws -> Data {
        if let secret = try deviceSecret() { return secret }
        let secret = StoreLock.newKey()
        try write(secret, .device, access: plainAccess())
        return secret
    }

    // MARK: Wrong tries

    /// The count. One that can't be read is an error, never a fresh start.
    func attempts() throws -> StoreAttempts {
        guard let data = try read(.attempts) else { return StoreAttempts() }
        return try JSONDecoder().decode(StoreAttempts.self, from: data)
    }

    /// Saved before a try is made (`StoreAttempts.begin`): if this throws, don't make it.
    func save(_ attempts: StoreAttempts) throws {
        try write(JSONEncoder().encode(attempts), .attempts, access: plainAccess())
    }

    // MARK: Face ID or Touch ID

    /// Lets Face ID or Touch ID open the store from now on.
    func allowBiometrics(key: Data) throws {
        try write(key, .biometric, access: access([.biometryCurrentSet]))
    }

    func stopBiometrics() throws { try delete(.biometric) }

    /// The store's key, after Face ID or Touch ID. Nil when it is off for this store, or the faces and
    /// fingers on the device have changed since: ask for the PIN.
    func keyAfterBiometrics(reason: String) async throws -> Data? {
        let context = LAContext()
        // No "Use Passcode": the passcode doesn't open a locked store.
        context.localizedFallbackTitle = ""
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        do {
            guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) else { return nil }
        } catch let error as LAError {
            switch error.code {
            case .userCancel, .appCancel, .systemCancel: throw KeyVaultError.cancelled
            // Locked out, not set up or not recognised: the PIN is there.
            default: return nil
            }
        }
        return try read(.biometric, context: context)
    }

    /// Erase, and switching a store's own lock off. Called only once the store is deleted or sealed
    /// some other way.
    func deleteAll() throws {
        for item in [Item.device, .attempts, .biometric] { try delete(item) }
    }

    // MARK: The Keychain

    private func plainAccess() throws -> SecAccessControl { try access([]) }

    private func access(_ flags: SecAccessControlCreateFlags) throws -> SecAccessControl {
        guard let access = SecAccessControlCreateWithFlags(kCFAllocatorDefault, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, flags, nil)
        else { throw KeyVaultError.noPasscode }
        return access
    }

    private func read(_ item: Item, context: LAContext? = nil) throws -> Data? {
        var query = match(item)
        query[kSecReturnData as String] = true
        if let context { query[kSecUseAuthenticationContext as String] = context }
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        switch status {
        case errSecSuccess: return found as? Data
        case errSecItemNotFound: return nil
        case errSecUserCanceled: throw KeyVaultError.cancelled
        default: throw KeyVaultError.keychain(status)
        }
    }

    /// Changes the item in place where there is one, so the count of wrong tries is never missing.
    private func write(_ data: Data, _ item: Item, access: SecAccessControl) throws {
        if item != .biometric {
            let status = SecItemUpdate(match(item) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if status == errSecSuccess { return }
            guard status == errSecItemNotFound else { throw KeyVaultError.keychain(status) }
        } else {
            // Changing it would ask for Face ID, and it must be tied to the faces there are now.
            try delete(item)
        }
        var attributes = match(item)
        attributes[kSecAttrAccessControl as String] = access
        attributes[kSecAttrSynchronizable as String] = false
        attributes[kSecValueData as String] = data
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeyVaultError.keychain(status) }
    }

    private func delete(_ item: Item) throws {
        let status = SecItemDelete(match(item) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeyVaultError.keychain(status) }
    }
}
