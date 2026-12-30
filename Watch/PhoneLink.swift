import AVFoundation
import Foundation
import Observation
import WatchKit
import WidgetKit
@preconcurrency import WatchConnectivity

/// The watch's end of the line to its own iPhone. It holds what the phone last sent (`WatchShelf`), says what was
/// tapped, and asks. It decides nothing about what may show: the phone has done that already.
@MainActor @Observable
final class PhoneLink: NSObject, WCSessionDelegate {
    static let shared = PhoneLink()

    private(set) var shelf = ShelfStore.load()
    /// What the phone answered. In memory only, and gone as soon as the wrist goes down.
    private(set) var said: String?
    private(set) var isAsking = false

    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    /// watchOS woke the app to take something in, and is waiting to be told that it has.
    @ObservationIgnored private var backgroundTasks: [WKWatchConnectivityRefreshBackgroundTask] = []

    func start() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// In front again: drops a page that has run out, says what the phone hasn't heard, and asks how the day stands.
    func cameToFront() {
        // The app may have been woken while the watch was locked, when the page couldn't be read.
        if shelf.page == nil { shelf = ShelfStore.load() }
        change { $0.dropIfExpired(now: Date()) }
        sendTicks()
        deliver(.page)
    }

    /// Out of sight: an answer isn't left on the screen or said to an empty room.
    func forgetAnswer() {
        said = nil
        voice.stopSpeaking(at: .immediate)
    }

    // MARK: Tapped

    func finish(_ checkIn: WatchPage.CheckIn) {
        let now = Date()
        change { $0.finish(checkIn, at: now) }
        WKInterfaceDevice.current().play(.success)
        deliver(.done(checkIn: checkIn.checkIn, day: checkIn.day, at: now))
    }

    func toggle(_ item: WatchPage.Item) {
        change { $0.toggle(item, at: Date()) }
        WKInterfaceDevice.current().play(.click)
        sendTicks(evenIfNone: true)
    }

    /// A button on the phone's own notification that waits for Face ID there.
    func press(_ button: WatchButton, checkIn: String, day: String) {
        Task {
            let reply = await Self.send(.press(button, checkIn: checkIn, day: day, at: Date()))
            said = reply?.words ?? WatchReply.finishOnYourPhone
        }
    }

    private func sendTicks(evenIfNone: Bool = false) {
        guard evenIfNone || !shelf.marks.ticks.isEmpty else { return }
        deliver(.ticks(shelf.marks.ticks))
    }

    // MARK: Said

    func ask(_ words: String) { say(.question(words)) }

    func keep(_ words: String) { say(.keep(words)) }

    /// Words go only while the phone is there to take them, and are never kept here.
    private func say(_ ask: WatchAsk) {
        guard !isAsking else { return }
        forgetAnswer()
        isAsking = true
        Task {
            let reply = await Self.send(ask)
            isAsking = false
            said = reply.map { $0.words ?? WatchReply.finishOnYourPhone } ?? WatchReply.away
            guard let reply, reply.aloud, let words = reply.words else { return }
            speak(words)
        }
    }

    private func speak(_ words: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.duckOthers])
        let utterance = AVSpeechUtterance(string: words)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-GB")
        voice.speak(utterance)
    }

    // MARK: The line

    /// Asks the phone, or leaves it in watchOS's queue if it may wait there: ids and times, never a word.
    private func deliver(_ ask: WatchAsk) {
        Task {
            if let reply = await Self.send(ask) {
                if let page = reply.page { take(page) }
            } else if ask.mayWait, WCSession.default.activationState == .activated, let data = WatchTalk.encode(ask) {
                _ = WCSession.default.transferUserInfo([WatchTalk.key: data])
            }
        }
    }

    /// Nil when the phone isn't near, or didn't answer.
    nonisolated private static func send(_ ask: WatchAsk) async -> WatchReply? {
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable, let data = WatchTalk.encode(ask) else { return nil }
        let answer: Data? = await withCheckedContinuation { continuation in
            session.sendMessageData(data, replyHandler: { continuation.resume(returning: $0) },
                                    errorHandler: { _ in continuation.resume(returning: nil) })
        }
        return answer.flatMap { WatchTalk.decode(WatchReply.self, from: $0) }
    }

    private func take(_ page: WatchPage) {
        change { $0.take(page, now: Date()) }
    }

    /// Changes what is held, writes it down and has the complications read it.
    private func change(_ edit: (inout WatchShelf) -> Void) {
        let before = shelf
        edit(&shelf)
        guard shelf != before else { return }
        ShelfStore.save(shelf)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Everything, whether or not it can be read just now.
    private func erase() {
        forgetAnswer()
        shelf = WatchShelf()
        ShelfStore.save(shelf)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Something came from the phone while the app was open or asleep.
    private func received(_ data: Data) {
        if let page = WatchTalk.decode(WatchPage.self, from: data) {
            take(page)
            // Inglenook may have been opened on the phone, so what was ticked off can be taken in now.
            sendTicks()
        }
        finishBackgroundTasks()
    }

    // MARK: Background

    func hold(_ task: WKWatchConnectivityRefreshBackgroundTask) {
        backgroundTasks.append(task)
        finishBackgroundTasks()
        // watchOS says when it has no more to hand over. If it never does, the app doesn't keep it waiting.
        Task {
            try? await Task.sleep(for: .seconds(5))
            finishBackgroundTasks(atOnce: true)
        }
    }

    private func finishBackgroundTasks(atOnce: Bool = false) {
        let session = WCSession.default
        guard atOnce || (session.activationState == .activated && !session.hasContentPending) else { return }
        let done = backgroundTasks
        backgroundTasks = []
        for task in done { task.setTaskCompletedWithSnapshot(false) }
    }

    // MARK: WatchConnectivity, which calls from a thread of its own

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        // The last page, if it came while the app wasn't running.
        let last = session.receivedApplicationContext[WatchTalk.key] as? Data
        Task { @MainActor in
            if let last { PhoneLink.shared.received(last) }
            PhoneLink.shared.deliver(.page)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext[WatchTalk.key] as? Data else { return }
        Task { @MainActor in PhoneLink.shared.received(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        guard let data = userInfo[WatchTalk.key] as? Data else { return }
        Task { @MainActor in PhoneLink.shared.received(data) }
    }

    /// Inglenook was deleted from the phone: nothing of it stays here.
    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) {
        guard !session.isCompanionAppInstalled else { return }
        Task { @MainActor in PhoneLink.shared.erase() }
    }
}
