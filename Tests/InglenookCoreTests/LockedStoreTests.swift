import Foundation
import Testing
@testable import InglenookCore

/// A store with its own lock. PINs, words and amounts are invented, and the rounds are few so the
/// tests stay quick.
@Suite("Locked stores")
struct LockedStoreTests {
    static let device = Data(repeating: 7, count: 32)
    static let pin = "582093"

    static func lock(_ key: Data, store: LockedStoreID = .money, secret: String = pin, device: Data = device) throws -> StoreLock {
        try StoreLock(key, store: store, kind: .pin, secret: secret, deviceSecret: device, rounds: 2)
    }

    @Test func itOpensWithItsPinOnItsDevice() throws {
        let key = StoreLock.newKey()
        let lock = try Self.lock(key)
        #expect(try lock.key(secret: Self.pin, deviceSecret: Self.device) == key)
        let kept = try JSONDecoder().decode(StoreLock.self, from: JSONEncoder().encode(lock))
        #expect(try kept.key(secret: Self.pin, deviceSecret: Self.device) == key)
        #expect(!String(decoding: try JSONEncoder().encode(lock), as: UTF8.self).contains(Self.pin))
    }

    /// A copy of the file taken off the device can't be opened there, even with the right PIN.
    @Test func thePinIsNoUseWithoutTheDevice() throws {
        let lock = try Self.lock(StoreLock.newKey())
        #expect(throws: LockedStoreError.cannotOpen) { try lock.key(secret: Self.pin, deviceSecret: Data(repeating: 8, count: 32)) }
        #expect(throws: LockedStoreError.badKey) { try lock.key(secret: Self.pin, deviceSecret: Data()) }
        #expect(throws: LockedStoreError.cannotOpen) { try lock.key(secret: "582094", deviceSecret: Self.device) }
    }

    /// The vault's key opens the vault, never a store.
    @Test func theVaultsKeyDoesntOpenIt() throws {
        let key = StoreLock.newKey(), vaultKey = VaultCrypto.newKey()
        let file = try LockedStoreFile.seal(["Groceries": 41_200], store: .money, key: key)
        #expect(throws: LockedStoreError.cannotOpen) { try LockedStoreFile.open([String: Int].self, from: file, store: .money, key: vaultKey) }
        #expect(throws: VaultError.cannotOpen) { try VaultCrypto.open(file, key: key) }
        #expect(try LockedStoreFile.open([String: Int].self, from: file, store: .money, key: key) == ["Groceries": 41_200])
        #expect(!String(decoding: file, as: UTF8.self).contains("Groceries"))
    }

    @Test func oneStoreCantStandInForAnother() throws {
        let key = StoreLock.newKey()
        let file = try LockedStoreFile.seal(["a"], store: .gifts, key: key)
        #expect(throws: LockedStoreError.cannotOpen) { try LockedStoreFile.open([String].self, from: file, store: .money, key: key) }
    }

    @Test func aChangedByteStopsItOpening() throws {
        let key = StoreLock.newKey()
        let file = try LockedStoreFile.seal(["a"], store: .money, key: key)
        for index in [0, 7, 8, file.count - 1] {
            var changed = file
            changed[index] ^= 1
            #expect(throws: LockedStoreError.self) { try LockedStoreFile.open([String].self, from: changed, store: .money, key: key) }
        }
        // Fewer rounds written into the lock is a changed lock.
        let text = String(decoding: try JSONEncoder().encode(try Self.lock(key)), as: UTF8.self).replacingOccurrences(of: "\"rounds\":2", with: "\"rounds\":1")
        let weaker = try JSONDecoder().decode(StoreLock.self, from: Data(text.utf8))
        #expect(throws: LockedStoreError.cannotOpen) { try weaker.key(secret: Self.pin, deviceSecret: Self.device) }
    }

    @Test func aNewPinKeepsTheStoreAndEndsTheOldOne() throws {
        let key = StoreLock.newKey()
        let file = try LockedStoreFile.seal(["a"], store: .money, key: key)
        let old = try Self.lock(key)
        let new = try Self.lock(try old.key(secret: Self.pin, deviceSecret: Self.device), secret: "930582")
        #expect(throws: LockedStoreError.cannotOpen) { try new.key(secret: Self.pin, deviceSecret: Self.device) }
        let opened = try new.key(secret: "930582", deviceSecret: Self.device)
        #expect(try LockedStoreFile.open([String].self, from: file, store: .money, key: opened) == ["a"])
        // The same PIN twice never looks the same.
        #expect(try Self.lock(key) != Self.lock(key))
    }

    @Test func aRealLockIsStretchedAsACopyIs() throws {
        #expect(VaultBackup.rounds == 600_000)
    }

    @Test(arguments: ["12345", "1234567890123", "58a093", "\u{0665}\u{0668}\u{0662}\u{0660}\u{0669}\u{0663}", "111111", "123456", "654321",
                      "121212", "123123", "135791", "789012", "201758"])
    func weakPinsAreRefused(pin: String) {
        #expect(StoreSecret.problem(pin, again: pin, kind: .pin, avoiding: ["2017"]) != nil)
    }

    @Test func goodOnesPass() {
        #expect(StoreSecret.problem(Self.pin, again: Self.pin, kind: .pin, avoiding: ["2017"]) == nil)
        #expect(StoreSecret.problem(Self.pin, again: "582094", kind: .pin) == "The two don't match.")
        #expect(StoreSecret.problem("kettle orbit maple", again: "kettle orbit maple", kind: .password) == nil)
        for weak in ["short", "aaaaaaaaaaaa", "MyPassword99", "Inglenook2026"] {
            #expect(StoreSecret.problem(weak, again: weak, kind: .password) != nil, "\(weak)")
        }
    }

    @Test func wrongTriesWaitLongerThenStopAndNeverErase() throws {
        var attempts = StoreAttempts()
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        /// Whether a try was let through.
        func tries(at time: Date) -> Bool { attempts.begin(now: time) }
        for _ in 0..<5 { #expect(tries(at: now)) }
        #expect(!tries(at: now))
        #expect(attempts.wait(now: now) == 60)
        #expect(attempts.words(now: now) == "Too many tries. Try again in 1 minute.")
        // A clock put back is no way round it.
        #expect(!tries(at: now.addingTimeInterval(-86_400)))
        for pause in [60.0, 300, 900, 3_600, 3_600] {
            #expect(attempts.wait(now: now) == pause)
            now += pause
            #expect(!attempts.isStopped)
            #expect(tries(at: now))
        }
        // Ten: the PIN stops, however long anyone waits, and says nothing was deleted.
        #expect(attempts.isStopped)
        #expect(!tries(at: now.addingTimeInterval(365 * 86_400)))
        #expect(attempts.words(now: now)?.contains("recovery code") == true)
        #expect(attempts.words(.password, now: now)?.contains("the password has stopped") == true)
        #expect(attempts.words(biometrics: "Face ID", now: now)?.contains("Use Face ID or your recovery code.") == true)
        let kept = try JSONDecoder().decode(StoreAttempts.self, from: JSONEncoder().encode(attempts))
        #expect(kept.isStopped)
        attempts.opened()
        #expect(attempts.wait(now: now) == 0 && attempts.wrong == 0)
    }

    @Test func theRecoveryCodeOpensItAndANewOneEndsTheOld() throws {
        let key = StoreLock.newKey(), code = RecoveryCode()
        let recovery = try StoreRecovery(key, store: .money, code: code)
        let kept = try JSONDecoder().decode(StoreRecovery.self, from: JSONEncoder().encode(recovery))
        #expect(try kept.key(code: try #require(RecoveryCode(typed: code.shown))) == key)
        #expect(!String(decoding: try JSONEncoder().encode(recovery), as: UTF8.self).contains(code.text))
        let next = try StoreRecovery(key, store: .money, code: RecoveryCode())
        #expect(throws: LockedStoreError.cannotOpen) { try next.key(code: code) }
        // One store's code is no use for another, even with its wrapping moved across.
        let text = String(decoding: try JSONEncoder().encode(recovery), as: UTF8.self).replacingOccurrences(of: "money", with: "gifts")
        let moved = try JSONDecoder().decode(StoreRecovery.self, from: Data(text.utf8))
        #expect(throws: LockedStoreError.cannotOpen) { try moved.key(code: code) }
    }

    @Test func aCodeIsReadAsPeopleTypeIt() throws {
        let code = RecoveryCode()
        #expect(code.shown.count == 29 && code.shown.split(separator: "-").allSatisfy { $0.count == 5 })
        #expect(RecoveryCode(typed: code.shown.lowercased()) == code)
        #expect(RecoveryCode(typed: " " + code.shown.replacingOccurrences(of: "-", with: " ") + "\n") == code)
        #expect(RecoveryCode(typed: code.text.replacingOccurrences(of: "0", with: "o").replacingOccurrences(of: "1", with: "l")) == code)
        #expect(RecoveryCode(typed: String(code.text.dropLast())) == nil)
        #expect(RecoveryCode(typed: "") == nil && RecoveryCode(typed: Self.pin) == nil)
        #expect(Set((0..<200).map { _ in RecoveryCode().text }).count == 200)
    }

    /// A slip is caught before it is tried: any one character, or two neighbours swapped.
    @Test func everySingleSlipIsCaught() {
        let letters = Array(RecoveryCode().text)
        for index in letters.indices {
            for other in RecoveryCode.letters where other != letters[index] {
                var slip = letters
                slip[index] = other
                #expect(RecoveryCode(typed: String(slip)) == nil)
            }
            if index + 1 < letters.count, letters[index] != letters[index + 1] {
                var swapped = letters
                swapped.swapAt(index, index + 1)
                #expect(RecoveryCode(typed: String(swapped)) == nil)
            }
        }
    }
}
