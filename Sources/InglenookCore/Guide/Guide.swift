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
