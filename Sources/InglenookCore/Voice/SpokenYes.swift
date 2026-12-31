import Foundation

// "Add dentist Friday at 9", then "yes" (Michael's decision, 30 Dec 2026). When the person asks in their own words
// for an event, a reminder or shopping to be added or changed, Inglenook says back exactly what it will do and asks.
// A yes, typed or said, is then as good as the tap, and it is done with Undo. The card stays under the question, so
// the tap is always there too.
//
// This decides when a yes is enough, by plain code from what the app can see. No brain is asked, and nothing one
// writes is read here but the change itself, which goes through `ActionValidator` when it is asked about and again
// at the yes. Everything else in rule 4 waits for the tap, whatever is said.

public enum SpokenYes {
    /// How long the question stands. After that a yes could be for anything, and only the tap is left.
    public static let goodFor: TimeInterval = 2 * 60
    /// The most changes read out at once.
    public static let mostAtOnce = 5
    /// The only changes a yes makes. No delete, bill, chore, person, message or anything at home.
    public static let tools: Set<String> = ["calendar.create", "calendar.update", "reminders.create", "reminders.update", MealProposal.shopTool]
    static let updates: Set<String> = ["calendar.update", "reminders.update"]

    /// One change waiting, with what the app has just read about where it goes.
    public struct Change: Sendable, Equatable {
        public var action: ProposedAction
        public var proposer: Proposer
        /// The calendar or the list it goes in, by name. Nil for shopping, or when it isn't known.
        public var place: String?
        /// The event or reminder being changed, as it is called now. Nil for a new one.
        public var title: String?
        /// That calendar or list is marked as shared outside the family.
        public var isSharedOutside: Bool
        /// Someone is invited to the event, so they may be told.
        public var hasGuests: Bool
        /// The event came from someone else, such as an invitation.
        public var isFromOthers: Bool
        /// It is one of a series, so which ones to change is a choice on the card.
        public var repeats: Bool
        /// How many calendars it is in: with more than one, which to change is a choice on the card.
        public var copies: Int

        public init(action: ProposedAction, proposer: Proposer, place: String? = nil, title: String? = nil, isSharedOutside: Bool = false,
                    hasGuests: Bool = false, isFromOthers: Bool = false, repeats: Bool = false, copies: Int = 1) {
            self.action = action
            self.proposer = proposer
            self.place = place
            self.title = title
            self.isSharedOutside = isSharedOutside
            self.hasGuests = hasGuests
            self.isFromOthers = isFromOthers
            self.repeats = repeats
            self.copies = copies
        }
    }

    /// Where the question is asked and answered.
    public struct Room: Sendable, Equatable {
        public var isUnlocked: Bool
        /// The Board is up for the room, by itself or as Calendar's Everyone with Keep screen on, or a sitter has the
        /// phone: anyone could say yes.
        public var isShared: Bool
        /// The person this device belongs to is a child.
        public var isChilds: Bool
        /// What it adds would stay after a private chat has gone, so that takes a tap.
        public var isPrivateChat: Bool
        /// Every change waiting for a tap, whatever put it there.
        public var waiting: Int

        public init(isUnlocked: Bool, isShared: Bool = false, isChilds: Bool = false, isPrivateChat: Bool = false, waiting: Int) {
            self.isUnlocked = isUnlocked
            self.isShared = isShared
            self.isChilds = isChilds
            self.isPrivateChat = isPrivateChat
            self.waiting = waiting
        }
    }

    public enum Standing: Sendable, Equatable {
        /// A yes does it, once this has been said.
        case word(OfferKind, question: String)
        /// Only the tap does, and why, in words to say.
        case tap(String)
    }

    /// Whether a yes is enough for these, all together, here and now. Asked as the question is put, and again at the
    /// yes, when anything may have changed.
    public static func standing(_ changes: [Change], in room: Room, policy: AccessPolicy, now: Date = Date(), calendar: Calendar = .current) -> Standing {
        guard room.isUnlocked else { return .tap(tap("Inglenook is locked")) }
        if room.isChilds { return .tap(tap(childsDevice)) }
        if room.isShared { return .tap(tap("Anyone in the room could have said that")) }
        if room.isPrivateChat { return .tap(tap("That stays when this private chat has gone")) }
        guard !changes.isEmpty else { return .tap(tap(OfferKind.change.why)) }
        for change in changes {
            if let reason = why(change) { return .tap(tap(reason)) }
            // Off, read only or Never: the tap wouldn't do it either, so its reason is said by itself.
            if case .denied(let reason) = ActionValidator.decide(change.action, policy: policy, from: change.proposer) { return .tap(reason + ".") }
        }
        guard room.waiting == changes.count else { return .tap(tap("Something else is waiting as well")) }
        guard changes.count <= mostAtOnce, let question = self.question(for: changes, now: now, calendar: calendar) else {
            return .tap(tap("That's more than I can read out"))
        }
        return .word(changes.allSatisfy { updates.contains($0.action.tool) } ? .changeAsked : .addAsked, question: question)
    }

    /// "Add milk to the shopping list" goes straight on, unless other people would see it there or a child asked: then a
    /// card waits, and this says why. Nil when it goes straight on.
    public static func whyShoppingWaits(isSharedOutside: Bool, isChilds: Bool) -> String? {
        if isChilds { return tap(childsDevice) }
        return isSharedOutside ? tap(sharedOutside) : nil
    }

    private static let childsDevice = "This is a child's device"
    private static let sharedOutside = "That's shared with people outside the family"

    /// Why one change needs the tap, or nil when a yes is enough.
    static func why(_ change: Change) -> String? {
        let action = change.action
        let kind = OfferKind.of(action, from: change.proposer)
        guard kind == .change else { return kind.why }
        // A skill's changes wait, as a Mac app's do.
        guard change.proposer == .onDeviceBrain || change.proposer == .cloudBrain, tools.contains(action.tool) else { return OfferKind.change.why }
        if change.isFromOthers { return OfferKind.othersWords.why }
        if change.hasGuests { return "Other people are invited to that" }
        if change.isSharedOutside { return sharedOutside }
        if action.tool != MealProposal.shopTool, action.arguments.values.contains(where: NeverOutside.hasAmount) { return OfferKind.money.why }
        let asksRepeat = [EventRepeat.argument, EventRepeat.untilArgument].contains { !(action.arguments[$0] ?? "").isEmpty }
        if change.repeats || change.copies > 1 || (asksRepeat && updates.contains(action.tool)) { return "There's more than one way to do that" }
        return nil
    }

    /// "That deletes something, so it needs your tap. The button is on the screen."
    public static func tap(_ why: String) -> String { why + ", so it needs your tap. The button is on the screen." }

    /// Whether the question still stands. One from the future, after the clock was put back, doesn't.
    public static func isFresh(asked: Date, now: Date) -> Bool { (0...goodFor).contains(now.timeIntervalSince(asked)) }

    public static let tooLate = tap("That was a while ago")
    public static let elsewhere = tap("I asked that on another screen")
    public static let notHeard = tap("You may not have heard all of that")
    public static let movedOn = tap("We've talked about something else since")
    public static let changed = tap("Something has changed since I read it out")
    public static let left = "OK, I've left it out."

    // MARK: Saying it back

    /// "I'll add Dentist on Friday 8 January from 09:00 to 10:00, in Family. Shall I?" Everything that will be
    /// written, or nil when that can't be said in full.
    /// - Parameter sayingPlace: false for the copy a brain may be told of later: a calendar's name isn't its to know.
    public static func question(for changes: [Change], sayingPlace: Bool = true, now: Date, calendar: Calendar) -> String? {
        let clauses = changes.compactMap { clause($0, sayingPlace: sayingPlace, now: now, calendar: calendar) }
        guard !clauses.isEmpty, clauses.count == changes.count else { return nil }
        guard clauses.count > 1 else { return "I'll \(clauses[0]). Shall I?" }
        let each = clauses.map { $0.prefix(1).uppercased() + $0.dropFirst() + "." }
        return "That's \(clauses.count) changes. \(each.joined(separator: " ")) Shall I?"
    }

    static func clause(_ change: Change, sayingPlace: Bool = true, now: Date, calendar: Calendar) -> String? {
        let a = change.action.arguments
        // Shopping has no calendar or list to name. Anything else that can't say where it goes isn't said in full.
        let place = change.place.flatMap(whole)
        if change.action.tool != MealProposal.shopTool, place == nil { return nil }
        let into = sayingPlace ? place.map { ", in \($0)" } ?? "" : ""
        switch change.action.tool {
        case "calendar.create":
            guard let title = whole(a["title"]), let when = span(a["start"], a["end"], now: now, calendar: calendar) else { return nil }
            var who = ""
            if let person = a["person"], !person.isEmpty {
                guard let person = whole(person) else { return nil }
                who = ", for \(person)"
            }
            guard case .success(let wanted) = EventRepeat.proposed(a, start: ProposedDate.parse(a["start"], timeZone: calendar.timeZone), updating: false, calendar: calendar)
            else { return nil }
            let repeats = wanted.flatMap { $0.repeats ? ", repeating \($0.sentence(calendar: calendar))" : nil } ?? ""
            return "add \(title) \(when)\(who)\(into)\(repeats)"
        case "reminders.create":
            guard let title = whole(a["title"]) else { return nil }
            var due = ""
            if let text = a["due"], !text.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let when = moment(text, now: now, calendar: calendar) else { return nil }
                due = ", for \(when)"
            }
            return "add a reminder, \(title)\(due)\(into)"
        case "calendar.update", "reminders.update":
            guard let title = change.title.flatMap(whole) else { return nil }
            var parts: [String] = []
            if let new = a["title"], !new.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let new = whole(new) else { return nil }
                parts.append("the name to \(new)")
            }
            for (key, words) in [("start", "the start to"), ("end", "the end to"), ("due", "when it's due to")] {
                guard let text = a[key], !text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                guard let when = moment(text, now: now, calendar: calendar) else { return nil }
                parts.append("\(words) \(when)")
            }
            return parts.isEmpty ? nil : "change \(title)\(into): \(Recipients.list(parts))"
        case MealProposal.shopTool:
            guard let names = try? MealProposal.shopping(from: a), names.count < MealProposal.maxShoppingItems else { return nil }
            let said = names.compactMap(whole)
            return said.count == names.count ? "add \(Recipients.list(said)) to the shopping list" : nil
        default:
            return nil
        }
    }

    /// A title as it will be written, or nil when it is too long to say whole or has more than one line.
    private static func whole(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty, ProposalSentence.clean(text) == text else { return nil }
        return text
    }

    /// "Friday 8 January at 09:00", or the day alone for a date with no time. The year only when it isn't soon.
    private static func moment(_ text: String, now: Date, calendar: Calendar) -> String? {
        guard let date = ProposedDate.parse(text, timeZone: calendar.timeZone) else { return nil }
        return day(date, now: now, calendar: calendar) + (ProposedDate.isDayOnly(text) ? "" : " at " + ProposedDate.format(date, "HH:mm", calendar))
    }

    private static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let isSoon = abs(date.timeIntervalSince(now)) < 300 * 24 * 60 * 60
        return ProposedDate.format(date, isSoon ? "EEEE d MMMM" : "EEEE d MMMM yyyy", calendar)
    }

    /// "on Friday 8 January from 09:00 to 10:00", as `ProposedDate.span` reads it for the card.
    private static func span(_ start: String?, _ end: String?, now: Date, calendar: Calendar) -> String? {
        guard let first = ProposedDate.parse(start, timeZone: calendar.timeZone) else { return nil }
        var last = ProposedDate.parse(end, timeZone: calendar.timeZone)
        // An end that can't be read is not guessed.
        if last == nil, !(end ?? "").trimmingCharacters(in: .whitespaces).isEmpty { return nil }
        let from = day(first, now: now, calendar: calendar)
        if ProposedDate.isDayOnly(start) {
            if let last, last > first, !calendar.isDate(last, inSameDayAs: first) { return "from \(from) to \(day(last, now: now, calendar: calendar)), all day" }
            return "on \(from), all day"
        }
        if let given = last, given <= first { last = nil }
        let finish = last ?? first.addingTimeInterval(3600)
        let time = ProposedDate.format(finish, "HH:mm", calendar)
        let to = calendar.isDate(finish, inSameDayAs: first) ? time : "\(day(finish, now: now, calendar: calendar)) at \(time)"
        return "on \(from) from \(ProposedDate.format(first, "HH:mm", calendar)) to \(to)"
    }

    // MARK: Whether it was asked for

    private static let verbs: Set<String> = [
        "add", "put", "book", "schedule", "remind", "create", "make", "move", "change", "rename", "reschedule", "shift", "bring", "push", "set", "pencil", "pop",
        "stick", "note", "get", "swap"
    ]
    /// What a clause may begin after: "What's on Friday, and add dentist at 9".
    private static let joins: Set<String> = ["and", "then", "also", "please", "you", "ok", "okay", "now", "just", "no", "yes", "so", "can", "could", "inglenook", "ingle", "to", "lets"]
    private static let asking: Set<String> = [
        "what", "whats", "when", "whens", "where", "wheres", "who", "whos", "why", "which", "how", "is", "are", "am", "do", "does", "did", "was", "were", "should", "shall",
        "have", "has", "had", "any", "tell", "show", "read", "find"
    ]
    private static let small: Set<String> = ["the", "and", "for", "with", "from", "that", "this", "have", "our", "your", "add", "new", "event", "reminder"]

    /// Whether the person asked for these changes, in what they just said: a word such as "add" or "move" where an
    /// instruction has one, or the change's own title in something that is no question. A change a brain thought of by
    /// itself, under a question about something else, waits for the tap.
    /// - Parameter correcting: said to a change that had just been read back, such as "make it ten".
    public static func wasAskedFor(_ actions: [ProposedAction], in said: String, correcting: Bool = false) -> Bool {
        let words = OfferAnswer.tidied(said)
        guard !actions.isEmpty, !words.isEmpty else { return false }
        if startsWithNever(words) { return false }
        if asksForSomething(words) { return true }
        guard !isQuestion(words), !said.contains("?") else { return false }
        if correcting { return true }
        let own = Set(words)
        return actions.allSatisfy { action in
            let title = OfferAnswer.tidied(action.arguments["title"] ?? action.arguments["text"] ?? "")
            return title.contains { $0.count > 2 && !small.contains($0) && own.contains($0) }
        }
    }

    /// "Don't add", "never mind the dentist": not "Don't forget the dentist".
    private static func startsWithNever(_ words: [String]) -> Bool {
        if words.first == "do", words.dropFirst().first == "not" { return words.dropFirst(2).first != "forget" }
        return ["never", "cancel", "delete", "remove"].contains(words[0])
    }

    /// Whether a typed line asks something, for the button under it where there is no AI: "Has the school emailed?" is
    /// asked, and "Swimming Tuesday 5pm for Ella" is something to add.
    public static func readsAsQuestion(_ said: String) -> Bool {
        let words = OfferAnswer.tidied(said)
        return !words.isEmpty && (said.contains("?") || isQuestion(words))
    }

    private static func isQuestion(_ words: [String]) -> Bool {
        let rest = words.drop { ["ok", "okay", "so", "and", "hey", "hi", "inglenook", "ingle", "please"].contains($0) }
        guard let first = rest.first else { return false }
        if ["can", "could", "will", "would"].contains(first) { return rest.dropFirst().first != "you" || rest.contains { ["tell", "show", "find"].contains($0) } }
        return asking.contains(first) && !(first == "do" && rest.dropFirst().first == "not")
    }

    private static func asksForSomething(_ words: [String]) -> Bool {
        let isQuestion = isQuestion(words)
        return words.indices.contains { index in
            guard verbs.contains(words[index]) else { return false }
            guard index > 0 else { return true }
            // "What do I need to add?" asks for nothing to be added.
            return joins.contains(words[index - 1]) && !(isQuestion && words[index - 1] == "to")
        }
    }

    /// Whether what was said is an instruction and nothing more, so that what is said back is the whole answer.
    public static func isOnlyAsking(_ said: String) -> Bool {
        let words = OfferAnswer.tidied(said)
        let asks = words.contains { ["what", "whats", "when", "whens", "who", "whos", "where", "which", "how", "why"].contains($0) }
        return !words.isEmpty && !asks && !isQuestion(words)
    }

    /// The same for an instruction to add or change something, whose answer isn't read out as a brain writes it.
    public static func asksForChange(_ said: String) -> Bool { isOnlyAsking(said) && asksForSomething(OfferAnswer.tidied(said)) }

    /// The answer, ending with the question. Where only the change was asked for, that is all of it: a brain's "Adding
    /// it now" is never said above "Shall I?". Where something else was asked too, its answer stays, without any
    /// question of its own at the end, so the last one asked is the one a yes is for.
    public static func reply(_ brain: String, to said: String, then question: String) -> String {
        guard !isOnlyAsking(said) else { return question }
        var words = brain.trimmingCharacters(in: .whitespacesAndNewlines)
        while words.hasSuffix("?") {
            guard let end = words.dropLast().lastIndex(where: { ".!?\n".contains($0) }) else { return question }
            words = String(words[...end]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return words.isEmpty ? question : words + "\n\n" + question
    }
}

extension Vault {
    /// The shopping list is kept in step with a list marked as shared with people outside the family.
    public var shoppingIsSharedOutside: Bool {
        meals.outsideLists.contains { $0.access != .off && sharedWithOthers.contains($0.listID) }
    }
}

/// "Undo" and "No, take it off", said straight after something was added or changed. Plain words, and all of them.
public enum UndoWords {
    public static let done = "OK, that's undone."
    /// To a plain "no", which could be about anything once it is done.
    public static let how = "That's done already. Say undo, and I'll take it back."
    /// Said after it is done to someone who is listening, not looking.
    public static let hint = "Say undo to take it back."

    private static let phrases: Set<String> = [
        "undo", "undo it", "undo that", "undo them", "undo those", "undo that one", "undo it all", "take it off", "take that off", "take them off", "take those off",
        "take it off again", "take it out", "take that out", "take them out", "take it back", "take that back", "take them back", "take it back off", "put it back",
        "put that back", "put them back", "put it back as it was", "put it back how it was", "change it back", "move it back"
    ]
    private static let openings: Set<String> = ["no", "nope", "oh", "um", "er", "erm", "wait", "sorry", "actually", "please", "well", "just"]

    public static func asks(_ said: String) -> Bool { phrases.contains(plain(said)) }

    /// "No" and nothing else.
    public static func isPlainNo(_ said: String) -> Bool {
        let words = OfferAnswer.tidied(said)
        return !words.isEmpty && words.contains { ["no", "nope", "nah"].contains($0) } && plain(said).isEmpty
    }

    private static func plain(_ said: String) -> String {
        guard said.count <= 60 else { return "too long" }
        var words = Array(OfferAnswer.tidied(said).drop { openings.contains($0) || $0 == "nah" })
        while let last = words.last, last == "please" || OfferAnswer.politeness.contains(last) { words.removeLast() }
        return words.joined(separator: " ")
    }
}

/// Which screens with a way to talk are up, so a yes counts only on the one the question was asked on.
public struct TalkPlaces: Sendable, Equatable {
    public enum Place: Sendable, Hashable {
        /// Home: its day or its conversation, which show the same thing.
        case home
        /// Another screen's own bar, each by its own.
        case screen(UUID)
        /// A sheet over everything.
        case sheet(UUID)
        /// The conversation, in a sheet over another screen.
        case over
    }

    private var up: [Place: Int] = [:]

    public init() {}

    public mutating func came(_ place: Place) { up[place, default: 0] += 1 }

    public mutating func went(_ place: Place) {
        let left = (up[place] ?? 0) - 1
        up[place] = left > 0 ? left : nil
    }

    /// The one in front, or nil when there is none, or no telling which.
    public var inFront: Place? {
        let sheets = up.keys.filter { place in
            if case .sheet = place { return true }
            return false
        }
        // The conversation's own sheet is one of them. Another over it hides the question.
        if up[.over] != nil { return sheets.count <= 1 ? .over : nil }
        if !sheets.isEmpty { return sheets.count == 1 ? sheets[0] : nil }
        let screens = up.keys.filter { place in
            if case .screen = place { return true }
            return false
        }
        if !screens.isEmpty { return screens.count == 1 ? screens[0] : nil }
        return up[.home] == nil ? nil : .home
    }
}
