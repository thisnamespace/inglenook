import Foundation

// What the walk-through's answers already decide, so no tab asks again or sends the person to
// Settings for it. Plain code: nothing here switches anything on (rules 1 and 3).

extension AppSettings {
    /// True once the person has answered this question: in the walk-through, by choosing or by
    /// tapping Continue past what was ticked, or by making the same choice on its own screen.
    public func hasAnswered(_ step: OnboardingStep) -> Bool {
        answered.contains(step.rawValue)
    }

    /// Records that a question was answered. The welcome and the summary ask nothing.
    public mutating func markAnswered(_ step: OnboardingStep) {
        guard OnboardingStep.questions.contains(step) else { return }
        answered.insert(step.rawValue)
    }
}

extension OnboardingStep {
    /// The question that decides whether Inglenook may use this source, if the walk-through has one.
    public static func question(for source: ConnectorID) -> OnboardingStep? {
        switch source {
        case .calendar: .calendars
        case .reminders: .reminders
        default: nil
        }
    }
}

extension SetupStep {
    /// The walk-through's question for this step of the first-run list.
    public var question: OnboardingStep {
        switch self {
        case .calendars: .calendars
        case .reminders: .reminders
        case .briefing: .briefing
        case .brain: .brain
        }
    }

    /// The steps still to decide: the ones the walk-through was closed before. An answered step is
    /// not listed again, whatever was chosen. A brain is optional and Inglenook starts with one,
    /// so with only that step left there is nothing left.
    public static func left(in vault: Vault) -> [SetupStep] {
        let left = allCases.filter { !vault.app.hasAnswered($0.question) }
        return left == [.brain] ? [] : left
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

/// Matches the names given in the walk-through to calendars and lists by their titles, so a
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
