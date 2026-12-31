import Foundation

/// "What can you do?", answered by plain code from what is switched on here, with things to try. A brain asked it only
/// guesses, and a small one says its last answer again (31 Dec 2026).
public enum WhatICanDo {
    private static let questions: Set<String> = [
        "what can you do", "what can you do for me", "what can you do for us", "what else can you do", "what do you do", "what are you able to do", "what are you for",
        "what can i ask", "what can i ask you", "what can i say", "what can i say to you", "what can i do here", "how can you help", "how can you help me", "how can you help us",
        "how do you work", "how does this work", "what is this for", "help", "help me", "what should i ask you", "what sort of things can you do", "what kind of things can you do",
        "tell me what you can do", "show me what you can do"
    ]
    private static let around: Set<String> = ["please", "hey", "hi", "hello", "ok", "okay", "so", "inglenook", "ingle", "then", "now", "and", "exactly"]

    public static func isAsked(_ text: String) -> Bool {
        guard text.count <= 80 else { return false }
        let words = OfferAnswer.tidied(text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "what's", with: "what is"))
        return questions.contains(words.filter { !around.contains($0) }.joined(separator: " "))
    }

    /// Two or three sentences: what it does with what is on, something to try, and what is off that would help.
    public static func words(policy: AccessPolicy) -> String {
        let readsDays = policy.allows(.read, on: .calendar), readsToDos = policy.allows(.read, on: .reminders)
        var does: [String] = [], tries: [String] = []
        if readsDays {
            does.append("tell you what's on")
            tries.append("What's on tomorrow?")
        }
        if readsToDos { does.append("say what's left to do") }
        let addsDays = policy.allows(.write, on: .calendar), addsToDos = policy.allows(.write, on: .reminders)
        if addsDays || addsToDos { does.append("add \(addsDays && addsToDos ? "events and reminders" : addsDays ? "events" : "reminders")") }
        if addsDays { tries.append("Add dentist Friday at 9") } else if addsToDos { tries.append("Remind me to ring Gran tomorrow at 6") }
        does.append("help with dinners")
        does.append("keep the shopping list")
        tries.append("Add milk to the shopping list")
        if policy.allows(.read, on: .weather) { does.append("check the weather") }
        if policy.allows(.read, on: .webSearch) { does.append("search the web") }
        var line = "I can \(Recipients.list(does)). Try \(either(tries.map { "\u{201C}\($0)\u{201D}" }))."
        let off = [readsDays ? nil : "Calendars", readsToDos ? nil : "Reminders"].compactMap { $0 }
        if !off.isEmpty { line += " \(Recipients.list(off)) are off. Settings, Connections switches them on." }
        return line
    }

    private static func either(_ items: [String]) -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " or " + last
    }
}
