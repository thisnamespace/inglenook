import Foundation

// A small model leaves out what something is called, or puts Saturday on a Monday. The person said both, so plain code
// reads them from their own words and puts the change right before it is shown (31 Dec 2026). Where the words don't say
// one day plainly, nothing is guessed: it asks. What comes out is still checked and confirmed like any other change.

public enum SaidDetails {
    public struct Checked: Sendable, Equatable {
        public var actions: [ProposedAction]
        /// Said in place of the brain's own words, which had the wrong day in them.
        public var note: String?
        /// Why a change was left out: the day has to be said again.
        public var refused: [String]
    }

    public static let whichDay = "The day wasn't clear. Say it with its date, such as \u{201C}Saturday 9 January\u{201D}"

    /// The part of each change that says its day.
    private static let dayParts = ["calendar.create": "start", "calendar.update": "start", "reminders.create": "due", "reminders.update": "due",
                                   MealProposal.planTool: "day", VisitBuild.tool: "day", BuildTools.bill: "due"]
    private static let named: Set<String> = ["calendar.create", "reminders.create"]
    private static let updates: Set<String> = ["calendar.update", "reminders.update"]

    public static func check(_ actions: [ProposedAction], against said: String, now: Date, calendar: Calendar) -> Checked {
        var checked = Checked(actions: [], note: nil, refused: [])
        // With two changes there is no telling which the words belong to.
        let isOnlyOne = actions.filter { dayParts[$0.tool] != nil }.count == 1
        for action in actions {
            var action = action
            if named.contains(action.tool), isPlaceholder(action.arguments["title"]) {
                action.arguments["title"] = isOnlyOne ? title(in: said, now: now, calendar: calendar) : nil
            }
            // A time nobody said, on a reminder: it is for the day.
            if action.tool == "reminders.create", let due = action.arguments["due"], !ProposedDate.isDayOnly(due), said.range(of: aTime, options: .regularExpression) == nil,
               let date = ProposedDate.parse(due, timeZone: calendar.timeZone) {
                action.arguments["due"] = SaidToAdd.dayStamp(date, calendar)
            }
            guard isOnlyOne, let part = dayParts[action.tool] else {
                checked.actions.append(action)
                continue
            }
            switch placed(action, part, day(in: said, isUpdate: updates.contains(action.tool), now: now, calendar: calendar), said: said, now: now, calendar: calendar) {
            case .left: checked.actions.append(action)
            case .unclear: checked.refused.append(whichDay)
            case .moved(let better, day: let day):
                checked.actions.append(better)
                // Only where the brain had another day, which its words may say.
                if let day { checked.note = "That's for \(ProposedDate.format(day, "EEEE d MMMM", calendar)), the day you said." }
            }
        }
        return checked
    }

    private static let aTime = #"(?i)\d|\b(?:at|noon|midday|midnight|morning|afternoon|evening|night|tonight|lunch|lunchtime|teatime|bedtime|o'?clock|hours?|minutes?|half|quarter)\b"#

    static func isPlaceholder(_ title: String?) -> Bool {
        let plain = (title ?? "").lowercased().filter { $0.isLetter || $0 == " " }.trimmingCharacters(in: .whitespaces)
        return ["", "untitled", "title", "event", "new event", "reminder", "new reminder", "none", "null", "unknown"].contains(plain)
    }

    // MARK: What it is called

    /// "Buy stamps", from "Can you add a reminder to buy stamps next Saturday?" Nil when the words don't say it that way.
    static func title(in said: String, now: Date, calendar: Calendar) -> String? {
        if let read = SaidToAdd.read(said, people: [], now: now, calendar: calendar) { return read.arguments["title"] }
        guard said.count <= SaidToAdd.maxLength, !said.contains(where: \.isNewline) else { return nil }
        var line = SaidToAdd.tidied(said).trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?;:-"))
        let opening = #"^(?:(?:can|could|will|would) you )?(?:please )?(?:(?:add|set|create|make|put in|schedule|book)(?: me)? (?:an? |another )?(?:new )?(?:reminder|event|appointment)(?: to| for| about| called)? |remind me (?:to|about) |(?:do not|don't) (?:let me )?forget (?:to )?|(?:add|schedule) )"#
        guard SaidToAdd.take(opening, from: &line) != nil else { return nil }
        // Everything from the first word about when goes.
        let day = "today|tonight|tomorrow|monday|tuesday|wednesday|thursday|friday|saturday|sunday|noon|midday|midnight"
        let clock = "\\d{1,2}(?:[:.]\\d{2}|st|nd|rd|th|\\s*(?:am|pm|o'?clock))"
        let part = "(?:in the|this|next|every|each) (?:week|weekend|month|morning|afternoon|evening)"
        let when = "(?:^|\\s+)(?:(?:on|by|at|for|from|until|this|next|every|each|before|after)\\s+)*(?:at \\d{1,2}|\(part)|\(day)|\(clock))\\b.*$"
        SaidToAdd.take(when, from: &line)
        return SaidToAdd.title(line)
    }

    // MARK: Which day

    enum Said: Equatable {
        /// None, or more than plain code can place.
        case nothing
        case day(Date)
        /// "Next Friday", which is tomorrow to some people and a week tomorrow to others: either will do, and no other day.
        case eitherOf(Date, Date)
        /// "Next week".
        case within(DateInterval)
        /// "Saturday 1 January", when that is a Friday.
        case unclear
    }

    /// Words that leave the day to be worked out: "the day before Friday's trip", "every Tuesday".
    private static let workedOut = #"(?i)\b(?:before|after|later|earlier|from now|every|each|daily|weekly|fortnightly|monthly|yearly|annually|except|last|yesterday|until|till|between|instead of|not)\b"#

    static func day(in said: String, isUpdate: Bool, now: Date, calendar: Calendar) -> Said {
        var text = said
        guard text.range(of: workedOut, options: .regularExpression) == nil else { return .nothing }
        // "Move Friday's dentist to Monday": the day after "to" is the new one, and any other is only which event it is.
        if isUpdate {
            guard let to = text.range(of: " to ", options: [.backwards, .caseInsensitive]) else { return .nothing }
            text = String(text[to.upperBound...])
        }
        let found = CaptureReader.findDay(in: text, now: now, calendar: calendar)
        if found?.weekdayDiffers == true { return .unclear }
        let ranges = AskDates.ranges(in: text, now: now, calendar: calendar)
        guard ranges.count == 1, let range = ranges.first else { return .nothing }
        let today = calendar.startOfDay(for: now)
        if let found {
            // "Pack for Saturday's trip" says which trip, not when to pack.
            let after = text[found.range.upperBound...]
            if after.hasPrefix("'s") || after.hasPrefix("\u{2019}s") { return .nothing }
            let words = text[found.range].lowercased()
            if words.hasPrefix("next ") {
                guard let later = calendar.date(byAdding: .day, value: 7, to: found.date) else { return .nothing }
                return .eitherOf(found.date, later)
            }
            // Said on a Thursday, "Thursday" is today or a week today.
            if words.hasSuffix("day"), words != "today", calendar.isDate(found.date, inSameDayAs: today), !words.contains(where: \.isNumber),
               let later = calendar.date(byAdding: .day, value: 7, to: today) {
                return .eitherOf(found.date, later)
            }
            return .day(found.date)
        }
        guard range.end > today else { return .nothing }
        let isOneDay = calendar.date(byAdding: .day, value: 1, to: range.start) == range.end
        return isOneDay ? .day(range.start) : .within(range)
    }

    private enum Placed {
        case left, unclear
        /// - Parameter day: the day it was moved to. Nil where the brain had given none.
        case moved(ProposedAction, day: Date?)
    }

    private static func placed(_ action: ProposedAction, _ part: String, _ day: Said, said: String, now: Date, calendar: Calendar) -> Placed {
        let was = ProposedDate.parse(action.arguments[part], timeZone: calendar.timeZone)
        // A change to an event's title alone has no day to put right.
        if was == nil, updates.contains(action.tool), (action.arguments[part] ?? "").isEmpty { return .left }
        switch day {
        case .nothing: return .left
        case .unclear: return .unclear
        case .within(let range):
            guard let was, range.contains(was), was < range.end else { return .unclear }
            return .left
        case .eitherOf(let first, let second):
            guard let was, calendar.isDate(was, inSameDayAs: first) || calendar.isDate(was, inSameDayAs: second) else { return .unclear }
            return .left
        case .day(let right):
            guard let was else { return .moved(filled(action, part, right, said: said, calendar: calendar), day: nil) }
            if calendar.isDate(was, inSameDayAs: right) { return .left }
            return .moved(moved(action, part, from: was, to: right, calendar: calendar), day: right)
        }
    }

    /// The day said, and the time if one was.
    private static func filled(_ action: ProposedAction, _ part: String, _ day: Date, said: String, calendar: Calendar) -> ProposedAction {
        var action = action
        action.arguments[part] = SaidToAdd.dayStamp(day, calendar)
        guard part != "day", action.tool != BuildTools.bill, let time = CaptureReader.findTime(in: SaidToAdd.clockWords(said)),
              let start = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) else { return action }
        action.arguments[part] = SaidToAdd.stamp(start, calendar)
        if part == "start", let end = time.end, let finish = calendar.date(bySettingHour: end.hour, minute: end.minute, second: 0, of: day), finish > start {
            action.arguments["end"] = SaidToAdd.stamp(finish, calendar)
        }
        return action
    }

    /// The same time of day, and as long, on the day that was said.
    private static func moved(_ action: ProposedAction, _ part: String, from was: Date, to day: Date, calendar: Calendar) -> ProposedAction {
        var action = action
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: was), to: calendar.startOfDay(for: day)).day ?? 0
        for key in part == "start" ? ["start", "end"] : [part] {
            guard let date = ProposedDate.parse(action.arguments[key], timeZone: calendar.timeZone), let new = calendar.date(byAdding: .day, value: days, to: date) else { continue }
            action.arguments[key] = ProposedDate.isDayOnly(action.arguments[key]) ? SaidToAdd.dayStamp(new, calendar) : SaidToAdd.stamp(new, calendar)
        }
        return action
    }
}

extension ActionValidator {
    /// Why a change can't be made as it was written, or nil when it can. Asked before a card is shown, whoever proposed it,
    /// so Confirm is never offered on one that is bound to fail. `decide` says whether it is allowed at all.
    public static func unusable(_ action: ProposedAction) -> String? {
        func has(_ part: String) -> Bool { !(action.arguments[part] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        func reads(_ part: String) -> Bool { !has(part) || ProposedDate.parse(action.arguments[part]) != nil }
        switch action.tool {
        case "calendar.create":
            if !has("title") { return "It had no name. Say what to call it" }
            if !has("start") { return "It had no day. Say when it is" }
            return reads("start") ? nil : "Its day couldn't be read. Say when it is"
        case "reminders.create":
            if !has("title") { return "It had no name. Say what to be reminded of" }
            return reads("due") ? nil : "Its day couldn't be read. Say when it's due"
        case "calendar.update":
            if !has("eventID") { return "It didn't say which event to change" }
            if !["title", "start", "end", EventRepeat.argument, EventRepeat.untilArgument].contains(where: has) { return "It didn't say what to change" }
            return reads("start") && reads("end") ? nil : "Its new time couldn't be read. Say when it is"
        case "reminders.update":
            if !has("reminderID") { return "It didn't say which reminder to change" }
            if !["title", "due"].contains(where: has) { return "It didn't say what to change" }
            return reads("due") ? nil : "Its new day couldn't be read. Say when it's due"
        case MemoryItem.saveTool:
            return has("text") ? nil : "There was nothing in it to remember"
        default:
            return nil
        }
    }
}
