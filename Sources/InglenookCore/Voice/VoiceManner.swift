import Foundation

/// How a voice carries itself when it speaks (Michael, 26 Dec 2026). Warm's two are a brisk, kind and
/// very proper nanny, and a courteous butler with a dry sense of humour. The screen always keeps the
/// plain words.
///
/// It only ever puts a short set phrase before or after an answer. The answer itself is said word for
/// word, so a name, a time, a number, an allergy or a "Shall I" can't be changed by it. Plain code, no
/// brain. The phrases are Inglenook's own, claim nothing about the family, and are never taken from
/// a film, a book or a real person.
public enum VoiceManner: String, Codable, Sendable, CaseIterable, Identifiable {
    /// The words as they are on the screen.
    case plain
    /// The nanny.
    case crisp
    /// The butler.
    case courteous
    case warm
    case calm
    case bright

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .plain: "As written"
        case .crisp: "Brisk and proper"
        case .courteous: "Courteous and dry"
        case .warm: "Warm"
        case .calm: "Unhurried"
        case .bright: "Bright and exact"
        }
    }

    var openers: [String] {
        switch self {
        case .plain: []
        case .crisp: ["Now then,", "Right you are.", "Ears open, please.", "Here we are, then."]
        case .courteous: ["Certainly.", "Very good.", "By all means.", "Of course."]
        case .warm: ["Here you go.", "Of course.", "Let's see."]
        case .calm: ["Well now.", "Let's see.", "Here it is."]
        case .bright: ["Ready.", "Here it is.", "Right away."]
        }
    }

    var closers: [String] {
        switch self {
        case .plain: []
        case .crisp: ["There we are.", "No dawdling.", "Best foot forward.", "On we go."]
        case .courteous: ["Do carry on.", "At your disposal.", "Such is the day.", "Consider yourself briefed."]
        case .warm: ["There you go.", "Take care."]
        case .calm: ["There you have it.", "One thing at a time."]
        case .bright: ["Standing by.", "Ready for the next one."]
        }
    }

    /// A closing phrase that fits what was said, tried before the general ones.
    private var fitting: [(words: Set<String>, phrase: String)] {
        switch self {
        case .plain, .warm, .calm, .bright: []
        case .crisp: [
            (["rain", "rainy", "raining", "showers"], "Umbrellas at the ready."),
            (["swim", "swims", "swimming"], "Towels, and no running."),
            (["bins", "bin", "recycling"], "They won't walk out by themselves."),
            (["birthday", "party"], "Best shoes, I should think."),
            (["bedtime", "bed"], "And teeth, please."),
        ]
        case .courteous: [
            (["rain", "rainy", "raining", "showers"], "An umbrella would be prudent."),
            (["swim", "swims", "swimming"], "I would suggest a towel."),
            (["bins", "bin", "recycling"], "Glamorous work, but there it is."),
            (["birthday", "party"], "Cake seems likely."),
            (["bedtime", "bed"], "An excellent institution."),
        ]
        }
    }

    /// The fitting phrase for an answer, or nil. Never where the answer says no or not: "No rain today"
    /// needs no umbrella.
    private func fittingClose(_ words: String) -> String? {
        let found = Set(words.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init))
        guard found.isDisjoint(with: ["no", "not", "none", "never", "nothing", "without", "dry", "off"]) else { return nil }
        return fitting.first { !$0.words.isDisjoint(with: found) }?.phrase
    }

    /// What Inglenook says for this voice.
    /// - Parameter turn: how many answers this voice has given since Inglenook opened, from 0. A phrase
    ///   comes with two answers in three, before one and after the next, so it stays a manner and
    ///   doesn't become a tic. The same turn always says the same thing.
    /// - Parameter phrases: a voice pack's own, used in place of this manner's (`VoicePack`).
    public func spoken(_ words: String, turn: Int, phrases: VoicePhrases? = nil) -> String {
        let openers = phrases?.openers ?? openers, closers = phrases?.closers ?? closers
        guard !(openers.isEmpty && closers.isEmpty), !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !Self.needsPlainWords(words) else { return words }
        let turn = max(turn, 0)
        let round = turn / 3
        switch turn % 3 {
        case 0:
            guard !openers.isEmpty, !Self.alreadyOpens(words) else { return words }
            return openers[round % openers.count] + " " + words
        case 1:
            // Nothing follows a question or a change waiting for a tap: the last thing heard is what is asked.
            guard !closers.isEmpty, Self.mayClose(words) else { return words }
            return words + " " + ((phrases == nil ? fittingClose(words) : nil) ?? closers[round % closers.count])
        default:
            return words
        }
    }

    /// True when a cheerful phrase could jar: health, harm, a death, a refusal or a failure. The list is
    /// wide on purpose. Saying the plain words when there was no need costs nothing.
    public static func needsPlainWords(_ words: String) -> Bool {
        let text = words.lowercased().replacingOccurrences(of: "’", with: "'")
        if text.range(of: #"\b(999|111|112|911)\b"#, options: .regularExpression) != nil { return true }
        let found = text.split { !$0.isLetter && $0 != "'" }.map(String.init)
        return found.contains { word in exact.contains(word) || starts.contains { word.hasPrefix($0) } }
    }

    private static let exact: Set<String> = [
        "ill", "sick", "die", "died", "dies", "dead", "death", "dying", "grave", "gp", "er", "sad", "cry", "crying",
        "sorry", "can't", "cannot", "couldn't", "won't", "didn't", "wasn't", "isn't", "doesn't", "unable", "wrong",
        "lost", "stuck", "pain", "hurt", "hurts", "fit", "court", "police", "crash", "stolen", "fire", "flood", "nuts",
    ]
    private static let starts = [
        "allerg", "anaphyl", "epipen", "intoleran", "medic", "tablet", "dose", "dosage", "inhaler", "insulin", "antibiotic",
        "prescri", "hospital", "doctor", "nurse", "surger", "ambulance", "emergenc", "injur", "poison", "overdos", "chemo", "cancer",
        "scan", "biops", "funeral", "cremat", "wake", "memorial", "bereave", "miscarr", "divorce", "separat", "suicid", "self-harm",
        "harm", "abus", "danger", "warning", "unsafe", "urgent", "overdue", "fail", "refus", "error", "missing", "cancel", "redundan",
        "distress", "worr", "anxi", "depress", "lonel", "afraid", "scared", "panic",
    ]

    private static func mayClose(_ words: String) -> Bool {
        let text = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.hasSuffix("?") && !text.lowercased().contains("waiting for your tap") && ".!".contains(text.last ?? " ")
    }

    /// An answer that opens itself: "Good morning, Sam.", "Right, Tuesday is free."
    private static func alreadyOpens(_ words: String) -> Bool {
        let first = words.lowercased().split { !$0.isLetter }.prefix(1).joined()
        return ["good", "hello", "hi", "hey", "morning", "right", "now", "well", "ok", "okay", "here", "of", "yes", "no", "sure", "let"].contains(first)
    }
}

extension MadeVoice {
    /// The manner this voice speaks with: the one chosen in Make a voice, or the one its starter comes with.
    public var speakingManner: VoiceManner { manner ?? Self.manner(named: name, kind: kind) }

    /// The manner a starter or a private voice comes with. Emma, Heart, George and a voice of someone's
    /// own say the words as written until a manner is chosen.
    static func manner(named name: String, kind: Kind) -> VoiceManner {
        switch kind {
        case .family: return .crisp
        case .familyMale: return .courteous
        case .robot: return .crisp
        case .mix, .pack: break
        }
        return switch name {
        case Starter.crispAndCheerful: .crisp
        case Starter.warmAndSoft: .warm
        case Starter.calmAndDeep: .courteous
        case Starter.clearAndBright, Starter.steadyAndLow: .bright
        default: .plain
        }
    }
}
