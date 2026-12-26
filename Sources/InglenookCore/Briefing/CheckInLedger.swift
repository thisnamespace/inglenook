import Foundation

/// Done pressed on a check-in's notification while Inglenook is locked. The one thing written
/// outside the vault from the lock screen (rule 10): a line holds the check-in's random id, the
/// day and the time, and no title, name or question. Unlocking moves the lines into the vault.
public enum CheckInLedger {
    public struct Line: Codable, Sendable, Equatable {
        /// The check-in's random id, as the notification already carries it.
        public var checkIn: String
        /// The day the ask was for, as `CheckInPlanner.stamp` writes it.
        public var day: String
        /// When Done was pressed, which is the time recorded.
        public var at: Date

        public init(checkIn: String, day: String, at: Date) {
            self.checkIn = checkIn
            self.day = day
            self.at = at
        }
    }

    /// The most lines taken in at one unlock, and the most the file may hold.
    public static let most = 200

    /// One line of text, ending in a new line, so a press can be added to the end of the file
    /// without reading it.
    public static func encode(_ line: Line) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        var data = (try? encoder.encode(line)) ?? Data()
        data.append(0x0A)
        return data
    }

    /// The lines in a file's contents. A line that can't be read is passed over.
    public static func lines(from data: Data) -> [Line] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return data.split(separator: 0x0A).prefix(most).compactMap { try? decoder.decode(Line.self, from: Data($0)) }
    }
}

extension CheckInLog {
    /// Takes in Done pressed while locked, oldest first, each at the time it was pressed. A line is
    /// dropped when its check-in no longer exists, when it was pressed on another day than the ask
    /// was for, or when that day already has Done or Skip. A day closed as Not marked, because
    /// Done came after the last ask, takes the Done. Returns how many were recorded.
    @discardableResult
    public mutating func absorb(ledger lines: [CheckInLedger.Line], checkIns: [CheckIn], now: Date, calendar: Calendar) -> Int {
        var recorded = 0
        for line in lines.sorted(by: { $0.at < $1.at }) {
            guard let checkIn = checkIns.first(where: { $0.id == line.checkIn }),
                  line.at <= now,
                  CheckInPlanner.stamp(line.at, calendar) == line.day,
                  (entry(checkIn.id, day: line.day)?.outcome ?? .notMarked) == .notMarked,
                  (try? completeStep(checkIn, at: line.at, now: line.at, calendar: calendar)) != nil else { continue }
            recorded += 1
        }
        return recorded
    }
}

/// A check-in due on one day, as kept outside the vault for the widget's tick and for Siri.
public struct LockScreenCheckIn: Codable, Sendable, Equatable, Identifiable {
    /// The check-in's random id.
    public var checkIn: String
    /// The day it is due, as `CheckInPlanner.stamp` writes it.
    public var day: String
    /// The day's first ask.
    public var from: Date
    /// The question, at `.details` only. Nil at `.summary`.
    public var title: String?

    public var id: String { checkIn + "-" + day }

    public init(checkIn: String, day: String, from: Date, title: String? = nil) {
        self.checkIn = checkIn
        self.day = day
        self.from = from
        self.title = title
    }
}

extension CheckInPlanner {
    /// The check-ins still unanswered today and due on the days after, worded at the briefing level:
    /// none with the briefing off, no question at `.summary`. A routine is left out, since ticking
    /// one step needs the vault. `titles` maps a reminder's id to its title, read live.
    public static func lockScreenItems(checkIns: [CheckIn], log: CheckInLog, level: BriefingLevel, titles: [String: String] = [:],
                                       now: Date, days: Int = 7, calendar: Calendar) -> [LockScreenCheckIn] {
        guard level != .off else { return [] }
        var items: [LockScreenCheckIn] = []
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            for checkIn in checkIns where checkIn.routineSteps.count <= 1 {
                guard case .waiting = log.state(of: checkIn, on: day, now: now, calendar: calendar),
                      let from = checkIn.time(checkIn.start, on: day, calendar: calendar) else { continue }
                var title: String?
                if level == .details {
                    switch checkIn.subject {
                    case .own(let question): title = NeverOutside.title(question)
                    case .reminder(let id): title = titles[id].map(NeverOutside.title)
                    }
                }
                items.append(LockScreenCheckIn(checkIn: checkIn.id, day: stamp(day, calendar), from: from, title: title))
            }
        }
        return items.sorted { ($0.from, $0.checkIn) < ($1.from, $1.checkIn) }
    }

    /// Those due today and not yet ticked in the ledger. With `started`, only those whose first
    /// ask has passed, which is what the widget shows.
    public static func waiting(_ items: [LockScreenCheckIn], ledger: [CheckInLedger.Line], now: Date,
                               started: Bool = false, calendar: Calendar) -> [LockScreenCheckIn] {
        let today = stamp(now, calendar)
        return items.filter { item in
            item.day == today && (!started || item.from <= now)
                && !ledger.contains { $0.checkIn == item.checkIn && $0.day == item.day }
        }
    }
}
