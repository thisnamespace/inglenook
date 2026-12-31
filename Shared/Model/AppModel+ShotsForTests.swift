#if DEBUG
import Foundation
import InglenookCore

// Launch arguments for screenshots of what no tap-free launch could reach: the lock screen, a form
// put back after a lock, and the consent sheet. UI test mode only, where the vault is a throwaway
// one in memory. None of this is in a release build.
extension AppModel {
    /// "-InglenookStartLocked": opens on the lock screen and stays there. The docked Board is only up while
    /// Inglenook is locked, so its seed starts locked too.
    static var startsLockedForTest: Bool {
        #if os(iOS)
        if dockedAtLaunch() != nil { return true }
        #endif
        return ProcessInfo.processInfo.arguments.contains("-InglenookStartLocked")
    }

    /// Runs once the tabs are on screen.
    /// - "-InglenookComeBack event" or "reminder": as after Face ID, with that form part-way
    ///   through when Inglenook locked, and "shopping" with the shopping list in front. It goes through
    ///   `restoreKeptPlace`, as an unlock does. "-InglenookComeBackTo Calendar" is the tab it was on. Without it, none was kept.
    /// - "-InglenookShowConsent": the sheet before the first send to a cloud brain. Use with
    ///   "-InglenookSeedCloudBrain -InglenookOpenTab Ask".
    /// - "-InglenookSeedSpeaking" and "-InglenookSaysToTalk": what a simulator with no voice and no microphone can't do.
    func openForScreenshot() async {
        guard isUITest else { return }
        let arguments = ProcessInfo.processInfo.arguments
        // "-InglenookSpeakSample": "Crisp and cheerful" says one sentence, and the console says how long
        // the first sound took. For checking the bundled voice on a simulator or a phone.
        if arguments.contains("-InglenookSpeakSample"), let crisp = MadeVoice.starters.first(where: { $0.name == "Crisp and cheerful" }) {
            AnswerSpeaker.shared.prepare()
            try? await Task.sleep(for: .seconds(8))
            print("[voice] model in app: \(KokoroSpeechEngine.isInApp)")
            AnswerSpeaker.shared.onFinish = { print("[voice] finished") }
            AnswerSpeaker.shared.speak("Good morning! Now then, swimming is at half past four, and Percy needs her kit.",
                                       voice: .made(crisp, fallback: nil))
        }
        // "-InglenookSeedSpeaking": the controls as while an answer is read out, with no sound, until they stop it.
        if arguments.contains("-InglenookSeedSpeaking") { VoicePresence.shared.startedSpeaking() }
        // "-InglenookSeedPrivateChat": a private chat is open (`PrivateChatSeed`).
        seedPrivateChatIfAsked()
        // "-InglenookSaysToTalk <words>": as if said to home's Talk button, since a simulator hears nothing.
        if let flag = arguments.firstIndex(of: "-InglenookSaysToTalk"), flag + 1 < arguments.count { sayAloud(arguments[flag + 1]) }
        // A sheet opened as the tabs appear is sometimes dropped.
        try? await Task.sleep(for: .seconds(0.7))
        if let flag = arguments.firstIndex(of: "-InglenookComeBack"), flag + 1 < arguments.count {
            let soon = Date().addingTimeInterval(26 * 60 * 60)
            // "nextweek" is one of the forms kept by `KeptTyped`, with a line half typed.
            let typed = arguments[flag + 1] == "nextweek" ? KeptTyped(.nextWeek, title: "Fewer clubs", fields: "Fewer clubs") : nil
            let form: KeptForm = typed.map(KeptForm.typed) ?? (arguments[flag + 1] == "reminder"
                ? .reminder(KeptReminder(existingID: nil, person: "Ella", title: "Pack swimming kit", hasDue: true,
                                         hasTime: true, due: soon, repeats: .never, listID: ""))
                : .event(KeptEvent(existingID: nil, title: "Swimming gala", location: "Leisure centre",
                                   isAllDay: false, start: soon, end: soon.addingTimeInterval(60 * 60),
                                   person: "Ella", calendarID: "")))
            let named = arguments.firstIndex(of: "-InglenookComeBackTo").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            let tab = named.flatMap { StartingPlace(named: $0)?.place }
            let place = arguments[flag + 1] == "shopping" ? KeptPlace(savedAt: Date(), shoppingAt: Date(), tab: tab)
                : KeptPlace(savedAt: Date(), form: form, tab: tab)
            update { $0.keptPlace = place }
            await restoreKeptPlace()
        }
        if arguments.contains("-InglenookShowConsent") {
            try? await requireConsent(from: .ask, settings: vault.brain)
        }
    }
}
#endif
