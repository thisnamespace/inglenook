import Foundation

// Where everything is (agreed 1 Jan 2027): Home, Calendar, Everyday, Family and Settings along the bottom. Everyday is what
// the household runs on and your own health. Family is its people, what they do together and what they keep. What only
// changes things for you is first in Settings, and under your face too (`YouView`). A setting for one feature is on that
// feature's own page, and the search in Everyday, Family and Settings finds every one.

/// One of the five tabs, and You.
public enum MainPlace: String, Codable, CaseIterable, Sendable, Hashable {
    case home, calendar, everyday, family, settings, you

    public var title: String {
        switch self {
        case .home: "Home"
        case .calendar: "Calendar"
        case .everyday: "Everyday"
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

/// A named part of Everyday or Family. Each feature is in one of them and nowhere else.
public enum PlaceGroup: String, CaseIterable, Sendable, Hashable, Identifiable {
    case foodAndLists, houseAndMoney, health, doTogether, makeAndKeep

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .foodAndLists: "Food and lists"
        case .houseAndMoney: "House and money"
        case .health: "Health"
        case .doTogether: "Do together"
        case .makeAndKeep: "Make and keep"
        }
    }

    /// The tab it is on.
    public var tab: MainPlace {
        switch self {
        case .foodAndLists, .houseAndMoney, .health: .everyday
        case .doTogether, .makeAndKeep: .family
        }
    }

    public var places: [FeaturePlace] { FeaturePlace.allCases.filter { $0.group == self } }

    public static func on(_ tab: MainPlace) -> [PlaceGroup] { allCases.filter { $0.tab == tab } }
}

/// The features with a place in Everyday or Family, in the order they are always in, so each stays where it was learned.
public enum FeaturePlace: String, CaseIterable, Sendable, Hashable, Identifiable {
    case toDo, shopping, meals, recipes
    case house, bills, money, tidyUp
    case workouts, healthPlan, steps, food
    case daysOut, crafts, stars, aims
    case storyFriends, stories, gifts, collections, firsts, books

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toDo: "To do"
        case .shopping: "Shopping list"
        case .meals: "Meals"
        case .recipes: "Recipes"
        case .house: "The house"
        case .bills: "Bills and renewals"
        case .money: "Money"
        case .tidyUp: "Tidy up"
        case .workouts: "Home workouts"
        case .healthPlan: "Health plan"
        case .steps: "Steps and standing"
        case .food: "Food tracking"
        case .daysOut: "Days out"
        case .crafts: "Things to make"
        case .stars: "Chore stars"
        case .aims: "Family aims"
        case .stories: "Memories"
        case .storyFriends: "Bedtime stories"
        case .gifts: "Gift ideas"
        case .collections: "Collections"
        case .firsts: "Firsts and questions"
        case .books: "My books"
        }
    }

    public var group: PlaceGroup {
        switch self {
        case .toDo, .shopping, .meals, .recipes: .foodAndLists
        case .house, .bills, .money, .tidyUp: .houseAndMoney
        case .workouts, .healthPlan, .steps, .food: .health
        case .daysOut, .crafts, .stars, .aims: .doTogether
        case .stories, .storyFriends, .gifts, .collections, .firsts, .books: .makeAndKeep
        }
    }

    /// The tab it is on.
    public var tab: MainPlace { group.tab }

    /// What it is for, in a line.
    public var line: String {
        switch self {
        case .toDo: "What needs doing, and who is doing it."
        case .shopping: HouseFeature.shopping.line
        case .meals: "Plan the week's dinners."
        case .recipes: "The dishes your family likes."
        case .house: "What runs out, what needs replacing, and the washing."
        case .bills: HouseFeature.bills.line
        case .money: HouseFeature.money.line
        case .tidyUp: "Photos, emails, and things there twice."
        case .workouts: "Strength workouts with the kit you have."
        case .healthPlan: "A goal for the week, at a safe pace."
        case .steps: "Your steps and stand hours, with a goal."
        case .food: "Photos of meals, and what is in the ones you plan."
        case .daysOut: HouseFeature.daysOut.line
        case .crafts: "Ideas for what you have at home."
        case .stars: HouseFeature.chores.line
        case .aims: "Something you are all doing together."
        case .stories: "Your family's own story, a chapter at a time."
        case .storyFriends: "Make up a story together, with characters they invent."
        case .gifts: HouseFeature.gifts.line
        case .collections: HouseFeature.collections.line
        case .firsts: "Children's firsts, and what to ask the doctor."
        case .books: "What you have read and want to read."
        }
    }

    /// The card that is about the same thing on Home, which would say it twice.
    public var homePart: HomePart? {
        switch self {
        case .toDo: .toDos
        case .shopping: .shopping
        case .meals: .meals
        case .house: .house
        case .bills: .bills
        case .money: .money
        case .steps: .movement
        case .daysOut: .daysOut
        case .stars: .chores
        case .aims: .aims
        case .gifts: .gifts
        case .collections: .collections
        case .recipes, .tidyUp, .workouts, .healthPlan, .food, .crafts, .stories, .storyFriends, .firsts, .books: nil
        }
    }

    /// Other words for it, for the search. Never shown. The rest have theirs in `SettingsPlace`.
    private var otherWords: String {
        switch self {
        case .toDo: "todo tasks task reminders reminder chores chore jobs"
        case .workouts: "health exercise strength weights gym training dumbbells fitness"
        case .food: "health calories photos tracking vitamins diet fibre"
        case .storyFriends: "story stories friends characters tale tales book books draw made up"
        case .tidyUp: "clean photos pictures duplicates screenshots blurry newsletters inbox find a photo dates in your email"
        default: ""
        }
    }

    /// Those a few typed letters may mean, in their usual order. None until something is typed.
    public static func find(_ typed: String) -> [FeaturePlace] {
        let wanted = typed.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard !wanted.isEmpty else { return [] }
        let settings = Set(SettingsPlace.find(typed).compactMap(\.feature))
        return allCases.filter { place in
            if settings.contains(place) { return true }
            let words = (place.title + " " + place.otherWords).lowercased().split(separator: " ").map(String.init)
            return wanted.allSatisfy { word in words.contains { $0.hasPrefix(word) } }
        }
    }
}

extension SettingsPlace {
    /// The feature this is the page of, which the search lists once.
    public var feature: FeaturePlace? { FeaturePlace(rawValue: rawValue) }

    /// The pages it is reached through, first to last, without its own name.
    public var path: [String] {
        if let feature { return [feature.tab.title] }
        switch self {
        case .skills, .spending: return [MainPlace.settings.title, "AI"]
        case .sentLog, .knows, .madeByAI, .doneWithoutAsking, .onlyMe: return [MainPlace.settings.title, "Privacy"]
        case .pastConversations: return ["The conversation"]
        case .watch: return [MainPlace.settings.title, "Screens"]
        case .whatIUse, .about: return [MainPlace.settings.title, "Help"]
        case .emails: return [MainPlace.settings.title, "Connections", "Capture"]
        case .visitors, .calendars: return [MainPlace.settings.title, "People and invites"]
        case .evenings, .nextWeek: return [MainPlace.settings.title, "Notifications"]
        case .extraSupport: return [MainPlace.settings.title, "What Home shows"]
        case .voice: return [MainPlace.settings.title, SettingsPlace.look.title]
        case .ways: return [MainPlace.settings.title, SettingsPlace.travel.title]
        case .weekNames, .findTime, .shareDay: return [MainPlace.calendar.title]
        case .checkIns: return [MainPlace.everyday.title, FeaturePlace.toDo.title]
        case .moneyLock, .savePayments: return [MainPlace.everyday.title, FeaturePlace.money.title]
        case .addByVoice: return [MainPlace.everyday.title, FeaturePlace.shopping.title]
        case .wishes: return [MainPlace.family.title, FeaturePlace.gifts.title]
        case .eatsElsewhere: return [MainPlace.family.title, "A person's page"]
        default: return [MainPlace.settings.title]
        }
    }

    /// "Settings, Privacy", under its name in the search.
    public var whereItIs: String { path.joined(separator: ", ") }
}

/// Where a launch asks to start, by name. The tabs there were before still have a place each.
public enum StartingPlace: Sendable, Hashable {
    case home, conversation, you, settings, everyday, family
    case calendar(CalendarShow)
    case feature(FeaturePlace)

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
        // Health was one place, and is a part of Everyday now.
        case "everyday", "health": self = .everyday
        case "family": self = .family
        default:
            if let shows = CalendarShow(rawValue: name) {
                self = .calendar(shows)
            } else if let place = FeaturePlace.allCases.first(where: { $0.rawValue.lowercased() == name || $0.title.lowercased().filter { !$0.isWhitespace } == name }) {
                self = .feature(place)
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
        case .everyday: .everyday
        case .family: .family
        case .feature(let place): place.tab
        }
    }
}
