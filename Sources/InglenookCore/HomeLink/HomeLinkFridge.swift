import Foundation

// What goes to the home's screen: seven days of events from the calendars picked, the meals planned,
// the chores and the shopping list, each only if it was switched on. Nothing else has a place in it, so
// notes, places, guests, gifts, money, health and allergies can't go by mistake.
//
// Events and meals go whole, and take the place of what this phone sent before. Chores and shopping are
// shared with the other adults, so only what changed goes, each with the time it changed; the newest wins.
//
// Left out whatever was picked: anything marked Only me, and anything that may be a trip away, since
// that says when the house is empty (Michael, 26 Dec 2026).

/// One part of what a home may be sent, each off to start with.
public enum HomeLinkPart: String, Codable, Sendable, CaseIterable, Hashable {
    case events, meals, chores, shopping
}

/// What the person chose to send.
public struct HomeLinkChoices: Codable, Sendable, Hashable {
    /// The calendars picked, by identifier. None to start with.
    public var calendars: Set<String>
    public var meals: Bool
    public var chores: Bool
    public var shopping: Bool

    public init(calendars: Set<String> = [], meals: Bool = false, chores: Bool = false, shopping: Bool = false) {
        self.calendars = calendars
        self.meals = meals
        self.chores = chores
        self.shopping = shopping
    }

    enum CodingKeys: String, CodingKey { case calendars, meals, chores, shopping }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        calendars = (try? c.decodeIfPresent(Set<String>.self, forKey: .calendars)) ?? []
        meals = (try? c.decodeIfPresent(Bool.self, forKey: .meals)) ?? false
        chores = (try? c.decodeIfPresent(Bool.self, forKey: .chores)) ?? false
        shopping = (try? c.decodeIfPresent(Bool.self, forKey: .shopping)) ?? false
    }

    public var isEmpty: Bool { calendars.isEmpty && !meals && !chores && !shopping }

    public mutating func setCalendar(_ id: String, on: Bool) {
        calendars.remove(id)
        if on { calendars.insert(id) }
    }
}

/// The message itself, as the home reads it.
public struct HomeLinkFridge: Codable, Sendable, Hashable {
    public struct Event: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        /// A moment in UTC, or a day for an all-day event.
        public var start: String
        /// The moment it ends, or for an all-day event the day after its last.
        public var end: String
        public var allDay: Bool
        /// Whose it is, by the names on this phone. Empty when it is no one's in particular.
        public var who: [String]

        enum CodingKeys: String, CodingKey { case id, title, start, end, allDay = "all_day", who }
    }

    public struct Meal: Codable, Sendable, Hashable {
        public var day: String
        public var slot: String
        public var title: String
        /// The earlier dish it is made from, such as "Sunday's roast chicken". Left out when there is none.
        public var uses: String?

        static let mostUses = 40
    }

    /// A chore that is new or changed, or one that has gone.
    public struct Chore: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var at: String
        public var title: String?
        public var who: String?
        /// The day it is next due. Ticking one off moves it on.
        public var due: String?
        public var gone: Bool?
    }

    /// A line of the shopping list that is new or changed, or one that has gone. Its id is the food's
    /// plain name, so the same thing on two phones is one line.
    public struct Line: Codable, Sendable, Hashable, Identifiable {
        public var id: String
        public var at: String
        public var text: String?
        public var done: Bool?
        public var gone: Bool?
    }

    /// "Wed 30 Dec, 16:00 to 17:00", for See exactly what goes.
    public static func when(_ event: Event, calendar: Calendar) -> String {
        guard !event.allDay, let start = HomeLink.date(event.start), let end = HomeLink.date(event.end) else {
            return dayText(event.start, calendar: calendar) + ", all day"
        }
        return "\(dayText(MealDay.stamp(start, calendar: calendar), calendar: calendar)), \(BriefingBuilder.time(start, calendar)) to \(BriefingBuilder.time(end, calendar))"
    }

    /// "Wed 30 Dec" for "2026-12-30".
    public static func dayText(_ stamp: String, calendar: Calendar) -> String {
        guard let day = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: day)
    }

    /// What is switched on. The home deletes what this phone sent of any part that isn't here.
    public var parts: [HomeLinkPart]
    public var events: [Event]
    public var meals: [Meal]
    public var chores: [Chore]
    public var shopping: [Line]
}

/// What this phone has read, for working out a message.
public struct HomeLinkSeen: Sendable {
    public var events: [FamilyEvent]
    public var reminders: [FamilyReminder]
    public var meals: MealBook
    public var onlyMe: OnlyMe
    /// Whether Inglenook may read calendars and reminders now. A part it may not read isn't sent.
    public var readsCalendars: Bool
    public var readsReminders: Bool
    public var now: Date
    public var calendar: Calendar

    public init(events: [FamilyEvent], reminders: [FamilyReminder], meals: MealBook, onlyMe: OnlyMe,
                readsCalendars: Bool, readsReminders: Bool, now: Date, calendar: Calendar) {
        self.events = events
        self.reminders = reminders
        self.meals = meals
        self.onlyMe = onlyMe
        self.readsCalendars = readsCalendars
        self.readsReminders = readsReminders
        self.now = now
        self.calendar = calendar
    }

    /// Today and the six days after.
    var days: DateInterval {
        let today = calendar.startOfDay(for: now)
        return DateInterval(start: today, end: calendar.date(byAdding: .day, value: 7, to: today) ?? today)
    }
}

/// Anything that may say the family is away. It errs on the side of leaving out.
enum HomeLinkTrips {
    private static let words = "\\b(holidays?|hotel|airbnb|camping|campsite|caravan|glamping|sleepovers?|overnight|city break|mini ?break|travel(?:ling)?|ferry|airport"
        + "|going away|(?:we're|weekend|nights?) away|away (?:for|from|until|till|in|with)|stay(?:ing)? (?:at|with|in)|trips?|check[- ]?out|depart(?:s|ure)?|boarding)\\b"

    static func mayBeTrip(_ event: FamilyEvent, calendar: Calendar) -> Bool {
        if lastsOvernight(event, calendar: calendar) || PassportCheck.isTrip(event) { return true }
        return saysTrip(event.title)
    }

    static func saysTrip(_ text: String) -> Bool {
        CaptureReader.match(words, in: text) != nil && CaptureReader.match(PassportCheck.notTravel, in: text) == nil
    }

    /// True for an all-day event of more than a day, and a timed one that is still on at 4 the next morning.
    static func lastsOvernight(_ event: FamilyEvent, calendar: Calendar) -> Bool {
        let first = calendar.startOfDay(for: event.start)
        guard let next = calendar.date(byAdding: .day, value: 1, to: first) else { return true }
        if event.isAllDay { return event.end.addingTimeInterval(-1) >= next }
        guard let four = calendar.date(byAdding: .hour, value: 4, to: next) else { return true }
        return event.end > four
    }
}

/// Works out each part from what this phone has read. Plain code.
enum HomeLinkBuilder {
    static let mostEvents = 200, mostMeals = 100, mostChores = 200, mostWho = 10
    /// Chores and shopping lines in one message. Any more go in the next.
    static let mostChanges = 100

    /// The week's events in the calendars picked, soonest first, and how many were left out as maybe trips.
    static func events(_ seen: HomeLinkSeen, calendars picked: Set<String>) -> (events: [HomeLinkFridge.Event], leftOut: Int) {
        let days = seen.days, calendar = seen.calendar
        let picked = picked.subtracting(seen.onlyMe.calendars)
        var leftOut = 0
        var kept: [HomeLinkFridge.Event] = []
        for event in seen.onlyMe.forOthers(seen.events).sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            let copies = event.inCalendars.filter { picked.contains($0.calendarID) }
            guard let first = copies.first, event.takesTime, event.end > days.start, event.start < days.end else { continue }
            guard !HomeLinkTrips.mayBeTrip(event, calendar: calendar) else {
                leftOut += 1
                continue
            }
            let title = HomeLinkText.line(event.title)
            guard !title.isEmpty, kept.count < mostEvents else { continue }
            var who: [String] = []
            for copy in copies {
                let name = HomeLinkText.line(copy.person ?? "", most: 40)
                if !name.isEmpty, !who.contains(name), who.count < mostWho { who.append(name) }
            }
            let start: String, end: String
            if event.isAllDay {
                let day = calendar.startOfDay(for: event.start)
                start = MealDay.stamp(day, calendar: calendar)
                end = MealDay.stamp(calendar.date(byAdding: .day, value: 1, to: day) ?? day, calendar: calendar)
            } else {
                start = HomeLink.stamp(event.start)
                end = HomeLink.stamp(event.end)
            }
            kept.append(.init(id: HomeLinkSeal.id("event", first.id), title: title, start: start, end: end, allDay: event.isAllDay, who: who))
        }
        return (kept, leftOut)
    }

    /// The week's dishes, by day and slot: the title, and the earlier dish it is made from as Meals says it. Not who
    /// eats it, a swap, a recipe or what else is in the kitchen.
    static func meals(_ seen: HomeLinkSeen) -> [HomeLinkFridge.Meal] {
        let days = (0..<7).compactMap { seen.calendar.date(byAdding: .day, value: $0, to: seen.days.start) }
            .map { MealDay.stamp($0, calendar: seen.calendar) }
        let dishes = days.flatMap { day in
            seen.meals.plan.meals(on: day).flatMap { meal in
                meal.dishes.map { dish -> HomeLinkFridge.Meal in
                    let uses = seen.meals.earlierDish(for: dish).map { HomeLinkText.words($0, most: HomeLinkFridge.Meal.mostUses) }
                    return HomeLinkFridge.Meal(day: day, slot: meal.slot.rawValue, title: HomeLinkText.line(dish.title), uses: uses)
                }
            }
        }
        return Array(dishes.filter { !$0.title.isEmpty }.prefix(mostMeals))
    }

    /// Open chores by the id the home knows them by, the soonest due if there are too many.
    static func chores(_ seen: HomeLinkSeen) -> [String: FamilyReminder] {
        let open = seen.onlyMe.forOthers(seen.reminders).filter { $0.isChore && !$0.isDone && !HomeLinkText.line($0.title).isEmpty }
            .sorted { ($0.due ?? .distantFuture, $0.id) < ($1.due ?? .distantFuture, $1.id) }
        return Dictionary(open.prefix(mostChores).map { (HomeLinkSeal.id("chore", $0.noteKey), $0) }, uniquingKeysWith: { first, _ in first })
    }

    static func chore(_ reminder: FamilyReminder, id: String, at: Date, calendar: Calendar) -> HomeLinkFridge.Chore {
        let who = HomeLinkText.line(reminder.person ?? "", most: 40)
        return .init(id: id, at: HomeLink.stamp(at), title: HomeLinkText.line(reminder.title), who: who.isEmpty ? nil : who,
                     due: reminder.due.map { MealDay.stamp($0, calendar: calendar) }, gone: nil)
    }

    /// The shopping list's lines that aren't Only me, by their plain name. One still to buy stands for any
    /// of the same name already ticked.
    static func shopping(_ meals: MealBook, onlyMe: OnlyMe) -> [String: GroceryItem] {
        var lines: [String: GroceryItem] = [:]
        for item in meals.list.items where !item.key.isEmpty && !onlyMe.isMarked(.listItem, item.id.uuidString) {
            if let there = lines[item.key], !there.ticked || item.ticked { continue }
            lines[item.key] = item
        }
        return lines
    }

    static func line(_ item: GroceryItem, at: Date) -> HomeLinkFridge.Line {
        .init(id: item.key, at: HomeLink.stamp(at), text: HomeLinkText.line(item.line), done: item.ticked, gone: nil)
    }

    /// What a chore or a line says, so a change to it is noticed. Kept in place of the words themselves.
    static func fingerprint(_ chore: FamilyReminder, calendar: Calendar) -> String {
        let said = Self.chore(chore, id: "", at: .distantPast, calendar: calendar)
        return HomeLinkSeal.hash([said.title ?? "", said.who ?? "", said.due ?? ""].joined(separator: "\n"))
    }

    static func fingerprint(_ item: GroceryItem) -> String {
        HomeLinkSeal.hash([HomeLinkText.line(item.line), item.ticked ? "done" : "open"].joined(separator: "\n"))
    }
}
