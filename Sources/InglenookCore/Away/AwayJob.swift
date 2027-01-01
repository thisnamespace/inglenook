import Foundation

// Carrying on while you're away (Michael's decision, 30 Dec 2026).
//
// Something a person started that takes more than a few seconds goes on when they leave, as an iOS continued
// processing task, and what it found is on Home to review when they come back. Clean up's scan did this first
// (`KeptScanSeal`). This is the one way for the rest:
//
// - `AwayQueue` says what may run now, and how far it has all got.
// - As Inglenook locks, `AwayWork` in the app makes a key pair. The private half goes into the vault with the rest
//   of it, and each finished piece is sealed to the public half at once (`AwaySeal`, `AwayPiece`).
// - After Face ID the pieces are opened into the vault (`KeptAway`), for three days at most, and Home has one card.
//
// The vault's own key is never kept back. A job has only what it was given as it began. Nothing it found is added,
// changed or sent until the person has looked and tapped (rule 4). Plain code, tested on Linux.

/// What kind of thing goes on.
public enum AwayKind: String, Codable, Sendable, CaseIterable, Hashable {
    /// Clean up's look through the photos. Its place and its result are kept by `KeptPlace`.
    case photos
    /// Fix, Find pictures and Check prices in a collection.
    case collection
    /// Look up a book's details.
    case book
    case statement
    /// A letter, a picture or some words in Capture.
    case letter
    /// Photos of a cookery book's pages.
    case recipes
    /// Check prices, for the shopping list.
    case prices
    /// Think of something new, for Things to make.
    case craft
    /// Ask Claude for a new sticker.
    case sticker
    /// Ask Claude about a photo of the fridge, the cupboard or the freezer. The names it gives, never the picture.
    case fridge
    /// Ask Claude about a photo of a meal. The foods and amounts it gives, never the picture.
    case food
    /// Days out being looked for, or the prices of one. The places, never the weather or the calendar.
    case dayOut
    /// A web search for a better deal.
    case deal
    /// A question in the conversation. Never a private chat's.
    case question
}

/// One thing going on, or waiting for its turn.
public struct AwayJob: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let kind: AwayKind
    /// What it has to itself while it works: one brain is asked one thing at a time. Nil for plain code, which waits for
    /// nothing.
    public let lane: String?
    public private(set) var isWorking = false
    /// Steps finished, of how many.
    public private(set) var done = 0
    public private(set) var total = 1
    /// When the step it is on began.
    private var since: Date

    public init(id: UUID = UUID(), kind: AwayKind, lane: String? = nil, total: Int = 1, now: Date = Date()) {
        self.id = id
        self.kind = kind
        self.lane = lane
        self.total = max(total, 1)
        since = now
    }

    fileprivate mutating func start(_ now: Date) {
        isWorking = true
        since = now
    }

    fileprivate mutating func report(_ done: Int, of total: Int, _ now: Date) {
        let total = max(total, 1), done = min(max(done, 0), total)
        if done != self.done || total != self.total { since = now }
        self.done = done
        self.total = total
    }

    /// How much of it is done, from 0 to 1. The step it is on counts for a little more the longer it takes and never for
    /// all of itself: iOS stops a task whose progress stands still, and one answer can take minutes.
    func share(at now: Date) -> Double {
        guard isWorking else { return 0 }
        let waited = min(max(now.timeIntervalSince(since), 0) / 240, 1)
        return min((Double(done) + (done < total ? 0.9 * waited : 0)) / Double(total), 1)
    }
}

/// What is going on, in the order it was asked for. Two things for the same brain go one after the other.
public struct AwayQueue: Sendable, Equatable {
    public private(set) var jobs: [AwayJob] = []
    /// How many have finished since there was last nothing going on, so that the count never starts again part-way.
    public private(set) var finished = 0

    public init() {}

    public var isEmpty: Bool { jobs.isEmpty }
    public func contains(_ id: UUID) -> Bool { jobs.contains { $0.id == id } }
    public func isWorking(_ id: UUID) -> Bool { jobs.contains { $0.id == id && $0.isWorking } }

    /// Adds one at the end. Returns those that may begin now.
    public mutating func add(_ job: AwayJob, now: Date = Date()) -> [UUID] {
        guard !contains(job.id) else { return [] }
        if jobs.isEmpty { finished = 0 }
        jobs.append(job)
        return startReady(now)
    }

    public mutating func report(_ id: UUID, done: Int, of total: Int, now: Date = Date()) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].report(done, of: total, now)
    }

    /// It has finished, or was stopped. Returns those that may begin now.
    public mutating func end(_ id: UUID, now: Date = Date()) -> [UUID] {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return [] }
        jobs.remove(at: index)
        finished += 1
        return startReady(now)
    }

    private mutating func startReady(_ now: Date) -> [UUID] {
        var started: [UUID] = [], busy = Set(jobs.filter(\.isWorking).compactMap(\.lane))
        for index in jobs.indices where !jobs[index].isWorking {
            if let lane = jobs[index].lane, !busy.insert(lane).inserted { continue }
            jobs[index].start(now)
            started.append(jobs[index].id)
        }
        return started
    }

    public func progress(at now: Date = Date()) -> AwayProgress { AwayProgress(self, now: now) }
}

extension AwayJob {
    /// Whether what came of something goes straight to the person. Otherwise it goes on Home, to look at first.
    /// - Parameters:
    ///   - stillOpen: Inglenook hasn't locked since it began.
    ///   - screen: whether the screen that shows it, for a tap, is still up. Nil when there is none, and it is used at once.
    ///   - isAway: Inglenook has been left, and its lock isn't due yet.
    public static func isWaitedFor(stillOpen: Bool, screen: Bool?, isAway: Bool) -> Bool { stillOpen && (screen ?? !isAway) }
}

/// All that shows on the Lock Screen and in the Dynamic Island, at every briefing level: that Inglenook is working, and a
/// count. Never what it is working on, nor anybody's name (rule 10).
public struct AwayProgress: Sendable, Equatable {
    public static let title = "Inglenook is working"
    /// "1 of 3 done".
    public let count: String
    public let completed: Int64
    public let total: Int64

    static let unitsForEach = 1_000

    init(_ queue: AwayQueue, now: Date) {
        let all = queue.finished + queue.jobs.count
        if all == 1, let only = queue.jobs.first, only.total > 1 {
            count = "\(only.done) of \(only.total) done"
        } else {
            count = "\(queue.finished) of \(max(all, 1)) done"
        }
        total = Int64(max(all, 1) * Self.unitsForEach)
        let working = queue.jobs.reduce(0.0) { $0 + $1.share(at: now) }
        completed = min(Int64((Double(queue.finished) + working) * Double(Self.unitsForEach)), total)
    }
}

/// Why something didn't get to its end.
public enum AwayStop: String, Codable, Sendable, CaseIterable, Hashable {
    /// It needed something that is only there while Inglenook is open.
    case locked
    /// iOS wouldn't run it in the background.
    case refused
    /// Cancel was tapped on the Lock Screen, or iOS stopped it. iOS doesn't say which.
    case ended
    /// Inglenook was closed before it was done.
    case closed
    /// Something went wrong, such as no connection.
    case failed

    public var words: String {
        switch self {
        case .locked: "It paused when Inglenook locked."
        case .refused: "iOS didn't let it carry on."
        case .ended: "It was stopped on the Lock Screen, or by iOS."
        case .closed: "Inglenook was closed before it was done."
        case .failed: "It didn't finish."
        }
    }
}
