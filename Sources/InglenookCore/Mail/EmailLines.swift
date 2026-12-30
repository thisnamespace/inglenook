import Foundation

// Reading what Apple's on-device AI wrote about an email in Shortcuts (`EmailWatch.wordsForTheModel`): one fact to a line,
// each starting with a plain word, such as "Pay: Riverside Energy, £84.20, 14 January". The model is a small one, so
// nothing it writes is relied on. Plain code reads each line whatever order its parts are in and whatever marks are round
// them, and a day or an amount that can't be read is left empty for the person. Lines that fit nothing are read as any
// email is. The words are still someone else's: they are only ever put in a form.

public enum EmailLines {
    enum Fact: CaseIterable { case paid, refund, renews, pay, bring, wear, event, toDo }

    static let mostThings = 20

    /// What a line may start with. A small model doesn't always keep to the words it was given.
    private static let labels: [(fact: Fact, words: String)] = [
        (.paid, "paid|you paid|payment (?:made|taken|received|confirmed|confirmation)|receipt|spent|charged"),
        (.refund, "refund(?:ed|s)?|money back"),
        (.renews, "renews?|renewal|renewing|subscription|(?:free )?trial(?: ends?| ending)?|price (?:change|rise|increase)|expires?|expiry|insurance|membership|mot"),
        (.pay, "(?:to )?pay|payment(?: due)?|bills?|amount due|invoice|balance(?: due)?"),
        (.bring, "(?:to )?bring|pack"),
        (.wear, "(?:to )?wear|dress(?: code)?|outfit"),
        (.event, "events?|appointment|booking|booked|reservation|meeting|calendar|travel|trip|journey|flight|train|tickets?|class|party"),
        (.toDo, "to[ -]?dos?|tasks?|actions?(?: needed| required)?|remember|reminder|sign|return|reply|deadline|do")
    ]
    private static let anyLabel = labels.map(\.words).joined(separator: "|")

    /// One line, before its parts are read.
    struct Raw {
        let fact: Fact
        /// The word it started with, which may say what it is: "Trial ends", "Appointment".
        let label: String
        var text: String
        var place: String?
        var who: String?
    }

    // MARK: Lines

    /// The lines that fit, and the ones that don't.
    static func raws(in body: String) -> (raws: [Raw], rest: [String]) {
        var raws: [Raw] = [], rest: [String] = []
        // "Event: Ballet show. Bring: a drink" is two.
        let parted = unmarked(body).replacingOccurrences(of: "(?i)(?<=[.;,])[ \\t]+(?=(?:\(anyLabel))\\s*:)", with: "\n", options: .regularExpression)
        for line in parted.split(whereSeparator: \.isNewline).map({ bare(String($0)) }) where !line.isEmpty {
            // "Day: Thursday" under "Event: Ballet show" belongs to it.
            if !raws.isEmpty, let one = readPart(line) {
                add(one, to: &raws[raws.count - 1])
            } else if let one = readRaw(line) {
                raws.append(one)
            } else if !isNothing(line) {
                rest.append(line)
            }
        }
        return (raws, rest)
    }

    /// The same, when the lines are what it is: an ordinary email may have one that starts "Reminder:".
    static func lines(in body: String) -> (raws: [Raw], rest: [String])? {
        let found = raws(in: body)
        return !found.raws.isEmpty && found.rest.count <= found.raws.count + 1 ? found : nil
    }

    /// Without the marks a model puts round words: bold, code and quotation marks.
    private static func unmarked(_ text: String) -> String {
        ["**", "__", "`", "\"", "\u{201C}", "\u{201D}"].reduce(text) { $0.replacingOccurrences(of: $1, with: "") }
    }

    /// Without a bullet, a number or a tick box in front.
    private static func bare(_ line: String) -> String {
        line.replacingOccurrences(of: "^[\\s>#*+|\u{2022}\u{00B7}\u{25AA}\u{25E6}\u{2013}\u{2014}-]*(?:\\d{1,2}[.)]\\s+)?(?:\\[[ xX]?\\]\\s*)?", with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " \t|"))
    }

    private static func readRaw(_ line: String) -> Raw? {
        for (fact, words) in labels {
            guard let match = CaptureReader.match("^(\(words))(?:\\s+(?:to|from))?\\s*(?:\\([^)]*\\)\\s*)?(?::|=|\\s[-\u{2013}\u{2014}](?=\\s))\\s*(.*)$", in: line), let label = match.string(1) else { continue }
            var raw = Raw(fact: fact, label: label, text: "")
            // "Ballet show, time: 14:00, place: Town Hall" on one line.
            for piece in (match.string(2) ?? "").replacingOccurrences(of: "; ", with: ", ").components(separatedBy: ", ") {
                if let one = readPart(piece.trimmingCharacters(in: .whitespaces)) {
                    add(one, to: &raw)
                } else {
                    raw.text += raw.text.isEmpty ? piece : ", " + piece
                }
            }
            return raw
        }
        return nil
    }

    private static let partNames = "day|date|when|time|starts?|place|where|venue|location|who for|who to|who from|who|for|amount(?: due)?|price|cost|total(?: due)?|due(?: day| date| by)?|by(?: which day)?|what|name|company|how often"

    private static func readPart(_ text: String) -> (name: String, value: String)? {
        guard let match = CaptureReader.match("^(\(partNames))\\s*[:=]\\s*(.*)$", in: text), let name = match.string(1)?.lowercased() else { return nil }
        return (name, match.string(2) ?? "")
    }

    private static func add(_ part: (name: String, value: String), to raw: inout Raw) {
        let value = part.value.trimmingCharacters(in: CharacterSet(charactersIn: " ,;."))
        guard !isNothing(value) else { return }
        let isAbout = raw.fact == .event || raw.fact == .toDo || raw.fact == .bring || raw.fact == .wear
        switch part.name {
        case "place", "where", "venue", "location": raw.place = raw.place ?? value
        case "who", "who for", "for", "who to", "who from":
            if isAbout { raw.who = raw.who ?? value } else { raw.text = value + ", " + raw.text }
        case "what", "name", "company": raw.text = value + ", " + raw.text
        default: raw.text += ", " + value
        }
    }

    /// A model that has nothing to put there says so in many ways, or writes the word it was shown.
    static func isNothing(_ text: String) -> Bool {
        let plain = text.lowercased().filter { $0.isLetter || $0 == " " || $0 == "/" }.split(separator: " ").joined(separator: " ")
        if plain.isEmpty { return !text.contains(where: \.isNumber) }
        let pattern = "^(?:nothing(?: to add)?|none|no|null|nil|n/?a|unknown|tbc|unspecified|(?:not|no|none) (?:given|specified|stated|mentioned|provided|known|applicable|available)|no (?:day|date|time|place|amount|one)|what|day|time|place|amount|date|who (?:for|to|from)|by which day|day due|due day|what renews|new amount|person)$"
        return plain.range(of: pattern, options: .regularExpression) != nil
    }

    /// Whether every line only says there is nothing: "Event: none".
    static func areAllNothing(_ text: String) -> Bool {
        let found = raws(in: text)
        return !found.raws.isEmpty && found.rest.isEmpty && found.raws.allSatisfy { raw in
            raw.place == nil && raw.who == nil && segments(raw.text).isEmpty
        }
    }

    /// Whether all it holds is payments already made, which are kept only while payments are saved as they are spent.
    static func holdsOnlyPaid(_ text: String) -> Bool {
        let found = raws(in: text)
        return !found.raws.isEmpty && found.rest.isEmpty && found.raws.allSatisfy { $0.fact == .paid }
    }

    // MARK: Things

    /// What the lines say, or nil when none fits, for the email to be read as any other.
    static func things(in email: SavedEmail, people: [String], now: Date, calendar: Calendar) -> (things: [EmailThing], rest: [String])? {
        guard let found = lines(in: email.body) else { return nil }
        let subject = MailDates.withoutReplyPrefixes(email.subject)
        let today = calendar.startOfDay(for: now)
        var things: [EmailThing] = []
        /// What to bring and wear, with the event it came after.
        var loose: [(parts: Parts, raw: Raw, after: Int?)] = []
        var lastEvent: Int?

        for raw in found.raws where things.count < mostThings {
            let parts = Parts(raw, people: people, came: email.cameAt, calendar: calendar)
            guard !parts.isEmpty else { continue }
            switch raw.fact {
            case .bring, .wear:
                loose.append((parts, raw, lastEvent))
            case .event:
                // One gone by isn't offered, as for any email.
                if let end = parts.lastDay ?? parts.day, end < today { continue }
                things.append(dated(.event, parts, title: parts.title ?? named(raw.label, subject), in: email, calendar: calendar))
                lastEvent = things.count - 1
            case .toDo:
                if let day = parts.day, day < today { continue }
                // "To do: pay £12 for the trip" is a bill.
                if parts.hasAmount, CaptureReader.match("^pay\\b", in: raw.text) != nil {
                    things.append(bill(.pay, parts, raw, subject: subject, in: email))
                } else {
                    things.append(dated(.toDo, parts, title: parts.title ?? named(raw.label, subject), in: email, calendar: calendar))
                }
            case .pay: things.append(bill(.pay, parts, raw, subject: subject, in: email))
            case .renews: things.append(bill(.renews, parts, raw, subject: subject, in: email))
            case .paid:
                things.append(EmailThing(emailID: email.id, kind: .paid, title: parts.title ?? who(email), day: parts.day, pence: parts.pence, written: parts.written, line: parts.line))
            case .refund:
                let from = parts.title ?? (email.senderName.isEmpty ? nil : email.senderName)
                let day = parts.day.flatMap { $0 < today ? nil : $0 }
                things.append(EmailThing(emailID: email.id, kind: .refund, title: from.map { "Check the refund from \($0) arrived" } ?? "Check the refund arrived",
                                         day: day, pence: parts.pence, written: parts.written, line: parts.line))
            }
        }
        for one in loose { attach(one.parts, one.raw, after: one.after, to: &things, email: email, today: today, calendar: calendar) }
        var seen: Set<String> = []
        let once = things.filter { seen.insert("\($0.kind.rawValue)|\($0.title.lowercased())|\($0.soonest.timeIntervalSince1970)").inserted }
        return (once, found.rest)
    }

    private static func who(_ email: SavedEmail) -> String {
        email.senderName.isEmpty ? MailDates.withoutReplyPrefixes(email.subject) : email.senderName
    }

    private static func named(_ label: String, _ subject: String) -> String { subject.isEmpty ? SearchShield.capitalisedFirst(label.lowercased()) : subject }

    /// An event or something to do, as Capture's own card where it has a day.
    private static func dated(_ kind: EmailThing.Kind, _ parts: Parts, title: String, in email: SavedEmail, calendar: Calendar) -> EmailThing {
        var details = DayDetails.none
        details.place = parts.place
        details.add(parts.amounts, to: .pay)
        var draft: CaptureDraft?
        if let day = parts.day {
            let start = parts.start(on: day, calendar: calendar)
            let end = parts.lastDay ?? parts.end(from: start, calendar: calendar)
            draft = CaptureDraft(kind: kind == .event ? .event : .reminder, title: title, start: start, end: end, isAllDay: parts.time == nil || parts.lastDay != nil,
                                 person: parts.person, line: parts.line, weekdayDiffers: parts.weekdayDiffers, details: details.isEmpty ? nil : details)
            draft?.handedOver = true
        }
        return EmailThing(emailID: email.id, kind: kind, title: title, draft: draft, details: details, who: parts.person ?? parts.who, line: parts.line)
    }

    private static func bill(_ kind: EmailThing.Kind, _ parts: Parts, _ raw: Raw, subject: String, in email: SavedEmail) -> EmailThing {
        let label = raw.label.lowercased(), words = "\(raw.label) \(raw.text) \(subject)"
        var title = parts.title ?? (label == "mot" ? "MOT" : subject.isEmpty ? who(email) : subject)
        if label == "insurance", !title.lowercased().contains("insurance") { title += " insurance" }
        return EmailThing(emailID: email.id, kind: kind, title: String(title.prefix(EventDraft.maxTitleLength)), day: parts.day, pence: parts.pence, written: parts.written,
                          period: DueReader.period(in: raw.text), dueKind: kind == .pay ? .bill : dueKind(words), who: parts.person ?? parts.who, line: parts.line)
    }

    static func dueKind(_ words: String) -> DueKind {
        let kinds: [(String, DueKind)] = [("\\btrial\\b", .trial), ("\\bMOT\\b", .mot), ("\\b(?:insurance|insurer|policy)\\b", .insurance), ("\\bpassport\\b", .passport),
                                          ("\\b(?:licen[cs]e|warranty|permit|registration|domain|certificate)\\b", .renewal)]
        return kinds.first { CaptureReader.match($0.0, in: words) != nil }?.1 ?? .subscription
    }

    /// What to bring or wear goes on the event it is for: the one that day, or the one it came after, or the only one. With none,
    /// it is something to do.
    private static func attach(_ parts: Parts, _ raw: Raw, after: Int?, to things: inout [EmailThing], email: SavedEmail, today: Date, calendar: Calendar) {
        let kind: DayDetails.Kind = raw.fact == .bring ? .bring : .wear
        let events = things.indices.filter { things[$0].kind == .event }
        let index: Int?
        if let day = parts.day {
            index = events.first { things[$0].draft.map { calendar.isDate($0.start, inSameDayAs: day) } ?? false }
        } else {
            index = after ?? events.first
        }
        if let index {
            var details = things[index].draft?.details ?? things[index].details
            details.add(parts.items, to: kind)
            details.add(parts.amounts, to: .pay)
            things[index].details = details
            if things[index].draft != nil { things[index].draft?.details = details }
            return
        }
        if let day = parts.day, day < today { return }
        let what = parts.items + parts.amounts
        guard !what.isEmpty, things.count < mostThings else { return }
        things.append(dated(.toDo, parts.withoutAmounts, title: "\(kind.label) " + what.joined(separator: ", "), in: email, calendar: calendar))
    }

    // MARK: One line's parts

    /// Left on its own once the date beside it has been read.
    private static let weekdays: Set<String> = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    /// Pieces between commas and dashes, without the ones that say nothing.
    static func segments(_ text: String) -> [String] {
        let parted = text.replacingOccurrences(of: "\\s[-\u{2013}\u{2014}]\\s", with: ",", options: .regularExpression)
        let pieces: [String] = parted.split { $0 == "," || $0 == ";" || $0 == "|" }.map { tidied(String($0)) }
        return pieces.filter { piece in
            guard piece.contains(where: { $0.isLetter || $0.isNumber }) else { return false }
            return !isNothing(piece) && !weekdays.contains(piece.lowercased())
        }
    }

    /// "due on" and "from", left behind once a day or an amount is taken out.
    private static func tidied(_ text: String) -> String {
        let joins = "on|by|from|due|before|until|starts?|starting|is|are|and|of|to|for|now|was|the|ends?|ending|renews?|renewing|expires?|expiring"
        var text = text.replacingOccurrences(of: "\\(\\s*\\)|\\[\\s*\\]", with: " ", options: .regularExpression)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for edge in ["^(?:(?:on|by|due|before|until|is|are|and|of|to|now|was)\\s+)+", "(?:\\s+(?:\(joins)|at|in))+$", "^(?:\(joins)|at|in)$"] {
            text = text.replacingOccurrences(of: edge, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " .:()[]"))
    }

    static let figure = "\\d(?:[\\d.,]*\\d)?"
    private static let amount = "(?:£|€|\\$|\\b(?:GBP|EUR|USD)\\s?)\\s?\(figure)|\\b\(figure)\\s?(?:€|(?:pounds?|quid|gbp|euros?|eur|usd|dollars?|pence|p)\\b)"
    /// "84.20" with no pound sign, only where money is what the line is about.
    private static let bareAmount = "(?<![\\d./:])\\b\\d{1,5}\\.\\d{2}\\b(?![./:]?\\d|\\s*(?:am|pm)\\b)"

    struct Parts {
        var title: String?
        var day: Date?
        var lastDay: Date?
        var weekdayDiffers = false
        var time: CaptureReader.TimeMatch?
        var place: String?
        var person: String?
        var who: String?
        /// The one amount, when there is one that can be read.
        var pence: Int?
        var written: String?
        /// Every amount, as "£2", for a line that isn't about money itself.
        var amounts: [String] = []
        var items: [String] = []
        /// The words, with no amount in them.
        var line: String

        var hasAmount: Bool { pence != nil || written != nil }
        var isEmpty: Bool { title == nil && day == nil && time == nil && place == nil && !hasAmount && items.isEmpty && amounts.isEmpty }
        var withoutAmounts: Parts {
            var parts = self
            parts.amounts = []
            return parts
        }

        init(_ raw: Raw, people: [String], came: Date, calendar: Calendar) {
            // Links and account numbers go again here, whatever the email was.
            var text = EmailScrub.withoutLinks(EmailScrub.clean(raw.text)).replacingOccurrences(of: EmailScrub.gone, with: " ")
            let isMoney = [.pay, .renews, .paid, .refund].contains(raw.fact)

            let found = EmailLines.takeAmounts(from: &text, bare: isMoney)
            for case let .pounds(pence) in found.all { amounts.append(MoneyText.pounds(pence)) }
            switch found.one {
            case let .pounds(pence)?: self.pence = abs(pence)
            case let .other(words)?: written = words
            case nil: break
            }
            let words = EmailLines.segments(text).joined(separator: ", ")
            line = String((SearchShield.capitalisedFirst(raw.label) + ": " + words).prefix(200))
            if isMoney { text = text.replacingOccurrences(of: BillsTyped.periodPattern, with: " ", options: [.regularExpression, .caseInsensitive]) }
            takeDay(from: &text, raw: raw, came: came, calendar: calendar)
            if !isMoney, let match = CaptureReader.findTime(in: text) {
                time = match
                text.replaceSubrange(match.range, with: ",")
            }
            place = raw.place.map { String($0.prefix(SavedDetails.longestPlace)) }
            takePerson(from: &text, raw: raw, people: people)
            if raw.fact == .bring || raw.fact == .wear {
                items = Array(EmailLines.segments(text).map { String($0.prefix(DayDetails.longestItem)) }.prefix(DayDetails.mostItems))
            } else {
                takeTitle(from: text, raw: raw)
            }
        }

        private mutating func takeDay(from text: inout String, raw: Raw, came: Date, calendar: Calendar) {
            // "2027-01-14" and "14-01-2027", as a model may write a day.
            if let iso = CaptureReader.match("\\b\\d{4}-\\d{2}-\\d{2}\\b", in: text), let found = iso.string(0).flatMap({ MealDay.date($0, calendar: calendar) }) {
                day = found
                text.replaceSubrange(iso.range, with: ",")
                return
            }
            text = text.replacingOccurrences(of: "\\b(\\d{1,2})-(\\d{1,2})-(\\d{4})\\b", with: "$1/$2/$3", options: .regularExpression)
            if raw.fact == .event, let span = CaptureReader.findDayRange(in: text, now: came, calendar: calendar) {
                day = span.first
                lastDay = span.last
                weekdayDiffers = span.weekdayDiffers
                text.replaceSubrange(span.range, with: ",")
                return
            }
            guard let match = CaptureReader.findDay(in: text, now: came, calendar: calendar) else { return }
            let said = String(text[match.range]), cameDay = calendar.startOfDay(for: came)
            weekdayDiffers = match.weekdayDiffers
            text.replaceSubrange(match.range, with: ",")
            var found = match.date
            let hasYear = said.range(of: "\\d{4}|\\d[/.]\\d{2}$", options: .regularExpression) != nil, hasNumber = said.contains(where: \.isNumber)
            let ahead = calendar.dateComponents([.day], from: cameDay, to: found).day ?? 0
            if !hasYear {
                // A day already gone is read as next year's: a payment was made, and a bill can be late.
                if raw.fact == .paid, ahead > 0 {
                    found = calendar.date(byAdding: hasNumber ? .year : .day, value: hasNumber ? -1 : -7, to: found) ?? found
                } else if raw.fact == .pay || raw.fact == .refund, hasNumber, ahead > 330 {
                    found = calendar.date(byAdding: .year, value: -1, to: found) ?? found
                }
            }
            day = found
        }

        private mutating func takePerson(from text: inout String, raw: Raw, people: [String]) {
            for name in people.sorted(by: { $0.count > $1.count }) where !name.isEmpty {
                let word = NSRegularExpression.escapedPattern(for: name)
                if raw.who?.range(of: "\\b\(word)\\b", options: [.regularExpression, .caseInsensitive]) != nil {
                    person = name
                    return
                }
                // "for Ella" anywhere, or Ella between commas.
                if let range = text.range(of: "\\bfor\\s+\(word)\\b|(?:^|(?<=[,;]))\\s*\(word)\\s*(?=[,;.]|$)", options: [.regularExpression, .caseInsensitive]) {
                    person = name
                    text.replaceSubrange(range, with: ",")
                    return
                }
            }
            who = raw.who.map { String($0.prefix(SavedDetails.longestName)) }
        }

        private mutating func takeTitle(from text: String, raw: Raw) {
            var pieces = EmailLines.segments(text)
            if raw.fact == .event {
                // "at Town Hall" on its own, or after the name.
                if place == nil, let index = pieces.firstIndex(where: { CaptureReader.match("^(?:at|in)\\s+\\S", in: $0) != nil }) {
                    place = String(pieces.remove(at: index).split(separator: " ").dropFirst().joined(separator: " "))
                } else if place == nil, let first = pieces.first, let at = first.range(of: "\\s+at\\s+(?=(?:the\\s+)?[A-Z0-9])", options: .regularExpression), at.lowerBound > first.startIndex {
                    pieces[0] = String(first[..<at.lowerBound])
                    place = String(first[at.upperBound...])
                }
                if who == nil, person == nil, pieces.count > 1, let index = pieces.indices.dropFirst().first(where: { pieces[$0].lowercased().hasPrefix("for ") }) {
                    who = String(pieces.remove(at: index).dropFirst(4).prefix(SavedDetails.longestName))
                }
                // What is left after the name is where it is: "Town Hall, 12 Mill Lane".
                if pieces.count > 1 {
                    let more = pieces.dropFirst().joined(separator: ", ")
                    place = String((place.map { $0 + ", " + more } ?? more).prefix(SavedDetails.longestPlace))
                }
                pieces = Array(pieces.prefix(1))
            }
            let whole = raw.fact == .toDo ? pieces.joined(separator: ", ") : pieces.first ?? ""
            let verb = raw.fact == .toDo ? "" : "^(?:(?:pay(?:ment)?|paid|from|your|refund)\\s+)+(?:(?:to|from|of)\\s+)?"
            let title = verb.isEmpty ? whole : whole.replacingOccurrences(of: verb, with: "", options: [.regularExpression, .caseInsensitive])
            var name = SearchShield.capitalisedFirst(title.trimmingCharacters(in: .whitespaces))
            // "Flight: Leeds to Palma" is a flight.
            let label = SearchShield.capitalisedFirst(raw.label.lowercased())
            if raw.fact == .event, ["Flight", "Train"].contains(label), !name.isEmpty, !name.lowercased().contains(label.lowercased()) { name = label + " " + name }
            let tidy = String(name.prefix(EventDraft.maxTitleLength))
            self.title = tidy.contains(where: \.isLetter) ? tidy : nil
        }

        func start(on day: Date, calendar: Calendar) -> Date {
            guard let time, lastDay == nil else { return day }
            return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
        }

        func end(from start: Date, calendar: Calendar) -> Date {
            guard let time else { return start }
            if let end = time.end, let last = calendar.date(bySettingHour: end.hour, minute: end.minute, second: 0, of: start), last > start { return last }
            return start.addingTimeInterval(3600)
        }
    }

    /// Takes every amount out of the words. The one it means is the only one, or the one after "now" or "to". With two and
    /// nothing to say which, neither is taken.
    private static func takeAmounts(from text: inout String, bare: Bool) -> (one: SpentAmount?, all: [SpentAmount]) {
        guard let regex = try? NSRegularExpression(pattern: bare ? "\(amount)|\(bareAmount)" : amount, options: .caseInsensitive) else { return (nil, []) }
        var found: [(amount: SpentAmount, isNew: Bool)] = []
        let whole = text
        for match in regex.matches(in: whole, range: NSRange(whole.startIndex..., in: whole)) {
            guard let range = Range(match.range, in: whole), let read = SpentAmount.read(String(whole[range])), read != .pounds(0) else { continue }
            let before = String(whole[..<range.lowerBound].suffix(24))
            found.append((read, before.range(of: "(?i)\\b(?:now|to|new price|new amount|will be|then)\\W*(?:is|of|be)?\\W*$", options: .regularExpression) != nil))
        }
        text = regex.stringByReplacingMatches(in: whole, range: NSRange(whole.startIndex..., in: whole), withTemplate: ",")
        let all = found.map(\.amount), new = found.filter(\.isNew).map(\.amount)
        if let first = all.first, all.allSatisfy({ $0 == first }) { return (first, [first]) }
        return (new.count == 1 ? new[0] : nil, all)
    }
}

extension SavedEmail {
    /// Whether it came as lines of facts, rather than as an email's own words.
    public var isLines: Bool { EmailLines.lines(in: body) != nil }

    /// Whether it asks for money, to say plainly that nobody checked who sent it.
    public var asksForMoney: Bool { EmailScrub.asksForMoney(subject + "\n" + body) }

    /// What it has in it, each to add or skip.
    public func things(people: [String], now: Date, calendar: Calendar, detect: (String) -> [DetectedDate] = { _ in [] }) -> [EmailThing] {
        guard let read = EmailLines.things(in: self, people: people, now: now, calendar: calendar) else {
            return drafts(people: people, now: now, calendar: calendar, detect: detect).map { EmailThing($0, in: self) }
        }
        // A line that fits nothing may still have a date in it.
        guard !read.rest.isEmpty else { return read.things }
        let rest = SavedEmail(id: id, senderName: senderName, senderAddress: senderAddress, subject: "", body: read.rest.joined(separator: "\n"), cameAt: cameAt)
        let there = Set(read.things.compactMap(\.draft?.id))
        return read.things + rest.drafts(people: people, now: now, calendar: calendar, detect: detect).filter { !there.contains($0.id) }.map { EmailThing($0, in: self) }
    }
}
