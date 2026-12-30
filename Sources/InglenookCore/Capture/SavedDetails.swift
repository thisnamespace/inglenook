import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// "Add details to Inglenook" (30 Dec 2026): the few things about one day that Siri or a Shortcut hands over, each in a
// field of its own, such as what it is, the day and what to wear. Siri may have found them in an email. Inglenook is
// given the fields and never the email.
//
// - The action opens nothing and changes nothing. It seals the fields in the quiet inbox, under an ending of their own.
// - They share the emails' places: at most two in five of the inbox, for its days, and the oldest gives way when
//   something the person saved themselves needs its place.
// - A field with a security code in it refuses the lot. Links are left out, and each field is one short line.
// - They fill the event or reminder form as they are. No date is looked for in the words and no brain is shown them,
//   so nothing in a field is an instruction to anything. Each one waits for a tap (rule 4).

/// What Siri or a Shortcut handed over about one day.
public struct SavedDetails: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let what: String
    /// The day, as "2027-01-14", so it is the same day wherever it is opened.
    public let day: String
    /// Minutes after midnight. Nil for all day.
    public let minutes: Int?
    public let place: String
    /// Who it is for, as it was given. A name that isn't in People is only shown.
    public let who: String
    public let bring: [String]
    public let wear: [String]
    /// A few words such as "ballet email".
    public let cameFrom: String
    /// When it was handed over, to the second.
    public let cameAt: Date

    static let longestPlace = 80
    static let longestName = 40
    static let longestSource = 60

    init(id: UUID = UUID(), what: String, day: String, minutes: Int? = nil, place: String = "", who: String = "",
         bring: [String] = [], wear: [String] = [], cameFrom: String = "", cameAt: Date) {
        self.id = id
        self.what = what
        self.day = day
        self.minutes = minutes
        self.place = place
        self.who = who
        self.bring = bring
        self.wear = wear
        self.cameFrom = cameFrom
        // Whole seconds, as the other sealed things have.
        self.cameAt = Date(timeIntervalSince1970: cameAt.timeIntervalSince1970.rounded(.down))
    }

    // MARK: Reading what was given

    /// - Parameter time: only its hour and minute count, whatever day it is on.
    public static func read(what: String?, day: Date, time: Date? = nil, place: String? = nil, who: String? = nil, bring: String? = nil,
                            wear: String? = nil, cameFrom: String? = nil, now: Date, calendar: Calendar = .current) -> Result<SavedDetails, QuietInbox.Refusal> {
        // Together and before anything is cut, since a code may be in one field and what it is for in another.
        let given = [what, place, who, bring, wear, cameFrom].compactMap { $0 }.map(SavedEmail.visible).filter { !$0.isEmpty }
        guard SecurityCodes.screen(given.joined(separator: "\n")).leftOut == 0 else { return .failure(.securityCode) }
        let title = field(what, most: EventDraft.maxTitleLength)
        guard title.rangeOfCharacter(from: .alphanumerics) != nil else { return .failure(.empty) }
        let clock = time.map { calendar.dateComponents([.hour, .minute], from: $0) }
        return .success(SavedDetails(what: title, day: MealDay.stamp(day, calendar: calendar),
                                     minutes: clock.map { ($0.hour ?? 0) * 60 + ($0.minute ?? 0) },
                                     place: field(place, most: longestPlace), who: field(who, most: longestName),
                                     bring: things(bring), wear: things(wear), cameFrom: field(cameFrom, most: longestSource), cameAt: now))
    }

    /// One short line, with no link and nothing hidden in it.
    private static func field(_ text: String?, most: Int) -> String {
        let line = SavedEmail.oneLine(text ?? "")
            .replacingOccurrences(of: "(?:https?://|www\\.)\\S*", with: " ", options: [.regularExpression, .caseInsensitive])
        let tidy = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(tidy.prefix(most)).trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
    }

    /// "Fairy outfit, wings" as two things. Only a comma, a semicolon or a new line parts them.
    private static func things(_ text: String?) -> [String] {
        let parts = (text ?? "").split { $0 == "," || $0 == ";" || $0.isNewline }
        let items = parts.map { field(String($0), most: DayDetails.longestItem).trimmingCharacters(in: CharacterSet(charactersIn: " .")) }
        return Array(items.filter { !$0.isEmpty }.prefix(DayDetails.mostItems))
    }

    // MARK: Saying it back

    /// What Siri reads back before it hands anything over: every field as it will be kept, and nothing else.
    public func readBack(now: Date, calendar: Calendar) -> String {
        var first = what
        if let start = startDate(calendar) {
            first += ", " + EventMatcher.when(start, isAllDay: minutes == nil, calendar)
            // A day long past or far off is more likely a wrong year.
            let away = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: start)).day ?? 0
            if !(0..<330).contains(away) { first += ", \(calendar.component(.year, from: start))" }
        }
        if !place.isEmpty { first += ", at \(place)" }
        if !who.isEmpty { first += ", for \(who)" }
        var lines = [first]
        if !wear.isEmpty { lines.append("Wear: " + wear.joined(separator: ", ")) }
        if !bring.isEmpty { lines.append("Bring: " + bring.joined(separator: ", ")) }
        if !cameFrom.isEmpty { lines.append("From: " + cameFrom) }
        return lines.joined(separator: ". ") + ". Hand this to Inglenook?"
    }

    /// Said once it is kept.
    public static let handedOver = "Handed over. Open Inglenook to look at it and add it."

    // MARK: Filling the form

    /// Nil only when the day isn't one.
    private func startDate(_ calendar: Calendar) -> Date? {
        guard let midnight = MealDay.date(day, calendar: calendar) else { return nil }
        guard let minutes, (0..<1440).contains(minutes) else { return midnight }
        return calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: midnight) ?? midnight
    }

    /// The fields as something found by Capture, for Add or Skip. Every one goes where it belongs as it was given.
    public func draft(people: [String], calendar: Calendar) -> CaptureDraft? {
        guard let start = startDate(calendar) else { return nil }
        let known = people.first { !$0.isEmpty && $0.caseInsensitiveCompare(who) == .orderedSame }
        var details = DayDetails.none
        details.add(wear, to: .wear)
        // Money is something to pay, as it is when Capture reads a letter.
        details.add(bring.filter { !DayDetailsReader.isAmount($0) }, to: .bring)
        details.add(bring.filter { DayDetailsReader.isAmount($0) }, to: .pay)
        if !place.isEmpty { details.place = place }
        let source = cameFrom.isEmpty ? "Siri or a shortcut" : cameFrom
        let line = known == nil && !who.isEmpty ? "\(source), for \(who)" : source
        var draft = CaptureDraft(kind: .event, title: what, start: start, end: minutes == nil ? start : start.addingTimeInterval(3600),
                                 isAllDay: minutes == nil, person: known, line: line, details: details.isEmpty ? nil : details)
        draft.handedOver = true
        return draft
    }

    // MARK: Sealing

    func sealed(to key: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        try CaptureInbox.seal(plain: JSONEncoder().encode(self), to: key, info: Self.info)
    }

    static func open(_ data: Data, with key: Curve25519.KeyAgreement.PrivateKey) throws -> SavedDetails {
        try JSONDecoder().decode(SavedDetails.self, from: CaptureInbox.open(sealed: data, with: key, info: info))
    }

    /// Its own, so it can't be opened as an email, a payment or something captured.
    private static let info = Data("inglenook.details.v1".utf8)
}

extension CaptureDraft {
    /// A reminder has no notes in Inglenook's form, so for fields handed over the place and the things go in its title.
    public var reminderTitle: String {
        guard handedOver == true, let details else { return title }
        let first = title + (details.place.map { ", at \($0)" } ?? "")
        let all = [first, details.line].compactMap { $0 }.joined(separator: ". ")
        return String(all.prefix(EventDraft.maxTitleLength))
    }
}

extension QuietInboxFolder {
    // MARK: The action's side

    /// Why nothing could be handed over just now, known before the person is asked anything. Nil when it could.
    public func detailsRefusal(now: Date) -> QuietInbox.Refusal? {
        guard capture.publicKey() != nil else { return .captureOff }
        deleteExpired(now: now)
        let limits = limits()
        return othersWaiting().count < limits.maxEmails && everythingWaiting < limits.maxItems ? nil : .full
    }

    /// Seals the fields and keeps them, without opening the app. Nil when kept. One that doesn't fit isn't counted as
    /// missed: the person is told there and then.
    public func saveDetails(_ details: SavedDetails, now: Date) -> QuietInbox.Refusal? {
        if let refusal = detailsRefusal(now: now) { return refusal }
        guard let key = capture.publicKey() else { return .captureOff }
        do {
            let sealed = try details.sealed(to: key)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            CaptureInboxFolder.excludeFromBackup(folder)
            let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(QuietInbox.detailsExtension)
            try CaptureInboxFolder.write(sealed, to: url, whileLocked: true)
            return nil
        } catch {
            return .notWritten
        }
    }

    // MARK: The app's side

    /// After Face ID and a tap: opens the ones in date, the newest first, and deletes them.
    public func takeDetails(with privateKey: Curve25519.KeyAgreement.PrivateKey, now: Date) -> [SavedDetails] {
        deleteExpired(now: now)
        let limits = limits()
        var found: [SavedDetails] = []
        for file in detailsWaiting() {
            if let data = try? Data(contentsOf: file.url), let details = try? SavedDetails.open(data, with: privateKey),
               !isExpired(details.cameAt, now: now, limits: limits) {
                found.append(details)
            }
            try? FileManager.default.removeItem(at: file.url)
        }
        return found.sorted { $0.cameAt > $1.cameAt }
    }
}

// MARK: The guide's words

/// "Ask Siri", in Settings, Emails from school and clubs: what works on which iOS, as Apple's pages had it on 30 Dec 2026.
public enum AskSiriGuide {
    public static let phrase = "Add details to Inglenook"
    public static let findingPhrase = "Find the ballet email and add the dress-up day to Inglenook"

    /// - Parameter siriCanFill: this build lets Siri fill the fields itself (Config/Local.xcconfig.example).
    public static func line(siriCanFill: Bool) -> String {
        siriCanFill
            ? "Say \"\(findingPhrase)\". It needs iOS 27.3 and Siri AI, which Apple is still trying out, so it may not work every time."
            : "Say \"\(phrase)\". Siri asks what it is and which day."
    }

    public static func facts(siriCanFill: Bool) -> [String] {
        var facts = [
            "On any iOS 27, Shortcuts has the action Add details to Inglenook, with a box for each thing: what it is, the day, the time, the place, who it's for, what to bring, what to wear and where it came from. It asks you before it hands anything over, so it isn't for a shortcut that runs by itself."
        ]
        if siriCanFill {
            facts.append("Siri may be able to find an email in Apple's Mail app and fill the boxes itself, with iOS 27.3 or later and Siri AI. It hasn't been tried with Inglenook yet. This build is made for Apple's Siri AI Developer Preview, which that needs. In it, Apple stops Siri answering to the app's other phrases, such as \"What's on today in Inglenook\". They still work from Spotlight and the Action button.")
        } else {
            facts.append("Saying \"\(phrase)\" uses the same action. Siri asks only what it is and which day. You can add the rest in the form.")
            facts.append("Siri may be able to find an email and fill the boxes itself, but only with iOS 27.3 or later, Siri AI, and a build made for Apple's Siri AI Developer Preview. This build isn't one, so \"\(findingPhrase)\" won't work in it yet.")
        }
        return facts + [
            "Siri reads the details back and waits for your yes. Inglenook gets only what Siri read out, never the email.",
            "Siri is Apple's. How it reads your email to answer you is up to Apple and your Siri settings, not Inglenook.",
            "They wait sealed with the emails, in the same places and for the same days. Home says how many. A tap opens them, Add puts them in the form, and nothing is added until you save it.",
            "A code or a sign-in message is never kept, and links are left out. No AI in Inglenook is shown them. With Capture off, Siri says so and nothing is kept."
        ]
    }
}
