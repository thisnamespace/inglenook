import Foundation

// How often the home is asked things. It takes 120 messages a minute from one phone and then answers `slow_down`
// (agreed with the home's side, 30 Dec 2026). Plain logic: the app keeps one of each of these and does the waiting.

/// Every message to the home in the last minute, so the total stays well under what it takes.
public struct HomePace: Sendable {
    /// What the home takes in a minute from one phone.
    public static let homeTakes = 120
    static let window: TimeInterval = 60

    private var times: [Date] = []

    public init() {}

    /// The most in a minute before one of this kind is held. What goes by itself leaves room for what a person asks
    /// for, and that leaves room for a lock, a garage door or the alarm.
    static func most(_ kind: HomeLinkKind) -> Int {
        switch kind {
        case .fridge, .changes, .steps, .spoken, .logos: 40
        case .things, .control, .automations, .charts, .visitors, .abilities, .run, .pin: 60
        case .ready, .secure, .link, .leave: 90
        }
    }

    /// True for what may go a little later. A change someone asked for never goes long after they asked.
    public static func mayWait(_ kind: HomeLinkKind) -> Bool {
        switch kind {
        case .fridge, .changes, .steps, .spoken, .logos: true
        case .things, .control, .automations, .charts, .visitors, .abilities, .run, .pin, .ready, .secure, .link, .leave: false
        }
    }

    public mutating func sent(at now: Date) {
        times = recent(now) + [now]
    }

    /// Seconds until there is room for one of this kind. 0 when it may go now.
    public func wait(for kind: HomeLinkKind, now: Date) -> TimeInterval {
        let lately = recent(now), most = Self.most(kind)
        guard lately.count >= most else { return 0 }
        return max(0, Self.window - now.timeIntervalSince(lately[lately.count - most]))
    }

    private func recent(_ now: Date) -> [Date] {
        times.filter { (0..<Self.window).contains(now.timeIntervalSince($0)) }
    }
}

/// A figure being changed for each thing: a brightness, a volume, how far open, or a temperature. It goes at most twice
/// a second, one at a time, and the last one asked for always goes. Those in between are passed over.
public struct HomeFigures: Sendable {
    public static let apart: TimeInterval = 0.5

    public enum Next: Sendable, Equatable {
        case send(HomeAct)
        case wait(TimeInterval)
        case nothing
    }

    private var waiting: [String: HomeAct] = [:]
    private var out: [String: HomeAct] = [:]
    private var lastSent: [String: Date] = [:]

    public init() {}

    /// The figure asked for and not yet answered. Shown as asked for, never as how the thing is.
    public func wanted(_ thing: String) -> HomeAct? { waiting[thing] ?? out[thing] }

    /// Takes the place of any figure for this thing that hasn't gone yet.
    public mutating func ask(_ act: HomeAct, of thing: String) {
        guard act.figure != nil else { return }
        waiting[thing] = act
    }

    /// What to do for this thing now, asked once the last one has been answered.
    /// - Parameter room: seconds until the home has room for another change (`HomePace`).
    public mutating func next(for thing: String, room: TimeInterval, now: Date) -> Next {
        guard let act = waiting[thing] else {
            out[thing] = nil
            return .nothing
        }
        let since = lastSent[thing].map { now.timeIntervalSince($0) } ?? Self.apart
        let wait = max(room, since >= 0 ? Self.apart - since : 0)
        guard wait <= 0 else { return .wait(wait) }
        waiting[thing] = nil
        out[thing] = act
        lastSent[thing] = now
        return .send(act)
    }

    /// Inglenook locked: nothing more goes.
    public mutating func clear() { self = HomeFigures() }
}
