import Foundation

// Several sources switched on together (Michael, 30 Dec 2026): tick what is wanted, tap once, and iOS's own prompts come
// one straight after another. Nothing is ticked in advance, everything still starts off, and a tick is the person's own
// yes for that one source (rules 1 and 3). This decides what is asked, in what order and once each. `AppModel.switchOn`
// does the asking.

public struct ConnectionRun: Sendable, Equatable {
    /// One thing to ask for. Each brings up one prompt of iOS's at most, whatever it covers.
    public enum Step: Sendable, Hashable {
        case source(ConnectorID)
        /// Apple Health, once, for the kinds ticked and no others.
        case health([ConnectorID])
        /// Where this device is, once, for everything ticked that starts from there.
        case location([ConnectorID])

        public var sources: [ConnectorID] {
            switch self {
            case .source(let id): [id]
            case .health(let ids), .location(let ids): ids
            }
        }

        /// What it is called while it is being asked: "2 of 5: Reminders".
        public var title: String {
            switch self {
            case .source(let id): ConnectorManifest.manifest(for: id).name
            case .health: ConnectionRun.healthName
            case .location(let ids): VisitWords.list(ids.map { ConnectorManifest.manifest(for: $0).name })
            }
        }
    }

    /// What they are called together, on the list of ticks and wherever how it went is said.
    public static let healthName = "Apple Health"
    /// Those Apple Health holds, in the order their rows show.
    public static let healthKinds: [ConnectorID] = [.healthSteps, .healthStanding, .healthActivity, .healthWeight, .health]
    /// Those that look near home, or from where this device is.
    public static let placeKinds: [ConnectorID] = [.weather, .travel, .daysOut]
    /// Public look-ups that need no key and are sent nothing about the family (rule 1).
    public static let lookUps: [ConnectorID] = [.foodLabels, .bookDetails, .news, .tflStatus]
    /// Every source on the list, in the order it is asked for.
    public static let offered: [ConnectorID] = [.calendar, .reminders, .photos] + healthKinds + placeKinds + [.capture] + lookUps
    /// The two the one switch is about.
    public static let addsTo: [ConnectorID] = [.calendar, .reminders]

    public let steps: [Step]
    /// Ticked, but each needs something typed or another company's page first, so it is left for later.
    public let heldBack: [ConnectorID]
    /// "Let it add things too": calendars and reminders may be added to, and each change still asks.
    public let addsToo: Bool

    /// - Parameters:
    ///   - knowsHome: an address or a town is saved, so where this device is needn't be asked for.
    ///   - startsFromHere: journeys start from where this device is, whatever is saved.
    ///   - explained: the AI parts whose company and sends were on the page just agreed to (`AIPart`). Any other is held back.
    public init(ticked: Set<ConnectorID>, addsToo: Bool = false, policy: AccessPolicy = AccessPolicy(), knowsHome: Bool = false,
                startsFromHere: Bool = true, explained: Set<ConnectorID> = []) {
        self.addsToo = addsToo
        // One that is on already is left as it is.
        let wanted = Self.offered.filter { ticked.contains($0) && policy.grant(for: $0).access == .off }
        // A switch left on with no key is on again from the page, as its own page would have it.
        let parts = AIPart.all.filter { ticked.contains($0) && explained.contains($0) }
        let health = Self.healthKinds.filter { wanted.contains($0) }, places = Self.placeKinds.filter { wanted.contains($0) }
        let asksWhere = !places.isEmpty && (!knowsHome || (startsFromHere && places.contains(.travel)))
        var steps: [Step] = []
        for id in wanted {
            if health.contains(id) {
                if id == health.first { steps.append(.health(health)) }
            } else if asksWhere, places.contains(id) {
                if id == places.first { steps.append(.location(places)) }
            } else {
                steps.append(.source(id))
            }
        }
        self.steps = steps + parts.map(Step.source)
        heldBack = ConnectorID.allCases.filter { ticked.contains($0) && !Self.offered.contains($0) && !parts.contains($0) }
    }

    /// Every source it switches on, in order.
    public var sources: [ConnectorID] { steps.flatMap(\.sources) }

    /// How many of the list's rows are ticked. Apple Health is one row, whichever of its kinds are.
    public static func rows(ticked: Set<ConnectorID>) -> Int {
        let kinds = ticked.intersection(healthKinds)
        return ticked.count - kinds.count + (kinds.isEmpty ? 0 : 1)
    }

    /// "Switch on 5".
    public static func button(_ count: Int) -> String { "Switch on \(count)" }

    /// How far a source goes: only looking, but for calendars and reminders with the switch on. Never above what the source
    /// allows.
    public func access(for id: ConnectorID) -> AccessLevel {
        min(addsToo && Self.addsTo.contains(id) ? .readWrite : .read, ConnectorManifest.manifest(for: id).maxAccess)
    }

    /// The grant to save for a source. What a brain off the device may see of it isn't touched, but for an AI part, whose
    /// one switch is for just that.
    public func grant(for id: ConnectorID, from policy: AccessPolicy) -> Grant {
        if AIPart.all.contains(id) { return AIPart.grant(for: id) }
        var grant = policy.grant(for: id)
        grant.access = access(for: id)
        return grant
    }

    // MARK: What each row says

    /// What it is for and, when anything leaves this device, what goes and to whom. One line on an iPhone, or two.
    public static func line(for id: ConnectorID, policy: AccessPolicy = AccessPolicy(), brains: [BrainKind] = []) -> String {
        if AIPart.all.contains(id) { return AIPart.sends(id) }
        guard let sees = PrivacyLines.brainsWouldSee(id, policy: policy, brains: brains) else { return use(of: id) }
        return use(of: id) + " " + sees
    }

    private static func use(of id: ConnectorID) -> String {
        switch id {
        case .calendar: "Who is where, and what clashes."
        case .reminders: "To-dos, chores and bills."
        case .photos: "Clearing out old ones, and finding one."
        case .health: "What you ate, from apps that log food there."
        case .healthSteps: "Today's steps."
        case .healthStanding: "The hours you stood, from an Apple Watch."
        case .healthActivity: "Workouts and exercise minutes."
        case .healthWeight: "Your weight as a trend."
        case .weather: "The week ahead. Apple gets your area to about a kilometre."
        case .travel: "When to leave. Apple Maps gets the start and end of each journey."
        case .daysOut: "Apple Maps gets your area to about a kilometre, the places, and the day and time you'd arrive."
        case .capture: "Dates in a letter or photo, read on this device."
        case .foodLabels: "What is in a product. Open Food Facts gets the barcode you scan."
        case .bookDetails: "Open Library gets the one book you tap Look up on."
        case .news: "The BBC's top stories when you ask. Nothing about you is sent."
        case .tflStatus: "TfL gets the name of a line or bus on your way."
        default: ConnectorManifest.manifest(for: id).reads
        }
    }

    /// The name on its row. A kind inside Apple Health's row needn't say Apple Health again.
    public static func name(of id: ConnectorID) -> String {
        let name = ConnectorManifest.manifest(for: id).name
        guard healthKinds.contains(id), let kind = name.components(separatedBy: ": ").last else { return name }
        return SearchShield.capitalisedFirst(kind)
    }

    /// A row that says how one stands, named as its tick is: a source, or Apple Health with the kinds meant under it.
    public struct Named: Sendable, Equatable, Identifiable {
        public let title: String
        /// "Steps and weight". Nil for anything but Apple Health.
        public let kinds: String?
        public let sources: [ConnectorID]
        public var id: String { title }

        /// In a sentence: "Apple Health (steps and weight)".
        var words: String { kinds.map { "\(title) (\($0.lowercased()))" } ?? title }
    }

    /// These by name, in their order, with Apple Health's kinds together.
    public static func named(_ ids: [ConnectorID]) -> [Named] {
        let kinds = healthKinds.filter { ids.contains($0) }
        var rows: [Named] = []
        for id in ids {
            guard healthKinds.contains(id) else {
                rows.append(Named(title: name(of: id), kinds: nil, sources: [id]))
                continue
            }
            guard !rows.contains(where: { $0.title == healthName }) else { continue }
            let words = VisitWords.list(kinds.map { name(of: $0).lowercased() })
            rows.append(Named(title: healthName, kinds: SearchShield.capitalisedFirst(words), sources: kinds))
        }
        return rows
    }
}

/// How long the run waits for one answer before it goes on without it. The time iOS's prompt is in front isn't counted,
/// since then Inglenook isn't: someone may be reading it. Apple Health's sheet is long and leaves Inglenook in front, so
/// it has longer.
public struct ConnectionWait: Sendable, Equatable {
    /// In front with nothing answered, in seconds.
    public static let longest: TimeInterval = 30
    public static let longestForHealth: TimeInterval = 90
    /// Back in front after a prompt, or after being somewhere else. An answer comes at once if there is one.
    public static let afterComingBack: TimeInterval = 3

    private let isHealth: Bool
    private var inFront: TimeInterval = 0
    /// Since coming back. Nil until Inglenook has been out of front.
    private var sinceBack: TimeInterval?

    public init(for step: ConnectionRun.Step) {
        if case .health = step { isHealth = true } else { isHealth = false }
    }

    /// Another moment with no answer.
    /// - Returns: true once the run goes on without one.
    public mutating func isOver(after seconds: TimeInterval, isInFront: Bool) -> Bool {
        guard isInFront else {
            sinceBack = 0
            return false
        }
        inFront += seconds
        if let back = sinceBack { sinceBack = back + seconds }
        if inFront >= (isHealth ? Self.longestForHealth : Self.longest) { return true }
        // Something pulled down over Health's sheet and put away again leaves the sheet where it was.
        return !isHealth && (sinceBack ?? 0) >= Self.afterComingBack
    }
}

/// How a run went, for its one page at the end. Sources only, never anything read from them.
public struct ConnectionOutcome: Sendable, Equatable {
    public private(set) var on: [ConnectorID] = []
    /// iOS said no.
    public private(set) var refused: [ConnectorID] = []
    /// iOS asked and nobody answered, or it never asked.
    public private(set) var unanswered: [ConnectorID] = []
    /// Not on for one of `problems`.
    public private(set) var failed: [ConnectorID] = []
    /// Why another isn't on, in words for the screen.
    public private(set) var problems: [String] = []
    /// Something that looks near home is on, and nobody has said where home is.
    public var needsHome = false

    public init() {}

    public mutating func add(_ id: ConnectorID, isOn: Bool, problem: String? = nil) {
        if isOn {
            on.append(id)
        } else if let problem {
            failed.append(id)
            if !problems.contains(problem) { problems.append(problem) }
        } else {
            refused.append(id)
        }
    }

    public mutating func addUnanswered(_ ids: [ConnectorID]) { unanswered += ids }

    /// What came of one step, after those before it.
    public mutating func add(_ step: ConnectionOutcome) {
        on += step.on
        refused += step.refused
        unanswered += step.unanswered
        failed += step.failed
        for problem in step.problems where !problems.contains(problem) { problems.append(problem) }
    }

    /// Everything it says something about, so no row says something else.
    public var said: Set<ConnectorID> { Set(on + refused + unanswered + failed) }

    /// Not on, and not because the person left them off.
    public var notByChoice: [ConnectorID] { refused + unanswered + failed }

    /// The same, as things stand now: an answer may come late, and a source may be switched on or off since.
    public func now(_ policy: AccessPolicy) -> ConnectionOutcome {
        func isOn(_ id: ConnectorID) -> Bool { policy.grant(for: id).access > .off }
        var now = self
        now.on = (on + notByChoice).filter(isOn)
        now.refused.removeAll(where: isOn)
        now.unanswered.removeAll(where: isOn)
        now.failed.removeAll(where: isOn)
        if now.failed.isEmpty { now.problems = [] }
        return now
    }

    /// "On: Calendars, Reminders and Apple Health (steps)."
    public var onLine: String? { on.isEmpty ? nil : "On: \(Self.names(on))." }

    /// "Not on: Photos, because this iPhone said no."
    public func refusedLine(device: String) -> String? {
        refused.isEmpty ? nil : "Not on: \(Self.names(refused)), because this \(device) said no."
    }

    /// "Not on: Reminders, because iOS's question wasn't answered."
    public var unansweredLine: String? {
        unanswered.isEmpty ? nil : "Not on: \(Self.names(unanswered)), because iOS's question wasn't answered."
    }

    private static func names(_ ids: [ConnectorID]) -> String { VisitWords.list(ConnectionRun.named(ids).map(\.words)) }
}

/// What can't join a run, because each needs something first that no prompt of iOS's can give.
public enum ConnectionNeed: String, Sendable, CaseIterable, Identifiable {
    case gmail, nationalRail, homeAssistant, claude

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gmail: "Gmail"
        case .nationalRail: "National Rail"
        case .homeAssistant: "Home Assistant"
        case .claude: "What Claude can do"
        }
    }

    /// The one more thing.
    public var needs: String {
        switch self {
        case .gmail: "Google's own page, to sign in"
        case .nationalRail: "A free key from National Rail"
        case .homeAssistant: "Its address on your network"
        case .claude: "Your own Claude key"
        }
    }

    public var sources: [ConnectorID] {
        switch self {
        case .gmail: [.gmail]
        case .nationalRail: [.nationalRail]
        case .homeAssistant: [.homeAssistant]
        case .claude: [.webSearch, .foodPhotos, .fridgePhotos, .newStickers, .placeSorting, .placeLogos]
        }
    }

    /// Those with something still off.
    public static func left(_ policy: AccessPolicy) -> [ConnectionNeed] {
        allCases.filter { need in need.sources.contains { policy.grant(for: $0).access == .off } }
    }
}
