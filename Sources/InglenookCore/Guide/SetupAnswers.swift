import Foundation

// What the set-up guide's answers already decide, so no tab asks again or sends the person to
// Settings for it. Plain code: nothing here switches anything on (rules 1 and 3).

extension AppSettings {
    /// True once the person has answered this question: in the set-up guide, by choosing or by
    /// tapping Continue past what was ticked, or by making the same choice on its own screen.
    public func hasAnswered(_ step: OnboardingStep) -> Bool {
        answered.contains(step.rawValue)
    }

    /// Records that a question was answered. The welcome and the list of answers ask nothing.
    public mutating func markAnswered(_ step: OnboardingStep) {
        guard OnboardingStep.questions.contains(step) else { return }
        answered.insert(step.rawValue)
    }
}

extension OnboardingStep {
    /// The question that decides whether Inglenook may use this source, if the set-up guide has one.
    public static func question(for source: ConnectorID) -> OnboardingStep? {
        switch source {
        case .calendar: .calendars
        case .reminders: .reminders
        default: nil
        }
    }
}

extension SetupStep {
    /// The set-up guide's question for this step.
    public var question: OnboardingStep {
        switch self {
        case .calendars: .calendars
        case .reminders: .reminders
        case .briefing: .briefing
        case .brain: .brain
        }
    }

    /// The steps still to decide: the ones the set-up guide was closed before. An answered step is
    /// not listed again, whatever was chosen. A brain is optional and Inglenook starts with one,
    /// so with only that step left there is nothing left.
    public static func left(in vault: Vault) -> [SetupStep] {
        let left = allCases.filter { !vault.app.hasAnswered($0.question) }
        return left == [.brain] ? [] : left
    }

    /// What Home lists for someone who answered some of the guide's questions while it still opened a first run, and
    /// neither finished it nor put the list away. Nobody new meets it: their first run is the short set-up. The guide's
    /// first question is answered nowhere else.
    public static func toCarryOn(in vault: Vault) -> [SetupStep] {
        guard !vault.app.setupHidden, vault.app.hasAnswered(OnboardingStep.people),
              vault.whatIUse.stage == nil, vault.whatIUse.chosen == nil else { return [] }
        return left(in: vault)
    }
}

/// Why a source a tab needs can't be read.
public enum SourceOff: Sendable, Equatable {
    /// The question was never answered, so the tab offers the choice in place.
    case notAsked
    /// The person chose Off, so the tab says so in a line and asks nothing.
    case chosen
}

/// Why writing to a source isn't allowed, while it may be read.
public enum SourceReadOnly: Sendable, Equatable {
    /// Read only without the question answered, so the screen offers the change in place.
    case notAsked
    /// The person chose Read only, so the screen says so and asks nothing.
    case chosen
}

extension Vault {
    /// Nil while the source may be read. Otherwise whether it is off by choice or was never asked about.
    public func whyOff(_ source: ConnectorID) -> SourceOff? {
        guard policy.grant(for: source).access < .read else { return nil }
        guard let question = OnboardingStep.question(for: source) else { return .notAsked }
        return app.hasAnswered(question) ? .chosen : .notAsked
    }

    /// Nil unless the source is set to read only. Otherwise whether that was chosen.
    public func whyReadOnly(_ source: ConnectorID) -> SourceReadOnly? {
        guard policy.grant(for: source).access == .read else { return nil }
        guard let question = OnboardingStep.question(for: source) else { return .notAsked }
        return app.hasAnswered(question) ? .chosen : .notAsked
    }
}

/// Matches the names given in the set-up guide to calendars and lists by their titles, so a
/// calendar called "Sam" or "Sam's swimming" needn't be named again in Settings, People. Only the
/// name is kept, against the calendar's identifier, as when it is typed there (rule 6).
public enum PersonTagMatcher {
    /// The one name a title points to, or nil when none or more than one does.
    public static func name(forTitle title: String, among names: [String]) -> String? {
        let title = fold(title)
        let matches = names.filter { name in
            let name = fold(name)
            guard !name.isEmpty else { return false }
            return title == name || title.hasPrefix(name + "'s ") || title.hasPrefix(name + " (")
        }
        return matches.count == 1 ? matches[0] : nil
    }

    /// Names for the calendars and lists that have none yet. One already named is left alone.
    public static func suggestions(titles: [String: String], names: [String], existing: [String: String]) -> [String: String] {
        var found: [String: String] = [:]
        for (id, title) in titles where existing[id] == nil {
            if let name = name(forTitle: title, among: names) { found[id] = name }
        }
        return found
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
    }
}

/// Whose each calendar or list is, as the set-up guide holds it while its step is on screen. A
/// calendar named after one person is offered as theirs, labelled as a suggestion; the person may
/// change any of them. Nothing here is in the vault until `applied(to:)` is saved, which Continue
/// does and no other way out of the step does (Michael's decision, 24 Dec 2026).
public struct PersonTagDraft: Sendable, Equatable {
    /// Matches by title that the person hasn't changed, by calendar or list id.
    public private(set) var suggested: [String: String] = [:]
    /// What the person picked by hand on this step. A nil value is "Everyone".
    public private(set) var chosen: [String: String?] = [:]

    public init() {}

    public init(titles: [String: String], names: [String], existing: [String: String]) {
        suggest(titles: titles, names: names, existing: existing)
    }

    /// Adds a suggestion for each calendar that has no name in the vault and none picked here.
    /// Called again when the calendars arrive after the step opened.
    public mutating func suggest(titles: [String: String], names: [String], existing: [String: String]) {
        let found = PersonTagMatcher.suggestions(titles: titles, names: names, existing: existing)
        for (id, name) in found where chosen[id] == nil { suggested[id] = name }
    }

    /// The name on show for a calendar: the hand pick, then the suggestion, then what the vault has.
    public func name(for id: String, existing: [String: String]) -> String? {
        if let picked = chosen[id] { return picked }
        return suggested[id] ?? existing[id]
    }

    /// The suggested name, while the row still shows it untouched.
    public func suggestion(for id: String) -> String? {
        chosen[id] == nil ? suggested[id] : nil
    }

    /// A pick by hand. It replaces the suggestion, and is still only in the draft.
    public mutating func choose(_ name: String?, for id: String) {
        chosen[id] = .some(name)
        suggested[id] = nil
    }

    /// The vault's names with the draft laid over them: what Continue saves.
    public func applied(to existing: [String: String]) -> [String: String] {
        var tags = existing
        for (id, name) in suggested { tags[id] = name }
        for (id, name) in chosen { tags[id] = name }
        return tags
    }
}

extension Vault {
    /// The profile the person has said is theirs on this device. Nil while the owner is still the
    /// empty "Me" Inglenook made, or there is none: then "Which one are you?" is still open.
    public var chosenOwner: FamilyProfile? {
        guard let owner = profiles.ownerProfile, !ProfileBook.isUntouchedPlaceholder(owner) else { return nil }
        return owner
    }

    /// The people "Which one are you?" offers: everyone but an empty "Me" Inglenook made.
    public var ownerChoices: [FamilyProfile] {
        profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) }
    }

    /// Whether the set-up guide ticks what is set for a question. It ticks nothing in advance
    /// (Michael's decision, 24 Dec 2026): a tick shows once the person has answered, here or on
    /// the choice's own screen, or has moved the setting from where a new install starts.
    public func showsChoice(for step: OnboardingStep) -> Bool {
        if app.hasAnswered(step) { return true }
        switch step {
        case .calendars: return policy.grant(for: .calendar).access != .off
        case .reminders: return policy.grant(for: .reminders).access != .off
        case .briefing: return briefing.level != .off
        case .lock: return app.lockAfter != .atOnce
        case .welcome, .people, .brain, .done: return false
        }
    }
}

// The set-up guide's own words. Fixed text: nothing here is read from the family's data.
extension OnboardingStep {
    /// The question in two or three words, for the largest text sizes, where the full question
    /// filled the screen and hid the choices under it.
    public var shortQuestion: String {
        switch self {
        case .welcome, .done: question
        case .people: "Your family"
        case .calendars: "Use your calendars?"
        case .reminders: "Use your reminders?"
        case .briefing: "Shown while locked?"
        case .brain: "Who answers?"
        case .lock: "When to lock?"
        }
    }

    /// What holds while no choice is ticked, so Continue past an unticked question says what it leaves.
    public var untilChosen: String? {
        switch self {
        case .calendars: "Nothing is chosen yet. Until you choose, Inglenook doesn't look at your calendars."
        case .reminders: "Nothing is chosen yet. Until you choose, Inglenook doesn't look at your reminders."
        case .briefing: "Nothing is chosen yet. Until you choose, nothing shows outside Inglenook."
        case .lock: "Nothing is chosen yet. Until you choose, Inglenook locks every time you leave it."
        case .welcome, .people, .brain, .done: nil
        }
    }

    /// What each access level lets the person do, said under the choice in the set-up guide. It
    /// recommends neither. Whether a brain's change waits for a tap is read from the grant as it
    /// stands, so the line is true at that moment (rule 4).
    public static func choiceLine(_ access: AccessLevel, reminders: Bool, grant: Grant) -> String {
        switch access {
        case .off:
            return "Inglenook doesn't look at them."
        case .read:
            return reminders ? "See your reminders in To do. Inglenook changes nothing."
                             : "See your events on Home and the Board. Inglenook changes nothing."
        default:
            let does = reminders ? "Also add, change and tick off reminders in Inglenook."
                                 : "Also add and change events in Inglenook."
            let asksFirst = !grant.approvals.values.contains(.allowAndTell)
            return does + (asksFirst ? " What a brain proposes waits for your tap, or for your yes when you asked for it."
                                     : " Some changes a brain proposes are set to run without asking.")
        }
    }

    /// What "brain" means, said once, on the brain step.
    public static let whatABrainIs = "The brain is what answers questions and proposes changes."

    /// The brain step's line on every brain but Apple's on this device.
    public static let otherBrains = "Other brains send your questions off this device, and each says where. A brain sees only what each source lets it."

    /// Under "Which one are you?": what the answer is for, and what it never does.
    public static let whichOneLine = "This only tells Inglenook which profile is yours on this device. It never limits what anyone can see."

    /// The name of the answer in the list of answers: "Family", "Calendars".
    public var answerTitle: String {
        switch self {
        case .welcome, .done: ""
        case .people: "Family"
        case .calendars: SetupStep.calendars.title
        case .reminders: SetupStep.reminders.title
        case .briefing: SetupStep.briefing.title
        case .brain: SetupStep.brain.title
        case .lock: "Locks"
        }
    }

    /// The answer as it stands, in a word or two, from the vault's own settings.
    public func answer(in vault: Vault) -> String {
        switch self {
        case .welcome, .done: return ""
        case .people:
            let count = vault.profiles.people.count
            return count == 0 ? "No one yet" : count == 1 ? "1 person" : "\(count) people"
        case .calendars: return SetupStep.calendars.status(in: vault)
        case .reminders: return SetupStep.reminders.status(in: vault)
        case .briefing: return SetupStep.briefing.status(in: vault)
        case .brain: return SetupStep.brain.status(in: vault)
        case .lock: return vault.app.lockAfter.label
        }
    }
}

extension SetupStep {
    /// What tapping the step's row on Home does, as the row's last line: "Switch on", or
    /// "Change" for one that is on already.
    public func actionLabel(in vault: Vault) -> String {
        isDone(in: vault) ? "Change" : "Switch on"
    }
}
