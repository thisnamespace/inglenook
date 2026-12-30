import Foundation

// What the answers a person has given already decide, so nothing asks again or sends them to Settings
// for it. Plain code: nothing here switches anything on (rules 1 and 3).

extension AppSettings {
    /// True once the person has answered this question: in the set-up, by ticking it or by going past it
    /// unticked, or by making the same choice on its own screen.
    public func hasAnswered(_ step: OnboardingStep) -> Bool {
        answered.contains(step.rawValue)
    }

    /// Records that a question was answered.
    public mutating func markAnswered(_ step: OnboardingStep) {
        answered.insert(step.rawValue)
    }
}

extension OnboardingStep {
    /// The question that decides whether Inglenook may use this source, if there is one.
    public static func question(for source: ConnectorID) -> OnboardingStep? {
        switch source {
        case .calendar: .calendars
        case .reminders: .reminders
        default: nil
        }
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

/// Matches people to calendars and lists by their titles, so a calendar called "Sam" or "Sam's
/// swimming" is offered as Sam's (`Vault.peopleFound`). Only the name is kept, against the calendar's
/// identifier, and only once it is said yes to (rule 6).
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

    /// A name for someone nobody has added yet: "Ella", "Ella's school" or "Ella (reminders)". Nil for a title that is
    /// more than a name, or a word calendars are often called.
    static func newName(inTitle title: String) -> String? {
        var words = ProfileText.oneLine(title).replacingOccurrences(of: "\u{2019}", with: "'")
        if let bracket = words.range(of: " (") { words = String(words[..<bracket.lowerBound]) }
        if let owned = words.range(of: "'s ") { words = String(words[..<owned.lowerBound]) } else if words.hasSuffix("'s") { words = String(words.dropLast(2)) }
        // One word with a capital, all letters but for a hyphen, and not shouted.
        guard words.count >= 2, words.count <= FamilyProfile.maxNameLength, let first = words.first, first.isUppercase,
              words.allSatisfy({ $0.isLetter || $0 == "-" }), words.dropFirst().contains(where: { $0.isLowercase }),
              !CalendarNames.titleWords.contains(ProfileText.folded(words)) else { return nil }
        return words
    }

    private static func fold(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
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
}
