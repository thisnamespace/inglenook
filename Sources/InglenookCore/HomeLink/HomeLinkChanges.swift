import Foundation

// What happened on the home's screen since this phone last asked. A tick holds no words, only which
// line or chore, so it is carried out as the outside shopping lists' ticks are: the person chose it by
// linking the home and switching that part on. Anything else waits for a tap (rule 4), and a kind this
// version doesn't know is passed over.

/// One thing that happened at home.
public struct HomeLinkChange: Codable, Sendable, Hashable {
    /// The home's own number for it. They only go up.
    public var number: Int
    public var at: Date
    public var what: String
    /// The line or chore it is about.
    public var itemID: String
    /// For a chore: the day it was ticked for.
    public var day: String?
    /// For something new: the words.
    public var text: String?

    enum CodingKeys: String, CodingKey { case number = "seq", at, what, itemID = "id", day, text }

    public init(number: Int, at: Date, what: String, itemID: String, day: String? = nil, text: String? = nil) {
        self.number = number
        self.at = at
        self.what = what
        self.itemID = itemID
        self.day = day
        self.text = text
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        number = try c.decode(Int.self, forKey: .number)
        guard let moment = HomeLink.date(try c.decode(String.self, forKey: .at)) else { throw HomeLinkError.unreadable }
        at = moment
        what = try c.decode(String.self, forKey: .what)
        itemID = try c.decode(String.self, forKey: .itemID)
        day = try? c.decodeIfPresent(String.self, forKey: .day)
        text = try? c.decodeIfPresent(String.self, forKey: .text)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(number, forKey: .number)
        try c.encode(HomeLink.stamp(at), forKey: .at)
        try c.encode(what, forKey: .what)
        try c.encode(itemID, forKey: .itemID)
        try c.encodeIfPresent(day, forKey: .day)
        try c.encodeIfPresent(text, forKey: .text)
    }
}

/// The home's answer to "what has changed?".
public struct HomeLinkChanges: Decodable, Sendable {
    /// The most taken from one answer.
    static let most = 200

    public var changes: [HomeLinkChange]
    /// The number of the last thing that happened, in this answer or before it.
    public var last: Int
    public var more: Bool

    enum CodingKeys: String, CodingKey { case changes, last, more }

    /// A change that can't be read is passed over, not the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let read = ((try? c.decodeIfPresent([Lenient<HomeLinkChange>].self, forKey: .changes)) ?? []).compactMap(\.value)
        changes = Array(read.sorted { $0.number < $1.number }.prefix(Self.most))
        last = try c.decode(Int.self, forKey: .last)
        more = (try? c.decodeIfPresent(Bool.self, forKey: .more)) ?? false
    }
}

/// Something the home asked for that waits for the person's tap. In memory only.
public struct HomeLinkQuestion: Sendable, Hashable, Identifiable {
    public enum What: Sendable, Hashable {
        /// Someone added it at home. The words are theirs.
        case add
        /// Someone took its tick off at home.
        case putBack
    }

    public var number: Int
    public var what: What
    public var itemID: String
    public var text: String

    public var id: Int { number }
}

/// What to do about the home's changes on this phone.
public struct HomeLinkPlan: Sendable, Equatable {
    public struct Chore: Sendable, Equatable {
        public var reminder: FamilyReminder
        public var day: Date
    }

    /// Items on the shopping list to tick.
    public var tickItems: [UUID] = []
    /// Chores to tick off in Reminders.
    public var tickChores: [Chore] = []
    /// What waits for a tap.
    public var questions: [HomeLinkQuestion] = []
    /// Chores ticked at home that this phone may not tick, because Reminders isn't at Read and write.
    public var heldChores = 0
    /// The numbers dealt with, once this is carried out.
    public var handled: [Int] = []
    /// The lines ticked, by their plain name, and when.
    var lines: [String: Date] = [:]
}

extension HomeLinkState {
    /// Works out what the changes mean here. The newest wins: a line changed on this phone after it was
    /// ticked at home is left as it is.
    public func plan(for changes: [HomeLinkChange], seen: HomeLinkSeen, mayTickChores: Bool) -> HomeLinkPlan {
        var plan = HomeLinkPlan()
        let lines = HomeLinkBuilder.shopping(seen.meals, onlyMe: seen.onlyMe)
        let chores = choices.chores && seen.readsReminders ? HomeLinkBuilder.chores(seen) : [:]
        // The home's clock may be a little ahead of this phone's at midnight.
        let latest = MealDay.stamp(seen.now.addingTimeInterval(60 * 60), calendar: seen.calendar)
        for change in changes where change.number > cursor && !handled.contains(change.number) {
            switch change.what {
            case "shopping.tick" where choices.shopping:
                let changedHere = shopping.items[change.itemID]?.at ?? .distantPast
                if let line = lines[change.itemID], !line.ticked, changedHere <= change.at {
                    plan.tickItems += seen.meals.list.items.filter {
                        $0.key == line.key && !$0.ticked && !seen.onlyMe.isMarked(.listItem, $0.id.uuidString)
                    }.map(\.id)
                    plan.lines[change.itemID] = change.at
                }
            case "chore.tick" where choices.chores:
                guard mayTickChores, seen.readsReminders else {
                    // Kept until it may be ticked.
                    plan.heldChores += 1
                    continue
                }
                // Only the day it was ticked for: once it has moved on, another phone has done it.
                if let chore = chores[change.itemID], let due = chore.due, let day = change.day, day <= latest,
                   let date = MealDay.date(day, calendar: seen.calendar), MealDay.stamp(due, calendar: seen.calendar) <= day,
                   !plan.tickChores.contains(where: { $0.reminder.id == chore.id }) {
                    plan.tickChores.append(.init(reminder: chore, day: date))
                }
            case "shopping.add" where choices.shopping:
                let text = HomeLinkText.line(change.text ?? "", most: GroceryItem.maxNameLength)
                let key = GroceryBuilder.key(for: text)
                if !key.isEmpty, lines[key].map(\.ticked) ?? true {
                    plan.questions.append(.init(number: change.number, what: .add, itemID: key, text: text))
                    continue
                }
            case "shopping.untick" where choices.shopping:
                if let line = lines[change.itemID], line.ticked, (shopping.items[change.itemID]?.at ?? .distantPast) <= change.at {
                    plan.questions.append(.init(number: change.number, what: .putBack, itemID: change.itemID, text: line.name))
                    continue
                }
            default:
                break
            }
            plan.handled.append(change.number)
        }
        return plan
    }
}
