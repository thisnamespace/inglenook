import Foundation

/// A feature of the Extra support add-on. Each has its own switch, and is absent while off.
public enum ExtraSupportFeature: String, Codable, Sendable, CaseIterable, Identifiable {
    case keepAsking
    case ladder
    case routines
    case nowView
    case roughDay
    case sitWithMe
    case learning
    case breakDown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .keepAsking: "Keep asking until answered"
        case .ladder: "Stronger asks"
        case .routines: "Routines, one step at a time"
        case .nowView: "Now view"
        case .roughDay: "Rough day switch"
        case .sitWithMe: "Sit with me"
        case .learning: "Learning what works"
        case .breakDown: "Break this down, and sort what's on my mind"
        }
    }

    public var detail: String {
        switch self {
        case .keepAsking: "A check-in can ask again every few minutes until you answer, up to its last ask."
        case .ladder: "From the second ask, a check-in can say its words aloud in place of the sound, then say them twice and ask more often. On iPhone and iPad it can finish with an alarm, which you switch on for each check-in."
        case .routines: "A check-in can be a list of steps, such as Medication, Breakfast, Teeth, shown one at a time."
        case .nowView: "Under More on Home: only what is on, the one thing to do, and what is next."
        case .roughDay: "A button on Home that offers to move what can wait to tomorrow."
        case .learning: "From five entries up, Inglenook shows what it has counted, such as how long a task usually takes, and may offer one change to when a check-in asks. You choose."
        case .breakDown: "Press and hold a to-do to break it into small steps. What's on my mind, in To do and under More on Home, sorts everything you type into tasks. A brain you have chosen can draft them too. Nothing is added until you tap."
        case .sitWithMe: "A timed session for one task. Inglenook counts down, can speak at the points you choose, and asks whether it is done at the end. With a brain chosen, \u{201C}I'm stuck\u{201D} asks it for the next small step."
        }
    }
}

/// The Extra support add-on: off until switched on, with a switch per feature. It holds only
/// which features are on. Inglenook never asks for or keeps a diagnosis.
public struct ExtraSupport: Codable, Sendable, Equatable {
    /// Whether the one setup question has been answered, so it isn't asked again.
    public var asked: Bool
    public var features: Set<ExtraSupportFeature>

    public init(asked: Bool = false, features: Set<ExtraSupportFeature> = []) {
        self.asked = asked
        self.features = features
    }

    public static let off = ExtraSupport()
    /// What "Yes" to the setup question, or the main switch, turns on.
    public static let recommended = Set(ExtraSupportFeature.allCases)

    public var isOn: Bool { !features.isEmpty }

    public func has(_ feature: ExtraSupportFeature) -> Bool { features.contains(feature) }

    /// The check-in as it behaves with these features: with keep asking off it asks once, and with
    /// routines off it is one question. An alarm is one of the stronger asks, so it goes with them. What was saved is kept, so switching back on restores it.
    public func applied(to checkIn: CheckIn) -> CheckIn {
        var result = checkIn
        if !has(.keepAsking) { result.keepAsking = false }
        // The ladder only climbs while a check-in keeps asking.
        if !has(.ladder) || !result.keepAsking {
            result.steps = [.banner]
            result.shrinkingGap = false
        }
        if !has(.routines) { result.routine = nil }
        return result
    }

    /// For a vault saved before the add-on existed: check-ins already using its features keep
    /// them, and the question isn't asked. An empty vault starts with it off.
    public static func inferred(from checkIns: [CheckIn]) -> ExtraSupport {
        checkIns.isEmpty ? .off : ExtraSupport(asked: true, features: recommended)
    }
}
