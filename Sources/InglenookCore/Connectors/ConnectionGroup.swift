import Foundation

/// Sources that go together, by what they are for (agreed 2 Jan 2027), so a bunch can be switched on at once and each still
/// has its own switch and its own page. A group switches nothing on by itself: it ticks what is off and can join a run
/// (`ConnectionRun`), which the person sees and can change before anything is asked. The rest stay one at a time.
public enum ConnectionGroup: String, CaseIterable, Sendable, Hashable, Identifiable {
    case days, outAndAbout, food, health, photosAndPost, stories, questions, money, handingOver, homeAndDevices

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .days: "Your days"
        case .outAndAbout: "Getting out and about"
        case .food: "Meals and shopping"
        case .health: "Your own health"
        case .photosAndPost: "Photos, letters and email"
        case .stories: "Stories, books and stickers"
        case .questions: "Answering your questions"
        case .money: "Money"
        case .handingOver: "Sending things for you"
        case .homeAndDevices: "Home and other devices"
        }
    }

    /// What it gives you, in a line.
    public var line: String {
        switch self {
        case .days: "Who is where, what needs doing, and the headlines."
        case .outAndAbout: "The weather, when to leave, and somewhere to go."
        case .food: "What is in things, and dishes from what you have."
        case .health: "Steps, workouts and a plan, for you alone."
        case .photosAndPost: "Clearing out, and dates in letters and emails."
        case .stories: "Stories for children, your books and new stickers."
        case .questions: "What an AI may look at when you ask."
        case .money: "Sorting what you spend, and logos."
        case .handingOver: "A message, email or invite, filled in for you to send."
        case .homeAndDevices: "Your home, your watch and the other adult."
        }
    }

    /// No default, so a new source is put where people will look for it.
    public init(_ id: ConnectorID) {
        switch id {
        case .calendar, .reminders, .checkIns, .news: self = .days
        case .weather, .travel, .daysOut, .tflStatus, .nationalRail: self = .outAndAbout
        case .meals, .foodLabels, .fridgePhotos, .productPictures: self = .food
        case .health, .healthSteps, .healthStanding, .healthActivity, .healthWeight, .foodPhotos, .workoutPlans: self = .health
        case .photos, .capture, .gmail: self = .photosAndPost
        case .storyBooks, .storyPictures, .newStickers, .myBooks, .bookDetails: self = .stories
        case .memory, .profiles, .conversations, .webSearch, .askPictures: self = .questions
        case .placeSorting, .companyLogos, .placeLogos: self = .money
        case .messages, .mail, .invites, .shortcuts: self = .handingOver
        case .homeAssistant, .homeLink, .homeControl, .homeAbilities, .family, .ownDevices, .watch: self = .homeAndDevices
        }
    }

    /// These in their groups, leaving out any with none. Each keeps its order.
    public static func sorted(_ ids: [ConnectorID]) -> [(group: ConnectionGroup, sources: [ConnectorID])] {
        allCases.compactMap { group in
            let own = ids.filter { ConnectionGroup($0) == group }
            return own.isEmpty ? nil : (group, own)
        }
    }

    /// "2 of 5 on", "All on" or "Off".
    public static func standing(on: Int, of count: Int) -> String {
        on == 0 ? "Off" : on >= count ? count == 1 ? "On" : "All on" : "\(on) of \(count) on"
    }
}
