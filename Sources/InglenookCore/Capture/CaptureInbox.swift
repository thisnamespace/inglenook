import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Capture's sealed inbox (docs/plans/capture.md, option D, and rule 10). The share extension can't
// open the vault, so it seals what it read to a public key the app leaves in the app group, and the
// app opens it after Face ID with the private key from the vault.
//
// - Keying. Switching Capture on makes a Curve25519 key pair. The private half goes in the vault;
//   the public half (32 bytes, not secret) goes in the app group as `capture.pub`.
// - Sealing. HPKE base mode: X25519, HKDF-SHA256, ChaCha20-Poly1305, info `inglenook.capture.v1`.
//   Each seal uses a fresh ephemeral key that is never kept, so the extension can't open what it
//   wrote, even a moment later.
// - Storing. `inbox/<random UUID>.sealed`, with complete file protection and excluded from backups.
//   At most 10 items, each holding at most 20,000 characters of text: never the image.
// - Deleting. Anything over 3 days old is deleted unread, by the app at launch before unlock and by
//   the extension each time it runs. After Face ID the app reads each file, deletes it, and keeps the
//   text in memory only. Switching Capture off deletes the public key, the inbox and the private key.
//
// This file is compiled into the share extension as well as InglenookCore, so it uses nothing but
// Foundation and CryptoKit: the extension gets no vault, no brain and no network.

public enum CaptureInbox {
    /// The most items waiting at once. The extension refuses more and says so.
    public static let maxItems = 10
    /// The most text kept from one share, the same as `CaptureReader.maxCharacters`.
    public static let maxCharacters = 20_000
    /// The longest link kept. Links are never fetched; one goes in an event's notes.
    public static let maxLinkCharacters = 2_000
    /// How long an item may wait before it is deleted unread.
    /// 3 days, as the quiet inbox (Pip's decision, 2 Jan 2027).
    public static let lifetime: TimeInterval = 3 * 24 * 60 * 60
    /// A file dated this far in the future came from a clock that was wrong, so it is not trusted to expire.
    static let clockSlack: TimeInterval = 60 * 60

    static let suite = HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .chaChaPoly)
    static let info = Data("inglenook.capture.v1".utf8)
    /// The first bytes of every sealed file, also bound in as associated data.
    static let magic = Data("ICI1".utf8)
    /// An X25519 encapsulated key is 32 bytes.
    static let encapsulatedKeyBytes = 32

    public static let publicKeyName = "capture.pub"
    public static let inboxName = "inbox"
    public static let fileExtension = "sealed"

    /// One shared item, as the extension seals it.
    public struct Item: Codable, Equatable, Sendable {
        public enum Kind: String, Codable, Sendable {
            /// Text from the sharing app.
            case text
            /// Text read from a picture on the device. The picture itself is never kept.
            case image
            /// A link, with any title the sharing app gave. Never fetched.
            case link
        }

        public var kind: Kind
        public var text: String
        public var link: String?
        public var sharedAt: Date
        /// The pictures the text was read from, each known only by a fingerprint of its bytes, so
        /// Inglenook can later offer to delete the original from Photos when it is certainly the
        /// same picture. Never the picture itself.
        public var pictures: [CapturePicture] = []

        public init(kind: Kind, text: String, link: String?, sharedAt: Date, pictures: [CapturePicture] = []) {
            self.kind = kind
            self.text = text
            self.link = link
            self.sharedAt = sharedAt
            self.pictures = pictures
        }

        enum CodingKeys: String, CodingKey { case kind, text, link, sharedAt, pictures }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decode(Kind.self, forKey: .kind)
            text = try c.decode(String.self, forKey: .text)
            link = try c.decodeIfPresent(String.self, forKey: .link)
            sharedAt = try c.decode(Date.self, forKey: .sharedAt)
            // Items sealed before pictures had fingerprints.
            pictures = (try? c.decodeIfPresent([CapturePicture].self, forKey: .pictures)) ?? []
        }

        /// Trims the text and the link and cuts each to its limit. Nil when there is nothing left,
        /// or when it was a security code (`prepare` says which).
        public static func make(kind: Kind, text: String?, link: String?, sharedAt: Date,
                                pictures: [CapturePicture] = []) -> Item? {
            try? prepare(kind: kind, text: text, link: link, sharedAt: sharedAt, pictures: pictures).get()
        }

        /// As `make`, saying why nothing is kept. Each line with a one-time code, a sign-in or reset
        /// link or a bank security message is left out, and a sign-in link shared on its own
        /// (`SecurityCodes`); the rest is kept. Nothing about what went is logged, and there is no
        /// way to keep such a line: security codes are never sealed into the inbox (answer 36).
        public static func prepare(kind: Kind, text: String?, link: String?, sharedAt: Date,
                                   pictures: [CapturePicture] = []) -> Result<Item, Problem> {
            let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let screened = SecurityCodes.screen(raw)
            let linkIsSignIn = link.map { SecurityCodes.isSecurityLine($0) } ?? false
            let words = screened.isEmpty ? "" : screened.text
            let address = linkIsSignIn ? nil : link
            // A picture with a line left out wasn't shown in full, so it is never offered for deleting.
            let fingerprints = screened.leftOut > 0 ? [] : pictures
            guard let item = trimmed(kind: kind, text: words, link: address, sharedAt: sharedAt, pictures: fingerprints) else {
                return .failure(screened.leftOut > 0 || linkIsSignIn ? .securityCode : .empty)
            }
            return .success(item)
        }

        /// How many lines of a share `prepare` would leave out, a sign-in link counting as one, so the
        /// share sheet can say why.
        public static func leftOut(text: String?, link: String?) -> Int {
            let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return SecurityCodes.screen(raw).leftOut + ((link.map { SecurityCodes.isSecurityLine($0) } ?? false) ? 1 : 0)
        }

        static func trimmed(kind: Kind, text: String, link: String?, sharedAt: Date,
                            pictures: [CapturePicture] = []) -> Item? {
            var words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if words.count > maxCharacters { words = String(words.prefix(maxCharacters)) }
            var address = link?.trimmingCharacters(in: .whitespacesAndNewlines)
            if address?.isEmpty == true || (address?.count ?? 0) > maxLinkCharacters { address = nil }
            guard !words.isEmpty || address != nil else { return nil }
            // Whole seconds: all an expiry needs, and exactly what the sealed JSON keeps.
            let second = Date(timeIntervalSince1970: sharedAt.timeIntervalSince1970.rounded(.down))
            // A picture whose text couldn't be read is never offered for deleting.
            return Item(kind: kind, text: words, link: address, sharedAt: second, pictures: words.isEmpty ? [] : pictures)
        }
    }

    public enum Problem: Error, Equatable, Sendable {
        /// No public key in the app group: Capture is off in Inglenook.
        case captureOff
        /// `maxItems` are already waiting.
        case full
        /// Nothing to keep.
        case empty
        /// It held a security code, a password reset, a sign-in link or a bank security message.
        case securityCode
        /// The file couldn't be written, as when the phone is locked.
        case notWritten
        case malformed

        public var message: String {
            switch self {
            case .captureOff: "Capture is off. Turn it on in Inglenook, in Settings, Connections, then share this again. Nothing was kept."
            case .full: "Inglenook already has \(CaptureInbox.maxItems) things waiting. Open Inglenook to read them, then share this again. Nothing was kept."
            case .empty: "Inglenook couldn't find any text in that. Nothing was kept."
            case .securityCode: "That looks like a one-time code or a sign-in message, so Inglenook didn't keep it."
            case .notWritten, .malformed: "Inglenook couldn't keep that. Nothing was kept. Open Inglenook and use Capture instead."
            }
        }
    }

    // MARK: Keys

    /// A new key pair, made when Capture is switched on. The private half goes in the vault.
    public static func newPrivateKey() -> Curve25519.KeyAgreement.PrivateKey {
        Curve25519.KeyAgreement.PrivateKey()
    }

    // MARK: Sealing

    /// Seals an item to the public key. Only the matching private key opens it.
    public static func seal(_ item: Item, to publicKey: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return try seal(plain: try encoder.encode(item), to: publicKey)
    }

    /// The sealing itself, for anything small. `info` names what it is for, so one kind can't be opened as another.
    static func seal(plain: Data, to publicKey: Curve25519.KeyAgreement.PublicKey, info: Data = CaptureInbox.info) throws -> Data {
        var sender = try HPKE.Sender(recipientKey: publicKey, ciphersuite: suite, info: info)
        let sealed = try sender.seal(plain, authenticating: magic)
        return magic + sender.encapsulatedKey + sealed
    }

    /// Opens a sealed item with the private key from the vault. Throws for another key or any change.
    public static func open(_ data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> Item {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(Item.self, from: try open(sealed: data, with: privateKey))
    }

    static func open(sealed data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey, info: Data = CaptureInbox.info) throws -> Data {
        let bytes = Data(data)
        guard bytes.count > magic.count + encapsulatedKeyBytes, bytes.prefix(magic.count) == magic else {
            throw Problem.malformed
        }
        let encapsulated = bytes.dropFirst(magic.count).prefix(encapsulatedKeyBytes)
        let sealed = bytes.dropFirst(magic.count + encapsulatedKeyBytes)
        var recipient = try HPKE.Recipient(privateKey: privateKey, ciphersuite: suite, info: info,
                                           encapsulatedKey: Data(encapsulated))
        return try recipient.open(Data(sealed), authenticating: magic)
    }

    // MARK: Expiry

    /// True when an item written at `created` must be deleted unread at `now`: after `lifetime`, or
    /// when its date is well in the future, which only a wrong clock gives.
    public static func isExpired(created: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(created)
        return age >= lifetime || age < -clockSlack
    }

    // MARK: Handing over

    /// The text the Capture sheet reads from the items drained, oldest first. A link goes on its own
    /// line, where `CaptureReader` finds it for an event's notes. Cut to `maxCharacters`.
    public static func handoverText(_ items: [Item]) -> String? {
        let parts = items.sorted { $0.sharedAt < $1.sharedAt }.compactMap { item -> String? in
            var lines = item.text.isEmpty ? [] : [item.text]
            if let link = item.link, !item.text.contains(link) { lines.append(link) }
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
        guard !parts.isEmpty else { return nil }
        return String(parts.joined(separator: "\n\n").prefix(maxCharacters))
    }
}

/// The inbox's files in a folder: the app group's container on the phone, a temporary folder in tests.
/// Plain file handling; only `drain(with:now:)` needs a key, and that key is only ever in the app.
public struct CaptureInboxFolder: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var publicKeyURL: URL { root.appendingPathComponent(CaptureInbox.publicKeyName) }
    public var inboxURL: URL { root.appendingPathComponent(CaptureInbox.inboxName, isDirectory: true) }

    // MARK: The public key

    /// The key the extension seals to, or nil while Capture is off.
    public func publicKey() -> Curve25519.KeyAgreement.PublicKey? {
        guard let data = try? Data(contentsOf: publicKeyURL) else { return nil }
        return try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: data)
    }

    /// Leaves the public key where the extension and the Shortcuts actions can read it. It isn't secret, and
    /// an action may run while the phone is locked, so it can be read then. Written each time, so one an
    /// earlier version left unreadable while locked is put right.
    public func publish(_ key: Curve25519.KeyAgreement.PublicKey) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Self.write(key.rawRepresentation, to: publicKeyURL, whileLocked: true)
    }

    // MARK: What is waiting

    /// The sealed files and when each was written. No key needed, and nothing read.
    public func waiting() -> [(url: URL, created: Date)] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(at: inboxURL, includingPropertiesForKeys: nil) else { return [] }
        return names.filter { $0.pathExtension == CaptureInbox.fileExtension }.map { url in
            let attributes = (try? files.attributesOfItem(atPath: url.path)) ?? [:]
            let dates = [attributes[.creationDate], attributes[.modificationDate]].compactMap { $0 as? Date }
            // The earlier of the two, so touching a file can't keep it longer.
            return (url, dates.min() ?? .distantPast)
        }
    }

    /// How many will still be waiting on `date`. Nothing is opened.
    public func toLookAt(on date: Date) -> Int {
        waiting().count { !CaptureInbox.isExpired(created: $0.created, now: date) }
    }

    /// Deletes every file over 3 days old, unread. Needs no key, so it runs before unlock.
    @discardableResult
    public func deleteExpired(now: Date) -> Int {
        var deleted = 0
        for file in waiting() where CaptureInbox.isExpired(created: file.created, now: now) {
            if (try? FileManager.default.removeItem(at: file.url)) != nil { deleted += 1 }
        }
        return deleted
    }

    // MARK: The extension's side

    /// Seals an item to the published key and writes it, after deleting expired files. Refuses when
    /// Capture is off or `maxItems` are waiting. The extension holds no private key, so it can't read
    /// back what it wrote. Nil when it was kept, otherwise why not. An item with a security code is
    /// always refused: nothing can ask for one to be sealed (answer 36).
    public func put(_ item: CaptureInbox.Item?, now: Date) -> CaptureInbox.Problem? {
        guard let key = publicKey() else { return .captureOff }
        deleteExpired(now: now)
        guard waiting().count < CaptureInbox.maxItems else { return .full }
        guard let item else { return .empty }
        // Checked again here, where everything is sealed, whoever made the item.
        guard SecurityCodes.screen(item.text).leftOut == 0,
              !(item.link.map { SecurityCodes.isSecurityLine($0) } ?? false) else { return .securityCode }
        do {
            let sealed = try CaptureInbox.seal(item, to: key)
            try FileManager.default.createDirectory(at: inboxURL, withIntermediateDirectories: true)
            Self.excludeFromBackup(inboxURL)
            let url = inboxURL.appendingPathComponent(UUID().uuidString).appendingPathExtension(CaptureInbox.fileExtension)
            try Self.write(sealed, to: url)
            return nil
        } catch {
            return .notWritten
        }
    }

    // MARK: The app's side, after Face ID

    /// Reads every file into memory and deletes it, then opens those still in date with the vault's
    /// private key. A file that is out of date, sealed to an older key, or changed, is deleted unread.
    /// - Parameter mostCharacters: what Capture reads at once. An item past it stays sealed for next time,
    ///   rather than being deleted and cut off.
    public func drain(with privateKey: Curve25519.KeyAgreement.PrivateKey, now: Date,
                      mostCharacters: Int = CaptureInbox.maxCharacters) -> [CaptureInbox.Item] {
        var items: [CaptureInbox.Item] = []
        var characters = 0
        for file in waiting().sorted(by: { $0.created < $1.created }) {
            let data = CaptureInbox.isExpired(created: file.created, now: now) ? nil : try? Data(contentsOf: file.url)
            guard let data, let item = try? CaptureInbox.open(data, with: privateKey),
                  !CaptureInbox.isExpired(created: item.sharedAt, now: now) else {
                try? FileManager.default.removeItem(at: file.url)
                continue
            }
            // With the blank line between two, as `handoverText` writes them.
            let length = item.text.count + (item.link?.count ?? 0) + 3
            if !items.isEmpty, characters + length > mostCharacters { break }
            try? FileManager.default.removeItem(at: file.url)
            characters += length
            items.append(item)
        }
        return items.sorted { $0.sharedAt < $1.sharedAt }
    }

    /// Switching Capture off: the public key and every file waiting. The app drops the private key too.
    public func erase() {
        try? FileManager.default.removeItem(at: inboxURL)
        try? FileManager.default.removeItem(at: publicKeyURL)
        // The quiet inbox is sealed to the same key, so it goes with it.
        QuietInboxFolder(root: root).erase()
    }

    // MARK: Files

    /// - Parameter whileLocked: for the quiet inbox and the public key, which a Shortcut may need while the
    ///   phone is locked. Readable once the phone has been unlocked after starting up; what it holds is sealed
    ///   to a key only the vault has, so that opens nothing.
    static func write(_ data: Data, to url: URL, whileLocked: Bool = false) throws {
        #if os(iOS)
        if whileLocked {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            excludeFromBackup(url)
            return
        }
        // Unreadable while the phone is locked.
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        excludeFromBackup(url)
    }

    /// Its own copy of `BackupExclusion.exclude`: the share extension is built from this file
    /// alone, not the whole of InglenookCore.
    static func excludeFromBackup(_ url: URL) {
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = url
        try? url.setResourceValues(values)
        #endif
    }
}

/// A picture shared to Inglenook, known only by a fingerprint: the SHA-256 of its bytes as the
/// sharing app handed them over, and their count. An identical file in Photos is certainly the same
/// picture; anything else is not.
public struct CapturePicture: Codable, Hashable, Sendable {
    public var sha256: String
    public var byteCount: Int

    public init(sha256: String, byteCount: Int) {
        self.sha256 = sha256
        self.byteCount = byteCount
    }

    /// The fingerprint of these bytes, taken before the picture is scaled down to be read.
    public init(of data: Data) {
        sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        byteCount = data.count
    }

    /// True only when these bytes are exactly the shared picture's.
    public func matches(_ data: Data) -> Bool {
        data.count == byteCount && CapturePicture(of: data).sha256 == sha256
    }
}
