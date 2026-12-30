import Foundation
import InglenookCore
import Observation

// Controlling the home from an adult's own linked phone (Michael's decision, 30 Dec 2026), behind the same
// switch as the link. What may be asked for, and by whom, is in `InglenookCore` (`HomeThings`, `HomeCommand`,
// `HomeSecureCommand`, `ActionValidator`). This is the app's side:
// - the list is read from the home when it is wanted and held in memory, never kept, and gone at a lock;
// - lights, music, heating, blinds and scenes go as soon as the person taps, types or says so;
// - a lock, a garage door or the alarm goes only from a card, after a tap and Face ID made for that change;
// - an automation goes only from a card that says all of it;
// - a brightness, volume, blind or temperature goes when the finger lifts, at most twice a second, and the last one always;
// - a lock, garage door or alarm that hasn't got there yet is looked at again, and never asked for again;
// - nothing is said to be done until the home says so, and each change is a line where actions are listed.

/// What the home lets this phone control, for as long as Inglenook is unlocked.
@MainActor
@Observable
final class HomeControlSession {
    static let shared = HomeControlSession()

    var home: HomeThings?
    var readAt: Date?
    var reading = false
    /// Things with a change on its way.
    var busy: Set<String> = []
    /// What the last change on the screen did, or why it didn't.
    var note: HomeNote?
    /// Why the list couldn't be read.
    var problem: String?
    /// The lock, garage door or alarm waiting for a tap on the screen's own card.
    var card: HomeSecureCommand?
    var automations: [HomeAutomation]?
    /// Figures asked for and not yet answered.
    var figures = HomeFigures()
    /// Things whose figures are being sent now, one after another.
    @ObservationIgnored var sending: Set<String> = []
    /// What a card in the conversation started that hadn't finished, by the card.
    @ObservationIgnored var watches: [UUID: HomeWatch] = [:]
    @ObservationIgnored var following: [UUID: Task<HomeNote?, Never>] = [:]

    /// The conversation closed, so nothing goes on being looked at for it.
    func stopFollowing() {
        for task in following.values { task.cancel() }
    }

    func clear() {
        stopFollowing()
        watches = [:]
        figures.clear()
        home = nil
        readAt = nil
        busy = []
        note = nil
        problem = nil
        card = nil
        automations = nil
        HomeExtrasSession.shared.clear()
        HomeAbilitySession.shared.clear()
    }
}

struct HomeNote: Equatable {
    let words: String
    let failed: Bool
}

/// Said when a change at home couldn't be made or can't be told.
struct HomeTrouble: LocalizedError {
    let errorDescription: String?
    init(_ words: String) { errorDescription = words }
}

/// A lock, a garage door or the alarm that was still on its way when the home answered.
struct HomeStillMoving: LocalizedError {
    let watch: HomeWatch
    var errorDescription: String? { watch.words }
}

extension AppModel {
    var homeControl: HomeControlSession { HomeControlSession.shared }

    /// Settings' switch. Off until the person turns it on, and never offered on a child's phone.
    func setHomeControl(_ on: Bool) async {
        guard !on || vault.isAnAdultsPhone else { return }
        var grant = vault.policy.grant(for: .homeControl)
        grant.access = on ? .readWrite : .off
        await setGrant(grant, for: .homeControl)
        homeControl.clear()
        if on { _ = await readHome() }
    }

    // MARK: The list

    /// The home's list, read again unless it is newer than `within` seconds. Nil when it can't be had.
    @discardableResult
    func readHome(within seconds: TimeInterval = 0) async -> HomeThings? {
        let session = homeControl, mark = openMark
        guard state == .unlocked, vault.homeControlOn else { return nil }
        if let home = session.home, let at = session.readAt, Date().timeIntervalSince(at) < seconds { return home }
        session.reading = true
        defer { session.reading = false }
        do {
            let plain = try await askHome(.things, HomeControlAsk.things(), networkGuard: vault.homeControlGuard,
                                          purpose: "Asked your home what this phone may control", sources: [.homeControl])
            let home = try HomeLinkAnswer.read(HomeThings.self, from: plain)
            guard stillOpen(mark) else { return nil }
            session.home = home
            session.readAt = Date()
            if home.on, vault.homeLink?.heardYes == false { update { $0.homeLink?.heard(home) } }
            session.problem = home.on || !home.also.isEmpty ? nil : HomeThings.offWords(for: vault.homeLink, now: Date())
            return home
        } catch {
            guard stillOpen(mark), !Task.isCancelled else { return nil }
            session.problem = Self.homeWords(error, during: .asking)
            if HomeLinkRefusal.read(error)?.code == .notLinked { update { $0.homeLink?.isRefused = true } }
            return nil
        }
    }

    // MARK: Straight away

    /// The person's own tap, words or voice. Each is checked against the grant, as every action is.
    func changeHome(_ commands: [HomeCommand]) async throws -> String {
        let action = ProposedAction(tool: HomeTools.control, arguments: [:])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { throw HomeTrouble(reason) }
        let words = try await sendToHome(commands)
        recordHome(HomeTools.control)
        return words
    }

    /// From the screen, where what happened is said beside the rooms.
    func tapHome(_ act: HomeAct, on thing: HomeThing) async {
        let session = homeControl
        guard !session.busy.contains(thing.id), session.figures.wanted(thing.id) == nil else { return }
        session.busy.insert(thing.id)
        session.note = nil
        do {
            session.note = HomeNote(words: try await changeHome([HomeCommand.make(act, for: thing)]), failed: false)
        } catch {
            session.note = HomeNote(words: Self.homeWords(error), failed: true)
        }
        session.busy.remove(thing.id)
    }

    /// A figure from the screen, once the finger lifts. Another asked for before the first has been answered isn't lost: it
    /// goes next, and those in between are passed over (`HomeFigures`).
    func setAtHome(_ act: HomeAct, on thing: HomeThing) {
        let session = homeControl
        guard act.figure != nil, !session.busy.contains(thing.id) else { return }
        session.figures.ask(act, of: thing.id)
        guard session.sending.insert(thing.id).inserted else { return }
        session.note = nil
        Task { await sendFigures(of: thing.id) }
    }

    private func sendFigures(of id: String) async {
        let session = homeControl, mark = openMark
        defer {
            session.sending.remove(id)
            // Locked and unlocked again while the last was out: anything asked for since has a turn of its own.
            if state == .unlocked, session.figures.wanted(id) != nil, session.sending.insert(id).inserted { Task { await sendFigures(of: id) } }
        }
        while stillOpen(mark) {
            let now = Date()
            switch session.figures.next(for: id, room: homeLinkActivity.pace.wait(for: .control, now: now), now: now) {
            case .nothing: return
            // In short steps, so a lock ends it.
            case .wait(let seconds): try? await Task.sleep(for: .seconds(min(seconds, HomeFigures.apart)))
            case .send(let act):
                do {
                    guard let thing = session.home?.thing(id) else { throw HomeTrouble("Your home has changed, so nothing was done. Look again.") }
                    let words = try await changeHome([HomeCommand.make(act, for: thing)])
                    if stillOpen(mark) { session.note = HomeNote(words: words, failed: false) }
                } catch {
                    if stillOpen(mark) { session.note = HomeNote(words: Self.homeWords(error), failed: true) }
                }
            }
        }
    }

    private func sendToHome(_ commands: [HomeCommand]) async throws -> String {
        let session = homeControl, mark = openMark
        guard vault.homeControlOn, let home = session.home else { throw HomeTrouble("Control of your home is off on this phone.") }
        let plain = try await askHome(.control, try HomeControlAsk.control(commands, in: home), networkGuard: vault.homeControlGuard,
                                      purpose: "Asked to change something at home", sources: [.homeControl])
        let answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain)
        guard stillOpen(mark), var now = session.home else { throw LockedMeanwhile() }
        let outcome = now.take(answer, to: commands)
        session.home = now
        guard !outcome.failed else { throw HomeTrouble(outcome.message) }
        return outcome.message
    }

    private func recordHome(_ tool: String) { update { $0.record(ActionRecord(tool: tool, by: "You")) } }

    // MARK: Locks, the garage and the alarm

    /// After the tap on the card. Face ID is asked for this change alone, then the home gives a pass that lasts a few
    /// seconds, then the change goes with it. Without the first two nothing changes. If the last isn't answered, it can't
    /// be told whether it did, and that is what is said.
    func changeSecurely(_ command: HomeSecureCommand) async throws -> String {
        let mark = openMark, session = homeControl
        let action = ProposedAction(tool: HomeTools.secure, arguments: [:])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { throw HomeTrouble(reason) }
        guard vault.homeControlOn, let home = session.home, let thing = home.thing(command.thing),
              (try? HomeSecureCommand.make(command.act, for: thing)) == command else {
            throw HomeTrouble("Your home has changed, so nothing was done. Look again.")
        }
        guard await isReallyYou(for: command.words) else { throw HomeTrouble("Face ID didn't say it was you, so nothing was changed.") }
        let check = HomeOwnerCheck(passedFor: command, at: Date())
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        session.busy.insert(command.thing)
        defer { session.busy.remove(command.thing) }
        let pass: String
        do {
            let given = try await askHome(.ready, try HomeControlAsk.ready(command, check: check, now: Date()), networkGuard: vault.homeControlGuard,
                                          purpose: "Asked your home for a pass", sources: [.homeControl])
            pass = try HomeLinkAnswer.read(HomeControlAnswer.Pass.self, from: given).pass
        } catch {
            throw HomeTrouble(Self.homeWords(error, during: .pass))
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        let answer: HomeControlAnswer
        do {
            let plain = try await askHome(.secure, try HomeControlAsk.secure(command, check: check, pass: pass, now: Date()),
                                          networkGuard: vault.homeControlGuard, purpose: "Asked to change a lock, a garage door or the alarm",
                                          sources: [.homeControl])
            answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain)
        } catch {
            throw HomeTrouble(Self.homeWords(error, during: .secure(command.name)))
        }
        guard stillOpen(mark), var now = session.home else { throw LockedMeanwhile() }
        let outcome = now.take(answer, to: command)
        session.home = now
        if let watch = outcome.watch { throw HomeStillMoving(watch: watch) }
        guard !outcome.failed else { throw HomeTrouble(outcome.message) }
        recordHome(HomeTools.secure)
        return outcome.message
    }

    /// Asks the home again how a lock, a garage door or the alarm is, until it has got there or there is no more to try.
    /// It only reads. Nil when it was stopped: the screen closed, Inglenook locked or control was switched off.
    func watchHome(_ started: HomeWatch) async -> HomeNote? {
        let mark = openMark
        var watch = started
        while true {
            try? await Task.sleep(for: .seconds(HomeWatch.wait))
            guard !Task.isCancelled, stillOpen(mark), vault.homeControlOn else { return nil }
            let home = await readHome()
            guard !Task.isCancelled, stillOpen(mark) else { return nil }
            if let ended = watch.look(home) {
                if !ended.failed { recordHome(HomeTools.secure) }
                return HomeNote(words: ended.message, failed: ended.failed)
            }
        }
    }

    /// How a card confirmed in the conversation ended, when it was still moving. Nil for any other card.
    func followHome(_ card: UUID) async -> HomeNote? {
        let session = homeControl, mark = openMark
        guard let watch = session.watches.removeValue(forKey: card) else { return nil }
        let task = Task { await self.watchHome(watch) }
        session.following[card] = task
        let ended = await task.value
        session.following[card] = nil
        guard stillOpen(mark) else { return nil }
        return ended ?? HomeNote(words: watch.stoppedWords, failed: true)
    }

    /// Face ID or Touch ID, asked afresh. A UI test answers with "-InglenookFaceID no", or yes without it.
    private func isReallyYou(for reason: String) async -> Bool {
        #if DEBUG
        if isUITest { return !HomeLinkSeed.faceIDSaysNo }
        #endif
        return await KeyVault.freshBiometrics(to: reason)
    }

    // MARK: Automations

    func readAutomations() async {
        await changeAutomations(try HomeControlAsk.automations(), purpose: "Asked your home for the automations made here", during: .asking)
    }

    /// After the person's tap on the sentence that says all of it.
    func addAutomation(_ automation: HomeAutomation) async throws -> String {
        let action = ProposedAction(tool: HomeTools.automate, arguments: [:])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { throw HomeTrouble(reason) }
        guard let home = homeControl.home else { throw HomeTrouble("Your home couldn't be reached, so nothing was added.") }
        let list = try await askAutomations(try HomeControlAsk.add(automation, in: home), purpose: "Asked to add an automation at home")
        // It counts only if the home has kept exactly what was on the card.
        guard list.contains(where: { $0.id == automation.id && $0.when == automation.when && $0.do == automation.do }) else {
            throw HomeTrouble("Your home didn't keep that as it was written, so check the list.")
        }
        recordHome(HomeTools.automate)
        return "Added. \(automation.sentence(in: home))"
    }

    func pauseAutomation(_ automation: HomeAutomation, _ paused: Bool) async {
        await changeAutomations(try HomeControlAsk.pause(automation.id, paused), purpose: paused ? "Asked to pause an automation at home" : "Asked to resume an automation at home")
    }

    func deleteAutomation(_ automation: HomeAutomation) async {
        await changeAutomations(try HomeControlAsk.delete(automation.id), purpose: "Asked to delete an automation at home")
    }

    private func changeAutomations(_ plain: @autoclosure () throws -> Data, purpose: String, during errand: HomeErrand = .change) async {
        do {
            _ = try await askAutomations(try plain(), purpose: purpose)
            homeControl.note = nil
        } catch {
            homeControl.note = HomeNote(words: Self.homeWords(error, during: errand), failed: true)
        }
    }

    private func askAutomations(_ plain: Data, purpose: String) async throws -> [HomeAutomation] {
        let mark = openMark
        guard vault.homeControlOn else { throw HomeTrouble("Control of your home is off on this phone.") }
        let answer = try await askHome(.automations, plain, networkGuard: vault.homeControlGuard, purpose: purpose, sources: [.homeControl])
        let list = try HomeLinkAnswer.read(HomeAutomations.self, from: answer).automations
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        homeControl.automations = list
        return list
    }

    // MARK: In the conversation

    /// "Turn off the kitchen lights", typed or said, answered with no brain. True when the turn is dealt with.
    /// - Parameter handedOver: Siri or a Shortcut passed the words, which could be anyone's, so even a light waits.
    func answerHome(_ text: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) async -> Bool {
        guard vault.homeControlOn else { return false }
        let known: HomeSpeech.Reading = homeControl.home.map { HomeSpeech.read(text, in: $0) } ?? HomeSpeech.Reading.none
        guard known != HomeSpeech.Reading.none || HomeSpeech.couldBe(text) else { return false }
        guard let home = await readHome(within: 10 * 60) else {
            guard state == .unlocked else { return true }
            // Only when it was plainly for the home: anything else goes on as it would have.
            guard HomeSpeech.isPlainly(text) else { return false }
            finishHome((homeControl.problem ?? "Your home couldn't be reached.") + " Nothing was changed.", exchange: id, spoken: spoken)
            return true
        }
        let reading = HomeSpeech.read(text, in: home)
        switch reading {
        case .none: return false
        case .say(let words): finishHome(words, exchange: id, spoken: spoken)
        case .commands(let commands) where !handedOver:
            let words: String
            do { words = try await changeHome(commands) } catch { words = Self.homeWords(error) }
            finishHome(words, exchange: id, spoken: spoken)
        case .commands, .secure, .automation:
            guard let card = reading.card(in: home) else { return false }
            var action = ProposedAction(tool: HomeTools.control, arguments: ["text": text]).filedForHome(reading)
            action.fromOthers = handedOver
            let waiting = PendingAction(action: action, summary: card, from: handedOver ? "Siri or a Shortcut" : nil)
            pending.append(waiting)
            privateChat?.proposed(waiting.id)
            finishHome("It's on a card below.", exchange: id, spoken: spoken, proposed: [waiting.id])
        }
        return true
    }

    private func finishHome(_ words: String, exchange id: Exchange.ID, spoken: Bool, proposed: [PendingAction.ID] = []) {
        answer(id, reply: words, web: nil, plainly: true, proposed: proposed)
        if spoken || vault.readAnswersAloud {
            AnswerSpeaker.shared.speak(SpokenAnswer.words(words, waiting: proposed.count), voice: vault.voice, plainly: true)
        }
    }

    // MARK: What a brain suggests

    /// Files each suggestion for the home by what its words really ask for, before the grant is looked at.
    func filedForHome(_ actions: [ProposedAction]) async -> [ProposedAction] {
        guard actions.contains(where: \.isForHome), let home = await readHome(within: 10 * 60) else { return actions }
        return actions.map { $0.isForHome ? $0.filedForHome(HomeSpeech.read($0.arguments["text"] ?? "", in: home)) : $0 }
    }

    /// The words on its card, with the home's own names, or why there isn't one.
    func homeCard(_ action: ProposedAction) -> Result<String, PastedRefusal> {
        guard let home = homeControl.home else {
            return .failure(PastedRefusal("Inglenook couldn't ask your home about that. Say it yourself, such as \u{201C}turn off the kitchen lights\u{201D}"))
        }
        let reading = HomeSpeech.read(action.arguments["text"] ?? "", in: home)
        if case .say(let words) = reading { return .failure(PastedRefusal(words)) }
        guard let card = reading.card(in: home), action.filedForHome(reading).tool == action.tool else {
            return .failure(PastedRefusal("That isn't something this phone may change at home"))
        }
        return .success(card)
    }

    /// An everyday change a brain suggested under Allow and tell me. Nothing else can come this way: a lock or an
    /// automation isn't a `HomeCommand`.
    func performAtHome(_ action: ProposedAction) async throws -> (message: String, undo: UndoStep?) {
        guard action.tool == HomeTools.control, let before = await readHome(within: 10 * 60),
              case .commands(let commands) = HomeSpeech.read(action.arguments["text"] ?? "", in: before) else {
            throw HomeTrouble("That needs your own tap, so nothing was changed.")
        }
        let words: String
        do { words = try await sendToHome(commands) } catch { throw HomeTrouble(Self.homeWords(error)) }
        let back = commands.compactMap { $0.undo(from: before) }
        return (words, back.count == commands.count ? .putHomeBack(back) : nil)
    }

    /// Undo, for a change a brain made at home.
    func putHomeBack(_ commands: [HomeCommand]) async throws {
        do { _ = try await changeHome(commands) } catch { throw HomeTrouble(Self.homeWords(error)) }
    }

    /// Confirm on a card for the home. The words are read again against the home as it is now, and must still mean
    /// what the card said.
    func confirmAtHome(_ item: PendingAction) async -> (message: String, refused: Bool) {
        guard let home = await readHome(within: 60) else {
            return ((homeControl.problem ?? "Your home couldn't be reached.") + " Nothing was changed.", true)
        }
        let reading = HomeSpeech.read(item.action.arguments["text"] ?? "", in: home)
        guard reading.card(in: home) == item.summary, item.action.filedForHome(reading).tool == item.action.tool else {
            return ("Your home has changed since that card was made, so nothing was done. Ask again.", true)
        }
        do {
            switch reading {
            case .commands(let commands): return (try await changeHome(commands), false)
            case .secure(let command): return (try await changeSecurely(command), false)
            case .automation(let automation): return (try await addAutomation(automation), false)
            case .none, .say: return ("Nothing was changed.", true)
            }
        } catch let moving as HomeStillMoving {
            // Neither done nor refused. The card's row says how it ended (`followHome`).
            homeControl.watches[item.id] = moving.watch
            return (moving.watch.words, false)
        } catch {
            return (Self.homeWords(error), true)
        }
    }

    // MARK: Said plainly

    /// Why a change didn't happen, or that it can't be told. Never "done" (`HomeLink.words`).
    static func homeWords(_ error: Error, during errand: HomeErrand = .change) -> String {
        if error is HomeTrouble || error is LockedMeanwhile || error is HomeStillMoving { return error.localizedDescription }
        return HomeLink.words(for: error, during: errand)
    }
}
