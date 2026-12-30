import Foundation

// The forms and the meal week a kept place can hold (Michael's decision, 23 Dec 2026). See
// `KeptPlace`. Each holds what was on the form as typed, so it is put back exactly as it was left,
// and nothing is read or checked until the person taps Add or Save as usual.

/// A form part-way through being filled in when Inglenook locked.
public enum KeptForm: Codable, Sendable, Equatable {
    case event(KeptEvent)
    case reminder(KeptReminder)
    case recipe(KeptRecipe)
    case book(KeptBook)
    /// Any other form (Michael's decision, 30 Dec 2026).
    case typed(KeptTyped)

    /// It can hold an amount, which with the money lock on is only ever behind that lock.
    public var isMoney: Bool {
        if case .typed(let typed) = self { return typed.kind.isMoney }
        return false
    }

    /// What Settings, Privacy, What Inglenook knows says about it.
    public var listing: String {
        switch self {
        case .event(let event):
            KeptText.line(event.existingID == nil ? "A new event" : "Changes to an event", title: event.title)
        case .reminder(let reminder):
            KeptText.line(reminder.existingID == nil ? "A new reminder" : "Changes to a reminder", title: reminder.title)
        case .recipe(let recipe):
            KeptText.line(recipe.recipeID == nil ? "A new recipe" : "Changes to a recipe", title: recipe.title)
        case .book(let book):
            KeptText.line(book.bookID == nil ? "A new book" : "Changes to a book", title: book.book.title)
        case .typed(let typed):
            typed.listing
        }
    }
}

/// The event form: adding one, or changing one from the calendar.
public struct KeptEvent: Codable, Sendable, Equatable {
    /// The calendar event being changed, as `FamilyEvent.id`: its identifier and the day of it.
    /// Nil for a new one. One kept before the day was added is refused for a repeating event,
    /// never taken as the series' first day (`OccurrenceResolver`).
    public var existingID: String?
    public var title: String
    public var location: String
    public var isAllDay: Bool
    public var start: Date
    public var end: Date
    /// The family member whose calendar it goes on.
    public var person: String?
    public var calendarID: String
    /// How it repeats, as set on the form. Nil in a form kept before the form had it, and while the
    /// form was still reading an event's own: the calendar's is then left as it is.
    public var repeats: EventRepeat?
    /// Its alerts as set on the form. Nil, as for `repeats`, leaves the calendar's.
    public var alerts: [EventAlert]?
    /// The notes as typed. Nil, as for `repeats`, leaves the calendar's.
    public var notes: String?

    public init(existingID: String?, title: String, location: String, isAllDay: Bool, start: Date, end: Date,
                person: String?, calendarID: String, repeats: EventRepeat? = nil, alerts: [EventAlert]? = nil,
                notes: String? = nil) {
        self.existingID = existingID
        self.title = title
        self.location = location
        self.isAllDay = isAllDay
        self.start = start
        self.end = end
        self.person = person
        self.calendarID = calendarID
        self.repeats = repeats
        self.alerts = alerts
        self.notes = notes
    }

    /// The form as a draft, to save. Who it is for comes from the calendar picked, not from here.
    public var draft: EventDraft {
        EventDraft(title: title, start: start, end: end, isAllDay: isAllDay, person: person, location: location,
                   repeats: repeats, alerts: alerts, notes: notes)
    }

    /// A new event is kept once it says something, so a form merely opened doesn't come back. A change to one already in the calendar is kept only once
    /// something on the form differs from the event, so an event merely opened isn't copied (rule 6).
    public func isWorthKeeping(started: KeptEvent) -> Bool {
        existingID == nil ? KeptText.saysAnything(title, location, notes ?? "") : self != started
    }
}

/// The reminder or chore form: adding one, or changing one from Reminders.
public struct KeptReminder: Codable, Sendable, Equatable {
    /// The reminder being changed. Nil for a new one.
    public var existingID: String?
    /// For a new one: whose list was offered first.
    public var person: String?
    public var title: String
    public var hasDue: Bool
    public var hasTime: Bool
    public var due: Date
    public var repeats: ReminderRepeat
    public var listID: String
    /// Who takes turns at it, for a chore shared out by the week. Nil for one that isn't.
    public var turns: ChoreTurns?

    public init(existingID: String?, person: String?, title: String, hasDue: Bool, hasTime: Bool, due: Date,
                repeats: ReminderRepeat, listID: String, turns: ChoreTurns? = nil) {
        self.turns = turns
        self.existingID = existingID
        self.person = person
        self.title = title
        self.hasDue = hasDue
        self.hasTime = hasTime
        self.due = due
        self.repeats = repeats
        self.listID = listID
    }

    /// As for an event: a new one once it has a title, and a change to one already in Reminders only once it differs.
    public func isWorthKeeping(started: KeptReminder) -> Bool {
        existingID == nil ? KeptText.saysAnything(title) : self != started
    }
}

/// The recipe form, each box as typed: amounts and lines are read again when it is saved.
public struct KeptRecipe: Codable, Sendable, Equatable {
    /// The recipe being changed. Nil for a new one.
    public var recipeID: UUID?
    public var title: String
    public var serves: Int
    public var minutes: String
    public var ingredients: String
    public var steps: String
    public var tags: String
    /// The cookery book and page it was read from. Nil for one typed, and in a form kept before there were any.
    public var book: String?

    public init(recipeID: UUID?, title: String, serves: Int, minutes: String, ingredients: String, steps: String,
                tags: String, book: String? = nil) {
        self.recipeID = recipeID
        self.title = title
        self.serves = serves
        self.minutes = minutes
        self.ingredients = ingredients
        self.steps = steps
        self.tags = tags
        self.book = book
    }
}

/// The form for one of someone's own books, as it stood: what they had typed of what they thought, above all.
public struct KeptBook: Codable, Sendable, Equatable {
    /// The one being changed. Nil for a new one.
    public var bookID: UUID?
    public var book: Book

    public init(bookID: UUID?, book: Book) {
        self.bookID = bookID
        self.book = book
    }
}

/// The meal week being planned: the week on screen, and the slot, dish and swap open in it.
public struct MealWeekPlace: Codable, Sendable, Equatable {
    /// A day in the week on screen, as the meal plan keeps days: "2027-01-04".
    public var week: String
    /// The slot open, if any.
    public var slot: KeptMealSlot?
    /// The dish being added or changed in that slot, if any.
    public var dish: KeptDish?

    public init(week: String, slot: KeptMealSlot? = nil, dish: KeptDish? = nil) {
        self.week = week
        self.slot = slot
        self.dish = dish
    }

    /// How many weeks on or back from the week holding `now` the kept week is, for the week screen's
    /// Previous and Next. Nil if the day can't be read.
    public func offset(from now: Date, calendar: Calendar) -> Int? {
        guard let day = MealDay.date(week, calendar: calendar),
              let kept = calendar.dateInterval(of: .weekOfYear, for: day)?.start,
              let this = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return nil }
        let days = calendar.dateComponents([.day], from: this, to: kept).day ?? 0
        return Int((Double(days) / 7).rounded())
    }

    /// What Settings, Privacy, What Inglenook knows says about it.
    public var listing: String {
        var line = "Meals for the week of \(KeptText.day(week))"
        if let dish {
            let title = dish.draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
            line += dish.dishID == nil ? ", adding a dish" : ", changing a dish"
            if !title.isEmpty { line += " \(KeptText.quoted(title))" }
            if dish.swap != nil { line += " and a swap" }
        } else if let slot {
            line += ", \(slot.slot.label.lowercased()) on \(KeptText.day(slot.day))"
        }
        return line
    }
}

/// One slot on one day.
public struct KeptMealSlot: Codable, Sendable, Hashable {
    public var day: String
    public var slot: MealSlot

    public init(day: String, slot: MealSlot) {
        self.day = day
        self.slot = slot
    }
}

/// The dish form: the dish as it stood on the form, with any swaps saved onto it so far.
public struct KeptDish: Codable, Sendable, Hashable {
    /// The dish on the plan being changed. Nil for a new one.
    public var dishID: UUID?
    public var draft: Dish
    /// The swap form open on top of it, if any.
    public var swap: KeptSwap?

    public init(dishID: UUID?, draft: Dish, swap: KeptSwap? = nil) {
        self.dishID = dishID
        self.draft = draft
        self.swap = swap
    }
}

/// The swap form, each box as typed.
public struct KeptSwap: Codable, Sendable, Hashable {
    /// The swap being changed. Nil for a new one.
    public var swapID: UUID?
    public var title: String
    public var eaters: [UUID]
    public var without: String
    public var with: String

    public init(swapID: UUID?, title: String, eaters: [UUID], without: String, with: String) {
        self.swapID = swapID
        self.title = title
        self.eaters = eaters
        self.without = without
        self.with = with
    }
}

/// Wording for What Inglenook knows.
enum KeptText {
    static func saysAnything(_ texts: String...) -> Bool {
        texts.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Long enough to recognise, short enough for a line.
    static let shown = 60

    static func quoted(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        let cut = line.count > shown ? String(line.prefix(shown)).trimmingCharacters(in: .whitespaces) + "\u{2026}" : line
        return "\u{201C}\(cut)\u{201D}"
    }

    static func line(_ what: String, title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? what : "\(what), \(quoted(title))"
    }

    /// "4 January", read from a meal plan day the same way wherever the device is.
    static func day(_ stamp: String) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }
}
