import Foundation

/// A screen Settings can open, with the words people look for it by. Settings' front page leaves out what a person has
/// said they don't use, and Find a setting lists every one of them, so nothing is ever lost.
public enum SettingsPlace: String, CaseIterable, Sendable, Hashable, Identifiable {
    case brain, connections, skills, sentLog, knows, madeByAI, doneWithoutAsking, spending
    case whatIUse, editHome, people, onlyMe, briefing, evenings, weekNames, travel, visitors, checkIns
    case meals, shopping, house, stars, firsts, collections, daysOut
    case money, bills, moneyLock, gifts, steps, extraSupport, nextWeek
    case look, voice

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .brain: "Brain"
        case .connections: "Connections"
        case .skills: "Skills"
        case .sentLog: "Sent log"
        case .knows: "What Inglenook knows"
        case .madeByAI: "Made by AI"
        case .doneWithoutAsking: "Done without asking"
        case .spending: "Spending"
        case .whatIUse: "Change what I use"
        case .editHome: "What Home shows"
        case .people: "People"
        case .onlyMe: "Only me"
        case .briefing: "Briefing"
        case .evenings: "Mornings and evenings"
        case .weekNames: "Week names"
        case .travel: "Travel"
        case .visitors: "People who visit"
        case .checkIns: "Check-ins"
        case .meals: "Meals"
        case .shopping: "Shopping list"
        case .house: "The house"
        case .stars: "Chores and stars"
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
        case .look: "Look"
        case .voice: "Voice"
        }
    }

    /// Other words for it. Never shown.
    private var otherWords: String {
        switch self {
        case .brain: "ai model claude chatgpt gemini apple key answers"
        case .connections: "sources calendars reminders photos health weather mail gmail permission switch on off"
        case .skills: "routines"
        case .sentLog: "privacy sent servers"
        case .knows: "memory facts privacy delete kept learned"
        case .madeByAI: "check suggestions"
        case .doneWithoutAsking: "undo changes history"
        case .spending: "what ai costs money limit tokens"
        case .whatIUse: "help hide simple less home set up choose"
        case .editHome: "edit home cards order pin widgets arrange move"
        case .people: "family names children birthdays allergies"
        case .onlyMe: "private hidden secret"
        case .briefing: "notification morning widget lock screen siri"
        case .evenings: "quiet tomorrow night good morning"
        case .weekNames: "week a b timetable"
        case .travel: "leave by car walk maps home address"
        case .visitors: "guests gran friends babysitter"
        case .checkIns: "medication ask reminder routine"
        case .meals: "dinner recipes food cooking"
        case .shopping: "groceries buy list"
        case .house: "washing laundry bins filter clothes running low"
        case .stars: "stickers rewards children jobs"
        case .firsts: "child baby health visitor doctor nursery"
        case .collections: "toys books stickers sets"
        case .daysOut: "trips outings places packing"
        case .money: "statement budget spending savings months"
        case .bills: "subscriptions insurance mot passport due"
        case .moneyLock: "face id private bills"
        case .gifts: "presents christmas birthday wish"
        case .steps: "health walk exercise standing"
        case .extraSupport: "adhd sit with me rough day now break down"
        case .nextWeek: "easier weekly"
        case .look: "colour theme dark light appearance"
        case .voice: "speak aloud name read"
        }
    }

    /// Which of the things a person may want a hand with it is for. With none, it is always on the front page.
    public var areas: Set<HelpArea> {
        switch self {
        case .brain, .connections, .skills, .sentLog, .knows, .madeByAI, .doneWithoutAsking, .spending, .whatIUse, .editHome, .people, .onlyMe,
             .briefing, .evenings, .look, .voice: []
        case .weekNames: [.days]
        case .travel: [.days, .daysOut]
        case .visitors: [.days, .house]
        case .checkIns, .gifts: [.remembering]
        case .meals, .shopping: [.meals]
        case .house: [.house]
        case .stars: [.children, .house]
        case .firsts, .collections: [.children]
        case .daysOut: [.daysOut]
        case .money, .bills, .moneyLock: [.money]
        case .steps: [.myself]
        case .extraSupport, .nextWeek: [.myself, .remembering]
        }
    }

    /// Those a few typed letters may mean, every word of them the start of a word here. All of them for none, by name.
    public static func find(_ typed: String, among places: [SettingsPlace] = allCases) -> [SettingsPlace] {
        let wanted = words(typed), sorted = places.sorted { $0.title < $1.title }
        guard !wanted.isEmpty else { return sorted }
        func matches(_ text: String) -> Bool {
            let here = words(text)
            return wanted.allSatisfy { word in here.contains { $0.hasPrefix(word) } }
        }
        let byName = sorted.filter { matches($0.title) }
        return byName + sorted.filter { !byName.contains($0) && matches($0.title + " " + $0.otherWords) }
    }

    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
