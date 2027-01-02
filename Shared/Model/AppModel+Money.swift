import Foundation
import InglenookCore
import LocalAuthentication
import SwiftUI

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
        case wait(String), wrong(String), missing, notOpen, notSaved

        var errorDescription: String? {
            switch self {
            case .wait(let words), .wrong(let words): words
            case .missing: "The locked file isn't on this device, so there is nothing to open. In Everyday, Money, Money lock, choose I can't open it to start again."
            case .notSaved: "Inglenook couldn't save that on this device, so nothing was changed. Try again."
            case .notOpen: "Money is locked. Unlock it first."
            }
        }
    }

    var moneyLockIsOn: Bool { vault.moneyLock != nil && !moneyIsSetAside }
    /// "I can't open it": the lock is out of use, and its file waits to be brought back.
    var moneyIsSetAside: Bool { vault.moneyLock?.setAside == true }
    /// On, and not open now: no amount shows anywhere.
    var moneyIsLocked: Bool { moneyLockIsOn && moneyOpen == nil }

    /// Words that hold an amount, or say where it went, on a screen that is covered as money locks (`MoneyCovered`). Nothing stands in for them
    /// while it is locked: a list keeps the words of its rows where VoiceOver can find them, whatever is over the list.
    func moneyWords(_ words: String) -> String { moneyIsLocked ? " " : words }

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
            // Its reminder was made or read on this device.
            vault.seenHere.saw(.bill, key)
        }
    }

    // MARK: Monthly totals and budgets

    /// The totals and budgets the person keeps, as every screen reads them. Nil while money is locked. Never
    /// read `vault.moneyMonths`: with the lock on, what is there is waiting to move in.
    var moneyMonths: MoneyMonths? {
        guard moneyLockIsOn else { return vault.moneyMonths }
        return moneyOpen.map { $0.store.months ?? .empty }
    }

    /// Whether anything about months is kept, or may be behind the lock, for home's Money card. Never a figure.
    var keepsMoney: Bool { moneyLockIsOn || !vault.moneyMonths.isEmpty }

    /// Changes them where they are kept: the locked store with the money lock on, or else the vault. Changes
    /// nothing while money is locked, or when the change or the save fails.
    @discardableResult
    func changeMoneyMonths<Value>(_ change: (inout MoneyMonths) throws -> Value) throws -> Value {
        guard state == .unlocked, var kept = moneyMonths else { throw MoneyProblem.notOpen }
        let result = try change(&kept)
        if var open = moneyOpen {
            open.store.months = kept
            try saveMoney(open)
            moneyOpen = open
        } else {
            update { $0.moneyMonths = kept }
        }
        return result
    }

    // MARK: Every payment

    /// Every payment kept, while money is open. Nil with no money lock, since nothing but its file may hold them.
    var keptPayments: PaymentBook? {
        #if DEBUG
        if isUITest, MoneyMonthsSeed.withPayments { return MoneyMonthsSeed.book }
        #endif
        return moneyOpen?.store.payments
    }

    /// Changes the open store and saves it: for payments as they are spent (`AppModel+Spent.swift`). Nothing changes
    /// when the save fails.
    @discardableResult
    func changeOpenMoney<Value>(_ change: (inout MoneyStore) throws -> Value) throws -> Value {
        guard state == .unlocked, var open = moneyOpen else { throw MoneyProblem.notOpen }
        let result = try change(&open.store)
        try saveMoney(open)
        moneyOpen = open
        return result
    }

    /// Keeps statements' totals, and with the money lock on every payment too, in one save.
    func keepStatements(_ statements: [Statement], as account: String, beside others: [String], corrections: [String: MoneyCategory]) throws -> MoneyMonths.KeptMany {
        guard var open = moneyOpen else {
            return try changeMoneyMonths { try $0.keepAll(statements, as: account, beside: others, corrections: corrections) }
        }
        let done = try open.store.keepAll(statements, as: account, beside: others, corrections: corrections, bills: dueItems)
        try saveMoney(open)
        moneyOpen = open
        return done
    }

    /// Remembers what kind of place each of these is, and adds the kept months up again.
    func sortPlaces(_ places: [String: MoneyCategory], bills: [DueItem]) throws {
        guard var open = moneyOpen else {
            return try changeMoneyMonths { kept in places.forEach { kept.sort($0.key, as: $0.value) } }
        }
        open.store.sort(places, bills: bills)
        try saveMoney(open)
        moneyOpen = open
    }

    /// A month's totals, and its payments if they are kept.
    func deleteMoneyMonth(_ month: MoneyMonth) throws {
        guard var open = moneyOpen else { return try changeMoneyMonths { $0.delete(month) } }
        open.store.delete(month)
        try saveMoney(open)
        moneyOpen = open
    }

    /// Every payment, and none of the totals.
    func deleteKeptPayments() throws {
        guard var open = moneyOpen else { throw MoneyProblem.notOpen }
        open.store.payments = nil
        // They name the places.
        open.store.looks = nil
        try saveMoney(open)
        moneyOpen = open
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
        // Looked for first: without it no PIN could work, so no try is used up.
        guard let device = try moneyDeviceSecret() else { throw LockedStoreError.badKey }
        var attempts = try moneyAttempts()
        guard attempts.begin(now: Date()) else { throw MoneyProblem.wait(moneyWait ?? "Wait a moment, then try again.") }
        try saveMoneyAttempts(attempts)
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
        // Taken out as it opens: put back once, or not at all.
        let form = open.store.form
        open.store.form = nil
        let notes = open.store.absorb(vault.due)
        open.store.absorb(vault.moneyMonths)
        let waiting = vault.moneyLock
        if let waiting { open.store.takeIn(waiting) }
        // Not before the bills have been read, or one named as a subscription would lose its place.
        if remindersOn, !reminders.isEmpty { open.store.addUpWithNewRules(bills: dueItems) }
        // The locked file first: until it is written, a price that waited stays in the vault, and so does a payment.
        if open.store != before { try saveMoney(open) }
        moneyOpen = open
        if notes != vault.due || !vault.moneyMonths.isEmpty {
            update {
                $0.due = notes
                $0.moneyMonths = .empty
            }
        }
        if waiting?.hasPaymentsWaiting == true { update { $0.moneyLock?.clearPaymentsWaiting() } }
        putBackMoneyForm(form)
        try? saveMoneyAttempts(StoreAttempts())
        moneyCloses?.cancel()
        if isUITest { testMoney.openings += 1 }
        let staysOpen = moneyStaysOpen
        #if DEBUG
        let waitsForTest = moneyClosesWhenAsked
        #endif
        moneyCloses = Task { [weak self] in
            #if DEBUG
            if waitsForTest { await MoneyTestSignal.wait() } else { try? await Task.sleep(for: .seconds(staysOpen)) }
            #else
            try? await Task.sleep(for: .seconds(staysOpen))
            #endif
            guard !Task.isCancelled else { return }
            self?.closeMoney()
        }
    }

    /// "-InglenookMoneyCloses 12": the first time money opens in a UI test, it locks itself after that many seconds.
    private var moneyStaysOpen: TimeInterval {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if isUITest, testMoney.openings == 1, let flag = arguments.firstIndex(of: "-InglenookMoneyCloses"), flag + 1 < arguments.count,
           let seconds = TimeInterval(arguments[flag + 1]) { return seconds }
        #endif
        return MoneyLock.staysOpen
    }

    #if DEBUG
    /// "-InglenookMoneyCloses asked": the first time money opens in a UI test, it locks when the test says
    /// (`MoneyTestSignal`), so a slow Mac has as long as it needs to find an amount first.
    private var moneyClosesWhenAsked: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard isUITest, testMoney.openings == 1, let flag = arguments.firstIndex(of: "-InglenookMoneyCloses"), flag + 1 < arguments.count else { return false }
        return arguments[flag + 1] == "asked"
    }
    #endif

    /// Locks it now. Its key and every amount leave memory, and every screen at once: no row slides or fades away, on
    /// the screen in front or on one under a sheet (`MoneyCovering`).
    func closeMoney() {
        sealMoneyForm()
        moneyCloses?.cancel()
        moneyCloses = nil
        var atOnce = Transaction()
        atOnce.disablesAnimations = !MoneyCovering.animates(toLocked: true)
        withTransaction(atOnce) { moneyOpen = nil }
    }

    // MARK: A form part-way through

    /// As money locks with a bill or budgets half filled in: into the locked file, while its key is still here. When that
    /// can't be written, the form goes into the vault with the other places, without its amounts (`losesAmounts`).
    func sealMoneyForm() {
        guard var open = moneyOpen, vault.moneyLock != nil, let form = placeKeeper.moneyForm() else { return }
        open.store.form = form
        guard (try? saveMoney(open)) != nil else { return }
        moneyOpen = open
        placeKeeper.moneyIsSealed = true
        update { $0.moneyLock?.formKeptAt = Date() }
    }

    /// It was saved, let go or cleared, or a day has gone by. What is still in the file goes when money next opens.
    func dropKeptMoneyForm() {
        placeKeeper.moneyIsSealed = false
        guard vault.moneyLock?.formKeptAt != nil else { return }
        update { $0.moneyLock?.formKeptAt = nil }
    }

    /// Money is open again: the form opens on what was typed, unless it is still on show.
    private func putBackMoneyForm(_ form: KeptTyped?) {
        guard let sealedAt = vault.moneyLock?.formKeptAt else { return }
        dropKeptMoneyForm()
        guard let form, !placeKeeper.hasMoneyForm, !KeptPlace(savedAt: sealedAt).isExpired(now: Date()) else { return }
        Task {
            // The sheet that asked for the PIN is still going away.
            try? await Task.sleep(for: .milliseconds(700))
            guard !moneyIsLocked, state == .unlocked, reopenSheet == nil else { return }
            reopenSheet = ReopenedSheet(form: .typed(form))
        }
    }

    // MARK: Setting it up and changing it

    /// Digits anyone who knows the family would try first.
    var moneyDigitsToAvoid: [String] { vault.profiles.people.compactMap { $0.birthYear.map(String.init) } }

    /// Puts the prices behind a PIN or password. Gives back the recovery code, to show once.
    func lockMoney(_ kind: StoreSecret.Kind, secret: String, biometrics: Bool) async throws -> RecoveryCode {
        // One set aside is brought back or deleted first: a new lock would write over its file.
        guard vault.moneyLock == nil else { throw MoneyProblem.notOpen }
        let before = vault.due, monthsBefore = vault.moneyMonths
        let device = try makeMoneyDeviceSecret()
        let key = StoreLock.newKey(), code = RecoveryCode(), mark = openMark
        let lock = try await Task.detached(priority: .userInitiated) {
            let lock = try StoreLock(key, store: .money, kind: kind, secret: secret, deviceSecret: device)
            // Opened once before anything moves behind it.
            guard try lock.key(secret: secret, deviceSecret: device) == key else { throw LockedStoreError.badKey }
            return lock
        }.value
        let recovery = try StoreRecovery(key, store: .money, code: code)
        guard stillOpen(mark), vault.moneyLock == nil else { throw LockedMeanwhile() }
        try saveMoneyAttempts(StoreAttempts())
        // Off, it also clears one an earlier install left: the Keychain outlives the app.
        if !isUITest { if biometrics { try moneyKeychain.allowBiometrics(key: key) } else { try moneyKeychain.stopBiometrics() } }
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
        // Never a code for a lock that isn't on the disk: the prices go back as they were.
        guard saveProblem == nil else {
            update {
                $0.due = before
                $0.moneyMonths = monthsBefore
                $0.moneyLock = nil
            }
            closeMoney()
            throw MoneyProblem.notSaved
        }
        update { $0.deletedThings.hideAmounts() }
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
        update {
            // The rest of it stays: what opens payments saved as they were spent is in the same file.
            $0.moneyLock?.lock = lock
            $0.moneyLock?.recovery = recovery
            $0.moneyLock?.codeKept = nil
        }
        saveNow()
        // The old PIN is still the one on the disk, so no new code is shown.
        guard saveProblem == nil else {
            update { $0.moneyLock = before }
            throw MoneyProblem.notSaved
        }
        try? saveMoneyAttempts(StoreAttempts())
        return code
    }

    /// A new recovery code with the PIN or password as it is: the old code then opens nothing.
    func newMoneyRecoveryCode() throws -> RecoveryCode {
        guard let open = moneyOpen, let before = vault.moneyLock else { throw MoneyProblem.notOpen }
        let code = RecoveryCode()
        let recovery = try StoreRecovery(open.key, store: .money, code: code)
        update {
            $0.moneyLock?.recovery = recovery
            $0.moneyLock?.codeKept = nil
        }
        saveNow()
        // The old code is still the one on the disk, so no new one is shown.
        guard saveProblem == nil else {
            update { $0.moneyLock = before }
            throw MoneyProblem.notSaved
        }
        return code
    }

    /// Said on the screen that shows the code, or in Money lock.
    func setMoneyCodeKept(_ isKept: Bool) {
        guard vault.moneyLock != nil else { return }
        update { $0.moneyLock?.codeKept = isKept ? true : nil }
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
        var months = open.store.months ?? .empty
        months.merge(vault.moneyMonths)
        update {
            $0.due = notes
            $0.moneyMonths = months
            $0.moneyLock = nil
        }
        saveNow()
        // Not saved: the locked file stays, and so does the lock on disk.
        guard saveProblem == nil else { return }
        stopSavingPayments()
        eraseMoney()
    }

    /// "I can't open it": puts the lock out of use, so bills can have prices again, and deletes nothing. The
    /// file, the device's half of its key and the count of tries stay as they were. The phone's owner agrees
    /// first: whoever is holding an open Inglenook may not be them (Fable's review, 28 Dec 2026).
    func setLockedMoneyAside() async {
        guard moneyIsLocked, await ownerAgrees(to: "Put the money lock aside"), moneyIsLocked else { return }
        // Nothing could open a new payment while it is aside.
        stopSavingPayments()
        update { $0.moneyLock?.setAside = true }
        saveNow()
    }

    /// Puts it back in use, locked. A price given to a bill since is kept over the one in the file.
    func bringLockedMoneyBack() {
        guard moneyIsSetAside else { return }
        update { $0.moneyLock?.setAside = nil }
        saveNow()
    }

    /// Deletes a file set aside, once the phone's owner agrees. The only way locked prices are ever deleted
    /// without opening them, apart from erasing Inglenook. Everything else about each bill stays.
    func deleteLockedMoney() async {
        guard moneyIsSetAside, await ownerAgrees(to: "Delete the locked prices for good"), moneyIsSetAside else { return }
        update { vault in
            vault.moneyLock = nil
            vault.due = vault.due.mapValues { note in
                var note = note
                note.amountsID = nil
                return note
            }
        }
        saveNow()
        // Not saved: the lock is still on the disk, so its file stays too.
        guard saveProblem == nil else { return }
        eraseMoney()
    }

    /// Face ID, Touch ID or the passcode, for the money lock and for changing who you are (`AppModel+OwnerChange.swift`).
    /// A UI test is agreed to, unless "-InglenookOwnerSaysNo" has it refused.
    func ownerAgrees(to reason: String) async -> Bool {
        if isUITest { return !ProcessInfo.processInfo.arguments.contains("-InglenookOwnerSaysNo") }
        return await KeyVault.ownerAgrees(to: reason)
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
        /// How often money has been opened, for a test in which it locks itself once.
        var openings = 0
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

    #if DEBUG
    /// A test's money, locked with 482915 and open, with this in its file. Only in the throwaway vault (rule 7).
    func openSeededMoney(_ store: MoneyStore) throws {
        guard isUITest else { return }
        let key = StoreLock.newKey()
        let lock = try StoreLock(key, store: .money, kind: .pin, secret: "482915", deviceSecret: try makeMoneyDeviceSecret())
        let recovery = try StoreRecovery(key, store: .money, code: RecoveryCode())
        update { $0.moneyLock = MoneyLock(lock: lock, recovery: recovery, biometrics: false) }
        try saveMoney(OpenMoney(key: key, store: store))
        try finishOpeningMoney(key)
    }
    #endif
}
