import Foundation

// Conversation first (docs/plans/conversation-first.md, steps 1 to 3): one home screen with the
// conversation and, beside it, the stage, which shows what the conversation is about. Plain code
// decides what the stage shows and draws it from what is on the device. A brain never draws the
// stage or puts words on it: an answer can only point at items it was shown, by id, or at a view
// from the fixed list below, and an id or a name that isn't there shows nothing. Held in memory
// while unlocked, never kept or sent (rules 6 and 10).

/// One thing the stage can show. Only one at a time.
public enum StageView: Hashable, Sendable {
    /// Before anything is said: today, what's due, tonight's meal and anything waiting for a tap.
    case today
    /// One day, as yyyy-MM-dd (`MealDay.stamp`).
    case day(String)
    case week
    case toDos
    case meals
    case shoppingList
    case bills
    /// A person in Settings, People and invites, by their profile's id.
    case person(UUID)
    case collection(UUID)
    /// The events, reminders and facts an answer is about, from what the brain was shown. Each is
    /// found again by id in what Inglenook has read before it is drawn.
    case mentioned([ContextItem])

    /// The fixed list a view can be named from, in the order the stage's Show menu lists them. A
    /// day, a person and a collection take a name after a colon: "day:tomorrow", "person:Sam".
    public static let names = ["today", "day", "week", "to-dos", "meals", "shopping list", "bills", "person", "collection"]
}

/// What the stage can look a name up in: the family's people and collections, and the day each
/// event Inglenook holds is on. Built from the device's own data each time it is needed.
public struct StageDirectory: Sendable, Equatable {
    public struct Person: Sendable, Equatable {
        public var id: UUID
        /// Their name first, then anything else they are called.
        public var names: [String]
        public init(id: UUID, names: [String]) {
            self.id = id
            self.names = names
        }
    }

    public struct Collection: Sendable, Equatable {
        public var id: UUID
        public var name: String
        public var owner: String
        public init(id: UUID, name: String, owner: String) {
            self.id = id
            self.name = name
            self.owner = owner
        }
    }

    public var people: [Person]
    public var collections: [Collection]
    /// Each event's day, as yyyy-MM-dd, by the event's id.
    public var eventDays: [String: String]

    public init(people: [Person] = [], collections: [Collection] = [], eventDays: [String: String] = [:]) {
        self.people = people
        self.collections = collections
        self.eventDays = eventDays
    }

    /// The person a name or one of their other names belongs to, ignoring case.
    func person(named name: String) -> Person? {
        let wanted = StageWords.words(name)
        guard !wanted.isEmpty else { return nil }
        return people.first { $0.names.contains { StageWords.words($0) == wanted } }
    }
}

/// One answer, as the stage sees it: the question, the items the answer named that Inglenook
/// found in what it showed the brain, and the changes it proposed.
public struct StageAnswer: Sendable, Equatable {
    public var question: String
    /// Already checked against what the brain was shown (`BrainReply.mentioned(in:)`).
    public var mentions: [ContextItem]
    public var proposed: [ProposedAction]
    /// A view from the fixed list, as a brain named it. Checked against the list and the
    /// directory, so a made-up one shows nothing. Brains aren't asked for one yet.
    public var named: String?

    public init(question: String, mentions: [ContextItem] = [], proposed: [ProposedAction] = [], named: String? = nil) {
        self.question = question
        self.mentions = mentions
        self.proposed = proposed
        self.named = named
    }
}

/// Works out what the stage shows for an answer. Plain code, on the device.
public enum StagePicker {
    /// The view for an answer, or nil to leave the stage as it is. In order: where a change it
    /// proposed would go, so Confirm sits next to it; a view a brain named from the fixed list; the
    /// items it named (one day's timeline when they are all events on that day); then the words of
    /// the question.
    public static func view(for answer: StageAnswer, in directory: StageDirectory, now: Date, calendar: Calendar) -> StageView? {
        for action in answer.proposed {
            if let view = view(for: action, in: directory, calendar: calendar) { return view }
        }
        if let named = answer.named, let view = view(named: named, in: directory, now: now, calendar: calendar) {
            return view
        }
        if !answer.mentions.isEmpty {
            let days = Set(answer.mentions.map { item in item.source == .calendar ? directory.eventDays[item.id] : nil })
            if days.count == 1, let only = days.first, let day = only { return .day(day) }
            return .mentioned(answer.mentions)
        }
        return view(forQuestion: answer.question, in: directory, now: now, calendar: calendar)
    }

    /// Where a proposed change would be seen, or nil for one with no place on the stage, such as a
    /// message or a fact to remember.
    public static func view(for action: ProposedAction, in directory: StageDirectory, calendar: Calendar) -> StageView? {
        let arguments = action.arguments
        switch action.tool {
        case "calendar.create":
            return day(of: arguments["start"], calendar: calendar).map(StageView.day)
        case "calendar.update":
            if let moved = day(of: arguments["start"], calendar: calendar) { return .day(moved) }
            return arguments["eventID"].flatMap { directory.eventDays[$0] }.map(StageView.day)
        case "calendar.delete", "calendar.invite":
            return arguments["eventID"].flatMap { directory.eventDays[$0] }.map(StageView.day)
        case "calendar.deleteMany":
            let first = arguments["eventIDs"]?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
            return first.flatMap { directory.eventDays[$0] }.map(StageView.day)
        case "reminders.create", "reminders.complete", "reminders.update", "reminders.deleteMany",
             "reminders.deleteLists", BuildTools.chore:
            return .toDos
        case BuildTools.bill:
            return .bills
        case MealProposal.planTool, MealProposal.recipeTool:
            return .meals
        case MealProposal.shopTool:
            return .shoppingList
        case CollectionBuild.tool:
            let name = StageWords.words(arguments["name"] ?? "")
            let owner = arguments["person"].flatMap(directory.person(named:))
            if let found = directory.collections.first(where: { collection in
                StageWords.words(collection.name) == name
                    && (owner == nil || owner?.names.contains { StageWords.words($0) == StageWords.words(collection.owner) } == true)
            }) {
                return .collection(found.id)
            }
            return owner.map { .person($0.id) }
        case "profiles.add":
            return arguments["person"].flatMap(directory.person(named:)).map { .person($0.id) }
        case BuildTools.person:
            return arguments["name"].flatMap(directory.person(named:)).map { .person($0.id) }
        default:
            return nil
        }
    }

    /// A view by its name from the fixed list: "meals", "day:tomorrow", "day:2027-01-05",
    /// "person:Sam", "collection:Lego". Nil for anything else, and for a person or collection that
    /// isn't in the directory.
    public static func view(named raw: String, in directory: StageDirectory, now: Date, calendar: Calendar) -> StageView? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let kind = StageWords.words(parts.first ?? "")
        let detail = parts.count > 1 ? parts[1] : ""
        switch kind.joined(separator: " ") {
        case "today", "dashboard", "home": return .today
        case "week", "this week", "the week": return .week
        case "to dos", "todos", "to do", "todo", "reminders", "chores": return .toDos
        case "meals", "meal", "meal plan": return .meals
        case "shopping list", "shopping", "list": return .shoppingList
        case "bills", "bills and renewals", "renewals": return .bills
        case "day":
            if let date = MealDay.date(detail, calendar: calendar) { return .day(MealDay.stamp(date, calendar: calendar)) }
            return StageDays.day(in: StageWords.words(detail), now: now, calendar: calendar).map(StageView.day)
        case "person":
            return directory.person(named: detail).map { .person($0.id) }
        case "collection":
            let wanted = StageWords.words(detail)
            return directory.collections.first { StageWords.words($0.name) == wanted }.map { .collection($0.id) }
        default:
            return nil
        }
    }

    /// The view the words of a question point at, or nil. A collection or person named, then
    /// the shopping list, meals, bills, to-dos, a day and the week.
    public static func view(forQuestion question: String, in directory: StageDirectory, now: Date, calendar: Calendar) -> StageView? {
        let words = StageWords.words(question)
        guard !words.isEmpty else { return nil }
        if let collection = directory.collections.first(where: { StageWords.contains(words, StageWords.words($0.name)) }) {
            return .collection(collection.id)
        }
        if StageWords.containsAny(words, ["shopping list", "shopping", "groceries", "to buy"]) { return .shoppingList }
        if StageWords.containsAny(words, ["dinner", "dinners", "lunch", "breakfast", "meal", "meals", "supper", "cook", "eat", "eating", "recipe", "recipes"]) {
            return .meals
        }
        if StageWords.containsAny(words, ["bill", "bills", "renewal", "renewals", "mot", "insurance", "subscription", "subscriptions", "passport"]) {
            return .bills
        }
        if StageWords.containsAny(words, ["to do", "to dos", "todo", "todos", "reminder", "reminders", "chore", "chores", "tasks"]) {
            return .toDos
        }
        if let day = StageDays.day(in: words, now: now, calendar: calendar) { return .day(day) }
        if StageWords.containsAny(words, ["week", "weekend"]) { return .week }
        if let person = directory.people.first(where: { person in
            person.names.contains { StageWords.contains(words, StageWords.words($0)) }
        }) {
            return .person(person.id)
        }
        return nil
    }

    /// The day of a date as a brain writes it in a change, as yyyy-MM-dd.
    static func day(of text: String?, calendar: Calendar) -> String? {
        ProposedDate.parse(text, timeZone: calendar.timeZone).map { MealDay.stamp($0, calendar: calendar) }
    }
}

/// What the stage shows, and why. It follows each answer, but your own tap on the stage always
/// wins over the next answer: the answer that comes after a tap leaves the stage where you put it,
/// and the one after that is followed again.
public struct StageFollower: Sendable, Equatable {
    public private(set) var showing: StageView
    /// True from a tap on the stage until the next answer.
    public private(set) var heldByTap = false

    public init(showing: StageView = .today) {
        self.showing = showing
    }

    /// You chose something on the stage.
    public mutating func tapped(_ view: StageView) {
        showing = view
        heldByTap = true
    }

    /// An answer came, pointing at a view or at nothing. Returns true when the stage moved.
    @discardableResult
    public mutating func answered(_ view: StageView?) -> Bool {
        if heldByTap {
            heldByTap = false
            return false
        }
        guard let view, view != showing else { return false }
        showing = view
        return true
    }

    /// A new conversation: back to today.
    public mutating func startAgain() {
        showing = .today
        heldByTap = false
    }
}

/// Where a change waiting for a tap sits on the stage: under the row it changes when that row is
/// on show, and otherwise at the top, so Confirm is always on the stage. Confirm itself is the
/// same as everywhere else, through `ActionValidator` (rule 4).
public enum StagePlacement {
    public enum Anchor: Hashable, Sendable {
        case event(String)
        case reminder(String)
    }

    public struct Placed: Equatable, Sendable {
        /// The changes under each row, in the order they were proposed.
        public var underRow: [Anchor: [UUID]] = [:]
        /// The changes with no row on show.
        public var onTop: [UUID] = []
    }

    /// The row a change is about, if it names one.
    public static func anchor(for action: ProposedAction) -> Anchor? {
        let arguments = action.arguments
        if let event = arguments["eventID"]?.trimmingCharacters(in: .whitespaces), !event.isEmpty,
           action.tool.hasPrefix("calendar.") {
            return .event(event)
        }
        if let reminder = arguments["reminderID"]?.trimmingCharacters(in: .whitespaces), !reminder.isEmpty,
           action.tool.hasPrefix("reminders.") {
            return .reminder(reminder)
        }
        return nil
    }

    /// Places each waiting change against the rows on show.
    public static func place(_ pending: [(id: UUID, action: ProposedAction)], rows: Set<Anchor>) -> Placed {
        var placed = Placed()
        for item in pending {
            if let anchor = anchor(for: item.action), rows.contains(anchor) {
                placed.underRow[anchor, default: []].append(item.id)
            } else {
                placed.onTop.append(item.id)
            }
        }
        return placed
    }
}

/// Words compared as lower-case runs of letters and digits, so "Sam's", "to-do" and "To do" match.
enum StageWords {
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
    }

    /// True when `phrase` appears in `words` as a whole run of words.
    static func contains(_ words: [String], _ phrase: [String]) -> Bool {
        guard !phrase.isEmpty, phrase.count <= words.count else { return false }
        for start in 0...(words.count - phrase.count) where Array(words[start..<(start + phrase.count)]) == phrase {
            return true
        }
        return false
    }

    static func containsAny(_ words: [String], _ phrases: [String]) -> Bool {
        phrases.contains { contains(words, Self.words($0)) }
    }
}

/// A day named in words: today, tomorrow, yesterday or a weekday, which is the next one from today
/// ("next Tuesday" on a Tuesday is a week on).
enum StageDays {
    static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    static func day(in words: [String], now: Date, calendar: Calendar) -> String? {
        let today = calendar.startOfDay(for: now)
        func stamp(_ offset: Int) -> String? {
            calendar.date(byAdding: .day, value: offset, to: today).map { MealDay.stamp($0, calendar: calendar) }
        }
        for (index, word) in words.enumerated() {
            switch word {
            case "today", "tonight": return stamp(0)
            case "tomorrow": return stamp(1)
            case "yesterday": return stamp(-1)
            default:
                let name = word.hasSuffix("s") && weekdays.contains(String(word.dropLast())) ? String(word.dropLast()) : word
                guard let weekday = weekdays.firstIndex(of: name) else { continue }
                let current = calendar.component(.weekday, from: today) - 1
                var offset = (weekday - current + 7) % 7
                if offset == 0, index > 0, words[index - 1] == "next" { offset = 7 }
                return stamp(offset)
            }
        }
        return nil
    }
}

/// The slim strip over the conversation on an iPhone: a day in a few words, with no titles, since it
/// has one line. "4 things on, 1 clash, 2 overdue". The stage says the rest when it is opened.
public enum StageStrip {
    public static func words(day: Date, now: Date, events: [FamilyEvent], clashes: [Clash], reminders: [FamilyReminder],
                             calendar: Calendar) -> String {
        let onDay = WeekStrip.events(events, on: day, calendar: calendar)
        var parts = [onDay.isEmpty ? "Nothing on" : onDay.count == 1 ? "1 thing on" : "\(onDay.count) things on"]
        let ids = Set(onDay.map(\.id))
        let clashing = clashes.filter { ids.contains($0.first.id) && ids.contains($0.second.id) }.count
        if clashing > 0 { parts.append(clashing == 1 ? "1 clash" : "\(clashing) clashes") }
        if calendar.isDate(day, inSameDayAs: now) {
            let overdue = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: calendar).overdueCount
            if overdue > 0 { parts.append("\(overdue) overdue") }
        }
        return parts.joined(separator: ", ")
    }
}
