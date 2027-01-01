import Foundation

/// What is keeping the screen from sleeping: the Board's Keep screen on, the Board as a screen of its own
/// on an iPad, a hands-free conversation, a Sit with me session. The screen may sleep only once none of them holds it, so
/// one ending never lets the screen sleep under another, and the Board puts its hold back each
/// time it is shown again after a tab change. Plain state; the app sets iOS's idle timer from it.
public struct AwakeHolds: Sendable, Equatable {
    public enum Holder: String, Sendable, Hashable {
        case board, docked, call, sitting, story, workout
    }

    public private(set) var holders: Set<Holder> = []

    public init() {}

    public var keepsAwake: Bool { !holders.isEmpty }

    /// The Board is up for the room to see: Calendar's Everyone with Keep screen on, or the Board as a screen of its own.
    /// Anyone passing could say yes to it.
    public var isForTheRoom: Bool { holders.contains(.board) || holders.contains(.docked) }

    public mutating func hold(_ holder: Holder) { holders.insert(holder) }

    public mutating func release(_ holder: Holder) { holders.remove(holder) }

    /// The Board's hold as it should be: on while its Keep screen on is on and it is on screen.
    public mutating func board(keepOn: Bool, onScreen: Bool) {
        if keepOn && onScreen { hold(.board) } else { release(.board) }
    }
}
