import Foundation

/// What VoiceOver says as a conversation moves on, in Ask and in Sit with me: a question sent,
/// an answer arrived, or a turn that failed. The words are short and plain; the answer or the
/// reason itself is on screen, where VoiceOver can read it next.
public enum TurnAnnouncement {
    /// Where the last turn of a conversation stands.
    public enum Stage: Equatable, Sendable {
        case waiting, answered, failed
    }

    /// The last turn: which one it is, and where it stands.
    public struct Mark: Equatable, Sendable {
        public let id: UUID
        public let stage: Stage

        public init(id: UUID, stage: Stage) {
            self.id = id
            self.stage = stage
        }

        public init(id: UUID, answered: Bool, failed: Bool) {
            self.init(id: id, stage: answered ? .answered : failed ? .failed : .waiting)
        }
    }

    public static let sent = "Question sent"
    public static let answered = "Answer ready"
    public static let failed = "No answer. The reason is on screen."

    /// The words for the last turn changing from `before` to `after`, or nil when there is
    /// nothing new to say: no turn, the same turn where it was, or a conversation cleared.
    public static func words(from before: Mark?, to after: Mark?) -> String? {
        guard let after, after != before else { return nil }
        switch after.stage {
        case .waiting: return sent
        case .answered: return answered
        case .failed: return failed
        }
    }
}
