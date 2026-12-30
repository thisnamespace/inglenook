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
            case .health: "Apple Health"
            case .location(let ids): VisitWords.list(ids.map { ConnectorManifest.manifest(for: $0).name })
            }
        }
    }

    /// Those Apple Health holds, in the order their rows show.
    public static let healthKinds: [ConnectorID] = [.healthSteps, .healthStanding, .healthActivity, .healthWeight, .health]
    /// Those that look near home, or from where this device is.
    public static let placeKinds: [ConnectorID] = [.weather, .travel, .daysOut]
    /// Every source on the list, in the order it is asked for.
    public static let offered: [ConnectorID] = [.calendar, .reminders, .photos] + healthKinds + placeKinds + [.capture]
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
    public init(ticked: Set<ConnectorID>, addsToo: Bool = false, policy: AccessPolicy = AccessPolicy(), knowsHome: Bool = false,
                startsFromHere: Bool = true) {
        self.addsToo = addsToo
        // One that is on already is left as it is.
        let wanted = Self.offered.filter { ticked.contains($0) && policy.grant(for: $0).access == .off }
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
        self.steps = steps
        heldBack = ConnectorID.allCases.filter { ticked.contains($0) && !Self.offered.contains($0) }
    }

    /// Every source it switches on, in order.
    public var sources: [ConnectorID] { steps.flatMap(\.sources) }

    /// "Switch on 5".
    public static func button(_ count: Int) -> String { "Switch on \(count)" }

    /// How far a source goes: only looking, but for calendars and reminders with the switch on. Never above what the source
    /// allows.
    public func access(for id: ConnectorID) -> AccessLevel {
        min(addsToo && Self.addsTo.contains(id) ? .readWrite : .read, ConnectorManifest.manifest(for: id).maxAccess)
    }

    /// The grant to save for a source. What a brain off the device may see of it isn't touched.
    public func grant(for id: ConnectorID, from policy: AccessPolicy) -> Grant {
        var grant = policy.grant(for: id)
        grant.access = access(for: id)
        return grant
    }

    // MARK: What each row says

    /// What it is for and, when anything leaves this device, what goes and to whom.
    public static func line(for id: ConnectorID, policy: AccessPolicy = AccessPolicy(), brains: [BrainKind] = []) -> String {
        guard let sees = PrivacyLines.brainsWouldSee(id, policy: policy, brains: brains) else { return use(of: id) }
        return use(of: id) + " " + sees
    }

    private static func use(of id: ConnectorID) -> String {
        switch id {
        case .calendar: "Who is where, and what clashes."
        case .reminders: "To-dos, chores and bills. They stay in Reminders."
        case .photos: "Clearing out old ones, and finding one."
        case .health: "What you ate, from apps that log food there."
        case .healthSteps: "Today's steps."
        case .healthStanding: "The hours you stood, from an Apple Watch."
        case .healthActivity: "Workouts and exercise minutes, for a health plan."
        case .healthWeight: "Your weight as a trend, for a health plan."
        case .weather: "The week ahead. Apple gets your area to about a kilometre."
        case .travel: "When to leave. Apple Maps gets the start and end of each journey."
        case .daysOut: "Somewhere to go. Apple Maps gets your area to about a kilometre, the places, and the day and time you'd arrive. Never who is going."
        case .capture: "Dates in a letter, a photo or a message you share. Read on this device."
        default: ConnectorManifest.manifest(for: id).reads
        }
    }

    /// The name on its row. A kind inside Apple Health's row needn't say Apple Health again.
    public static func name(of id: ConnectorID) -> String {
        let name = ConnectorManifest.manifest(for: id).name
        guard healthKinds.contains(id), let kind = name.components(separatedBy: ": ").last else { return name }
        return SearchShield.capitalisedFirst(kind)
    }
}

/// How a run went, for its one page at the end. Sources only, never anything read from them.
public struct ConnectionOutcome: Sendable, Equatable {
    public private(set) var on: [ConnectorID] = []
    /// iOS said no.
    public private(set) var refused: [ConnectorID] = []
    /// Why another isn't on, in words for the screen.
    public private(set) var problems: [String] = []
    /// Something that looks near home is on, and nobody has said where home is.
    public var needsHome = false

    public init() {}

    public mutating func add(_ id: ConnectorID, isOn: Bool, problem: String? = nil) {
        if isOn { on.append(id) } else if let problem { if !problems.contains(problem) { problems.append(problem) } } else { refused.append(id) }
    }

    /// "On: Calendars, Reminders and Steps."
    public var onLine: String? { on.isEmpty ? nil : "On: \(Self.names(on))." }

    /// "Not on: Photos, because this iPhone said no."
    public func refusedLine(device: String) -> String? {
        refused.isEmpty ? nil : "Not on: \(Self.names(refused)), because this \(device) said no."
    }

    private static func names(_ ids: [ConnectorID]) -> String { VisitWords.list(ids.map { ConnectionRun.name(of: $0) }) }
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
