#if os(iOS)
import InglenookCore
import Observation
import SwiftUI
import UIKit

/// A hands-free conversation, held like a phone call with Inglenook: it carries on across every tab,
/// not just Ask. While it lasts the phone doesn't auto-lock, so Inglenook stays in front and stays
/// unlocked in the usual way. Nothing about locking changes: leaving the app, pressing the side
/// button or Inglenook locking ends the conversation, and the phone locks as normal afterwards.
///
/// To save the battery the screen dims and a dark call screen covers the app after a short time
/// without a touch, and the proximity sensor blanks the screen when the phone is held to the ear.
/// Brightness goes back to where it was whenever the conversation ends.
@MainActor
@Observable
final class HandsFreeCall {
    static let shared = HandsFreeCall()

    /// How long the conversation may sit with nobody listening or speaking, such as when an answer
    /// is stopped part way, before it ends. Keeps the phone from staying awake by mistake.
    static let stallLimit = Duration.seconds(60)

    /// A conversation is going.
    private(set) var isOn = false
    /// The screen is dimmed and the call screen covers the app. `ScreenDimmer` does the dimming.
    var dimmed: Bool { isOn && ScreenDimmer.shared.dimmed }
    /// The microphone, shared with the buttons in Ask's box so they show what's being heard.
    let speech = SpeechInput()

    /// The screen in front has a button of its own that says how the conversation stands and ends it, so
    /// the bar over the tabs isn't there as well.
    var hasOwnButton = false

    /// The mic is turning speech into text in Ask's box. Not a conversation: nothing is sent and
    /// nothing is read aloud. Here because there is one microphone, so starting either ends the other.
    private(set) var dictating = false
    private var dictated: DictatedText?
    private var write: ((String) -> Void)?
    /// How long a pause ends dictation. Longer than a turn's, since you may be thinking.
    static let pauseToEndDictation = Duration.seconds(5)

    private var send: ((String) -> Void)?
    private var watchdog: Task<Void, Never>?

    /// Starts listening. Each pause sends what was said to `send`; the answer is read aloud, then
    /// Inglenook listens again.
    func begin(send: @escaping (String) -> Void) async {
        // First, since iOS's question puts Inglenook out of front for a moment, which ends a conversation.
        await speech.askForMicrophone()
        if dictating { await end() }
        AnswerSpeaker.shared.stop()
        self.send = send
        speech.onPause = { [weak self] in
            Task { await self?.turnOver() }
        }
        // Nothing said: the conversation is over.
        speech.onSilence = { [weak self] in
            Task { await self?.end() }
        }
        AnswerSpeaker.shared.onFinish = { [weak self] in
            guard let self, self.isOn else { return }
            Task {
                await self.speech.start()
                if self.speech.phase != .listening { await self.end() }
            }
        }
        isOn = true
        await speech.start()
        guard speech.phase == .listening else {
            await end()
            return
        }
        stayAwake()
    }

    /// Sends what is said next from the screen now in front, for a conversation begun on another: home's
    /// day and its conversation take each other's place, and one that has gone can't show anything.
    func carryOn(send: @escaping (String) -> Void) {
        if isOn { self.send = send }
    }

    /// Ends the conversation from any tab, and puts the screen back as it was.
    func end() async {
        let wasOn = isOn
        isOn = false
        send = nil
        speech.onPause = nil
        speech.onSilence = nil
        AnswerSpeaker.shared.onFinish = nil
        if wasOn { AnswerSpeaker.shared.stop() }
        // The last words settle as listening stops, so dictation is let go of only after it.
        await speech.stop()
        letGoOfDictation()
        sleepAgain()
    }

    // MARK: Dictation

    /// Turns speech into text after what is already typed. `write` puts the words in the box, and
    /// they stay there until you send them. A second tap, a long pause, typing or Send ends it.
    func dictate(after typed: String, write: @escaping (String) -> Void) async {
        await speech.askForMicrophone()
        await end()
        AnswerSpeaker.shared.stop()
        dictated = DictatedText(before: typed)
        self.write = write
        dictating = true
        speech.onHeard = { [weak self] words in
            guard let self, self.dictating, let shown = self.dictated?.heard(words) else { return }
            self.write?(shown)
        }
        speech.onPause = { [weak self] in self?.endDictationIfStillQuiet() }
        speech.onSilence = { [weak self] in
            Task { await self?.end() }
        }
        await speech.start()
        // Not listening, or let go of while it was starting.
        if speech.phase != .listening || !dictating { await end() }
    }

    /// The box holds other words now, typed or sent: stop, and leave them alone.
    /// Whether the box's words are what dictation or a spoken conversation just put there.
    func wrote(_ text: String) -> Bool {
        isOn || (dictating && dictated?.wasChanged(to: text) == false)
    }

    func boxChanged(to text: String) {
        guard dictating, dictated?.wasChanged(to: text) == true else { return }
        dropDictation()
        Task { await speech.stop() }
    }

    /// Lets go before listening stops, so the last words heard aren't written. For typing over them,
    /// and for a lock, after which nothing may be written to the question.
    func dropDictation() {
        guard dictating else { return }
        letGoOfDictation()
        speech.onPause = nil
        speech.onSilence = nil
    }

    private func letGoOfDictation() {
        dictating = false
        dictated = nil
        write = nil
        speech.onHeard = nil
    }

    private func endDictationIfStillQuiet() {
        let heard = speech.text
        Task { [weak self] in
            try? await Task.sleep(for: Self.pauseToEndDictation)
            guard let self, self.dictating, self.speech.text == heard else { return }
            await self.end()
        }
    }

    /// A touch on the call screen: brightness back, the app back, and the dimming clock restarted.
    func wake() {
        ScreenDimmer.shared.wake()
    }

    // MARK: Turns

    private func turnOver() async {
        let words = speech.text
        await speech.stop()
        send?(words)
    }

    // MARK: The screen

    private func stayAwake() {
        ScreenAwake.hold(.call)
        UIDevice.current.isProximityMonitoringEnabled = true
        ScreenDimmer.shared.hold(.call)
        watchForStall()
    }

    private func sleepAgain() {
        watchdog?.cancel()
        watchdog = nil
        ScreenDimmer.shared.release(.call)
        UIDevice.current.isProximityMonitoringEnabled = false
        // Only this conversation's hold: a Sit with me session or the Board keeps its own.
        ScreenAwake.release(.call)
    }

    /// Ends a conversation that has sat with nobody listening or speaking for `stallLimit`.
    private func watchForStall() {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            var quietSince = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, !Task.isCancelled, self.isOn else { return }
                if self.speech.phase == .listening || VoicePresence.shared.speaking {
                    quietSince = .now
                } else if ContinuousClock.now - quietSince > Self.stallLimit {
                    await self.end()
                    return
                }
            }
        }
    }
}

/// Covers the app while a conversation goes on with the screen dimmed: mostly black, which costs
/// almost nothing on an OLED screen. Shows only the mark, what's being heard and End.
struct HandsFreeCallScreen: View {
    private var call: HandsFreeCall { .shared }
    private var presence: VoicePresence { .shared }

    private var mood: HearthMark.Mood {
        if presence.speaking { return .speaking }
        if call.speech.phase == .listening { return .listening }
        return .idle
    }

    private var status: String {
        switch mood {
        case .speaking: "Inglenook is speaking"
        case .listening: "Listening"
        case .idle: presence.doing ?? "Thinking"
        }
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .onTapGesture { call.wake() }
                .accessibilityHidden(true)
            VStack(spacing: 24) {
                Spacer()
                HearthMark(mood: mood, level: presence.level)
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)
                Text(status)
                    .font(.title3)
                    .foregroundStyle(.white)
                if call.speech.phase == .listening, !call.speech.text.isEmpty {
                    Text(call.speech.text)
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(4)
                        .padding(.horizontal)
                }
                Spacer()
                Button {
                    Task { await call.end() }
                } label: {
                    Label("End conversation", systemImage: "phone.down.fill")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                Button("Show Inglenook") { call.wake() }
                    .foregroundStyle(.white)
                    .padding(.bottom, 32)
            }
            .padding()
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}

/// Shown below every tab while a conversation goes on, like the bar for a call in progress.
struct HandsFreeBar: View {
    let openAsk: () -> Void
    private var call: HandsFreeCall { .shared }

    private var status: String {
        if VoicePresence.shared.speaking { return "Inglenook is speaking" }
        if call.speech.phase == .listening { return "Listening" }
        return VoicePresence.shared.doing ?? "Thinking"
    }

    var body: some View {
        HStack {
            Button(action: openAsk) {
                Label(status, systemImage: "waveform")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Ask")
            Button {
                Task { await call.end() }
            } label: {
                Image(systemName: "phone.down.fill")
                    .accessibilityLabel("End conversation")
            }
            .tint(.red)
        }
        .padding(.horizontal)
    }
}

extension View {
    /// The bar below the tabs and the dimmed call screen, while a hands-free conversation goes on.
    func handsFreeCall(openAsk: @escaping () -> Void) -> some View {
        modifier(HandsFreeCallChrome(openAsk: openAsk))
    }
}

private struct HandsFreeCallChrome: ViewModifier {
    let openAsk: () -> Void
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        bar(content)
            .overlay {
                if HandsFreeCall.shared.dimmed { HandsFreeCallScreen() }
            }
            // Only while Inglenook is in front: a call, Control Centre or the app switcher ends it.
            .onChange(of: scenePhase) { _, phase in
                guard phase != .active else { return }
                HandsFreeCall.shared.dropDictation()
                Task { await HandsFreeCall.shared.end() }
            }
            // Locking replaces the tabs with the lock screen, which ends it too.
            .onDisappear {
                HandsFreeCall.shared.dropDictation()
                Task { await HandsFreeCall.shared.end() }
            }
    }

    private func bar(_ content: Content) -> some View {
        content.tabViewBottomAccessory(isEnabled: HandsFreeCall.shared.isOn && !HandsFreeCall.shared.hasOwnButton) {
            HandsFreeBar(openAsk: openAsk)
        }
    }
}
#endif
