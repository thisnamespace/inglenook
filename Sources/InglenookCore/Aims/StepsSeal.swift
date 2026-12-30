import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// How a figure is sealed for Steps together. Each envelope is for one phone. It is sealed with HPKE to that phone's
// family key, in the authenticated mode, so it opens only there and only if the sending phone's own family key made
// it: both keys were compared by safety code when the phones joined. A family key can agree keys and not sign, so
// this is what stands for a signature. Nobody else can make one, read one or change one, the home included.
//
// The name on the outside (`mailbox`) is worked out from the two phones' keys and the day, so it says nothing to
// anyone else and is different each day. The counter and the midnight it ends at are outside too, for whoever carries
// it to keep only the newest and to throw it away, and are sealed in as associated data so they can't be altered.

/// Another adult's phone that could be sent a figure, or send one.
struct StepsPeer: Sendable, Hashable {
    var member: UUID
    var device: UUID
    var publicKey: Data
}

/// What is inside. With no steps in it, it says to delete what was sent before.
struct StepsMessage: Codable, Sendable, Hashable {
    var steps: SharedSteps?
}

/// An envelope and the phone it is for, by its device id in the family.
public struct StepsLetter: Sendable, Hashable {
    public let to: UUID
    public let envelope: StepsEnvelope
}

/// What travels. As JSON, bytes are base64url with no padding and the time is UTC in whole seconds, as the home's
/// other messages are.
public struct StepsEnvelope: Codable, Sendable, Hashable {
    public static let currentVersion = 1
    static let maxBoxBytes = 1_024

    public let version: Int
    /// 32 hex characters.
    public let mailbox: String
    public let counter: UInt64
    /// The midnight it ends at.
    public let until: Date
    let encapsulatedKey: Data
    let box: Data

    init(mailbox: String, counter: UInt64, until: Date, encapsulatedKey: Data, box: Data) {
        version = Self.currentVersion
        self.mailbox = mailbox
        self.counter = counter
        self.until = until
        self.encapsulatedKey = encapsulatedKey
        self.box = box
    }

    enum CodingKeys: String, CodingKey { case version = "v", mailbox, counter = "n", until, encapsulatedKey = "key", box }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func bytes(_ key: CodingKeys) throws -> Data {
            guard let data = Self.data(try c.decode(String.self, forKey: key)) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: c, debugDescription: "Not base64url")
            }
            return data
        }
        version = try c.decode(Int.self, forKey: .version)
        mailbox = try c.decode(String.self, forKey: .mailbox)
        counter = try c.decode(UInt64.self, forKey: .counter)
        guard let time = Self.time(try c.decode(String.self, forKey: .until)) else {
            throw DecodingError.dataCorruptedError(forKey: .until, in: c, debugDescription: "Not a time")
        }
        until = time
        encapsulatedKey = try bytes(.encapsulatedKey)
        box = try bytes(.box)
        guard version == Self.currentVersion, mailbox.count == 32, encapsulatedKey.count == 32, box.count <= Self.maxBoxBytes else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Not an envelope this version reads")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version, forKey: .version)
        try c.encode(mailbox, forKey: .mailbox)
        try c.encode(counter, forKey: .counter)
        try c.encode(Self.text(until), forKey: .until)
        try c.encode(Self.text(encapsulatedKey), forKey: .encapsulatedKey)
        try c.encode(Self.text(box), forKey: .box)
    }

    /// For the Sent log.
    public var byteCount: Int { (try? JSONEncoder().encode(self).count) ?? 0 }

    /// The lines sealed in beside the figure: the label, the mailbox, the counter and the time.
    static func header(mailbox: String, counter: UInt64, until: Date) -> Data {
        Data([StepsPair.label, mailbox, String(counter), text(until)].joined(separator: "\n").utf8)
    }

    static func text(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
    static func time(_ text: String) -> Date? { ISO8601DateFormatter().date(from: text) }

    static func text(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func data(_ text: String) -> Data? {
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }
}

/// This phone and one other, with what only the two of them can work out.
struct StepsPair: Sendable {
    static let label = "inglenook-steps-together/1"

    let me: UUID
    let peer: StepsPeer
    private let mine: FamilyDeviceKey
    private let theirs: Curve25519.KeyAgreement.PublicKey
    private let secret: SymmetricKey

    init(me: UUID, key: FamilyDeviceKey, peer: StepsPeer) throws {
        self.me = me
        self.peer = peer
        mine = key
        do {
            theirs = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: peer.publicKey)
            secret = try key.privateKey.sharedSecretFromKeyAgreement(with: theirs)
                .hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(Self.label.utf8), sharedInfo: Data("tags".utf8), outputByteCount: 32)
        } catch {
            throw FamilyCryptoError.badKey
        }
    }

    /// A tag only these two phones can make or check, for one use and one direction.
    func tag(_ use: String, from: UUID, _ parts: [Data]) -> Data {
        var code = HMAC<SHA256>(key: secret)
        code.update(data: Data((Self.label + "\n" + use + "\n" + from.uuidString + "\n").utf8))
        for part in parts { code.update(data: part) }
        return Data(code.finalize())
    }

    func mailbox(toMe: Bool, day: String) -> String {
        tag("mailbox", from: toMe ? peer.device : me, [Data(day.utf8)]).prefix(16).map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }

    func seal(_ message: StepsMessage, day: String, counter: UInt64, until: Date) throws -> StepsEnvelope {
        let mailbox = self.mailbox(toMe: false, day: day)
        var sender = try HPKE.Sender(recipientKey: theirs, ciphersuite: FamilyKey.wrapSuite, info: Data(Self.label.utf8), authenticatedBy: mine.privateKey)
        let box = try sender.seal(FamilyJSON.encode(message), authenticating: StepsEnvelope.header(mailbox: mailbox, counter: counter, until: until))
        return StepsEnvelope(mailbox: mailbox, counter: counter, until: until, encapsulatedKey: sender.encapsulatedKey, box: box)
    }

    /// Opens one the other phone sealed for this one. Throws for any other, or if anything about it was changed.
    func open(_ envelope: StepsEnvelope) throws -> StepsMessage {
        do {
            var recipient = try HPKE.Recipient(privateKey: mine.privateKey, ciphersuite: FamilyKey.wrapSuite, info: Data(Self.label.utf8),
                                               encapsulatedKey: envelope.encapsulatedKey, authenticatedBy: theirs)
            let header = StepsEnvelope.header(mailbox: envelope.mailbox, counter: envelope.counter, until: envelope.until)
            return try FamilyJSON.decoder.decode(StepsMessage.self, from: recipient.open(envelope.box, authenticating: header))
        } catch {
            throw FamilyCryptoError.cannotOpen
        }
    }
}

extension FamilyReplica {
    /// Every approved phone of every other adult. A child has none, and one that was removed isn't here.
    var stepsPeers: [StepsPeer] {
        guard phase == .member, let me = memberID else { return [] }
        let live = liveDeviceKeys
        return adults.filter { $0.id != me }.flatMap { adult in
            adult.devices.compactMap { device in live[device.id].map { StepsPeer(member: adult.id, device: device.id, publicKey: $0) } }
        }
    }

    func stepsPair(with peer: StepsPeer) throws -> StepsPair { try StepsPair(me: deviceID, key: deviceKey(), peer: peer) }

    /// The other adults, to choose from.
    public var stepsAdults: [FamilyMember] { adults.filter { $0.id != memberID } }
}
