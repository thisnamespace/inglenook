import Foundation

/// "No, make it 6pm." When the family corrects a change still waiting for their tap, the brain
/// proposes it again with the correction, and the new card takes the old one's place rather than
/// sitting beside it. Only the changes the previous answer proposed can be replaced, and only by the
/// same kind of change: the new one still goes through `ActionValidator` and waits as any other.
public enum WaitingReplacement {
    /// The arguments that say which existing thing a change is about.
    static let targets = ["eventID", "reminderID", "checkInID", "eventIDs", "reminderIDs", "photoIDs",
                          "calendarIDs", "listIDs"]

    /// For each new proposal that replaces a waiting one, the waiting one's id, by the new one's id.
    /// - Parameters:
    ///   - waiting: the changes the previous answer proposed that still wait, in order.
    /// A change about an existing thing replaces one about the same thing. A new one replaces one
    /// with the same title, or, when the answer proposes one of its kind and one of that kind
    /// waits, that one.
    public static func pairs<ID: Hashable>(_ proposals: [ProposedAction],
                                           waiting: [(id: ID, action: ProposedAction)]) -> [UUID: ID] {
        var result: [UUID: ID] = [:]
        var taken = Set<ID>()
        func free(_ tool: String) -> [(id: ID, action: ProposedAction)] {
            waiting.filter { $0.action.tool == tool && !taken.contains($0.id) }
        }
        for proposal in proposals {
            let candidates = free(proposal.tool)
            guard !candidates.isEmpty else { continue }
            var match: ID?
            if let key = targets.first(where: { proposal.arguments[$0] != nil }) {
                match = candidates.first { same($0.action.arguments[key], proposal.arguments[key]) }?.id
            } else if let title = proposal.arguments["title"] ?? proposal.arguments["text"] ?? proposal.arguments["name"] {
                match = candidates.first {
                    same($0.action.arguments["title"] ?? $0.action.arguments["text"] ?? $0.action.arguments["name"], title)
                }?.id
            }
            if match == nil, candidates.count == 1, proposals.filter({ $0.tool == proposal.tool }).count == 1,
               targets.allSatisfy({ proposal.arguments[$0] == nil }) {
                match = candidates[0].id
            }
            if let match {
                result[proposal.id] = match
                taken.insert(match)
            }
        }
        return result
    }

    static func same(_ a: String?, _ b: String?) -> Bool {
        guard let a, let b else { return false }
        let fold = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return !fold(a).isEmpty && fold(a) == fold(b)
    }
}
