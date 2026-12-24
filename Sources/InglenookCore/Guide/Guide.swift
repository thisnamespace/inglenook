import Foundation

/// Questions to start from in an empty Ask, built from what is switched on. Fixed text: nothing
/// here is read from the family's data.
public enum AskStarters {
    public static func questions(policy: AccessPolicy) -> [String] {
        var questions: [String] = []
        if policy.allows(.read, on: .calendar) {
            questions.append("What's on this week?")
            questions.append("Who's free on Saturday morning?")
        }
        if policy.allows(.read, on: .reminders) { questions.append("What's left to do today?") }
        if policy.allows(.read, on: .photos) { questions.append("Find screenshots from last week") }
        return questions
    }
}

/// A screen of Inglenook's own that does what a question asks for. Plain code matches the words,
/// so the link shows whichever brain answers, and with none. The brain is told nothing about it.
public enum AskShortcut: String, Sendable, CaseIterable, Identifiable {
    case cleanUpPhotos
    case findPhotos
    case tidy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cleanUpPhotos: "Open Clean up"
        case .findPhotos: "Open Find photos"
        case .tidy: "Open Tidy"
        }
    }

    /// The sources this screen works on. It is offered when any of them may be read.
    public var sources: [ConnectorID] {
        switch self {
        case .cleanUpPhotos, .findPhotos: [.photos]
        case .tidy: [.calendar, .reminders]
        }
    }

    public func isAvailable(policy: AccessPolicy) -> Bool {
        sources.contains { policy.allows(.read, on: $0) }
    }

    /// The screen a question is asking for, if any.
    public static func match(_ question: String) -> AskShortcut? {
        let words = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
        func has(_ any: String...) -> Bool { any.contains(where: words.contains) }
        let photos = has("photo", "photos", "picture", "pictures", "screenshot", "screenshots", "burst", "bursts")
        let clearing = has("clean", "tidy", "clear", "declutter", "duplicate", "duplicates", "blurry", "delete", "remove")
        if photos && clearing { return .cleanUpPhotos }
        let diary = has("calendar", "calendars", "event", "events", "reminder", "reminders", "list", "lists")
        if diary && has("clean", "tidy", "declutter", "duplicate", "duplicates") { return .tidy }
        if photos && has("find", "search", "show", "look") { return .findPhotos }
        return nil
    }
}

/// The first-run list on Today: what to switch on, in order, each with what the manifest says it
/// reads. Every source still starts off; a step only opens that source's own screen.
public enum SetupStep: String, Sendable, CaseIterable, Identifiable {
    case calendars
    case reminders
    case briefing
    case brain

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .calendars: "Calendars"
        case .reminders: "Reminders"
        case .briefing: "Briefing"
        case .brain: "Brain"
        }
    }

    /// One line on what the step is for.
    public var line: String {
        switch self {
        case .calendars: ConnectorManifest.manifest(for: .calendar).reads
        case .reminders: ConnectorManifest.manifest(for: .reminders).reads
        case .briefing: "What the morning notification, the widget and Siri may show outside the lock."
        case .brain: "Optional. Inglenook works without one, and Apple's model on this device sends nothing anywhere."
        }
    }

    /// Where the step stands, in a word or two, from the vault's own settings.
    public func status(in vault: Vault) -> String {
        switch self {
        case .calendars:
            ConnectorManifest.manifest(for: .calendar).label(for: vault.policy.grant(for: .calendar).access)
        case .reminders:
            ConnectorManifest.manifest(for: .reminders).label(for: vault.policy.grant(for: .reminders).access)
        case .briefing: vault.briefing.level.label
        case .brain: vault.brain.kind.name
        }
    }

    /// Whether the step has been taken, for the tick beside it. A brain is optional and Inglenook
    /// starts with Apple's own on this device, so that step is never left to do.
    public func isDone(in vault: Vault) -> Bool {
        switch self {
        case .calendars: vault.policy.grant(for: .calendar).access >= .read
        case .reminders: vault.policy.grant(for: .reminders).access >= .read
        case .briefing: vault.briefing.level != .off
        case .brain: true
        }
    }

    /// The promise, as the welcome's opening lines.
    public static let promise = [
        "Nothing goes to us. There is no Inglenook server.",
        "Everything starts switched off. You choose what Inglenook may read and change.",
        "A brain only proposes. Deletes and anything that leaves the house wait for your tap."
    ]
}

/// The walk-through that opens over Today on the first run: one decision to a screen, in this
/// order. A choice is written the way Settings writes it, as it is tapped, so every source still
/// starts off and nothing is switched on that the person didn't choose (rules 1 and 3). Fixed
/// text: nothing here is read from the family's data.
public enum OnboardingStep: String, Sendable, CaseIterable, Identifiable {
    case welcome
    case people
    case calendars
    case reminders
    case briefing
    case brain
    case lock
    case done

    public var id: String { rawValue }

    /// The steps that ask something, for "2 of 6".
    public static let questions: [OnboardingStep] = allCases.filter { $0 != .welcome && $0 != .done }

    /// "2 of 6", or nil on the welcome and the summary.
    public var progress: String? {
        guard let index = Self.questions.firstIndex(of: self) else { return nil }
        return "\(index + 1) of \(Self.questions.count)"
    }

    public var next: OnboardingStep? {
        guard let index = Self.allCases.firstIndex(of: self), index + 1 < Self.allCases.count else { return nil }
        return Self.allCases[index + 1]
    }

    public var previous: OnboardingStep? {
        guard let index = Self.allCases.firstIndex(of: self), index > 0 else { return nil }
        return Self.allCases[index - 1]
    }

    /// What the screen asks.
    public var question: String {
        switch self {
        case .welcome: "Welcome to Inglenook"
        case .people: "Who is in your family?"
        case .calendars: "May Inglenook use your calendars?"
        case .reminders: "May Inglenook use your reminders?"
        case .briefing: "What may show while Inglenook is locked?"
        case .brain: "Who answers your questions?"
        case .lock: "When should Inglenook lock?"
        case .done: "You're set up"
        }
    }

    /// One or two sentences on what the choice is for.
    public var detail: String {
        switch self {
        case .welcome: "Your family's week, kept on your own devices."
        case .people: "Names let Inglenook say whose day is whose. Add as many as you like, or none."
        case .calendars: "They are read on this device, where they already are. Nothing is copied or sent."
        case .reminders: "They are read on this device, where they already are. Nothing is copied or sent."
        case .briefing: "The morning notification, the widget and Siri work without Face ID, so you choose how much they may show."
        case .brain: "A brain answers in Ask and proposes changes for you to confirm. Inglenook works without one."
        case .lock: "Inglenook opens with Face ID, Touch ID or your passcode."
        case .done: "Here is what you chose. Today is ready."
        }
    }

    /// Where the choice can be changed later, or nil where there is nothing to change.
    public var changeLater: String? {
        switch self {
        case .welcome, .done: nil
        case .people: "You can change this later in Settings, People."
        case .calendars, .reminders: "You can change this later in Settings, Connections."
        case .briefing: "You can change this later in Settings, Briefing."
        case .brain: "You can change this later in Settings, Brain."
        case .lock: "You can change this later in Settings."
        }
    }

    /// What an access level means for calendars or reminders, in a line.
    public static func accessLine(_ access: AccessLevel, reminders: Bool) -> String {
        let things = reminders ? "reminders" : "events"
        switch access {
        case .off: return "Inglenook doesn't look at them."
        case .read: return "Shows your \(things) and checks them. Changes nothing."
        default: return "Also adds and changes \(things), each after you confirm."
        }
    }

    /// What a briefing level shows outside the lock, in a line.
    public static func briefingLine(_ level: BriefingLevel) -> String {
        switch level {
        case .off: "Nothing shows outside Inglenook."
        case .summary: "Numbers only, such as \u{201C}3 events, 1 clash\u{201D}."
        case .details: "Each event with its time and who it's for."
        }
    }

    /// When a lock delay locks, in a line.
    public static func lockLine(_ delay: LockDelay) -> String {
        switch delay {
        case .atOnce: "Every time you leave it."
        case .oneMinute: "If you're away for more than a minute."
        case .fiveMinutes: "If you're away for more than five minutes."
        }
    }
}
