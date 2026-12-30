import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// How a line, a London bus or the trains between two stations are running now. Two sources, each off by default:
//
// - Transport for London's Unified API, a public look-up (rule 1): sent the line's or the bus's name, and nothing
//   else. It needs no key for up to 50 requests a minute.
// - National Rail's live departures (Darwin), through the Rail Data Marketplace, with the person's own free key:
//   sent the two stations' codes.
//
// Neither is sent home, an event, who is going, when or why. What comes back is someone else's words, so nothing in
// it is acted on or told to a brain, and only words from here are said aloud. Theirs show on the screen, shortened.

/// One thing to look up. Everything a request holds comes from this, and it can hold only a line from a fixed list,
/// a bus's number or two station codes.
public enum WayCheck: Sendable, Hashable {
    case line(TransitLine)
    case bus(String)
    case trains(from: String, to: String)

    public var source: ConnectorID {
        switch self {
        case .line, .bus: .tflStatus
        case .trains: .nationalRail
        }
    }

    public var host: String {
        switch self {
        case .line, .bus: WayStatus.tflHost
        case .trains: WayStatus.railHost
        }
    }

    /// What its line in the Sent log says. The line or stations aren't named there.
    public var purpose: String {
        switch self {
        case .line: "How a line is running"
        case .bus: "How a bus is running"
        case .trains: "Trains between two stations"
        }
    }

    /// What goes, for the Sent log's count.
    public var bytesSent: Int {
        switch self {
        case .line(let line): line.rawValue.utf8.count
        case .bus(let route): route.utf8.count
        case .trains(let from, let to): from.utf8.count + to.utf8.count
        }
    }
}

/// How something is running, from good to not at all.
public enum RunningState: String, Sendable, Hashable, CaseIterable {
    case good
    /// Something is said, such as a lift that is out, that doesn't slow the journey.
    case note
    /// Shut for the night, which isn't a fault.
    case night
    case minor, reduced, changed, severe, partClosed, closed

    /// Worth saying to someone going that way.
    public var isTrouble: Bool {
        switch self {
        case .good, .note, .night: false
        case .minor, .reduced, .changed, .severe, .partClosed, .closed: true
        }
    }

    /// Likely to last until later in the day, so said however far off the journey is. The rest is only said close to it.
    var lasts: Bool {
        switch self {
        case .severe, .partClosed, .closed: true
        case .good, .note, .night, .minor, .reduced, .changed: false
        }
    }

    /// No other way of saying it: leaving sooner doesn't help when it isn't running.
    var needsAnotherWay: Bool { self == .closed || self == .partClosed }

    /// The worst of several.
    static func worst(_ states: [RunningState]) -> RunningState? {
        states.max { (allCases.firstIndex(of: $0) ?? 0) < (allCases.firstIndex(of: $1) ?? 0) }
    }
}

/// What a look-up found.
public struct WayFinding: Sendable, Hashable {
    public var check: WayCheck
    public var state: RunningState
    /// Said and shown, in Inglenook's own words: "The Northern line has severe delays."
    public var words: String
    /// What to allow on top of the journey. Nil when nobody has said, or when leaving sooner wouldn't help.
    public var extraMinutes: Int?
    /// What TfL or National Rail says about it, as plain text and shortened. Shown under their name, never said aloud.
    public var theirs: String?
    public var at: Date

    public init(check: WayCheck, state: RunningState, words: String, extraMinutes: Int? = nil, theirs: String? = nil, at: Date) {
        self.check = check
        self.state = state
        self.words = words
        self.extraMinutes = extraMinutes
        self.theirs = theirs
        self.at = at
    }
}

public enum WayStatus {
    public static let tflHost = "api.tfl.gov.uk"
    public static let railHost = "api1.raildata.org.uk"
    /// Where a person gets their own key.
    public static let railKeySite = "https://raildata.org.uk"
    /// As much of an answer as is read. A line's status is a few kilobytes, and a board of ten trains well under this.
    public static let mostBytes = 1_000_000
    /// The longest one look-up may take.
    public static let longest: TimeInterval = 20

    /// TfL's terms ask for these words wherever its data is shown.
    public static let tflCredit = "Powered by TfL Open Data. Contains OS data \u{00A9} Crown copyright and database rights 2016 and Geomni UK Map data \u{00A9} and database rights 2019."
    /// National Rail asks to be named as where the data comes from.
    public static let railCredit = "Powered by National Rail Enquiries."

    public static func credit(for source: ConnectorID) -> String? {
        switch source {
        case .tflStatus: tflCredit
        case .nationalRail: railCredit
        default: nil
        }
    }

    public enum Problem: Error, Equatable, Sendable {
        case unreadable
        /// The answer was about something else, so none of it is used.
        case otherPlace
        case noKey
    }

    // MARK: Asking

    /// The request for one check. Nil for trains with no key, and for a bus or a code that isn't one.
    public static func request(for check: WayCheck, railKey: String?) -> URLRequest? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = check.host
        switch check {
        case .line(let line):
            parts.path = "/Line/\(line.rawValue)/Status"
        case .bus(let route):
            guard let number = WayStep.cleanedRoute(route) else { return nil }
            parts.path = "/Line/\(number.lowercased())/Status"
        case .trains(let from, let to):
            guard let start = RailStation.cleaned(from), let end = RailStation.cleaned(to), railKey != nil else { return nil }
            // National Rail's own time window, the next two hours: asking about another would say when.
            parts.path = "/1010-live-departure-board-dep1_2/LDBWS/api/20220120/GetDepBoardWithDetails/\(start)"
            parts.queryItems = [URLQueryItem(name: "numRows", value: "10"), URLQueryItem(name: "filterCrs", value: end), URLQueryItem(name: "filterType", value: "to")]
        }
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Inglenook", forHTTPHeaderField: "User-Agent")
        if case .trains = check, let key = railKey.flatMap(WayBook.cleanedKey) { request.setValue(key, forHTTPHeaderField: "x-apikey") }
        request.timeoutInterval = 8
        return request
    }

    // MARK: Reading an answer

    public static func read(_ data: Data, for check: WayCheck, names: (from: String, to: String)? = nil, at now: Date, calendar: Calendar) throws -> WayFinding {
        switch check {
        case .line(let line): return try tfl(data, id: line.rawValue, name: the(line), check: check, at: now)
        case .bus(let route): return try tfl(data, id: route, name: "the \(route) bus", check: check, at: now)
        case .trains(let from, let to):
            guard let start = RailStation(name: names?.from ?? from, code: from), let end = RailStation(name: names?.to ?? to, code: to) else { throw Problem.unreadable }
            return try RailBoard.read(data, from: start, to: end, at: now, calendar: calendar)
        }
    }

    /// "the Northern line", "the London trams".
    public static func the(_ line: TransitLine) -> String { "the \(line.label)" }

    private static func tfl(_ data: Data, id: String, name: String, check: WayCheck, at now: Date) throws -> WayFinding {
        guard data.count <= mostBytes, let lines = try? JSONSerialization.jsonObject(with: data) as? [Any] else { throw Problem.unreadable }
        // Only the one that was asked about: an answer about another says nothing about this one.
        let found = lines.compactMap { $0 as? [String: Any] }.first { ($0["id"] as? String)?.lowercased() == id.lowercased() }
        guard let ours = found else { throw lines.isEmpty ? Problem.unreadable : Problem.otherPlace }
        let statuses = (ours["lineStatuses"] as? [Any] ?? []).prefix(20).compactMap { $0 as? [String: Any] }
        let read = statuses.compactMap { status -> (state: RunningState, reason: String?)? in
            guard let severity = status["statusSeverity"] as? Int, let state = running(severity) else { return nil }
            return (state: state, reason: plain(status["reason"] as? String))
        }
        guard let worst = RunningState.worst(read.map(\.state)) else { throw Problem.unreadable }
        let reason = read.first { $0.state == worst && $0.reason != nil }?.reason
        return WayFinding(check: check, state: worst, words: sentence(name, worst), extraMinutes: allowance(worst), theirs: reason, at: now)
    }

    /// TfL's numbers for how a line is running. Nil for one this version doesn't know, which is then not guessed at.
    static func running(_ severity: Int) -> RunningState? {
        switch severity {
        case 10, 18: .good
        case 12, 13, 17, 19: .note
        case 20: .night
        case 9: .minor
        case 7: .reduced
        case 0, 8, 14, 15: .changed
        case 6: .severe
        case 3, 5, 11: .partClosed
        case 1, 2, 4, 16: .closed
        default: nil
        }
    }

    static func sentence(_ name: String, _ state: RunningState) -> String {
        let start = SearchShield.capitalisedFirst(name), isMany = name.hasSuffix("trams")
        let has = isMany ? "have" : "has", runs = isMany ? "are" : "is"
        switch state {
        case .good: return "\(start) \(has) a good service."
        case .note: return "\(start) \(runs) running, with a notice from TfL."
        case .night: return "\(start) \(runs) closed for the night."
        case .minor: return "\(start) \(has) minor delays."
        case .reduced: return "\(start) \(has) a reduced service."
        case .changed: return "\(start) \(runs) running differently from usual."
        case .severe: return "\(start) \(has) severe delays."
        case .partClosed: return "Part of \(name) is closed."
        case .closed: return "\(start) \(runs) not running."
        }
    }

    /// TfL says how bad a delay is and never how long, so this is a rule and is said to be one ("How this works").
    static func allowance(_ state: RunningState) -> Int? {
        switch state {
        case .minor, .reduced, .changed: 10
        case .severe: 20
        case .good, .note, .night, .partClosed, .closed: nil
        }
    }

    // MARK: Someone else's words

    public static let longestNote = 240

    /// Their words as plain text on one line: no markup, links or characters that can't be seen, and not too long.
    static func plain(_ text: String?) -> String? {
        guard let text else { return nil }
        var line = String(text.prefix(4_000))
        line = line.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        for (code, character) in [("&nbsp;", " "), ("&lt;", " "), ("&gt;", " "), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] {
            line = line.replacingOccurrences(of: code, with: character)
        }
        line = line.replacingOccurrences(of: "(?i)\\b(?:https?://|www\\.)\\S+", with: " ", options: .regularExpression)
        let seen = line.unicodeScalars.map { scalar -> Character in
            switch scalar.properties.generalCategory {
            case .control, .format, .privateUse, .surrogate, .unassigned, .lineSeparator, .paragraphSeparator: " "
            default: Character(scalar)
            }
        }
        line = MealText.oneLine(String(seen))
        guard line.contains(where: \.isLetter) else { return nil }
        guard line.count > longestNote else { return line }
        // Cut at a word.
        let cut = line.prefix(longestNote)
        let end = cut.lastIndex(of: " ") ?? cut.endIndex
        return String(cut[..<end]) + "\u{2026}"
    }
}

/// National Rail's next trains from one station that call at another.
enum RailBoard {
    /// A train this late is worth saying.
    static let late = 5
    /// How many of the next trains are held against the clock.
    static let next = 3
    static let mostExtra = 90

    struct Train: Equatable {
        /// Minutes after midnight.
        var due: Int
        /// When it is expected. Nil while it is delayed and nobody has said until when.
        var expected: Int?
        var isCancelled: Bool
        var reason: String?
    }

    static func read(_ data: Data, from: RailStation, to: RailStation, at now: Date, calendar: Calendar) throws -> WayFinding {
        guard data.count <= WayStatus.mostBytes, let board = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let place = board["locationName"] as? String else { throw WayStatus.Problem.unreadable }
        // Both ends by name, so a code that belongs to somewhere else is found out and not believed.
        guard RailStations.isSame(place, from), let end = board["filterLocationName"] as? String, RailStations.isSame(end, to) else { throw WayStatus.Problem.otherPlace }
        let trains = (board["trainServices"] as? [Any] ?? []).prefix(20).compactMap { ($0 as? [String: Any]).flatMap(train) }
        let notes = (board["nrccMessages"] as? [Any] ?? []).prefix(10).compactMap { ($0 as? [String: Any])?["Value"] as? String }.compactMap(WayStatus.plain)
        let check = WayCheck.trains(from: from.code ?? "", to: to.code ?? ""), names = "from \(from.name) to \(to.name)"
        guard !trains.isEmpty else {
            return WayFinding(check: check, state: .note, words: "National Rail lists no direct trains \(names) in the next two hours.", theirs: notes.first, at: now)
        }
        let cancelled = trains.filter(\.isCancelled).count
        let extra = wait(trains)
        let unknown = trains.contains { !$0.isCancelled && $0.expected == nil }
        let reason = trains.first { $0.reason != nil && ($0.isCancelled || $0.expected == nil || lateness($0) >= late) }?.reason
        var parts: [String] = [], state = RunningState.good
        if cancelled == trains.count {
            parts = [trains.count == 1 ? "The next train \(names) is cancelled" : "The next \(trains.count) trains \(names) are all cancelled"]
            state = .closed
        } else {
            if cancelled > 0 { parts.append("\(cancelled) of the next \(trains.count) trains \(names) \(cancelled == 1 ? "is" : "are") cancelled") }
            let worst = trains.prefix(next).filter { !$0.isCancelled }.map(lateness).max() ?? 0
            if worst >= late {
                parts.append(parts.isEmpty ? "Trains \(names) are running up to \(worst) minutes late" : "others are up to \(worst) minutes late")
            } else if unknown {
                parts.append(parts.isEmpty ? "Trains \(names) are delayed, and National Rail doesn't say by how long" : "others are delayed")
            }
            if !parts.isEmpty { state = cancelled * 2 >= trains.count || worst >= 20 ? .severe : .minor }
        }
        let words = parts.isEmpty ? "Trains \(names) are on time." : parts.joined(separator: ", and ") + "."
        let allows = state.isTrouble && state != .closed && extra >= late
        let theirs = state.isTrouble ? (reason ?? notes.first) : notes.first
        return WayFinding(check: check, state: state, words: words, extraMinutes: allows ? min(extra, mostExtra) : nil, theirs: theirs, at: now)
    }

    private static func train(_ json: [String: Any]) -> Train? {
        guard let due = clock(json["std"] as? String) else { return nil }
        let said = (json["etd"] as? String ?? "").trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "*"))).lowercased()
        let isCancelled = json["isCancelled"] as? Bool == true || json["filterLocationCancelled"] as? Bool == true || said == "cancelled"
        let expected: Int? = said == "on time" || said.isEmpty || said == "no report" ? due : clock(said)
        let reason = json[isCancelled ? "cancelReason" : "delayReason"] as? String
        return Train(due: due, expected: isCancelled ? nil : expected, isCancelled: isCancelled, reason: WayStatus.plain(reason))
    }

    /// "09:05" as minutes after midnight.
    static func clock(_ text: String?) -> Int? {
        guard let parts = text?.split(separator: ":"), parts.count == 2, parts.allSatisfy({ $0.count == 2 }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    /// Round midnight, and none when the second comes before the first.
    static func minutes(from: Int, to: Int) -> Int {
        let after = (to - from + 1440) % 1440
        return after > 720 ? 0 : after
    }

    static func lateness(_ train: Train) -> Int { train.expected.map { minutes(from: train.due, to: $0) } ?? 0 }

    /// The longest anyone would wait past the time of one of the next few trains, for whichever runs first after it.
    static func wait(_ trains: [Train]) -> Int {
        trains.indices.prefix(next).map { index -> Int in
            let from = trains[index].due
            return trains[index...].compactMap { train in train.expected.map { minutes(from: from, to: $0) } }.min() ?? 0
        }.max() ?? 0
    }
}
