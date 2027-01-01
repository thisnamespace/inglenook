import Foundation

// What goes on with a choice (Michael's decision, 30 Dec 2026). Choosing "Looking after myself" switches on Sit with me
// and Rough day, and choosing "Remembering things" switches on Break this down. The screen says so beside the choice,
// first. They are buttons of Inglenook's own: none is a source or a brain, so nothing may be read or sent because of it,
// and one that could use a reminder list or a brain asks for it as it does whoever switched it on.
//
// Only choosing does it. Someone who had chosen one already is offered its buttons once instead, and leaving one out
// switches nothing off.

extension ExtraSupportFeature {
    /// Its name in the middle of a sentence.
    public var shortTitle: String {
        switch self {
        case .roughDay: "Rough day"
        case .breakDown: "Break this down"
        case .keepAsking, .ladder, .routines, .nowView, .sitWithMe, .learning: title
        }
    }

    /// "Sit with me and Rough day".
    public static func list(_ features: [ExtraSupportFeature]) -> String {
        let words = features.map(\.shortTitle)
        return words.count < 2 ? words.joined() : words.dropLast().joined(separator: ", ") + " and " + (words.last ?? "")
    }
}

extension Vault {
    /// What choosing this would switch on. Nothing for one chosen already, or when they are on.
    public func supports(switchedOnByChoosing area: HelpArea) -> [ExtraSupportFeature] {
        if let chosen = whatIUse.chosen, chosen.contains(area) { return [] }
        return area.supports.filter { !extraSupport.has($0) }
    }

    /// Under a choice, before it is made: what it switches on, or what stays on when it is left out. Nil for neither.
    public func supportLine(for area: HelpArea, isTicked: Bool) -> String? {
        let new = supports(switchedOnByChoosing: area)
        if !new.isEmpty { return "Choosing this switches on \(ExtraSupportFeature.list(new))." }
        let on = area.supports.filter { extraSupport.has($0) }
        guard !isTicked, !on.isEmpty, let chosen = whatIUse.chosen, chosen.contains(area) else { return nil }
        return "\(ExtraSupportFeature.list(on)) \(on.count == 1 ? "stays" : "stay") on. What Home shows, under your face on Home, switches \(on.count == 1 ? "it" : "them") off."
    }

    /// The ticks count from here, and what goes with those newly chosen goes on.
    public mutating func confirmWhatIUse(asksWhatMatters: Bool = false) {
        let before = whatIUse.chosen ?? []
        let new = HelpArea.allCases.filter { whatIUse.ticks.contains($0) && !before.contains($0) }
        let buttons = new.flatMap { supports(switchedOnByChoosing: $0) }
        whatIUse.confirm(asksWhatMatters: asksWhatMatters)
        switchOn(buttons)
        whatIUse.settleSupports(new)
    }

    /// Puts these on Home, for someone who asked for them. Returns what went on with them.
    @discardableResult
    public mutating func addToWhatIUse(_ areas: [HelpArea]) -> [ExtraSupportFeature] {
        // With nothing chosen yet everything is on show, so there is nothing to add.
        guard whatIUse.chosen != nil else { return [] }
        let hidden = areas.filter { !whatIUse.uses($0) }
        let new = hidden.flatMap { supports(switchedOnByChoosing: $0) }
        hidden.forEach { whatIUse.add($0) }
        switchOn(new)
        whatIUse.settleSupports(hidden)
        return new
    }

    /// The buttons that go with something chosen before choosing it switched them on, for home to offer once.
    public var supportsToOffer: [ExtraSupportFeature] {
        guard whatIUse.stage == nil, let chosen = whatIUse.chosen else { return [] }
        return HelpArea.allCases.filter { chosen.contains($0) && !whatIUse.hasSettledSupports($0) }
            .flatMap(\.supports).filter { !extraSupport.has($0) }
    }

    /// The one answer to that offer. Either way it isn't made again.
    public mutating func answerSupportOffer(yes: Bool) {
        if yes { switchOn(supportsToOffer) }
        whatIUse.settleSupports(HelpArea.allCases.filter { whatIUse.chosen?.contains($0) == true })
    }

    private mutating func switchOn(_ features: [ExtraSupportFeature]) {
        guard !features.isEmpty else { return }
        extraSupport.asked = true
        extraSupport.features.formUnion(features)
    }
}
