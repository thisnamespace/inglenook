import Foundation

// Money behind a lock of its own (Michael, 27 Dec 2026). With it on, what each bill and subscription
// costs is taken out of the vault and kept in a locked store (`LockedStore.swift`), which opening
// Inglenook doesn't open. The bill's title and date are in Apple's Reminders, and its kind, notice and
// who it is for stay in the vault, so Today, the widget and nudges go on working while it is locked.

/// The lock, kept in the vault. It opens nothing by itself: see `StoreLock` and `StoreRecovery`.
public struct MoneyLock: Codable, Sendable, Hashable {
    public var lock: StoreLock
    public var recovery: StoreRecovery
    /// Face ID or Touch ID opens it too.
    public var biometrics: Bool
    /// "I can't open it": the lock is out of use and its file is still there, sealed as it was, to bring
    /// back or delete for good. Optional, so a lock made before this opens.
    public var setAside: Bool?
    /// The person said the recovery code is somewhere safe. Optional, so a lock made before this opens. It is
    /// shown once, so until then Money lock says so and offers a new one.
    public var codeKept: Bool?
    /// Saving payments as they are spent (`SpentPayment`): the public half of a key whose private half is in the
    /// locked file, the payments that came while money was locked, sealed to it, and how many were lost.
    public var paymentsKey: Data?
    var paymentsWaiting: [Data]?
    var paymentsMissed: Int?

    public init(lock: StoreLock, recovery: StoreRecovery, biometrics: Bool) {
        self.lock = lock
        self.recovery = recovery
        self.biometrics = biometrics
    }

    /// When a money form part-way through was sealed in the store as money locked. The form itself is only in there
    /// (`MoneyStore.form`). Nil means there is none to put back, whatever the store still holds.
    public var formKeptAt: Date?

    public var hasKeptCode: Bool { codeKept == true }

    /// How long it stays open after it was opened. It also locks as soon as Inglenook is left.
    public static let staysOpen: TimeInterval = 5 * 60
}

/// What is in the store: each bill's price now and before, by the bill note's `amountsID`.
public struct MoneyStore: Codable, Sendable, Hashable {
    public struct Amounts: Codable, Sendable, Hashable {
        public var price: Price?
        public var was: Price?
    }

    public private(set) var bills: [UUID: Amounts] = [:]
    /// The monthly totals and budgets. Optional, so a store made before them opens.
    public var months: MoneyMonths?
    /// Every payment on the statements kept (`PaymentBook`). Nowhere but here: turning the lock off deletes them.
    public var payments: PaymentBook?
    /// Opens the payments that wait in the vault while money is locked. Made when saving them is first switched on.
    var paymentsKey: Data?
    /// The picture the person chose for a place (`PlaceLooks`). Here since it names where they spend.
    public var looks: PlaceLooks?
    /// A bill or budgets part-way through being filled in as money locked, with its amounts, put back once when
    /// money is next opened (Michael's decision, 30 Dec 2026).
    public var form: KeptTyped?
    /// The rules its months were last added up by (`PayeeRules.version`).
    var rules: Int?
    /// When each amount no bill has was first seen to be, so it goes a month later.
    private var unusedSince: [UUID: Date]?

    /// How long an amount outlives its bill's note, which Undo, a restored copy or another device can
    /// bring back (Fable's review, 28 Dec 2026).
    public static let keepsUnused: TimeInterval = 30 * 24 * 60 * 60

    public init() {}

    /// Puts a note's amounts in the store and gives back the note without them, to keep in the vault.
    /// Called with every note written while the store is open. No price clears what was there.
    public mutating func take(_ note: DueExtras) -> DueExtras {
        var bare = note
        bare.price = nil
        bare.was = nil
        if note.price == nil, note.was == nil {
            if let id = note.amountsID { bills[id] = nil }
            bare.amountsID = nil
        } else {
            let id = note.amountsID ?? UUID()
            bills[id] = Amounts(price: note.price, was: note.was)
            bare.amountsID = id
        }
        return bare
    }

    /// As the store opens: takes in any price still in the vault, from before the lock, from an
    /// encrypted copy or from a bill added while it was locked, then drops the amounts of bills that
    /// went `keepsUnused` ago. A note with no price keeps what the store has for it.
    /// - Returns: the notes for the vault, with no amount in any of them.
    public mutating func absorb(_ notes: [String: DueExtras], now: Date = Date()) -> [String: DueExtras] {
        let bare = notes.mapValues { $0.price == nil && $0.was == nil ? $0 : take($0) }
        let used = Set(bare.values.compactMap(\.amountsID))
        var unused: [UUID: Date] = [:]
        for id in bills.keys where !used.contains(id) {
            // A clock put back starts the month again rather than ending it.
            let first = min(unusedSince?[id] ?? now, now)
            if now.timeIntervalSince(first) >= Self.keepsUnused { bills[id] = nil } else { unused[id] = first }
        }
        unusedSince = unused.isEmpty ? nil : unused
        return bare
    }

    /// The same for monthly totals and budgets still in the vault: from before the lock, from an encrypted
    /// copy, or kept while the lock was set aside. The vault's are cleared once the store is saved.
    public mutating func absorb(_ waiting: MoneyMonths) {
        guard !waiting.isEmpty else { return }
        var all = months ?? .empty
        all.merge(waiting)
        months = all
    }

    /// The notes with their amounts put back, to show while the store is open.
    public func showing(_ notes: [String: DueExtras]) -> [String: DueExtras] {
        notes.mapValues { note in
            guard let id = note.amountsID, let amounts = bills[id] else { return note }
            var full = note
            full.price = amounts.price
            full.was = amounts.was
            return full
        }
    }

    /// The notes to show while it is locked: no amount in any, even one still waiting to move in.
    public static func hiding(_ notes: [String: DueExtras]) -> [String: DueExtras] {
        notes.mapValues { note in
            var bare = note
            bare.price = nil
            bare.was = nil
            return bare
        }
    }
}
