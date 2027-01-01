import CryptoKit
import Foundation
import InglenookCore
import Observation
#if os(iOS)
import BackgroundTasks
#endif

/// What a person started that goes on when they leave (Michael's decision, 30 Dec 2026). The rules are in `AwayJob.swift`
/// in InglenookCore. This is the one place that asks iOS for the time, takes turns, and holds the key that finished
/// pieces are sealed to while Inglenook is locked. It never holds the vault's own key, nor the private half of that one.
@MainActor
@Observable
final class AwayWork {
    private(set) var queue = AwayQueue()

    /// What each was started as, for its row if it never gets to its end.
    @ObservationIgnored private var started: [UUID: AwayResult] = [:]
    @ObservationIgnored private var cancels: [UUID: () -> Void] = [:]
    /// Those waiting for their turn. Resumed with false when stopped before it came.
    @ObservationIgnored private var turns: [UUID: CheckedContinuation<Bool, Never>] = [:]
    /// Stopped by a Cancel on the Lock Screen, or by iOS.
    @ObservationIgnored private var stopped: [UUID: AwayStop] = [:]
    /// Set while Inglenook is locked with something going on.
    @ObservationIgnored private var sealTo: Curve25519.KeyAgreement.PublicKey?
    @ObservationIgnored private var sealed: [Data] = []
    /// The most each may spend on the person's key, from just before it asks.
    @ObservationIgnored private var spending: [UUID: AwaySpending] = [:]
    /// A host each may still ask after a lock.
    @ObservationIgnored private var asking: [UUID: AwayAsking] = [:]
    /// Going on as Inglenook was erased, or what it was for was deleted.
    @ObservationIgnored private var forgotten: Set<UUID> = []
    #if os(iOS)
    @ObservationIgnored private var background: ContinuedWork?
    @ObservationIgnored private var ticking: Task<Void, Never>?
    #endif

    /// An answer is being put in the conversation (`AppModel.placeAwayAnswers`).
    @ObservationIgnored var isPlacing = false

    // MARK: Beginning and ending

    /// Begins one, and waits for its turn if the same brain is busy. iOS is asked for the time now, from the tap that
    /// started it, as it requires. False when it was stopped before its turn came: `end` it all the same.
    /// - Parameter cancel: stops the work, at a Cancel on the Lock Screen or when iOS wants it stopped.
    func begin(_ job: AwayResult, lane: String? = nil, total: Int = 1, cancel: @escaping () -> Void) async -> Bool {
        started[job.id] = job
        cancels[job.id] = cancel
        let ready = queue.add(AwayJob(id: job.id, kind: job.kind, lane: lane, total: total))
        await askForTime()
        go(ready)
        guard stopped[job.id] == nil, queue.contains(job.id) else { return false }
        if queue.isWorking(job.id) { return true }
        return await withCheckedContinuation { turns[job.id] = $0 }
    }

    private func go(_ ids: [UUID]) {
        for id in ids { turns.removeValue(forKey: id)?.resume(returning: true) }
        show()
    }

    func report(_ id: UUID, done: Int, of total: Int) {
        queue.report(id, done: done, of: total)
        show()
    }

    /// It has finished, failed or been stopped. Returns why, when something here stopped it.
    @discardableResult
    func end(_ id: UUID) -> AwayStop? {
        cancels[id] = nil
        started[id] = nil
        spending[id] = nil
        asking[id] = nil
        turns.removeValue(forKey: id)?.resume(returning: false)
        let next = queue.end(id)
        go(next)
        #if os(iOS)
        if queue.isEmpty {
            background?.finished(success: stopped.isEmpty)
            background = nil
            ticking?.cancel()
            ticking = nil
        }
        #endif
        return stopped.removeValue(forKey: id)
    }

    /// Stops them all, or all but Clean up's, which goes on by itself once Inglenook is back (`CleanupSession`).
    func stopAll(_ why: AwayStop, butPhotos: Bool = false) {
        for job in queue.jobs where !(butPhotos && job.kind == .photos) { stop(job.id, why) }
    }

    /// Stops one of them.
    func stop(_ id: UUID, _ why: AwayStop) {
        guard queue.contains(id) else { return }
        stopped[id] = why
        cancels[id]?()
        turns.removeValue(forKey: id)?.resume(returning: false)
    }

    /// About to ask a brain on the person's key. Nothing to note for something that doesn't go on.
    func maySpend(_ id: UUID?, _ most: AwaySpending) {
        if let id, queue.contains(id) { spending[id] = most }
    }

    /// About to ask a host more than once, so that a lock part-way says so in the Sent log.
    func mayAsk(_ id: UUID, _ host: AwayAsking) {
        if queue.contains(id) { asking[id] = host }
    }

    /// The hosts that what goes on may still ask.
    var hostsToAsk: [AwayAsking] { queue.jobs.compactMap { stopped[$0.id] == nil ? asking[$0.id] : nil } }

    /// What it was for has been deleted: it stops, and nothing is kept of it.
    func drop(_ id: UUID) {
        guard queue.contains(id) else { return }
        forgotten.insert(id)
        stop(id, .ended)
    }

    /// The most that all of it may still spend.
    var mostToSpend: [AwaySpending] { queue.jobs.compactMap { spending[$0.id] } }

    // MARK: While locked

    /// This is the Inglenook that locked with something going on, so whatever came of it is here.
    var hasPieces: Bool { sealTo != nil }

    /// True for one that goes on although Inglenook is locked.
    func carries(_ id: UUID?) -> Bool { id.map { sealTo != nil && queue.contains($0) && stopped[$0] == nil } ?? false }

    /// The same, for a kind there is only ever one of at a time.
    func carries(_ kind: AwayKind) -> Bool { queue.jobs.contains { $0.kind == kind && carries($0.id) } }

    /// As Inglenook locks: one of a kind still going on, or just stopped, with what it had found. Nil with none.
    func row(for kind: AwayKind, with finding: AwayFinding, found: Int) -> AwayResult? {
        guard let job = queue.jobs.first(where: { $0.kind == kind }), let row = started[job.id] else { return nil }
        return row.ended(finding, total: found, found: found, stop: stopped[job.id] ?? .closed)
    }

    /// iOS gave the time. A Mac's app isn't put to sleep behind its lock.
    var mayGoOn: Bool {
        #if os(iOS)
        background?.isOver == false
        #else
        true
        #endif
    }

    /// Inglenook is locking. Returns the private half of the key that finished pieces are sealed to from now on, for the
    /// vault, and a row for each thing going on in case it never gets to its end. Nil with nothing going on.
    func locking() -> (key: Data, rows: [AwayResult])? {
        guard !queue.isEmpty else { return nil }
        let key = AwaySeal.newPrivateKey(), goesOn = mayGoOn
        sealTo = key.publicKey
        let rows = queue.jobs.filter { $0.kind != .photos }.compactMap { started[$0.id]?.ended(nil, stop: goesOn ? .closed : .refused) }
        if !goesOn { stopAll(.refused, butPhotos: true) }
        return (key.rawRepresentation, rows)
    }

    /// Seals a finished piece at once. Nothing is kept of it when it can't be.
    /// - Returns: false when it wasn't: Inglenook isn't locked with something going on.
    @discardableResult
    func seal(_ piece: AwayPiece) -> Bool {
        guard let sealTo, let data = try? AwaySeal.seal(piece, to: sealTo) else { return false }
        sealed.append(data)
        return true
    }

    /// After Face ID: the pieces, opened with the vault's half of the key. What is still going on finishes as usual.
    func opening(with key: Data?) -> [AwayPiece] {
        let pieces = AwaySeal.open(sealed, with: key)
        sealed = []
        sealTo = nil
        return pieces
    }

    /// Erased: nothing of any of it is left, nor of what is still on its way.
    func forget() {
        forgotten = Set(queue.jobs.map(\.id))
        stopAll(.closed)
        sealed = []
        sealTo = nil
    }

    func wasForgotten(_ id: UUID) -> Bool { forgotten.contains(id) }

    // MARK: The time iOS gives

    private func askForTime() async {
        #if os(iOS)
        guard background?.isOver != false else { return show() }
        let work = await ContinuedWork.start(queue.progress()) { [weak self] in self?.stopAll(.ended) }
        // Another began while iOS was asked, or this one is over already.
        guard background?.isOver != false, !queue.isEmpty else {
            work?.finished(success: true)
            return
        }
        background = work
        ticking?.cancel()
        guard work != nil else { return }
        ticking = Task { [weak self] in
            // iOS takes progress that stands still for half a minute as stuck.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                self?.show()
            }
        }
        #endif
    }

    private func show() {
        #if os(iOS)
        background?.report(queue.progress())
        #endif
    }
}

#if os(iOS)
/// An iOS continued processing task: started from a tap, it keeps running when the phone locks, with its progress on the
/// Lock Screen and in the Dynamic Island, where it can be cancelled. All they ever say is `AwayProgress`.
@MainActor
private final class ContinuedWork {
    /// Every submitted id starts with this, and Info.plist permits `<prefix>.*`. Clean up's was the first.
    static let prefix = "com.thisnamespace.inglenook.cleanup"

    private var task: BGContinuedProcessingTask?
    private var done: Bool?
    private var progress: AwayProgress
    /// iOS hands the task over after it has accepted it. Stopped, it may still be called once.
    private(set) var isOver = false

    private init(_ progress: AwayProgress) { self.progress = progress }

    /// Submits the task and returns a handle to report progress and finish it, or nil if iOS refused it.
    static func start(_ progress: AwayProgress, onStop: @escaping @MainActor () -> Void) async -> ContinuedWork? {
        let handle = ContinuedWork(progress)
        let identifier = "\(prefix).\(UUID().uuidString)"
        // Each id is new, so it is registered once, as BGTaskScheduler requires.
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            guard let task = task as? BGContinuedProcessingTask else {
                task.setTaskCompleted(success: false)
                return
            }
            MainActor.assumeIsolated {
                task.expirationHandler = {
                    Task { @MainActor in
                        guard !handle.isOver else { return }
                        onStop()
                        // A moment for each to seal what it has. iOS ends an app that takes much longer.
                        try? await Task.sleep(for: .seconds(4))
                        handle.finished(success: false)
                    }
                }
                if let done = handle.done {
                    task.setTaskCompleted(success: done)
                } else {
                    handle.task = task
                    handle.report(handle.progress)
                }
            }
        }
        guard registered else { return nil }
        let request = BGContinuedProcessingTaskRequest(identifier: identifier, title: AwayProgress.title, subtitle: progress.count)
        request.strategy = .fail
        do {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
        } catch {
            return nil
        }
        return handle
    }

    func report(_ now: AwayProgress) {
        let was = progress.count
        progress = now
        guard let task else { return }
        task.progress.totalUnitCount = now.total
        task.progress.completedUnitCount = now.completed
        if was != now.count || task.subtitle != now.count { task.updateTitle(AwayProgress.title, subtitle: now.count) }
    }

    func finished(success: Bool) {
        guard !isOver else { return }
        isOver = true
        if let task {
            task.setTaskCompleted(success: success)
            self.task = nil
        } else {
            done = success
        }
    }
}
#endif
