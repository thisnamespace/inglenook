import Foundation
import InglenookCore

/// Who reads an answer aloud.
enum SpokenVoice: Equatable {
    /// One of Apple's voices on the device: the one saved, or the best for the language with nil.
    case system(identifier: String?)
    /// A voice made in Settings, Voice, spoken by the bundled model. `fallback` is the Apple voice saved
    /// beside it, for when the model can't speak.
    case made(MadeVoice, fallback: String?)
}

extension VoiceSettings {
    /// The voice chosen in Settings, Voice. With nothing chosen, Emma or Heart by the device's language,
    /// and Apple's best voice where the model can't run (design pass, round 2, item 2).
    var spoken: SpokenVoice {
        readingVoice(language: VoiceLibrary.language).map { .made($0, fallback: identifier) } ?? .system(identifier: identifier)
    }
}

/// Something that reads text aloud on the device. Nothing it says leaves the device.
@MainActor
protocol SpeechEngine: AnyObject {
    /// Speaks the text. `done` is called once: true when it has been heard to the end, false when this
    /// engine couldn't speak it and nothing was heard, so another can. Not called after `stop()`.
    func speak(_ text: String, voice: SpokenVoice, done: @escaping @MainActor (Bool) -> Void)
    func stop()
}

/// Reads answers aloud. A made voice is spoken by the bundled model (`KokoroSpeechEngine`); if the
/// model isn't in the app, this device is too slow for it, or it fails before a word is heard,
/// Apple's voice says the answer instead, quietly. Apple's voices are still a choice of their own.
@MainActor
final class AnswerSpeaker {
    static let shared = AnswerSpeaker()
    private let apple = AppleSpeechEngine()
    private let kokoro = KokoroSpeechEngine.shared
    /// Goes up with every answer and every stop, so a late fallback from an earlier answer does nothing.
    private var generation = 0

    /// Called when an answer has been read out in full, so a hands-free conversation can listen again.
    var onFinish: (() -> Void)? {
        didSet { VoicePresence.shared.handsFree = onFinish != nil }
    }

    /// With the voice chosen in Settings, Voice.
    func speak(_ text: String, voice settings: VoiceSettings) {
        speak(text, voice: settings.spoken)
    }

    /// With one of Apple's voices: the one saved in the vault, or nil for the best one installed.
    func speak(_ text: String, voice identifier: String? = nil) {
        speak(text, voice: .system(identifier: identifier))
    }

    func speak(_ text: String, voice: SpokenVoice) {
        stop()
        let generation = generation
        let finished: @MainActor (Bool) -> Void = { [weak self] _ in
            guard let self, generation == self.generation else { return }
            self.onFinish?()
        }
        guard case .made = voice else {
            apple.speak(text, voice: voice, done: finished)
            return
        }
        kokoro.speak(text, voice: voice) { [weak self] spoke in
            guard let self, generation == self.generation else { return }
            if spoke {
                finished(true)
            } else {
                self.apple.speak(text, voice: voice, done: finished)
            }
        }
    }

    func stop() {
        generation += 1
        kokoro.stop()
        apple.stop()
    }

    /// Loads the model ahead of the first answer, so it isn't loaded on Speak.
    func prepare() {
        kokoro.prepare()
    }
}
