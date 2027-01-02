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
// - A payment from "Save a payment" (`SpentPayment`) is one of the 50, sealed the same way under an ending of its
//   own, so it is never read as something captured or counted in the notification. Off until switched on.
// - An email from an Email automation (`SavedEmail`) is one of the 50 too, under an ending of its own, so it stays
//   sealed until it is asked for. It is counted in the notification. Emails have at most two in five of the places
//   (20 of 50), and the oldest gives way when a capture or a payment needs its place.
// - Details from "Add details to Inglenook" (`SavedDetails`) have an ending of their own too, and share the emails' places.
//
// Like `CaptureInbox`, this uses only Foundation and CryptoKit: no vault, no brain, no network.

public enum QuietInbox {
    /// What the Shortcut answers when an email has nothing in it for Inglenook (`EmailWatch.words`). It is here because the
    /// share sheet compiles this file without the rest of the module.
    static let nothingToAdd = "Nothing to add"

    /// Whether a text with no subject or sender, which may be the person's own, is that answer and nothing else.
    static func isOnlyNothing(_ text: String?) -> Bool {
        (text ?? "").lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") == nothingToAdd.lowercased()
    }

    public static let folderName = "quiet"
    public static let settingsName = "quiet.settings"
    public static let missedName = "missed"
    public static let noticedName = "noticed"
    public static let paymentExtension = "payment"
    public static let emailExtension = "email"
    public static let detailsExtension = "details"
    public static let missedPaymentsName = "missed-payments"

    /// How much it may hold and for how long. The app writes the user's choice where the action can
    /// read it; it holds two numbers, whether payments may be saved, and nothing of the family's.
    public struct Limits: Codable, Sendable, Hashable {
        public static let itemChoices = [10, 20, 50]
        public static let dayChoices = [1, 2, 3]
        /// The most, which a setting can only lower.
        public static let mostItems = 50
        public static let mostDays = 3
        public static let standard = Limits(maxItems: mostItems, days: mostDays)

        public var maxItems: Int
        public var days: Int
        /// "Save payments as you spend" is on.
        public var payments: Bool

        public init(maxItems: Int, days: Int, payments: Bool = false) {
            // Never more than the standard: a setting can only make it less.
            self.maxItems = min(max(maxItems, 1), Self.mostItems)
            self.days = min(max(days, 1), Self.mostDays)
            self.payments = payments
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.init(maxItems: (try? c.decode(Int.self, forKey: .maxItems)) ?? Self.mostItems,
                      days: (try? c.decode(Int.self, forKey: .days)) ?? Self.mostDays,
                      payments: (try? c.decode(Bool.self, forKey: .payments)) ?? false)
        }

        enum CodingKeys: String, CodingKey { case maxItems, days, payments }

        /// The most of `maxItems` that may be emails and details together: 20 of 50, 8 of 20, 4 of 10.
        public var maxEmails: Int { max(maxItems * 2 / 5, 1) }

        public var lifetime: TimeInterval { TimeInterval(days) * 24 * 60 * 60 }
    }

    /// Why the action kept nothing.
    public enum Refusal: Error, Equatable, Sendable {
        case captureOff
        case empty
        case full
        case securityCode
        case notWritten
        /// "Save payments as you spend" is off, or Capture is, which turns it off.
        case paymentsOff
        case noAmount
        /// Apple's AI read an email in Shortcuts and found nothing to pass on.
        case nothingInIt

        /// What the Shortcut is told. Never what the text said.
        public var message: String {
            switch self {
            case .captureOff: "Capture is off. Switch it on in Inglenook, Settings, Connections, Capture."
            case .empty: "There was nothing to save."
            case .full: "Inglenook's inbox is full. Open Inglenook to read what's waiting. This one wasn't kept."
            case .securityCode: "That looks like a security code or a sign-in message, so Inglenook didn't keep it."
            case .notWritten: "Inglenook couldn't save it. Nothing was kept."
            case .paymentsOff: "Save payments as you spend is off. Switch it on in Inglenook, in Everyday, Money. Nothing was kept."
            case .noAmount: "There was no amount to save. Nothing was kept."
            case .nothingInIt: "There was nothing to add in that one. Nothing was kept."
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
        case 1: "1 thing couldn't be kept because the inbox was full."
        default: "\(missed) things couldn't be kept because the inbox was full."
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
    var missedPaymentsURL: URL { folder.appendingPathComponent(QuietInbox.missedPaymentsName) }

    // MARK: Settings

    public func limits() -> QuietInbox.Limits {
        guard let data = try? Data(contentsOf: settingsURL),
              let limits = try? JSONDecoder().decode(QuietInbox.Limits.self, from: data) else { return .standard }
        return limits
    }

    /// The app writes the user's choice. Lowering it deletes what no longer fits: emails and details first, and the oldest first.
    public func setLimits(_ limits: QuietInbox.Limits, now: Date) throws {
        try FileManager.default.createDirectory(at: capture.root, withIntermediateDirectories: true)
        // Readable while the phone is locked, since an action may run then.
        try CaptureInboxFolder.write(try JSONEncoder().encode(limits), to: settingsURL, whileLocked: true)
        deleteExpired(now: now)
        for file in oldestFirst(othersWaiting()).dropLast(min(limits.maxEmails, max(limits.maxItems - ownWaiting, 0))) {
            try? FileManager.default.removeItem(at: file.url)
        }
        let files = oldestFirst(waiting() + paymentsWaiting())
        for file in files.dropLast(limits.maxItems) where (try? FileManager.default.removeItem(at: file.url)) != nil {
            if file.url.pathExtension == QuietInbox.paymentExtension { countMissed(in: missedPaymentsURL) }
        }
    }

    /// "Save payments as you spend". Switched off, any payment still sealed here goes, with its count.
    public func setTakesPayments(_ on: Bool, now: Date) throws {
        var limits = limits()
        limits.payments = on
        try setLimits(limits, now: now)
        guard !on else { return }
        for file in paymentsWaiting() { try? FileManager.default.removeItem(at: file.url) }
        clearMissedPayments()
    }

    // MARK: What is waiting

    /// What was captured. Payments aren't among them.
    public func waiting() -> [(url: URL, created: Date)] { sealed(CaptureInbox.fileExtension) }

    public func paymentsWaiting() -> [(url: URL, created: Date)] { sealed(QuietInbox.paymentExtension) }

    /// Emails. Counted without being opened.
    public func emailsWaiting() -> [(url: URL, created: Date)] { sealed(QuietInbox.emailExtension) }

    /// Details from Siri or a Shortcut. Counted without being opened.
    public func detailsWaiting() -> [(url: URL, created: Date)] { sealed(QuietInbox.detailsExtension) }

    /// Emails and details, which share their places.
    func othersWaiting() -> [(url: URL, created: Date)] { emailsWaiting() + detailsWaiting() }

    /// How many things a person handed over will still be waiting to be looked at on `date`. Payments aren't counted, and
    /// nothing is opened.
    public func toLookAt(on date: Date) -> Int {
        let limits = limits()
        return (waiting() + othersWaiting()).count { !isExpired($0.created, now: date, limits: limits) }
    }

    /// Captures and payments: what the person saved themselves.
    var ownWaiting: Int { waiting().count + paymentsWaiting().count }

    /// Everything the limit is on.
    var everythingWaiting: Int { ownWaiting + othersWaiting().count }

    private func oldestFirst(_ files: [(url: URL, created: Date)]) -> [(url: URL, created: Date)] { files.sorted { $0.created < $1.created } }

    /// Makes a place for one more capture or payment: the oldest emails and details give way, and are counted as missed.
    func makePlace(within limits: QuietInbox.Limits) {
        let tooMany = everythingWaiting + 1 - limits.maxItems
        guard tooMany > 0 else { return }
        for file in oldestFirst(othersWaiting()).prefix(tooMany) where (try? FileManager.default.removeItem(at: file.url)) != nil {
            countMissed(in: missedURL)
        }
    }

    private func sealed(_ ending: String) -> [(url: URL, created: Date)] {
        let files = FileManager.default
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [] }
        return names.filter { $0.pathExtension == ending }.map { url in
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
        for file in waiting() + othersWaiting() where isExpired(file.created, now: now, limits: limits) {
            if (try? FileManager.default.removeItem(at: file.url)) != nil { deleted += 1 }
        }
        // A payment that goes unread is counted, since a month would look smaller than it was.
        for file in paymentsWaiting() where isExpired(file.created, now: now, limits: limits) {
            if (try? FileManager.default.removeItem(at: file.url)) != nil {
                deleted += 1
                countMissed(in: missedPaymentsURL)
            }
        }
        return deleted
    }

    /// How many couldn't be kept because it was full, since the app last read it.
    public func missed() -> Int { count(in: missedURL) }

    /// How many payments were too many or waited too long, since the app last read it.
    public func missedPayments() -> Int { count(in: missedPaymentsURL) }

    public func clearMissedPayments() { try? FileManager.default.removeItem(at: missedPaymentsURL) }

    private func count(in url: URL) -> Int {
        (try? String(contentsOf: url, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
    }

    // MARK: The action's side

    /// Seals what a Shortcut handed over and keeps it, without opening the app. Nil when kept.
    public func put(text: String?, link: String? = nil, now: Date) -> QuietInbox.Refusal? {
        guard let key = capture.publicKey() else { return .captureOff }
        guard link != nil || !QuietInbox.isOnlyNothing(text) else { return .nothingInIt }
        deleteExpired(now: now)
        let limits = limits()
        guard ownWaiting < limits.maxItems else {
            countMissed(in: missedURL)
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
            makePlace(within: limits)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            CaptureInboxFolder.excludeFromBackup(folder)
            let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(CaptureInbox.fileExtension)
            try CaptureInboxFolder.write(sealed, to: url, whileLocked: true)
            return nil
        } catch {
            return .notWritten
        }
    }

    func countMissed(in url: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? CaptureInboxFolder.write(Data(String(count(in: url) + 1).utf8), to: url, whileLocked: true)
    }

    // MARK: The day's notification

    /// The count-only notification, at most once a day. Remembers only the day it went.
    public func noticeIfDue(now: Date, calendar: Calendar = .current) -> String? {
        deleteExpired(now: now)
        let last = (try? String(contentsOf: noticedURL, encoding: .utf8)).flatMap { TimeInterval($0) }.map(Date.init(timeIntervalSince1970:))
        guard let text = QuietInbox.notice(waiting: waiting().count + othersWaiting().count, lastNoticed: last, now: now, calendar: calendar) else { return nil }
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
