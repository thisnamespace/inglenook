import Foundation

/// What the conversation shows for an instruction Inglenook wrote around someone's words (Michael, 30 Dec
/// 2026). The brain needs the whole of it: the action to propose, what goes in which part, what to leave
/// out. The person typed a few words, or tapped a button, so the thread, its title, Past conversations and
/// anything read aloud show those words, or one short line for a button. A question that isn't one of
/// these comes back as it was, so a turn kept before this was added still opens, and reads properly.
public enum ShownAsk {
    /// What each of `AskToBuild`'s instructions opens with.
    private static let builds = ["Build ", "Write a recipe from this: ", "Plan our meals from ", "Add to ", "Add someone to our family profiles",
                                 "Set up chores", "Add our bills and renewals", "Suggest one aim for our family"]
    /// The actions they ask for. A question without one is a person's own, whatever it opens with.
    private static let tools = [CollectionBuild.tool, MealProposal.recipeTool, MealProposal.planTool, BuildTools.person,
                                BuildTools.chore, BuildTools.bill, AimBuild.tool]

    public static func short(_ question: String) -> String {
        built(question) ?? fixed(question) ?? sorted(question) ?? brokenDown(question) ?? other(question) ?? question
    }

    /// The words typed under Ask AI to build it: what is between "from this:" and "Propose".
    private static func built(_ question: String) -> String? {
        guard builds.contains(where: { question.hasPrefix($0) }), tools.contains(where: { question.contains($0) }),
              let start = question.range(of: " from this: "),
              let end = question.range(of: ". Propose ", range: start.upperBound..<question.endIndex) else { return nil }
        let words = question[start.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : SearchShield.capitalisedFirst(words)
    }

    /// Fix, on a collection's own page.
    private static func fixed(_ question: String) -> String? {
        guard question.contains(CollectionBuild.tool) else { return nil }
        if let found = CollectionReading.groups(#"^Fill in (.+?)'s collection called (.+?), which is empty\. Propose one "#, question) {
            return "Fill in \(found[0])'s \(found[1])"
        }
        if let found = CollectionReading.groups(#"^Put right and complete (.+?)'s collection called (.+?)\. Propose one "#, question) {
            return "Fix \(found[0])'s \(found[1]) and add the rest"
        }
        return nil
    }

    /// Sort into tasks: everything typed, which follows the instruction after a gap.
    private static func sorted(_ question: String) -> String? {
        guard question.hasPrefix("Here is everything on my mind. Sort it into separate tasks. "),
              let gap = question.range(of: "\n\n") else { return nil }
        let words = question[gap.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        return words.isEmpty ? nil : words
    }

    private static func brokenDown(_ question: String) -> String? {
        guard question.hasPrefix("Break this to-do down into small steps, "), question.hasSuffix("\""),
              let start = question.range(of: "The to-do is: \"") else { return nil }
        let title = question[start.upperBound...].dropLast()
        return title.isEmpty ? nil : "Break down \u{201C}\(title)\u{201D}"
    }

    /// Asked with a button and no words of the person's own.
    private static func other(_ question: String) -> String? {
        if question.hasPrefix("Suggest a dinner for each day from "), question.contains(MealProposal.planTool) {
            return "Suggest dinners for the days with none planned"
        }
        if question.hasPrefix("Look at check-in "), question.contains(CheckInChange.tool) {
            return "Suggest a change to when this check-in asks"
        }
        return nil
    }
}
