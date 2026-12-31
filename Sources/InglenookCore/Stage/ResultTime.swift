import Foundation

/// How long the bar at the foot of the screen says what just happened ("Deleted Bins out", with Undo) before it goes
/// by itself. What it said stands once it has gone.
public enum ResultTime {
    /// A line that only says something.
    public static let words: TimeInterval = 6
    /// Long enough to see it, think and reach Undo.
    public static let withUndo: TimeInterval = 8
    /// VoiceOver reads it out first, and Undo then has to be found.
    public static let withVoiceOver: TimeInterval = 30

    public static func lasts(hasUndo: Bool, voiceOver: Bool) -> TimeInterval {
        voiceOver ? withVoiceOver : hasUndo ? withUndo : words
    }
}

/// Counts the bar's time while it can be seen. While something is being typed it is hidden, so it never covers the
/// field, and its time waits; one hidden for long is old news and doesn't come back.
public struct ResultClock: Sendable, Equatable {
    /// How often to count.
    public static let step: TimeInterval = 0.25
    /// The longest it waits for typing to end.
    public static let mostHidden: TimeInterval = 30

    private var left: TimeInterval
    private var hidden: TimeInterval = 0

    public init(lasts: TimeInterval) { left = lasts }

    public var isOver: Bool { left <= 0 || hidden >= Self.mostHidden }

    public mutating func passes(_ seconds: TimeInterval, isHidden: Bool) {
        if isHidden { hidden += seconds } else { left -= seconds }
    }
}
