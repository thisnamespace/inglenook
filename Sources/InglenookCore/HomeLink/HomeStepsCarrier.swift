import Foundation

// Steps together by way of the linked home, the only way the figures go (Michael's decision, 30 Dec 2026): never from
// phone to phone, and never through iCloud. The home is a letterbox: it holds a sealed envelope from one adult's phone
// until the other's collects it, and can't open it. Only the envelope goes, never the family's id for the phone it is
// for, inside a message that is sealed and signed as every other to the home is.

/// Leaves envelopes at the linked home and collects them, only while Inglenook is open and unlocked. How a
/// message travels, and its line in the Sent log, are the app's.
public struct HomeStepsCarrier: Sendable {
    /// What one message is for, as its line in the Sent log says it.
    public enum Errand: Sendable, Equatable {
        case leaving, collecting

        public var purpose: String {
            switch self {
            case .leaving: "Steps together: your steps, sealed for a phone in your family"
            case .collecting: "Steps together: asked your home for what was left for this phone"
            }
        }
    }

    static let mostLeft = 32, mostNames = 64

    private let ask: @Sendable (Errand, Data) async throws -> Data

    /// - Parameter ask: sends the words of one `steps` message, and gives back the words of its answer.
    public init(ask: @escaping @Sendable (Errand, Data) async throws -> Data) { self.ask = ask }

    struct Message: Codable, Sendable {
        var put: [StepsEnvelope]
        var `for`: [String]
    }

    struct Answer: Decodable, Sendable {
        var put: [String]
        var found: [StepsEnvelope]

        enum CodingKeys: String, CodingKey { case put, found }

        /// One envelope that can't be read is passed over, not the rest.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            put = (try? c.decodeIfPresent([String].self, forKey: .put)) ?? []
            found = ((try? c.decodeIfPresent([Lenient<StepsEnvelope>].self, forKey: .found)) ?? []).compactMap(\.value)
        }
    }

    /// Leaves these, each in place of any older one for the same phone. Returns the mailboxes the home has taken.
    public func put(_ letters: [StepsLetter]) async throws -> Set<String> {
        let envelopes = Array(letters.map(\.envelope).prefix(Self.mostLeft))
        guard !envelopes.isEmpty else { return [] }
        let answer = try await send(Message(put: envelopes, for: []), .leaving)
        return Set(answer.put).intersection(envelopes.map(\.mailbox))
    }

    /// What is there now under these names.
    public func collect(_ mailboxes: Set<String>) async throws -> [StepsEnvelope] {
        let names = Array(mailboxes.sorted().prefix(Self.mostNames))
        guard !names.isEmpty else { return [] }
        let answer = try await send(Message(put: [], for: names), .collecting)
        return answer.found.filter { names.contains($0.mailbox) }
    }

    private func send(_ message: Message, _ errand: Errand) async throws -> Answer {
        try HomeLinkAnswer.read(Answer.self, from: try await ask(errand, try HomeLink.json().encode(message)))
    }

    /// True when the home answered that it has no such message, as one built before it does. It isn't asked again
    /// until the next unlock, and Share steps says why (`StepsHome.tooOld`).
    public static func isUnknown(to error: Error) -> Bool {
        if let code = HomeLinkRefusal.read(error)?.code { return code == .badMessage || code == .version }
        guard let refused = error as? BrainError, case .provider(let status, _) = refused else { return false }
        return status == 404 || status == 405
    }
}

/// Whether the home linked on this phone can pass steps on, and what the screens say while it can't. Whether the other
/// adult's phone is linked can't be told from here, so the words ask for both.
public enum StepsHome: Sendable, Equatable, CaseIterable {
    case ready, notLinked, paused, refused, tooOld

    /// - Parameter knowsSteps: false once the home has answered that it can't pass them on.
    public init(_ vault: Vault, knowsSteps: Bool) { self.init(vault, knowsSteps: knowsSteps, shown: HomeLink.isShown) }

    init(_ vault: Vault, knowsSteps: Bool, shown: Bool) {
        guard shown, let link = vault.homeLink else {
            self = .notLinked
            return
        }
        self = !vault.homeLinkOn(shown: shown) ? .paused : link.isRefused ? .refused : knowsSteps ? .ready : .tooOld
    }

    /// On Share steps. Nil when there is nothing in the way here.
    public var notice: String? {
        switch self {
        case .ready: nil
        case .notLinked: "Sharing steps needs your home linked on both phones, and it isn't linked on this one. Until it is, nothing is shared. Your own steps still show on this phone."
        case .paused: "The link with your home is paused on this phone, so nothing is shared for now. Your own steps still show on this phone."
        case .refused: "Your home says this phone isn't linked any more, so nothing is shared. Your own steps still show on this phone."
        case .tooOld: "Your home can't pass steps on yet, so nothing is shared. Update Inglenook in Home Assistant. Your own steps still show on this phone."
        }
    }

    /// On Family aims, under Share steps.
    public static let needsHome = "To share steps, link your home on both phones first."
}
