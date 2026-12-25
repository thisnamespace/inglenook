import Foundation

/// One copy the all-copies cards couldn't change or delete, named by its calendar.
public struct CopyRefusal: Sendable, Equatable {
    public var copy: CalendarCopy
    public var message: String

    public init(copy: CalendarCopy, message: String) {
        self.copy = copy
        self.message = message
    }
}

/// What "Change all N copies" or "Delete all N copies" did, copy by copy.
public struct CopiesOutcome: Sendable, Equatable {
    public var done: [CalendarCopy] = []
    public var refused: [CopyRefusal] = []

    public init(done: [CalendarCopy] = [], refused: [CopyRefusal] = []) {
        self.done = done
        self.refused = refused
    }

    /// "Saved Swimming in 3 calendars." with a line for each copy left alone, naming its calendar:
    /// "Not changed in Ella: This occurrence of Swimming on Thursday 14 January at 16:00 is no
    /// longer in the calendar, so nothing was changed."
    public func sentence(_ verb: String, title: String) -> String {
        var lines: [String] = []
        if !done.isEmpty {
            lines.append(done.count == 1
                ? "\(verb) \(title) in \(done[0].calendarTitle)."
                : "\(verb) \(title) in \(done.count) calendars.")
        }
        for refusal in refused {
            let name = refusal.copy.calendarTitle.isEmpty ? "one calendar" : refusal.copy.calendarTitle
            lines.append("Not changed in \(name): \(refusal.message)")
        }
        return lines.joined(separator: " ")
    }
}

/// The copies of one event in several calendars (`SameEvent`), each found on its own: its own
/// identifier and its own occurrence date, through `OccurrenceResolver`. A copy whose day can't be
/// found is refused and named, and never redirected to the first day of its series; the others
/// still change.
public enum OccurrenceCopies {
    /// Finds every copy first, then acts on each one found. `act` changes or removes that one
    /// occurrence only; an error from it refuses that copy.
    public static func each<S: OccurrenceStore>(_ copies: [CalendarCopy], title: String?, in store: S,
                                                calendar: Calendar = .current,
                                                _ act: (CalendarCopy, S.Item) throws -> Void) -> CopiesOutcome {
        var outcome = CopiesOutcome()
        var found: [(CalendarCopy, S.Item)] = []
        for copy in copies {
            switch OccurrenceResolver.resolve(EventOccurrenceRef(token: copy.id), in: store, title: title, calendar: calendar) {
            case .success(let item): found.append((copy, item))
            case .failure(let refusal): outcome.refused.append(CopyRefusal(copy: copy, message: refusal.message))
            }
        }
        for (copy, item) in found {
            do {
                try act(copy, item)
                outcome.done.append(copy)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                outcome.refused.append(CopyRefusal(copy: copy, message: message))
            }
        }
        return outcome
    }
}
