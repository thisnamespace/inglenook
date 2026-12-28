import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Inglenook's own encryption for the family channel (docs/plans/family.md, section 2). iCloud
// shared data is only end-to-end encrypted when every participant has Advanced Data Protection
// on, so Inglenook seals each item itself and only family devices hold the key.
//
// - Each device has a Curve25519 key pair. The private half stays in this device's vault.
// - The family key is 256 bits with an epoch number. It is wrapped with HPKE for each approved device,
//   in HPKE's authenticated mode: the wrap proves which device made it, and the receiving device
//   opens it only with the public key of a device it has already approved. Without that, anyone who
//   can write to the shared zone could wrap a key of their own choosing for a device.
// - Each item is sealed with AES-GCM. Its record name, record type and epoch are associated data,
//   so a sealed item moved to another record, or replayed under another epoch, fails to open.
// - The safety code is 40 digits worked out from every device's public key. Two people compare it
//   in person or on FaceTime, so no one, Apple included, can slip in a key. It is that long because
//   someone in the middle can try key after key until two short codes match; 40 digits, each code
//   taking 5,200 rounds of hashing, puts that out of reach. The approving device asks for the last
//   ten digits to be typed, so it checks what the person read and not only a tap (`TypedCode`).
//
// CryptoKit on Apple platforms; swift-crypto's `Crypto` on Linux, which has the same API and HPKE.

public enum FamilyCryptoError: Error, Equatable, Sendable {
    case badKey
    case malformedBox
    /// The sealed item belongs to another epoch than the key offered.
    case wrongEpoch(box: UInt32, key: UInt32)
    /// The wrapped key was made for another device.
    case notForThisDevice
    /// The wrapped key names another sender than the approved device offered.
    case notFromThatDevice
    /// Authentication failed: the wrong key, a moved box, or tampering.
    case cannotOpen
}

/// This device's key pair. Store `rawRepresentation` in the vault, this device only.
public struct FamilyDeviceKey: Sendable {
    let privateKey: Curve25519.KeyAgreement.PrivateKey

    public init() {
        privateKey = Curve25519.KeyAgreement.PrivateKey()
    }

    public init(rawRepresentation: Data) throws {
        do { privateKey = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawRepresentation) } catch {
            throw FamilyCryptoError.badKey
        }
    }

    /// The private key, for the vault only. Never shared or synced.
    public var rawRepresentation: Data { privateKey.rawRepresentation }

    /// The public key, 32 bytes, shared in the member's record.
    public var publicKey: Data { privateKey.publicKey.rawRepresentation }
}

/// The family key for one epoch. A new epoch starts whenever a device leaves or is removed.
public struct FamilyKey: Sendable {
    public static let byteCount = 32

    public let epoch: UInt32
    let key: SymmetricKey

    /// A fresh random key.
    public init(epoch: UInt32) {
        self.epoch = epoch
        key = SymmetricKey(size: .bits256)
    }

    /// A known key, as unwrapped or in a test vector.
    public init(epoch: UInt32, rawRepresentation: Data) throws {
        guard rawRepresentation.count == Self.byteCount else { throw FamilyCryptoError.badKey }
        self.epoch = epoch
        key = SymmetricKey(data: rawRepresentation)
    }

    var rawRepresentation: Data { key.withUnsafeBytes { Data($0) } }

    /// The next epoch's key, wrapped for each device that stays. Devices left out can't open
    /// anything sealed with it. Live items are then sealed again with `reseal`.
    /// - Parameters:
    ///   - sender: this device's key pair, which signs each wrap.
    ///   - senderDeviceID: this device's id, so the others know whose public key to check against.
    public func rotated(for devices: [UUID: Data], by sender: FamilyDeviceKey, senderDeviceID: UUID) throws
        -> (key: FamilyKey, wrapped: [FamilyWrappedKey]) {
        guard epoch < .max else { throw FamilyCryptoError.badKey }
        let next = FamilyKey(epoch: epoch + 1)
        let wrapped = try devices.keys.sorted { $0.uuidString < $1.uuidString }.map { id in
            try next.wrap(forDevice: id, publicKey: devices[id]!, by: sender, senderDeviceID: senderDeviceID)
        }
        return (next, wrapped)
    }

    // MARK: Wrapping

    static let wrapSuite = HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .AES_GCM_256)
    // The "homebase-" labels in this file are protocol constants from before the rename, pinned
    // by the test vectors. Nobody sees them; changing one breaks every family's keys.
    // v2: HPKE's authenticated mode, with the sender's device id in the associated data. v1 was
    // never used by a family.
    static let wrapInfo = SealedKeyPurpose.family.wrapInfo

    /// Wraps this key for one approved device with HPKE, authenticated by the wrapping device's own
    /// key. Any approved device may do this, for a new device or one that lost its key.
    public func wrap(forDevice deviceID: UUID, publicKey: Data, by sender: FamilyDeviceKey,
                     senderDeviceID: UUID, purpose: SealedKeyPurpose = .family) throws -> FamilyWrappedKey {
        let recipient: Curve25519.KeyAgreement.PublicKey
        do { recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: publicKey) } catch {
            throw FamilyCryptoError.badKey
        }
        var hpke = try HPKE.Sender(recipientKey: recipient, ciphersuite: Self.wrapSuite, info: purpose.wrapInfo,
                                   authenticatedBy: sender.privateKey)
        let aad = FamilyWrappedKey.associatedData(epoch: epoch, deviceID: deviceID, senderDeviceID: senderDeviceID,
                                                  purpose: purpose)
        let ciphertext = try hpke.seal(rawRepresentation, authenticating: aad)
        return FamilyWrappedKey(epoch: epoch, deviceID: deviceID, senderDeviceID: senderDeviceID,
                                encapsulatedKey: hpke.encapsulatedKey, ciphertext: ciphertext)
    }

    // MARK: Sealing

    static let boxVersion: UInt8 = 1
    static let nonceLength = 12
    static let tagLength = 16
    static let headerLength = 1 + 4

    /// Seals one item. The result goes in the record's `encryptedValues["box"]`.
    /// Layout: version (1 byte), epoch (4 bytes, big-endian), nonce (12), ciphertext, tag (16).
    public func seal(_ plaintext: Data, recordName: String, recordType: String) throws -> Data {
        try seal(plaintext, recordName: recordName, recordType: recordType, nonce: AES.GCM.Nonce())
    }

    /// With a chosen nonce, for test vectors only. A nonce must never be used twice with one key.
    func seal(_ plaintext: Data, recordName: String, recordType: String, nonce: AES.GCM.Nonce) throws -> Data {
        let aad = Self.associatedData(recordName: recordName, recordType: recordType, epoch: epoch)
        let sealed = try AES.GCM.seal(plaintext, using: key, nonce: nonce, authenticating: aad)
        guard let combined = sealed.combined else { throw FamilyCryptoError.malformedBox }
        var box = Data([Self.boxVersion])
        box.append(contentsOf: Self.bigEndian(epoch))
        box.append(combined)
        return box
    }

    /// Opens a sealed item, checking it belongs to this record, this type and this key's epoch.
    public func open(_ box: Data, recordName: String, recordType: String) throws -> Data {
        let boxEpoch = try Self.epoch(of: box)
        guard boxEpoch == epoch else { throw FamilyCryptoError.wrongEpoch(box: boxEpoch, key: epoch) }
        let aad = Self.associatedData(recordName: recordName, recordType: recordType, epoch: epoch)
        do {
            let sealed = try AES.GCM.SealedBox(combined: Data(box.dropFirst(Self.headerLength)))
            return try AES.GCM.open(sealed, using: key, authenticating: aad)
        } catch {
            throw FamilyCryptoError.cannotOpen
        }
    }

    /// Opens an item sealed in an earlier epoch and seals it again with this key.
    public func reseal(_ box: Data, from old: FamilyKey, recordName: String, recordType: String) throws -> Data {
        try seal(old.open(box, recordName: recordName, recordType: recordType), recordName: recordName, recordType: recordType)
    }

    /// Which epoch's key a sealed item needs, read without opening it.
    public static func epoch(of box: Data) throws -> UInt32 {
        let bytes = [UInt8](box)
        guard bytes.count >= headerLength + nonceLength + tagLength, bytes[0] == boxVersion else {
            throw FamilyCryptoError.malformedBox
        }
        return bytes[1...4].reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// The associated data: a label, then the record type and record name each with a 4-byte
    /// length, then the epoch. Lengths stop one field's bytes being read as another's.
    static func associatedData(recordName: String, recordType: String, epoch: UInt32) -> Data {
        var data = Data("homebase-family-item-v1".utf8)
        for field in [recordType, recordName] {
            let bytes = Data(field.utf8)
            data.append(contentsOf: bigEndian(UInt32(bytes.count)))
            data.append(bytes)
        }
        data.append(contentsOf: bigEndian(epoch))
        return data
    }

    static func bigEndian(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }
}

/// The family key wrapped for one device. Stored in the shared zone; only that device can open it.
public struct FamilyWrappedKey: Codable, Sendable, Hashable {
    public var epoch: UInt32
    public var deviceID: UUID
    /// The approved device that wrapped it. The receiver looks up that device's public key in
    /// the members it has already approved, never in the wrapped key itself.
    public var senderDeviceID: UUID
    public var encapsulatedKey: Data
    public var ciphertext: Data

    public init(epoch: UInt32, deviceID: UUID, senderDeviceID: UUID, encapsulatedKey: Data, ciphertext: Data) {
        self.epoch = epoch
        self.deviceID = deviceID
        self.senderDeviceID = senderDeviceID
        self.encapsulatedKey = encapsulatedKey
        self.ciphertext = ciphertext
    }

    /// Opens the wrapped key with this device's private key, and only if the device named as
    /// its sender made it. The epoch and both device ids are bound in, so a wrapped key can't be
    /// relabelled for another device, sender or epoch.
    /// - Parameters:
    ///   - sender: the id of an approved device, as this device knows it.
    ///   - senderPublicKey: that device's public key, from the members compared by safety code.
    public func unwrap(with deviceKey: FamilyDeviceKey, deviceID: UUID, sender: UUID, senderPublicKey: Data,
                       purpose: SealedKeyPurpose = .family) throws -> FamilyKey {
        guard deviceID == self.deviceID else { throw FamilyCryptoError.notForThisDevice }
        guard sender == senderDeviceID else { throw FamilyCryptoError.notFromThatDevice }
        let senderKey: Curve25519.KeyAgreement.PublicKey
        do { senderKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: senderPublicKey) } catch {
            throw FamilyCryptoError.badKey
        }
        let raw: Data
        do {
            var recipient = try HPKE.Recipient(privateKey: deviceKey.privateKey, ciphersuite: FamilyKey.wrapSuite,
                                               info: purpose.wrapInfo, encapsulatedKey: encapsulatedKey,
                                               authenticatedBy: senderKey)
            raw = try recipient.open(ciphertext, authenticating: Self.associatedData(
                epoch: epoch, deviceID: deviceID, senderDeviceID: senderDeviceID, purpose: purpose))
        } catch {
            throw FamilyCryptoError.cannotOpen
        }
        return try FamilyKey(epoch: epoch, rawRepresentation: raw)
    }

    static func associatedData(epoch: UInt32, deviceID: UUID, senderDeviceID: UUID,
                               purpose: SealedKeyPurpose = .family) -> Data {
        var data = purpose.wrapInfo
        data.append(contentsOf: FamilyKey.bigEndian(epoch))
        data.append(Data(deviceID.uuidString.utf8))
        data.append(Data(senderDeviceID.uuidString.utf8))
        return data
    }
}

/// The 40 digits worked out when a device joins, from every device's public key, sorted, so the
/// order doesn't matter and changing any key changes the code. The new device shows them all. The
/// device that approves it shows the first six groups and asks for the rest (`TypedCode`).
///
/// Someone between the two phones can make key pairs until two codes match, and with two codes
/// to play with that takes about the square root of the number of possible codes. Eight digits
/// would fall in seconds. Forty digits is 132 bits, so about 2^66 key pairs, and `rounds` makes
/// each one cost 5,200 hashes to try.
public enum FamilySafetyCode {
    // v3: 40 digits from 5,200 rounds of SHA-512. v2 was one round and v1 was 8 digits. Neither was
    // ever used by a family.
    static let label = SealedKeyPurpose.family.codeLabel
    public static let groupCount = 8
    public static let digitsPerGroup = 5
    /// As many as Signal's safety numbers take: a few milliseconds once, for the person comparing.
    static let rounds = 5_200

    /// Codes already worked out. The screens ask for one each time they redraw.
    private static let cache = SafetyCodeCache()

    /// Eight groups of five digits, such as ["40312", "59781", ...].
    public static func groups(for publicKeys: [Data], purpose: SealedKeyPurpose = .family) throws -> [String] {
        guard !publicKeys.isEmpty, publicKeys.allSatisfy({ $0.count == 32 }) else { throw FamilyCryptoError.badKey }
        let sorted = Set(publicKeys).sorted { $0.lexicographicallyPrecedes($1) }
        return cache.groups(for: SafetyCodeCache.Question(purpose: purpose, sortedKeys: sorted)) {
            derive(from: sorted, purpose: purpose)
        }
    }

    /// The first round hashes the label, how many keys there are and the keys. Each later round
    /// hashes the last one's result with the keys again, so no part of the work can be done ahead
    /// for keys not yet chosen.
    static func derive(from sortedKeys: [Data], purpose: SealedKeyPurpose) -> [String] {
        var keys = Data()
        for key in sortedKeys { keys.append(key) }
        var input = purpose.codeLabel
        input.append(contentsOf: FamilyKey.bigEndian(UInt32(sortedKeys.count)))
        input.append(keys)
        var digest = SHA512.hash(data: input)
        for _ in 1..<rounds {
            var hasher = SHA512()
            digest.withUnsafeBytes { hasher.update(bufferPointer: $0) }
            hasher.update(data: keys)
            digest = hasher.finalize()
        }
        let hash = Array(digest)
        // Five bytes a group, as Signal's safety numbers do: 2^40 is so much larger than 100,000
        // that the remainder is as good as evenly spread.
        return (0..<groupCount).map { group in
            let value = hash[group * 5..<group * 5 + 5].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            let number = String(value % 100_000)
            return String(repeating: "0", count: digitsPerGroup - number.count) + number
        }
    }

    /// Forty digits with no spaces.
    public static func digits(for publicKeys: [Data], purpose: SealedKeyPurpose = .family) throws -> String {
        try groups(for: publicKeys, purpose: purpose).joined()
    }

    /// For the screen: "40312 59781 ...", read out a group at a time.
    public static func display(for publicKeys: [Data], purpose: SealedKeyPurpose = .family) throws -> String {
        try groups(for: publicKeys, purpose: purpose).joined(separator: " ")
    }
}

/// The last few safety codes worked out, by their keys and purpose. Public keys and the digits made
/// from them, in memory only.
final class SafetyCodeCache: @unchecked Sendable {
    struct Question: Hashable {
        var purpose: SealedKeyPurpose
        var sortedKeys: [Data]
    }

    private let limit: Int
    // Everything below is read and written only while holding the lock.
    private let lock = NSLock()
    private var known: [Question: [String]] = [:]
    private var oldestFirst: [Question] = []

    init(limit: Int = 16) { self.limit = limit }

    /// The groups for these keys, worked out only if they aren't known. The work is done outside
    /// the lock, so one slow code never holds up another.
    func groups(for question: Question, work: () -> [String]) -> [String] {
        lock.lock()
        let found = known[question]
        lock.unlock()
        if let found { return found }
        let groups = work()
        lock.lock()
        defer { lock.unlock() }
        if known.updateValue(groups, forKey: question) == nil { oldestFirst.append(question) }
        if oldestFirst.count > limit { known[oldestFirst.removeFirst()] = nil }
        return groups
    }
}

/// Who a key is for. The family's keys and the keys that keep one person's own devices in step use
/// the same sealing, under different labels, so a key wrapped for one never opens as the other and
/// a code compared for one never matches the other. Items are kept apart too: their record type is
/// in the associated data, and the two use different types.
public enum SealedKeyPurpose: Sendable, Hashable, CaseIterable {
    case family
    case ownDevices

    /// The HPKE info and the label at the start of a wrapped key's associated data. The family's
    /// keeps the old name, Homebase: it is a protocol constant (AGENTS.md, The name).
    var wrapInfo: Data {
        switch self {
        case .family: Data("homebase-family-key-v2".utf8)
        case .ownDevices: Data("inglenook-own-devices-key-v1".utf8)
        }
    }

    /// The label at the start of the safety code's hash.
    var codeLabel: Data {
        switch self {
        case .family: Data("homebase-safety-code-v3".utf8)
        case .ownDevices: Data("inglenook-own-devices-code-v2".utf8)
        }
    }
}
