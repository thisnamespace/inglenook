import Foundation

// Which one thing on screen says how a conversation out loud stands, and stops it (Michael, 30 Dec 2026:
// "the bar at the bottom should just do what I need. Only on pages without the bottom bar should have" the
// floating tile). Plain rules, so that two of them can't show at once again.

/// The one control for a window, or for one sheet of it.
public enum TalkControl: Sendable, Equatable {
    /// The bar at the foot of home, To do and the Board, or the conversation's own box.
    case own
    /// The bar a sheet with neither of those shows at its foot.
    case sheetBar
    /// The floating tile, on a screen with neither: Settings, or a page opened from another.
    case tile
}

/// What one window has on screen: the sheets that are up, and each bar or box with a control of its own.
/// Each says when it comes and goes, by itself: as one screen takes another's place, the new one can come
/// before the old one says it has gone.
public struct TalkLayers: Sendable, Equatable {
    /// The sheets that are up, the one in front last.
    public private(set) var sheets: [UUID] = []
    /// Each bar or box on screen, with the sheet it is in. Nil for the screens under the sheets.
    private var own: [UUID: UUID?] = [:]

    public init() {}

    public mutating func sheetCame(_ id: UUID) {
        if !sheets.contains(id) { sheets.append(id) }
    }

    /// The bars that were in it go with it, whether or not they say so.
    public mutating func sheetWent(_ id: UUID) {
        sheets.removeAll { $0 == id }
        own = own.filter { $0.value != id }
    }

    public mutating func ownCame(_ id: UUID, in sheet: UUID?) { own.updateValue(sheet, forKey: id) }

    public mutating func ownWent(_ id: UUID) { own.removeValue(forKey: id) }

    /// The control for one layer: a sheet, or with nil the screens under them all.
    public func control(in sheet: UUID?) -> TalkControl {
        if own.values.contains(where: { $0 == sheet }) { return .own }
        return sheet == nil ? .tile : .sheetBar
    }

    /// The control that is in reach: the front sheet's, or the screen's.
    public var inFront: TalkControl { control(in: sheets.last) }
}

/// How a conversation out loud, or an answer being read, stands: the words on whichever control shows.
public enum TalkStanding: Sendable, Equatable, CaseIterable {
    case idle, listening, thinking, speaking
    /// Something said over the answer is kept, and goes when it has finished.
    case gotThat

    /// - Parameters:
    ///   - isOn: a conversation out loud is going. An answer can be read out with none.
    ///   - answering: what was said is being answered.
    public static func of(isOn: Bool, answering: Bool, speaking: Bool, hasQueued: Bool) -> TalkStanding {
        if isOn, hasQueued { return .gotThat }
        if speaking { return .speaking }
        guard isOn else { return .idle }
        return answering ? .thinking : .listening
    }

    public var words: String {
        switch self {
        case .idle: "Talk"
        case .listening: "Listening"
        case .thinking: "Thinking"
        case .speaking: "Speaking"
        case .gotThat: "Got that"
        }
    }
}

/// What a tap on the bar does.
public enum TalkTap: Sendable, Equatable {
    /// Starts listening.
    case begin
    /// Quiet at once, and the conversation goes on: it listens.
    case interrupt
    /// Ends the conversation.
    case end
    /// Stops an answer being read out with no conversation going.
    case hush

    public static func on(isOn: Bool, answering: Bool, speaking: Bool) -> TalkTap {
        guard isOn else { return speaking ? .hush : .begin }
        return answering ? .interrupt : .end
    }
}
