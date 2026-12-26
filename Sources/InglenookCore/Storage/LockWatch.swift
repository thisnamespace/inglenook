import Foundation

/// Tells work that waits whether Inglenook locked while it waited. Locking empties the vault in
/// memory, and unlocking loads it again, so anything worked out before a lock must not be written
/// after it: the widget's file would be written from an empty vault, and a value read before the
/// lock would overwrite a change made since. Work takes a `mark` before its first wait, and checks
/// `stillOpen(since:unlocked:)` after every wait before it reads or writes the vault.
public struct LockWatch: Sendable {
    public struct Mark: Sendable, Equatable {
        let locks: Int
    }

    private var locks = 0

    public init() {}

    /// Where things stand now, to check against after a wait.
    public var mark: Mark { Mark(locks: locks) }

    /// Called each time Inglenook locks.
    public mutating func locked() {
        locks += 1
    }

    /// True only while unlocked and not locked at any moment since `mark`: a lock then an unlock
    /// during the wait still counts as locked.
    public func stillOpen(since mark: Mark, unlocked: Bool) -> Bool {
        unlocked && mark.locks == locks
    }
}
