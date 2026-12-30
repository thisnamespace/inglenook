import Foundation

// "We get to ballet on the 43 bus", "I take the Northern line to Moorgate, then walk", "we drive": read by plain
// code, so no brain is ever told the way (rule 12). Only words that are wholly understood are taken from the
// conversation. On its own screen the steps are shown as they are typed, for the person to put right.

/// What was read: where to, when it was said, and how.
public struct ReadWay: Sendable, Equatable {
    public var name: String?
    public var steps: [WayStep]
    /// Something was named that can't be read as one step, with what to say instead.
    public var problem: String?
}

public enum WayReader {
    public static let maxLength = 300
    /// The Overground is six lines, each with its own name, since 2024.
    public static let whichOverground = "The Overground is six lines now. Say which, such as the Windrush line."

    /// A train with no stations can't be looked up, or told from the other way.
    public static let whichStations = "Say where you catch the train and where you get off, such as the train from Leeds to York."

    private static let day: String = "\\b(?:today|tonight|tomorrow|yesterday|on\\s+(?:mon|tues|wednes|thurs|fri|satur|sun)days?|next|last"
        + "|this\\s+(?:morning|afternoon|evening|week|weekend)|at\\s+\\d|\\d{1,2}[:.]\\d{2}|\\d\\s*(?:am|pm))\\b"
    /// Where the words a step ends at stop: at a comma, "then", "and" or the end.
    private static let stop: String = "(?=\\s*(?:,|;|\\.(?:\\s|$)|\\bthen\\b|\\band\\b|\\bby\\b|\\busing\\b|$))"
    /// "to Moorgate", if it is said.
    private static let ending: String = "(?:\\s+(?:in)?to\\s+(.+?)" + stop + ")?"
    private static let route: String = "((?:[a-z]{1,3})?\\d{1,3}[a-z]?)"
    private static let numbered: String = "(?:number\\s+|no\\.?\\s*)?"

    private static let trainPattern: String = "\\btrains?\\s+from\\s+(.+?)\\s+(?:in)?to\\s+(.+?)" + stop
    private static let busAfter: String = "\\b" + numbered + route + "\\s+bus\\b" + ending
    private static let busBefore: String = "\\bbus\\s+" + numbered + route + "\\b" + ending
    private static let busAlone: String = "\\b(?:take|get|catch|on)\\s+the\\s+" + route + "\\b(?!\\s*(?:bus|line|train|past|o'clock))" + ending
    private static let drivePattern: String = "\\b(?:drive|driving|(?:by|in\\s+the|take\\s+the)\\s+car)\\b" + ending
    private static let walkPattern: String = "\\b(?:walk|walking|on\\s+foot)\\b" + ending
    private static let cyclePattern: String = "\\b(?:cycle|cycling|by\\s+bikes?|on\\s+(?:the\\s+|our\\s+|my\\s+)?bikes?)\\b" + ending

    /// Each kind of step, as a pattern. Group 1 is a bus's number or a train's start, and the last group where it ends.
    private static let patterns: [(WayStep.Kind, String)] = [
        (.train, trainPattern), (.bus, busAfter), (.bus, busBefore), (.bus, busAlone), (.drive, drivePattern), (.walk, walkPattern), (.cycle, cyclePattern)
    ]

    /// Words that say nothing about the way.
    private static let filler: Set<String> = [
        "we", "i", "you", "the", "a", "an", "by", "on", "in", "with", "using", "via", "to", "from", "then", "and", "take", "takes", "get", "catch", "go", "ride",
        "usually", "always", "normally", "mostly", "just", "there", "it", "its", "it's", "is", "that", "after", "first", "again", "off", "rest", "of", "way", "s",
        "for", "travel", "next", "our", "my", "part", "last", "bit", "car", "number", "tube", "underground", "train", "bus", "up", "along", "home", "please", "remember"
    ]

    // MARK: On its own screen

    /// The steps in what was typed. Empty when there are none.
    public static func steps(in text: String) -> ReadWay {
        let read = scan(tidy(text))
        return ReadWay(name: nil, steps: read.steps, problem: read.problem)
    }

    // MARK: In the conversation

    /// A way told in so many words, or nil for anything else.
    /// - Parameter known: whether something in the calendar or a way already kept goes by this name. "We walk to school"
    ///   is only taken as a way when it does; "We get to school on the 43 bus" says so by itself.
    public static func read(_ text: String, known: (String) -> Bool = { _ in false }) -> ReadWay? {
        let line = tidy(text)
        guard !line.isEmpty, line.count <= maxLength, !line.hasSuffix("?"), CaptureReader.match(day, in: line) == nil else { return nil }
        var name: String?
        var rest = line
        var isTold = false, saysWhere = false
        for lead in leads {
            guard let match = CaptureReader.match(lead, in: line), let said = match.string(1) else { continue }
            name = place(said)
            rest = String(line[match.range.upperBound...])
            isTold = true
            saysWhere = true
            break
        }
        if !isTold {
            guard let start = CaptureReader.match("^(?:we|i)\\s+(?:usually\\s+|always\\s+|normally\\s+)?(take|get|catch|drive|walk|cycle|go)\\b", in: line) else { return nil }
            // "I get", "we take", with a bus, a line or a train after it.
            isTold = ["take", "get", "catch", "go"].contains(start.string(1)?.lowercased() ?? "")
        }
        let read = scan(rest)
        guard !read.steps.isEmpty || read.problem != nil, read.left.allSatisfy({ filler.contains($0) }) else { return nil }
        var steps = read.steps
        // "I get the 43 bus to work": the last step ends where the way does, so that is its name. Told where to first,
        // or with more after it, where a step ends is only part of the way.
        if name == nil, let last = steps.last, last.kind != .train, let end = last.to {
            name = place(end)
            steps[steps.count - 1] = without(last)
        }
        // Only on foot, by bike or by car, and to nowhere Inglenook has heard of: a sentence about something else.
        if steps.allSatisfy({ [.drive, .walk, .cycle].contains($0.kind) }), read.problem == nil {
            if let name, !saysWhere, !known(name) { return nil }
            if name == nil, !onlyThat.contains(bare(line)) { return nil }
        }
        if name == nil, !isTold, read.problem != nil { return nil }
        return ReadWay(name: name, steps: steps, problem: read.problem)
    }

    private static let onlyThat: Set<String> = ["we drive", "i drive", "we walk", "i walk", "we cycle", "i cycle", "we go by car", "i go by car"]

    /// The answer to "Which place or event is that for?": a few words, and not a question or another subject.
    public static func place(answering text: String) -> String? {
        var line = tidy(text)
        guard !line.hasSuffix("?"), CaptureReader.match(day, in: line) == nil else { return nil }
        if let match = CaptureReader.match("^(?:it'?s\\s+|that'?s\\s+)?(?:for\\s+|to\\s+)", in: line) { line = String(line[match.range.upperBound...]) }
        let said = words(line)
        guard (1...6).contains(said.count), let first = said.first, !asks.contains(first) else { return nil }
        return place(line)
    }

    /// Words that open a question or ask for something else, spoken with no question mark.
    private static let asks: Set<String> = [
        "what", "what's", "whats", "how", "how's", "when", "when's", "who", "who's", "where", "where's", "why", "which", "is", "are", "do", "does", "did", "can", "could",
        "will", "would", "should", "shall", "any", "add", "show", "tell", "remind", "put", "move", "delete", "find", "play", "turn", "stop", "cancel", "yes", "no", "ok",
        "okay", "never", "nothing", "nowhere", "we", "i", "good"
    ]

    /// "To get to work I take", "We get to ballet on", "For ballet we", "The way to work is". Group 1 is the place.
    private static let leads: [String] = [
        "^(?:we|i)\\s+(?:usually\\s+|always\\s+|normally\\s+)?(?:get|go|travel)\\s+to\\s+(.+?)\\s+(?=(?:by|on|via|using|in\\s+the\\s+car)\\b)",
        "^(?:to\\s+get|getting|when\\s+we\\s+go|when\\s+i\\s+go)\\s+to\\s+(.+?),?\\s+(?=(?:we|i|is|means)\\b)",
        "^for\\s+(.+?),?\\s+(?=(?:we|i)\\s+(?:usually\\s+|always\\s+|normally\\s+)?(?:take|get|catch|drive|walk|cycle|go)\\b)",
        "^(?:the|our|my)\\s+way\\s+to\\s+(.+?)\\s+(?=is\\b)"
    ]

    // MARK: Reading

    private struct Scan {
        var steps: [WayStep] = []
        var problem: String?
        /// What is left once the steps are taken out.
        var left: [String] = []
    }

    private struct Found {
        var range: Range<String.Index>
        var step: WayStep?
        var problem: String?
    }

    private static func scan(_ line: String) -> Scan {
        var result = Scan()
        var rest = line
        while result.steps.count < Way.maxSteps, let next = earliest(in: rest) {
            result.left += words(String(rest[..<next.range.lowerBound]))
            if let step = next.step { result.steps.append(step) }
            if let problem = next.problem, result.problem == nil { result.problem = problem }
            rest = String(rest[next.range.upperBound...])
        }
        result.left += words(rest)
        return result
    }

    private static func earliest(in text: String) -> Found? {
        var found: [Found] = []
        for (kind, pattern) in patterns {
            guard let match = CaptureReader.match(pattern, in: text), let read = step(kind, match) else { continue }
            found.append(Found(range: match.range, step: read))
        }
        for (name, line) in lineWords {
            guard let match = CaptureReader.match("\\b" + name + "\\b" + ending, in: text) else { continue }
            found.append(Found(range: match.range, step: WayStep.line(line, to: match.string(1))))
        }
        if let match = CaptureReader.match("\\b(?:london\\s+)?overground(?:\\s+line)?\\b" + ending, in: text) {
            found.append(Found(range: match.range, step: nil, problem: whichOverground))
        }
        if let match = CaptureReader.match("\\btrains?\\b(?!\\s+from\\b)" + ending, in: text) {
            found.append(Found(range: match.range, step: nil, problem: whichStations))
        }
        // The first in the words, and of two that start together the longer.
        return found.min { a, b in
            a.range.lowerBound == b.range.lowerBound ? a.range.upperBound > b.range.upperBound : a.range.lowerBound < b.range.lowerBound
        }
    }

    private static func step(_ kind: WayStep.Kind, _ match: CaptureReader.Match) -> WayStep? {
        switch kind {
        case .train:
            guard let from = match.string(1).flatMap(RailStations.station), let to = match.string(2).flatMap(RailStations.station) else { return nil }
            return .train(from: from, to: to)
        case .bus: return match.string(1).flatMap { WayStep.bus($0, to: match.string(2)) }
        case .drive: return .drive(to: match.string(1))
        case .walk: return .walk(to: match.string(1))
        case .cycle: return .cycle(to: match.string(1))
        case .line: return nil
        }
    }

    /// Each line's name as a pattern. Most need "line" after them: Victoria is a station too, and a circle is a circle.
    private static let lineWords: [(String, TransitLine)] = TransitLine.allCases.map { (pattern(for: $0), $0) }

    static func pattern(for line: TransitLine) -> String {
        switch line {
        case .hammersmithCity: "hammersmith(?:\\s+(?:(?:&|and)\\s+)?city)?\\s+line"
        case .waterlooCity: "waterloo\\s+(?:(?:&|and)\\s+)?city\\s+line"
        case .elizabeth: "(?:elizabeth|lizzie)\\s+line"
        case .dlr: "(?:dlr|docklands\\s+light\\s+railway)"
        case .tram: "(?:london\\s+)?trams?"
        case .bakerloo: "bakerloo(?:\\s+line)?"
        default: line.rawValue + "\\s+line"
        }
    }

    /// The line named in some words, for "How's the Northern line?".
    static func line(in text: String) -> TransitLine? {
        lineWords.first { CaptureReader.match("\\b" + $0.0 + "\\b", in: text) != nil }?.1
    }

    // MARK: Tidying

    /// One line, with straight apostrophes, no full stop, and the stations with "and" in them written so that the word doesn't end a step.
    private static func tidy(_ text: String) -> String {
        var line = MealText.oneLine(String(text.prefix(maxLength + 50))).replacingOccurrences(of: "\u{2019}", with: "'")
        for (said, written) in [("highbury and islington", "Highbury & Islington"), ("harrow and wealdstone", "Harrow & Wealdstone"),
                                ("portsmouth and southsea", "Portsmouth & Southsea"), ("hammersmith and city", "Hammersmith & City"),
                                ("waterloo and city", "Waterloo & City")] {
            line = line.replacingOccurrences(of: said, with: written, options: .caseInsensitive)
        }
        while let last = line.last, last == "." || last == "!" || last == " " { line.removeLast() }
        return line
    }

    private static func place(_ said: String) -> String? {
        var name = said.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".,;:!")))
        for small in ["the ", "my ", "our "] where name.lowercased().hasPrefix(small) {
            name.removeFirst(small.count)
            break
        }
        guard name.contains(where: \.isLetter), name.count <= Way.maxNameLength, name.split(separator: " ").count <= 8 else { return nil }
        return name
    }

    private static func without(_ step: WayStep) -> WayStep {
        switch step.kind {
        case .drive: .drive()
        case .walk: .walk()
        case .cycle: .cycle()
        case .bus: step.route.flatMap { WayStep.bus($0) } ?? step
        case .line: step.line.map { WayStep.line($0) } ?? step
        case .train: step
        }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber || $0 == "'") }.map(String.init)
    }

    private static func bare(_ text: String) -> String { words(text).joined(separator: " ") }

    /// In small letters, with nothing but the words and their apostrophes, for a question.
    static func plainWords(_ text: String) -> String { bare(tidy(text)) }
}
