import CryptoKit
import Foundation
import InglenookCore

/// Payments as you spend (Michael, 26 Dec 2026). The rules are `SpentPayment` and `SpentMatch.swift` in InglenookCore.
/// A payment is only ever readable in the money lock's file: while that is closed, one that came waits in the vault
/// sealed to a key in the file.
extension AppModel {
    // MARK: The switch

    /// What has to be done before payments can be saved as they are spent.
    enum SavingPaymentsNeed { case moneyLock, capture, moneyOpen }

    var savingPaymentsNeeds: [SavingPaymentsNeed] {
        var needs: [SavingPaymentsNeed] = []
        if !moneyLockIsOn { needs.append(.moneyLock) }
        if !captureOn { needs.append(.capture) }
        if needs.isEmpty, moneyIsLocked { needs.append(.moneyOpen) }
        return needs
    }

    /// "Save payments as you spend". Off, any payment still sealed outside the vault is deleted; those in the money
    /// lock stay.
    func setSavingPayments(_ on: Bool) throws {
        if on {
            guard savingPaymentsNeeds.isEmpty else { throw MoneyProblem.notOpen }
            let key = try changeOpenMoney { $0.makePaymentsKey() }
            update { $0.moneyLock?.paymentsKey = key }
            saveNow()
            guard saveProblem == nil else { throw MoneyProblem.notSaved }
        }
        try quietInbox?.setTakesPayments(on, now: Date())
        savingPayments = on
    }

    /// With the money lock off or aside there is nowhere to keep one.
    func stopSavingPayments() {
        guard savingPayments else { return }
        try? quietInbox?.setTakesPayments(false, now: Date())
        savingPayments = false
    }

    // MARK: Taking them in

    /// As Inglenook unlocks: what the "Save a payment" action left. Into the money lock's file if it is open, and
    /// sealed again into the vault if it isn't. Each file goes only once the payment is saved.
    func takeInPayments(with key: Curve25519.KeyAgreement.PrivateKey, now: Date) {
        guard let inbox = quietInbox else { return }
        savingPayments = inbox.limits().payments
        guard savingPayments else { return }
        guard moneyLockIsOn, var lock = vault.moneyLock, lock.paymentsKey != nil else { return stopSavingPayments() }
        let found = inbox.payments(with: key, now: now), missed = inbox.missedPayments()
        guard !found.payments.isEmpty || missed > 0 else { return }
        do {
            if moneyOpen != nil {
                try changeOpenMoney { $0.takeIn(found.payments, missed: missed) }
            } else {
                try lock.wait(found.payments, missed: missed)
                update { $0.moneyLock = lock }
                saveNow()
                guard saveProblem == nil else { return }
            }
            inbox.removePayments(found.files)
            inbox.clearMissedPayments()
        } catch {
            // They stay sealed where they are, and the next unlock tries again.
        }
    }

    // MARK: What isn't on a statement yet

    /// What the month's page adds to the statements' totals. Nothing while money is locked, or with no money lock.
    var spentSoFar: SpentSoFar {
        guard moneyLockIsOn, let kept = moneyMonths else { return .nothing }
        return (keptPayments ?? .empty).soFar(kept: kept, bills: dueItems, isSaving: savingPayments)
    }

    /// Why one typed by hand wasn't added, or what to ask first.
    enum TypedPayment {
        case added(String)
        case problem(String)
        case thereAlready(String)
    }

    /// "£12 at the butcher's", typed in Months and budgets. `anyway` once the person has said it is another one.
    func addTypedPayment(_ words: String, anyway: Bool = false) -> TypedPayment {
        let read = SpentTyped.read(words, now: Date(), calendar: .current)
        guard case let .payment(one) = read else { return .problem(read.problem ?? "") }
        if !anyway, let there = keptPayments?.alreadyThere(one) { return .thereAlready(there) }
        do {
            try changeOpenMoney { $0.takeIn([one]) }
        } catch {
            return .problem(error.localizedDescription)
        }
        let what = "\(one.amountText) at \(one.placeName), \(MoneyText.day(one.day))"
        // Matched at once: a statement had it.
        guard keptPayments?.spent.contains(where: { $0.id == one.id }) == true else { return .added("\(what), is on a statement already, so it isn't counted again.") }
        return .added("Added \(what).")
    }

    /// What kind of place each is counted as, for its mark.
    func kinds(of spent: [SpentPayment]) -> [SpentPayment.ID: MoneyCategory] {
        guard let book = keptPayments, let kept = moneyMonths else { return [:] }
        let bills = dueItems
        return Dictionary(spent.compactMap { one in book.kind(of: one, kept: kept, bills: bills).map { (one.id, $0) } }) { $1 }
    }

    func changePayments(_ change: (inout PaymentBook) -> Void) throws { try changeOpenMoney { $0.changePayments(change) } }

    /// Its line on the statement takes its place.
    func isSamePayment(_ maybe: SpentMaybe) throws {
        let bills = dueItems
        try changeOpenMoney { $0.isSame(maybe, bills: bills) }
    }

    /// The payments that wait, sealed, for money to be unlocked. Deleted unread, from What Inglenook knows.
    func deletePaymentsWaiting() { update { $0.moneyLock?.clearPaymentsWaiting() } }
}
