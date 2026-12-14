import Foundation
import Testing
@testable import InglenookCore

/// The encrypted copy for moving to a new phone. Keys, names and facts here are invented, and the
/// copies are sealed with few rounds so the tests stay quick.
@Suite("Encrypted copy")
struct VaultBackupTests {
    static let passphrase = "kettle orbit maple seven"
    static let salt = Data("0123456789abcdef".utf8)

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

    static func filled() -> Vault {
        var vault = Vault()
        vault.personTags = ["calendar-1": "Sam"]
        vault.memory = [MemoryItem(text: "Sam swims on Tuesdays", origin: .user, createdAt: Date(timeIntervalSince1970: 1_805_112_000))]
        vault.briefing = BriefingSettings(level: .summary)
        vault.setBrainKey("sk-invented-key", for: .claude)
        vault.record(EgressRecord(host: "api.anthropic.com", purpose: "Ask", sources: [.calendar], bytesSent: 10))
        vault.localConnectorEnabled = true
        vault.captureInboxKey = Data([1, 2, 3])
        return vault
    }

    // MARK: Stretching the passphrase

    /// RFC 7914, section 11: PBKDF2-HMAC-SHA-256 with P "passwd", S "salt", c 1, dkLen 64.
    @Test func oneRoundMatchesTheRFC() {
        let key = VaultBackup.pbkdf2(password: Data("passwd".utf8), salt: Data("salt".utf8), rounds: 1, length: 64)
        #expect(Self.hex(key) == "55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc"
                + "49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783")
    }

    /// The same section: P "Password", S "NaCl", c 80000, dkLen 64.
    @Test func eightyThousandRoundsMatchTheRFC() {
        let key = VaultBackup.pbkdf2(password: Data("Password".utf8), salt: Data("NaCl".utf8), rounds: 80_000, length: 64)
        #expect(Self.hex(key) == "4ddcd8f60b98be21830cee5ef22701f9641a4418d04c0414aeff08876b34ab56"
                + "a1d425a1225833549adb841b51c9b3176a272bdebba1d078478f62b397f33c8d")
    }

    @Test func aRealCopyUsesSixHundredThousandRounds() {
        #expect(VaultBackup.rounds == 600_000)
    }

    @Test func theSamePassphraseInAnotherUnicodeFormGivesTheSameKey() {
        // "é" as one character, and as "e" with a combining accent.
        let composed = VaultBackup.key(passphrase: "caf\u{E9} orbit maple", salt: Self.salt, rounds: 2)
        let decomposed = VaultBackup.key(passphrase: "cafe\u{301} orbit maple", salt: Self.salt, rounds: 2)
        #expect(composed == decomposed)
    }

    // MARK: Sealing and opening

    @Test func aCopyOpensWithItsPassphrase() throws {
        let vault = Self.filled()
        let file = try VaultBackup.seal(vault, passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        let opened = try VaultBackup.open(file, passphrase: Self.passphrase)
        #expect(opened == vault.forAnotherDevice())
        #expect(opened.memory.map(\.text) == ["Sam swims on Tuesdays"])
        #expect(opened.personTags == ["calendar-1": "Sam"])
    }

    @Test func aCopyNeverCarriesWhatBelongsToTheDevice() throws {
        let file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        let opened = try VaultBackup.open(file, passphrase: Self.passphrase)
        #expect(opened.brainKey(for: .claude) == nil)
        #expect(opened.ledger.isEmpty)
        #expect(opened.actionLog.isEmpty)
        #expect(opened.cloudConsents.isEmpty)
        #expect(opened.captureInboxKey == nil)
        #expect(opened.localConnectorEnabled == false)
    }

    /// What is sealed is checked itself, not only what comes back: the key isn't in the JSON.
    @Test func theKeyIsNotInWhatIsSealed() throws {
        let travelling = try JSONEncoder().encode(Self.filled().forAnotherDevice())
        #expect(String(decoding: travelling, as: UTF8.self).contains("sk-invented-key") == false)
        #expect(String(decoding: try JSONEncoder().encode(Self.filled()), as: UTF8.self).contains("sk-invented-key"))
    }

    @Test func theFileShowsNothingOfWhatItHolds() throws {
        let file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        let visible = String(decoding: file, as: UTF8.self)
        #expect(!visible.contains("Sam"))
        #expect(!visible.contains("swims"))
        #expect(file.prefix(7) == Data("IGNKBAK".utf8))
    }

    @Test func twoCopiesOfTheSameVaultDiffer() throws {
        let vault = Self.filled()
        let first = try VaultBackup.seal(vault, passphrase: Self.passphrase, rounds: 1000)
        let second = try VaultBackup.seal(vault, passphrase: Self.passphrase, rounds: 1000)
        #expect(first != second)
        #expect(first.prefix(28).suffix(16) != second.prefix(28).suffix(16))
    }

    @Test func theWrongPassphraseOpensNothing() throws {
        let file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        #expect(throws: VaultBackupError.cannotOpen) {
            try VaultBackup.open(file, passphrase: "kettle orbit maple eight")
        }
    }

    @Test(arguments: [0, 7, 8, 11, 12, 27, 28, 60])
    func aChangedByteStopsTheFileOpening(at index: Int) throws {
        var file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        file[index] ^= 0x01
        #expect(throws: (any Error).self) {
            try VaultBackup.open(file, passphrase: Self.passphrase)
        }
    }

    @Test func otherFilesAreRefused() {
        #expect(throws: VaultBackupError.notACopy) { try VaultBackup.open(Data("hello".utf8), passphrase: Self.passphrase) }
        #expect(throws: VaultBackupError.notACopy) { try VaultBackup.open(Data(count: 200), passphrase: Self.passphrase) }
    }

    @Test func aNewerFormatSaysToUpdate() throws {
        var file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        file[7] = 2
        #expect(throws: VaultBackupError.newerFormat) { try VaultBackup.open(file, passphrase: Self.passphrase) }
    }

    /// A made-up file can't make a phone grind through billions of rounds.
    @Test func aFileAskingForTooManyRoundsIsRefusedBeforeAnyWork() throws {
        var file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        file.replaceSubrange(8..<12, with: [0xFF, 0xFF, 0xFF, 0xFF])
        #expect(throws: VaultBackupError.tooManyRounds) { try VaultBackup.open(file, passphrase: Self.passphrase) }
    }

    // MARK: The passphrase

    @Test func aShortPassphraseIsRefused() {
        #expect(VaultBackup.passphraseProblem("short", again: "short") != nil)
        #expect(VaultBackup.passphraseProblem(Self.passphrase, again: "kettle orbit maple eight") == "The two passphrases don't match.")
        #expect(VaultBackup.passphraseProblem(Self.passphrase, again: Self.passphrase) == nil)
    }

    // MARK: Restoring

    @Test func aRestoreKeepsThisDevicesKeysAndLogs() throws {
        var here = Vault()
        here.setBrainKey("sk-this-device", for: .openAI)
        here.record(EgressRecord(host: "api.openai.com", purpose: "Ask", sources: [], bytesSent: 5))
        let file = try VaultBackup.seal(Self.filled(), passphrase: Self.passphrase, rounds: 1000, salt: Self.salt)
        let restored = here.restoring(try VaultBackup.open(file, passphrase: Self.passphrase))

        #expect(restored.memory.map(\.text) == ["Sam swims on Tuesdays"])
        #expect(restored.briefing.level == .summary)
        #expect(restored.brainKey(for: .openAI) == "sk-this-device")
        #expect(restored.brainKey(for: .claude) == nil)
        #expect(restored.ledger.map(\.host) == ["api.openai.com"])
    }

    /// Even a vault handed straight to `restoring`, without going through a file, brings no key.
    @Test func aRestoreNeverTakesAKeyFromTheCopy() {
        let restored = Vault().restoring(Self.filled())
        #expect(restored.brainKey(for: .claude) == nil)
        #expect(restored.ledger.isEmpty)
        #expect(restored.captureInboxKey == nil)
    }
}
