import Foundation

// Steps together (Michael's decision, 30 Dec 2026): today's steps against their own goal, for each adult in the
// family who chooses to share theirs. Steps and the goal, and if they say so on how many days this week they
// reached it. Never a weight, a workout, exercise minutes or a health plan.
//
// The figures never go through iCloud: Apple doesn't let health information be kept there, and `FamilyShareGate`
// refuses it. They go sealed for one phone, only by way of the family's linked home, which can't open them
// (`HomeStepsCarrier`), and never from phone to phone. What is received is kept for that day and deleted at midnight.
//
// There is no ranking, no winner and no streak. People are in the family's own order, and someone who hasn't
// shared simply isn't there: nothing says so, to anyone.

/// What one adult's phone tells another. There is no field for anything else.
public struct SharedSteps: Codable, Sendable, Hashable {
    static let stepsRange = 1...200_000

    public var steps: Int
    /// Their own goal for a day. Nil when they haven't set one.
    public var goal: Int?
    /// On how many days this week they reached it, worked out on their phone. Nil unless they share it.
    public var daysReached: Int?
    /// When their phone read Apple Health, in whole seconds.
    public var readAt: Date

    init(steps: Int, goal: Int?, daysReached: Int?, readAt: Date) {
        self.steps = steps
        self.goal = goal
        self.daysReached = daysReached
        self.readAt = AimBook.whole(readAt)
    }

    /// From what Health answered on this phone. Nil with no steps to show today, which isn't the same as none done.
    public init?(_ figures: MovementFigures, goal: Int?, now: Date, calendar: Calendar) {
        guard let steps = figures.on(now, calendar: calendar)?.steps else { return nil }
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        let reached = goal.map { goal in
            figures.days.filter { day in week?.contains(day.day) == true && day.day <= now && (day.steps ?? 0) >= goal }.count
        }
        self.init(steps: min(steps, Self.stepsRange.upperBound), goal: goal, daysReached: reached, readAt: now)
    }

    /// Whether it is one an honest phone would send now.
    func isSound(now: Date) -> Bool {
        if let goal, !MovementSettings.goalRange.contains(goal) { return false }
        if let daysReached, !(0...7).contains(daysReached) { return false }
        return Self.stepsRange.contains(steps) && readAt <= now.addingTimeInterval(StepsTogether.clockSlack) && readAt > now.addingTimeInterval(-StepsTogether.furthestAhead)
    }
}

/// Another adult's figure, for the rest of the day it came.
public struct HeardSteps: Codable, Sendable, Hashable {
    public var member: UUID
    /// Which of their phones said it, so that phone can take it back.
    var device: UUID
    public var steps: SharedSteps
    /// Midnight.
    var until: Date
}

/// What this phone shares, with whom, and what it has heard. In the vault on this device only: never in a copy, an
/// own-device section, iCloud or outside the lock. Off on a fresh install.
public struct StepsTogether: Codable, Sendable, Equatable {
    /// How far apart two phones' clocks may be.
    static let clockSlack: TimeInterval = 10 * 60
    /// The furthest ahead midnight can be, with the clocks going back and a phone abroad.
    static let furthestAhead: TimeInterval = 26 * 60 * 60

    /// Shows what the others share, and asks the home for it.
    public private(set) var receives: Bool
    /// The adults this phone shares its own with, by member.
    public private(set) var sharingWith: Set<UUID>
    /// Of those, the ones who are told the week's days as well.
    public private(set) var sharingDaysWith: Set<UUID>
    public private(set) var heard: [HeardSteps]
    /// The devices told a figure, until the midnight it goes, so a stop can tell each of them to delete it.
    private(set) var told: [UUID: Date]
    /// Goes up with every envelope and never down, so an old one is never taken for a new one.
    private(set) var counter: UInt64
    /// The highest taken in from each device.
    private(set) var highest: [UUID: UInt64]

    public init() {
        receives = false
        sharingWith = []
        sharingDaysWith = []
        heard = []
        told = [:]
        counter = 0
        highest = [:]
    }

    public static let off = StepsTogether()

    enum CodingKeys: String, CodingKey { case receives, sharingWith, sharingDaysWith, heard, told, counter, highest }

    /// Each part on its own: one that can't be read starts again, and nothing is switched on by it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        receives = (try? c.decodeIfPresent(Bool.self, forKey: .receives)) ?? false
        sharingWith = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .sharingWith)) ?? []
        sharingDaysWith = (try? c.decodeIfPresent(Set<UUID>.self, forKey: .sharingDaysWith)) ?? []
        heard = ((try? c.decodeIfPresent([Lenient<HeardSteps>].self, forKey: .heard)) ?? []).compactMap(\.value)
        told = (try? c.decodeIfPresent([UUID: Date].self, forKey: .told)) ?? [:]
        counter = (try? c.decodeIfPresent(UInt64.self, forKey: .counter)) ?? 0
        highest = (try? c.decodeIfPresent([UUID: UInt64].self, forKey: .highest)) ?? [:]
    }

    // MARK: Choosing

    /// "Share my steps with Robin". Only ever with another adult in the family.
    @discardableResult
    public mutating func share(with member: UUID, _ on: Bool, in replica: FamilyReplica) -> FamilyRuleDecision {
        guard on else {
            sharingWith.remove(member)
            sharingDaysWith.remove(member)
            return .allowed
        }
        let decision = Self.mayShare(with: member, in: replica)
        if decision == .allowed { sharingWith.insert(member) }
        return decision
    }

    static func mayShare(with member: UUID, in replica: FamilyReplica) -> FamilyRuleDecision {
        guard let person = replica.members.first(where: { $0.id == member }) else { return .refused("They're not in the family.") }
        guard person.role == .adult else { return .refused("Steps are shared between adults only, never with a child or about one.") }
        return person.id == replica.memberID ? .refused("That's you.") : .allowed
    }

    public mutating func shareDays(with member: UUID, _ on: Bool) {
        if on, sharingWith.contains(member) { sharingDaysWith.insert(member) } else { sharingDaysWith.remove(member) }
    }

    /// Off forgets what was heard.
    public mutating func setReceives(_ on: Bool) {
        receives = on
        if !on { heard = [] }
    }

    /// Clear, in What Inglenook knows. What comes next is shown as before.
    public mutating func clearHeard() { heard = [] }

    /// Whether there is anything to send, to take back or to ask for.
    public func isActive(now: Date) -> Bool { receives || !sharingWith.isEmpty || told.values.contains { $0 > now } }

    // MARK: Midnight

    /// The midnight this day ends at.
    static func midnight(after now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return AimBook.whole(calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400))
    }

    /// Deletes yesterday's figures, and anything about someone who has left. Called at each unlock and at midnight.
    /// - Parameter replica: the family on this phone, or nil once it has gone.
    public mutating func tidy(_ replica: FamilyReplica?, now: Date) {
        let peers = replica?.stepsPeers ?? [], members = Set(peers.map(\.member)), devices = Set(peers.map(\.device))
        heard = heard.filter { $0.until > now && members.contains($0.member) }
        told = told.filter { $0.value > now && devices.contains($0.key) }
        highest = highest.filter { devices.contains($0.key) }
        sharingWith.formIntersection(members)
        sharingDaysWith.formIntersection(sharingWith)
        if replica == nil { receives = false }
    }

    /// What may be shown now. Nothing from before midnight is, even where it hasn't been deleted yet.
    public func showing(now: Date) -> [HeardSteps] { receives ? heard.filter { $0.until > now } : [] }

    // MARK: Sending

    /// An envelope for each phone of each adult shared with, and for each phone told earlier today that is to delete
    /// it. Save this before any of them goes: the counter has moved on.
    /// - Parameter mine: this phone's own figure, read just now. Nil when there is none to share, such as with
    ///   health numbers put out of sight, and phones that hold one are then told to delete it.
    public mutating func seal(_ mine: SharedSteps?, for replica: FamilyReplica, now: Date, calendar: Calendar) throws -> [StepsLetter] {
        tidy(replica, now: now)
        let midnight = Self.midnight(after: now, calendar: calendar), day = MealDay.stamp(now, calendar: calendar)
        var letters: [StepsLetter] = []
        for peer in replica.stepsPeers {
            var message = StepsMessage(steps: nil)
            var until = midnight
            if let mine, sharingWith.contains(peer.member), calendar.isDate(mine.readAt, inSameDayAs: now) {
                message.steps = mine
                if !sharingDaysWith.contains(peer.member) { message.steps?.daysReached = nil }
            } else if let held = told[peer.device] {
                until = held
            } else {
                continue
            }
            counter = max(counter + 1, UInt64(max(0, now.timeIntervalSince1970)))
            let pair = try replica.stepsPair(with: peer)
            letters.append(StepsLetter(to: peer.device, envelope: try pair.seal(message, day: day, counter: counter, until: until)))
            told[peer.device] = until
        }
        return letters
    }

    // MARK: Taking in

    /// The names to ask the home for: each adult's phone to this one, today, and the day either side for a phone abroad.
    public func mailboxes(for replica: FamilyReplica, now: Date, calendar: Calendar) -> Set<String> {
        guard receives else { return [] }
        return Set(replica.stepsPeers.flatMap { peer -> [String] in
            guard let pair = try? replica.stepsPair(with: peer) else { return [] }
            return Self.days(around: now, calendar: calendar).map { pair.mailbox(toMe: true, day: $0) }
        })
    }

    static func days(around now: Date, calendar: Calendar) -> [String] {
        [0, -1, 1].compactMap { calendar.date(byAdding: .day, value: $0, to: now) }.map { MealDay.stamp($0, calendar: calendar) }
    }

    /// Takes in what arrived: only from an adult in the family, sealed by their own phone for this one, newer than the
    /// last from it, and before its midnight. Anything else is dropped. Returns whether anything changed.
    @discardableResult
    public mutating func take(_ envelopes: [StepsEnvelope], from replica: FamilyReplica, now: Date, calendar: Calendar) -> Bool {
        let before = self
        tidy(replica, now: now)
        guard receives else { return self != before }
        let days = Self.days(around: now, calendar: calendar)
        for peer in replica.stepsPeers {
            guard let pair = try? replica.stepsPair(with: peer) else { continue }
            let mine = Set(days.map { pair.mailbox(toMe: true, day: $0) })
            // Oldest first, so each is newer than the one before.
            for envelope in envelopes.filter({ mine.contains($0.mailbox) }).sorted(by: { $0.counter < $1.counter }) {
                guard envelope.counter > highest[peer.device] ?? 0, envelope.until > now, envelope.until <= now.addingTimeInterval(Self.furthestAhead),
                      let message = try? pair.open(envelope) else { continue }
                if let steps = message.steps, !steps.isSound(now: now) { continue }
                highest[peer.device] = envelope.counter
                heard.removeAll { $0.device == peer.device }
                guard let steps = message.steps else { continue }
                // Someone with two devices has one line, from whichever read Health last.
                if let other = heard.first(where: { $0.member == peer.member }), other.steps.readAt > steps.readAt { continue }
                heard.removeAll { $0.member == peer.member }
                heard.append(HeardSteps(member: peer.member, device: peer.device, steps: steps,
                                        until: min(envelope.until, Self.midnight(after: now, calendar: calendar))))
            }
        }
        return self != before
    }
}

// MARK: What the screens show

/// One adult's line: their steps today against their own goal.
public struct StepsRow: Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var steps: SharedSteps
    public var isYou: Bool

    /// How far along the bar is. Nil with no goal.
    public var fraction: Double? { steps.goal.map { min(1, Double(steps.steps) / Double(max($0, 1))) } }
    public var hasReached: Bool { MovementWords.reached(steps.steps, goal: steps.goal) }

    /// Yours first read from Health, the others as they were last heard, in the order of People and then by name.
    /// Never by steps. Someone who hasn't shared has no line.
    public static func rows(mine: SharedSteps?, together: StepsTogether, members: [FamilyMember], profiles: ProfileBook, now: Date) -> [StepsRow] {
        var rows: [StepsRow] = []
        if let mine, let me = profiles.ownerProfile { rows.append(StepsRow(id: me.id, name: me.name, steps: mine, isYou: true)) }
        for heard in together.showing(now: now) {
            guard let member = members.first(where: { $0.id == heard.member }), member.role == .adult else { continue }
            let profile = profiles.people.first { $0.memberID == member.id }
            rows.append(StepsRow(id: profile?.id ?? member.id, name: profile?.name ?? member.name, steps: heard.steps, isYou: false))
        }
        let order = Dictionary(profiles.people.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.sorted { (order[$0.id] ?? Int.max, $0.name, $0.id.uuidString) < (order[$1.id] ?? Int.max, $1.name, $1.id.uuidString) }
    }
}

/// The words for them. Each is about one person and their own goal: nothing puts two side by side.
public enum StepsWords {
    /// "6,200 of 8,000", or "6,200 steps" with no goal.
    public static func count(_ steps: SharedSteps) -> String {
        guard let goal = steps.goal else { return MovementWords.steps(steps.steps) }
        return "\(MovementWords.number(steps.steps)) of \(MovementWords.number(goal))"
    }

    /// Under it: "As of 14:10", since Health can't be read while a phone is locked, and the days this week. Never none.
    public static func under(_ row: StepsRow, calendar: Calendar) -> String? {
        var parts: [String] = []
        if !row.isYou {
            let time = calendar.dateComponents([.hour, .minute], from: row.steps.readAt)
            parts.append("As of \(MovementWords.time((time.hour ?? 0) * 60 + (time.minute ?? 0)))")
        }
        if let days = row.steps.daysReached, days > 0 { parts.append("Goal reached on \(days) \(days == 1 ? "day" : "days") this week") }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    public static let reached = "Goal reached"

    /// "Robin, 6,200 of 8,000", for What Inglenook knows.
    public static func listing(_ row: StepsRow, calendar: Calendar) -> String {
        [row.name, count(row.steps)].joined(separator: ", ")
    }
}

#if DEBUG
extension StepsTogether {
    /// An invented figure, for a UI test's seed (rule 7).
    public static func invented(_ steps: Int, goal: Int, days: Int, from member: UUID, now: Date, calendar: Calendar) -> StepsTogether {
        var together = StepsTogether()
        together.receives = true
        together.heard = [HeardSteps(member: member, device: UUID(), steps: SharedSteps(steps: steps, goal: goal, daysReached: days, readAt: now),
                                     until: midnight(after: now, calendar: calendar))]
        return together
    }
}
#endif
