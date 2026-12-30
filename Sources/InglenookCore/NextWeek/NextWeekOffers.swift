import Foundation

/// Something an answer could become, on a tap and never by itself. Plain code offers what it can recognise.
public enum NextWeekOffer: Sendable, Hashable, Identifiable {
    /// A to-do of your own.
    case toDo(String)
    /// A job for another adult, by the name in their list.
    case job(String, person: String)
    /// An event next week to move, or to take out.
    case move(eventID: String, title: String, day: String)
    case drop(eventID: String, title: String, day: String)

    public var id: String {
        switch self {
        case .toDo(let title): "todo|" + title
        case .job(let title, let person): "job|" + person + "|" + title
        case .move(let id, _, _): "move|" + id
        case .drop(let id, _, _): "drop|" + id
        }
    }

    /// The button's words.
    public var title: String {
        switch self {
        case .toDo(let title): "Make it a to-do: \(title)"
        case .job(let title, let person): "Ask \(person) to do it: \(title)"
        case .move(_, let title, let day): "Move \(title), \(day)"
        case .drop(_, let title, let day): "Take \(title) out of \(day)"
        }
    }
}

public enum NextWeekOffers {
    /// The most of an event's kind shown: one line of an answer isn't about more.
    static let mostEvents = 2

    private static let nothing: Set<String> = ["nothing", "nothing really", "no", "nope", "not really", "no idea", "dont know", "i dont know", "not sure", "its fine", "all fine",
                                               "im fine", "were fine", "nothing thanks", "cant think of anything", "nothing i can think of"]

    public static func isNothing(_ words: String) -> Bool { nothing.contains(DistressCheck.normalise(words)) }

    /// - Parameters:
    ///   - events: the events of the week ahead this device may change.
    ///   - adults: the other adults, by the name on their list, with what else each is called. Never a child: "if
    ///     Ottilie slept" isn't a job for Ottilie.
    public static func offers(for words: String, events: [FamilyEvent], adults: [String: [String]], now: Date, calendar: Calendar) -> [NextWeekOffer] {
        let line = ProfileText.oneLine(words.replacingOccurrences(of: "\u{2019}", with: "'"))
        guard !isNothing(line), !NextWeekStrain.spots(line), !DistressCheck.spots(line) else { return [] }
        var found: [NextWeekOffer] = []
        if let job = job(line, adults: adults) { found.append(job) }
        let dropsFirst = has(#"\b(?:not|without|no|cancel\w*|drop\w*|skip\w*|fewer|less|didn't|wasn't|weren't|miss\w*|out\s+of)\b"#, line)
        for event in matching(line, events: events, now: now, calendar: calendar).prefix(mostEvents) {
            let title = String(ProfileText.oneLine(event.title).prefix(60))
            let day = DiaryAnswer.dayName(max(event.start, calendar.startOfDay(for: now)), now: now, calendar: calendar)
            let move = NextWeekOffer.move(eventID: event.id, title: title, day: day), drop = NextWeekOffer.drop(eventID: event.id, title: title, day: day)
            found += dropsFirst ? [drop, move] : [move, drop]
        }
        // A to-do as well, since only the person knows which it is. Not beside a job, or for something not to do.
        let isJob = found.contains { if case .job = $0 { true } else { false } }
        if !isJob, !(dropsFirst && !found.isEmpty), let title = toDo(line) { found.append(.toDo(title)) }
        return found
    }

    private static func has(_ pattern: String, _ line: String) -> Bool { line.range(of: "(?i)" + pattern, options: .regularExpression) != nil }

    // MARK: An event

    private static let small: Set<String> = ["the", "and", "for", "with", "not", "having", "have", "had", "without", "less", "fewer", "more", "one", "another", "next", "week", "day", "time",
                                             "would", "could", "easier", "better", "help", "helped", "moving", "move", "moved", "cancel", "cancelling", "drop", "dropping", "skip", "skipping",
                                             "going", "getting", "doing", "earlier", "later", "from", "out", "our", "all", "just", "home", "work", "family", "lesson", "practice", "class", "club",
                                             "sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "weekend", "morning", "afternoon", "evening", "night"]

    private static func telling(_ text: String) -> Set<String> {
        var found = Set<String>()
        for word in DistressCheck.normalise(text).split(separator: " ").map(String.init) where word.count > 2 && !small.contains(word) {
            // "swims" and "swim" are one word.
            let isPlural = word.count > 4 && word.hasSuffix("s") && !word.hasSuffix("ss")
            found.insert(isPlural ? String(word.dropLast()) : word)
        }
        return found
    }

    /// The events the words name, those sharing the most words first. A day in the words has to be the event's.
    static func matching(_ line: String, events: [FamilyEvent], now: Date, calendar: Calendar) -> [FamilyEvent] {
        let wanted = telling(line), text = " " + DistressCheck.normalise(line) + " "
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        // As `Calendar` counts them, from 1.
        var days = Set<Int>()
        for (index, name) in names.enumerated() where text.contains(" \(name) ") || text.contains(" \(name)s ") { days.insert(index + 1) }
        guard !wanted.isEmpty else { return [] }
        var found: [(event: FamilyEvent, shared: Int)] = []
        for event in events where event.takesTime && event.start > now {
            guard days.isEmpty || days.contains(calendar.component(.weekday, from: event.start)) else { continue }
            let shared = telling(event.title).intersection(wanted).count
            if shared > 0 { found.append((event, shared)) }
        }
        found.sort { a, b in a.shared != b.shared ? a.shared > b.shared : (a.event.start, a.event.id) < (b.event.start, b.event.id) }
        return found.map(\.event)
    }

    // MARK: Someone's job, or a to-do

    /// What was done, as something to do: "if Alex picked Ottilie up" is "Pick Ottilie up".
    private static let toDoing: [String: String] = [
        "picked": "pick", "dropped": "drop", "cooked": "cook", "made": "make", "took": "take", "emptied": "empty", "walked": "walk", "sorted": "sort", "washed": "wash",
        "cleaned": "clean", "tidied": "tidy", "ordered": "order", "booked": "book", "bought": "buy", "packed": "pack", "put": "put", "planned": "plan", "hung": "hang",
        "folded": "fold", "ironed": "iron", "hoovered": "hoover", "called": "call", "rang": "ring", "went": "go", "got": "get", "finished": "finish", "started": "start", "fixed": "fix",
        "ordering": "order", "booking": "book", "planning": "plan", "cooking": "cook", "getting": "get", "making": "make", "packing": "pack", "tidying": "tidy", "sorting": "sort",
        "buying": "buy", "finishing": "finish", "washing": "wash", "cleaning": "clean", "doing": "do", "prepping": "prep", "prepped": "prep"
    ]

    private static func asAJob(_ words: String) -> String? {
        var line = words.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!?"))
        // "did the bins" and "took over the school run" leave the thing itself.
        line = line.replacingOccurrences(of: #"(?i)^(?:(?:could|would|can|will|might)\s+)?(?:(?:also|just|always)\s+)?(?:did|do|does|had|has|have|took\s+over|take\s+over|helped\s+with|help\s+with|was\s+to|were\s+to)\s+"#,
                                         with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"(?i)^(?:could|would|can|will|might)\s+(?:also\s+|just\s+)?"#, with: "", options: .regularExpression)
        var parts = line.split(separator: " ").map(String.init)
        if let first = parts.first, let plain = toDoing[first.lowercased()] { parts[0] = plain }
        line = parts.joined(separator: " ")
        guard line.contains(where: \.isLetter) else { return nil }
        return String((line.prefix(1).uppercased() + line.dropFirst()).prefix(ReminderDraft.maxTitleLength))
    }

    /// "If Alex did the bins".
    static func job(_ line: String, adults: [String: [String]]) -> NextWeekOffer? {
        for (name, called) in adults.sorted(by: { $0.key < $1.key }) {
            for form in ([name] + called).sorted(by: { $0.count > $1.count }) where !form.isEmpty {
                let pattern = #"(?i)\b"# + NSRegularExpression.escapedPattern(for: form) + #"\s+(?!is\b|was\b|and\b|wasn't\b|isn't\b|didn't\b|feels?\b|felt\b)(.{3,})$"#
                if let rest = CollectionReading.groups(pattern, line)?.first, let title = asAJob(rest) { return .job(title, person: name) }
            }
        }
        return nil
    }

    /// The words as a to-do, without how they began.
    static func toDo(_ line: String) -> String? {
        var line = line
        for pattern in [#"^(?:i\s+think\s+|maybe\s+|probably\s+|um,?\s+)"#, #"^(?:it\s+would\s+help|it'd\s+help|it\s+would\s+be\s+easier|next\s+week\s+would\s+be\s+(?:easier|better))\s+"#,
                        #"^(?:if|with|to|by)\s+"#, #"^(?:i|we)(?:'d|'ve)?\s+(?:could\s+|would\s+|had\s+|have\s+)?(?:just\s+|already\s+)?"#, #"^(?:having|being\s+able\s+to)\s+(?:the\s+)?"#] {
            line = line.replacingOccurrences(of: "(?i)" + pattern, with: "", options: .regularExpression)
        }
        return asAJob(line)
    }
}

// MARK: Said in the conversation

/// The question asked for, or its answer said, read by plain code before any brain is asked. An answer is that
/// adult's own: it goes to no brain unless they tap for ideas, and isn't kept with the conversation.
public enum NextWeekAsk: Sendable, Hashable {
    /// "Ask me about next week".
    case ask
    case answer(String)
    case skip
    /// "Did it help?", answered.
    case helped

    /// - Parameters:
    ///   - after: what the turn before asked, if that is what it was.
    public static func read(_ text: String, after: NextWeekAsking?) -> NextWeekAsk? {
        guard text.count <= 400 else { return nil }
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'")).trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }
        func matches(_ pattern: String) -> [String]? { CollectionReading.groups("(?i)" + pattern, line) }
        if matches(#"^(?:please\s+)?ask\s+me\s+(?:about\s+next\s+week|(?:the|my|this\s+week's)\s+(?:next\s+week\s+|weekly\s+)?question)\s*[.!]?$"#) != nil { return .ask }
        if let said = matches(#"^(?:i\s+think\s+)?(?:next\s+week\s+would\s+be\s+(?:easier|better)|what\s+would\s+make\s+next\s+week\s+easier\s+is|it\s+would\s+make\s+next\s+week\s+easier)\s+((?:if|with|without|is\s+)?.{2,})$"#)?.first {
            return .answer(said.trimmingCharacters(in: .whitespaces))
        }
        guard let after else { return nil }
        switch after {
        case .helped:
            return matches(#"^(?:yes|yeah|yep|it\s+did|no|nope|not\s+really|a\s+bit|a\s+little|sort\s+of|kind\s+of|not\s+sure|skip)\b[^?]{0,60}$"#) == nil ? nil : .helped
        case .question:
            if matches(#"^(?:skip|skip\s+it|not\s+now|not\s+this\s+week|leave\s+it|never\s+mind)\s*[.!]?$"#) != nil { return .skip }
            // Something else was asked instead, and it goes on as usual.
            if line.hasSuffix("?") || matches(#"^(?:what|when|where|who|how|is|are|can\s+you|could\s+you|add|remind|move|play|turn|show|read|search|find|tell)\b"#) != nil { return nil }
            return .answer(line)
        }
    }
}
