import Foundation

/// What a child's frame shows, for the preview on the phone: their first name, up to four of today's
/// chores with a sticker on each done one, and the path to their reward. Read live and never kept.
/// Nothing left over from another day is on it, and nothing says a chore wasn't done.
public struct ChildFrame: Sendable, Equatable {
    public static let width = 800.0
    public static let height = 480.0
    public static let maxChores = 4

    public struct Chore: Sendable, Equatable, Identifiable {
        public var id: String
        public var title: String
        public var isDone: Bool
        /// The sticker on it, once there is one.
        public var sticker: String?
    }

    public var name: String
    public var theme: StickerTheme
    public var chores: [Chore]
    public var path: StickerPath?

    public static func build(_ person: String, reminders: [FamilyReminder], stars: StarBook, stickers: StickerBook,
                             now: Date, calendar: Calendar) -> ChildFrame {
        let day = StarBook.stamp(now, calendar: calendar)
        let done = Set(stars.awards.filter { $0.person == person && $0.day == day }.map(\.choreID))
        let chores = reminders.filter { $0.isChore && $0.person == person }.compactMap { reminder -> Chore? in
            let sticker = stickers.placement(for: reminder.id, externalID: reminder.externalID, day: day)?.sticker
            // A repeating chore moves to its next day once it is ticked, so its star or sticker says it was done.
            let isDone = sticker != nil || done.contains(reminder.id)
            let isToday = reminder.due.map { calendar.isDate($0, inSameDayAs: now) } ?? true
            guard isDone || (isToday && !reminder.isDone) else { return nil }
            return Chore(id: reminder.id, title: reminder.title, isDone: isDone, sticker: sticker)
        }
        // By title, so ticking one never moves another.
        return ChildFrame(name: person.split(separator: " ").first.map(String.init) ?? person,
                          theme: stickers.child(person).theme,
                          chores: Array(chores.sorted { ($0.title, $0.id) < ($1.title, $1.id) }.prefix(maxChores)),
                          path: stickers.path(for: person, stars: stars))
    }
}
