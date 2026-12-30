import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// How a message between this phone and the home is sealed. Each side has two key pairs, made for this
// link and nothing else: one to be sealed to (X25519) and one to sign with (Ed25519).
//
// - The box is HPKE in base mode: X25519, HKDF-SHA256, ChaCha20-Poly1305, one message to each, as
//   Capture's inbox uses. Its first 32 bytes are the encapsulated key.
// - The header is six lines of plain text: the label and version, which way it goes, the kind of
//   message, the phone, the counter and the time. It is HPKE's `info`, so a box opens only under the
//   header it was sealed with. There is no associated data, which the home's library can't give.
// - The signature is over the header, a new line and the box, so it can't be moved to another box.
// - The counter only goes up. An answer carries the counter of the message it answers.
//
// The bytes are pinned by test vectors that the home's half checks too. Changing any of this breaks
// every link.

/// What a message is for. Each has its own address at the home.
public enum HomeLinkKind: String, Codable, Sendable, CaseIterable {
    case link, fridge, changes, leave
    /// Controlling the home (30 Dec 2026): what may be controlled, a change that goes straight away, a pass for a
    /// lock, a garage door or the alarm, that change itself, and the automations made here.
    case things, control, ready, secure, automations
    /// Sealed envelopes left for another adult's phone, and collected (`HomeStepsCarrier`).
    case steps
    /// The children's sticker charts, what was asked aloud, and keeping a room warm for a stay (30 Dec 2026).
    case charts, spoken, visitors
    /// What the home can do through the services it holds, and running one of them by its id (`HomeAbility`, `HomeDo`).
    /// `do` is a word of Swift's own, so it has another name here.
    case abilities
    case run = "do"
    /// Company logos the home collected (`HomeLogos`).
    case logos
    /// A picture someone chose for the screens at home, and what is up there now (`HomePins`).
    case pin

    public var path: String { "/api/inglenook/phone/\(rawValue)" }
}

/// The two public keys of one side.
public struct HomeLinkPublicKeys: Codable, Sendable, Hashable {
    /// X25519, 32 bytes: messages to this side are sealed to it.
    public let seal: Data
    /// Ed25519, 32 bytes: messages from this side are checked with it.
    public let sign: Data

    public init(seal: Data, sign: Data) throws {
        guard (try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: seal)) != nil,
              (try? Curve25519.Signing.PublicKey(rawRepresentation: sign)) != nil else { throw HomeLinkError.badKey }
        self.seal = seal
        self.sign = sign
    }
}

/// The private halves. In the vault only, for this device only.
public struct HomeLinkKeys: Codable, Sendable, Hashable {
    let seal: Data
    let sign: Data

    init(seal: Data, sign: Data) {
        self.seal = seal
        self.sign = sign
    }

    /// A new pair of each, made as a link is.
    public static func make() -> HomeLinkKeys {
        HomeLinkKeys(seal: Curve25519.KeyAgreement.PrivateKey().rawRepresentation, sign: Curve25519.Signing.PrivateKey().rawRepresentation)
    }

    public func publicKeys() throws -> HomeLinkPublicKeys {
        guard let seal = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: seal),
              let sign = try? Curve25519.Signing.PrivateKey(rawRepresentation: sign) else { throw HomeLinkError.badKey }
        return try HomeLinkPublicKeys(seal: seal.publicKey.rawRepresentation, sign: sign.publicKey.rawRepresentation)
    }
}

/// A sealed message as it is sent, either way. Only the box holds anything of the family's.
public struct HomeLinkEnvelope: Codable, Sendable, Hashable {
    public var v: Int
    public var kind: HomeLinkKind
    /// A random id made for this link. Not the device's, and not a name.
    public var phone: String
    public var n: Int
    public var t: String
    public var box: String
    public var sig: String
}

public enum HomeLinkSeal {
    public enum Way: String, Sendable {
        case toHome = "to-home"
        case toPhone = "to-phone"
    }

    static let suite = HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .chaChaPoly)
    static let label = "inglenook-home-link/\(HomeLink.version)"
    /// An X25519 encapsulated key is 32 bytes, and the box ends with a 16 byte tag.
    static let encapsulatedKeyBytes = 32
    static let tagBytes = 16

    /// The header's six lines. None of the fields can hold a new line: `open` checks the ones that arrive.
    static func header(_ way: Way, kind: HomeLinkKind, phone: String, n: Int, t: String) -> Data {
        header(way, what: kind.rawValue, phone: phone, which: String(n), t: t)
    }

    private static func header(_ way: Way, what: String, phone: String, which: String, t: String) -> Data {
        Data([label, way.rawValue, what, phone, which, t].joined(separator: "\n").utf8)
    }

    // MARK: Something asked aloud

    /// What something asked aloud is sealed under, by itself, the moment it is asked: "said" in place of a kind, its own id
    /// in place of a counter, and when it was asked. So the home keeps only what it can't open, and one can't be passed off
    /// as another or as a message. Nil when a field couldn't be a line of it.
    private static func saidHeader(id: String, at: String, phone: String) -> Data? {
        guard (8...64).contains(id.utf8.count), id.utf8.allSatisfy(alphabet.contains), HomeLink.date(at) != nil, UUID(uuidString: phone) != nil else { return nil }
        return header(.toPhone, what: "said", phone: phone, which: id, t: at)
    }

    /// Opens one. It has no signature of its own: the answer that carried it was signed by the home.
    static func openSaid(_ text: String, id: String, at: String, phone: String, with mine: HomeLinkKeys) throws -> Data {
        guard let header = saidHeader(id: id, at: at, phone: phone), let box = data(text), box.count > encapsulatedKeyBytes + tagBytes else { throw HomeLinkError.cannotOpen }
        return try unseal(box, header, with: mine)
    }

    /// The home's half, for the pretend home and the tests.
    static func sealSaid(_ plain: Data, id: String, at: String, phone: String, to other: HomeLinkPublicKeys) throws -> String {
        guard let header = saidHeader(id: id, at: at, phone: phone), let key = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: other.seal) else { throw HomeLinkError.badKey }
        var sender = try HPKE.Sender(recipientKey: key, ciphersuite: suite, info: header)
        let ciphertext = try sender.seal(plain)
        return text(sender.encapsulatedKey + ciphertext)
    }

    public static func seal(_ plain: Data, _ way: Way, kind: HomeLinkKind, phone: String, n: Int, at: Date,
                            to other: HomeLinkPublicKeys, by mine: HomeLinkKeys) throws -> HomeLinkEnvelope {
        guard plain.count <= HomeLink.maxPlain else { throw HomeLinkError.tooBig }
        let t = HomeLink.stamp(at)
        let header = header(way, kind: kind, phone: phone, n: n, t: t)
        guard let recipient = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: other.seal),
              let signer = try? Curve25519.Signing.PrivateKey(rawRepresentation: mine.sign) else { throw HomeLinkError.badKey }
        var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: suite, info: header)
        let ciphertext = try sender.seal(plain)
        let box = sender.encapsulatedKey + ciphertext
        let signature = try signer.signature(for: signed(header, box))
        return HomeLinkEnvelope(v: HomeLink.version, kind: kind, phone: phone, n: n, t: t, box: text(box), sig: text(signature))
    }

    /// Opens a message from the other side. The signature is checked first, and every failure is the same error.
    public static func open(_ envelope: HomeLinkEnvelope, _ way: Way, from other: HomeLinkPublicKeys, with mine: HomeLinkKeys) throws -> Data {
        try check(envelope, way, from: other)
        return try unseal(envelope, way, with: mine)
    }

    /// The home's answer to `asked`: the same kind, phone and counter, or it is refused.
    public static func openAnswer(_ data: Data, to asked: HomeLinkEnvelope, from home: HomeLinkPublicKeys, with mine: HomeLinkKeys) throws -> Data {
        guard data.count <= HomeLink.maxBody else { throw HomeLinkError.tooBig }
        guard let answer = try? JSONDecoder().decode(HomeLinkEnvelope.self, from: data) else { throw HomeLinkError.unreadable }
        guard answer.kind == asked.kind, answer.phone == asked.phone, answer.n == asked.n else { throw HomeLinkError.notTheAnswer }
        return try open(answer, .toPhone, from: home, with: mine)
    }

    static func check(_ envelope: HomeLinkEnvelope, _ way: Way, from other: HomeLinkPublicKeys) throws {
        let (header, box) = try parts(of: envelope, way)
        guard let signature = data(envelope.sig), let signer = try? Curve25519.Signing.PublicKey(rawRepresentation: other.sign),
              signer.isValidSignature(signature, for: signed(header, box)) else { throw HomeLinkError.cannotOpen }
    }

    static func unseal(_ envelope: HomeLinkEnvelope, _ way: Way, with mine: HomeLinkKeys) throws -> Data {
        let (header, box) = try parts(of: envelope, way)
        return try unseal(box, header, with: mine)
    }

    private static func unseal(_ box: Data, _ header: Data, with mine: HomeLinkKeys) throws -> Data {
        do {
            let key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: mine.seal)
            var recipient = try HPKE.Recipient(privateKey: key, ciphersuite: suite, info: header,
                                               encapsulatedKey: Data(box.prefix(encapsulatedKeyBytes)))
            return try recipient.open(Data(box.dropFirst(encapsulatedKeyBytes)))
        } catch {
            throw HomeLinkError.cannotOpen
        }
    }

    private static func parts(of envelope: HomeLinkEnvelope, _ way: Way) throws -> (header: Data, box: Data) {
        guard envelope.v == HomeLink.version, envelope.n > 0, HomeLink.date(envelope.t) != nil,
              UUID(uuidString: envelope.phone) != nil, let box = data(envelope.box),
              box.count > encapsulatedKeyBytes + tagBytes else { throw HomeLinkError.cannotOpen }
        return (header(way, kind: envelope.kind, phone: envelope.phone, n: envelope.n, t: envelope.t), box)
    }

    private static func signed(_ header: Data, _ box: Data) -> Data { header + Data("\n".utf8) + box }

    // MARK: Bytes as text

    static func text(_ data: Data) -> String { PKCE.base64URL(data) }

    private static let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    /// Base64 with the URL-safe alphabet and no padding, and nothing else. Nil for any other text.
    static func data(_ text: String) -> Data? {
        guard !text.isEmpty, text.utf8.allSatisfy(alphabet.contains) else { return nil }
        let plain = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        return Data(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4))
    }

    /// 16 bytes of SHA-256 over what a thing is and its identifier on this phone, in hex. The home gets
    /// this in place of an event's or a reminder's own identifier.
    static func id(_ what: String, _ identifier: String) -> String {
        hash("\(label)\n\(what)\n\(identifier)")
    }

    static func hash(_ text: String) -> String { hash(Data(text.utf8)) }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { byte in (byte < 16 ? "0" : "") + String(byte, radix: 16) }.joined()
    }
}
