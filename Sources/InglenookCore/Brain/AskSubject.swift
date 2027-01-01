import Foundation

// Ask about this (Michael's decision, 1 Jan 2027): a row on a thing's own page opens the conversation with a chip over the
// box that names it, so "What should I bring?" is about that and nothing else. The chip is for the person. A brain is told
// of the thing as one more item of context, cut by the same gate as every other (rule 8), and a fixed line says which one
// is meant. The words of the question are never touched. What is never offered has no kind here: health, food photos,
// anything with an amount, gifts, firsts, stories, the house, clothes, check-ins, profiles and saved emails.

/// The one thing the chip over the box names.
public struct AskSubject: Sendable, Hashable {
    public enum Kind: String, Sendable, CaseIterable, Hashable {
        case event, reminder, recipe, meal, fact, shopping, collectionItem, aim

        /// No AI has ever been shown these, so at most Apple's own on this device is told, and only of the one tapped.
        public var staysHere: Bool {
            switch self {
            case .shopping, .collectionItem, .aim: true
            case .event, .reminder, .recipe, .meal, .fact: false
            }
        }

        public var symbol: String {
            switch self {
            case .event: "calendar"
            case .reminder: "checklist"
            case .recipe, .meal: "fork.knife"
            case .fact: "lightbulb"
            case .shopping: "cart"
            case .collectionItem: "square.grid.2x2"
            case .aim: "flag"
            }
        }
    }

    /// How much of it a brain would be told.
    public enum Standing: String, Sendable, CaseIterable, Hashable {
        case all, titleOnly
        /// Apple's AI on this device may be told, and this brain may not.
        case hereOnly
        /// Its source is off, or at Nothing for this brain.
        case hidden
    }

    /// Whether a shopping item, a thing in a collection or a family aim offers the row. Only Apple's AI on the
    /// device is ever told of one (Michael's decision, 1 Jan 2027).
    public static let offersWhatStaysHere = true

    public static let longestLabel = 60
    static let recipeID = "this-recipe", mealID = "this-meal"

    public let kind: Kind
    /// What the chip says. On the screen only: never in the question, the prompt, the vault or a log.
    public let label: String
    public private(set) var item: ContextItem
    /// The calendars or the list it is in, to see again whether they are Only me.
    let collections: Set<String>
    public let start: Date?

    /// Only Apple's AI on this device may be told of it: its kind, or because it is Only me. A turn about one isn't told to
    /// another brain later, or kept with the conversation.
    public var hereOnly: Bool { kind.staysHere || item.onlyMe }

    private init(_ kind: Kind, label: String, item: ContextItem, collections: Set<String> = [], start: Date? = nil) {
        self.kind = kind
        self.label = Self.cut(label, to: Self.longestLabel)
        self.item = item
        self.collections = collections
        self.start = start
    }

    /// Whether a page offers the row at all.
    public static func isOffered(_ kind: Kind, isChild: Bool) -> Bool {
        if kind.staysHere, !offersWhatStaysHere { return false }
        return !isChild || [.event, .reminder, .recipe].contains(kind)
    }

    // MARK: From a thing

    public static func event(_ event: FamilyEvent, onlyMe: OnlyMe, sharedWithOthers: Set<String>, now: Date, calendar: Calendar) -> AskSubject {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: event.start)).day ?? 0
        let day = days == 0 ? "today" : ProposedDate.format(event.start, (1...6).contains(days) ? "EEEE" : "EEE d MMM", calendar)
        let when = ", " + day + (event.isAllDay ? "" : ProposedDate.format(event.start, " HH:mm", calendar))
        // A long title gives way, so when it is always shows.
        let subject = AskSubject(.event, label: cut(event.title, to: longestLabel - when.count) + when, item: event.contextItem(calendar: calendar),
                                 collections: Set(event.inCalendars.map(\.calendarID)), start: event.start)
        return subject.marked(onlyMe, sharedWithOthers)
    }

    public static func reminder(_ reminder: FamilyReminder, onlyMe: OnlyMe, sharedWithOthers: Set<String>, calendar: Calendar) -> AskSubject {
        let when = reminder.due.map { due in
            "due " + ProposedDate.format(due, reminder.dueHasTime ? "EEE d MMM HH:mm" : "EEE d MMM", calendar) + (reminder.dueHasTime ? "" : ", any time")
        }
        let detail = [reminder.listTitle.isEmpty ? nil : "list: " + reminder.listTitle, reminder.person.map { "for " + $0 }].compactMap { $0 }.joined(separator: "; ")
        let item = ContextItem(id: reminder.id, source: .reminders, title: reminder.title, when: when, detail: detail.isEmpty ? nil : detail)
        return AskSubject(.reminder, label: reminder.title, item: item, collections: [reminder.listID]).marked(onlyMe, sharedWithOthers)
    }

    public static func recipe(_ recipe: Recipe) -> AskSubject {
        AskSubject(.recipe, label: recipe.title, item: MealBrief.item(for: recipe, id: recipeID, level: .full))
    }

    public static func meal(_ dish: Dish, at slot: MealSlot, on day: String, book: MealBook, profiles: ProfileBook, calendar: Calendar) -> AskSubject {
        let weekday = MealDay.date(day, calendar: calendar).map { ", " + ProposedDate.format($0, "EEEE", calendar) } ?? ""
        let fromBooks = Set(book.recipes.filter { $0.source == .book }.map(\.id))
        return AskSubject(.meal, label: cut(MealText.oneLine(dish.title), to: longestLabel - weekday.count) + weekday,
                          item: MealBrief.item(for: dish, at: slot, on: day, id: mealID, profiles: profiles, fromBooks: fromBooks))
    }

    public static func fact(_ fact: MemoryItem, onlyMe: OnlyMe) -> AskSubject {
        AskSubject(.fact, label: fact.text, item: fact.contextItem).marked(onlyMe, [])
    }

    /// What it is and how much, never a shop or a price. The list can hold what someone else added to a shared one.
    public static func shopping(_ item: GroceryItem) -> AskSubject {
        AskSubject(.shopping, label: item.name, item: ContextItem(id: "this-shopping", source: .meals, title: "On the shopping list: " + item.line, fromOthers: true))
    }

    /// Its name, its number and its collection. Never a price, whether it is bought, or whose it is.
    public static func collectionItem(_ item: CollectionItem, in collection: ItemCollection) -> AskSubject {
        let detail = [item.code.map { "number " + $0.value }, "collection: " + collection.name].compactMap { $0 }.joined(separator: "; ")
        return AskSubject(.collectionItem, label: item.name, item: ContextItem(id: "this-thing", source: .memory, title: item.name, detail: detail))
    }

    /// What it is, the one total and its last day. Never who is taking part, or who has or hasn't.
    public static func aim(_ aim: FamilyAim) -> AskSubject {
        AskSubject(.aim, label: aim.title, item: ContextItem(id: "this-aim", source: .memory, title: "Family aim: " + aim.title, when: "by " + aim.ends,
                                                          detail: "done \(aim.days.count) of \(aim.times) times, all together"))
    }

    /// With what is Only me and what others write into looked at as they stand now, since the chip can outlast a change to either.
    public func marked(_ onlyMe: OnlyMe, _ sharedWithOthers: Set<String>) -> AskSubject {
        var subject = self
        if !collections.isEmpty {
            subject.item.onlyMe = collections.allSatisfy(onlyMe.calendars.contains)
            if !collections.isDisjoint(with: sharedWithOthers) { subject.item.fromOthers = true }
        }
        if kind == .fact { subject.item.onlyMe = onlyMe.isMarked(.fact, item.id) }
        return subject
    }

    // MARK: What a brain is told

    /// Worked out by the gate that cuts what is sent, so the words on the screen can't say something else.
    public func standing(for brain: BrainKind, policy: AccessPolicy) -> Standing {
        if kind.staysHere { return brain == .onDevice ? .all : .hereOnly }
        guard let shown = ContextGate.filter([item], policy: policy, brain: brain).first else {
            return item.onlyMe && !ContextGate.filter([item], policy: policy, brain: .onDevice).isEmpty ? .hereOnly : .hidden
        }
        return shown == item ? .all : .titleOnly
    }

    /// Everything read for the question as this brain may see it, with this first. Nil when the brain may not be told of it,
    /// and then nothing is asked.
    public func shown(among read: [ContextItem], policy: AccessPolicy, brain: BrainKind) -> [ContextItem]? {
        if kind.staysHere {
            guard brain == .onDevice else { return nil }
            return [item] + ContextGate.filter(read, policy: policy, brain: brain)
        }
        // The one just read, if it was. What holds it back here holds it back there too.
        var mine = read.first { $0.id == item.id && $0.source == item.source } ?? item
        mine.onlyMe = mine.onlyMe || item.onlyMe
        mine.fromOthers = mine.fromOthers || item.fromOthers
        let all = [mine] + read.filter { !($0.id == item.id && $0.source == item.source) }
        let visible = ContextGate.filter(all, policy: policy, brain: brain)
        return visible.first?.id == item.id && visible.first?.source == item.source ? visible : nil
    }

    /// Goes with the question, and says which item is meant by its id alone. Its day may be outside those read.
    public static func note(id: String) -> String {
        "The person is asking about the item with id \(PromptBuilder.oneLine(id)) in the context, whatever its day. When they say this or it, they mean that item."
    }

    public var note: String { Self.note(id: item.id) }

    // MARK: Whether a question is about it

    private static let points = #"(?i)\b(?:this|it|its|that|them|here|there)\b"#
    /// "Is there anything on?" and "What time is it?" point at nothing.
    private static let pointsNowhere = #"(?i)\b(?:(?:is|are|was|were|will|has|have|isn't|aren't) there|there(?:'s|’s| is| are| was| were| will)|what(?:'s|’s| is) the time|what time is it|(?:is|will|does) it (?:be |going to |going to be )?(?:rain|snow|raining|snowing|sunny|cold|warm|hot|windy|dry))\b"#

    /// The first question after the chip goes on always is. A later one is when it says "it" or "this", and names nothing else.
    /// - Parameter others: the titles of other things in sight, such as the week's events.
    public func isMeant(by question: String, isFirst: Bool, others: [String] = []) -> Bool {
        if isFirst { return true }
        let pointing = question.replacingOccurrences(of: Self.pointsNowhere, with: " ", options: .regularExpression)
        guard pointing.range(of: Self.points, options: .regularExpression) != nil else { return false }
        let said = Self.plain(question), own = Self.plain(item.title)
        return !others.contains { other in
            let name = Self.plain(other)
            return name.count > 5 && !own.contains(name) && said.contains(name)
        }
    }

    /// Words alone, with a space each side, so a name is only found whole.
    private static func plain(_ text: String) -> String {
        " " + text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
    }

    static func cut(_ text: String, to limit: Int) -> String {
        let line = PromptBuilder.oneLine(text).trimmingCharacters(in: .whitespaces)
        guard line.count > limit else { return line }
        return line.prefix(max(limit - 1, 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}

/// What the chip and the answers about it say.
public enum AskSubjectWords {
    public static let row = "Ask about this"
    public static let takeOff = "Don't ask about this"
    public static let change = "Change what it sees"
    public static let askHere = "Ask Apple's AI instead"
    /// Nothing on this device could be asked.
    public static let needsApple = "This can only be asked on a phone with Apple's AI."

    /// "Claude", without the company, as the sentence is short.
    static func name(_ brain: BrainKind) -> String {
        switch brain {
        case .claude: "Claude"
        case .openAI: "ChatGPT"
        case .gemini: "Gemini"
        case .onDevice: "Apple's AI on this device"
        case .privateCloud: "Apple's larger AI"
        case .ollama: "Ollama"
        }
    }

    /// "your calendar", for what an AI can't see.
    static func source(_ kind: AskSubject.Kind) -> String {
        switch kind {
        case .event: "your calendar"
        case .reminder: "your reminders"
        case .recipe, .meal, .shopping: "your meals"
        case .fact: "what Inglenook remembers"
        case .collectionItem: "your collections"
        case .aim: "your family aims"
        }
    }

    /// Under the chip, before anything is asked.
    public static func line(_ subject: AskSubject, _ standing: AskSubject.Standing, brain: BrainKind, hasApple: Bool) -> String {
        switch standing {
        case .all: return name(brain) + " will see all of it"
        case .titleOnly: return name(brain) + " will see " + titleOnly(subject.kind)
        case .hereOnly: return hasApple ? "Only Apple's AI on this device can be asked about this" : needsApple
        case .hidden: return "\(name(brain)) can't see \(source(subject.kind))."
        }
    }

    private static func titleOnly(_ kind: AskSubject.Kind) -> String {
        switch kind {
        case .event: "its title and time, not its notes"
        case .reminder: "its title and when it's due, not its list"
        case .recipe: "its name, not its ingredients"
        case .meal, .fact, .shopping, .collectionItem, .aim: "its title and nothing else"
        }
    }

    /// The answer when nothing was sent.
    public static func notTold(_ kind: AskSubject.Kind, brain: BrainKind) -> String {
        "I haven't told \(name(brain)) what this is, because it can't see \(source(kind))."
    }
}

/// The brain may not be told of the thing asked about, found just before it would have gone.
public struct AskSubjectHeldBack: LocalizedError, Sendable {
    public init() {}
    public var errorDescription: String? { "What you asked about can't be shown to this AI, so nothing was sent." }
}
