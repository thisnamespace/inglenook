import Foundation
import InglenookCore
import LocalAuthentication

/// The money lock (Michael, 27 Dec 2026): what bills cost, behind a PIN or password of its own. The
/// rules are `MoneyLock`, `MoneyStore` and `LockedStore` in InglenookCore. Opening Inglenook never opens it, and it
/// closes when Inglenook is left, when it locks, and `MoneyLock.staysOpen` after it was opened.
extension AppModel {
    /// Money while it is open, in memory only.
    struct OpenMoney {
        let key: Data
        var store: MoneyStore
    }

    enum MoneyProblem: LocalizedError {
        case wait(String), wrong(String), missing, notOpen

        var errorDescription: String? {
            switch self {
            case .wait(let words), .wrong(let words): words
            case .missing: "The locked file isn't on this device, so there is nothing to open. Turn the lock off to start again: the prices in it are gone."
            case .notOpen: "Money is locked. Unlock it first."
            }
        }
    }

    var moneyLockIsOn: Bool { vault.moneyLock != nil }
    /// On, and not open now: no amount shows anywhere.
    var moneyIsLocked: Bool { moneyLockIsOn && moneyOpen == nil }

    /// Inglenook's notes on bills and renewals, as every screen reads them. With money locked, no note has
    /// an amount. Write one with `keepBillNote`, never straight to the vault.
    var billNotes: [String: DueExtras] {
        guard moneyLockIsOn else { return vault.due }
        return moneyOpen?.store.showing(vault.due) ?? MoneyStore.hiding(vault.due)
    }

    /// Writes a note, its amounts to the locked store while that is open. While it is locked, the price
    /// of a bill just added waits in the vault, out of sight, until money is next opened.
    func keepBillNote(_ note: DueExtras, for key: String, replacing old: String? = nil) throws {
        var kept = note
        if var open = moneyOpen {
            kept = open.store.take(note)
            try saveMoney(open)
            moneyOpen = open
        } else if moneyLockIsOn, note.price == nil, let waiting = vault.due[key] ?? old.flatMap({ vault.due[$0] }) {
            // Its price was still waiting to move in, and no screen could show it: it goes on waiting.
            kept.price = waiting.price
            kept.was = waiting.was
        }
        update { vault in
            if let old { vault.due[old] = nil }
            vault.due[key] = kept
        }
    }

    // MARK: Opening

    /// What Face ID is called on this device, where it is on for money. Nil when it is off or there is none.
    var moneyBiometrics: String? { vault.moneyLock?.biometrics == true ? Self.biometricsName : nil }

    /// "Face ID", "Touch ID" or nil. Asks nothing of the person.
    static var biometricsName: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        switch context.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return nil
        }
    }

    /// Under the field: how long to wait after wrong tries, or that the PIN has stopped.
    var moneyWait: String? {
        guard let lock = vault.moneyLock else { return nil }
        guard let attempts = try? moneyAttempts() else { return "This device's Keychain can't be read just now, so a try can't be counted. Try again in a moment." }
        return attempts.words(lock.lock.kind, biometrics: moneyBiometrics, now: Date())
    }

    /// Opens it with the PIN or password. The try is counted and saved before it is made.
    func openMoney(with secret: String) async throws {
        guard let lock = vault.moneyLock else { return }
        var attempts = try moneyAttempts()
        guard attempts.begin(now: Date()) else { throw MoneyProblem.wait(moneyWait ?? "Wait a moment, then try again.") }
        try saveMoneyAttempts(attempts)
        guard let device = try moneyDeviceSecret() else { throw LockedStoreError.badKey }
        let mark = openMark
        do {
            // Slow on purpose, so off the main thread.
            let key = try await Task.detached(priority: .userInitiated) { try lock.lock.key(secret: secret, deviceSecret: device) }.value
            guard stillOpen(mark) else { return }
            try finishOpeningMoney(key)
        } catch LockedStoreError.cannotOpen {
            throw MoneyProblem.wrong(moneyWait ?? "That didn't open it.")
        }
    }

    /// Opens it with Face ID or Touch ID. False when the PIN is needed instead.
    func openMoneyWithBiometrics() async throws -> Bool {
        guard vault.moneyLock?.biometrics == true, !isUITest else { return false }
        let mark = openMark
        guard let key = try await moneyKeychain.keyAfterBiometrics(reason: "Unlock money in Inglenook") else { return false }
        guard stillOpen(mark) else { return false }
        try finishOpeningMoney(key)
        return true
    }

    /// Opens it with the recovery code. A new PIN and a new code should follow (`changeMoneySecret`).
    func openMoney(with code: RecoveryCode) throws {
        guard let lock = vault.moneyLock else { return }
        do {
            try finishOpeningMoney(try lock.recovery.key(code: code))
        } catch LockedStoreError.cannotOpen {
            throw MoneyProblem.wrong("That code didn't open it. If you've made a newer one, use that.")
        }
    }

    private func finishOpeningMoney(_ key: Data) throws {
        guard let sealed = try loadMoneyFile() else { throw MoneyProblem.missing }
        var open = OpenMoney(key: key, store: try LockedStoreFile.open(MoneyStore.self, from: sealed, store: .money, key: key))
        let before = open.store
        let notes = open.store.absorb(vault.due)
        // The locked file first: until it is written, a price that waited stays in the vault.
        if open.store != before { try saveMoney(open) }
        moneyOpen = open
        if notes != vault.due { update { $0.due = notes } }
        try? saveMoneyAttempts(StoreAttempts())
        moneyCloses?.cancel()
        moneyCloses = Task { [weak self] in
            try? await Task.sleep(for: .seconds(MoneyLock.staysOpen))
            guard !Task.isCancelled else { return }
            self?.closeMoney()
        }
    }

    /// Locks it now. Its key and every amount leave memory.
    func closeMoney() {
        moneyCloses?.cancel()
        moneyCloses = nil
        moneyOpen = nil
    }

    // MARK: Setting it up and changing it

    /// Digits anyone who knows the family would try first.
    var moneyDigitsToAvoid: [String] { vault.profiles.people.compactMap { $0.birthYear.map(String.init) } }

    /// Puts the prices behind a PIN or password. Gives back the recovery code, to show once.
    func lockMoney(_ kind: StoreSecret.Kind, secret: String, biometrics: Bool) async throws -> RecoveryCode {
        guard !moneyLockIsOn else { throw MoneyProblem.notOpen }
        let device = try makeMoneyDeviceSecret()
        let key = StoreLock.newKey(), code = RecoveryCode(), mark = openMark
        let lock = try await Task.detached(priority: .userInitiated) {
            let lock = try StoreLock(key, store: .money, kind: kind, secret: secret, deviceSecret: device)
            // Opened once before anything moves behind it.
            guard try lock.key(secret: secret, deviceSecret: device) == key else { throw LockedStoreError.badKey }
            return lock
        }.value
        let recovery = try StoreRecovery(key, store: .money, code: code)
        guard stillOpen(mark), !moneyLockIsOn else { throw LockedMeanwhile() }
        try saveMoneyAttempts(StoreAttempts())
        if biometrics, !isUITest { try moneyKeychain.allowBiometrics(key: key) }
        // An empty store, then the lock: the prices move in as it opens, file first.
        try saveMoney(OpenMoney(key: key, store: MoneyStore()))
        update { $0.moneyLock = MoneyLock(lock: lock, recovery: recovery, biometrics: biometrics) }
        do {
            try finishOpeningMoney(key)
        } catch {
            update { $0.moneyLock = nil }
            throw error
        }
        saveNow()
        return code
    }

    /// A new PIN or password, and a new recovery code: the old ones then open nothing.
    func changeMoneySecret(_ kind: StoreSecret.Kind, secret: String) async throws -> RecoveryCode {
        guard let open = moneyOpen, let before = vault.moneyLock else { throw MoneyProblem.notOpen }
        let device = try makeMoneyDeviceSecret(), key = open.key, code = RecoveryCode(), mark = openMark
        let lock = try await Task.detached(priority: .userInitiated) {
            try StoreLock(key, store: .money, kind: kind, secret: secret, deviceSecret: device)
        }.value
        let recovery = try StoreRecovery(key, store: .money, code: code)
        guard stillOpen(mark), vault.moneyLock != nil else { throw LockedMeanwhile() }
        update { $0.moneyLock = MoneyLock(lock: lock, recovery: recovery, biometrics: before.biometrics) }
        try? saveMoneyAttempts(StoreAttempts())
        saveNow()
        return code
    }

    func setMoneyBiometrics(_ on: Bool) throws {
        guard let open = moneyOpen else { throw MoneyProblem.notOpen }
        if !isUITest {
            if on { try moneyKeychain.allowBiometrics(key: open.key) } else { try moneyKeychain.stopBiometrics() }
        }
        update { $0.moneyLock?.biometrics = on }
    }

    /// Turns the lock off: the prices go back into the vault, saved there before the locked file goes.
    func unlockMoneyForGood() throws {
        guard let open = moneyOpen else { throw MoneyProblem.notOpen }
        let notes = open.store.showing(vault.due).mapValues { note in
            var note = note
            note.amountsID = nil
            return note
        }
        update {
            $0.due = notes
            $0.moneyLock = nil
        }
        saveNow()
        // Not saved: the locked file stays, and so does the lock on disk.
        guard saveProblem == nil else { return }
        eraseMoney()
    }

    /// Turns the lock off when its file or its keys are gone, or all three ways in are: the prices are lost,
    /// and everything else about each bill stays.
    func giveUpLockedMoney() {
        update { vault in
            vault.moneyLock = nil
            vault.due = MoneyStore.hiding(vault.due).mapValues { note in
                var note = note
                note.amountsID = nil
                return note
            }
        }
        saveNow()
        eraseMoney()
    }

    /// The locked file, this device's half of its key, and what is open.
    func eraseMoney() {
        closeMoney()
        if isUITest { return testMoney = TestMoney() }
        try? LockedStoreDisk(store: .money).erase()
        try? moneyKeychain.deleteAll()
    }

    // MARK: The file and the Keychain

    /// A UI test runs with a throwaway vault, so its money is in memory too.
    struct TestMoney {
        var file: Data?
        var device: Data?
        var attempts = StoreAttempts()
    }

    private var moneyKeychain: StoreKeychain { StoreKeychain(store: .money) }

    private func saveMoney(_ open: OpenMoney) throws {
        let sealed = try LockedStoreFile.seal(open.store, store: .money, key: open.key)
        if isUITest { testMoney.file = sealed } else { try LockedStoreDisk(store: .money).save(sealed) }
    }

    private func loadMoneyFile() throws -> Data? {
        isUITest ? testMoney.file : try LockedStoreDisk(store: .money).load()
    }

    private func moneyAttempts() throws -> StoreAttempts {
        isUITest ? testMoney.attempts : try moneyKeychain.attempts()
    }

    private func saveMoneyAttempts(_ attempts: StoreAttempts) throws {
        if isUITest { testMoney.attempts = attempts } else { try moneyKeychain.save(attempts) }
    }

    private func moneyDeviceSecret() throws -> Data? {
        isUITest ? testMoney.device : try moneyKeychain.deviceSecret()
    }

    private func makeMoneyDeviceSecret() throws -> Data {
        guard isUITest else { return try moneyKeychain.makeDeviceSecret() }
        let secret = testMoney.device ?? StoreLock.newKey()
        testMoney.device = secret
        return secret
    }
}
