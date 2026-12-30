import Foundation

/// Something a person may want a hand with (30 Dec 2026). They pick from these eight, and the rest of Inglenook stays
/// out of sight until it is asked for. It says what shows and never what may be read: that is each source's own switch.
public enum HelpArea: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case days, meals, house, children, daysOut, money, myself, remembering

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .days: "The family's days"
        case .meals: "Meals and shopping"
        case .house: "The house"
        case .children: "The children"
        case .daysOut: "Days out"
        case .money: "Money"
        case .myself: "Looking after myself"
        case .remembering: "Remembering things"
        }
    }

    /// What it is, in a line under its name.
    public var line: String {
        switch self {
        case .days: "Who is where, what clashes, and who is coming."
        case .meals: "What's for dinner, and one shopping list."
        case .house: "What's running low, the washing, and what's due."
        case .children: "Stars, firsts, collections and things to make."
        case .daysOut: "Somewhere to go, and what to take."
        case .money: "Bills before they're due, and where it goes."
        case .myself: "A rough day, sitting down to one thing, and moving."
        case .remembering: "To-dos, check-ins, birthdays and presents."
        }
    }

    /// As it goes in the middle of a sentence.
    public var words: String {
        switch self {
        case .days: "the family's days"
        case .meals: "meals and shopping"
        case .house: "the house"
        case .children: "things for the children"
        case .daysOut: "days out"
        case .money: "money"
        case .myself: "looking after yourself"
        case .remembering: "remembering things"
        }
    }

    /// What it has to read to be any use, and nothing it could do without.
    public var needs: [ConnectorID] {
        switch self {
        case .days: [.calendar]
        case .money, .remembering: [.reminders]
        case .daysOut: [.daysOut]
        case .meals, .house, .children, .myself: []
        }
    }

    /// The buttons that go on when it is chosen (`AreaSupports.swift`). Each only offers something, and none ever asks or
    /// reminds.
    public var supports: [ExtraSupportFeature] {
        switch self {
        case .myself: [.sitWithMe, .roughDay]
        case .remembering: [.breakDown]
        case .days, .meals, .house, .children, .daysOut, .money: []
        }
    }

    /// "Meals and shopping, the house and money".
    public static func list(_ areas: some Sequence<HelpArea>) -> String {
        let wanted = Set(areas)
        let words = allCases.filter { wanted.contains($0) }.map(\.words)
        let line = words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
}

// MARK: What each thing is for

// A thing shows when any of its areas is wanted. One with none always may.

extension HomePart {
    public var areas: Set<HelpArea> {
        switch self {
        case .week, .today, .coming: [.days]
        case .checkIns: [.remembering]
        case .toDos: [.remembering, .days]
        case .visitors: [.days, .house]
        case .house: [.house]
        case .aims: [.days, .myself]
        case .movement: [.myself]
        case .support: [.myself, .remembering]
        case .meals, .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts: feature?.areas ?? []
        }
    }
}

extension HouseFeature {
    public var areas: Set<HelpArea> {
        switch self {
        case .meals, .shopping: [.meals]
        case .bills, .money: [.money]
        case .chores: [.children, .house]
        case .daysOut: [.daysOut]
        case .collections: [.children]
        case .gifts: [.remembering]
        }
    }
}

extension HomeAside {
    public var areas: Set<HelpArea> {
        switch self {
        case .timer, .whatIUse, .skills, .mailDates, .hiddenCalendars, .startHere: []
        case .sitter, .questions, .lookBack: [.children]
        case .goodMorning, .covers, .clashes, .visitTomorrow: [.days]
        case .occasions: [.days, .remembering]
        case .packing, .outing: [.daysOut]
        case .craft: [.children, .daysOut]
        case .dinnerTonight, .afterDinner: [.meals]
        case .gifts: [.remembering]
        case .nextWeek, .extraSupport: [.myself, .remembering]
        case .statement: [.money]
        }
    }
}
