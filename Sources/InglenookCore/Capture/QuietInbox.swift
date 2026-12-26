import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// The quiet inbox, for the "Save for Inglenook" Shortcuts action (Michael's decision of 26 Dec
// 2026, and his yes to the change to rule 10). The action never opens the app: it seals what a
// Shortcut hands it to Capture's public key, as the share extension does, and leaves it in the app
// group for the app to open after Face ID.
//
// - Up to 50 items, each sealed to Capture's key, so only the private key in the vault opens them.
// - Deleted once read, or unread after 3 days. Settings can make that less: fewer items, fewer days.
// - When it is full, the action keeps nothing and adds one to a count, and the app says how many
//   were missed. The count is a number and nothing else.
// - At most one notification a day, and it says only how many are waiting.
// - Security codes are refused before anything is sealed (`SecurityCodes`).
// - Switching Capture off deletes the key, this inbox and its count.
//
// Like `CaptureInbox`, this uses only Foundation and CryptoKit: no vault, no brain, no network.

public enum QuietInbox {
    public static let folderName = "quiet"
    public static let settingsName = "quiet.settings"
    public static let missedName = "missed"
    public static let noticedName = "noticed"

    /// How much it may hold and for how long. The app writes the user's choice where the action can
    /// read it; it holds two numbers and nothing of the family's.
    public struct Limits: Codable, Sendable, Hashable {
        public static let itemChoices = [10, 20, 50]
        public static let dayChoices = [1, 2, 3]
        /// The most, which a setting can only lower.
        public static let mostItems = 50
        public static let mostDays = 3
        public static let standard = Limits(maxItems: mostItems, days: mostDays)

        public var maxItems: Int
        public var days: Int

        public init(maxItems: Int, days: Int) {
            // Never more than the standard: a setting can only make it less.
            self.maxItems = min(max(maxItems, 1), Self.mostItems)
            self.days = min(max(days, 1), Self.mostDays)
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(maxItems: (try? c.decode(Int.self, forKey: .maxItems)) ?? Self.mostItems,
                      days: (try? c.decode(Int.self, forKey: .days)) ?? Self.mostDays)
        }

        enum CodingKeys: String, CodingKey { case maxItems, days }

        public var lifetime: TimeInterval { TimeInterval(days) * 24 * 60 * 60 }
    }

    /// Why the action kept nothing.
    public enum Refusal: Error, Equatable, Sendable {
        case captureOff
        case empty
        case full
        case securityCode
        case notWritten

        /// What the Shortcut is told. Never what the text said.
        public var message: String {
            switch self {
            case .captureOff: "Capture is off. Switch it on in Inglenook, Settings, Connections, Capture."
            case .empty: "There was nothing to save."
            case .full: "Inglenook's inbox is full. Open Inglenook to read what's waiting. This one wasn't kept."
            case .securityCode: "That looks like a security code or a sign-in message, so Inglenook didn't keep it."
            case .notWritten: "Inglenook couldn't save it. Nothing was kept."
            }
        }
    }

    /// The day's notification, or nil: only a count, and only when something is waiting and none
    /// went today.
    public static func notice(waiting: Int, lastNoticed: Date?, now: Date, calendar: Calendar = .current) -> String? {
        guard waiting > 0 else { return nil }
        if let lastNoticed, calendar.isDate(lastNoticed, inSameDayAs: now) { return nil }
        return waiting == 1 ? "1 thing is saved for Inglenook." : "\(waiting) things are saved for Inglenook."
    }

    /// What the app says after reading, when some couldn't be kept.
    public static func missedLine(_ missed: Int) -> String? {
        switch missed {
        case ..<1: nil
        case 1: "1 thing couldn't be saved because the inbox was full."
        default: "\(missed) things couldn't be saved because the inbox was full."
        }
    }
}

/// The quiet inbox's files: `quiet/` beside Capture's own, in the app group.
public struct QuietInboxFolder: Sendable {
    public let capture: CaptureInboxFolder

    public init(root: URL) {
        capture = CaptureInboxFolder(root: root)
    }

    var folder: URL { capture.root.appendingPathComponent(QuietInbox.folderName, isDirectory: true) }
    var settingsURL: URL { capture.root.appendingPathComponent(QuietInbox.settingsName) }
    var missedURL: URL { folder.appendingPathComponent(QuietInbox.missedName) }
    var noticedURL: URL { folder.appendingPathComponent(QuietInbox.noticedName) }

    // MARK: Settings

    public func limits() -> QuietInbox.Limits {
        guard let data = try? Data(contentsOf: settingsURL),
              let limits = try? JSONDecoder().decode(QuietInbox.Limits.self, from: data) else { return .standard }
        return limits
    }

    /// The app writes the user's choice. Lowering it deletes what no longer fits, oldest first.
    public func setLimits(_ limits: QuietInbox.Limits, now: Date) throws {
        try FileManager.default.createDirectory(at: capture.root, withIntermediateDirectories: true)
        try CaptureInboxFolder.write(try JSONEncoder().encode(limits), to: settingsURL)
        deleteExpired(now: now)
        let files = waiting().sorted { $0.created < $1.created }
        for file in files.dropLast(limits.maxItems) { try? FileManager.default.removeItem(at: file.url) }
    }

    // MARK: What is waiting

    public func waiting() -> [(url: URL, created: Date)] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return names.filter { $0.pathExtension == CaptureInbox.fileExtension }.map { url in
            let attributes = (try? files.attributesOfItem(atPath: url.path)) ?? [:]
            let dates = [attributes[.creationDate], attributes[.modificationDate]].compactMap { $0 as? Date }
            return (url, dates.min() ?? .distantPast)
        }
    }

    func isExpired(_ created: Date, now: Date, limits: QuietInbox.Limits) -> Bool {
        let age = now.timeIntervalSince(created)
        return age >= limits.lifetime || age < -CaptureInbox.clockSlack
    }

    /// Deletes everything past its days, unread. Needs no key, so it runs before unlock.
    @discardableResult
    public func deleteExpired(now: Date) -> Int {
        let limits = limits()
        var deleted = 0
        for file in waiting() where isExpired(file.created, now: now, limits: limits) {
            if (try? FileManager.default.removeItem(at: file.url)) != nil { deleted += 1 }
        }
        return deleted
    }

    /// How many couldn't be kept because it was full, since the app last read it.
    public func missed() -> Int {
        (try? String(contentsOf: missedURL, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }

    // MARK: The action's side

    /// Seals what a Shortcut handed over and keeps it, without opening the app. Nil when kept.
    public func put(text: String?, link: String? = nil, now: Date) -> QuietInbox.Refusal? {
        guard let key = capture.publicKey() else { return .captureOff }
        deleteExpired(now: now)
        let limits = limits()
        guard waiting().count < limits.maxItems else {
            countMissed()
            return .full
        }
        let item: CaptureInbox.Item
        switch CaptureInbox.Item.prepare(kind: link != nil && (text ?? "").isEmpty ? .link : .text, text: text, link: link, sharedAt: now) {
        case .success(let ready): item = ready
        case .failure(.securityCode): return .securityCode
        case .failure: return .empty
        }
        // Checked again here, where everything is sealed.
        guard SecurityCodes.kept(item.text) == item.text || item.text.isEmpty,
              !(item.link.map(SecurityCodes.isSecurityMessage) ?? false) else { return .securityCode }
        do {
            let sealed = try CaptureInbox.seal(item, to: key)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            CaptureInboxFolder.excludeFromBackup(folder)
            let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(CaptureInbox.fileExtension)
            try CaptureInboxFolder.write(sealed, to: url, whileLocked: true)
            return nil
        } catch {
            return .notWritten
        }
    }

    func countMissed() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? CaptureInboxFolder.write(Data(String(missed() + 1).utf8), to: missedURL, whileLocked: true)
    }

    // MARK: The day's notification

    /// The count-only notification, at most once a day. Remembers only the day it went.
    public func noticeIfDue(now: Date, calendar: Calendar = .current) -> String? {
        deleteExpired(now: now)
        let last = (try? String(contentsOf: noticedURL, encoding: .utf8)).flatMap { TimeInterval($0) }.map(Date.init(timeIntervalSince1970:))
        guard let text = QuietInbox.notice(waiting: waiting().count, lastNoticed: last, now: now, calendar: calendar) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? CaptureInboxFolder.write(Data(String(now.timeIntervalSince1970).utf8), to: noticedURL, whileLocked: true)
        return text
    }

    // MARK: The app's side, after Face ID

    /// Reads and deletes the items waiting, oldest first, opens those in date, and returns them with
    /// how many were missed. The missed count goes back to nought.
    /// - Parameter mostCharacters: as much as Capture reads at once. What doesn't fit stays sealed
    ///   where it is, for the next time (`waiting()`), so nothing is cut off. At least one is read.
    public func drain(with privateKey: Curve25519.KeyAgreement.PrivateKey, now: Date,
                      mostCharacters: Int = .max) -> (items: [CaptureInbox.Item], missed: Int) {
        let limits = limits()
        var items: [CaptureInbox.Item] = []
        var characters = 0
        for file in waiting().sorted(by: { $0.created < $1.created }) {
            let data = isExpired(file.created, now: now, limits: limits) ? nil : try? Data(contentsOf: file.url)
            guard let data, let item = try? CaptureInbox.open(data, with: privateKey),
                  !isExpired(item.sharedAt, now: now, limits: limits) else {
                try? FileManager.default.removeItem(at: file.url)
                continue
            }
            // With the blank line between two, as `CaptureInbox.handoverText` writes them.
            let length = item.text.count + (item.link?.count ?? 0) + 3
            if !items.isEmpty, characters + length > mostCharacters { break }
            try? FileManager.default.removeItem(at: file.url)
            characters += length
            items.append(item)
        }
        let missed = missed()
        try? FileManager.default.removeItem(at: missedURL)
        return (items.sorted { $0.sharedAt < $1.sharedAt }, missed)
    }

    /// Switching Capture off: every item, the count and the day, with the settings.
    public func erase() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: settingsURL)
    }
}
