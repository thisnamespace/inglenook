import Foundation

/// What Ask says under an answer when a change the brain proposed goes no further. Nothing a brain
/// proposes is dropped without a word: each of these is shown as a row under the answer, after
/// "Not done:", like a refusal from `ActionValidator`.
public enum ProposalNotes {
    /// For changes that were in the answer but couldn't be read. Nil when there were none.
    public static func unread(_ count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: "The brain proposed a change Inglenook couldn't read. Ask again if you want it"
        default: "The brain proposed \(count) changes Inglenook couldn't read. Ask again if you want them"
        }
    }

    /// For skills the brain proposed that couldn't be kept to wait for approval: too long, named
    /// like one already approved, or the list of skills is full. Nil when every one was kept.
    public static func skillsNotKept(_ count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: "The brain proposed a skill that couldn't be kept: it was too long, has the name of one you have, or Settings, AI, Skills is full"
        default: "The brain proposed \(count) skills that couldn't be kept: too long, named like ones you have, or Settings, AI, Skills is full"
        }
    }

    /// For an action a skill proposed that it wasn't approved with.
    public static func notInSkill(_ action: ProposedAction, skill: String) -> String {
        let what = ToolDescriptor.descriptor(action.tool)?.summary ?? "That action"
        return "\(what): the skill \(ProposalSentence.clean(skill)) wasn't approved to do that"
    }
}

/// What Ask shows for an answer the brain ran out of room for (`BrainRequest.wasCutOff`): what
/// there was of it, then that it was cut off, so half an answer is never shown as a whole one, and
/// the changes it didn't get to are not lost without a word.
public enum CutOffReply {
    public static let note = "This answer was cut off before the end, so it may be missing something, including changes the brain was about to propose. Ask again, or ask for less at once."

    /// - Parameter words: the readable part of the answer, if any.
    public static func words(_ words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != BrainReply.unreadable else { return note }
        // Marked where it stops, so a sentence cut in half reads as cut.
        let ending = trimmed.last.map { ".!?".contains($0) } == true ? "" : "\u{2026}"
        return trimmed + ending + "\n\n" + note
    }
}
