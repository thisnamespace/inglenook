import Foundation

// What a problem on the way means for the day: which steps to ask about and when, one line about it, how much sooner
// to leave, and the answers to "How are the trains?". Plain code (rule 12). Good service is only said when asked.

/// What is wrong on the way to one event.
public struct WayTrouble: Sendable, Hashable {
    /// One sentence for each thing: "The Northern line has severe delays."
    public var lines: [String]
    /// How much sooner to leave. Not for a drive: Apple Maps' time has the traffic in it already.
    public var extraMinutes: Int
    /// Something on the way isn't running, so leaving sooner won't do.
    public var needsAnotherWay: Bool
    /// What was found, for whose words they are and when they were said.
    public var findings: [WayFinding]

    public var words: String { lines.joined(separator: " ") + (needsAnotherWay ? " Look for another way." : "") }
    /// When Inglenook last looked, or nil when only the drive is slow.
    public var lookedAt: Date? { findings.map(\.at).min() }
}

public enum WayNews {
    /// Asked for again once it is this old.
    public static let goodFor: TimeInterval = 10 * 60
    /// Older than this it isn't said at all: lines change by the minute.
    public static let saidFor: TimeInterval = 30 * 60
    /// A small delay is said, and allowed for, only this close to the event. One that lasts is said all day.
    public static let near: TimeInterval = 3 * 3600
    /// The most look-ups at once.
    public static let mostChecks = 6
    static let mostExtra = 60
    /// A drive this much longer than usual is worth saying, if it is a fifth longer as well.
    static let slower = 10

    // MARK: What to ask

    /// The steps of a way that can be asked about, each once and in order. Walking, a bus outside London and a station
    /// with no code have nothing to ask.
    public static func checks(for way: Way) -> [WayCheck] {
        var checks: [WayCheck] = []
        for step in way.steps {
            let check: WayCheck? = switch step.kind {
            case .line: step.line.map { WayCheck.line($0) }
            case .bus: way.londonBuses ? step.route.map { WayCheck.bus($0) } : nil
            case .train: trains(step)
            case .drive, .walk, .cycle: nil
            }
            if let check, !checks.contains(check) { checks.append(check) }
        }
        return checks
    }

    private static func trains(_ step: WayStep) -> WayCheck? {
        guard let from = step.from?.code, let to = step.station?.code, from != to else { return nil }
        return .trains(from: from, to: to)
    }

    /// The names a person gave the two stations of a check, to hold the answer to.
    public static func names(for check: WayCheck, in ways: [Way]) -> (from: String, to: String)? {
        guard case .trains(let from, let to) = check,
              let step = ways.flatMap(\.steps).first(where: { $0.from?.code == from && $0.station?.code == to }),
              let start = step.from?.name, let end = step.station?.name else { return nil }
        return (start, end)
    }

    /// An event someone still travels to today.
    public static func isAhead(_ event: FamilyEvent, now: Date, calendar: Calendar) -> Bool {
        event.takesTime && !event.isAllDay && event.start > now && calendar.isDate(event.start, inSameDayAs: now)
    }

    /// What to look up now for today's events, the soonest first. National Rail's board is of the next two hours, so its
    /// trains wait until the event is near.
    /// - Parameter tried: when each was last asked about, whatever came of it. One that failed waits as long as one that didn't.
    public static func due(events: [FamilyEvent], book: WayBook, known: [WayCheck: WayFinding], tried: [WayCheck: Date] = [:], now: Date, calendar: Calendar,
                           isOn: (ConnectorID) -> Bool) -> [WayCheck] {
        guard !book.ways.isEmpty else { return [] }
        var due: [WayCheck] = []
        for event in events.filter({ isAhead($0, now: now, calendar: calendar) }).sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            guard let way = book.way(for: event) else { continue }
            for check in checks(for: way) where !due.contains(check) && isOn(check.source) {
                if case .trains = check, event.start.timeIntervalSince(now) > near { continue }
                if let found = known[check], isFresh(found, now: now, for: goodFor) { continue }
                if let last = tried[check], isRecent(last, now: now, for: goodFor) { continue }
                due.append(check)
            }
        }
        return Array(due.prefix(mostChecks))
    }

    static func isFresh(_ found: WayFinding, now: Date, for length: TimeInterval) -> Bool { isRecent(found.at, now: now, for: length) }

    private static func isRecent(_ date: Date, now: Date, for length: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -60 && age < length
    }

    // MARK: What it means

    /// What is wrong on the way to an event, or nil when nothing is or nobody has looked.
    /// - Parameter travelSeconds: Apple Maps' time for the drive, with the traffic as it is.
    public static func trouble(on way: Way, to start: Date, travelSeconds: TimeInterval?, known: [WayCheck: WayFinding], now: Date) -> WayTrouble? {
        guard start > now else { return nil }
        let isNear = start.timeIntervalSince(now) <= near
        let found = checks(for: way).compactMap { known[$0] }
            .filter { isFresh($0, now: now, for: saidFor) && $0.state.isTrouble && (isNear || $0.state.lasts) }
        var lines = found.map(\.words)
        if isNear, let slow = slowDrive(way, travelSeconds) { lines.append(slow) }
        guard !lines.isEmpty else { return nil }
        let extra = isNear ? found.compactMap(\.extraMinutes).reduce(0, +) : 0
        return WayTrouble(lines: lines, extraMinutes: min(extra, mostExtra), needsAnotherWay: found.contains { $0.state.needsAnotherWay }, findings: found)
    }

    /// "The drive is 20 minutes longer than usual.", to the nearest five.
    static func slowDrive(_ way: Way, _ seconds: TimeInterval?) -> String? {
        guard way.isDrive, let usual = way.usualMinutes, let seconds, seconds.isFinite, seconds > 0, seconds < 24 * 3600 else { return nil }
        let over = Int((seconds / 60).rounded()) - usual
        guard over >= slower, over * 5 >= usual else { return nil }
        return "The drive is \((over + 2) / 5 * 5) minutes longer than usual."
    }

    /// One line for an event: when to leave, and why that is sooner. Nil with neither.
    /// - Parameter time: how a time is written, so the device's 12 or 24 hour setting decides.
    public static func line(leaveBy: Date?, trouble: WayTrouble?, time: (Date) -> String) -> String? {
        let leave = leaveBy.map { LeaveByPlanner.label($0, time: time) }
        guard let trouble else { return leave }
        guard let leave else { return trouble.words }
        let sooner = trouble.extraMinutes > 0 ? ", \(trouble.extraMinutes) minutes sooner than usual" : ""
        return "\(leave)\(sooner). \(trouble.words)"
    }

    /// The trouble on an event's own screen, with what was allowed for it.
    public static func why(_ trouble: WayTrouble, leavesSooner: Bool) -> String {
        guard trouble.extraMinutes > 0 else { return trouble.words }
        return trouble.words + (leavesSooner ? " Leave by is \(trouble.extraMinutes) minutes sooner for it." : " Allow \(trouble.extraMinutes) minutes more.")
    }

    /// A drive that was asked about: slower than usual, or how long it is now. Nil when Apple Maps hasn't said.
    public static func drive(_ way: Way, travelSeconds: TimeInterval?) -> String? {
        guard way.isDrive, let seconds = travelSeconds, seconds.isFinite, seconds > 0, seconds < 24 * 3600 else { return nil }
        return slowDrive(way, seconds) ?? "The drive to \(way.name) is about \(Int((seconds / 60).rounded())) minutes."
    }

    /// For the morning said aloud: "The Northern line has severe delays, on the way to Ballet." The same trouble on the
    /// way to two things is said once.
    public static func morning(_ troubles: [(event: FamilyEvent, trouble: WayTrouble)]) -> [String] {
        var said = Set<String>(), lines: [String] = []
        for (event, trouble) in troubles.sorted(by: { ($0.event.start, $0.event.id) < ($1.event.start, $1.event.id) }) {
            let new = trouble.lines.filter { said.insert($0).inserted }
            guard let last = new.last else { continue }
            let ending = String(last.dropLast()) + ", on the way to \(BriefingBuilder.short(event.title))."
            let whole: [String] = Array(new.dropLast()) + [ending] + (trouble.needsAnotherWay ? ["Look for another way."] : [])
            lines.append(whole.joined(separator: " "))
        }
        return lines
    }

    // MARK: Tell me

    /// For whoever switched on "Tell me if my way there has a problem": one for each event, an hour and a half before it
    /// or more for a longer journey. It says when Inglenook looked, since it can't look again until it is opened. No line,
    /// station or stop is named outside the lock.
    public static func nudges(_ troubles: [(event: FamilyEvent, trouble: WayTrouble)], travelSeconds: [String: TimeInterval], level: BriefingLevel,
                              now: Date, calendar: Calendar) -> [Nudge] {
        guard level != .off else { return [] }
        let nudges = troubles.sorted { ($0.event.start, $0.event.id) < ($1.event.start, $1.event.id) }.compactMap { event, trouble -> Nudge? in
            let fire = event.start.addingTimeInterval(-lead(travelSeconds[event.id]))
            guard fire > now else { return nil }
            let place = level == .details ? BriefingBuilder.short(event.title) : "your next event"
            let when = trouble.lookedAt.map { "At \(BriefingBuilder.time($0, calendar)) there" } ?? "When Inglenook last looked, there"
            var nudge = Nudge(key: NudgeBuilder.key("way", event.id, String(Int(event.start.timeIntervalSince1970))), kind: .leaveBy, fire: fire,
                              title: "Check the way there", body: "\(when) was a problem on the way to \(place). Open Inglenook to look again.")
            nudge.preview = .way
            return nudge
        }
        return Array(nudges.prefix(3))
    }

    /// In half hours, so that a journey a minute longer doesn't move it.
    static func lead(_ seconds: TimeInterval?) -> TimeInterval {
        let halves = ((seconds ?? 0) / 1800).rounded(.up)
        return max(90 * 60, halves * 1800 + 3600)
    }
}

/// A question about the way, read by plain code. Nil for anything else.
public enum WayQuestion: Sendable, Hashable {
    /// "How are the trains?": the ways of today, or all of them.
    case all
    /// "Any problems getting to work?"
    case way(String)
    /// "How's the Northern line?"
    case line(TransitLine)
    case bus(String)
    /// "How do we get to ballet?": what was said, read back.
    case howTo(String)

    private static let when: String = "(?: (?:today|now|running|looking|doing|right now|this morning|this afternoon|this evening|at the moment|ok|okay|all right))*$"
    private static let problems: String = "^(?:are there |is there |have we got )?any (?:problems?|delays?|disruptions?|trouble|issues?)"
    private static let things: String = "(?:trains?|tubes?|underground|overground|bus|buses|lines?|way|journey|commute|travel)"
    private static let working: String = "(?:running|ok|okay|working|open|on time|all right|late|delayed|closed|any good)"

    private static let ways: [String] = [
        problems + " (?:with )?(?:getting|going) to (.+?)" + when,
        problems + " (?:on|with) (?:the|my|our) (?:way|journey|commute|trip|route) to (.+?)" + when,
        "^(?:how(?: is|'s|s)|is) (?:the|my|our) (?:way|journey|commute|trip|route) to (.+?)(?: clear)?" + when,
        "^(?:will|can) (?:we|i) get to (.+?) (?:ok|okay|all right|on time)" + when
    ]
    private static let everything: [String] = [
        "^how(?: is|'s|s| are|'re) (?:the|my|our) " + things + when,
        "^(?:is|are) (?:the|my|our) " + things + " " + working + when,
        problems + " (?:on|with) (?:the |my |our )?" + things + when,
        "^(?:are there |is there )?any (?:train|tube|bus|travel) (?:problems?|delays?|disruptions?|trouble|issues?)" + when,
        "^(?:are there |is there )?any (?:delays|travel disruption)" + when
    ]
    private static let howTos: [String] = [
        "^how do (?:we|i) (?:usually |normally )?get to (.+)$",
        "^what(?: is|'s|s) (?:the|my|our) way to (.+)$"
    ]

    public static func read(_ text: String) -> WayQuestion? {
        let line = WayReader.plainWords(text)
        guard !line.isEmpty, line.count <= 120 else { return nil }
        for pattern in ways {
            if let place = CaptureReader.match(pattern, in: line)?.string(1) { return .way(place) }
        }
        for pattern in howTos {
            if let place = CaptureReader.match(pattern, in: line)?.string(1) { return .howTo(place) }
        }
        if everything.contains(where: { CaptureReader.match($0, in: line) != nil }) { return .all }
        // One line or bus, with nothing else in the question: the name is taken out and what is left must be about how it runs.
        if let named = WayReader.line(in: line), asksHow(line, naming: WayReader.pattern(for: named)) { return .line(named) }
        // A number alone could be a time, so a bus has "the" or "bus" with it.
        let route = "((?:[a-z]{1,3})?[0-9]{1,3}[a-z]?)"
        for pattern in hows("(?:number )?" + route + " bus") + hows("(?:number )?" + route, the: "the ") {
            if let number = CaptureReader.match(pattern, in: line)?.string(1).flatMap(WayStep.cleanedRoute) { return .bus(number) }
        }
        return nil
    }

    private static func hows(_ name: String, the: String = "(?:the )?") -> [String] {
        let said = the + name
        let how = "^how(?: is|'s|s| are) " + said + when
        let running = "^(?:is|are) " + said + " " + working + when
        return [how, running, problems + " (?:on|with) " + said + when]
    }

    private static func asksHow(_ line: String, naming name: String) -> Bool {
        hows(name).contains { CaptureReader.match($0, in: line) != nil }
    }
}

/// What is said back.
public enum WayWords {
    public static let whichPlace = "Which place or event is that for?"
    public static let left = "OK. I haven't kept it."
    public static let handedOver = "Those words were pasted, or came from Siri or a Shortcut, so I haven't kept them. Say it here and I will."
    public static let nothingKnown = "I don't know how you get anywhere yet. Tell me once, such as \u{201C}We get to ballet on the 43 bus\u{201D}."
    public static let notKept = "I haven't kept a way there."

    public static func kept(_ way: Way) -> String {
        var words = "Kept for \(way.name): \(way.words)."
        let missing = way.stationsWithNoCode
        if !missing.isEmpty { words += " I don't know the station code for \(Recipients.list(missing)), so add it before I can check the trains." }
        return words
    }

    public static func howTo(_ way: Way) -> String { "To \(way.name): \(way.words)." }

    public static func off(_ source: ConnectorID, needsKey: Bool) -> String {
        let name = ConnectorManifest.manifest(for: source).name
        return needsKey ? "\(name) needs your own free key before I can look." : "\(name) is off, so I can't look."
    }

    /// Everything found, the worst first, and then what couldn't be. Asked for, so a good service is said.
    public static func report(_ found: [WayFinding], drives: [String] = [], problems: [String] = []) -> String {
        let order = RunningState.allCases
        let sorted = found.enumerated().sorted { a, b in
            let first = order.firstIndex(of: a.element.state) ?? 0, second = order.firstIndex(of: b.element.state) ?? 0
            return first == second ? a.offset < b.offset : first > second
        }.map(\.element.words)
        var lines: [String] = []
        for line in sorted + drives + problems where !lines.contains(line) { lines.append(line) }
        return lines.joined(separator: " ")
    }

    /// Why a look-up gave nothing, for the screen and the conversation.
    public static func problem(_ error: Error, for check: WayCheck) -> String {
        let source = check.source == .tflStatus ? "TfL" : "National Rail"
        switch error {
        case is NetworkGuardError: return "\(source) is off, so nothing was sent."
        case WayStatus.Problem.noKey: return "National Rail needs your own free key."
        case WayStatus.Problem.otherPlace:
            return check.source == .tflStatus ? "TfL answered about something else, so I haven't used it."
                : "National Rail has other stations for those codes. Check them in How we get there."
        case WayStatus.Problem.unreadable: return "\(source) sent something I couldn't read."
        case BrainError.provider(let status, _):
            switch status {
            case 401, 403: return check.source == .tflStatus ? "TfL wouldn't answer." : "National Rail didn't accept your key. Check it in Settings, Connections."
            case 400, 404: return check.source == .tflStatus ? "TfL doesn't know that one." : "National Rail doesn't know one of those station codes."
            case 429: return "\(source) asks for a pause between look-ups. Try again in a minute."
            default: return "\(source) isn't answering at the moment."
            }
        default: return "\(source) didn't answer. Check the connection and try again."
        }
    }
}
