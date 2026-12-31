import Foundation

// Where everything is (Michael, 30 Dec 2026): Home, Calendar, Family and Settings along the bottom, and You from the
// face on Home. Settings is how the household is set up. What only changes things for you is in You. A setting for one
// feature is on that feature's own page, and the search in Family and in Settings finds every one.

/// One of the four tabs, and You.
public enum MainPlace: String, Codable, CaseIterable, Sendable, Hashable {
    case home, calendar, family, settings, you

    public var title: String {
        switch self {
        case .home: "Home"
        case .calendar: "Calendar"
        case .family: "Family"
        case .settings: "Settings"
        case .you: "You"
        }
    }
}

/// How Calendar is shown. It opens on the week.
public enum CalendarShow: String, CaseIterable, Sendable, Hashable, Identifiable {
    case day, week, everyone

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: "Day"
        case .week: "Week"
        case .everyone: "Everyone"
        }
    }
}

/// The nine places in Family, in the order they are always in.
public enum FamilyPlace: String, CaseIterable, Sendable, Hashable, Identifiable {
    case toDo, shopping, meals, house, daysOut, money, health, stories, tidyUp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toDo: "To do"
        case .shopping: "Shopping list"
        case .meals: "Meals"
        case .house: "The house"
        case .daysOut: "Days out"
        case .money: "Money"
        case .health: "Health"
        case .stories: "Stories"
        case .tidyUp: "Tidy up"
        }
    }

    /// Other words for it, for the search. Never shown. The rest have theirs in `SettingsPlace`.
    private var otherWords: String {
        switch self {
        case .toDo: "todo tasks task reminders reminder chores chore jobs"
        case .health: "steps standing exercise weight food calories tracking vitamins"
        case .tidyUp: "clean photos pictures duplicates screenshots blurry newsletters inbox find a photo dates in your email"
        case .shopping, .meals, .house, .daysOut, .money, .stories: ""
        }
    }

    /// Those a few typed letters may mean, in their usual order. None until something is typed.
    public static func find(_ typed: String) -> [FamilyPlace] {
        let wanted = typed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !wanted.isEmpty else { return [] }
        let settings = Set(SettingsPlace.find(typed).compactMap(\.familyPlace))
        return allCases.filter { place in
            if settings.contains(place) { return true }
            let words = (place.title + " " + place.otherWords).lowercased().split(separator: " ").map(String.init)
            return wanted.allSatisfy { word in words.contains { $0.hasPrefix(word) } }
        }
    }
}

extension SettingsPlace {
    /// The place in Family this is the page of, which the search lists once.
    public var familyPlace: FamilyPlace? {
        switch self {
        case .meals: .meals
        case .shopping: .shopping
        case .house: .house
        case .daysOut: .daysOut
        case .money: .money
        case .stories: .stories
        default: nil
        }
    }

    /// The pages it is reached through, first to last, without its own name.
    public var path: [String] {
        switch self {
        case .connections, .people, .privacy, .screens, .help: [MainPlace.settings.title]
        case .brain: [MainPlace.settings.title]
        case .skills, .spending: [MainPlace.settings.title, "AI"]
        case .sentLog, .knows, .madeByAI, .doneWithoutAsking, .onlyMe: [MainPlace.settings.title, "Privacy"]
        case .pastConversations: ["The conversation"]
        case .backup: [MainPlace.settings.title]
        case .watch: [MainPlace.settings.title, "Screens"]
        case .whatIUse, .about: [MainPlace.settings.title, "Help"]
        case .emails: [MainPlace.settings.title, "Connections", "Capture"]
        case .visitors, .calendars: [MainPlace.settings.title, "People and invites"]
        case .briefing, .travel, .lock, .look, .editHome, .privateChats: [MainPlace.you.title]
        case .evenings, .nextWeek: [MainPlace.you.title, "Notifications"]
        case .extraSupport: [MainPlace.you.title, "What Home shows"]
        case .voice: [MainPlace.you.title, SettingsPlace.look.title]
        case .weekNames, .findTime, .shareDay: [MainPlace.calendar.title]
        case .ways: [MainPlace.you.title, SettingsPlace.travel.title]
        case .checkIns, .stars, .aims: [MainPlace.family.title, FamilyPlace.toDo.title]
        case .recipes: [MainPlace.family.title, FamilyPlace.meals.title]
        case .bills, .moneyLock, .savePayments: [MainPlace.family.title, FamilyPlace.money.title]
        case .steps, .healthPlan: [MainPlace.family.title, FamilyPlace.health.title]
        case .crafts: [MainPlace.family.title, FamilyPlace.daysOut.title]
        case .addByVoice: [MainPlace.family.title, FamilyPlace.shopping.title]
        case .firsts, .collections, .gifts, .wishes, .books, .eatsElsewhere: [MainPlace.family.title, "A person's page"]
        case .meals, .shopping, .house, .daysOut, .money, .stories: [MainPlace.family.title]
        }
    }

    /// "Settings, Privacy", under its name in the search.
    public var whereItIs: String { path.joined(separator: ", ") }
}

/// Where a launch asks to start, by name. The tabs there were before still have a place each.
public enum StartingPlace: Sendable, Hashable {
    case home, conversation, you, settings
    case calendar(CalendarShow)
    case family(FamilyPlace?)

    public init?(named name: String) {
        let name = name.lowercased().filter { !$0.isWhitespace }
        switch name {
        case "home": self = .home
        case "ask", "talk", "conversation": self = .conversation
        case "you": self = .you
        case "settings": self = .settings
        case "calendar": self = .calendar(.week)
        // Today's own screen is Calendar's day, and the Board's day is everyone's.
        case "today": self = .calendar(.day)
        case "board": self = .calendar(.everyone)
        case "family": self = .family(nil)
        default:
            if let shows = CalendarShow(rawValue: name) {
                self = .calendar(shows)
            } else if let place = FamilyPlace.allCases.first(where: { $0.rawValue.lowercased() == name || $0.title.lowercased().filter { !$0.isWhitespace } == name }) {
                self = .family(place)
            } else {
                return nil
            }
        }
    }

    public var place: MainPlace {
        switch self {
        case .home, .conversation: .home
        case .you: .you
        case .settings: .settings
        case .calendar: .calendar
        case .family: .family
        }
    }
}
