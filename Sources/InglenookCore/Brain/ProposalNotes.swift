import Foundation

/// What Ask says under an answer when a change the brain proposed goes no further. Nothing a brain
/// proposes is dropped without a word: each of these is shown as a row under the answer, after
/// "Not done:", like a refusal from `ActionValidator`.
public enum ProposalNotes {
    /// For changes that were in the answer but couldn't be read. Nil when there were none.
    public static func unread(_ count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: "The AI proposed a change Inglenook couldn't read. Ask again if you want it"
        default: "The AI proposed \(count) changes Inglenook couldn't read. Ask again if you want them"
        }
    }

    /// For skills the brain proposed that couldn't be kept to wait for approval: too long, with nothing in
    /// them, or the list of skills is full. Nil when every one was kept.
    public static func skillsNotKept(_ count: Int) -> String? {
        switch count {
        case ..<1: nil
        case 1: "The AI proposed a skill that couldn't be kept: it was too long, had no words in it, or Settings, AI, Skills is full"
        default: "The AI proposed \(count) skills that couldn't be kept: too long, with no words in them, or Settings, AI, Skills is full"
        }
    }

    /// For a skill that names an action there isn't. It could never be approved, so it isn't put on the list.
    public static let skillCantDo = "The AI proposed a skill that needs something Inglenook can't do, so it wasn't kept"
    /// For a skill whose words say one thing and its schedule another.
    public static let skillDaysDisagree = "The AI proposed a skill that didn't say clearly when it runs, so it wasn't kept. A skill can run every day, or on one day a week. Ask again with the day and time you want"

    public static func skillWaiting(_ name: String) -> String {
        "\(ProposalSentence.clean(name)) is already waiting in Settings, AI, Skills, so it wasn't added again"
    }

    public static func skillAlready(_ name: String) -> String {
        "You already have the skill \(ProposalSentence.clean(name)), so it wasn't added again"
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
    public static let note = "This answer was cut off before the end, so it may be missing something, including changes the AI was about to propose. Ask again, or ask for less at once."

    /// - Parameter words: the readable part of the answer, if any.
    public static func words(_ words: String) -> String {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != BrainReply.unreadable else { return note }
        // Marked where it stops, so a sentence cut in half reads as cut.
        let ending = trimmed.last.map { ".!?".contains($0) } == true ? "" : "\u{2026}"
        return trimmed + ending + "\n\n" + note
    }
}
