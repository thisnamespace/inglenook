import Foundation

/// "What's for tea?", "What are we having on Friday?" and "What's on the shopping list?", read and answered by
/// plain code from the family's own plan and list, with no AI and no wait. Like `DiaryQuestion`, it takes a
/// question only when it understands every word of it.
public enum MealQuestion: Hashable, Sendable {
    case meal(MealSlot, on: Date)
    case shoppingList

    private static let slots: [String: MealSlot] = [
        "tea": .dinner, "dinner": .dinner, "supper": .dinner, "lunch": .lunch, "breakfast": .breakfast
    ]
    private static let mealOpenings = [
        "what is for", "what are we having for", "what have we got for", "what are we eating for", "what is planned for", "what are we having",
        "what are we eating"
    ]
    private static let listQuestions: Set<String> = {
        var all: Set<String> = []
        for list in ["shopping list", "grocery list", "shopping", "groceries list"] {
            for opening in ["what is on the", "what is on our", "what is on my", "read me the", "read the", "read out the", "what is left on the"] {
                all.insert(opening + " " + list)
            }
        }
        return all.union(["what do we need from the shop", "what do we need from the shops", "what do i need from the shop",
                          "what do i need from the shops", "what do we need to buy", "what do i need to buy"])
    }()

    public static func read(_ text: String, now: Date, calendar: Calendar) -> MealQuestion? {
        guard text.count <= 100 else { return nil }
        let line = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "what's", with: "what is").replacingOccurrences(of: "whats ", with: "what is ")
            .split { !$0.isLetter && !$0.isNumber }.filter { $0 != "please" }.joined(separator: " ")
        if listQuestions.contains(line) { return .shoppingList }
        guard let opening = mealOpenings.filter({ line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
        var left = line.dropFirst(opening.count).split(separator: " ").map(String.init)
        let slot = left.compactMap { slots[$0] }.first
        // "What are we having on Friday?" is about the evening meal. "What's for Friday?" could be anything.
        guard slot != nil || opening == "what are we having" || opening == "what are we eating" else { return nil }
        left.removeAll { slots[$0] != nil || ["on", "for", "the", "our"].contains($0) }
        let days = AskDates.ranges(in: left.joined(separator: " "), now: now, calendar: calendar)
        let start = calendar.startOfDay(for: now)
        if left.isEmpty { return slot.map { .meal($0, on: start) } }
        // Only a day: "for tea with Gran" is more than this can answer.
        let known: Set<String> = ["today", "tonight", "tomorrow", "night", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        guard left.allSatisfy(known.contains), days.count == 1, let day = days.first, day.end > now else { return nil }
        return .meal(slot ?? .dinner, on: day.start)
    }
}

public enum MealAnswer {
    static let most = 20

    /// - Parameter names: each profile's name, for a meal where people have different dishes.
    public static func words(_ question: MealQuestion, meals: MealBook, names: [UUID: String], now: Date, calendar: Calendar) -> String {
        switch question {
        case .meal(let slot, let day):
            let when = when(slot, day, now: now, calendar: calendar)
            let dishes = meals.plan.meal(on: MealDay.stamp(day, calendar: calendar), at: slot)?.dishes ?? []
            guard !dishes.isEmpty else { return "Nothing is planned for \(slot.label.lowercased()) \(when)." }
            guard dishes.count > 1 else { return "\(dishes[0].title), for \(slot.label.lowercased()) \(when)." }
            // Who has what, once there is more than one dish: "Curry for Sam and Ella, and pasta for Percy."
            let each = dishes.map { dish in
                let who = dish.eaters.compactMap { names[$0] }
                return who.isEmpty ? dish.title : "\(dish.title) for \(list(who))"
            }
            return "For \(slot.label.lowercased()) \(when): \(list(each))."
        case .shoppingList:
            let left = meals.list.items.filter { !$0.ticked }
            guard !left.isEmpty else { return "The shopping list is empty." }
            let shown = left.prefix(most).map(\.line)
            let more = left.count > most ? " And \(left.count - most) more." : ""
            return "\(left.count == 1 ? "One thing" : "\(left.count) things") on the shopping list: \(shown.joined(separator: "; ")).\(more)"
        }
    }

    private static func when(_ slot: MealSlot, _ day: Date, now: Date, calendar: Calendar) -> String {
        let name = DiaryAnswer.dayName(day, now: now, calendar: calendar)
        switch name {
        case "today": return slot == .dinner ? "tonight" : "today"
        case "tomorrow": return name
        default: return "on " + name
        }
    }

    private static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " and " + last
    }
}
