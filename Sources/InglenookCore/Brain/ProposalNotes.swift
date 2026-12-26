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
        case 1: "The brain proposed a skill that couldn't be kept: it was too long, has the name of one you have, or Settings, Skills is full"
        default: "The brain proposed \(count) skills that couldn't be kept: too long, named like ones you have, or Settings, Skills is full"
        }
    }

    /// For an action a skill proposed that it wasn't approved with.
    public static func notInSkill(_ action: ProposedAction, skill: String) -> String {
        let what = ToolDescriptor.descriptor(action.tool)?.summary ?? "That action"
        return "\(what): the skill \(ProposalSentence.clean(skill)) wasn't approved to do that"
    }
}
