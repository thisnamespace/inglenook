import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// The family's voice (stage 3, D3, switched off in this build; Michael's yes to question 89, 27 Dec
// 2026): the organiser shares the voice Inglenook reads with, and the other adult's phone offers it in
// Look and voice, Voice. Nothing changes there until they tap Use this voice (rule 4).
//
// What travels is a recipe, never a sound: a made voice as its mix of the voices that come with
// Inglenook, with its accent, pace, pitch and manner; or a voice pack by its fingerprint, and never the
// pack's numbers. A pack goes from one adult to another only as a file they hand over themselves, so a
// phone that hasn't got it says so and changes nothing. A private voice made from someone's recording
// (`MadeVoice.Kind.family` and `.familyMale`) is refused at the gate and can't be read from a record.

extension VoicePack {
    /// The same on every phone for the same numbers: a SHA-256 of them, in hex. How a shared voice names
    /// a pack without carrying it.
    public var fingerprint: String {
        var bytes = Data(capacity: style.count * 4)
        for number in style { withUnsafeBytes(of: number.bitPattern.littleEndian) { bytes.append(contentsOf: $0) } }
        return SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
    }
}

/// The voice the organiser chose, as the family shares it.
public struct SharedVoicePick: Codable, Sendable, Hashable {
    public static let fingerprintLength = 64

    /// The member who chose it. Only they may share it, and one record each.
    public var from: UUID
    public var name: String
    /// `.mix` or `.pack`. Anything else is refused.
    public var kind: MadeVoice.Kind
    /// The mix. For a pack, the stand-in its file names, never used here.
    public var parts: [MadeVoice.Part]
    public var accent: VoiceAccent
    public var pace: Double
    public var pitch: Double
    /// Its manner, by name. One this build doesn't have reads the words as written.
    public var manner: String?
    /// A pack's fingerprint (`VoicePack.fingerprint`). Nil for a mix.
    public var pack: String?

    public init(_ voice: MadeVoice, from: UUID) {
        self.from = from
        name = voice.name
        kind = voice.kind
        parts = voice.parts
        accent = voice.accent
        pace = voice.pace
        pitch = voice.pitch
        manner = voice.manner?.rawValue
        pack = voice.kind == .pack ? voice.pack?.fingerprint : nil
    }

    /// Made from someone's recording, or otherwise not a recipe: never shared.
    public var isRecorded: Bool { kind != .mix && kind != .pack }

    func validate() throws {
        guard !isRecorded else { throw FamilyModelError.invalid("A voice made from a recording isn't shared") }
        try FamilyLimits.text(name, max: MadeVoice.maxNameLength, what: "Voice name")
        guard (1...MadeVoice.mostParts).contains(parts.count), Set(parts.map(\.voice)).count == parts.count,
              parts.allSatisfy({ (1...10).contains($0.amount) }) else {
            throw FamilyModelError.invalid("A voice is a mix of 1 to \(MadeVoice.mostParts) voices")
        }
        guard MadeVoice.paces.contains(pace), MadeVoice.pitches.contains(pitch) else {
            throw FamilyModelError.invalid("The voice's pace or pitch is out of range")
        }
        if let manner { try FamilyLimits.text(manner, max: 30, what: "Manner") }
        switch kind {
        case .pack:
            guard let pack, pack.count == Self.fingerprintLength, pack.allSatisfy(\.isHexDigit) else {
                throw FamilyModelError.invalid("A voice pack is named by its fingerprint")
            }
        default:
            guard pack == nil else { throw FamilyModelError.invalid("Only a voice pack has a fingerprint") }
        }
    }

    /// The mix as a voice on this phone, with a new id. Nil for a pack, which only the file brings.
    func mixedVoice() -> MadeVoice? {
        guard kind == .mix else { return nil }
        return MadeVoice(name: name, parts: parts, accent: accent, pace: pace, pitch: pitch, kind: .mix,
                         manner: manner.flatMap(VoiceManner.init(rawValue:)))
    }

    /// True when this phone's voice is this one: the same pack, or the same mix however it is named.
    public func isSame(as voice: MadeVoice) -> Bool {
        switch kind {
        case .pack: return voice.kind == .pack && voice.pack?.fingerprint == pack
        case .mix:
            return voice.kind == .mix && voice.parts == parts && voice.accent == accent && voice.pace == pace
                && voice.pitch == pitch && voice.manner?.rawValue == manner
        default: return false
        }
    }
}

/// The organiser's voice, offered on this phone in Look and voice, Voice until the user answers.
public struct FamilyVoiceOffer: Sendable, Equatable, Identifiable {
    public var pick: SharedVoicePick
    public var fromName: String
    /// The record and its counter, so a later change to the organiser's voice is offered afresh.
    public var id: String

    /// "Sam chose Crisp and cheerful as Inglenook's voice"
    public var title: String { "\(fromName) chose \(pick.name) as Inglenook's voice" }

    public var detail: String {
        pick.kind == .pack
            ? "It's a voice pack. It is used here only if this phone has the same pack: \(fromName) can give you the file."
            : "A mix of the voices that come with Inglenook. Nothing changes on this phone until you tap Use this voice."
    }
}

/// What tapping Use this voice did.
public enum FamilyVoiceResult: Sendable, Equatable {
    case applied(MadeVoice.ID)
    /// The organiser's voice is a pack this phone hasn't got. Nothing changed.
    case packMissing
    /// Look and voice, Voice holds as many voices as it can. Nothing changed.
    case full

    public var message: String? {
        switch self {
        case .applied: nil
        case .packMissing:
            "This phone hasn't got that voice pack, so your voice hasn't changed. Ask for the file, then add it in Look and voice, under your face on Home, then Reading voice."
        case .full: "Reading voice holds \(VoiceSettings.mostMade) voices. Delete one, then try again."
        }
    }
}

extension VoiceSettings {
    /// Uses the family's voice on this phone, after the user's tap: the same pack if it is here, or the
    /// mix, kept with the voices made here so it can be changed or deleted (rule 6).
    public mutating func use(_ offer: FamilyVoiceOffer) -> FamilyVoiceResult {
        if let same = made.first(where: offer.pick.isSame) {
            speaksWith = same.id
            return .applied(same.id)
        }
        guard offer.pick.kind == .mix, let voice = offer.pick.mixedVoice() else { return .packMissing }
        guard save(voice) else { return .full }
        speaksWith = voice.id
        return .applied(voice.id)
    }
}

extension FamilyReplica {
    /// The organiser shares the voice Inglenook reads with on this phone, after their tap. Sharing again
    /// changes it; it reaches the others at the next sync.
    public mutating func shareVoice(_ voice: MadeVoice, now: Date = Date()) throws {
        guard isOrganiser else { throw FamilyReplicaError.refused(FamilyVoiceWords.organiserOnly) }
        guard let me = memberID else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        try share(.voicePick(SharedVoicePick(voice, from: me)), now: now)
    }

    /// Stops offering it. Phones that already use it keep it.
    public mutating func stopSharingVoice(now: Date = Date()) throws {
        guard let me = memberID, let pick = voicePicks.first(where: { $0.from == me }) else { return }
        try unshare(.voicePick(pick), now: now)
    }

    public var voicePicks: [SharedVoicePick] {
        live(\.asVoicePick).map(\.0).sorted { $0.from.uuidString < $1.from.uuidString }
    }

    /// The pick this phone's adult shared, if any.
    public var myVoicePick: SharedVoicePick? { voicePicks.first { $0.from == memberID } }

    /// Another adult's voice, newest first: only one written by the member it names.
    func voiceOffers() -> [FamilyVoiceOffer] {
        let names = Dictionary(members.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return live(\.asVoicePick)
            .filter { pick, record in pick.from != memberID && record.author == pick.from && names[pick.from] != nil }
            .sorted { ($0.1.at ?? .distantPast) > ($1.1.at ?? .distantPast) }
            .map { pick, record in
                FamilyVoiceOffer(pick: pick, fromName: names[pick.from] ?? "", id: "\(record.name)#\(record.counter)")
            }
    }
}

extension FamilyState {
    /// The family's voice to offer in Look and voice, Voice: nil when there is none, it was answered, or this
    /// phone already reads with it.
    public func voiceOffer(current: VoiceSettings) -> FamilyVoiceOffer? {
        guard let replica, replica.phase == .member, let offer = replica.voiceOffers().first,
              offer.id != voiceAnswered else { return nil }
        if let speaking = current.madeVoice, offer.pick.isSame(as: speaking) { return nil }
        return offer
    }

    /// The user tapped Not now, or used it: it isn't offered again until the organiser changes it.
    public mutating func answerVoiceOffer(_ offer: FamilyVoiceOffer) {
        voiceAnswered = offer.id
    }
}

public enum FamilyVoiceWords {
    static let organiserOnly = "Only the person who started the family can share a voice."
    public static let recorded = "A voice made from someone's recording stays on this device."
    public static let shareFooter = "Your family's phones offer this voice in Look and voice, under your face on Home. Only the mix is sent, never a sound, and it changes nothing there until they tap. A voice pack is named, not sent: they need the same file."
}

extension FamilyItem {
    var asVoicePick: SharedVoicePick? { if case .voicePick(let value) = self { return value }; return nil }
}
