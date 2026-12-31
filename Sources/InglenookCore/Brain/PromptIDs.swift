import Foundation

/// Short names for the long ids in a prompt to Apple's on-device model. A calendar event's id is about 90 characters,
/// which a small model reads with every event and writes again to name one. It is shown the same prompt with "ref1" where
/// that id stood, and the real ids go back into everything it wrote before anything else reads it.
///
/// Only for an answer in words, which can propose nothing. There a short name can only choose which row shows under the
/// answer. Where a change may be proposed nothing is given a short name: the model reads the real ids, and its answer
/// comes back exactly as it wrote it.
public struct PromptIDs: Sendable {
    /// An id shorter than this, such as "P1" or "family", costs a model little and stays as it is.
    static let longEnough = 30

    /// The real ids that have a short name, by that name. Empty where the model is shown the real ones.
    private let ids: [String: String]
    /// The same pairs, longest id first, so one id inside another is swapped whole.
    private let longestFirst: [(id: String, name: String)]
    /// Everything the model is told, in small letters.
    private let told: String

    /// - Parameters:
    ///   - prompt: everything the model is about to be told. A short name that is already in it isn't used, so one in
    ///     the answer is always ours.
    ///   - wordsOnly: whether the model is asked for words and nothing else. When false, no id has a short name.
    public init(_ items: [ContextItem], in prompt: String, wordsOnly: Bool) {
        let told = wordsOnly ? prompt.lowercased() : ""
        var ids: [String: String] = [:]
        if wordsOnly {
            var done = Set<String>(), next = 1
            for item in items where item.id.count >= Self.longEnough && prompt.contains(item.id) && done.insert(item.id).inserted {
                while told.contains("ref\(next)") { next += 1 }
                ids["ref\(next)"] = item.id
                next += 1
            }
        }
        self.told = told
        self.ids = ids
        longestFirst = ids.map { (id: $0.value, name: $0.key) }.sorted { $0.id.count > $1.id.count }
    }

    /// The prompt with each long id as its short name, wherever it stands: beside its item, or in the question.
    public func shortening(_ prompt: String) -> String {
        longestFirst.reduce(prompt) { $0.replacingOccurrences(of: $1.id, with: $1.name) }
    }

    /// What the model wrote, with every short name as the id it stands for. One it was never given stands for nothing,
    /// so it is left out.
    public func restoring(_ text: String) -> String {
        guard !ids.isEmpty else { return text }
        var out = "", word = ""
        for character in text {
            if Self.isInWord(character) {
                word.append(character)
            } else {
                out += real(word)
                word = ""
                out.append(character)
            }
        }
        return out + real(word)
    }

    /// The whole answer: its words, the items it names, and every part of what it proposes. An answer in words proposes
    /// nothing, and if one ever did, no short name would be left in it.
    public func restoring(_ reply: BrainReply) -> BrainReply {
        guard !ids.isEmpty else { return reply }
        var out = reply
        out.reply = restoring(reply.reply)
        out.mentions = reply.mentions.filter { !namesOneNeverGiven($0) }.map { restoring($0) }
        out.memories = reply.memories.map { restoring($0) }
        out.actions = reply.actions.map { action in
            var action = action
            action.arguments = action.arguments.mapValues { restoring($0) }
            return action
        }
        out.skills = reply.skills.map { skill in
            var skill = skill
            skill.name = restoring(skill.name)
            skill.instruction = restoring(skill.instruction)
            skill.tools = skill.tools.map { restoring($0) }
            return skill
        }
        return out
    }

    private static func isInWord(_ character: Character) -> Bool { character.isLetter || character.isNumber }

    private func real(_ word: String) -> String {
        ids[word.lowercased()] ?? (isNeverGiven(word) ? "" : word)
    }

    private func namesOneNeverGiven(_ mention: String) -> Bool {
        mention.split { !Self.isInWord($0) }.contains { isNeverGiven(String($0)) }
    }

    /// "ref12" where the model was given two. One that was in what it was told is somebody's own word, and stays.
    private func isNeverGiven(_ word: String) -> Bool {
        let name = word.lowercased()
        guard name.hasPrefix("ref"), name.count > 3, name.dropFirst(3).allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
        return ids[name] == nil && !told.contains(name)
    }
}
