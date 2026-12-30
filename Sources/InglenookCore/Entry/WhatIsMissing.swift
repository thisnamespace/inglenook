import Foundation

// Save is never turned off without a word (Michael, 30 Dec 2026). It stays on, and a tap with something
// missing says what, in these words. Nil means it can be saved.

/// What a form still needs before it can be saved, in one short sentence.
public enum WhatIsMissing {
    /// The first of these that is missing.
    public static func first(_ missing: String?...) -> String? {
        missing.compactMap { $0 }.first
    }

    /// `says`, while there is nothing but spaces in `text`.
    public static func words(_ text: String, says: String) -> String? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? says : nil
    }

    public static func name(_ text: String) -> String? { words(text, says: "Give it a name first.") }

    public static func event(_ draft: EventDraft, mayAdd: Bool) -> String? {
        first(mayAdd ? nil : "Let Inglenook add events first, at the top of the form.", draft.problems.first)
    }

    public static func reminder(_ draft: ReminderDraft, mayAdd: Bool) -> String? {
        first(mayAdd ? nil : "Let Inglenook add reminders first, at the top of the form.", draft.problems.first)
    }

    public static func recipe(title: String, ingredients: Int) -> String? {
        first(name(title), ingredients == 0 ? "Add at least one ingredient." : nil)
    }

    public static func swap(title: String, eaters: Int) -> String? {
        first(words(title, says: "Say what they have instead."), eaters == 0 ? "Choose who has the swap." : nil)
    }

    /// - Parameter question: nil for one about a reminder, which asks in the reminder's own words.
    public static func checkIn(question: String?, days: Int) -> String? {
        first(question.flatMap { words($0, says: "Type what to ask.") }, days == 0 ? "Choose at least one day." : nil)
    }

    public static func eatsElsewhere(_ entry: EatsElsewhere) -> String? {
        first(entry.weekdays.isEmpty ? "Choose at least one day." : nil, entry.slots.isEmpty ? "Choose at least one meal." : nil)
    }

    /// - Parameter bins: the two that take turns, or none.
    public static func bins(_ bins: [String], mayAdd: Bool) -> String? {
        first(mayAdd ? nil : "Let Inglenook add reminders first, in Settings, Connections.",
              bins.contains { words($0, says: "") != nil } ? "Name both bins." : nil)
    }

    public static func gift(who: String, what: String, priceIsWrong: Bool) -> String? {
        first(words(who, says: "Say who it's for."), words(what, says: "Say what they'd like."),
              priceIsWrong ? "Type an amount such as 24.99." : nil)
    }

    public static func bill(name text: String, priceIsWrong: Bool, mayAdd: Bool) -> String? {
        first(mayAdd ? nil : "Let Inglenook add reminders first, in Settings, Connections.", name(text),
              priceIsWrong ? "Type an amount such as 24.99." : nil)
    }

    public static func outing(place: String, who: Int) -> String? {
        first(words(place, says: "Say where you went."), who == 0 ? "Choose who went." : nil)
    }

    public static func size(what: String, size: String) -> String? {
        first(words(what, says: "Say what it is."), words(size, says: "Type the size on the label."))
    }

    /// - Parameter length: how many characters have been typed, once and then again.
    public static func moneySecret(length: Int, again: Int, isPIN: Bool) -> String? {
        if length < (isPIN ? 6 : 10) { return isPIN ? "Use 6 to 12 digits." : "Use at least 10 characters." }
        return again == 0 ? "Type it again in the second box." : nil
    }
}
