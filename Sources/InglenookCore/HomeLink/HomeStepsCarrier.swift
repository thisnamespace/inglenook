import Foundation

// Steps together by way of the linked home (30 Dec 2026). The home is a letterbox: it holds a sealed envelope from
// one adult's phone until the other's collects it, and can't open it. Only the envelope goes, never the family's id
// for the phone it is for, inside a message that is sealed and signed as every other to the home is.

/// Leaves envelopes at the linked home and collects them. How a message travels, and its line in the Sent log, are
/// the app's.
public struct HomeStepsCarrier: StepsCarrier {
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

    public let name: String
    private let ask: @Sendable (Errand, Data) async throws -> Data

    /// - Parameter ask: sends the words of one `steps` message, and gives back the words of its answer.
    public init(name: String, ask: @escaping @Sendable (Errand, Data) async throws -> Data) {
        self.name = name
        self.ask = ask
    }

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

    public func put(_ letters: [StepsLetter]) async throws -> Set<String> {
        let envelopes = Array(letters.map(\.envelope).prefix(Self.mostLeft))
        guard !envelopes.isEmpty else { return [] }
        let answer = try await send(Message(put: envelopes, for: []), .leaving)
        return Set(answer.put).intersection(envelopes.map(\.mailbox))
    }

    public func collect(_ mailboxes: Set<String>) async throws -> [StepsEnvelope] {
        let names = Array(mailboxes.sorted().prefix(Self.mostNames))
        guard !names.isEmpty else { return [] }
        let answer = try await send(Message(put: [], for: names), .collecting)
        return answer.found.filter { names.contains($0.mailbox) }
    }

    private func send(_ message: Message, _ errand: Errand) async throws -> Answer {
        try HomeLinkAnswer.read(Answer.self, from: try await ask(errand, try HomeLink.json().encode(message)))
    }

    /// True when the home answered that it has no such message, as one built before it does. It is then passed over
    /// without a word, and the phones go on nearby only.
    public static func isUnknown(to error: Error) -> Bool {
        if let code = HomeLinkRefusal.read(error)?.code { return code == .badMessage || code == .version }
        guard let refused = error as? BrainError, case .provider(let status, _) = refused else { return false }
        return status == 404 || status == 405
    }
}
