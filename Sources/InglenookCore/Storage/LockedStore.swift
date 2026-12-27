import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// A store with a lock of its own (Michael, 27 Dec 2026): money, say, in a file apart from the vault,
// under its own key, opened with a PIN or password of its own. Opening Inglenook doesn't open it, and
// nothing that opens the vault, the passcode included, opens it either.
//
// - The store's key is 32 random bytes. The store is sealed with it (`LockedStoreFile`).
// - The key is kept wrapped (`StoreLock`). What unwraps it is made from two things: the PIN or
//   password, stretched as an encrypted copy's passphrase is, and a secret in this device's Keychain.
//   A 6-digit PIN has only a million values, so without the device's half anyone with a copy of the
//   file could try them all. With it, a copy is no use away from the device.
// - A recovery code, shown once when the PIN is set, wraps the same key again (`StoreRecovery`). It is
//   120 random bits, too many to try, so it needs no stretching, no limit and no device's half.
// - Wrong tries wait longer and longer, and after 10 the PIN stops and the recovery code is needed
//   (`StoreAttempts`). Face ID still opens it where it is on (Michael, 27 Dec 2026), so a child guessing
//   can't lock the owner out. Nothing is ever erased: a child with the iPad must not be able to delete the
//   family's records.
//
// Without the PIN or password and without the code there is no way back in. Inglenook has no server to
// ask, and a way back in for the family would be one for anyone else.

/// Which store. The name is sealed into its files, so one can't be put in another's place.
public enum LockedStoreID: String, Codable, Sendable, CaseIterable {
    case money, gifts
}

/// A PIN or password chosen for a store or for Inglenook itself, and whether it is good enough.
public enum StoreSecret {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case pin, password
    }

    public static let pinLengths = 6...12
    public static let shortestPassword = 10

    /// Why it can't be used, or nil when it can.
    /// - Parameter avoiding: digits anyone who knows the family would try first, such as birth years.
    public static func problem(_ secret: String, again: String, kind: Kind, avoiding: [String] = []) -> String? {
        switch kind {
        case .pin:
            let digits = secret.compactMap { $0.isASCII ? $0.wholeNumberValue : nil }
            guard digits.count == secret.count, pinLengths.contains(digits.count) else {
                return "Use \(pinLengths.lowerBound) to \(pinLengths.upperBound) digits."
            }
            if isEasy(digits) { return "That's one of the first a stranger would try. Pick one with no pattern." }
            if avoiding.contains(where: { $0.count >= 4 && secret.contains($0) }) {
                return "That has a birthday or year from your family in it. Pick another."
            }
        case .password:
            guard secret.count >= shortestPassword else {
                return "Use at least \(shortestPassword) characters. Three or four unrelated words work well."
            }
            let lower = secret.lowercased()
            if Set(lower).count < 4 || ["password", "inglenook", "qwerty", "1234567"].contains(where: lower.contains) {
                return "That's one of the first a stranger would try. Pick another."
            }
        }
        return secret == again ? nil : "The two don't match."
    }

    /// 111111, 123456, 654321, 121212, 123123 and the like.
    static func isEasy(_ digits: [Int]) -> Bool {
        let steps = zip(digits.dropFirst(), digits).map { ($0 - $1 + 10) % 10 }
        // The same step throughout: repeats, runs up or down, and 135791.
        if Set(steps).count <= 1 { return true }
        // A short pattern said over and over.
        for length in 1...(digits.count / 2) where digits.count % length == 0 {
            if digits.indices.allSatisfy({ digits[$0] == digits[$0 % length] }) { return true }
        }
        return false
    }
}

public enum LockedStoreError: Error, Equatable, Sendable {
    /// The PIN or password is wrong, or the file was changed. Which of the two isn't said.
    case cannotOpen
    case newerFormat
    case badKey
}

extension LockedStoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotOpen: "That didn't open it."
        case .newerFormat: "This was saved by a newer Inglenook. Update Inglenook on this device, then try again."
        case .badKey: "This device's half of the key is missing, so it can't be opened here."
        }
    }
}

/// A store's key, wrapped. Kept beside the store: it opens nothing without the PIN or password and
/// this device's secret.
public struct StoreLock: Codable, Sendable, Hashable {
    public static let currentFormat = 1
    static let secretLength = 32

    public let format: Int
    public let store: LockedStoreID
    public let kind: StoreSecret.Kind
    let rounds: UInt32
    let salt: Data
    let wrapped: Data

    /// 32 random bytes, for a store's key or a device's secret.
    public static func newKey() -> Data { SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) } }

    /// Wraps a store's key. A change of PIN wraps the same key again, so the store isn't sealed afresh.
    /// - Parameters:
    ///   - deviceSecret: 32 random bytes from this device's Keychain, never copied off it.
    ///   - rounds: fewer only in tests.
    public init(_ key: Data, store: LockedStoreID, kind: StoreSecret.Kind, secret: String, deviceSecret: Data,
                rounds: UInt32 = VaultBackup.rounds, salt: Data? = nil) throws {
        guard key.count == Self.secretLength, deviceSecret.count == Self.secretLength,
              (1...VaultBackup.mostRounds).contains(rounds) else { throw LockedStoreError.badKey }
        let salt = salt ?? SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let header = Self.header(format: Self.currentFormat, store: store, kind: kind, rounds: rounds, salt: salt)
        let outer = Self.wrappingKey(secret, deviceSecret: deviceSecret, rounds: rounds, salt: salt, header: header)
        guard let sealed = try AES.GCM.seal(key, using: outer, authenticating: header).combined else { throw LockedStoreError.badKey }
        self.format = Self.currentFormat
        self.store = store
        self.kind = kind
        self.rounds = rounds
        self.salt = salt
        self.wrapped = sealed
    }

    /// The store's key. Slow by design: call it off the main thread, after `StoreAttempts.begin`.
    public func key(secret: String, deviceSecret: Data) throws -> Data {
        guard format == Self.currentFormat else { throw LockedStoreError.newerFormat }
        guard deviceSecret.count == Self.secretLength else { throw LockedStoreError.badKey }
        guard (1...VaultBackup.mostRounds).contains(rounds) else { throw LockedStoreError.cannotOpen }
        let header = Self.header(format: format, store: store, kind: kind, rounds: rounds, salt: salt)
        let outer = Self.wrappingKey(secret, deviceSecret: deviceSecret, rounds: rounds, salt: salt, header: header)
        guard let box = try? AES.GCM.SealedBox(combined: wrapped),
              let key = try? AES.GCM.open(box, using: outer, authenticating: header), key.count == Self.secretLength else {
            throw LockedStoreError.cannotOpen
        }
        return key
    }

    /// Everything about the lock that isn't secret, so changing any of it stops it opening.
    private static func header(format: Int, store: LockedStoreID, kind: StoreSecret.Kind, rounds: UInt32, salt: Data) -> Data {
        Data("inglenook-store-key/\(format)/\(store.rawValue)/\(kind.rawValue)/\(rounds)/".utf8) + salt
    }

    private static func wrappingKey(_ secret: String, deviceSecret: Data, rounds: UInt32, salt: Data, header: Data) -> SymmetricKey {
        let stretched = VaultBackup.key(passphrase: secret, salt: salt, rounds: rounds).withUnsafeBytes { Data($0) }
        // Both halves are 32 bytes, so where one ends and the other starts is never in doubt.
        return HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: stretched + deviceSecret), salt: salt, info: header,
                                      outputByteCount: secretLength)
    }
}

/// The code that opens a store when its PIN is forgotten: "7KQ2M-4XW9R-…", 24 random characters and one
/// that catches a slip in typing. Never kept: Inglenook shows it once, to print or put in a password
/// manager, and holds only what it wraps.
public struct RecoveryCode: Sendable, Hashable {
    /// Crockford's 32: no I, L, O or U, so nothing in it is read as something else.
    static let letters = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let randomLetters = 24
    /// The 25 characters, with no dashes.
    let text: String

    public init() {
        // 256 is a multiple of 32, so each letter is as likely as any other.
        let bytes = SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) }.prefix(Self.randomLetters)
        let random = bytes.map { Int($0 % 32) }
        text = String((random + [Self.check(random)]).map { Self.letters[$0] })
    }

    /// A code as typed: any case, with or without dashes and spaces, and with O for 0 and I or L for 1.
    /// Nil when it isn't one, or a character is wrong or two next to each other are swapped.
    public init?(typed: String) {
        var values: [Int] = []
        for character in typed.uppercased() where !character.isWhitespace && !"-\u{2010}\u{2011}\u{2012}\u{2013}\u{2014}".contains(character) {
            let read: Character = switch character {
            case "O": "0"
            case "I", "L": "1"
            default: character
            }
            guard let value = Self.letters.firstIndex(of: read) else { return nil }
            values.append(value)
        }
        guard values.count == Self.randomLetters + 1, Self.check(Array(values.dropLast())) == values.last else { return nil }
        text = String(values.map { Self.letters[$0] })
    }

    /// In fives, to read and to print.
    public var shown: String {
        stride(from: 0, to: text.count, by: 5).map { String(text.dropFirst($0).prefix(5)) }.joined(separator: "-")
    }

    /// Doubling and adding in the field of 32 values, so any one wrong letter, and any two neighbours
    /// swapped, give a different answer.
    static func check(_ values: [Int]) -> Int {
        values.reduce(0) { sum, value in
            var doubled = (sum ^ value) << 1
            if doubled & 32 != 0 { doubled ^= 0b100101 }
            return doubled
        }
    }
}

/// A store's key, wrapped by its recovery code. A new code is a new one of these, and the old code then
/// opens nothing.
public struct StoreRecovery: Codable, Sendable, Hashable {
    public static let currentFormat = 1

    public let format: Int
    public let store: LockedStoreID
    let salt: Data
    let wrapped: Data

    public init(_ key: Data, store: LockedStoreID, code: RecoveryCode) throws {
        guard key.count == StoreLock.secretLength else { throw LockedStoreError.badKey }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let header = Self.header(format: Self.currentFormat, store: store, salt: salt)
        guard let sealed = try AES.GCM.seal(key, using: Self.wrappingKey(code, salt: salt, header: header), authenticating: header).combined
        else { throw LockedStoreError.badKey }
        self.format = Self.currentFormat
        self.store = store
        self.salt = salt
        self.wrapped = sealed
    }

    /// The store's key. A new PIN and a new code should follow.
    public func key(code: RecoveryCode) throws -> Data {
        guard format == Self.currentFormat else { throw LockedStoreError.newerFormat }
        let header = Self.header(format: format, store: store, salt: salt)
        guard let box = try? AES.GCM.SealedBox(combined: wrapped),
              let key = try? AES.GCM.open(box, using: Self.wrappingKey(code, salt: salt, header: header), authenticating: header),
              key.count == StoreLock.secretLength else { throw LockedStoreError.cannotOpen }
        return key
    }

    private static func header(format: Int, store: LockedStoreID, salt: Data) -> Data {
        Data("inglenook-store-recovery/\(format)/\(store.rawValue)/".utf8) + salt
    }

    private static func wrappingKey(_ code: RecoveryCode, salt: Data, header: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(code.text.utf8)), salt: salt, info: header,
                               outputByteCount: StoreLock.secretLength)
    }
}

/// A store's contents, sealed. Its name and format are sealed in too.
public enum LockedStoreFile {
    static let magic = Data("IGNKSTR".utf8)
    static let format: UInt8 = 1

    private static func header(_ store: LockedStoreID) -> Data { magic + [format] + Data(store.rawValue.utf8) }

    public static func seal(_ value: some Encodable, store: LockedStoreID, key: Data) throws -> Data {
        guard key.count == StoreLock.secretLength else { throw LockedStoreError.badKey }
        let box = try AES.GCM.seal(try JSONEncoder().encode(value), using: SymmetricKey(data: key), authenticating: header(store))
        guard let combined = box.combined else { throw LockedStoreError.badKey }
        return magic + [format] + combined
    }

    public static func open<Value: Decodable>(_ type: Value.Type, from file: Data, store: LockedStoreID, key: Data) throws -> Value {
        guard key.count == StoreLock.secretLength else { throw LockedStoreError.badKey }
        let file = Data(file)
        guard file.count > magic.count + 1, file.prefix(magic.count) == magic else { throw LockedStoreError.cannotOpen }
        guard file[magic.count] == format else { throw LockedStoreError.newerFormat }
        guard let box = try? AES.GCM.SealedBox(combined: file.dropFirst(magic.count + 1)),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: header(store)),
              let value = try? JSONDecoder().decode(type, from: plain) else { throw LockedStoreError.cannotOpen }
        return value
    }
}

/// Wrong tries at one lock. Kept in the Keychain, not in the store's file, so putting an old file
/// back doesn't give more tries. It slows a person at the screen; `StoreLock`'s device secret is what
/// stops tries anywhere else.
public struct StoreAttempts: Codable, Sendable, Hashable {
    public private(set) var wrong = 0
    /// When the last try began.
    public private(set) var last: Date?

    public init() {}

    /// Tries before there is any wait.
    public static let free = 5
    /// Tries before the PIN or password stops, and the recovery code or Face ID is needed. Ten, as NIST's
    /// SP 800-63B has it.
    public static let most = 10

    /// The PIN or password has stopped working.
    public var isStopped: Bool { wrong >= Self.most }

    /// How long after a try the next may be made.
    static func pause(after wrong: Int) -> TimeInterval {
        switch wrong {
        case ..<free: 0
        case free: 60
        case free + 1: 5 * 60
        case free + 2: 15 * 60
        default: 60 * 60
        }
    }

    /// How long until the next try, 0 for now. A clock put back waits the whole pause again.
    public func wait(now: Date) -> TimeInterval {
        guard let last else { return 0 }
        let pause = Self.pause(after: wrong)
        return now < last ? pause : max(0, pause - now.timeIntervalSince(last))
    }

    /// Counts a try before it is made, and must be saved before it is made, so closing Inglenook
    /// part-way isn't a free one. False when it is too soon, or there have been too many.
    public mutating func begin(now: Date) -> Bool {
        guard !isStopped, wait(now: now) == 0 else { return false }
        wrong += 1
        last = now
        return true
    }

    /// It was opened, by the PIN, the recovery code or Face ID.
    public mutating func opened() { self = StoreAttempts() }

    /// Under the field, once there is a wait: "Try again in 5 minutes."
    /// - Parameter biometrics: "Face ID" or "Touch ID" where it is on for the store, else nil.
    public func words(_ kind: StoreSecret.Kind = .pin, biometrics: String? = nil, now: Date) -> String? {
        if isStopped {
            return "That's \(Self.most) wrong tries, so the \(kind == .pin ? "PIN" : "password") has stopped. Use \(biometrics.map { $0 + " or " } ?? "")your recovery code. Nothing has been deleted."
        }
        let wait = wait(now: now)
        guard wait > 0 else { return nil }
        let minutes = Int((wait / 60).rounded(.up))
        return "Too many tries. Try again in \(minutes == 1 ? "1 minute" : "\(minutes) minutes")."
    }
}
