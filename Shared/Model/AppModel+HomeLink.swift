import Foundation
import InglenookCore
import Observation

// The link with the family's own Home Assistant (29 Dec 2026), hidden in a normal build
// (`HomeLink.inThisBuild`). What goes, how it is sealed and what is done with the answers are in
// `InglenookCore` (`HomeLinkState`). This is the app's side:
// - it sends only while Inglenook is open and unlocked: after each read of the calendars and reminders,
//   and a few seconds after a change made here;
// - only to the linked home's address, or its second one, with a guard of its own (`Vault.homeLinkGuard`);
// - each message is a line in the Sent log, unless no connection was made, when nothing left the phone;
// - away from home it says nothing, and tries again when Inglenook is next open.

/// What the link is doing, for its own screen. Not kept.
@MainActor
@Observable
final class HomeLinkActivity {
    static let shared = HomeLinkActivity()

    var busy = false
    /// What stands in the way, when the home answered and refused. Never that it couldn't be reached.
    var problem: String?
    /// The home didn't answer last time. Said only on its own screen, as a plain fact.
    var isAway = false
    /// Added at home, or put back, waiting for a yes or a no.
    var questions: [HomeLinkQuestion] = []
    /// Chores ticked at home that wait for Reminders at Read and write.
    var heldChores = 0
    /// The home answered that it knows nothing of steps, so it isn't asked again until the next unlock.
    @ObservationIgnored var hasNoSteps = false
    /// What was last ticked off here because it was ticked at home.
    var tickedLast: [String] = []

    @ObservationIgnored var quietUntil: Date?
    /// When the home's own address last didn't answer and its Tailscale one did (`HomeLink.order`).
    @ObservationIgnored var missedAt: Date?
    /// Every message to the home in the last minute. Only times, and kept across a lock, since the home counts across one.
    @ObservationIgnored var pace = HomePace()
    /// Calendars and reminders have been read since this unlock, so nothing is taken for an empty week.
    @ObservationIgnored var readSince: LockWatch.Mark?
    @ObservationIgnored var sending: Task<Void, Never>?
    /// What changed is being written down, which isn't itself a change to send.
    @ObservationIgnored var noting = false
    /// A code being linked, kept while it lasts so a lost answer can be asked for again as the same phone.
    @ObservationIgnored var linking: (code: String, phone: String, keys: HomeLinkKeys, counter: Int)?

    /// Nothing the home said stays in memory once Inglenook locks.
    func clear() {
        sending?.cancel()
        sending = nil
        problem = nil
        questions = []
        heldChores = 0
        tickedLast = []
        hasNoSteps = false
        readSince = nil
        linking = nil
        missedAt = nil
    }
}

extension AppModel {
    var homeLinkActivity: HomeLinkActivity { HomeLinkActivity.shared }

    /// This phone's own name, to start the home's list of phones with. The person can change it first.
    var homeLinkPhoneName: String {
        Self.thisDeviceName
    }

    /// The calendars that may be sent: never one marked Only me.
    var homeLinkCalendars: [DeviceSources.CalendarInfo] {
        #if DEBUG
        if BoardSeed.isOn { return HomeLinkSeed.calendars }
        #endif
        guard vault.policy.allows(.read, on: .calendar) else { return [] }
        return sources.calendars(for: .calendar).filter { !vault.onlyMe.calendars.contains($0.id) }
    }

    private var homeLinkSeen: HomeLinkSeen {
        HomeLinkSeen(events: eventsForOthers, reminders: reminders, meals: vault.meals, onlyMe: vault.onlyMe,
                     readsCalendars: vault.policy.allows(.read, on: .calendar) && !systemRefusesCalendars,
                     readsReminders: remindersOn && !systemRefusesReminders, now: Date(), calendar: .current)
    }

    /// The next message, worked out and not sent, for See exactly what goes.
    var homeLinkNext: HomeLinkOutgoing? {
        guard var link = vault.homeLink else { return nil }
        return link.prepare(homeLinkSeen)
    }

    // MARK: Linking and unlinking

    /// Links this phone, after the person has seen the home's name and address and said yes. Returns why it
    /// didn't work, or nil. Nothing but the code, new keys and the phone's name goes. It is linked only once the home's
    /// answer has opened and its signature has been checked (`HomeLinkState.linked`).
    func linkHome(_ offer: HomeLinkOffer, phoneName: String) async -> String? {
        let mark = openMark, activity = homeLinkActivity
        guard HomeLink.isShown, state == .unlocked, !activity.busy else { return "Inglenook is busy with your home. Try again in a moment." }
        activity.busy = true
        defer { activity.busy = false }
        var link: (code: String, phone: String, keys: HomeLinkKeys, counter: Int)
        if let same = activity.linking, same.code == offer.code {
            link = same
        } else {
            link = (offer.code, UUID().uuidString.lowercased(), .make(), 0)
        }
        link.counter += 1
        activity.linking = link
        do {
            let plain = try HomeLinkAsk.link(code: offer.code, phoneName: phoneName, keys: try link.keys.publicKeys())
            let message = try HomeLinkSeal.seal(plain, .toHome, kind: .link, phone: link.phone, n: link.counter, at: Date(),
                                                to: offer.home, by: link.keys)
            let made = try await reachHome(message, at: offer.address, away: offer.away, networkGuard: HomeLink.networkGuard(for: offer.address, away: offer.away),
                                           purpose: "Asked to link this phone to your home", sources: [.homeLink]) { answer in
                try HomeLinkState.linked(by: answer, to: message, offer: offer, keys: link.keys, at: Date())
            }
            // Locked while it was out: the home knows a phone that has no keys. It links again with a new code.
            guard stillOpen(mark) else { return "Inglenook locked before this finished. Show a new code in Home Assistant and try again." }
            update { $0.setHomeLink(made) }
            saveNow()
            activity.clear()
            activity.quietUntil = nil
            activity.isAway = false
            activity.readSince = openMark
            return nil
        } catch {
            return homeLinkProblem(error)
        }
    }

    /// Deletes the keys and everything kept about the home, then tells the home, if it can be reached, to
    /// delete what this phone sent. Returns what to say.
    func unlinkHome() async -> String {
        guard var link = vault.homeLink else { return "This phone isn't linked." }
        let counter = link.nextCounter()
        homeLinkActivity.clear()
        homeControl.clear()
        eraseHomeLogos()
        update { $0.forgetHomeLink() }
        saveNow()
        do {
            let message = try HomeLinkSeal.seal(HomeLinkAsk.leave(), .toHome, kind: .leave, phone: link.phone, n: counter, at: Date(),
                                                to: link.home, by: link.keys)
            _ = try await reachHome(message, at: link.address, away: link.away, networkGuard: HomeLink.networkGuard(for: link.address, away: link.away),
                                    purpose: "Told your home to delete what this phone sent", sources: [.homeLink]) { answer in
                try HomeLinkSeal.openAnswer(answer, to: message, from: link.home, with: link.keys)
            }
            return "Unlinked. \(link.name) has deleted what this phone sent."
        } catch {
            if HomeLinkRefusal.read(error)?.code == .notLinked { return "Unlinked. \(link.name) had already taken this phone off." }
            return "Unlinked here, and the keys are deleted. \(link.name) didn't confirm it, so remove this phone in Home Assistant to delete what it sent."
        }
    }

    // MARK: Choosing

    /// Changes what is sent, then sends it.
    func chooseForHome(_ change: (inout HomeLinkChoices) -> Void) {
        update { $0.homeLink?.choose(change) }
    }

    /// A yes or a no to something added or put back at home.
    func answerHome(_ question: HomeLinkQuestion, yes: Bool) {
        homeLinkActivity.questions.removeAll { $0.number == question.number }
        update { vault in
            if yes { vault.accept(question) } else { vault.homeLink?.deal(with: [question.number]) }
        }
        if yes { syncMealsOutside() }
    }

    // MARK: Keeping it up to date

    /// The calendars and reminders have just been read: hear what was ticked at home, then send what is new.
    func syncHomeLink() async {
        homeLinkActivity.readSince = openMark
        await runHomeLink(asked: false)
        await collectSpoken()
        await collectHomeLogos()
    }

    /// Try now, on its own screen.
    func syncHomeLinkNow() async {
        update { $0.homeLink?.isRefused = false }
        await runHomeLink(asked: true)
    }

    /// Something in the vault changed: if it is something the home is sent, it goes after a short pause.
    func homeLinkChanged() {
        let activity = homeLinkActivity
        guard vault.homeLinkOn, state == .unlocked, !activity.busy, !activity.noting, let mark = activity.readSince, stillOpen(mark) else { return }
        activity.sending?.cancel()
        activity.sending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            activity.sending = nil
            guard let self, self.stillOpen(mark), self.noteForHome() else { return }
            await self.runHomeLink(asked: false)
        }
    }

    /// Writes down what is new, changed or gone since the last look, and when, whether or not the home can be
    /// reached: the newest change wins there, so its time must be when it was made. True when there is
    /// something to send.
    private func noteForHome() -> Bool {
        guard vault.homeLinkOn, var link = vault.homeLink else { return false }
        let message = link.prepare(homeLinkSeen)
        if link != vault.homeLink {
            homeLinkActivity.noting = true
            update { $0.homeLink = link }
            homeLinkActivity.noting = false
        }
        return message.isDue
    }

    private func runHomeLink(asked: Bool) async {
        let mark = openMark, activity = homeLinkActivity
        guard state == .unlocked, vault.homeLinkOn, vault.homeLink?.isRefused == false, !activity.busy,
              let read = activity.readSince, stillOpen(read) else { return }
        _ = noteForHome()
        if !asked, let until = activity.quietUntil, Date() < until { return }
        activity.busy = true
        defer {
            activity.busy = false
            // Something changed here while this was out: it goes next.
            homeLinkChanged()
        }
        do {
            try await hearFromHome(mark)
            // A long list goes in a few messages. The count stops it ever going round for good.
            for _ in 0..<5 {
                guard stillOpen(mark), vault.homeLinkOn else { return }
                guard try await tellHome(mark) else { break }
            }
            guard stillOpen(mark) else { return }
            activity.problem = nil
            activity.isAway = false
            activity.quietUntil = nil
        } catch {
            guard stillOpen(mark) else { return }
            activity.quietUntil = Date().addingTimeInterval(HomeLink.quietFor)
            if let refusal = HomeLinkRefusal.read(error) {
                activity.problem = refusal.message
                activity.isAway = false
                if refusal.code == .notLinked { update { $0.homeLink?.isRefused = true } }
            } else {
                // Not there, or something else at that address: away from home, and nothing to nag about.
                activity.isAway = true
            }
        }
    }

    /// Asks what was done at home since last time, and does what needs no words here.
    private func hearFromHome(_ mark: LockWatch.Mark) async throws {
        guard let link = vault.homeLink, link.choices.shopping || link.choices.chores else { return }
        var all: [HomeLinkChange] = []
        var since = link.cursor, last = link.cursor
        for _ in 0..<5 {
            let plain = try await askHome(.changes, try HomeLinkAsk.changes(since: since),
                                          purpose: "Asked your home what was ticked off", sources: [.homeLink])
            guard stillOpen(mark) else { return }
            let answer = try HomeLinkAnswer.read(HomeLinkChanges.self, from: plain)
            all += answer.changes
            last = answer.last
            guard answer.more, answer.last > since else { break }
            since = answer.last
        }
        guard let now = vault.homeLink, now.phone == link.phone else { return }
        let activity = homeLinkActivity
        let plan = now.plan(for: all, seen: homeLinkSeen, mayTickChores: canWriteReminders)
        var ticked = vault.meals.list.items.filter { plan.tickItems.contains($0.id) }.map(\.name)
        for chore in plan.tickChores {
            // One that can't be written, such as in a list shared to look at only, is passed over.
            if tickFromHome(chore) { ticked.append(chore.reminder.title) }
        }
        let numbers = all.map(\.number)
        update { vault in
            vault.tick(plan)
            vault.homeLink?.deal(with: plan.handled)
            vault.homeLink?.moveOn(past: numbers, last: last)
        }
        activity.questions = plan.questions
        activity.heldChores = plan.heldChores
        if !ticked.isEmpty { activity.tickedLast = ticked }
        if !plan.tickItems.isEmpty { syncMealsOutside() }
        if !plan.tickChores.isEmpty { await refreshReminders() }
    }

    /// Ticks a chore off in Reminders because it was ticked at home, with its star for that day. No sticker is
    /// asked for: the child chose one at the screen.
    private func tickFromHome(_ chore: HomeLinkPlan.Chore) -> Bool {
        if !isUITest {
            do { try sources.setReminder(id: chore.reminder.id, done: true) } catch { return false }
        }
        setStars { $0.award(for: chore.reminder.id, person: chore.reminder.person, on: chore.day, calendar: .current) }
        return true
    }

    /// Sends what is new. False when there was nothing to say.
    private func tellHome(_ mark: LockWatch.Mark) async throws -> Bool {
        guard var link = vault.homeLink else { return false }
        let message = link.prepare(homeLinkSeen)
        guard message.isDue else { return false }
        link.leaving(message)
        update { $0.homeLink = link }
        var sent: [ConnectorID] = [.homeLink]
        if message.fridge.parts.contains(.events) { sent.append(.calendar) }
        if message.fridge.parts.contains(.chores) { sent.append(.reminders) }
        if message.fridge.parts.contains(.meals) || message.fridge.parts.contains(.shopping) { sent.append(.meals) }
        let plain = try await askHome(.fridge, try message.plain(), purpose: "Brought your home up to date", sources: sent)
        let answer = try HomeLinkAnswer.read(HomeLinkAnswer.Accepted.self, from: plain)
        guard stillOpen(mark), vault.homeLink?.phone == link.phone else { return false }
        update { $0.homeLink?.answered(message, answer, at: Date()) }
        return vault.homeLink?.hasMore ?? false
    }

    // MARK: Steps together, by way of the home

    /// The linked home as somewhere to leave an envelope for the other adult's phone. Nil while there is none, it is
    /// paused or out of reach, or it was built before it could.
    var homeStepsCarrier: (any StepsCarrier)? {
        let activity = homeLinkActivity
        guard state == .unlocked, vault.homeLinkOn, let link = vault.homeLink, !link.isRefused, !activity.hasNoSteps,
              let host = HostName.host(of: link.address) else { return nil }
        if let until = activity.quietUntil, Date() < until { return nil }
        return HomeStepsCarrier(name: host) { [weak self] errand, plain in
            guard let self else { throw NetworkGuardError.noHost }
            return try await self.askHomeForSteps(plain, errand)
        }
    }

    /// One `steps` message. `sendHome` gives it its one line in the Sent log, as it does every message to the home.
    private func askHomeForSteps(_ plain: Data, _ errand: HomeStepsCarrier.Errand) async throws -> Data {
        let mark = openMark, activity = homeLinkActivity
        do {
            return try await askHome(.steps, plain, purpose: errand.purpose,
                                     sources: errand == .leaving ? [.homeLink, .healthSteps, .family] : [.homeLink, .family])
        } catch {
            // Said nowhere: the phones go on nearby only.
            if stillOpen(mark) {
                if HomeStepsCarrier.isUnknown(to: error) {
                    activity.hasNoSteps = true
                } else {
                    activity.quietUntil = Date().addingTimeInterval(HomeLink.quietFor)
                }
            }
            throw error
        }
    }

    // MARK: One message

    /// Seals one message to the linked home, sends it and opens the answer. The counter is saved before it goes.
    /// - Parameter networkGuard: the link's own unless it is for something with a switch of its own, such as controlling
    ///   the home. It is made afresh as each try goes, after any wait, so switching that off stops it.
    func askHome(_ kind: HomeLinkKind, _ plain: Data, networkGuard: @autoclosure () -> NetworkGuard? = nil, purpose: String,
                 sources: [ConnectorID]) async throws -> Data {
        let mark = openMark
        for attempt in 0..<2 {
            try await waitForRoom(kind)
            guard stillOpen(mark) else { throw CancellationError() }
            var counter = 0
            update { counter = $0.homeLink?.nextCounter() ?? 0 }
            saveNow()
            guard let link = vault.homeLink else { throw NetworkGuardError.noHost }
            let message = try HomeLinkSeal.seal(plain, .toHome, kind: kind, phone: link.phone, n: counter, at: Date(), to: link.home, by: link.keys)
            do {
                return try await reachHome(message, at: link.address, away: link.away, networkGuard: networkGuard() ?? vault.homeLinkGuard,
                                           purpose: purpose, sources: sources) { answer in
                    try HomeLinkSeal.openAnswer(answer, to: message, from: link.home, with: link.keys)
                }
            } catch {
                guard attempt == 0, stillOpen(mark), let refusal = HomeLinkRefusal.read(error), refusal.code == .counter else { throw error }
                var caughtUp = false
                update { caughtUp = $0.homeLink?.catchUp(to: refusal.last) ?? false }
                guard caughtUp else { throw error }
            }
        }
        throw HomeLinkError.notTheAnswer
    }

    /// Keeps the total well under what the home takes in a minute. What goes by itself waits its turn, and what a person
    /// asked for is never sent long after they asked.
    private func waitForRoom(_ kind: HomeLinkKind) async throws {
        let mark = openMark
        while true {
            let wait = homeLinkActivity.pace.wait(for: kind, now: Date())
            guard wait > 0 else { return }
            guard HomePace.mayWait(kind) else { throw HomeLinkError.tooMany }
            try await Task.sleep(for: .seconds(min(wait, 5)))
            guard stillOpen(mark) else { throw CancellationError() }
        }
    }

    /// Sends one sealed message to the home's own address and, if the home doesn't answer there, the same one to its
    /// Tailscale address (`HomeLinkTries`). It is never sealed twice, so it can't be done twice. `open` takes only the
    /// home's own answer: anything else at that address, such as another device on someone else's network, counts as none.
    private func reachHome<Answer>(_ message: HomeLinkEnvelope, at address: String, away: String?, networkGuard: @autoclosure () -> NetworkGuard, purpose: String,
                                   sources: [ConnectorID], open: (Data) throws -> Answer) async throws -> Answer {
        let mark = openMark, activity = homeLinkActivity
        var tries = HomeLinkTries(HomeLink.order(address, away: away, missedAt: activity.missedAt, now: Date()))
        var missed = false
        func homeWasAt(_ place: String) {
            if place == address { activity.missedAt = nil } else if missed { activity.missedAt = Date() }
        }
        while let next = tries.next {
            do {
                let opened = try open(try await sendHome(message, to: next, networkGuard: networkGuard(), purpose: purpose, sources: sources))
                homeWasAt(next)
                return opened
            } catch {
                if HomeLinkRefusal.read(error) != nil {
                    homeWasAt(next)
                } else if next == address {
                    missed = true
                } else {
                    activity.missedAt = nil
                }
                try tries.failed(error)
                // Nothing more goes once Inglenook has locked, or whoever asked has gone.
                guard stillOpen(mark), !Task.isCancelled else { throw error }
            }
        }
        throw HomeLinkError.notAtHome
    }

    /// The one way anything goes to the home: to its own addresses only, through the guard, and in the Sent log.
    private func sendHome(_ message: HomeLinkEnvelope, to address: String, networkGuard: NetworkGuard, purpose: String,
                          sources: [ConnectorID]) async throws -> Data {
        let request = try HomeLink.request(message, to: address)
        homeLinkActivity.pace.sent(at: Date())
        let line = beginSend(EgressRecord(host: request.url?.host ?? address, purpose: purpose, sources: sources,
                                          bytesSent: request.httpBody?.count ?? 0))
        do {
            #if DEBUG
            if isUITest {
                // A UI test's home is played on this device. Nothing is sent.
                let answer = try HomeLinkSeed.home.answer(path: message.kind.path, body: request.httpBody ?? Data(), now: Date())
                finishSend(line, .answered)
                return answer
            }
            #endif
            let result = try await GuardedHTTP.send(request, networkGuard: networkGuard, atMost: HomeLink.maxBody, within: HomeLink.longest)
            finishSend(line, .answered, bytesSent: result.bytesSent)
            return result.data
        } catch {
            finishSend(line, HomeLink.neverLeft(error) ? nil : SendOutcome.of(error))
            throw error
        }
    }

    private func homeLinkProblem(_ error: Error) -> String {
        if let refusal = HomeLinkRefusal.read(error) { return refusal.message }
        if error as? HomeLinkError == .mayHaveArrived { return "Your home's answer was lost on the way. Choose Link again." }
        if error is HomeLinkError {
            return "Something answered, but it wasn't the home that showed that code, so nothing was linked."
        }
        return "Your home couldn't be reached. Check this phone is on your Wi-Fi at home, or connected to your Tailscale, then try again."
    }
}
