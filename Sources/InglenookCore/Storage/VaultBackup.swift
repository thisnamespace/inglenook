import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum VaultBackupError: Error, Equatable, Sendable {
    case notACopy
    case newerFormat
    case cannotOpen
    case tooManyRounds
}

extension VaultBackupError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notACopy: "That file isn't an Inglenook copy."
        case .newerFormat: "That copy was made by a newer Inglenook. Update Inglenook on this device, then try again."
        case .cannotOpen: "The passphrase is wrong, or the file is damaged. Nothing was changed."
        case .tooManyRounds: "That file asks for more work than an Inglenook copy ever does, so it wasn't opened."
        }
    }
}

/// An encrypted copy of the vault for moving to a new phone. The vault's own key never leaves the
/// device it was made on, so a copy is sealed with a key stretched from a passphrase the person
/// chooses. The file goes only where they put it: there is still no Inglenook server.
///
/// The file is a 28-byte header, then AES-256-GCM over the vault's JSON. The header is the magic
/// `IGNKBAK`, a format number, the number of rounds (4 bytes, big-endian) and a 16-byte salt, and
/// is passed to AES-GCM as authenticated data, so changing any of it stops the file opening.
/// The key is PBKDF2 with HMAC-SHA256 (RFC 8018) over the passphrase and the salt.
public enum VaultBackup {
    static let magic = Data("IGNKBAK".utf8)
    public static let format: UInt8 = 1
    /// OWASP's figure for PBKDF2 with HMAC-SHA256.
    public static let rounds: UInt32 = 600_000
    /// A file asking for more than this was not made by Inglenook, and would only waste the battery.
    static let mostRounds: UInt32 = 5_000_000
    static let saltLength = 16
    static var headerLength: Int { magic.count + 1 + 4 + saltLength }
    public static let shortestPassphrase = 12

    /// Why a passphrase can't be used, or nil when it can.
    public static func passphraseProblem(_ passphrase: String, again: String) -> String? {
        if passphrase.count < shortestPassphrase {
            return "Use at least \(shortestPassphrase) characters. Four or five unrelated words work well."
        }
        if passphrase != again { return "The two passphrases don't match." }
        return nil
    }

    /// Seals what may travel (`Vault.forAnotherDevice`) with a key stretched from the passphrase.
    /// - Parameters:
    ///   - rounds: fewer only in tests.
    ///   - salt: fixed only in tests; otherwise 16 random bytes for each copy.
    public static func seal(_ vault: Vault, passphrase: String, rounds: UInt32 = rounds, salt: Data? = nil) throws -> Data {
        let salt = salt ?? SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        guard salt.count == saltLength, rounds >= 1, rounds <= mostRounds else { throw VaultBackupError.tooManyRounds }
        var header = magic
        header.append(format)
        withUnsafeBytes(of: rounds.bigEndian) { header.append(contentsOf: $0) }
        header.append(salt)
        let plain = try JSONEncoder().encode(vault.forAnotherDevice())
        let box = try AES.GCM.seal(plain, using: key(passphrase: passphrase, salt: salt, rounds: rounds), authenticating: header)
        guard let combined = box.combined else { throw VaultBackupError.cannotOpen }
        return header + combined
    }

    /// Opens a copy. Throws without changing anything when the file isn't a copy, the passphrase is
    /// wrong, or a byte of the file has changed.
    public static func open(_ file: Data, passphrase: String) throws -> Vault {
        let file = Data(file)
        guard file.count > headerLength, file.prefix(magic.count) == magic else { throw VaultBackupError.notACopy }
        guard file[magic.count] == format else { throw VaultBackupError.newerFormat }
        let header = file.prefix(headerLength)
        let rounds = header.dropFirst(magic.count + 1).prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        guard rounds >= 1, rounds <= mostRounds else { throw VaultBackupError.tooManyRounds }
        let salt = Data(header.suffix(saltLength))
        let plain: Data
        do {
            let box = try AES.GCM.SealedBox(combined: file.dropFirst(headerLength))
            plain = try AES.GCM.open(box, using: key(passphrase: passphrase, salt: salt, rounds: rounds), authenticating: header)
        } catch {
            throw VaultBackupError.cannotOpen
        }
        // The passphrase was right. A copy this version can't read all of is refused rather than restored
        // in part, since a restore takes the place of what is here.
        guard let read = try? VaultCrypto.read(plain: plain), read.lost.isEmpty else { throw VaultBackupError.newerFormat }
        // Whatever the file holds, nothing bound to the device it came from is taken in.
        return read.vault.forAnotherDevice()
    }

    /// The same passphrase typed on another keyboard must give the same key, so it is put into one
    /// Unicode form first.
    static func key(passphrase: String, salt: Data, rounds: UInt32) -> SymmetricKey {
        let password = Data(passphrase.precomposedStringWithCanonicalMapping.utf8)
        return SymmetricKey(data: pbkdf2(password: password, salt: salt, rounds: rounds, length: 32))
    }

    /// PBKDF2 with HMAC-SHA256, written here because CryptoKit has none and the core also builds on
    /// Linux. Checked against the test vectors in RFC 7914, section 11.
    static func pbkdf2(password: Data, salt: Data, rounds: UInt32, length: Int) -> Data {
        let key = SymmetricKey(data: password)
        var derived = [UInt8]()
        var block: UInt32 = 1
        while derived.count < length {
            var first = [UInt8](salt)
            withUnsafeBytes(of: block.bigEndian) { first.append(contentsOf: $0) }
            var u = [UInt8](HMAC<SHA256>.authenticationCode(for: first, using: key))
            var t = u
            if rounds > 1 {
                for _ in 1..<rounds {
                    u = [UInt8](HMAC<SHA256>.authenticationCode(for: u, using: key))
                    for index in 0..<t.count { t[index] ^= u[index] }
                }
            }
            derived.append(contentsOf: t)
            block += 1
        }
        return Data(derived.prefix(length))
    }
}
