import Foundation

/// The parts of the vault that one person's own devices keep in step (stage 3, switched off in this
/// build). Each is one sealed record in the private "Devices" zone, named by the vault's own
/// coding key, so a new section is a line here and nothing else.
///
/// What is never in it, whatever is added here (pinned by `SealedZoneFormatTests`):
/// - everything `Vault.forAnotherDevice()` leaves behind: the Home Assistant token, the
///   Sent log, the changes made without asking, consents, Capture's inbox key, the Mac connector
///   switch, a running timer, where you were, kept and past conversations, which profile is you;
/// - the grants (`policy`), the brain choices and the person's own AI keys, which are not sections: they are
///   part of the setup record, a setting at a time (`SetupBook`, `Vault.setupValues()`);
/// - the family's state and this zone's own state, which hold this device's private key;
/// - what guards one device: the briefing and the nudges, which decide what shows outside its lock, and
///   when it locks, how long it keeps conversations and how it looks (`stays`);
/// - what another adult shared of their steps, and whom this device shares its own with (`StepsTogether`);
/// - a child's firsts, and questions to ask (`FirstsBook`), stories (`StoryBook`), and one adult's answer about next week (`NextWeekBook`);
/// - how the family gets to places (`WayBook`), which holds this person's own National Rail key;
/// - what names this device's own calendars and reminders in a way no other device could use: calendars
///   hidden because another holds the same events, and which reminder is which shopping item.
public enum OwnDeviceSection: String, CaseIterable, Sendable, Codable {
    case memory, skills, personTags, sharedWithOthers, profiles
    case eventOwners, onlyMe
    case checkIns, checkInLog, checkInHistory, extraSupport, sitSessions
    case stars, stickers, aims, outings, due, meals, gifts, wishes, collections, books, costs
    case voice, readAnswersAloud, shield, app, travel, weekCycle, removeLocationWhenSharing

    /// The record's name in the zone.
    public var recordName: String { "section." + rawValue }

    public init?(recordName: String) {
        guard recordName.hasPrefix("section.") else { return nil }
        self.init(rawValue: String(recordName.dropFirst("section.".count)))
    }

    /// The fields of a part that stay on each device: never sent, and left as they are here when the part
    /// arrives from another.
    var stays: Set<String> {
        switch self {
        case .app:
            // Named by what may travel, so a new setting stays on the device until it is added here.
            let travels: Set<AppSettings.CodingKeys> = [.assistantName, .showTips]
            return Set(AppSettings.CodingKeys.allCases.filter { !travels.contains($0) }.map(\.rawValue))
        case .meals:
            // An outside list is a channel each device connects for itself, and its links name that device's
            // reminders. The marks for meals eaten go with what this device wrote to Apple Health, and whose
            // meals show is this device's choice.
            return Set([MealBook.CodingKeys.outsideLists, .eaten, .thisPerson].map(\.rawValue))
        case .checkInLog:
            // Today's count of asks and Ask me later belong to the device whose notifications they are.
            // The answers and the pauses travel.
            return ["open"]
        case .aims:
            // What shows on this device's Board, and what its own person's workouts offer, are this device's.
            return Set([AimBook.CodingKeys.onBoard, .offersWorkouts, .passed].map(\.rawValue))
        case .outings:
            // A day out half chosen belongs to the device it was looked for on.
            return [OutingBook.CodingKeys.draft.rawValue]
        case .costs:
            // Which device this is, its single uses, and what was agreed to here today. The totals of each
            // device travel, and each only ever writes its own (`CostBook.taking`).
            return Set([CostBook.CodingKeys.device, .uses, .carriedOn, .warned].map(\.rawValue))
        default:
            return []
        }
    }

    /// Lists in the vault's JSON that are sets, by name: they hold the same whatever their order, and a set
    /// is written in a different order each time.
    static let sets: Set<String> = ["weekdays", "slots", "features", "picks", "sources", "declined", "dismissedPrompts", "calendars",
                                    "sharedWithOthers"]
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
            guard var value = whole[section.rawValue].map({ Self.travelling($0, in: section) }) else { continue }
            if section == .due, moneyLock != nil { value = Self.withoutPrices(value) }
            if section == .profiles, let owner = profiles.owner, var book = value as? [String: Any] {
                // Which person this device says is you, for a new device of theirs to start from.
                book[Self.ownerHint] = owner.uuidString
                value = book
            }
            out[section] = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        }
        return out
    }

    /// Takes in sections from another of this person's devices, all or nothing: if one doesn't
    /// decode, nothing changes and it is named. Which profile is you stays as it is on this device, and so
    /// does everything in `OwnDeviceSection.stays`. What is taken out before anything goes to a cloud brain
    /// only ever gets stricter (`ShieldRules.strictest`).
    public mutating func applyOwnDeviceRecords(_ records: [OwnDeviceSection: Data]) throws {
        guard !records.isEmpty else { return }
        var whole = try JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as? [String: Any] ?? [:]
        var sent: [OwnDeviceSection: Data] = [:]
        for (section, data) in records {
            guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                throw OwnDeviceSectionError.unreadable(section)
            }
            var arrived = Self.travelling(value, in: section)
            if section == .due, moneyLock != nil { arrived = Self.withoutPrices(arrived) }
            sent[section] = try JSONSerialization.data(withJSONObject: arrived, options: [.sortedKeys, .fragmentsAllowed])
            if !section.stays.isEmpty, var fields = arrived as? [String: Any] {
                let here = whole[section.rawValue] as? [String: Any] ?? [:]
                for field in section.stays { fields[field] = here[field] }
                whole[section.rawValue] = fields
            } else if section == .due, moneyLock != nil {
                whole[section.rawValue] = Self.withPrices(arrived, from: whole[section.rawValue])
            } else {
                whole[section.rawValue] = arrived
            }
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
        for (section, data) in sent where section != .profiles {
            guard let back = check[section], Self.sameJSON(back, data) else { throw OwnDeviceSectionError.unreadable(section) }
        }
        var next = merged
        if records[.profiles] != nil {
            next.profiles.owner = profiles.owner
            if let owner = profiles.owner, next.profiles.profile(owner) == nil { next.profiles.owner = nil }
            _ = next.profiles.ensureOwner()
        }
        if records[.costs] != nil { next.costs = costs.taking(merged.costs) }
        if records[.shield] != nil { next.shield = shield.strictest(with: merged.shield) }
        if records[.removeLocationWhenSharing] != nil { next.removeLocationWhenSharing = removeLocationWhenSharing || merged.removeLocationWhenSharing }
        self = next
    }

    /// This device's copy of the zone and what to compare with it, ready for a sync. Nil when keeping
    /// in step is off. With the money lock on, prices are neither sent nor taken in, and their absence
    /// here isn't a change: another device keeps the ones it has.
    public func readyToSync() -> (state: OwnDeviceState, local: [OwnDeviceSection: Data])? {
        guard var state = ownDevices, let local = try? ownDeviceRecords() else { return nil }
        if moneyLock != nil { state.holdBackPrices() }
        return (state, local)
    }

    static let prices: Set<String> = ["price", "was"]

    static func withoutPrices(_ value: Any) -> Any {
        guard let notes = value as? [String: Any] else { return value }
        return notes.mapValues { note -> Any in
            guard let fields = note as? [String: Any] else { return note }
            return fields.filter { !prices.contains($0.key) }
        }
    }

    /// A price given to a bill while the lock was on waits here until money is opened, and stays.
    private static func withPrices(_ value: Any, from here: Any?) -> Any {
        guard var notes = value as? [String: Any], let mine = here as? [String: Any] else { return value }
        for (key, note) in notes {
            guard var fields = note as? [String: Any], let own = mine[key] as? [String: Any] else { continue }
            for price in prices { fields[price] = own[price] }
            notes[key] = fields
        }
        return notes
    }

    static let ownerHint = "you"

    private static func peoplePart(of book: Data) -> Data? {
        guard let whole = try? JSONSerialization.jsonObject(with: book) as? [String: Any], let people = whole["people"] else { return nil }
        return try? JSONSerialization.data(withJSONObject: people, options: [.sortedKeys, .fragmentsAllowed])
    }

    /// A new device of someone whose people are here already: the empty profile it made for its owner
    /// is that person, as their other device says. Settings, People and invites changes it, as on any device.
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

    /// A part's JSON without the fields that stay on each device, and with its sets in one order, so the
    /// same contents are always the same bytes.
    private static func travelling(_ value: Any, in section: OwnDeviceSection) -> Any {
        let value = inOneOrder(value, named: section.rawValue)
        guard !section.stays.isEmpty, let fields = value as? [String: Any] else { return value }
        return fields.filter { !section.stays.contains($0.key) }
    }

    private static func inOneOrder(_ value: Any, named name: String?) -> Any {
        if let fields = value as? [String: Any] {
            return Dictionary(uniqueKeysWithValues: fields.map { ($0.key, inOneOrder($0.value, named: $0.key)) })
        }
        guard let list = value as? [Any] else { return value }
        guard let name, OwnDeviceSection.sets.contains(name) else { return list.map { inOneOrder($0, named: nil) } }
        return list.sorted { String(describing: $0) < String(describing: $1) }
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
