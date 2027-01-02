import Foundation

/// How long Inglenook stays unlocked after it leaves the foreground. "At once" is how it has
/// always worked, and is where a new install starts.
public enum LockDelay: String, Codable, Sendable, CaseIterable, Identifiable {
    case atOnce
    case oneMinute
    case fiveMinutes

    public var id: String { rawValue }

    public var seconds: TimeInterval {
        switch self {
        case .atOnce: 0
        case .oneMinute: 60
        case .fiveMinutes: 300
        }
    }

    public var label: String {
        switch self {
        case .atOnce: "At once"
        case .oneMinute: "After 1 minute"
        case .fiveMinutes: "After 5 minutes"
        }
    }

    /// True when Inglenook must lock, having been out of the foreground for this long. The app
    /// measures the time with a clock that can't be set back. A time it can't trust, less than
    /// zero or not a number, locks.
    public func mustLock(awayFor seconds: TimeInterval) -> Bool {
        guard seconds.isFinite, seconds >= 0 else { return true }
        return seconds >= self.seconds
    }

    /// iOS's own passcode screen can look like leaving. Back within this many seconds of an unlock, nobody had left.
    public static let passcodeScreen: TimeInterval = 3

    /// How long after it was left Inglenook locks by itself, if nobody has come back.
    /// - Parameter justUnlocked: it was unlocked as it was left.
    public func locksItself(justUnlocked: Bool) -> TimeInterval { justUnlocked ? max(seconds, Self.passcodeScreen) : seconds }

    /// What Settings says under the choice.
    public var footer: String {
        switch self {
        case .atOnce:
            "Asks for Face ID, Touch ID or your passcode every time you come back."
        case .oneMinute, .fiveMinutes:
            "If you come back within \(self == .oneMinute ? "1 minute" : "5 minutes"), it opens with no Face ID. Until then its key stays in this device's memory."
        }
    }
}

/// Choices about the app itself, kept in the vault with everything else. Nothing here is about
/// the family.
public struct AppSettings: Codable, Sendable, Equatable {
    /// How long Inglenook stays unlocked after it leaves the foreground.
    public var lockAfter: LockDelay
    /// True once the person has finished or skipped the set-up.
    public var setupHidden: Bool
    /// How long a conversation in Ask, and the changes waiting for a tap, are kept across a lock.
    public var keepConversations: ConversationKeep
    /// True once the person has seen the short set-up that opens over Home on the first run.
    public var welcomeSeen: Bool
    /// False once the person has put the short how-to lines away. What a screen says about where
    /// data goes is not a tip, and always shows.
    public var showTips: Bool
    /// How To do sorts its reminders into sections: by due date until the person picks another.
    public var toDoGrouping: ToDoGrouping = .dueDate
    /// The questions the person has answered, wherever they were asked, by `OnboardingStep` name, so a tab can
    /// tell "chose Off" from "never asked". Only which questions, never what was chosen.
    public var answered: Set<String> = []
    /// When the notification carrying `OutsideHint.line` comes, so the line is given once. Only a time.
    public var outsideHintAt: Date?
    /// How Inglenook looks on this device (`Look`). Standard sets no colour of its own. A name, and
    /// nothing about the family.
    public var look: Look = .standard
    /// Light, dark or as the device is set.
    public var appearance: LookAppearance = .automatic
    /// What the family calls the assistant (`AssistantName`). Nil is Inglenook.
    public var assistantName: String?
    /// How a collection's things are shown on this device: pictures until the person picks another.
    public var collectionLayout: CollectionLayout = .pictures
    /// How the Board behaves as a screen of its own on this iPad. Times of day and switches.
    public var dockedScreen: DockedScreen = .standard
    /// What this phone's Apple Watch may show and say, once it is on. Two switches.
    public var watch: WatchChoices = .standard
    /// How much a yes in words may do, for someone who is asked first. A choice, and nothing about the family.
    public var spokenYes: SpokenYesLevel = .standard
    /// Whether what is asked for is done at once. Choosing either also lets a yes do all it may: the narrower level is
    /// only ever one chosen before there was this.
    public private(set) var whenIAsk: WhenIAsk = .standard

    public mutating func choose(_ choice: WhenIAsk) {
        whenIAsk = choice
        spokenYes = .deleteAndSend
    }
    /// The features that have said what they are, as they were first opened, by name. Settings, Help clears it.
    public var explained: Set<String> = []

    public init(lockAfter: LockDelay = .atOnce, setupHidden: Bool = false,
                keepConversations: ConversationKeep = .standard, welcomeSeen: Bool = false,
                showTips: Bool = true) {
        self.lockAfter = lockAfter
        self.setupHidden = setupHidden
        self.keepConversations = keepConversations
        self.welcomeSeen = welcomeSeen
        self.showTips = showTips
    }

    public static let standard = AppSettings()

    enum CodingKeys: String, CodingKey, CaseIterable { case lockAfter, setupHidden, keepConversations, welcomeSeen, showTips, toDoGrouping, answered, outsideHintAt, look, appearance, assistantName, collectionLayout, dockedScreen, watch, spokenYes, whenIAsk, explained }

    /// A choice this build can't read, from a newer one, falls back to the stricter one: locking at
    /// once, and keeping no conversation. A vault saved before conversations could be kept has no
    /// choice at all, and gets the standard one.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lockAfter = (try? c.decodeIfPresent(LockDelay.self, forKey: .lockAfter)) ?? .atOnce
        setupHidden = (try? c.decodeIfPresent(Bool.self, forKey: .setupHidden)) ?? false
        if c.contains(.keepConversations) {
            keepConversations = (try? c.decode(ConversationKeep.self, forKey: .keepConversations)) ?? .untilLock
        } else {
            keepConversations = .standard
        }
        welcomeSeen = (try? c.decodeIfPresent(Bool.self, forKey: .welcomeSeen)) ?? false
        showTips = (try? c.decodeIfPresent(Bool.self, forKey: .showTips)) ?? true
        toDoGrouping = (try? c.decodeIfPresent(ToDoGrouping.self, forKey: .toDoGrouping)) ?? .dueDate
        answered = (try? c.decodeIfPresent(Set<String>.self, forKey: .answered)) ?? []
        outsideHintAt = try? c.decodeIfPresent(Date.self, forKey: .outsideHintAt)
        explained = (try? c.decodeIfPresent(Set<String>.self, forKey: .explained)) ?? []
        // A look this build doesn't have is the standard one.
        look = (try? c.decodeIfPresent(Look.self, forKey: .look)) ?? .standard
        appearance = (try? c.decodeIfPresent(LookAppearance.self, forKey: .appearance)) ?? .automatic
        collectionLayout = (try? c.decodeIfPresent(CollectionLayout.self, forKey: .collectionLayout)) ?? .pictures
        dockedScreen = (try? c.decodeIfPresent(DockedScreen.self, forKey: .dockedScreen)) ?? .standard
        watch = (try? c.decodeIfPresent(WatchChoices.self, forKey: .watch)) ?? .standard
        // None yet is the standard one, and one that can't be read is the stricter.
        spokenYes = c.contains(.spokenYes) ? (try? c.decode(SpokenYesLevel.self, forKey: .spokenYes)) ?? .addAndPlan : .standard
        // None yet is doing it, but for someone who had chosen to have more asked about. One that can't be read asks.
        whenIAsk = c.contains(.whenIAsk) ? (try? c.decode(WhenIAsk.self, forKey: .whenIAsk)) ?? .askFirst : spokenYes == .addAndPlan ? .askFirst : .standard
        // Checked again: a name from elsewhere is read into every brain's instructions.
        assistantName = (try? c.decodeIfPresent(String.self, forKey: .assistantName)).flatMap { $0 }.flatMap { (try? AssistantName.checked($0, family: [])) ?? nil }
    }
}
