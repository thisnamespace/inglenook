import Foundation

/// One person's day, or everyone's, as plain text to send to a carer, a grandparent or a partner.
/// No account for them and no brain. Plain code: never notes, links, attendees or a calendar's
/// name, and a place or a leave-by time only when the person switches it on in the preview.
///
/// It leaves the house, so it only ever goes on the person's own tap in the share sheet (rule 4).
/// The text is built in memory and never saved.
public enum DayShare {
    public struct Options: Sendable, Equatable {
        /// Nil for everyone.
        public var person: String?
        public var day: Date
        public var includePlaces: Bool
        public var includeLeaveBy: Bool

        public init(person: String? = nil, day: Date, includePlaces: Bool = false, includeLeaveBy: Bool = false) {
            self.person = person
            self.day = day
            self.includePlaces = includePlaces
            self.includeLeaveBy = includeLeaveBy
        }
    }

    /// The heading for events with no person.
    public static let everyone = "Everyone"

    /// The text, such as:
    ///
    ///     Sam, Tuesday 15 December
    ///     08:50 School
    ///     15:30 Swimming
    public static func text(events: [FamilyEvent], options: Options, leaveBy: [String: Date] = [:],
                            calendar: Calendar) -> String {
        let date = dayFormatter(calendar).string(from: options.day)
        let onTheDay = happening(on: options.day, in: events, calendar: calendar)

        if let person = options.person {
            let mine = onTheDay.filter { $0.person == person }
            guard !mine.isEmpty else { return "Nothing on for \(person) on \(date)." }
            return (["\(person), \(date)"] + lines(mine, options: options, leaveBy: leaveBy, calendar: calendar))
                .joined(separator: "\n")
        }

        guard !onTheDay.isEmpty else { return "Nothing on for anyone on \(date)." }
        var blocks = [date]
        let people = Set(onTheDay.compactMap(\.person)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        for person in people {
            let mine = onTheDay.filter { $0.person == person }
            blocks.append(([person] + lines(mine, options: options, leaveBy: leaveBy, calendar: calendar)).joined(separator: "\n"))
        }
        let shared = onTheDay.filter { $0.person == nil }
        if !shared.isEmpty {
            blocks.append(([everyone] + lines(shared, options: options, leaveBy: leaveBy, calendar: calendar)).joined(separator: "\n"))
        }
        return blocks.joined(separator: "\n\n")
    }

    /// Events that touch the day, all-day ones first, then by start.
    static func happening(on day: Date, in events: [FamilyEvent], calendar: Calendar) -> [FamilyEvent] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events
            .filter { $0.start < end && ($0.end > start || ($0.end == $0.start && $0.start >= start)) }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return a.isAllDay }
                return a.start == b.start ? a.title < b.title : a.start < b.start
            }
    }

    static func lines(_ events: [FamilyEvent], options: Options, leaveBy: [String: Date], calendar: Calendar) -> [String] {
        let dayStart = calendar.startOfDay(for: options.day)
        let time = timeFormatter(calendar)
        return events.map { event in
            let when: String
            if event.isAllDay {
                when = "All day"
            } else if event.start < dayStart {
                // Began the day before, such as a night away.
                when = "Until " + time.string(from: event.end)
            } else {
                when = time.string(from: event.start)
            }
            var line = "\(when) \(BriefingBuilder.short(event.title))"
            if options.includePlaces, let place = place(event.location) {
                line += ", " + place
            }
            if options.includeLeaveBy, let leave = leaveBy[event.id] {
                line += " (leave by \(time.string(from: leave)))"
            }
            return line
        }
    }

    /// The place's first line, without a link.
    static func place(_ location: String?) -> String? {
        guard let first = location?.split(whereSeparator: \.isNewline).first else { return nil }
        let words = first.split(separator: " ").filter { word in
            let lower = word.lowercased()
            return !(lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www."))
        }
        let text = BriefingBuilder.short(words.joined(separator: " ")).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        return text.isEmpty ? nil : text
    }

    static func dayFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter
    }

    static func timeFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "HH:mm"
        return formatter
    }
}
