import Foundation
import InglenookCore
import Observation

/// Steps together while Inglenook is open: this phone's own figure, read from Health, and what was last offered. In
/// memory only, and gone at a lock.
@MainActor @Observable
final class StepsSession {
    static let shared = StepsSession()

    /// Today's steps on this phone, with the goal. Nil until Health has been asked, or with nothing to show.
    fileprivate(set) var mine: SharedSteps?
    /// What was last sealed, and when, so the same figure isn't sent again and again.
    @ObservationIgnored fileprivate var offered: Offer?
    @ObservationIgnored fileprivate var offeredAt = Date.distantPast
    @ObservationIgnored fileprivate var loop: Task<Void, Never>?
    @ObservationIgnored fileprivate var isWorking = false
    /// Something changed while it was working, so it goes round once more.
    @ObservationIgnored fileprivate var goesAgain = false

    struct Offer: Equatable {
        var steps: Int?
        var goal: Int?
        var daysReached: Int?
        var with: Set<UUID>
        var daysWith: Set<UUID>
    }

    fileprivate func clear() {
        loop?.cancel()
        loop = nil
        mine = nil
        offered = nil
        offeredAt = .distantPast
    }
}

/// Steps together (Michael's decision, 30 Dec 2026). What may be shared, sealed and taken in is in `InglenookCore`
/// (`StepsTogether`). Your own figure needs no sharing. Sharing sits behind Family's own switch, off in a normal
/// build. Nothing here goes near iCloud, the Board, a widget, a notification, a brain or another of your own devices.
extension AppModel {
    var stepsSession: StepsSession { .shared }

    /// Whether the home linked here can pass steps on, the only way they go. Until it can, nothing is sent or asked
    /// for, and the screens say so.
    var stepsHome: StepsHome { StepsHome(vault, knowsSteps: !homeLinkActivity.hasNoSteps) }

    /// Whether this phone may share at all: a build and a switch that allow Family, this phone in one, and an adult's.
    var stepsTogetherOn: Bool {
        MultiDevice.allows(.family, switchedOn: vault.policy.allows(.read, on: .family))
            && vault.family?.phase == .member && planPerson != nil
    }

    /// The other adults, to share with.
    var stepsAdults: [FamilyMember] { stepsTogetherOn ? vault.family?.replica?.stepsAdults ?? [] : [] }

    /// A line for each adult with a figure today. Empty with health numbers out of sight.
    func stepsRows(now: Date = Date()) -> [StepsRow] {
        guard !numbersHidden else { return [] }
        // Read before midnight, it is yesterday's.
        let mine = stepsSession.mine.flatMap { Calendar.current.isDate($0.readAt, inSameDayAs: now) ? $0 : nil }
        return StepsRow.rows(mine: mine, together: stepsTogetherOn ? vault.stepsTogether : .off,
                             members: vault.family?.replica?.members ?? [], profiles: vault.profiles, now: now)
    }

    /// Whether another adult's figure is here, for home's card. Your own is on home's Steps and standing card already.
    func hasStepsFromOthers(now: Date = Date()) -> Bool {
        stepsTogetherOn && !numbersHidden && !vault.stepsTogether.showing(now: now).isEmpty
    }

    // MARK: Choosing

    /// "Share my steps with Robin". Off tells their phones to delete it, the next time each asks the home.
    func setStepsShared(with member: UUID, _ on: Bool) {
        guard let replica = vault.family?.replica else { return }
        update { $0.stepsTogether.share(with: member, on, in: replica) }
        goRound()
    }

    func setStepDaysShared(with member: UUID, _ on: Bool) {
        update { $0.stepsTogether.shareDays(with: member, on) }
        goRound()
    }

    func setReceivesSteps(_ on: Bool) {
        update { $0.stepsTogether.setReceives(on) }
        goRound()
    }

    // MARK: Going round

    /// On unlocking and on coming back: deletes yesterday's figures, whatever is switched on, then shares and listens
    /// while Inglenook is open.
    func syncStepsIfOn() {
        guard state == .unlocked else { return }
        tidySteps()
        guard stepsTogetherOn, vault.stepsTogether.isActive(now: Date()), stepsSession.loop == nil else { return }
        stepsSession.loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.tidySteps()
                await self.refreshSteps()
                // Every five minutes, and at midnight, when what was heard goes.
                let calendar = Calendar.current, now = Date()
                let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime)
                let wait = min(300, max(1, (midnight ?? .distantFuture).timeIntervalSince(now) + 1))
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// After a change here: now, not in five minutes.
    private func goRound() {
        if stepsSession.loop == nil { syncStepsIfOn() } else { Task { await refreshSteps() } }
    }

    /// At a lock and on leaving Inglenook: nothing is sent, asked for or held in memory.
    func stopSteps() { stepsSession.clear() }

    private func tidySteps(now: Date = Date()) {
        var together = vault.stepsTogether
        guard together != .off else { return }
        together.tidy(vault.family?.replica, now: now)
        if together != vault.stepsTogether { update { $0.stepsTogether = together } }
    }

    /// Reads this phone's steps, seals them for whoever they are shared with, and takes in what has come.
    func refreshSteps() async {
        guard state == .unlocked else { return }
        guard !stepsSession.isWorking else {
            stepsSession.goesAgain = true
            return
        }
        stepsSession.isWorking = true
        defer { stepsSession.isWorking = false }
        repeat {
            stepsSession.goesAgain = false
            await workOnSteps()
        } while stepsSession.goesAgain && state == .unlocked
    }

    private func workOnSteps() async {
        let mark = openMark
        let figures = stepsOn ? await readMovement() : nil
        guard stillOpen(mark) else { return }
        let now = Date(), calendar = Calendar.current
        let mine: SharedSteps? = numbersHidden || planPerson == nil ? nil
            : figures.flatMap { SharedSteps($0, goal: vault.movement.stepGoal, now: now, calendar: calendar) }
        if stepsSession.mine != mine { stepsSession.mine = mine }
        // No network in a UI test: its figures are invented.
        guard !isUITest else { return }
        guard stepsTogetherOn, vault.stepsTogether.isActive(now: now), let replica = vault.family?.replica else { return }
        // Only by way of the home (rule 1). With none linked or in reach nothing is even sealed, and it is tried again
        // next time round.
        guard let home = homeStepsCarrier else {
            if stepsHome != .ready { stepsSession.offered = nil }
            return
        }
        let letters = sealSteps(mine, for: replica, now: now, calendar: calendar)
        if !letters.isEmpty {
            // `askHome` gives it its one line in the Sent log, as it does every message to the home.
            let taken = try? await home.put(letters)
            guard stillOpen(mark) else { return }
            guard taken != nil else {
                stepsSession.offered = nil
                return
            }
        }
        let names = vault.stepsTogether.mailboxes(for: replica, now: now, calendar: calendar)
        guard !names.isEmpty, let found = try? await home.collect(names), stillOpen(mark) else { return }
        takeSteps(found)
    }

    /// New envelopes when the figure or who it goes to has changed, or it has been a while. Saved before any goes.
    private func sealSteps(_ mine: SharedSteps?, for replica: FamilyReplica, now: Date, calendar: Calendar) -> [StepsLetter] {
        var together = vault.stepsTogether
        let offer = StepsSession.Offer(steps: mine?.steps, goal: mine?.goal, daysReached: mine?.daysReached, with: together.sharingWith, daysWith: together.sharingDaysWith)
        guard offer != stepsSession.offered || now.timeIntervalSince(stepsSession.offeredAt) > 15 * 60,
              let letters = try? together.seal(mine, for: replica, now: now, calendar: calendar) else { return [] }
        stepsSession.offered = offer
        stepsSession.offeredAt = now
        if together != vault.stepsTogether { update { $0.stepsTogether = together } }
        return letters
    }

    private func takeSteps(_ envelopes: [StepsEnvelope]) {
        guard state == .unlocked, !envelopes.isEmpty, let replica = vault.family?.replica else { return }
        var together = vault.stepsTogether
        guard together.take(envelopes, from: replica, now: Date(), calendar: .current) else { return }
        update { $0.stepsTogether = together }
    }
}

#if DEBUG
/// Invented steps: "-InglenookSeedSteps" beside "-InglenookSeedBoard" (add "-InglenookSeedAims" for the aims too), in
/// a UI test's throwaway vault only (rule 7). Sam is the owner, with steps on and a goal, and Robin is the other adult
/// in Sam's family, whose figure came today. No home is linked, which the screens say, unless "-InglenookHomeLink YES"
/// and "-InglenookSeedHomeLink" are there too. "-InglenookOpenSettings" opens `aims` or `stepstogether`.
enum StepsSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedSteps")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        guard let sam = vault.profiles.people.first(where: { $0.name == "Sam" }) else { return vault }
        MultiDevice.debugOverride = true
        vault.profiles.owner = sam.id
        for id in [ConnectorID.family, .healthSteps] { vault.policy.set(Grant(access: .read), for: id) }
        vault.movement.setStepGoal(6_000)
        let robin = FamilyMember(name: "Robin", colour: .teal, devices: [FamilyDevice(name: "Robin's iPhone", publicKey: FamilyDeviceKey().publicKey)])
        guard var replica = try? FamilyReplica.start(memberName: "Sam", colour: .orange, deviceName: "Sam's iPhone", now: now) else { return vault }
        try? replica.share(.member(robin), now: now)
        vault.family = FamilyState(replica: replica)
        vault.stepsTogether = .invented(8_250, goal: 8_000, days: 3, from: robin.id, now: now, calendar: .current)
        vault.stepsTogether.share(with: robin.id, true, in: replica)
        return vault
    }
}
#endif
