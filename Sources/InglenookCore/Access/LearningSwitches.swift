import Foundation

/// Where a fact Inglenook learns came from (rule 6). Each has its own switch in Settings,
/// What Inglenook knows.
public enum LearningSource: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    /// The brain, answering your questions in the conversation.
    case ask
    case skills
    case email
    /// An answer you pasted back from the Claude app.
    case claudeApp
    /// AI apps using Inglenook as a connector on the Mac.
    case macApps
    case family
    case capture
    /// Check-in history: the patterns Inglenook counts from it, and the changes it or a brain
    /// suggests. Never a fact in Memory; see `CheckInPatterns` and `CheckInTrials`.
    case checkIns
    /// "How was it?" after a day out: likes offered for someone's profile (`OutingBook`).
    case daysOut
    /// What the family kept, corrected and removed of what AI made (`MadeByAIBook`).
    case reviews
    /// People who visit: a day they often come on, and things bought for them more than once (`VisitorBook`).
    case visits
    /// How often something for the house is bought, to offer a better gap (`HouseBook.gapOffer`).
    case house
    /// Authors someone gives four stars or more, offered for their own likes (`BookHabits`).
    case books
    /// How often a stronger model was asked for, by kind of job, to offer a bigger start (`ModelSizing`).
    case modelSizes
    /// Which cards on Home are opened, and at what time of the week (`HomeHabits`).
    case home

    /// Who a fact was learned from, given who proposed it. An email wins over everything else.
    public init(proposer: Proposer, fromMail: Bool) {
        if fromMail { self = .email; return }
        switch proposer {
        case .onDeviceBrain, .cloudBrain: self = .ask
        case .skill: self = .skills
        case .macApp: self = .macApps
        case .family: self = .family
        case .capture: self = .capture
        case .pastedAnswer: self = .claudeApp
        }
    }

    public var name: String {
        switch self {
        case .ask: "Questions in the conversation"
        case .skills: "Skills"
        case .email: "Email"
        case .claudeApp: "Answers pasted from the Claude app"
        case .macApps: "AI apps on this Mac"
        case .family: "The family's devices"
        case .capture: "Capture"
        case .checkIns: "Check-ins"
        case .daysOut: "Days out"
        case .reviews: "Reviews of what AI made"
        case .visits: "People who visit"
        case .house: "What the house runs out of"
        case .books: "My books"
        case .modelSizes: "Asking for a stronger model"
        case .home: "What you open on Home"
        }
    }

    /// Lower case, for "Learned from …".
    public var phrase: String {
        switch self {
        case .ask: "a question in the conversation"
        case .skills: "a skill"
        case .email: "an email"
        case .claudeApp: "an answer pasted from the Claude app"
        case .macApps: "an AI app on this Mac"
        case .family: "a family member's device"
        case .capture: "a capture"
        case .checkIns: "your check-ins"
        case .daysOut: "days out you rated"
        case .reviews: "your reviews of what AI made"
        case .visits: "their visits"
        case .house: "how often you bought it"
        case .books: "the stars you gave"
        case .modelSizes: "how often you asked for a stronger model"
        case .home: "what you open on Home"
        }
    }

    /// Only your own questions may learn without asking. Everything else is someone else's words
    /// or a proposal that always waits (rules 4 and 8), so its choices stop at Ask me. Reviews are your
    /// own taps, and teach only our own words about how often you kept something. What you open on Home is only
    /// counts, and changes nothing but which card is in front.
    public var mayLearnWithoutAsking: Bool { self == .ask || self == .reviews || self == .home }

    /// Where its switch starts. Ask me, but for Home, which learns and says so with Undo (Michael's decision, 30 Dec 2026).
    public var start: LearningMode { self == .home ? .learnAndShow : .askMe }

    public var modes: [LearningMode] {
        mayLearnWithoutAsking ? LearningMode.allCases : [.off, .askMe]
    }
}

public enum LearningMode: String, Codable, Sendable, CaseIterable, Hashable {
    case off
    case askMe
    /// Saves the fact, then shows it in the conversation with Undo.
    case learnAndShow

    public var label: String {
        switch self {
        case .off: "Off"
        case .askMe: "Ask me"
        case .learnAndShow: "Learn and show me"
        }
    }
}

/// The learning switches. Every source starts at Ask me (rule 6), but for what is opened on Home.
public struct LearningSettings: Codable, Sendable, Hashable {
    private var modes: [LearningSource: LearningMode]

    public init(_ modes: [LearningSource: LearningMode] = [:]) {
        self.modes = [:]
        for (source, mode) in modes { set(mode, for: source) }
    }

    public static let standard = LearningSettings()

    public func mode(for source: LearningSource) -> LearningMode {
        modes[source] ?? source.start
    }

    /// A choice a source can't have is kept as Ask me, never as something looser.
    public mutating func set(_ mode: LearningMode, for source: LearningSource) {
        modes[source] = source.modes.contains(mode) ? mode : .askMe
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode([String: String].self)
        self.init()
        for (key, value) in raw {
            guard let source = LearningSource(rawValue: key) else { continue }
            set(LearningMode(rawValue: value) ?? .askMe, for: source)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(Dictionary(uniqueKeysWithValues: modes.map { ($0.key.rawValue, $0.value.rawValue) }))
    }
}
