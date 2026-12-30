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

/// Something a person answers once, wherever it is asked: in the set-up, on a tab or on its own screen in Settings. Kept by
/// name in `AppSettings.answered`, so it isn't asked again. Which was answered, never what was chosen.
public enum OnboardingStep: String, Codable, Sendable, CaseIterable, Identifiable {
    case people
    case calendars
    case reminders
    case briefing
    case brain
    case lock

    public var id: String { rawValue }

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
}
