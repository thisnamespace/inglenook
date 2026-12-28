import Foundation

/// The actions "Ask AI to build it" proposes for people, chores and bills (Michael, 27 Dec 2026).
/// Collections, recipes and meals keep their own (`CollectionBuild.tool`, `MealProposal`).
public enum BuildTools {
    /// A person's profile: a new one, or more for someone already there. Always waits for a tap.
    public static let person = "profiles.build"
    /// A repeating chore, as a reminder.
    public static let chore = "chores.add"
    /// A bill or renewal, as a reminder in Bills and renewals.
    public static let bill = "bills.add"
}

/// What "Ask AI to build it" asks, from the few words typed or said on a screen. Each is a question put
/// through Ask in the user's name, and each answer is a proposal that waits for a tap.
public enum AskToBuild: Sendable, Hashable {
    /// A new collection, or, with its name, one there already and the names in it, which go with what was
    /// typed on its page (Michael, 28 Dec 2026).
    case collection(owner: String, named: String?, holding: [String] = [])
    case recipe
    case mealWeek(days: [String])
    /// Someone new in People, or, with a name, more about someone already there.
    case person(named: String?)
    /// Chores, for one person when named.
    case chores(person: String?)
    case bills

    public static let maxWords = 500

    /// The source whose grant decides (rule 4).
    public var connector: ConnectorID {
        switch self {
        case .collection, .person: .profiles
        case .recipe, .mealWeek: .meals
        case .chores, .bills: .reminders
        }
    }

    /// What goes to the brain besides what is typed, said under the field. Nil when nothing does.
    public var alsoShows: String? {
        guard case .collection(_, _, let holding) = self, !holding.isEmpty else { return nil }
        return "It is shown the names in this collection, never prices, notes or what you've bought."
    }

    public var placeholder: String {
        switch self {
        case .collection(_, nil, _): "Such as: Lego Botanical, has the orchid, wants the bonsai"
        case .collection: "Such as: fix the names and add the rest of the set"
        case .recipe: "Such as: a quick veggie chilli for four"
        case .mealWeek: "Such as: easy dinners, fish on Friday, pasta for the children"
        case .person(nil): "Such as: Pip, born May 2019, loves dinosaurs, allergic to peanuts"
        case .person: "Such as: likes swimming, doesn't eat mushrooms"
        case .chores(nil): "Such as: Sam empties the dishwasher every day, bins out on Thursdays"
        case .chores: "Such as: feeds the cat every day, tidies their room on Saturdays"
        case .bills: "Such as: car insurance renews on 3 March, MOT due in June"
        }
    }

    /// Nil when nothing was typed.
    public func prompt(_ words: String) -> String? {
        let words = String(ProfileText.oneLine(words).prefix(Self.maxWords))
        guard !words.isEmpty else { return nil }
        switch self {
        case .collection(let owner, let named, let holding):
            let which = named.map { "\(owner)'s collection called \($0)" } ?? "a collection for \(owner)"
            return "Build \(which) from this: \(words). Propose one \(CollectionBuild.tool) action with every thing on its own line. "
                + "Things I said they have go in text and things I said they want go in wants. If it is a known range or set, "
                + "put the others in that range in needs from what you know, leaving out any you aren't sure exist."
                + (CollectionBuild.shown(holding).map { names in
                    " It has these already, so don't add them again. If one is misspelt, vague or not its real name and you are sure "
                    + "which it is, put it right in fixes: the name exactly as it is here, then \(CollectionBuild.arrow), then the right name, one on each line."
                    + "\n\(names)"
                } ?? "")
        case .recipe:
            return "Write a recipe from this: \(words). Propose it as one \(MealProposal.recipeTool) action, with an amount for every "
                + "ingredient and short steps, and leave out anything the family is allergic to."
        case .mealWeek(let days):
            guard let first = days.first, let last = days.last else { return nil }
            return "Plan our meals from \(first) to \(last) from this: \(words). Propose each dish as its own \(MealProposal.planTool) action. "
                + "When some of us need something different at the same meal, propose a dish for each and name who it is for. "
                + "Use recipes from the book where they fit."
        case .person(let named):
            let who = named.map { "Add to \($0)'s profile" } ?? "Add someone to our family profiles"
            let name = named.map { "with name \($0)" } ?? "with their name"
            return "\(who) from this: \(words). Propose one \(BuildTools.person) action \(name), adult or child in stage, "
                + "and the month they were born as yyyy-MM in born if I said it. Put likes, dislikes, food such as vegetarian, "
                + "and allergies each on its own line, a word or two each. Only what I said: never guess an allergy."
        case .chores(let person):
            let whose = person.map { " for \($0)" } ?? ""
            let who = person.map { "with \($0) in person" } ?? "with who does it in person when I said"
            return "Set up chores\(whose) from this: \(words). Propose each chore as its own \(BuildTools.chore) action \(who), "
                + "how often in repeats as daily, weekly, fortnightly or monthly, the first day as yyyy-MM-dd in due if I said one, "
                + "and in stars how big a job it is, 1 to 5."
        case .bills:
            return "Add our bills and renewals from this: \(words). Propose each as its own \(BuildTools.bill) action, with kind as "
                + "bill, mot, insurance, passport, renewal, subscription or trial, the next day it is due as yyyy-MM-dd in due, "
                + "and how often it comes round in repeats as weekly, monthly, quarterly or yearly if it does. Leave out prices."
        }
    }
}
