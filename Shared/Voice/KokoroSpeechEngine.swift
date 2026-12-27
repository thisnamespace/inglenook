import AVFoundation
import CoreML
import Foundation
import InglenookCore
import InglenookSpeech
import NaturalLanguage
#if os(iOS)
import UIKit
#endif

// Speaks a made voice with Kokoro-82M (hexgrad, Apache-2.0), bundled in the app as soniqo's Core ML
// conversion (Apache-2.0) by scripts/fetch-voice-model.sh. The model, the voices and the dictionaries
// are files in the app: nothing is fetched, and nothing said leaves the device (rules 1 and 2). The
// model was compiled before it was bundled, so no code is made while the app runs (rule 5).
//
// The way the model is called (its inputs, the random phases, reading back only the samples it says
// it made) follows soniqo/speech-swift's KokoroTTS (Apache-2.0, Copyright soniqo); the code is ours.

/// The files `scripts/fetch-voice-model.sh` puts in `VoiceModel/`, which project.yml copies into the app.
struct KokoroFiles {
    let folder: URL

    /// Nil when the app was built without the model: Apple's voice speaks instead.
    init?(bundle: Bundle = .main) {
        guard let folder = bundle.url(forResource: "VoiceModel", withExtension: nil) else { return nil }
        self.folder = folder
        let needed = [model, vocabulary, british, american] + BuiltInVoice.allCases.map(voice)
        guard needed.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { return nil }
    }

    var model: URL { folder.appendingPathComponent("kokoro_5s.mlmodelc", isDirectory: true) }
    var vocabulary: URL { folder.appendingPathComponent("vocab_index.json") }
    var british: URL { folder.appendingPathComponent("dictionaries/gb_gold.json") }
    var american: URL { folder.appendingPathComponent("dictionaries/us_gold.json") }
    var guessEncoder: URL { folder.appendingPathComponent("G2PEncoder.mlmodelc", isDirectory: true) }
    var guessDecoder: URL { folder.appendingPathComponent("G2PDecoder.mlmodelc", isDirectory: true) }
    var guessVocabulary: URL { folder.appendingPathComponent("g2p_vocab.json") }
    func voice(_ voice: BuiltInVoice) -> URL { folder.appendingPathComponent("voices/\(voice.rawValue).json") }

    /// A private voice's row (see the top of MadeVoice.swift): read only in a debug build, so a release
    /// build never offers one even if a file slipped in. `scripts/private-voices.sh` stops that too.
    func privateRow(_ kind: MadeVoice.Kind) -> URL? {
        #if DEBUG
        guard let name = kind.privateFile else { return nil }
        let url = folder.appendingPathComponent("private/\(name).json")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
        #else
        return nil
        #endif
    }

    /// A `{"embedding": [256 numbers]}` file, as `voices/bf_emma.json` is.
    static func row(at url: URL) throws -> [Float] {
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        guard let numbers = object?["embedding"] as? [Double], numbers.count == 256 else { throw KokoroError.noVoice }
        return numbers.map(Float.init)
    }
}

enum KokoroError: Error {
    case notInApp, tooSlow, missingOutput, noVoice
}

/// The loaded model, its words and its voices. Used by one task at a time, from `KokoroSpeechEngine`.
final class KokoroModel: @unchecked Sendable {
    static let sampleRate = 24_000.0
    /// This conversion takes 128 ids a pass and makes at most 5 s of sound.
    static let inputSlots = 128
    static let outputSamples = 120_000
    /// About 10.5 ids a second at pace 1, so a pass of 50 stays inside 5 s with room to spare.
    static let idsPerPass = 50

    private let model: MLModel
    let phonemizer: Phonemizer
    let vocabulary: SpeechVocabulary
    let styles: [BuiltInVoice: [Float]]
    private let lock = NSLock()

    init(files: KokoroFiles) throws {
        let configuration = MLModelConfiguration()
        // The Neural Engine and the CPU, not the GPU, until measured otherwise (the plan, step 5).
        configuration.computeUnits = .cpuAndNeuralEngine
        model = try MLModel(contentsOf: files.model, configuration: configuration)
        vocabulary = try SpeechVocabulary(json: Data(contentsOf: files.vocabulary))
        let british = try Pronunciations(json: Data(contentsOf: files.british))
        let american = try Pronunciations(json: Data(contentsOf: files.american))
        phonemizer = Phonemizer(british: british, american: american, guesser: WordGuessModel(files: files))
        var styles: [BuiltInVoice: [Float]] = [:]
        for voice in BuiltInVoice.allCases { styles[voice] = try KokoroFiles.row(at: files.voice(voice)) }
        self.styles = styles
        // A private row that won't read is left out, and its voice falls back as if it weren't there.
        var privateRows: [MadeVoice.Kind: [Float]] = [:]
        for kind in MadeVoice.Kind.allCases {
            if let url = files.privateRow(kind), let row = try? KokoroFiles.row(at: url) { privateRows[kind] = row }
        }
        self.privateRows = privateRows
    }

    /// The private voices' rows in this build, by kind. Always empty in a release build.
    let privateRows: [MadeVoice.Kind: [Float]]

    /// One part of an answer. A greeting is said as if a word follows and cut in the quiet gap before
    /// that word, so it is said whole with no whispered end (`SpokenPart.carried`); without a gap it
    /// is said alone. A few greetings are kept in memory, never on disk, so they aren't made each time.
    func say(_ part: SpokenPart, style: [Float], speed: Double) -> [Float]? {
        guard let carried = part.carried else { return try? render(tokens: part.tokens, style: style, speed: speed) }
        let key = GreetingKey(tokens: carried, style: style, speed: speed)
        if let kept = greetingsLock.withLock({ greetings[key] }) { return kept }
        guard let said = try? render(tokens: carried, style: style, speed: speed) else { return nil }
        guard let cut = SpeechTail.cutAtGap(said, sampleRate: Self.sampleRate) else {
            return try? render(tokens: part.tokens, style: style, speed: speed)
        }
        let greeting = Array(said[..<cut])
        greetingsLock.withLock {
            if greetings.count >= Self.mostGreetings { greetings.removeAll() }
            greetings[key] = greeting
        }
        return greeting
    }

    private struct GreetingKey: Hashable {
        let tokens: [Int]
        let style: [Float]
        let speed: Double
    }

    private static let mostGreetings = 16
    private var greetings: [GreetingKey: [Float]] = [:]
    private let greetingsLock = NSLock()

    /// The most ids a pass may take at this pace, boundaries included.
    static func limit(pace: Double) -> Int {
        min(inputSlots, Int(Double(idsPerPass) * min(1, pace)))
    }

    /// One pass: the ids for a phrase in, the sound out, at 24 kHz.
    func render(tokens: [Int], style: [Float], speed: Double) throws -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        let count = min(tokens.count, Self.inputSlots)
        let ids = try MLMultiArray(shape: [1, NSNumber(value: Self.inputSlots)], dataType: .int32)
        let mask = try MLMultiArray(shape: [1, NSNumber(value: Self.inputSlots)], dataType: .int32)
        ids.withUnsafeMutableBufferPointer(ofType: Int32.self) { pointer, _ in
            for index in 0..<Self.inputSlots { pointer[index] = index < count ? Int32(tokens[index]) : 0 }
        }
        mask.withUnsafeMutableBufferPointer(ofType: Int32.self) { pointer, _ in
            for index in 0..<Self.inputSlots { pointer[index] = index < count ? 1 : 0 }
        }
        let reference = try MLMultiArray(shape: [1, 256], dataType: .float32)
        reference.withUnsafeMutableBufferPointer(ofType: Float.self) { pointer, _ in
            for index in 0..<256 { pointer[index] = index < style.count ? style[index] : 0 }
        }
        let phases = try MLMultiArray(shape: [1, 9], dataType: .float32)
        phases.withUnsafeMutableBufferPointer(ofType: Float.self) { pointer, _ in
            for index in 0..<9 { pointer[index] = Float.random(in: 0..<1) }
        }
        let pace = try MLMultiArray(shape: [1], dataType: .float32)
        pace.withUnsafeMutableBufferPointer(ofType: Float.self) { pointer, _ in pointer[0] = Float(speed) }

        let input = try MLDictionaryFeatureProvider(dictionary: [
            "input_ids": MLFeatureValue(multiArray: ids),
            "attention_mask": MLFeatureValue(multiArray: mask),
            "ref_s": MLFeatureValue(multiArray: reference),
            "random_phases": MLFeatureValue(multiArray: phases),
            "speed": MLFeatureValue(multiArray: pace),
        ])
        let output = try model.prediction(from: input)
        guard let audio = output.featureValue(for: "audio")?.multiArrayValue,
              let length = output.featureValue(for: "audio_length_samples")?.multiArrayValue else {
            throw KokoroError.missingOutput
        }
        let made = min(max(0, length[0].intValue), audio.count)
        var samples = [Float](repeating: 0, count: made)
        if audio.dataType == .float32 {
            audio.withUnsafeBufferPointer(ofType: Float.self) { pointer in
                for index in 0..<made { samples[index] = min(1, max(-1, pointer[index])) }
            }
        } else {
            for index in 0..<made { samples[index] = min(1, max(-1, audio[index].floatValue)) }
        }
        return samples
    }
}

/// Guesses the sounds of a word in no dictionary with the small model bundled beside Kokoro (a BART
/// model, Apache-2.0). Its answers are American; `Phonemizer` makes them British where it should.
final class WordGuessModel: WordGuesser, @unchecked Sendable {
    private let encoder: MLModel
    private let decoder: MLModel
    private let letters: [String: Int]
    private let sounds: [Int: String]
    private let start: Int, end: Int, unknown: Int
    private let lock = NSLock()

    init?(files: KokoroFiles) {
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        guard let encoder = try? MLModel(contentsOf: files.guessEncoder, configuration: configuration),
              let decoder = try? MLModel(contentsOf: files.guessDecoder, configuration: configuration),
              let data = try? Data(contentsOf: files.guessVocabulary),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let letters = object["grapheme_to_id"] as? [String: Int],
              let sounds = object["id_to_phoneme"] as? [String: String] else { return nil }
        self.encoder = encoder
        self.decoder = decoder
        self.letters = letters
        self.sounds = Dictionary(uniqueKeysWithValues: sounds.compactMap { key, value in Int(key).map { ($0, value) } })
        start = object["bos_token_id"] as? Int ?? 1
        end = object["eos_token_id"] as? Int ?? 2
        unknown = letters["<unk>"] ?? 3
    }

    func sounds(for word: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        let ids = [start] + word.map { letters[String($0)] ?? letters[String($0).lowercased()] ?? unknown } + [end]
        guard ids.count <= 64, let hidden = try? encode(ids) else { return nil }
        var said = [start]
        for _ in 0..<32 {
            guard let next = try? decodeStep(said, hidden: hidden), next != end else { break }
            said.append(next)
        }
        let result = said.dropFirst().compactMap { sounds[$0] }.filter { !$0.hasPrefix("<") }.joined()
        return result.isEmpty ? nil : result
    }

    private func encode(_ ids: [Int]) throws -> MLMultiArray {
        let input = try MLMultiArray(shape: [1, NSNumber(value: ids.count)], dataType: .int32)
        input.withUnsafeMutableBufferPointer(ofType: Int32.self) { pointer, _ in
            for (index, id) in ids.enumerated() { pointer[index] = Int32(id) }
        }
        let output = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: ["input_ids": MLFeatureValue(multiArray: input)]))
        guard let hidden = output.featureValue(for: "encoder_hidden_states")?.multiArrayValue else { throw KokoroError.missingOutput }
        return hidden
    }

    /// The most likely next sound, given the sounds so far.
    private func decodeStep(_ said: [Int], hidden: MLMultiArray) throws -> Int {
        let length = said.count
        let ids = try MLMultiArray(shape: [1, NSNumber(value: length)], dataType: .int32)
        let positions = try MLMultiArray(shape: [1, NSNumber(value: length)], dataType: .int32)
        let mask = try MLMultiArray(shape: [1, NSNumber(value: length), NSNumber(value: length)], dataType: .float32)
        ids.withUnsafeMutableBufferPointer(ofType: Int32.self) { pointer, _ in
            for (index, id) in said.enumerated() { pointer[index] = Int32(id) }
        }
        positions.withUnsafeMutableBufferPointer(ofType: Int32.self) { pointer, _ in
            for index in 0..<length { pointer[index] = Int32(index) }
        }
        mask.withUnsafeMutableBufferPointer(ofType: Float.self) { pointer, _ in
            for row in 0..<length {
                for column in 0..<length { pointer[row * length + column] = column <= row ? 0 : -Float.greatestFiniteMagnitude }
            }
        }
        let output = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
            "decoder_input_ids": MLFeatureValue(multiArray: ids),
            "encoder_hidden_states": MLFeatureValue(multiArray: hidden),
            "position_ids": MLFeatureValue(multiArray: positions),
            "causal_mask": MLFeatureValue(multiArray: mask),
        ]))
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue,
              let size = logits.shape.last?.intValue else { throw KokoroError.missingOutput }
        let offset = (length - 1) * size
        var best = 0
        var bestValue = -Float.infinity
        for index in 0..<size {
            let value = logits[offset + index].floatValue
            if value > bestValue {
                bestValue = value
                best = index
            }
        }
        return best
    }
}

/// What each word is doing, from Apple's NaturalLanguage, so "record" and "live" are said right.
enum WordTagger {
    static func tags(for text: String) -> [WordTag?] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = text
        var found: [(String, WordTag?)] = []
        tagger.enumerateTags(in: text.startIndex..<text.endIndex, unit: .word, scheme: .lexicalClass,
                             options: [.omitWhitespace, .omitPunctuation]) { tag, range in
            let mapped: WordTag? = switch tag {
            case .noun?: .noun
            case .verb?: .verb
            case .adjective?: .adjective
            case .adverb?: .adverb
            case .determiner?: .determiner
            default: nil
            }
            found.append((text[range].lowercased(), mapped))
            return true
        }
        // In the order Phonemizer counts words; a word the tagger split differently gets no tag.
        var cursor = 0
        return Phonemizer.words(in: text).map { word in
            let lower = word.lowercased()
            guard let match = found[cursor...].firstIndex(where: { $0.0 == lower }) else { return nil }
            cursor = match + 1
            return found[match].1
        }
    }
}

/// Speaks a `MadeVoice` with the bundled model: its voices mixed, at its pace, raised or lowered to its
/// pitch, phrase by phrase with the pauses a person leaves (`SpokenPlan`). Falls back, by answering
/// `done(false)`, when the model isn't in the app, the device is too slow, or nothing could be said.
@MainActor
final class KokoroSpeechEngine: SpeechEngine {
    static let shared = KokoroSpeechEngine()

    private enum State {
        case idle
        case loading(Task<KokoroModel?, Never>)
        case ready(KokoroModel)
        case unavailable
    }

    private var state = State.idle
    /// One slow start, such as while Inglenook opens, used to rule the model out until it was next
    /// opened, and Apple's voice spoke instead. Now it is tried again after a minute, up to three times.
    private var slowStarts = 0
    private var tryAgain: Date?
    private static let mostSlowStarts = 3
    private let player = KokoroPlayback()
    private var speaking: Task<Void, Never>?
    private var generation = 0
    #if os(iOS)
    private var memoryWarnings: NSObjectProtocol?
    #endif

    /// Phones with less memory than this are too slow for the model (answer 59).
    private static let leastMemory: UInt64 = 3_500_000_000
    /// Making a second of speech may take at most this long, or Apple's voice speaks on this device.
    nonisolated private static let slowestPerSecond = 0.5

    private init() {
        #if os(iOS)
        memoryWarnings = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in KokoroSpeechEngine.shared.unload() }
        }
        #endif
    }

    /// Whether the model is in this build of the app at all.
    static var isInApp: Bool { KokoroFiles() != nil }

    /// The private voices whose files are in this build ("Family voice 1" and "Family voice 2").
    /// Always empty in a release build.
    static var privateVoicesFound: Set<MadeVoice.Kind> {
        guard let files = KokoroFiles() else { return [] }
        return Set(MadeVoice.Kind.allCases.filter { files.privateRow($0) != nil })
    }

    /// The voices Settings and Make a voice offer: the starters, then each private voice in this build.
    static var offeredVoices: [MadeVoice] { MadeVoice.offered(found: privateVoicesFound) }

    /// Whether the model can speak on this device: in the app, with memory enough, and not found too
    /// slow. Before the first answer it is a guess; `runs()` knows.
    var mightRun: Bool {
        if case .unavailable = state { return false }
        return Self.isInApp && ProcessInfo.processInfo.physicalMemory >= Self.leastMemory
    }

    /// Loads the model if need be, and answers whether it speaks on this device.
    func runs() async -> Bool {
        await model() != nil
    }

    /// Loads the model in the background, once, and times one short phrase to see this device is quick enough.
    func prepare() {
        if case .unavailable = state, let due = tryAgain, due <= Date() {
            tryAgain = nil
            state = .idle
        }
        guard case .idle = state else { return }
        guard ProcessInfo.processInfo.physicalMemory >= Self.leastMemory, let files = KokoroFiles() else {
            state = .unavailable
            return
        }
        let loading = Task.detached(priority: .userInitiated) { () -> KokoroModel? in
            let model: KokoroModel
            do { model = try KokoroModel(files: files) } catch {
                #if DEBUG
                print("[voice] the model didn't load: \(error)")
                #endif
                return nil
            }
            guard let style = model.styles[.emma] else { return nil }
            let tokens = model.vocabulary.tokens(for: "həlˈQ.")
            let started = Date()
            guard let warm = try? model.render(tokens: tokens, style: style, speed: 1), !warm.isEmpty else { return nil }
            let took = Date().timeIntervalSince(started)
            let seconds = Double(warm.count) / KokoroModel.sampleRate
            // The first pass pays for Core ML's set-up, and the next may share the phone with an app
            // still opening, so the best of up to four more is what counts.
            var second = TimeInterval.infinity
            for _ in 0..<4 where second > seconds * Self.slowestPerSecond {
                let again = Date()
                _ = try? model.render(tokens: tokens, style: style, speed: 1)
                second = min(second, Date().timeIntervalSince(again))
            }
            #if DEBUG
            print("[voice] warm-up: \(String(format: "%.2f", took)) s then \(String(format: "%.2f", second)) s for \(String(format: "%.2f", seconds)) s of sound")
            // "-InglenookVoiceAnySpeed", debug only: a simulator has no Neural Engine, so it fails the
            // speed check; this lets the model speak there anyway, to hear it.
            if ProcessInfo.processInfo.arguments.contains("-InglenookVoiceAnySpeed") { return model }
            #endif
            return min(took, second) <= seconds * Self.slowestPerSecond ? model : nil
        }
        state = .loading(loading)
        Task {
            let model = await loading.value
            guard case .loading = state else { return }
            if let model {
                state = .ready(model)
            } else {
                state = .unavailable
                slowStarts += 1
                tryAgain = slowStarts < Self.mostSlowStarts ? Date().addingTimeInterval(60) : nil
            }
        }
    }

    /// Lets the memory go, after a memory warning. The next answer loads it again.
    func unload() {
        stop()
        if case .ready = state { state = .idle }
    }

    private func model() async -> KokoroModel? {
        prepare()
        switch state {
        case .ready(let model): return model
        case .loading(let task): return await task.value
        case .idle, .unavailable: return nil
        }
    }

    func speak(_ text: String, voice spoken: SpokenVoice, done: @escaping @MainActor (Bool) -> Void) {
        stop()
        guard case .made(let chosen, _) = spoken else {
            done(false)
            return
        }
        // Too slow a minute ago: Apple's voice says this one, and the model has another go meanwhile.
        if case .unavailable = state {
            prepare()
            done(false)
            return
        }
        generation += 1
        let generation = generation
        #if DEBUG
        let asked = Date()
        #endif
        speaking = Task { [weak self] in
            guard let self else { return }
            // A private voice whose file is gone, or a Robot, speaks as Crisp and cheerful.
            guard let model = await self.model() else {
                if generation == self.generation { done(false) }
                return
            }
            let voice = chosen.speaking(with: Set(model.privateRows.keys))
            guard let style = voice.style(from: model.styles, privateRows: model.privateRows),
                  generation == self.generation else {
                if generation == self.generation { done(false) }
                return
            }
            let styleRules = SpeakingStyle.of(voice)
            let pace = voice.pace
            let parts = await Task.detached(priority: .userInitiated) {
                SpokenPlan.parts(of: text, accent: voice.accent, style: styleRules, phonemizer: model.phonemizer,
                                 vocabulary: model.vocabulary, limit: KokoroModel.limit(pace: pace),
                                 tagger: WordTagger.tags(for:))
            }.value
            guard !parts.isEmpty, generation == self.generation else {
                if generation == self.generation { done(parts.isEmpty) }
                return
            }
            #if os(iOS)
            try? await AudioSessionSwitch.activate(.playback, mode: .spokenAudio, options: .duckOthers)
            #endif
            VoicePresence.shared.startedSpeaking()
            self.player.prepare(pitch: voice.pitch)
            var played = false
            for (index, part) in parts.enumerated() {
                let rendered = await Task.detached(priority: .userInitiated) { () -> [Float]? in
                    guard var samples = model.say(part, style: style, speed: pace) else { return nil }
                    SpeechTail.finish(&samples, sampleRate: KokoroModel.sampleRate, ending: part.ending)
                    let quiet = SpeechTail.silenceToAdd(after: samples, pause: part.pause, sampleRate: KokoroModel.sampleRate)
                    return samples + [Float](repeating: 0, count: quiet)
                }.value
                guard generation == self.generation, !Task.isCancelled else { return }
                guard let rendered, !rendered.isEmpty, self.player.schedule(rendered, last: index == parts.count - 1, finished: { [weak self] in
                    guard let self, generation == self.generation else { return }
                    self.finish(spoke: true, done: done)
                }) else {
                    // Nothing heard yet: Apple's voice says it all. Part-way: what was said stands.
                    self.finish(spoke: played, done: done)
                    return
                }
                #if DEBUG
                if !played { print("[voice] first sound scheduled \(String(format: "%.2f", Date().timeIntervalSince(asked))) s after Speak, \(parts.count) parts") }
                #endif
                played = true
            }
        }
    }

    private func finish(spoke: Bool, done: @escaping @MainActor (Bool) -> Void) {
        stop()
        #if os(iOS)
        if spoke { AudioSessionSwitch.deactivate() }
        #endif
        done(spoke)
    }

    func stop() {
        generation += 1
        speaking?.cancel()
        speaking = nil
        player.stop()
        VoicePresence.shared.stoppedSpeaking()
    }
}

/// Plays the model's sound through a pitch shifter, and measures how loud it is as it plays so the
/// speaking mark follows it. The audio stays in memory and is never written to disk.
@MainActor
private final class KokoroPlayback {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let pitch = AVAudioUnitTimePitch()
    private let format = AVAudioFormat(standardFormatWithSampleRate: KokoroModel.sampleRate, channels: 1)!
    private var connected = false

    init() {
        engine.attach(player)
        engine.attach(pitch)
    }

    /// A pitch of 1.08 is about 133 cents up; 0.92 about 144 down.
    func prepare(pitch value: Double) {
        pitch.pitch = Float(1200 * log2(max(0.5, min(2, value))))
        pitch.rate = 1
    }

    private func connect() throws {
        guard !connected else { return }
        let measure = Self.meter()
        #if os(iOS)
        try engine.connectNode(player, to: pitch, format: format)
        try engine.connectNode(pitch, to: engine.mainMixerNode, format: format)
        try pitch.installTapReportingErrors(onBus: 0, bufferSize: 1024, format: nil, block: measure)
        #else
        engine.connect(player, to: pitch, format: format)
        engine.connect(pitch, to: engine.mainMixerNode, format: format)
        pitch.installTap(onBus: 0, bufferSize: 1024, format: nil, block: measure)
        #endif
        connected = true
    }

    /// Queues one phrase and its pause. False if it couldn't be played.
    func schedule(_ samples: [Float], last: Bool, finished: @escaping @MainActor @Sendable () -> Void) -> Bool {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return false }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        do {
            try connect()
            if !engine.isRunning {
                engine.prepare()
                try engine.start()
            }
        } catch {
            return false
        }
        if last {
            player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack, completionHandler: Self.whenPlayed(finished))
        } else {
            player.scheduleBuffer(buffer)
        }
        if !player.isPlaying {
            #if os(iOS)
            do { try player.playAudio() } catch { return false }
            #else
            player.play()
            #endif
        }
        return true
    }

    func stop() {
        player.stop()
        if engine.isRunning { engine.stop() }
    }

    nonisolated private static func whenPlayed(_ finished: @escaping @MainActor @Sendable () -> Void) -> @Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void {
        { @Sendable _ in Task { @MainActor in finished() } }
    }

    /// Made away from the main actor: the engine calls it on its own audio thread.
    nonisolated private static func meter() -> AVAudioNodeTapBlock {
        { buffer, _ in
            let level = KokoroPlayback.level(of: buffer)
            Task { @MainActor in VoicePresence.shared.heard(level) }
        }
    }

    nonisolated private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        for index in 0..<count { sum += samples[index] * samples[index] }
        return SpeechPacing.level(rms: Double((sum / Float(count)).squareRoot()))
    }
}
