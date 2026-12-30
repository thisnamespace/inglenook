import Foundation

/// What a tap on a to-do on Home does. Nothing on Home is a dead tap: what can't be done there leads to where it can.
public enum HomeTap: Sendable, Equatable {
    case tick
    /// Reminders are only read, so the way to change that is shown in the card.
    case offerWriting
    /// The to-do itself, to change.
    case edit
    case openToDo

    /// The circle beside it.
    public static func circle(mayWrite: Bool) -> HomeTap { mayWrite ? .tick : .offerWriting }

    /// Its words. One that is done, or that may only be read, opens the list it is on.
    public static func words(mayWrite: Bool, isDone: Bool) -> HomeTap { mayWrite && !isDone ? .edit : .openToDo }
}

extension Clash {
    /// The one a tap opens: the first of the two that can be moved, or the first where neither can.
    public func toOpen(where canChange: (FamilyEvent) -> Bool) -> FamilyEvent {
        !canChange(first) && canChange(second) ? second : first
    }
}
