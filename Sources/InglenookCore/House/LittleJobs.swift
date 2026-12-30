import Foundation

/// Small jobs that fit a moment of the day, ready to pick. Each opens the usual form for a chore, or for a check-in
/// where Inglenook can't add to Reminders, filled in to change first. None is there until someone adds it.
public enum LittleJob: String, CaseIterable, Sendable, Identifiable {
    case bins, washingDownstairs, teeth, clothes

    public var id: String { rawValue }

    /// As a chore.
    public var title: String {
        switch self {
        case .bins: "Put the bins out"
        case .washingDownstairs: "Bring the washing downstairs"
        case .teeth: "Brush teeth before leaving"
        case .clothes: "Pick up clothes"
        }
    }

    /// As a check-in's question.
    public var question: String {
        switch self {
        case .bins: "Are the bins out?"
        case .washingDownstairs: "Is the washing downstairs?"
        case .teeth: "Teeth brushed?"
        case .clothes: "Clothes picked up?"
        }
    }

    /// The moment it fits, under its name.
    public var moment: String {
        switch self {
        case .bins: "The evening before collection"
        case .washingDownstairs: "At bedtime"
        case .teeth: "In the morning"
        case .clothes: "Before tea"
        }
    }

    /// Minutes after midnight.
    public var minutes: Int {
        switch self {
        case .bins: 19 * 60
        case .washingDownstairs: 19 * 60 + 30
        case .teeth: 8 * 60
        case .clothes: 17 * 60
        }
    }

    public var repeats: ReminderRepeat { self == .bins ? .weekly : .daily }

    /// The next time that moment comes round.
    public func first(now: Date, calendar: Calendar) -> Date { Self.next(minutes, onOrAfter: calendar.startOfDay(for: now), now: now, calendar: calendar) }

    /// Asked once, with an hour to answer.
    public func checkIn(now: Date) -> CheckIn {
        CheckIn(subject: .own(question: question), start: minutes, lastAsk: minutes + 60, created: now)
    }

    fileprivate static func next(_ minutes: Int, onOrAfter day: Date, now: Date, calendar: Calendar) -> Date {
        for offset in 0...1 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: day),
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: date) else { continue }
            if time > now { return time }
        }
        return day
    }
}

/// Bins as chores for the evening before they are collected. With two that take weeks in turn it is two chores, each
/// every other week, so the chore itself says which bin.
public struct BinDays: Sendable, Hashable {
    public static let maxNameLength = 40

    /// The day they are collected: 1 is Sunday, 7 is Saturday.
    public var collected: Int
    /// The bins that take turns, the next one first. Fewer than two names is the same every week.
    public var bins: [String]
    /// Minutes after midnight, the evening before.
    public var minutes: Int

    public init(collected: Int, bins: [String] = [], minutes: Int = LittleJob.bins.minutes) {
        self.collected = min(max(collected, 1), 7)
        self.bins = bins
        self.minutes = minutes
    }

    /// The next evening to put one out.
    public func nextEvening(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now), evening = (collected + 5) % 7 + 1
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today), calendar.component(.weekday, from: day) == evening,
                  let time = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), time > now else { continue }
            return time
        }
        return today
    }

    private var names: [String] {
        bins.map { String(MealText.oneLine($0).prefix(Self.maxNameLength)) }.filter { !$0.isEmpty }
    }

    /// The chores to add.
    public func chores(now: Date, calendar: Calendar) -> [ReminderDraft] {
        let first = nextEvening(now: now, calendar: calendar), bins = names
        guard bins.count >= 2 else {
            let title = bins.first.map { "Put out the \(LaundryPlan.inSentence($0))" } ?? LittleJob.bins.title
            return [ReminderDraft(title: title, due: first, dueHasTime: true, repeats: .weekly)]
        }
        return bins.prefix(2).enumerated().map { index, name in
            ReminderDraft(title: "Put out the \(LaundryPlan.inSentence(name))",
                          due: calendar.date(byAdding: .day, value: index * 7, to: first) ?? first, dueHasTime: true, repeats: .fortnightly)
        }
    }
}
