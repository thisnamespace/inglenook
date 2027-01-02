import Foundation

// What the shield does with each kind of personal detail, as a list the family can read and change
// in Settings, AI, What is taken out (Michael, 26 Dec 2026).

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
    /// Contact details, account numbers, schools and clubs, and amounts of money from a source. They can't be set to Keep
    /// (rule 13). An amount the person typed or said goes as written, and isn't one of these.
    public static let neverKept: [ShieldDetail] = [.phone, .email, .address, .postcode, .birthDate, .accountNumber, .amount, .school, .club]
    /// The rest: kept or not as the level each brain has allows, until a rule is set here.
    public static let changeable: [ShieldDetail] = [.otherName, .workplace, .medicalPlace, .health]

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
        guard kind != .secret, treatment != .keep || !Self.neverKept.contains(kind) else { return }
        kinds[kind.rawValue] = treatment
    }

    /// What is done with a kind for a brain.
    /// - Parameter namesGo: the brain is on the family's own key with Profiles at Everything, the
    ///   level that says names may go. Then what isn't a contact detail stays too, unless a rule
    ///   says otherwise.
    public func treatment(for kind: ShieldDetail, namesGo: Bool) -> ShieldTreatment {
        // A password or a code goes, with nothing in its place to put back.
        if kind == .secret { return .remove }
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

    // MARK: Another device's rules

    /// These rules and another device's as one, taking the stricter of the two for each kind and word, so
    /// neither device lets out what the other holds back. Both devices come to the same rules, whichever
    /// takes in the other's. Every word is kept, even past `maxWords`: leaving one out would let it go.
    public func strictest(with other: ShieldRules) -> ShieldRules {
        var out = ShieldRules()
        for kind in Set(kinds.keys).union(other.kinds.keys) {
            out.kinds[kind] = Self.stricter(kinds[kind], other.kinds[kind])
        }
        out.checksWithModel = checksWithModel || other.checksWithModel
        let mine = Self.byText(words), theirs = Self.byText(other.words)
        var joined: [ShieldWord] = []
        for text in Set(mine.keys).union(theirs.keys).sorted() {
            let both = [mine[text], theirs[text]].compactMap { $0 }
            // A word set to Keep on one device alone is let out by that device only, so it isn't kept here.
            guard let treatment = Self.stricter(mine[text]?.treatment, theirs[text]?.treatment),
                  let word = both.min(by: { ($0.id.uuidString, $0.text) < ($1.id.uuidString, $1.text) }) else { continue }
            joined.append(ShieldWord(id: word.id, text: word.text, treatment: treatment))
        }
        // One word changed to two different ones on the two devices: both stay, each with its own id.
        var used: Set<ShieldWord.ID> = []
        for index in joined.indices {
            while !used.insert(joined[index].id).inserted { joined[index].id = Self.next(joined[index].id) }
        }
        // In the order they were in, where one device had them all.
        let all = Set(joined)
        out.words = all == Set(other.words) ? other.words : all == Set(words) ? words : joined
        return out
    }

    /// Nil is the standard, which is stricter than Keep and never stricter than a label.
    private static func stricter(_ a: ShieldTreatment?, _ b: ShieldTreatment?) -> ShieldTreatment? {
        func rank(_ treatment: ShieldTreatment?) -> Int {
            switch treatment {
            case .keep?: 0
            case nil: 1
            case .label?: 2
            case .remove?: 3
            }
        }
        return rank(a) >= rank(b) ? a : b
    }

    private static func byText(_ words: [ShieldWord]) -> [String: ShieldWord] {
        Dictionary(words.map { (ProfileText.folded($0.text), $0) }) { first, second in
            stricter(first.treatment, second.treatment) == first.treatment ? first : second
        }
    }

    private static func next(_ id: UUID) -> UUID {
        var bytes = id.uuid
        bytes.15 &+= 1
        return UUID(uuid: bytes)
    }
}
