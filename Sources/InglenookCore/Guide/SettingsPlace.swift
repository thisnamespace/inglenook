import Foundation

/// A page with settings on it, with the words people look for it by, for the search in Everyday, Family and
/// Settings, which finds every one of them wherever it is (`path`). The sources in Connections are found by the same words
/// (`sources(for:)`).
public enum SettingsPlace: String, CaseIterable, Sendable, Hashable, Identifiable {
    case brain, connections, skills, sentLog, knows, madeByAI, doneWithoutAsking, spending
    case whatIUse, matters, editHome, people, onlyMe, briefing, evenings, weekNames, travel, visitors, checkIns
    case meals, shopping, house, stars, firsts, collections, daysOut
    case money, bills, moneyLock, gifts, steps, extraSupport, nextWeek
    case emails, savePayments, healthPlan, books, stories, aims, wishes, recipes, ways, pastConversations
    case look, voice, lock, backup, watch, about
    case privacy, screens, help, privateChats, calendars
    case eatsElsewhere, crafts, addByVoice, findTime, shareDay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .brain: "AI"
        case .connections: "Connections"
        case .skills: "Skills"
        case .sentLog: "Sent log"
        case .knows: "What Inglenook knows"
        case .madeByAI: "Made by AI"
        case .doneWithoutAsking: "Done without asking"
        case .spending: "AI costs"
        case .whatIUse: "Change what I use"
        case .matters: "What matters most"
        case .editHome: "What Home shows"
        case .people: "People and invites"
        case .onlyMe: "Only me"
        case .briefing: "Notifications"
        case .evenings: "Mornings and evenings"
        case .weekNames: "Week names"
        case .travel: "Home and travel"
        case .visitors: "People who visit"
        case .checkIns: "Check-ins"
        case .meals: "Meals"
        case .shopping: "Shopping list"
        case .house: "The house"
        case .stars: "Chore stars"
        case .firsts: "Firsts and questions"
        case .collections: "Collections"
        case .daysOut: "Days out"
        case .money: "Money"
        case .bills: "Bills and renewals"
        case .moneyLock: "Money lock"
        case .gifts: "Gift ideas"
        case .steps: "Steps and standing"
        case .extraSupport: "Extra support"
        case .nextWeek: "One question a week"
        case .emails: "Emails that matter"
        case .savePayments: "Save payments"
        case .healthPlan: "Health plan"
        case .books: "My books"
        case .stories: "Memories"
        case .aims: "Family aims"
        case .wishes: "Wish lists"
        case .recipes: "Recipes"
        case .ways: "How we get there"
        case .pastConversations: "Past conversations"
        case .look: "Look and voice"
        case .voice: "Reading voice"
        case .lock: "Lock"
        case .backup: "Backup"
        case .watch: "Apple Watch"
        case .about: "About"
        case .privacy: "Privacy"
        case .screens: "Screens"
        case .help: "Help"
        case .privateChats: "Private chats"
        case .calendars: "Calendars and lists"
        case .eatsElsewhere: "Eats elsewhere"
        case .crafts: "Things to make"
        case .addByVoice: "Add by voice"
        case .findTime: "Find a time"
        case .shareDay: "Share the day"
        }
    }

    /// It opens over the search and not as a page, so the way back is its own Close.
    public var isASheet: Bool { self == .whatIUse || self == .findTime || self == .shareDay }

    /// Other words for it. Never shown.
    private var otherWords: String {
        switch self {
        case .brain: "brain model claude chatgpt gemini apple intelligence api key answers assistant"
        case .connections: "sources calendars reminders photos health weather mail gmail permission access allow switch on off several"
        case .skills: "routines automations"
        case .sentLog: "privacy private sent servers data internet"
        case .knows: "memory facts privacy private data delete kept learned forget"
        case .madeByAI: "check suggestions"
        case .doneWithoutAsking: "undo changes history"
        case .spending: "what ai costs cost money spending spend limit tokens"
        case .whatIUse: "help hide simple less home set up choose guide start"
        case .matters: "important favourite favourites priorities priority first pick home order top"
        case .editHome: "edit home cards order pin widgets arrange move"
        case .people: "family names children kids partner wife husband invite birthdays age allergies profile add person whose calendar home town where i live postcode"
        case .onlyMe: "private hidden secret"
        case .briefing: "briefing notification alert nudge morning widget lock screen siri quiet show previews"
        case .evenings: "quiet tomorrow night good morning do not disturb bedtime sleep"
        case .weekNames: "week a b timetable school"
        case .travel: "work leave by car walk maps directions journey location home address"
        case .visitors: "guests gran grandparents friends babysitter sitter"
        case .checkIns: "medication medicine tablets pills ask alarm reminder routine"
        case .meals: "dinner lunch recipes food cooking portions diet"
        case .shopping: "groceries buy list shop"
        case .house: "washing laundry bins filter clothes sizes running low"
        case .stars: "chores stickers rewards children kids jobs"
        case .firsts: "child kids baby milestones health visitor doctor nursery"
        case .collections: "toys books stickers cards sets"
        case .daysOut: "trips outings places packing budget"
        case .money: "statement bank budget spending savings months"
        case .bills: "subscriptions insurance mot passport due renewal"
        case .moneyLock: "face id touch id pin password passcode private bills recovery code"
        case .gifts: "presents christmas birthday wish"
        case .steps: "health walk exercise standing"
        case .extraSupport: "adhd sit with me rough day now break down focus timer"
        case .nextWeek: "easier weekly"
        case .emails: "mail inbox school letters"
        case .savePayments: "as you spend card payments spending transactions wallet apple pay"
        case .healthPlan: "weight calories diet exercise workouts goal"
        case .books: "reading read"
        case .stories: "my story stories journal diary photos"
        case .aims: "goals together walks"
        case .wishes: "presents want christmas birthday"
        case .recipes: "cooking dinner cookery book"
        case .ways: "trains train tube bus line station journey route commute"
        case .pastConversations: "chat history ask questions"
        case .look: "colour color theme dark light mode appearance font"
        case .voice: "speak speech aloud sound listen name read language"
        case .lock: "when you leave face id touch id passcode password pin security unlock privacy now"
        case .backup: "encrypted copy back up restore new phone transfer export passphrase devices"
        case .watch: "wrist devices"
        case .about: "version app help licences"
        case .privacy: "private erase delete everything all data wipe reset start again keep conversations servers"
        case .screens: "board kitchen wall ipad widgets control centre center action button lock screen home screen"
        case .help: "tips hints how guide"
        case .privateChats: "secret incognito conversation"
        case .calendars: "calendar list whose shared share outside only me reminders"
        case .eatsElsewhere: "nursery school work packed lunch out"
        case .crafts: "crafts making activities rainy day"
        // The nearest there is to Inglenook on an Alexa: its shopping list, through Home Assistant.
        case .addByVoice: "alexa amazon echo siri speaker shopping list reminders"
        case .findTime: "free slot when everyone is"
        case .shareDay: "send print sitter gran"
        }
    }

    /// Which of the things a person may want a hand with it is for. None for what is for everyone.
    public var areas: Set<HelpArea> {
        switch self {
        case .brain, .connections, .skills, .sentLog, .knows, .madeByAI, .doneWithoutAsking, .spending, .whatIUse, .matters, .editHome, .people, .onlyMe,
             .briefing, .evenings, .look, .voice, .emails, .books, .pastConversations, .lock, .backup, .watch, .about,
             .privacy, .screens, .help, .privateChats, .calendars: []
        case .weekNames, .findTime, .shareDay: [.days]
        case .travel, .ways: [.days, .daysOut]
        case .visitors: [.days, .house]
        case .checkIns, .gifts, .wishes: [.remembering]
        case .meals, .shopping, .recipes, .eatsElsewhere, .addByVoice: [.meals]
        case .house: [.house]
        case .stars: [.children, .house]
        case .firsts, .collections, .stories: [.children]
        case .daysOut, .crafts: [.daysOut]
        case .money, .bills, .moneyLock, .savePayments: [.money]
        case .steps, .healthPlan: [.myself]
        case .aims: [.days, .myself]
        case .extraSupport, .nextWeek: [.myself, .remembering]
        }
    }

    /// Those a few typed letters may mean, every word of them the start of a word here. All of them for none, by name.
    public static func find(_ typed: String, among places: [SettingsPlace] = allCases) -> [SettingsPlace] {
        let wanted = meant(by: typed), sorted = places.sorted { $0.title < $1.title }
        guard !wanted.isEmpty else { return sorted }
        let byName = sorted.filter { matches(wanted, $0.title) }
        return byName + sorted.filter { !byName.contains($0) && matches(wanted, $0.title + " " + $0.otherWords) }
    }

    /// The sources in Connections the same letters may mean, by name. None until something is typed.
    public static func sources(for typed: String, among ids: [ConnectorID] = ConnectorID.allCases) -> [ConnectorID] {
        let wanted = meant(by: typed)
        guard !wanted.isEmpty else { return [] }
        return ids.map { ($0, ConnectorManifest.manifest(for: $0).name) }
            .filter { matches(wanted, $0.1 + " " + words(for: $0.0)) }
            .sorted { $0.1 < $1.1 }.map(\.0)
    }

    /// Other words for a source. Never shown.
    private static func words(for id: ConnectorID) -> String {
        switch id {
        // Where one is hidden, and what finding a time needs.
        case .calendar: "events diary google icloud hide hidden shared find a free time share the day"
        case .reminders: "todo tasks lists chores"
        case .memory: "facts"
        case .photos: "pictures camera clean up find"
        case .messages: "text sms imessage"
        case .mail, .gmail: "email inbox google"
        case .invites: "guests"
        case .shortcuts: "automations"
        case .homeAssistant, .homeLink, .homeControl, .homeAbilities: "smart lights heating"
        case .family: "share partner"
        case .capture: "read letter school scan photo share sheet"
        case .checkIns: "medication medicine"
        case .profiles: "people names allergies"
        case .travel: "leave by maps location directions"
        case .weather: "rain forecast temperature location"
        case .daysOut: "trips places maps location"
        case .meals: "dinner recipes food"
        case .health: "food calories diet"
        case .healthSteps: "walk exercise"
        case .healthStanding: "stand"
        case .healthActivity: "exercise workouts fitness"
        case .healthWeight: "scales"
        case .foodLabels: "barcode scan packet"
        case .productPictures: "toys collections"
        case .foodPhotos: "calories camera"
        case .fridgePhotos: "camera cupboard"
        case .askPictures: "camera photo pdf attach picture"
        case .myBooks, .bookDetails: "reading"
        case .conversations: "history chats search look back earlier said"
        case .webSearch: "internet google look up online"
        case .ownDevices: "ipad mac sync"
        case .newStickers: "draw"
        case .storyBooks: "story bedtime tale characters"
        case .workoutPlans: "exercise strength weights gym training"
        case .storyPictures: "story painting drawing illustrations"
        case .placeSorting: "statement money"
        case .companyLogos, .placeLogos: "pictures money"
        case .news: "bbc headlines"
        case .tflStatus: "tube bus underground trains london travel"
        case .nationalRail: "trains train station travel"
        case .watch: "wrist devices"
        }
    }

    /// Little words that say nothing about which setting is meant, as in "how do I turn off notifications".
    private static let little: Set<String> = ["a", "an", "the", "my", "our", "i", "me", "do", "does", "how", "where", "to", "of", "for", "in", "is", "it", "and",
                                              "or", "can", "turn", "off", "on", "switch", "change", "set", "stop", "setting", "settings"]

    private static func meant(by typed: String) -> [String] {
        let all = words(typed), left = all.filter { !little.contains($0) }
        return left.isEmpty ? all : left
    }

    private static func matches(_ wanted: [String], _ text: String) -> Bool {
        let here = words(text)
        // "Notifications" is "notification" too, and "budgets" is "budget".
        return wanted.allSatisfy { word in
            let one = word.count > 3 && word.hasSuffix("s") ? String(word.dropLast()) : word
            return here.contains { $0.hasPrefix(word) || $0 == one }
        }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
