import Foundation
import InglenookCore

/// Who reads an answer aloud.
enum SpokenVoice: Equatable {
    /// One of Apple's voices on the device: the one saved, or the best for the language with nil.
    case system(identifier: String?)
    /// A voice made in Look and voice, Voice, spoken by the bundled model. `fallback` is the Apple voice saved
    /// beside it, for when the model can't speak.
    case made(MadeVoice, fallback: String?)
}

extension VoiceSettings {
    /// The voice chosen in Look and voice, Voice. With nothing chosen, Emma or Heart by the device's language,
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
    /// How many answers have been read since Inglenook opened, so a voice's phrases take turns.
    private var turn = 0

    /// A few words while an answer is on its way (`wait(_:voice:)`), and the answer if it came meanwhile.
    private var saysWait = false
    private var held: (text: String, voice: SpokenVoice, orPlainly: String?)?

    /// The same for several things said one after another.
    private var heldParts: (() -> Void)?

    /// An answer being read out while it is still being written, and which.
    private var streamed: (id: UUID, stream: SpokenStream, voice: VoiceSettings)?
    /// The last of those that was stopped, so the rest of it isn't read out.
    private var silenced: UUID?

    /// Which of those is a voice's sample, so that leaving its page stops it and never an answer.
    private var sample: Int?

    /// What has been said since the last stop, to tell Inglenook's own voice in the microphone from yours
    /// (`Interruption`). In memory only, and only the last of it.
    private(set) var saying = ""

    /// Called when an answer has been read out in full, so a hands-free conversation can listen again.
    var onFinish: (() -> Void)? {
        didSet { VoicePresence.shared.handsFree = onFinish != nil }
    }

    /// A question to say once the next answer has been said, such as an offer to go back to an earlier
    /// conversation: asked for only then, when what the answer said is known. Used once, unless it sets another as it
    /// is asked, as a story read out moment by moment does. Dropped by a stop.
    var afterwards: (() -> (words: String, voice: VoiceSettings)?)?

    /// The answer has been said in full: what follows it, if anything, and then it is over.
    private func ended() {
        sample = nil
        let next = afterwards
        afterwards = nil
        guard let more = next?() else {
            onFinish?()
            return
        }
        say(more.words, voice: more.voice.spoken) { [weak self] in self?.ended() }
    }

    /// An answer, with the voice chosen in Look and voice, Voice, in that voice's own way of speaking unless
    /// it is switched off there.
    /// - Parameter plainly: true for words that are said as they are: a failure, or a session's prompts.
    func speak(_ text: String, voice settings: VoiceSettings, plainly: Bool = false) {
        // Its question was stopped.
        guard !Task.isCancelled else { return }
        let said = plainly ? (words: text, counts: false) : settings.said(text, turn: turn, language: VoiceLibrary.language)
        if said.counts { turn += 1 }
        speak(said.words, voice: settings.spoken, orPlainly: text)
    }

    /// More of an answer that is still being written: read out from its first whole sentence.
    /// - Parameters:
    ///   - words: everything that may be said so far, from the start.
    ///   - id: which answer, so that stopping it stops the rest of it too.
    func follow(_ words: String, of id: UUID, voice settings: VoiceSettings) {
        guard silenced != id else { return }
        if streamed?.id != id {
            // "I'm searching the web" is finished first.
            if !saysWait { quiet() }
            streamed = (id, SpokenStream(), settings)
        }
        streamed?.stream.add(words)
        sayNext()
    }

    /// The whole answer. Says what is left of one it has been following, or all of it.
    func finish(_ text: String, of id: UUID, voice settings: VoiceSettings) {
        guard silenced != id, !Task.isCancelled else { return }
        guard streamed?.id == id else { return speak(text, voice: settings) }
        // The voice's own way of speaking, less any opening words: the answer has begun by now, and
        // whether they suit it can't be told from its first sentence.
        let own = settings.said(text, turn: turn, language: VoiceLibrary.language)
        if own.counts { turn += 1 }
        streamed?.stream.finish(text, closing: own.words.hasPrefix(text) ? String(own.words.dropFirst(text.count)) : "")
        sayNext()
    }

    private func sayNext() {
        guard !saysWait, let current = streamed else { return }
        if let piece = streamed?.stream.next() {
            say(piece, voice: current.voice.spoken) { [weak self] in
                self?.streamed?.stream.pieceSaid()
                self?.sayNext()
            }
        } else if current.stream.isOver {
            streamed = nil
            ended()
        }
    }

    /// A voice's sample, said its own way.
    func hear(_ text: String, by voice: MadeVoice, fallback: String?) {
        hear(voice.says(text, turn: 0), voice: .made(voice, fallback: fallback), orPlainly: text)
    }

    /// A sample in any voice.
    func hear(_ text: String, voice: SpokenVoice, orPlainly: String? = nil) {
        speak(text, voice: voice, orPlainly: orPlainly)
        markSample(text)
    }

    /// Play sample: the voice that reads answers, as it reads them.
    func hearChosen(_ text: String, voice settings: VoiceSettings) {
        speak(text, voice: settings)
        markSample(text)
    }

    /// What was just begun is a sample. It is stopped if its end is never reported, so nothing is left
    /// saying that Inglenook is speaking.
    private func markSample(_ text: String) {
        let number = generation
        sample = number
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(SpeechPacing.longestSample(of: text)))
            guard let self, self.sample == number else { return }
            self.stopSample()
        }
    }

    /// Stops a sample that is still being said, and nothing else.
    func stopSample() {
        if sample == generation { stop() }
    }

    /// With one of Apple's voices: the one saved in the vault, or nil for the best one installed.
    func speak(_ text: String, voice identifier: String? = nil) {
        speak(text, voice: .system(identifier: identifier))
    }

    /// Several things one after another, as they are, such as headlines. A stop ends them all.
    /// - Parameter began: told which one as it starts, so a question asked over it is about that one.
    func speak(_ parts: [String], voice settings: VoiceSettings, began: @escaping @MainActor (Int) -> Void) {
        // Its question was stopped.
        guard !Task.isCancelled, !parts.isEmpty else { return }
        // "Getting the headlines" is finished first.
        if saysWait {
            heldParts = { [weak self] in self?.sayPart(0, of: parts, voice: settings.spoken, began: began) }
            return
        }
        quiet()
        sayPart(0, of: parts, voice: settings.spoken, began: began)
    }

    private func sayPart(_ index: Int, of parts: [String], voice: SpokenVoice, began: @escaping @MainActor (Int) -> Void) {
        guard parts.indices.contains(index) else { return ended() }
        began(index)
        say(parts[index], voice: voice) { [weak self] in self?.sayPart(index + 1, of: parts, voice: voice, began: began) }
    }

    /// - Parameter orPlainly: what Apple's voice says if the made voice can't speak. The words as written.
    func speak(_ text: String, voice: SpokenVoice, orPlainly: String? = nil) {
        // "I'm searching the web" is finished first, not cut off by the answer.
        if saysWait {
            held = (text, voice, orPlainly)
            return
        }
        quiet()
        say(text, voice: voice, orPlainly: orPlainly) { [weak self] in self?.ended() }
    }

    /// A few words while an answer is on its way. Not an answer: hands-free doesn't listen again after
    /// them, and an answer that comes meanwhile follows them.
    func wait(_ words: String, voice settings: VoiceSettings) {
        guard !saysWait, !VoicePresence.shared.speaking else { return }
        quiet()
        saysWait = true
        say(words, voice: settings.spoken) { [weak self] in
            guard let self else { return }
            self.saysWait = false
            if let parts = self.heldParts {
                self.heldParts = nil
                return parts()
            }
            guard let answer = self.held else { return self.sayNext() }
            self.held = nil
            self.speak(answer.text, voice: answer.voice, orPlainly: answer.orPlainly)
        }
    }

    private func say(_ text: String, voice: SpokenVoice, orPlainly: String? = nil, then: @escaping @MainActor () -> Void) {
        // The one way out for every word Inglenook says, so no other assistant in the room is woken by one.
        let text = OtherAssistants.safeToSay(text), orPlainly = orPlainly.map(OtherAssistants.safeToSay)
        saying = String((saying + " " + text).suffix(1_500))
        let generation = generation
        let finished: @MainActor (Bool) -> Void = { [weak self] _ in
            guard let self, generation == self.generation else { return }
            then()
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
                self.apple.speak(orPlainly ?? text, voice: voice, done: finished)
            }
        }
    }

    /// Stops, and says nothing more of this answer, whether or not it had begun to.
    func silence(_ id: UUID) {
        stop()
        silenced = id
    }

    func stop() {
        afterwards = nil
        quiet()
    }

    /// Stops the voice, for what is said next to follow.
    private func quiet() {
        generation += 1
        saying = ""
        saysWait = false
        held = nil
        heldParts = nil
        if let id = streamed?.id { silenced = id }
        streamed = nil
        kokoro.stop()
        apple.stop()
    }

    /// Loads the model ahead of the first answer, so it isn't loaded on Speak.
    func prepare() {
        kokoro.prepare()
    }
}
