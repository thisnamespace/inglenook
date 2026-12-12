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
    /// was for, or when that day already has an answer. Returns how many were recorded.
    @discardableResult
    public mutating func absorb(ledger lines: [CheckInLedger.Line], checkIns: [CheckIn], now: Date, calendar: Calendar) -> Int {
        var recorded = 0
        for line in lines.sorted(by: { $0.at < $1.at }) {
            guard let checkIn = checkIns.first(where: { $0.id == line.checkIn }),
                  line.at <= now,
                  CheckInPlanner.stamp(line.at, calendar) == line.day,
                  entry(checkIn.id, day: line.day) == nil,
                  (try? completeStep(checkIn, at: line.at, now: line.at, calendar: calendar)) != nil else { continue }
            recorded += 1
        }
        return recorded
    }
}
