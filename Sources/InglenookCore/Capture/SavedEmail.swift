import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Emails that matter, by themselves (30 Dec 2026). The Shortcuts app has an Email automation, which runs when an
// email from someone comes in to any account in Apple's Mail app. It hands the email to "Save for Inglenook", which
// seals it in the quiet inbox like anything else, with who sent it and its subject kept beside the words.
//
// - Nobody signs in to anything, and nothing is sent: the email is already on the device.
// - It is one of the quiet inbox's 50, of which at most 20 are emails, for its 3 days, under an ending of its own, so Inglenook can say how many are
//   waiting without opening one. It is opened when the person taps, and deleted then.
// - A line with a security code goes, as in anything shared. One whose subject is about a code is refused whole.
// - What it says is someone else's words. Every date found in it waits for a tap (rule 4), and links are never opened.

/// An email a Shortcut handed over.
public struct SavedEmail: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// As it was given, and it can say anything. Empty when only an address was.
    public let senderName: String
    /// Empty when Shortcuts gave only a name.
    public let senderAddress: String
    public let subject: String
    public let body: String
    /// When it was handed over, to the second.
    public let cameAt: Date

    static let longestLine = 200

    init(id: UUID = UUID(), senderName: String, senderAddress: String, subject: String, body: String, cameAt: Date) {
        self.id = id
        self.senderName = senderName
        self.senderAddress = senderAddress
        self.subject = subject
        self.body = body
        // Whole seconds, as the other sealed things have.
        self.cameAt = Date(timeIntervalSince1970: cameAt.timeIntervalSince1970.rounded(.down))
    }

    // MARK: Reading what Shortcuts gives

    /// Whether what the action was given is an email: it has a subject or a sender, or its text opens with them.
    public static func isOne(text: String?, subject: String?, sender: String?) -> Bool {
        if !oneLine(subject ?? "").isEmpty || !oneLine(sender ?? "").isEmpty { return true }
        return headed(tidied(text ?? "")) != nil
    }

    /// The email as text. Shortcuts may give the words alone, the words with the headers above them, or a web page.
    public static func read(text: String?, subject: String?, sender: String?, now: Date) -> Result<SavedEmail, QuietInbox.Refusal> {
        var subject = oneLine(subject ?? ""), sender = oneLine(sender ?? ""), body = tidied(text ?? "")
        if let head = headed(body) {
            if subject.isEmpty { subject = oneLine(head.subject) }
            if sender.isEmpty { sender = oneLine(head.sender) }
            body = head.body
        }
        body = plain(body)
        // An email turned into text may be only its subject.
        if body == subject { body = "" }
        guard !(subject.isEmpty && body.isEmpty) else { return .failure(.empty) }
        guard !SecurityCodes.isSecurityLine(sender) else { return .failure(.securityCode) }
        // Together, since a code may be under a subject that talks of one.
        let screened = SecurityCodes.screen(subject.isEmpty ? body : subject + "\n" + body)
        if screened.leftOut > 0 {
            guard subject.isEmpty || screened.text.hasPrefix(subject) else { return .failure(.securityCode) }
            body = subject.isEmpty ? screened.text : String(screened.text.dropFirst(subject.count))
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.securityCode) }
        }
        // Account numbers, sort codes and card numbers go from every email, and links from one that asks for money.
        subject = EmailScrub.clean(subject)
        body = EmailScrub.clean(String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(CaptureInbox.maxCharacters)))
        if EmailScrub.asksForMoney(subject + "\n" + body) {
            subject = EmailScrub.withoutLinks(subject)
            body = EmailScrub.withoutLinks(body)
        }
        let who = person(in: sender)
        return .success(SavedEmail(senderName: who.name, senderAddress: who.address, subject: subject, body: body, cameAt: now))
    }

    /// One line, not long, with nothing hidden in it.
    static func oneLine(_ text: String) -> String {
        String(visible(text).split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(longestLine))
    }

    /// Without the invisible characters some senders pad an email with, or that turn words round.
    static func visible(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x00AD, 0x034F, 0x200B, 0x200C, 0x200E, 0x200F, 0x202A...0x202E, 0x2060...0x2069, 0xFEFF: continue
            case 0x00...0x08, 0x0B, 0x0C, 0x0E...0x1F, 0x7F: continue
            default: kept.append(scalar)
            }
        }
        return String(kept)
    }

    private static func tidied(_ text: String) -> String {
        visible(String(text.prefix(CaptureInbox.maxCharacters * 10)))
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A web page's words without its marks. Nothing in it is opened or fetched.
    private static func plain(_ text: String) -> String {
        let isPage = text.range(of: "<(html|body|table|div|p|br|span)\\b[^>]*>", options: [.regularExpression, .caseInsensitive]) != nil
        return isPage ? GmailReader.words(inHTML: text) : text
    }

    private static let headNames: Set<String> = [
        "from", "to", "cc", "bcc", "subject", "date", "sent", "sender", "reply-to", "received", "return-path", "message-id",
        "mime-version", "content-type", "content-transfer-encoding"
    ]

    /// "From: ..." and "Subject: ..." at the top, with the words under them. Nil unless both are there.
    static func headed(_ text: String) -> (sender: String, subject: String, body: String)? {
        let lines = text.components(separatedBy: "\n")
        var found: [String: String] = [:]
        var index = 0
        while index < min(lines.count, 40), let colon = lines[index].firstIndex(of: ":") {
            let name = lines[index][..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            guard headNames.contains(name) else { break }
            if found[name] == nil { found[name] = String(lines[index][lines[index].index(after: colon)...]) }
            index += 1
        }
        guard let sender = found["from"] ?? found["sender"], let subject = found["subject"] else { return nil }
        return (sender, subject, lines[index...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static let addressPattern = "[A-Za-z0-9._%+'-]+@(?:[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?\\.)+[A-Za-z]{2,}"

    /// "Riverside School <office@riverside-school.example.com>", the address alone, or a name alone.
    static func person(in text: String) -> (name: String, address: String) {
        guard let range = text.range(of: addressPattern, options: .regularExpression) else { return (text, "") }
        let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:<>()\"-"))
        let name = text.replacingCharacters(in: range, with: " ").trimmingCharacters(in: edges)
        return (name, text[range].lowercased())
    }

    // MARK: What is shown and found

    /// "Riverside School, office@riverside-school.example.com". The address is always there when it is known, since a
    /// name can say anything.
    public var from: String {
        let parts = [senderName, senderAddress].filter { !$0.isEmpty }
        return parts.isEmpty ? "Sender not given" : parts.joined(separator: ", ")
    }

    public var title: String { subject.isEmpty ? "No subject" : subject }

    /// The words Capture reads: the subject, which says what a date under it is for, then the rest.
    public var words: String {
        String([MailDates.withoutReplyPrefixes(subject), body].filter { !$0.isEmpty }.joined(separator: "\n").prefix(CaptureReader.maxCharacters))
    }

    /// The dates in it still to come, each to add or skip. "Tomorrow" is the day after it came, not after it is read.
    /// - Parameter detect: the platform's own reader of dates, as for any capture. It counts from `now`.
    public func drafts(people: [String], now: Date, calendar: Calendar, detect: (String) -> [DetectedDate] = { _ in [] }) -> [CaptureDraft] {
        let read = CaptureReader.read(words, people: people, now: cameAt, calendar: calendar,
                                      detect: { Self.asItCame(detect($0), came: cameAt, now: now, calendar: calendar) }, readCodes: true)
        let today = calendar.startOfDay(for: now)
        return read.filter { ($0.isAllDay ? max($0.start, $0.end) : $0.start) >= today }.map(marked)
    }

    /// The draft with this email named on its card.
    public func marked(_ draft: CaptureDraft) -> CaptureDraft {
        var draft = draft
        draft.sentBy = from
        return draft
    }

    /// A day named by its distance from today, moved to its distance from the day the email came.
    static func asItCame(_ found: [DetectedDate], came: Date, now: Date, calendar: Calendar) -> [DetectedDate] {
        let start = calendar.startOfDay(for: came)
        guard let late = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: now)).day, late > 0 else { return found }
        return found.map { one in
            var one = one
            let words = one.text.lowercased()
            // A date written out is the same day whenever it is read.
            let isTime = "(?:\\d{1,2}(?:[:.]\\d{2})?\\s*(?:am|pm)|\\d{1,2}[:.]\\d{2})"
            guard words.replacingOccurrences(of: isTime, with: "", options: .regularExpression).allSatisfy({ !$0.isNumber }) else { return one }
            if ["today", "tonight", "tomorrow"].contains(where: { words.contains($0) }) {
                one.date = calendar.date(byAdding: .day, value: -late, to: one.date) ?? one.date
            } else if words.contains("day"), !words.contains("next") {
                while let sooner = calendar.date(byAdding: .day, value: -7, to: one.date), sooner >= start { one.date = sooner }
            }
            return one
        }
    }

    // MARK: Sealing

    func sealed(to key: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        try CaptureInbox.seal(plain: JSONEncoder().encode(self), to: key, info: Self.info)
    }

    static func open(_ data: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> SavedEmail {
        try JSONDecoder().decode(SavedEmail.self, from: CaptureInbox.open(sealed: data, with: key, info: info))
    }

    /// Its own, so it can't be opened as something captured or as a payment.
    private static let info = Data("inglenook.email.v1".utf8)
}

extension QuietInboxFolder {
    // MARK: The action's side

    /// Seals an email and keeps it, without opening the app. Nil when kept.
    public func saveEmail(text: String?, subject: String?, sender: String?, now: Date) -> QuietInbox.Refusal? {
        guard let key = capture.publicKey() else { return .captureOff }
        guard !EmailWatch.isNothingToAdd(text) else { return .nothingInIt }
        // A payment made is nothing to add while payments aren't saved as they are spent.
        if let text, !self.limits().payments, EmailLines.holdsOnlyPaid(text) { return .nothingInIt }
        let email: SavedEmail
        switch SavedEmail.read(text: text, subject: subject, sender: sender, now: now) {
        case .success(let read): email = read
        case .failure(let refusal): return refusal
        }
        deleteExpired(now: now)
        let limits = limits()
        guard othersWaiting().count < limits.maxEmails, everythingWaiting < limits.maxItems else {
            countMissed(in: missedURL)
            return .full
        }
        do {
            let sealed = try email.sealed(to: key)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            CaptureInboxFolder.excludeFromBackup(folder)
            let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(QuietInbox.emailExtension)
            try CaptureInboxFolder.write(sealed, to: url, whileLocked: true)
            return nil
        } catch {
            return .notWritten
        }
    }

    // MARK: The app's side

    /// How many are waiting and when the newest came. Needs no key, and opens none of them.
    public func emailsNews() -> (count: Int, newest: Date?) {
        let waiting = emailsWaiting()
        return (waiting.count, waiting.map(\.created).max())
    }

    /// After Face ID and a tap: opens the ones in date, newest first, and deletes them.
    public func takeEmails(with privateKey: Curve25519.KeyAgreement.PrivateKey, now: Date) -> [SavedEmail] {
        deleteExpired(now: now)
        let limits = limits()
        var emails: [SavedEmail] = []
        for file in emailsWaiting() {
            if let data = try? Data(contentsOf: file.url), let email = try? SavedEmail.open(data, with: privateKey),
               !isExpired(email.cameAt, now: now, limits: limits) {
                emails.append(email)
            }
            try? FileManager.default.removeItem(at: file.url)
        }
        return emails.sorted { $0.cameAt > $1.cameAt }
    }
}
