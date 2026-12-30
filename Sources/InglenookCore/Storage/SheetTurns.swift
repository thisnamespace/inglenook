import Foundation

/// Whose sheet is in front after an unlock. A form put back as it was, and something a control or the share sheet asked
/// for, may both want to open, and two sheets at once lose one of them. The second waits until the first has gone.
public struct SheetTurns: Sendable, Equatable {
    public enum Asker: Sendable, Hashable, CaseIterable {
        /// What was part-way through when Inglenook locked.
        case kept
        /// What was asked for from outside, and any other sheet of Home's.
        case asked
    }

    /// Nil when nothing is open, or still going away.
    public private(set) var front: Asker?

    public init() {}

    /// Whether this one can open now. Otherwise it waits, and is asked about again once the front is free.
    public func mayOpen(_ asker: Asker) -> Bool { front == nil || front == asker }

    /// Takes the front, unless the other has it.
    @discardableResult
    public mutating func take(_ asker: Asker) -> Bool {
        guard mayOpen(asker) else { return false }
        front = asker
        return true
    }

    /// Its sheet has gone. One that never had the front frees nothing.
    public mutating func closed(_ asker: Asker) { if front == asker { front = nil } }
}
