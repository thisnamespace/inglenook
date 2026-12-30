import Foundation

/// Questions to start from in an empty Ask, built from what is switched on. Fixed text: nothing
/// here is read from the family's data.
public enum AskStarters {
    /// - Parameter use: what this person has a hand with. Once they have said, there is one from each of those, up to four.
    public static func questions(policy: AccessPolicy, using use: WhatIUse = .everything) -> [String] {
        if use.chosen != nil { return chosen(policy: policy, using: use) }
        var questions: [String] = []
        if policy.allows(.read, on: .calendar) {
            questions.append("What's on this week?")
            questions.append("Who's free on Saturday morning?")
        }
        if policy.allows(.read, on: .reminders) { questions.append("What's left to do today?") }
        if policy.allows(.read, on: .photos) { questions.append("Find screenshots from last week") }
        return questions
    }

    /// Only questions Inglenook answers by itself with what is on, so none is a dead end.
    private static func chosen(policy: AccessPolicy, using use: WhatIUse) -> [String] {
        var questions: [String] = []
        if use.uses(.days), policy.allows(.read, on: .calendar) { questions.append("What's on this week?") }
        if use.uses(anyOf: [.remembering, .days]), policy.allows(.read, on: .reminders) { questions.append("What's left to do today?") }
        if use.uses(.meals) { questions.append("What shall we eat?") }
        if use.uses(.house) { questions.append("When should I do the washing?") }
        if use.uses(.daysOut), policy.allows(.read, on: .daysOut) { questions.append("What shall we do on Saturday?") }
        return Array(questions.prefix(4))
    }
}

/// A screen of Inglenook's own that does what a question asks for. Plain code matches the words,
/// so the link shows whichever brain answers, and with none. The brain is told nothing about it.
public enum AskShortcut: String, Sendable, CaseIterable, Identifiable {
    case cleanUpPhotos
    case findPhotos
    case tidy
    case mailDates
    case cleanUpMail
    /// Pictures for the screens at home, on a phone linked to it (`HomePins`).
    case pinAtHome

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .cleanUpPhotos: "Open Clean up"
        case .findPhotos: "Open Find photos"
        case .tidy: "Open Tidy"
        case .mailDates: "Open Dates in your email"
        case .cleanUpMail: "Open Clean up email"
        case .pinAtHome: "Open Pin a picture"
        }
    }

    /// The sources this screen works on. It is offered when any of them may be read.
    public var sources: [ConnectorID] {
        switch self {
        case .cleanUpPhotos, .findPhotos: [.photos]
        case .tidy: [.calendar, .reminders]
        case .mailDates, .cleanUpMail: [.gmail]
        case .pinAtHome: [.homeControl]
        }
    }

    public func isAvailable(policy: AccessPolicy) -> Bool {
        // Hidden with the rest of the home link.
        if self == .pinAtHome, !HomeLink.isShown { return false }
        return sources.contains { policy.allows(.read, on: $0) }
    }

    /// The screen a question is asking for, if any.
    public static func match(_ question: String) -> AskShortcut? {
        if HomePinWords.asks(question) { return .pinAtHome }
        let words = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
        func has(_ any: String...) -> Bool { any.contains(where: words.contains) }
        let photos = has("photo", "photos", "picture", "pictures", "screenshot", "screenshots", "burst", "bursts")
        let clearing = has("clean", "tidy", "clear", "declutter", "duplicate", "duplicates", "blurry", "delete", "remove")
        if photos && clearing { return .cleanUpPhotos }
        let mail = has("inbox", "email", "emails", "newsletter", "newsletters", "gmail")
        if mail && (has("clean", "tidy", "clear", "declutter", "archive") || has("unsubscribe")) { return .cleanUpMail }
        if mail && has("date", "dates") && has("find", "show", "look", "any", "open") { return .mailDates }
        let diary = has("calendar", "calendars", "event", "events", "reminder", "reminders", "list", "lists")
        if diary && has("clean", "tidy", "declutter", "duplicate", "duplicates") { return .tidy }
        if photos && has("find", "search", "show", "look") { return .findPhotos }
        return nil
    }
}

/// Which of the family's diary sources a question in Ask is about, so Ask can say in its own words
/// when one of them is off and the answer couldn't see it. Plain code matches the words: the brain
/// is told nothing about it and never has to say what it didn't see.
public enum AskSourcesOff {
    /// Calendars, reminders or both, for a question about what's on or what's to do.
    public static func about(_ question: String) -> [ConnectorID] {
        let lowered = question.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let words = Set(lowered.split { !$0.isLetter }.map(String.init))
        func has(_ any: String...) -> Bool { any.contains(where: words.contains) }
        var sources: [ConnectorID] = []
        let days = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
        if has("calendar", "calendars", "event", "events", "diary", "week", "weekend", "today", "tonight",
               "tomorrow", "busy", "free", "plans", "planned", "schedule", "appointment", "appointments",
               "month", "clash", "clashes") || days.contains(where: words.contains) || lowered.contains("what's on") {
            sources.append(.calendar)
        }
        if has("reminder", "reminders", "remind", "todo", "todos", "task", "tasks", "due", "overdue")
            || lowered.contains("to do") || lowered.contains("to-do") {
            sources.append(.reminders)
        }
        return sources
    }

    /// The sources a question is about that Inglenook may not read, so the answer didn't see them.
    public static func unseen(by question: String, policy: AccessPolicy) -> [ConnectorID] {
        about(question).filter { !policy.allows(.read, on: $0) }
    }
}

/// What to switch on, in order, each with what the manifest says it reads. Home lists what is left of them for someone
/// who went part-way through the set-up guide when it opened a first run (`SetupStep.toCarryOn`).
/// Every source still starts off; a step only opens that source's own screen.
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
        case .brain: "Optional. Inglenook works without one, and Apple's on-device brain sends nothing anywhere."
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

    /// The promise, as the set-up guide's opening lines.
    public static let promise = [
        "Nothing goes to us. There is no Inglenook server.",
        "Every source starts switched off. You choose what Inglenook may read and change.",
        "A brain only proposes. Deletes and anything that leaves the house wait for your tap."
    ]

    /// Under that list. The brain does start on, as Apple's model on this device, so the
    /// line is about sources and says so (rule 3: a source's default is off).
    public static let startHereFooter =
        "Tap a row to switch it on. Every source is off until you do. The brain starts as Apple's on-device brain. You can change each of these later in Settings."
}

/// The set-up guide in Settings, Help: one decision to a screen, in this order. A first run opens the short set-up
/// (`WhatIUse`) and not this. A choice is written the way Settings writes it, as it is tapped, so every source still
/// starts off and nothing is switched on that the person didn't choose (rules 1 and 3). Fixed
/// text: nothing here is read from the family's data.
public enum OnboardingStep: String, Codable, Sendable, CaseIterable, Identifiable {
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

    /// "2 of 6", or nil on the welcome and the list of answers.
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
        case .done: "Your answers"
        }
    }

    /// One or two sentences on what the choice is for.
    public var detail: String {
        switch self {
        case .welcome: "Your family's week, kept on your own devices."
        case .people: "Names let Inglenook say whose day is whose. Add as many as you like, or none."
        case .calendars, .reminders: PrivacyLines.readLineWhateverTheState
        case .briefing: "The morning notification, the widget and Siri work without Face ID, so you choose how much they may show."
        case .brain: "A brain answers your questions and proposes changes for you to confirm. Inglenook works without one."
        case .lock: "Inglenook opens with Face ID, Touch ID or your passcode."
        case .done: "Tap an answer to change it."
        }
    }

    /// The same, from the state: for calendars and reminders it says what the brains in use may
    /// see of them, so "nothing is sent" is never said of a source a cloud brain is sent.
    /// - Parameter brains: every brain some feature uses (`Vault.brainsInUse`).
    public func detail(policy: AccessPolicy, brains: [BrainKind]) -> String {
        switch self {
        case .calendars: PrivacyLines.readLine(for: .calendar, policy: policy, brains: brains)
        case .reminders: PrivacyLines.readLine(for: .reminders, policy: policy, brains: brains)
        default: detail
        }
    }

    /// Where the choice can be changed later, or nil where there is nothing to change.
    public var changeLater: String? {
        switch self {
        case .welcome, .done: nil
        case .people: "You can change this later in Settings, People."
        case .calendars, .reminders: "You can change this later in Settings, Connections."
        case .briefing: "You can change this later in Notifications, under your face on Home."
        case .brain: "You can change this later in Settings, AI."
        case .lock: "You can change this later in Settings."
        }
    }

    /// What an access level means for calendars or reminders, in a line. With no grant given, the
    /// Read and write line is conditional, so it is true whatever the grant says.
    /// - Parameters:
    ///   - grant: the source's grant, for whether a change may run under Allow and tell me.
    ///   - brains: every brain some feature uses (`Vault.brainsInUse`).
    public static func accessLine(_ access: AccessLevel, reminders: Bool, grant: Grant? = nil,
                                  brains: [BrainKind] = []) -> String {
        let things = reminders ? "reminders" : "events"
        switch access {
        case .off: return "Inglenook doesn't look at them."
        case .read: return "Shows your \(things) and checks them. Changes nothing."
        default:
            guard let grant else { return PrivacyLines.readAndWriteLineWhateverTheState(things: things) }
            return PrivacyLines.readAndWriteLine(things: things, on: reminders ? .reminders : .calendar,
                                                 grant: grant, brains: brains)
        }
    }

    /// What a briefing level shows outside the lock, in a line.
    public static func briefingLine(_ level: BriefingLevel) -> String {
        switch level {
        case .off: PrivacyLines.briefingOff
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
