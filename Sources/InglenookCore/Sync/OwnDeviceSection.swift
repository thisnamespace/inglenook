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
            guard let value = whole[section.rawValue] else { continue }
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

    /// Two pieces of JSON with the same contents, whatever their key order.
    static func sameJSON(_ a: Data, _ b: Data) -> Bool {
        func normal(_ data: Data) -> Data? {
            guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
            return try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .fragmentsAllowed])
        }
        guard let x = normal(a), let y = normal(b) else { return false }
        return x == y
    }
}
