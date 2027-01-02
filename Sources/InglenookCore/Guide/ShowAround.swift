import Foundation

// Showing someone round (agreed 1 Jan 2027): a short tour of the tabs, and what each feature is, how it works, and what it
// uses, said once as it is first opened and always in Settings, Help. Fixed words, with no brain (rule 12).

/// A stop on the tour, in order.
public enum TourStop: String, CaseIterable, Sendable, Hashable, Identifiable {
    case home, calendar, everyday, family, settings, ask

    public var id: String { rawValue }

    /// Where it is shown. The bar to ask with is on every tab, and Home is where its answers are.
    public var tab: MainPlace {
        switch self {
        case .home, .ask: .home
        case .calendar: .calendar
        case .everyday: .everyday
        case .family: .family
        case .settings: .settings
        }
    }

    public var title: String { self == .ask ? "Ask for anything" : tab.title }

    public var line: String {
        switch self {
        case .home: "Your day, and the few things worth knowing. What matters most to you comes next. Your face, at the top, opens what is just for you."
        case .calendar: "The day, the week, or everyone side by side."
        case .everyday: "What keeps things running: food and lists, the house and money, and your own health."
        case .family: "The people, what you do together, and what you make and keep."
        case .settings: "What Inglenook may use, AI and privacy. The search finds any page by an ordinary word, and so does the one in Everyday and Family."
        case .ask: "The bar at the foot of the screen is on every tab. Try \u{201C}Add milk to the shopping list\u{201D}, \u{201C}What's on tomorrow?\u{201D} or \u{201C}What can you do?\u{201D}"
        }
    }

    public var next: TourStop? { beside(1) }
    public var before: TourStop? { beside(-1) }
    /// "2 of 6".
    public var count: String { "\((Self.allCases.firstIndex(of: self) ?? 0) + 1) of \(Self.allCases.count)" }

    private func beside(_ step: Int) -> TourStop? {
        guard let at = Self.allCases.firstIndex(of: self), Self.allCases.indices.contains(at + step) else { return nil }
        return Self.allCases[at + step]
    }
}

extension FeaturePlace {
    /// "Everyday, Health".
    public var whereItIs: String { "\(tab.title), \(group.title)" }

    /// How it works, a step at a time.
    public var steps: [String] {
        switch self {
        case .toDo: ["Add something to do, and say when and for whom.", "For anything that mustn't be missed, a check-in asks until it is done.", "Something big can be broken into small steps."]
        case .shopping: ["Add things by typing, by voice, or from the dinners you plan.", "Tick them off as you go round the shop."]
        case .meals: ["Pick a dinner for each night, or let Inglenook suggest some.", "What the dinners need can go on the shopping list with a tap.", "Allergies you have added are checked for you."]
        case .recipes: ["Add the dishes you make, by hand or from a cookery book.", "Use them in Meals, with the amounts worked out for who is eating."]
        case .house: ["Say what runs out and what needs replacing now and then.", "Inglenook says when something is low or due.", "It can say when to do the washing, too."]
        case .bills: ["Add a bill, a renewal or a subscription, and when it is due.", "Home says when one is coming up."]
        case .money: ["Choose a bank statement file, and Inglenook adds it up by kind.", "Set a budget for a kind if you'd like one.", "A lock of its own can keep it shut, even with Inglenook open."]
        case .tidyUp: ["Look for blurry photos, screenshots, newsletters and things in your calendar twice.", "You see everything first. Nothing is deleted until you tap."]
        case .workouts: ["A few questions, and there is a plan for the kit you have.", "Tick off each set as you do it, and say how it felt.", "It asks for a little more when you're ready."]
        case .healthPlan: ["A few questions, and there is a goal with targets for the week.", "Your week fills in from Apple Health, in plain words.", "It keeps to a safe pace, and says when to see your GP first."]
        case .steps: ["Switch on steps or standing, and pick a goal for the day.", "A nudge can come when you choose, or never."]
        case .food: ["Say what you'd like more or less of, such as fibre or salt.", "The week fills in from the meals you plan.", "A photo of your own meal can be logged too."]
        case .daysOut: ["Say who is going, how far, and what you'd like to spend.", "Inglenook finds places and puts a day together.", "Save one half made, and come back to it."]
        case .crafts: ["Say what you have at home, and who is making it.", "Pick an idea, with what to do step by step."]
        case .stars: ["Choose the chores that earn a star, and a reward to save for.", "Tick one off and the star is theirs.", "Nobody is compared with anybody."]
        case .aims: ["Pick something to do together, how many times and by when.", "Tick the days you did it. There is one total, for all of you."]
        case .stories: ["Write a little at a time, or answer a question.", "Add a photo, and read it back as a book."]
        case .storyFriends: ["A child makes up a character, and draws it if they like.", "You ask for a story with them in it, and read it first."]
        case .gifts: ["Write an idea down when somebody says it.", "It is there, with the price, when the birthday comes."]
        case .collections: ["Start one for anything you collect, and add to it by hand, by barcode or from a photo.", "See what you have when you are in a shop."]
        case .firsts: ["Write down a child's firsts, with a photo if you like.", "Keep a list of what to ask the doctor, and what they said."]
        case .books: ["Add what you have read, and what you'd like to.", "Say what you thought, so the next one suits you."]
        }
    }

    /// What it reads, and who sees it.
    public var uses: String {
        switch self {
        case .toDo: "Your reminders, once you switch Reminders on. They stay in Apple's Reminders."
        case .shopping, .meals, .recipes: "What you put in it. It is kept encrypted, and shared only with people you choose."
        case .house, .bills, .crafts, .collections: "What you put in it, kept encrypted on this device."
        case .money: "The file you choose, read on this device. No account number is kept, and no AI is shown a payment."
        case .tidyUp: "Photos, Calendars, Reminders and Gmail, each only if you switch it on."
        case .workouts: "Your answers, on this device only. An AI helps only if you ask it to."
        case .healthPlan: "Activity and Weight from Apple Health, each only if you switch it on. They are read on this device and never copied."
        case .steps: "Steps and stand hours from Apple Health, each only if you switch it on. They are read on this device and never copied."
        case .food: "The meals you plan. A food photo goes to Claude only after you have seen it and tapped Send."
        case .daysOut: "The rough area you live in and what you ask for, once you switch Days out on."
        case .stars, .aims: "What you put in it, kept encrypted. It is shared with another adult only if you both say so."
        case .stories, .firsts: "Your words, kept encrypted. Photos stay in Photos. No AI sees any of it."
        case .storyFriends: "The character, in the child's own words, goes to the AI you chose. Their name, age and photo never do."
        case .gifts: "What you put in it. It never shows outside Inglenook, so nobody finds out early."
        case .books: "What you put in it. Only you see it, unless you say so."
        }
    }

    /// The guide that sets it up, where there is one.
    public func guide(for person: UUID?) -> SetupGuide? {
        switch self {
        case .workouts: person == nil ? nil : .workouts
        case .healthPlan: person == nil ? nil : .healthPlan
        case .food: person.map(SetupGuide.eatingWell)
        case .meals: .everyday(.meals)
        case .toDo: .everyday(.checkIns)
        case .house: .everyday(.house)
        case .bills, .money: .everyday(.bills)
        case .stars: .everyday(.children)
        case .daysOut: .everyday(.daysOut)
        default: nil
        }
    }
}

extension AppSettings {
    /// Whether a feature still has to say what it is, as it is first opened. Never with tips off.
    public func explains(_ place: FeaturePlace) -> Bool { showTips && !explained.contains(place.rawValue) }
}
