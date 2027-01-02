import Foundation

// A letter asks for more than dates: a cake tin to send in, a form to sign, flour to buy. Plain code finds the ones with no
// date too, and decides what starts ticked on Capture's one list, whose Add takes everything ticked at once (Pip's decision,
// 2 Jan 2027, rule 4). Anything unclear starts unticked and says why. Nothing here adds anything.

extension CaptureDraft {
    /// Why one starts unticked, said on its row.
    public enum Doubt: String, Codable, Sendable {
        /// Food a dated line asks them to bring: it may be in the cupboard.
        case mayBeIn
        /// An AI's line that isn't in the words handed over.
        case lineNotThere
        /// An AI's reading of a line that gave something of the same kind for the same day already.
        case likeAnother
    }

    /// Where `start` is for one with no date. Any fixed day does: it is part of the id, and never shown.
    public static let noDate = Date(timeIntervalSince1970: 0)

    public var isDated: Bool { undated != true }

    /// Something to do or to buy, with nothing to say when.
    public init(undated kind: Kind, title: String, person: String? = nil, line: String, doubt: Doubt? = nil) {
        self.init(kind: kind, title: title, start: Self.noDate, end: Self.noDate, isAllDay: true, person: person, line: line)
        undated = true
        self.doubt = doubt
    }
}

/// Which drafts start ticked.
public enum CaptureTicks {
    public enum Reason: Equatable, Sendable {
        case weekdayDiffers, past, alreadyIn, mayBeIn, lineNotThere, likeAnother

        /// Said on the row, beside an empty tick.
        public var line: String {
            switch self {
            case .weekdayDiffers: "The text gives a different weekday for this date, so check it first."
            case .past: "This day has passed."
            case .alreadyIn: "It's in your calendar already."
            case .mayBeIn: "You may have some in."
            case .lineNotThere: "The AI's line isn't word for word in the text, so check it first."
            case .likeAnother: "Much the same as another one here."
            }
        }
    }

    /// Why this one starts unticked. Nil when it starts ticked.
    /// - Parameter isIn: the calendar has it already, with nothing to add.
    public static func reason(_ draft: CaptureDraft, isIn: Bool = false, now: Date, calendar: Calendar) -> Reason? {
        if isIn { return .alreadyIn }
        switch draft.doubt {
        case .mayBeIn: return .mayBeIn
        case .lineNotThere: return .lineNotThere
        case .likeAnother: return .likeAnother
        case nil: break
        }
        guard draft.isDated else { return nil }
        if draft.weekdayDiffers { return .weekdayDiffers }
        return max(draft.start, draft.end) < calendar.startOfDay(for: now) ? .past : nil
    }

    /// What to put on the list of what was just found: none that is there already, and an AI's that says much the same as another
    /// one starts unticked, so that Add all never adds a thing twice.
    /// - Parameter text: the words handed over, for an AI's lines to be looked for in.
    public static func new(_ found: [CaptureDraft], beside drafts: [CaptureDraft], in text: String, calendar: Calendar) -> [CaptureDraft] {
        var all = drafts, new: [CaptureDraft] = []
        for var draft in checked(found, against: text) {
            let same = { (other: CaptureDraft) in
                other.id == draft.id || (draft.kind == .shopping && other.kind == .shopping && GroceryBuilder.key(for: other.title) == GroceryBuilder.key(for: draft.title))
            }
            guard !all.contains(where: same) else { continue }
            if draft.readBy != nil, draft.doubt == nil, draft.kind != .shopping {
                let line = plain(draft.line)
                let like = all.contains { other in
                    let others = plain(other.line)
                    return other.kind == draft.kind && other.isDated == draft.isDated && calendar.isDate(other.start, inSameDayAs: draft.start)
                        && !line.isEmpty && !others.isEmpty && (others.contains(line) || line.contains(others))
                }
                if like { draft.doubt = .likeAnother }
            }
            all.append(draft)
            new.append(draft)
        }
        return new
    }

    /// An AI's drafts, each doubted where the line it gives isn't in what it was shown. Plain code's own are left.
    public static func checked(_ drafts: [CaptureDraft], against text: String) -> [CaptureDraft] {
        let words = plain(text)
        return drafts.map { draft in
            guard draft.readBy != nil, draft.doubt == nil, !words.isEmpty, !words.contains(plain(draft.line)) else { return draft }
            var draft = draft
            draft.doubt = .lineNotThere
            return draft
        }
    }

    /// Letters and figures only, so that a bullet, a dash or a new line makes no difference.
    private static func plain(_ text: String) -> String {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// "Add 3 things", or "Add it" for one.
    public static func addTitle(_ count: Int) -> String {
        count == 1 ? "Add it" : "Add \(count) things"
    }

    /// "Added 2 events, 1 reminder and 3 things to buy."
    public static func said(events: Int, reminders: Int, shopping: Int) -> String {
        let parts = [(events, "event", "events"), (reminders, "reminder", "reminders"), (shopping, "thing to buy", "things to buy")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.0 == 1 ? $0.1 : $0.2)" }
        guard let last = parts.last else { return "Nothing was added." }
        return "Added " + (parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last) + "."
    }
}

extension CaptureReader {
    /// Everything in the text: what has a date, as `read` finds it, and then what has none.
    public static func readAll(_ text: String, people: [String] = [], now: Date, calendar: Calendar,
                               detect: (String) -> [DetectedDate] = { _ in [] }, readCodes: Bool = false) -> [CaptureDraft] {
        let dated = read(text, people: people, now: now, calendar: calendar, detect: detect, readCodes: readCodes)
        let cut = String(text.prefix(maxCharacters))
        guard let text = readCodes ? cut : SecurityCodes.kept(cut) else { return dated }
        let more = undated(in: text, beside: dated, now: now, calendar: calendar, detect: detect)
        return Array((dated + more).prefix(maxDrafts))
    }

    /// What is asked for with no date, and the food a letter asks for.
    /// - Parameter dated: what has been found already. What an event's own notes will say isn't said twice.
    static func undated(in text: String, beside dated: [CaptureDraft], now: Date, calendar: Calendar,
                        detect: (String) -> [DetectedDate]) -> [CaptureDraft] {
        let onEvents = Set(dated.filter { $0.kind == .event }.flatMap { ($0.details?.things ?? []) + ($0.details?.sign ?? []) + ($0.details?.pay ?? []) }.map { $0.lowercased() })
        let datedLines = Set(dated.map(\.line))
        var found: [CaptureDraft] = []
        var seen: Set<String> = []
        func add(_ draft: CaptureDraft) {
            if seen.insert(draft.id).inserted { found.append(draft) }
        }
        var inList = false
        for line in lines(in: text) {
            guard !SecurityCodes.isSecurityLine(line) else { continue }
            let plain = line.replacingOccurrences(of: "\u{2019}", with: "'")
            if let heading = match("^\\W*(?:shopping(?:\\s+list)?|to\\s+buy|things\\s+to\\s+buy|from\\s+the\\s+shop)\\s*:?\\s*(.*)$", in: plain),
               plain.contains(":") || (heading.string(1) ?? "").isEmpty {
                inList = true
                for name in bought(heading.string(1) ?? "") { add(CaptureDraft(undated: .shopping, title: name, line: line)) }
                continue
            }
            if inList {
                let names = plain.count <= 60 && !plain.hasSuffix(".") ? bought(plain) : []
                if !names.isEmpty, findDay(in: plain, now: now, calendar: calendar) == nil {
                    for name in names { add(CaptureDraft(undated: .shopping, title: name, line: line)) }
                    continue
                }
                inList = false
            }
            let hasDay = datedLines.contains(line) || findDay(in: plain, now: now, calendar: calendar) != nil
                || detect(plain).contains { !isTimeOnly($0.text) }
            let asked = DayDetailsReader.things(in: plain)
            // Food to bring is food to have, whatever day it is for.
            for (kind, items) in asked where kind == .bring {
                for item in items where Aisle.isPlainlyShopping(item) {
                    add(CaptureDraft(undated: .shopping, title: sentence(item), line: line, doubt: .mayBeIn))
                }
            }
            guard !hasDay else { continue }
            if let buying = match("\\b(?:buy|pick\\s+up|stock\\s+up\\s+on|(?:we're|we\\s+are|run|running)\\s+out\\s+of|(?:we're|we\\s+are|running)\\s+low\\s+on)\\s+(.+)$", in: plain),
               match("\\b(?:not|don't|needn't|never|no\\s+longer|no\\s+need)\\b", in: plain) == nil {
                let names = DayDetailsReader.list(buying.string(1) ?? "", kind: .bring).filter { !DayDetailsReader.isAmount($0) }
                let food = names.filter(Aisle.isPlainlyShopping), other = names.filter { !Aisle.isPlainlyShopping($0) }
                for name in food { add(CaptureDraft(undated: .shopping, title: sentence(name), line: line)) }
                if !other.isEmpty { add(CaptureDraft(undated: .reminder, title: "Buy " + other.formattedList, line: line)) }
                continue
            }
            var said = false
            for (kind, items) in asked {
                let verb: String
                switch kind {
                case .bring: verb = "Bring "
                case .sign: verb = "Sign "
                case .pay: verb = "Pay "
                // What to wear with no day to wear it on is nothing to do.
                case .wear: continue
                }
                let left = items.filter { !onEvents.contains($0.lowercased()) }
                said = true
                if !left.isEmpty { add(CaptureDraft(undated: .reminder, title: verb + left.formattedList, line: line)) }
            }
            if !said, let title = task(in: plain) { add(CaptureDraft(undated: .reminder, title: title, line: line)) }
        }
        return found
    }

    /// Something to do that the line plainly asks for: "Please return the library books" as "Return the library books".
    /// Only these verbs, and never with an "if", so that "Please email the office if you have questions" is no task.
    private static func task(in line: String) -> String? {
        let verbs = "return|send|book|complete|fill\\s+in|fill\\s+out|reply|order|label|collect|register|renew|confirm|print|cancel|arrange|pack|rsvp"
        guard let m = match("(?:^\\W*|\\b(?:please|remember\\s+to|don't\\s+forget\\s+to|make\\s+sure\\s+(?:you|to)|you\\s+(?:need|have)\\s+to|can\\s+you)\\s+)((?:\(verbs))\\b.*)$", in: line),
              let text = m.string(1), !isTurnedRound(line, before: m.range.lowerBound),
              match("\\b(?:if|unless|whether)\\b", in: line) == nil else { return nil }
        // A line that only starts with the word, such as "Book club news", isn't asking.
        let asksPlainly = match("\\b(?:please|remember|don't\\s+forget|make\\s+sure|you\\s+(?:need|have)\\s+to|can\\s+you)\\b", in: line) != nil
        guard asksPlainly else { return nil }
        let clause = text.components(separatedBy: CharacterSet(charactersIn: ";()\u{2013}\u{2014}!?")).first ?? text
        let title = clause.replacingOccurrences(of: "\\b(?:please|thank you|thanks)\\b", with: "", options: [.regularExpression, .caseInsensitive])
            .split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:"))
        let words = title.split(separator: " ").count
        guard words >= 2, words <= 14, title.count <= 90 else { return nil }
        return sentence(title)
    }

    /// "Please do not send toys": the words just before turn it round.
    private static func isTurnedRound(_ line: String, before index: String.Index) -> Bool {
        match("(?:\\bdon't|\\bdo\\s+not|\\bno\\s+need\\s+to|\\bneedn't|\\bnever|\\bnot\\s+to)\\s*$", in: String(line[..<index].suffix(30))) != nil
    }

    /// The things on one line of a shopping list, without a bullet. Empty when it isn't a line of one.
    private static func bought(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" }).compactMap { part in
            let name = String(part).replacingOccurrences(of: "^[^\\p{L}\\d]+|[.\\s]+$", with: "", options: .regularExpression)
            guard name.rangeOfCharacter(from: .letters) != nil, name.split(separator: " ").count <= 6, name.count <= GroceryItem.maxNameLength else { return nil }
            return sentence(name)
        }
    }

    private static func sentence(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}

private extension [String] {
    /// "a drink, a towel and a hat", the same on every platform.
    var formattedList: String {
        guard let last, count > 1 else { return first ?? "" }
        return dropLast().joined(separator: ", ") + " and " + last
    }
}
