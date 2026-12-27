import Foundation

// What the shield does with each kind of personal detail, as a list the family can read and change
// in Settings, Brain, What is taken out (Michael, 26 Dec 2026).

/// What happens to a detail before anything goes to a brain off the device.
public enum ShieldTreatment: String, Codable, Sendable, CaseIterable, Identifiable {
    /// It goes, and nothing stands in its place.
    case remove
    /// "[phone number 1]" goes instead, and the answer has the detail put back on this device.
    case label
    /// It is sent as it is.
    case keep

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .remove: "Always remove"
        // One word, so the row keeps its name and choice on one line (design pass, round 2).
        case .label: "Label"
        case .keep: "Keep"
        }
    }
}

/// A word or a phrase of the family's own, such as a street, a school or an employer.
public struct ShieldWord: Codable, Sendable, Hashable, Identifiable {
    public static let maxLength = 60

    public var id: UUID
    public private(set) var text: String
    public var treatment: ShieldTreatment

    public init(id: UUID = UUID(), text: String, treatment: ShieldTreatment = .label) {
        self.id = id
        self.text = String(ProfileText.oneLine(text).prefix(ShieldWord.maxLength))
        self.treatment = treatment
    }
}

public struct ShieldRules: Codable, Sendable, Equatable {
    public static let maxWords = 100
    /// Contact details, account numbers and amounts of money. No answer needs them, so they can't be
    /// set to Keep. Only Apple's on-device model may see an amount (Michael, 27 Dec 2026).
    public static let neverKept: [ShieldDetail] = [.phone, .email, .address, .postcode, .birthDate, .accountNumber, .amount]
    /// The rest: kept or not as the level each brain has allows, until a rule is set here.
    public static let changeable: [ShieldDetail] = [.otherName, .school, .club, .workplace, .medicalPlace, .health]

    /// The family's own choice for a kind, by `ShieldDetail`. One not listed follows the standard.
    private var kinds: [String: ShieldTreatment]
    public private(set) var words: [ShieldWord]
    /// Apple's on-device model reads the question after plain code has, for names and the like that
    /// plain code can't know. Without it nothing is sent, unless this is switched off.
    public var checksWithModel: Bool

    public static let standard = ShieldRules()

    public init() {
        kinds = [:]
        words = []
        checksWithModel = true
    }

    enum CodingKeys: String, CodingKey { case kinds, words, checksWithModel }

    /// A rule this build can't read falls back to the standard, never to Keep.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kinds = ((try? c.decodeIfPresent([String: Lenient<ShieldTreatment>].self, forKey: .kinds)) ?? [:]).compactMapValues(\.value)
        words = (try? c.decodeIfPresent([Lenient<ShieldWord>].self, forKey: .words))?.compactMap(\.value) ?? []
        checksWithModel = (try? c.decodeIfPresent(Bool.self, forKey: .checksWithModel)) ?? true
    }

    /// What the family set for a kind, or nil where they haven't.
    public func chosen(_ kind: ShieldDetail) -> ShieldTreatment? { kinds[kind.rawValue] }

    /// Sets a kind's treatment, or nil to go back to the standard. Keep is refused for contact
    /// details and account numbers.
    public mutating func set(_ treatment: ShieldTreatment?, for kind: ShieldDetail) {
        guard treatment != .keep || !Self.neverKept.contains(kind) else { return }
        kinds[kind.rawValue] = treatment
    }

    /// What is done with a kind for a brain.
    /// - Parameter namesGo: the brain is on the family's own key with Profiles at Everything, the
    ///   level that says names may go. Then what isn't a contact detail stays too, unless a rule
    ///   says otherwise.
    public func treatment(for kind: ShieldDetail, namesGo: Bool) -> ShieldTreatment {
        let chosen = kinds[kind.rawValue]
        if Self.neverKept.contains(kind) { return chosen == .remove ? .remove : .label }
        return chosen ?? (namesGo ? .keep : .label)
    }

    /// Adds a word, or changes the one with the same letters. Nothing for an empty one.
    public mutating func setWord(_ word: ShieldWord) {
        guard word.text.count >= 2 else { return }
        if let index = words.firstIndex(where: { $0.id == word.id || ProfileText.folded($0.text) == ProfileText.folded(word.text) }) {
            words[index] = ShieldWord(id: words[index].id, text: word.text, treatment: word.treatment)
        } else if words.count < Self.maxWords {
            words.append(word)
        }
    }

    public mutating func deleteWord(_ id: ShieldWord.ID) { words.removeAll { $0.id == id } }
}
