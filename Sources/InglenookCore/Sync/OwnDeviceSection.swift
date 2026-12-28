import Foundation

/// The parts of the vault that one person's own devices keep in step (stage 3, switched off in this
/// build). Each is one sealed record in the private "Devices" zone, named by the vault's own
/// coding key, so a new section is a line here and nothing else.
///
/// What is never in it, whatever is added here (pinned by `SealedZoneFormatTests`):
/// - everything `Vault.forAnotherDevice()` leaves behind: brain keys, the Home Assistant token, the
///   Sent log, the changes made without asking, consents, Capture's inbox key, the Mac connector
///   switch, a running timer, where you were, kept and past conversations, which profile is you;
/// - the grants (`policy`) and the brain choices, which each device sets for itself until Michael
///   says otherwise;
/// - the family's state and this zone's own state, which hold this device's private key.
public enum OwnDeviceSection: String, CaseIterable, Sendable, Codable {
    case memory, skills, personTags, sharedWithOthers, profiles
    case hiddenCalendars, eventOwners, onlyMe
    case checkIns, checkInHistory, extraSupport, sitSessions
    case stars, outings, due, meals, gifts, collections
    case voice, readAnswersAloud, shield, app, travel, weekCycle, briefing, nudges, removeLocationWhenSharing

    /// The record's name in the zone.
    public var recordName: String { "section." + rawValue }

    public init?(recordName: String) {
        guard recordName.hasPrefix("section.") else { return nil }
        self.init(rawValue: String(recordName.dropFirst("section.".count)))
    }
}

public enum OwnDeviceSectionError: Error, Equatable, Sendable {
    /// The record didn't decode as that part of the vault: from a newer version, or damaged.
    /// Held, never applied, so nothing is lost.
    case unreadable(OwnDeviceSection)
}

extension Vault {
    /// Each section as plain JSON, ready to seal. Taken from the copy for another device, so
    /// nothing that belongs to this device can leave in it.
    public func ownDeviceRecords() throws -> [OwnDeviceSection: Data] {
        let whole = try JSONSerialization.jsonObject(with: JSONEncoder().encode(forAnotherDevice())) as? [String: Any] ?? [:]
        var out: [OwnDeviceSection: Data] = [:]
        for section in OwnDeviceSection.allCases {
            guard var value = whole[section.rawValue] else { continue }
            if section == .profiles, let owner = profiles.owner, var book = value as? [String: Any] {
                // Which person this device says is you, for a new device of theirs to start from.
                book[Self.ownerHint] = owner.uuidString
                value = book
            }
            value = Self.settled(value, under: section.rawValue)
            out[section] = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        }
        return out
    }

    /// Takes in sections from another of this person's devices, all or nothing: if one doesn't
    /// decode, nothing changes and it is named. Which profile is you stays as it is on this device.
    public mutating func applyOwnDeviceRecords(_ records: [OwnDeviceSection: Data]) throws {
        guard !records.isEmpty else { return }
        var whole = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as? [String: Any] ?? [:]
        for (section, data) in records {
            guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                throw OwnDeviceSectionError.unreadable(section)
            }
            whole[section.rawValue] = value
        }
        let merged: Vault
        do {
            merged = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: whole))
        } catch {
            throw OwnDeviceSectionError.unreadable(records.keys.sorted { $0.rawValue < $1.rawValue }[0])
        }
        // The vault decodes leniently, so a section that didn't fit falls back to its empty value.
        // Check each arrived as sent, and refuse rather than wipe.
        let check = try merged.ownDeviceRecords()
        if let data = records[.profiles], let people = Self.peoplePart(of: data) {
            guard let back = check[.profiles].flatMap({ Self.peoplePart(of: $0) }), Self.sameJSON(back, people) else {
                throw OwnDeviceSectionError.unreadable(.profiles)
            }
        }
        for (section, data) in records where section != .profiles {
            guard let back = check[section], Self.sameJSON(back, data) else { throw OwnDeviceSectionError.unreadable(section) }
        }
        var next = merged
        if records[.profiles] != nil {
            next.profiles.owner = profiles.owner
            if let owner = profiles.owner, next.profiles.profile(owner) == nil { next.profiles.owner = nil }
            _ = next.profiles.ensureOwner()
        }
        self = next
    }

    static let ownerHint = "you"

    private static func peoplePart(of book: Data) -> Data? {
        guard let whole = try? JSONSerialization.jsonObject(with: book) as? [String: Any], let people = whole["people"] else { return nil }
        return try? JSONSerialization.data(withJSONObject: people, options: [.sortedKeys, .fragmentsAllowed])
    }

    /// The lists the vault keeps as sets, which come out in any order. Sorted, so the same contents
    /// are the same bytes and nothing looks changed that isn't.
    private static let unordered: Set<String> = [
        "sharedWithOthers", "weekdays", "slots", "picks", "sources", "plants", "dismissedPrompts", "declined", "features", "calendars",
        "answered", "shownAgain"
    ]

    private static func settled(_ value: Any, under name: String) -> Any {
        if let fields = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (key, value) in fields { out[key] = settled(value, under: key) }
            return out
        }
        guard let items = value as? [Any] else { return value }
        guard unordered.contains(name) else { return items.map { settled($0, under: "") } }
        if let words = items as? [String] { return words.sorted() }
        if let numbers = items as? [Int] { return numbers.sorted() }
        return items.map { settled($0, under: "") }
    }

    /// A new device of someone whose people are here already: the empty profile it made for its owner
    /// is that person, as their other device says. Settings, People changes it, as on any device.
    mutating func takeOwner(from arriving: JSONValue) {
        guard let mine = profiles.ownerProfile, ProfileBook.isUntouchedPlaceholder(mine),
              case .string(let text)? = arriving.fields?[Self.ownerHint], let owner = UUID(uuidString: text), owner != mine.id,
              arriving.fields?["people"]?.items?.contains(where: { $0.fields?["id"] == .string(text) }) == true,
              let renamed = try? renaming([mine.id.uuidString: text]) else { return }
        self = renamed
        profiles.people.removeAll { $0.id == owner }
    }

    /// The same vault with some identifiers changed, wherever they are named.
    func renaming(_ identifiers: [String: String]) throws -> Vault {
        var text = String(decoding: try JSONEncoder().encode(self), as: UTF8.self)
        for (old, new) in identifiers.sorted(by: { $0.key < $1.key }) where UUID(uuidString: old) != nil && UUID(uuidString: new) != nil {
            text = text.replacingOccurrences(of: old, with: new)
        }
        return try JSONDecoder().decode(Vault.self, from: Data(text.utf8))
    }

    /// Two pieces of JSON with the same contents, whatever their key order.
    static func sameJSON(_ a: Data, _ b: Data) -> Bool {
        if a == b { return true }
        func normal(_ data: Data) -> Data? {
            guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
            return try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        }
        guard let x = normal(a), let y = normal(b) else { return false }
        return x == y
    }
}
