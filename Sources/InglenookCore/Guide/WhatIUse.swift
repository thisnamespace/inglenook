import Foundation

/// What this person has a hand with, and how far they got in saying so. On this device only, as home's arrangement is.
/// Nothing is deleted or switched off by leaving something out: it is only out of sight, and asking for it still works.
///
/// Until someone chooses, everything shows, so a vault from before this is as it was.
public struct WhatIUse: Codable, Sendable, Equatable {
    /// How far the short set-up got, for one left part-way.
    public enum Stage: String, Codable, Sendable { case choosing, asking }

    public enum Page: Sendable, Equatable {
        case choose
        /// One thing to read, and why.
        case ask(ConnectorID)
        case done
    }

    // Kept as names, so one from a newer version is still there when that version is back.
    private var names: [String]?
    private var ticked: [String]
    private var asked: [String]
    private var offered: [String]
    /// Those whose buttons have been switched on or offered (`AreaSupports.swift`).
    private var supported: [String]
    /// The one offer to someone who had Inglenook already has been answered.
    public private(set) var settled: Bool
    public private(set) var stage: Stage?

    public static let everything = WhatIUse()

    public init() {
        names = nil
        ticked = []
        asked = []
        offered = []
        supported = []
        settled = false
        stage = nil
    }

    /// Chosen already, with nothing left to ask.
    public init(_ areas: Set<HelpArea>) {
        self.init()
        names = Self.names(areas)
        settled = true
        settleSupports(Array(areas))
    }

    enum CodingKeys: String, CodingKey { case names = "chosen", ticked, asked, offered, supported, settled, stage }

    /// A piece that can't be read is as it starts, and the rest is kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> [String]? { (try? c.decodeIfPresent([String].self, forKey: key)) ?? nil }
        self.init()
        names = read(.names)
        ticked = read(.ticked) ?? []
        asked = read(.asked) ?? []
        offered = read(.offered) ?? []
        supported = read(.supported) ?? []
        settled = (try? c.decodeIfPresent(Bool.self, forKey: .settled)) ?? false
        stage = (try? c.decodeIfPresent(Stage.self, forKey: .stage)) ?? nil
    }

    private static func names(_ areas: Set<HelpArea>) -> [String] { HelpArea.allCases.filter { areas.contains($0) }.map(\.rawValue) }
    private static func areas(_ names: [String]) -> Set<HelpArea> { Set(names.compactMap(HelpArea.init(rawValue:))) }

    // MARK: Reading

    /// Nil until something has been chosen, when everything shows.
    public var chosen: Set<HelpArea>? { names.map(Self.areas) }

    public func uses(_ area: HelpArea) -> Bool { chosen?.contains(area) ?? true }

    /// Whether something for these shows. Something for nothing in particular always does.
    public func uses(anyOf areas: Set<HelpArea>) -> Bool {
        guard let chosen, !areas.isEmpty else { return true }
        return !chosen.isDisjoint(with: areas)
    }

    /// What is out of sight.
    public var putAway: [HelpArea] { HelpArea.allCases.filter { !uses($0) } }

    /// Whether home offers the choice to someone who had Inglenook already: once, until it is answered.
    public var isOffered: Bool { names == nil && !settled && stage == nil }

    // MARK: The short set-up

    /// It was left with something still to choose or say yes to, so home offers to carry on.
    public func isPartWay(_ policy: AccessPolicy) -> Bool {
        switch stage {
        case nil: false
        case .choosing: true
        case .asking: nextToAsk(policy) != nil
        }
    }

    public var ticks: Set<HelpArea> { Self.areas(ticked) }

    /// The page it is on. One that needs nothing read goes straight to the end.
    public func page(_ policy: AccessPolicy) -> Page {
        guard stage == .asking else { return .choose }
        return nextToAsk(policy).map { .ask($0) } ?? .done
    }

    /// The next source to ask about: needed by something chosen, off, and not asked about yet.
    public func nextToAsk(_ policy: AccessPolicy) -> ConnectorID? {
        toAsk(policy).first
    }

    /// Everything still to ask about, for "1 of 2".
    public func toAsk(_ policy: AccessPolicy) -> [ConnectorID] {
        let chosen = self.chosen ?? []
        var ids: [ConnectorID] = []
        for id in HelpArea.allCases.filter({ chosen.contains($0) }).flatMap(\.needs) where !ids.contains(id) { ids.append(id) }
        return ids.filter { !asked.contains($0.rawValue) && policy.grant(for: $0).access == .off }
    }

    /// Opens it where it was left, or at the start with what is chosen now ticked.
    public mutating func begin() {
        guard stage == nil else { return }
        stage = .choosing
        ticked = names ?? []
        asked = []
    }

    public mutating func tick(_ area: HelpArea, _ on: Bool) {
        ticked.removeAll { $0 == area.rawValue }
        if on { ticked.append(area.rawValue) }
    }

    /// Goes on from the choices. They count from here, whatever becomes of the questions after them.
    public mutating func confirm() {
        guard !ticks.isEmpty else { return }
        let newer = (names ?? []).filter { HelpArea(rawValue: $0) == nil }
        names = Self.names(ticks) + newer.filter { !ticked.contains($0) }
        ticked = []
        settled = true
        stage = .asking
    }

    /// Back to the choices from a question.
    public mutating func goBack() {
        stage = .choosing
        ticked = names ?? []
        asked = []
    }

    /// Yes or Not now to a source: either way it isn't asked again.
    public mutating func answered(_ id: ConnectorID) {
        if !asked.contains(id.rawValue) { asked.append(id.rawValue) }
    }

    public mutating func finish() {
        stage = nil
        ticked = []
        asked = []
        settled = true
    }

    /// Skip: whatever was chosen before stands, or everything if nothing was.
    public mutating func skip() { finish() }

    /// Closed part-way. The first time, it is kept to carry on with. Changing it later, what was chosen before stands.
    public mutating func leave() {
        if stage == .choosing, names != nil { finish() }
    }

    /// Everything on show again.
    public mutating func showEverything() {
        names = nil
        finish()
    }

    // MARK: One at a time

    public mutating func add(_ area: HelpArea) {
        guard let names, !uses(area) else { return }
        self.names = names + [area.rawValue]
    }

    /// Leaves one out. With nothing chosen yet, everything else is what is left.
    public mutating func remove(_ area: HelpArea) {
        let left = (chosen ?? Set(HelpArea.allCases)).subtracting([area])
        let newer = (names ?? []).filter { HelpArea(rawValue: $0) == nil }
        names = Self.names(left) + newer
        settled = true
    }

    /// Goes straight to the questions, for something added by asking for it.
    public mutating func askWhatIsNeeded() {
        guard names != nil else { return }
        stage = .asking
        asked = []
    }

    /// True the first time something out of sight is asked about, and never again for that one.
    public mutating func offers(_ area: HelpArea) -> Bool {
        guard names != nil, !uses(area), !offered.contains(area.rawValue) else { return false }
        offered.append(area.rawValue)
        return true
    }

    public func hasSettledSupports(_ area: HelpArea) -> Bool { area.supports.isEmpty || supported.contains(area.rawValue) }

    /// The buttons that go with these are on, or were offered, so they aren't offered again.
    mutating func settleSupports(_ areas: [HelpArea]) {
        for area in HelpArea.allCases where areas.contains(area) && !hasSettledSupports(area) { supported.append(area.rawValue) }
    }

    /// What Settings, What Inglenook knows says of it. Empty while nothing is kept.
    public var listings: [String] {
        var lines: [String] = []
        if let chosen { lines.append(chosen.isEmpty ? "You chose nothing" : "You chose: \(HelpArea.list(chosen))") }
        if !offered.isEmpty { lines.append("Offered once: \(HelpArea.list(Self.areas(offered)))") }
        let buttons = HelpArea.allCases.filter { supported.contains($0.rawValue) }.flatMap(\.supports)
        if !buttons.isEmpty { lines.append("Switched on or offered with them: \(ExtraSupportFeature.list(buttons))") }
        if stage != nil { lines.append("Set-up left part-way") }
        return lines
    }
}

extension HelpArea {
    /// Why the short set-up asks for a source, in a plain line.
    public static func why(_ id: ConnectorID) -> String {
        switch id {
        case .calendar: "So Home can show who is where, and tell you when two things clash."
        case .reminders: "So your to-dos and bills show here. They stay in Reminders."
        case .daysOut: "So Inglenook can look for places near you."
        default: ConnectorManifest.manifest(for: id).reads
        }
    }

    /// The question itself.
    public static func question(_ id: ConnectorID) -> String {
        switch id {
        case .calendar: "May Inglenook look at your calendars?"
        case .reminders: "May Inglenook look at your reminders?"
        case .daysOut: "May Inglenook ask Apple Maps?"
        default: "May Inglenook use \(ConnectorManifest.manifest(for: id).name)?"
        }
    }

    /// What goes where, said before the choice.
    public static func whatGoes(_ id: ConnectorID, policy: AccessPolicy, brains: [BrainKind]) -> String {
        switch id {
        case .calendar, .reminders: PrivacyLines.readLine(for: id, policy: policy, brains: brains)
        case .daysOut: "Apple gets your area to about a kilometre, a kind of place such as \u{201C}castle\u{201D}, the places it works out a journey to, and the day and time you'd arrive. Never who is going. Each look is in the Sent log."
        default: ConnectorManifest.manifest(for: id).reads
        }
    }
}
