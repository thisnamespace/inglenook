import Foundation

// The two ways a figure travels for Steps together (Michael chose both, 30 Dec 2026), and what two phones nearby
// say to each other. Neither can read what it carries.

/// Carries sealed envelopes between the adults' phones: straight to one nearby, or left at the home for the other to
/// collect. Used only while Inglenook is open and unlocked.
public protocol StepsCarrier: Sendable {
    /// Where the Sent log says it went.
    var name: String { get }
    /// Hands these over, each in place of any older one for the same phone. Returns the mailboxes it has taken.
    func put(_ letters: [StepsLetter]) async throws -> Set<String>
    /// What is there now under these names.
    func collect(_ mailboxes: Set<String>) async throws -> [StepsEnvelope]
}

/// What a phone knows its family's phones by. In memory only, while Inglenook is unlocked.
public struct NearbyIdentity: Sendable {
    let me: UUID
    let pairs: [UUID: StepsPair]

    /// Nil when there is no other adult's phone to talk to.
    public init?(_ replica: FamilyReplica) {
        let known = replica.stepsPeers.compactMap { peer in (try? replica.stepsPair(with: peer)).map { (peer.device, $0) } }
        guard !known.isEmpty else { return nil }
        me = replica.deviceID
        pairs = Dictionary(known, uniquingKeysWith: { first, _ in first })
    }
}

/// One conversation between two phones that have found each other nearby. Plain code, tested with no network: the
/// app only moves the frames.
///
/// Each says a random number, then proves it is family with tags only the two of them can make over both numbers.
/// The proofs are always the same number, padded with random ones, so a stranger's phone learns nothing, not even how
/// many are in the family. Only then does an envelope go, and only the one for that phone.
public struct NearbyTalk: Sendable {
    /// Seen by any device nearby: it says Inglenook, and no more. The name beside it is random.
    public static let serviceType = "_inglenook-near._tcp"
    public static let maxFrameBytes = 16 * 1_024
    static let nonceBytes = 16
    static let proofs = 12
    static let mostEnvelopes = 4

    /// What to do after a frame.
    public struct Turn: Sendable {
        public var replies: [Data] = []
        public var arrived: [StepsEnvelope] = []
        /// An envelope in one of the replies, for the Sent log.
        public var sent: StepsLetter?
        /// The phone at the other end has this one's envelope.
        public var delivered: StepsLetter?
        /// Nothing more to say. True too for a phone that isn't family.
        public var isDone = false
    }

    public enum Problem: Error, Equatable, Sendable { case notUnderstood }

    private struct Frame: Codable {
        var v = 1
        var hello: Data?
        var proofs: [Data]?
        var steps: [StepsEnvelope]?
        var got: [Data]?
    }

    private let identity: NearbyIdentity
    private let letters: [UUID: StepsLetter]
    private let nonce: Data
    private var theirNonce: Data?
    private var peer: StepsPair?
    private var hasHeard = false
    private var isWaiting = false

    public init(_ identity: NearbyIdentity, letters: [StepsLetter]) {
        self.identity = identity
        self.letters = Dictionary(letters.map { ($0.to, $0) }, uniquingKeysWith: { $0.envelope.counter > $1.envelope.counter ? $0 : $1 })
        nonce = Self.random(Self.nonceBytes)
    }

    /// The first frame, from both ends.
    public var hello: Data { FamilyJSON.encode(Frame(hello: nonce)) }

    public mutating func receive(_ data: Data) throws -> Turn {
        guard data.count <= Self.maxFrameBytes, let frame = try? FamilyJSON.decoder.decode(Frame.self, from: data), frame.v == 1 else { throw Problem.notUnderstood }
        var turn = Turn()
        if let hello = frame.hello {
            guard theirNonce == nil, hello.count == Self.nonceBytes, hello != nonce else { throw Problem.notUnderstood }
            theirNonce = hello
            var tags = identity.pairs.values.prefix(Self.proofs).map { $0.tag("proof", from: identity.me, [nonce, hello]) }
            while tags.count < Self.proofs { tags.append(Self.random(32)) }
            turn.replies = [FamilyJSON.encode(Frame(proofs: tags.shuffled()))]
        } else if let proofs = frame.proofs {
            guard let theirNonce, peer == nil, proofs.count <= Self.proofs else { throw Problem.notUnderstood }
            let found = identity.pairs.values.first { pair in proofs.contains(pair.tag("proof", from: pair.peer.device, [theirNonce, nonce])) }
            guard let found else {
                turn.isDone = true
                return turn
            }
            peer = found
            turn.sent = letters[found.peer.device]
            isWaiting = turn.sent != nil
            turn.replies = [FamilyJSON.encode(Frame(steps: [turn.sent?.envelope].compactMap { $0 }))]
        } else if let steps = frame.steps {
            guard let theirNonce, let peer, !hasHeard, steps.count <= Self.mostEnvelopes else { throw Problem.notUnderstood }
            hasHeard = true
            turn.arrived = steps
            if !steps.isEmpty { turn.replies = [FamilyJSON.encode(Frame(got: steps.map { Self.receipt($0, by: identity.me, peer, [nonce, theirNonce]) }))] }
        } else if let got = frame.got {
            guard let theirNonce, let peer, isWaiting, let letter = letters[peer.peer.device] else { throw Problem.notUnderstood }
            guard got.contains(Self.receipt(letter.envelope, by: peer.peer.device, peer, [theirNonce, nonce])) else { throw Problem.notUnderstood }
            isWaiting = false
            turn.delivered = letter
        } else {
            throw Problem.notUnderstood
        }
        turn.isDone = hasHeard && !isWaiting
        return turn
    }

    private static func receipt(_ envelope: StepsEnvelope, by device: UUID, _ pair: StepsPair, _ nonces: [Data]) -> Data {
        pair.tag("got", from: device, nonces + [Data(envelope.mailbox.utf8), Data(String(envelope.counter).utf8)])
    }

    private static func random(_ count: Int) -> Data { Data((0..<count).map { _ in UInt8.random(in: .min ... .max) }) }
}
