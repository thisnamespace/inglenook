#if os(iOS)
import EventKit
import Foundation
import InglenookCore
import Observation
import UIKit
@preconcurrency import WatchConnectivity

/// The phone's end of the line to the person's own Apple Watch. The design is at the top of `WatchPage.swift`, and
/// `WatchRules` decides what may go. This reads what the widget reads, sends it, and does what the watch asks.
///
/// Nothing starts until Apple Watch is switched on. iOS may open Inglenook in the background for a message from the
/// watch, still locked, and then all there is to read is the small file outside the vault and the calendar.
@MainActor @Observable
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    /// For its page in Settings. Known once the line is open.
    private(set) var isOpen = false
    private(set) var isPaired = false
    private(set) var isInstalled = false

    /// The level of the last page, so a lower one goes at once.
    @ObservationIgnored private(set) var level: BriefingLevel = .off
    /// The last page wasn't an empty one.
    @ObservationIgnored private(set) var isShowing = false
    /// The watch, or iOS on its behalf, may still hold a page with something on it. Not known until the line is open.
    var mayHoldPage: Bool { started && (!isOpen || isShowing) }
    /// Things ticked off on the watch while Inglenook was locked: ids and times, in memory only. The watch keeps them
    /// too, and says them again.
    @ObservationIgnored private var heldTicks: [WatchTick] = []
    /// The wait before a change is sent, so a run of them goes once.
    @ObservationIgnored var waiting: Task<Void, Never>?
    /// The calendars and reminders have been read since this unlock, so the small file may be written again.
    @ObservationIgnored var readSince: LockWatch.Mark?
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var sent: WatchPage?

    /// At launch. Opens the line only if Apple Watch was on when the small file was last written.
    func attach(_ model: AppModel) {
        self.model = model
        guard LockScreenStore.load().watch != nil else { return }
        start()
    }

    private func start() {
        guard !started, WCSession.isSupported() else { return }
        started = true
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Apple Watch is off and an empty page may never have gone: opens the line, which sends one if it can.
    func openToClear() {
        if isOpen { lineChanged() } else { start() }
    }

    // MARK: Sending

    /// Something the watch shows may have changed.
    func changed() {
        if let model, model.state == .unlocked { model.watchChanged() } else { syncWhileLocked() }
    }

    /// From what may be read while Inglenook is locked, and only while Apple Watch is on.
    func syncWhileLocked() {
        let settings = LockScreenStore.load()
        guard settings.watch != nil else { return }
        sync(on: true, settings: settings, shopping: nil)
    }

    /// Works the page out and sends it, if it says something new.
    /// - Parameter shopping: the shopping list, while Inglenook is unlocked.
    func sync(on: Bool, settings: LockScreenSettings, shopping: GroceryList?, now: Date = Date()) {
        if on { start() }
        guard started else { return }
        level = on ? settings.level : .off
        // Not open yet, or no watch to send to: once there is, it is asked for again.
        guard isOpen, isPaired, isInstalled else { return }
        let events = on ? BriefingReader.widgetSnapshot(settings: settings, now: now)?.events : nil
        let page = WatchRules.page(on: on, settings: settings, events: events, ledger: CheckInLedgerStore.peek(), shopping: shopping,
                                   last: sent, now: now, calendar: .current)
        guard !page.says(sameAs: sent), send(page) else { return }
        count(now)
    }

    /// Erase, or Start again: the watch is left with nothing, at once.
    func clear() {
        waiting?.cancel()
        heldTicks = []
        guard isOpen, isShowing else { return }
        // Not counted: the Sent log goes too.
        _ = send(WatchRules.page(on: false, settings: .off, events: nil, now: Date(), calendar: .current))
    }

    /// False when it couldn't be handed over, and then it is tried again with the next change.
    private func send(_ page: WatchPage) -> Bool {
        guard let data = WatchTalk.encode(page) else { return false }
        let session = WCSession.default
        do {
            // Takes the last page's place, on this phone and on the watch.
            try session.updateApplicationContext([WatchTalk.key: data])
        } catch {
            return false
        }
        // Sooner, when a complication is on the watch's face. iOS allows a number of these a day.
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0 {
            _ = session.transferCurrentComplicationUserInfo([WatchTalk.key: data])
        }
        sent = page
        isShowing = page.empty == nil
        return true
    }

    /// Every send is counted for the Sent log (rule 1): in the vault, or while it is locked in the small file outside
    /// it, as a number and two times.
    private func count(_ now: Date) {
        if let model, model.state == .unlocked {
            model.update { $0.recordWatchSend(at: now, calendar: .current) }
            return
        }
        var settings = LockScreenStore.load()
        guard settings.watch != nil else { return }
        settings.watch?.noteSend(at: now, calendar: .current)
        LockScreenStore.save(settings)
    }

    // MARK: What the watch asks

    /// Does what was asked, if it may be done, and answers.
    /// - Parameter queued: it waited in watchOS's queue, so it may only be ids and times.
    private func answer(_ data: Data, queued: Bool = false) async -> WatchReply {
        guard let ask = WatchTalk.decode(WatchAsk.self, from: data), ask.mayWait || !queued else { return WatchReply() }
        let settings = LockScreenStore.load()
        let isOn = model?.state == .unlocked ? model?.vault.watchOn == true : settings.watch != nil
        let now = Date()
        guard isOn else {
            // Never the last full page, in case the empty one hasn't reached the watch.
            let empty = sent.flatMap { $0.empty == nil ? nil : $0 }
            return WatchReply(page: empty ?? WatchRules.page(on: false, settings: .off, events: nil, now: now, calendar: .current))
        }
        switch ask {
        case .page:
            refresh()
            return replying(WatchReply(page: sent))
        case .done(let checkIn, let day, let at):
            guard WatchRules.mayTick(checkIn: checkIn, day: day, at: at, settings: settings, now: now, calendar: .current) else {
                return replying(WatchReply(page: sent))
            }
            // The same line a notification's Done writes: the id, the day and the time.
            if await CheckInTick.record(checkInID: checkIn, day: day, at: min(at, now)) {
                NotificationResponder.shared.ledgerTicks += 1
            }
            refresh()
            return replying(WatchReply(page: sent))
        case .press(let button, let checkIn, let day, let at):
            // Waits in memory for Face ID, as it does when it is pressed on the phone.
            NotificationResponder.shared.pendingCheckIn = CheckInResponse(
                checkInID: checkIn, day: day, action: CheckInScheduler.Action(rawValue: button.action), at: min(at, now))
            return WatchReply(words: WatchReply.finishOnYourPhone)
        case .ticks(let ticks):
            heldTicks = ticks
            takeHeldTicks()
            refresh()
            return replying(WatchReply(page: sent))
        case .question(let words):
            guard let words = WatchRules.said(words) else { return WatchReply() }
            return await answer(question: words, settings: settings, now: now)
        case .keep(let words):
            guard let words = WatchRules.said(words) else { return WatchReply() }
            return WatchReply(words: keep(words, now: now))
        }
    }

    /// An answer with something of the family's in it is a send like any other.
    private func replying(_ reply: WatchReply) -> WatchReply {
        if reply.page?.empty == nil, reply.page != nil || reply.words != nil { count(Date()) }
        return reply
    }

    /// The page as it is this moment, without the wait.
    private func refresh() {
        if let model, model.state == .unlocked { model.syncWatch() } else { syncWhileLocked() }
    }

    /// What's on and what's left to do, read as Siri's "What's on today" reads it. Anything else goes to the phone's
    /// own box, where whatever it leads to waits for a tap (rule 4).
    private func answer(question words: String, settings: LockScreenSettings, now: Date) async -> WatchReply {
        // True while the phone is unlocked, and for a moment after.
        let phoneUnlocked = UIApplication.shared.isProtectedDataAvailable
        if let question = WatchRules.question(words, settings: settings, phoneUnlocked: phoneUnlocked, now: now, calendar: .current) {
            let store = EKEventStore()
            switch question.about {
            case .events where CalendarReader.allowed:
                let events = settings.withOwners(CalendarReader.events(
                    store: store, from: question.days.start, to: question.days.end, personTags: settings.personTags,
                    hidden: settings.hidden, leavingOut: settings.onlyMe))
                return replying(WatchReply(words: WatchRules.words(question, events: events, settings: settings, now: now, calendar: .current),
                                           aloud: settings.watch?.speaks == true))
            case .toDo where ReminderReader.allowed:
                let reminders = await ReminderReader.current(store: store, personTags: settings.personTags, now: now, leavingOut: settings.onlyMe)
                return replying(WatchReply(words: WatchRules.words(question, reminders: reminders, settings: settings, now: now, calendar: .current),
                                           aloud: settings.watch?.speaks == true))
            case .events, .toDo: break
            }
        }
        // The phone may have no brain to ask, and says so while it can be known (rule 12).
        if let model, model.state == .unlocked, !model.brainAvailable(for: .ask) {
            return WatchReply(words: "Your phone has no AI to answer that. Ask what's on, or what's left to do.")
        }
        // In memory only until Inglenook is unlocked, as a phrase from Siri is. One already waiting is asked with it.
        let before = IntentInbox.shared.pendingAsk.flatMap { $0.feature == .ask && !$0.prompt.isEmpty ? $0.prompt : nil }
        IntentInbox.shared.pendingAsk = HandedAsk([before, words].compactMap { $0 }.joined(separator: "\n"), for: .ask)
        return WatchReply(words: WatchReply.onYourPhone)
    }

    /// Sealed to Capture's key, as the "Save for Inglenook" Shortcuts action does, and read once Inglenook is unlocked.
    private func keep(_ words: String, now: Date) -> String {
        guard let root = CaptureInboxLocation.root else { return QuietInbox.Refusal.notWritten.message }
        return QuietInboxFolder(root: root).put(text: words, now: now)?.message ?? "Saved for Inglenook."
    }

    /// Ticks things off the list, once the vault is open to do it in.
    func takeHeldTicks() {
        guard let model, model.state == .unlocked, !heldTicks.isEmpty else { return }
        let bought = WatchRules.ticked(heldTicks, in: model.vault.shoppingForWatch, choices: model.vault.app.watch)
        heldTicks = []
        guard !bought.isEmpty else { return }
        model.setMeals { book in
            for id in bought { book.list.tick(id) }
        }
    }

    // MARK: WatchConnectivity, which calls from a thread of its own

    /// Reads how things stand, then brings the watch up to date.
    private func lineChanged() {
        let session = WCSession.default
        isOpen = session.activationState == .activated
        isPaired = isOpen && session.isPaired
        isInstalled = isOpen && session.isWatchAppInstalled
        guard isOpen else { return }
        // What the watch was last sent, which iOS keeps for it: after a launch, or when another watch is put on.
        let last = (session.applicationContext[WatchTalk.key] as? Data).flatMap { WatchTalk.decode(WatchPage.self, from: $0) }
        sent = last
        isShowing = last.map { $0.empty == nil } ?? false
        refresh()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in WatchLink.shared.lineChanged() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Another watch was put on, or this one was unpaired, which erases it.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    /// The watch app was added or taken off, a complication was chosen, or the watch was unpaired.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in WatchLink.shared.lineChanged() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void) {
        let back = SendBack(reply: replyHandler)
        Task { @MainActor in
            let reply = await WatchLink.shared.answer(messageData)
            back.reply(WatchTalk.encode(reply) ?? Data())
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo[WatchTalk.key] as? Data else { return }
        Task { @MainActor in _ = await WatchLink.shared.answer(data, queued: true) }
    }

    /// WatchConnectivity's answer block, carried across to the main actor and called once.
    private struct SendBack: @unchecked Sendable {
        let reply: (Data) -> Void
    }
}
#endif
