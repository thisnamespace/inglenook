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
    /// iOS won't let Inglenook look for phones nearby.
    fileprivate(set) var isRefused = false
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
        isRefused = false
        offered = nil
        offeredAt = .distantPast
    }
}

/// Steps together (Michael's decision, 30 Dec 2026). What may be shared, sealed and taken in is in `InglenookCore`
/// (`StepsTogether`). Your own figure needs no sharing. Sharing sits behind Family's own switch, off in a normal
/// build. Nothing here goes near iCloud, the Board, a widget, a notification, a brain or another of your own devices.
extension AppModel {
    var stepsSession: StepsSession { .shared }

    /// Where the home carries envelopes for the other adult's phone. Nil until the home link is here, and nothing
    /// then goes that way.
    ///
    /// JOIN: home link. Return a `StepsCarrier` over the linked home (`feat/home-link`), or nil while no home is
    /// linked. What the home does with an envelope is in the steps part of the home link's contract.
    var stepsHomeCarrier: (any StepsCarrier)? { nil }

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

    /// "Share my steps with Robin". Off tells their phones to delete it, as soon as one can be reached.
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

    /// At a lock and on leaving Inglenook: nothing is sent, listened for or held in memory.
    func stopSteps() {
        stepsSession.clear()
        #if os(iOS)
        StepsNearby.shared.stop()
        #endif
    }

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
        guard stepsTogetherOn, vault.stepsTogether.isActive(now: now), let replica = vault.family?.replica else {
            #if os(iOS)
            StepsNearby.shared.stop()
            #endif
            return
        }
        let letters = sealSteps(mine, for: replica, now: now, calendar: calendar)
        let carriers = stepsCarriers(for: replica)
        // Nothing new isn't a call to the home. Nearby is still asked, to try again what it is holding.
        for carrier in carriers where !letters.isEmpty || carrier.name == nearbyName {
            let taken = try? await carrier.put(letters)
            // The home's are listed here. One to a phone nearby is listed as it goes (`onSend`).
            if carrier.name != nearbyName {
                for letter in letters { logSteps(letter, by: carrier.name, worked: taken?.contains(letter.envelope.mailbox) == true) }
            }
            // Out of reach: sealed again and tried next time round.
            if taken == nil { stepsSession.offered = nil }
            guard stillOpen(mark) else { return }
        }
        let names = vault.stepsTogether.mailboxes(for: replica, now: now, calendar: calendar)
        guard !names.isEmpty else { return }
        for carrier in carriers {
            let found = (try? await carrier.collect(names)) ?? []
            guard stillOpen(mark) else { return }
            takeSteps(found)
        }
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

    private func stepsCarriers(for replica: FamilyReplica) -> [any StepsCarrier] {
        var carriers: [any StepsCarrier] = []
        #if os(iOS)
        if let identity = NearbyIdentity(replica) {
            let nearby = StepsNearby.shared
            nearby.onSend = { [weak self] letter in self?.logSteps(letter, by: nearby.name, worked: true) }
            nearby.onArrival = { [weak self] in
                Task {
                    guard let self, self.state == .unlocked, let replica = self.vault.family?.replica else { return }
                    let names = self.vault.stepsTogether.mailboxes(for: replica, now: Date(), calendar: .current)
                    self.takeSteps((try? await nearby.collect(names)) ?? [])
                }
            }
            nearby.start(identity)
            if stepsSession.isRefused != nearby.isRefused { stepsSession.isRefused = nearby.isRefused }
            carriers.append(nearby)
        }
        #endif
        if let home = stepsHomeCarrier { carriers.append(home) }
        return carriers
    }

    private func takeSteps(_ envelopes: [StepsEnvelope]) {
        guard state == .unlocked, !envelopes.isEmpty, let replica = vault.family?.replica else { return }
        var together = vault.stepsTogether
        guard together.take(envelopes, from: replica, now: Date(), calendar: .current) else { return }
        update { $0.stepsTogether = together }
    }

    /// Every envelope sent has its line, never with what is in it or whose phone it was for (rule 1).
    private func logSteps(_ letter: StepsLetter, by name: String, worked: Bool) {
        recordSend(EgressRecord(host: name, purpose: "Steps together: your steps, sealed for a phone in your family", sources: [.healthSteps, .family],
                                bytesSent: letter.envelope.byteCount, outcome: worked ? .answered : .failed))
    }

    private var nearbyName: String? {
        #if os(iOS)
        StepsNearby.shared.name
        #else
        nil
        #endif
    }
}

#if DEBUG
/// Invented steps: "-InglenookSeedSteps" beside "-InglenookSeedBoard" (add "-InglenookSeedAims" for the aims too), in
/// a UI test's throwaway vault only (rule 7). Sam is the owner, with steps on and a goal, and Robin is the other adult
/// in Sam's family, whose figure came today. "-InglenookOpenSettings" opens `aims` or `stepstogether`.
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
