import Foundation

// "Emails from school and clubs" (30 Dec 2026): who to put in the Shortcuts app's Email automation, so that their
// emails reach Inglenook by themselves (`SavedEmail`). The list is only to copy from. Inglenook can't see the
// automation, so what it knows is when the last email came. No brain is shown any of it.

/// Someone whose emails matter, by the address they send from.
public struct WatchedSender: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    public var address: String
    /// The person's own address, to send themselves a test from.
    public var isYou: Bool

    public init(id: UUID = UUID(), name: String, address: String, isYou: Bool = false) {
        self.id = id
        self.name = name
        self.address = address.lowercased()
        self.isYou = isYou
    }

    enum CodingKeys: String, CodingKey { case id, name, address, isYou }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        address = try c.decode(String.self, forKey: .address)
        isYou = (try? c.decode(Bool.self, forKey: .isYou)) ?? false
    }

    public enum Problem: Error, Equatable, Sendable {
        case noAddress, alreadyThere, full

        public var message: String {
            switch self {
            case .noAddress: "Type an email address, such as office@riverside-school.example.com. A name can go before it."
            case .alreadyThere: "That address is on the list already."
            case .full: "The list is full. Delete one first."
            }
        }
    }

    /// "Riverside School, office@riverside-school.example.com", with the name first, last or left out.
    public static func read(_ text: String, isYou: Bool = false) throws -> WatchedSender {
        let who = SavedEmail.person(in: SavedEmail.oneLine(text))
        guard !who.address.isEmpty else { throw Problem.noAddress }
        return WatchedSender(name: isYou ? "You, for the test" : who.name.isEmpty ? who.address : String(who.name.prefix(80)), address: who.address, isYou: isYou)
    }
}

/// The senders, and when the last email came.
public struct EmailWatch: Codable, Sendable, Equatable {
    public static let maxSenders = 40
    public static let none = EmailWatch()

    public private(set) var senders: [WatchedSender] = []
    public private(set) var lastCame: Date?

    public init() {}

    enum CodingKeys: String, CodingKey { case senders, lastCame }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this build can't read is dropped, not the rest.
        senders = (try? c.decodeIfPresent([Lenient<WatchedSender>].self, forKey: .senders))?.compactMap(\.value) ?? []
        lastCame = try? c.decodeIfPresent(Date.self, forKey: .lastCame)
    }

    /// The person's own address, once they have given it for the test.
    public var you: WatchedSender? { senders.first(where: \.isYou) }

    public mutating func add(_ sender: WatchedSender) throws {
        // A new address of their own takes the place of the last.
        if sender.isYou { senders.removeAll { $0.isYou } }
        guard !senders.contains(where: { $0.address == sender.address }) else { throw WatchedSender.Problem.alreadyThere }
        guard senders.count < Self.maxSenders else { throw WatchedSender.Problem.full }
        senders.append(sender)
    }

    public mutating func remove(_ id: WatchedSender.ID) { senders.removeAll { $0.id == id } }

    /// Only ever later, so reading an older one doesn't put it back.
    public mutating func came(at date: Date) { lastCame = max(lastCame ?? date, date) }

    /// An encrypted copy carries the list. Whether it works belongs to the device with the automation on it.
    var forAnotherDevice: EmailWatch {
        var copy = self
        copy.lastCame = nil
        return copy
    }

    func keepingOwn(of here: EmailWatch) -> EmailWatch {
        var next = self
        next.lastCame = here.lastCame
        return next
    }

    // MARK: Whether it works

    public enum Status: Equatable, Sendable {
        case captureOff
        /// None has come yet.
        case nothingYet
        case working(String)
        /// None for a while, which may only mean that nobody wrote.
        case quiet(String)

        public var words: String {
            switch self {
            case .captureOff: "Capture is off, so nothing can come in."
            case .nothingYet: "No email has come yet."
            case .working(let words), .quiet(let words): words
            }
        }
    }

    static let quietAfterDays = 14

    public func status(captureOn: Bool, now: Date, calendar: Calendar) -> Status {
        guard captureOn else { return .captureOff }
        guard let lastCame else { return .nothingYet }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: lastCame), to: calendar.startOfDay(for: now)).day ?? 0
        let when = days <= 0 ? "today" : days == 1 ? "yesterday" : "on " + Self.day(lastCame, calendar)
        let clock = Self.text(lastCame, "HH:mm", calendar)
        guard days <= Self.quietAfterDays else { return .quiet("The last one came \(when) at \(clock). If you expected one since, look below.") }
        return .working("Working: last one came \(when) at \(clock)")
    }

    private static func day(_ date: Date, _ calendar: Calendar) -> String { text(date, "EEEE d MMMM", calendar) }

    private static func text(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    // MARK: The guide's words

    /// Opens the Shortcuts app on a new, empty shortcut, where automations are made since iOS 27.
    public static let newShortcut = URL(string: "shortcuts://create-shortcut")

    /// What to tap in Shortcuts on iOS 27, by the names it uses.
    public static let steps = [
        "Tap Open Shortcuts below. If it asks you to describe a shortcut, tap Edit.",
        "Tap Automation, then Email.",
        "Tap Sender, and paste an address you copied here. Do that for each one. If it only shows Contacts, save the sender there first.",
        "Tap the arrow beside Email. Automation is on, and Confirm Before Run is off.",
        "Search the actions for Save for Inglenook, and add it.",
        "In that action, tap Text and choose Shortcut Input.",
        "Tap the arrow beside the action. Set Subject and Sender the same way, then tap each once more and choose its part, Subject or Sender.",
        "Tap the i button, then Privacy, and turn on Allow Running When Locked. Go back, and it's saved."
    ]

    public static let checks = [
        "The email is in Apple's Mail app. Mail may fetch only now and then: open it and pull down.",
        "The address in Sender is exactly the one it came from.",
        "In Shortcuts, Automation is on and Confirm Before Run is off.",
        "Text in Save for Inglenook is Shortcut Input, and not empty.",
        "The email isn't about a sign-in or a code. Those are never kept.",
        "Fewer than 50 things are waiting for Inglenook."
    ]

    /// A test the person sends to themselves, from their own mail app and with their own tap.
    public func test() -> URL? {
        guard let you else { return nil }
        return OutgoingEmail(arguments: ["to": you.address, "subject": "Test for Inglenook", "body": "This came by itself, so it works. There's nothing to add."])?.mailtoURL
    }
}
