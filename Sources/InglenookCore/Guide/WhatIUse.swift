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
        /// What matters most, on a first run.
        case matters
        /// One list of what Inglenook may use, to tick and switch on together (`ConnectionRun`).
        case connect
        case done
    }

    // Kept as names, so one from a newer version is still there when that version is back.
    private var names: [String]?
    private var ticked: [String]
    /// The sources this person has been shown and has answered about, whatever they said. Kept, so none is asked about
    /// again by opening the set-up later or going back.
    private var asked: [String]
    /// The list hasn't been shown yet, so it comes next whatever was chosen.
    private var owesList: Bool
    /// What matters most hasn't been asked yet, so it comes before the list.
    private var owesMatters = false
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
        owesList = false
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

    enum CodingKeys: String, CodingKey { case names = "chosen", ticked, asked, owesList, owesMatters, offered, supported, settled, stage }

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
        owesList = (try? c.decodeIfPresent(Bool.self, forKey: .owesList)) ?? false
        owesMatters = (try? c.decodeIfPresent(Bool.self, forKey: .owesMatters)) ?? false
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

    /// How much is in use, on Settings' row. The same words whether nothing was ever chosen or every one is ticked.
    public static func inUse(_ chosen: Set<HelpArea>?) -> String {
        guard let chosen, chosen.count < HelpArea.allCases.count else { return "Everything" }
        return "\(chosen.count) of \(HelpArea.allCases.count)"
    }

    /// Under the question. With nothing ticked yet everything shows, so it says so, and nothing is ticked for you.
    public static func choosingDetail(chosen: Set<HelpArea>?) -> String {
        chosen == nil ? "Everything shows until you choose. Then Home shows only what you tick, and the rest is out of sight, not gone."
            : "Home shows only that. The rest is out of sight, not gone."
    }

    // MARK: The short set-up

    /// It was left with something still to choose or say yes to, so home offers to carry on.
    public func isPartWay(_ policy: AccessPolicy) -> Bool {
        switch stage {
        case nil: false
        case .choosing: true
        case .asking: page(policy) != .done
        }
    }

    public var ticks: Set<HelpArea> { Self.areas(ticked) }

    /// The page it is on. The list comes once, on a first run, and later only for something chosen that needs a source
    /// nobody has answered about.
    public func page(_ policy: AccessPolicy) -> Page {
        guard stage == .asking else { return .choose }
        if owesMatters { return .matters }
        return toList(policy).isEmpty ? .done : .connect
    }

    /// What is on the list: the first time, every source that is off, and after that only what is needed. One answered
    /// about already isn't on it.
    public func toList(_ policy: AccessPolicy) -> [ConnectorID] {
        guard owesList else { return toAsk(policy) }
        return ConnectionRun.offered.filter { !asked.contains($0.rawValue) && policy.grant(for: $0).access == .off }
    }

    /// What the things chosen need that is off and hasn't been answered about.
    public func toAsk(_ policy: AccessPolicy) -> [ConnectorID] {
        needed(policy).filter { !asked.contains($0.rawValue) }
    }

    /// What the things chosen need that was left off, to say so in a line and never ask.
    public func leftOff(_ policy: AccessPolicy) -> [ConnectorID] {
        needed(policy).filter { asked.contains($0.rawValue) }
    }

    private func needed(_ policy: AccessPolicy) -> [ConnectorID] {
        let chosen = self.chosen ?? []
        var ids: [ConnectorID] = []
        for id in HelpArea.allCases.filter({ chosen.contains($0) }).flatMap(\.needs) where !ids.contains(id) { ids.append(id) }
        return ids.filter { policy.grant(for: $0).access == .off }
    }

    /// Opens it where it was left, or at the start with what is chosen now ticked.
    /// - Parameter answered: sources answered about somewhere else, such as on their own tab.
    public mutating func begin(answered: [ConnectorID] = []) {
        answered.forEach { self.answered($0) }
        guard stage == nil else { return }
        stage = .choosing
        ticked = names ?? []
    }

    public mutating func tick(_ area: HelpArea, _ on: Bool) {
        ticked.removeAll { $0 == area.rawValue }
        if on { ticked.append(area.rawValue) }
    }

    /// Goes on from the choices. They count from here, whatever becomes of the questions after them.
    /// - Parameter asksWhatMatters: on a first run, what matters most comes next.
    public mutating func confirm(asksWhatMatters: Bool = false) {
        guard !ticks.isEmpty else { return }
        owesMatters = asksWhatMatters
        if names == nil { owesList = true }
        let newer = (names ?? []).filter { HelpArea(rawValue: $0) == nil }
        names = Self.names(ticks) + newer.filter { !ticked.contains($0) }
        ticked = []
        settled = true
        stage = .asking
    }

    /// What matters most has been picked, or passed by.
    public mutating func passWhatMatters() { owesMatters = false }

    /// Back to the choices from the list. What was answered stays answered.
    public mutating func goBack() {
        stage = .choosing
        ticked = names ?? []
    }

    /// Yes or no to a source: either way it isn't asked again.
    public mutating func answered(_ id: ConnectorID) {
        if !asked.contains(id.rawValue) { asked.append(id.rawValue) }
    }

    /// The list has been gone past, so everything on it has its answer: ticked, or left.
    public mutating func answered(list: [ConnectorID]) {
        list.forEach { answered($0) }
        owesList = false
    }

    public mutating func finish() {
        stage = nil
        ticked = []
        owesList = false
        owesMatters = false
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

    /// Goes straight to the list, for something added by asking for it that needs a source nobody has answered about.
    public mutating func askWhatIsNeeded(_ policy: AccessPolicy) {
        guard names != nil, !toAsk(policy).isEmpty else { return }
        stage = .asking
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

    /// What Settings, Privacy, What Inglenook knows says of it. Empty while nothing is kept.
    public var listings: [String] {
        var lines: [String] = []
        if let chosen { lines.append(chosen.isEmpty ? "You chose nothing" : "You chose: \(HelpArea.list(chosen))") }
        if !offered.isEmpty { lines.append("Offered once: \(HelpArea.list(Self.areas(offered)))") }
        let buttons = HelpArea.allCases.filter { supported.contains($0.rawValue) }.flatMap(\.supports)
        if !buttons.isEmpty { lines.append("Switched on or offered with them: \(ExtraSupportFeature.list(buttons))") }
        let sources = asked.compactMap { ConnectorID(rawValue: $0) }.map { ConnectorManifest.manifest(for: $0).name }
        if !sources.isEmpty { lines.append("Asked about, and not asked again: \(sources.joined(separator: ", "))") }
        if stage != nil { lines.append("Set-up left part-way") }
        return lines
    }
}

extension Vault {
    /// Opens the set-up, knowing what was answered on a source's own tab or in Settings.
    public mutating func beginWhatIUse() {
        whatIUse.begin(answered: ConnectionRun.offered.filter { id in
            OnboardingStep.question(for: id).map { app.hasAnswered($0) } ?? false
        })
    }

    /// The list of what Inglenook may use has been gone past. A source left off was left by choice, so its tab says so and
    /// doesn't ask. One iOS said no to wasn't, so its tab still offers it.
    /// - Parameter list: what was on it.
    public mutating func passConnections(_ list: [ConnectorID], refused: [ConnectorID] = []) {
        whatIUse.answered(list: list)
        for id in list where !refused.contains(id) {
            if let question = OnboardingStep.question(for: id) { app.markAnswered(question) }
        }
    }
}
