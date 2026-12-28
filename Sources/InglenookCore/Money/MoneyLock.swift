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

    public init(lock: StoreLock, recovery: StoreRecovery, biometrics: Bool) {
        self.lock = lock
        self.recovery = recovery
        self.biometrics = biometrics
    }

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
    /// have gone. A note with no price keeps what the store has for it.
    /// - Returns: the notes for the vault, with no amount in any of them.
    public mutating func absorb(_ notes: [String: DueExtras]) -> [String: DueExtras] {
        let bare = notes.mapValues { $0.price == nil && $0.was == nil ? $0 : take($0) }
        let used = Set(bare.values.compactMap(\.amountsID))
        bills = bills.filter { used.contains($0.key) }
        return bare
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
