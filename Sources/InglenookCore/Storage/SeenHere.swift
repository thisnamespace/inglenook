import Foundation

// Several things in the vault name something outside it by its identifier: a bill's note names a reminder,
// a choice of who an event is for names an event. When that has gone, the entry goes too (rule 6). With
// one person's devices kept in step, an entry can also have come from another device before its reminder or
// event has, or name one iOS calls something else here, so "I can't find it" isn't enough. A device
// forgets an entry only once it has seen for itself what the entry names, and that has then gone.

/// What this device has seen for itself, by identifier and nothing else. Belongs to this device: it is in
/// no encrypted copy and goes to no other device. An identifier goes with the entry it is for.
public struct SeenHere: Codable, Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        /// A bill's or renewal's reminder, by its note's key.
        case bill
        /// An event someone was chosen for, by `EventOwner.event`.
        case event
        /// The profile an event was given to.
        case profile
        /// A calendar or reminder list that is Only me.
        case calendar
    }

    /// What looking for one thing found.
    public enum Look: Sendable, Equatable {
        case here, gone
        /// It couldn't be looked for, as with Calendars or Reminders not allowed.
        case cantTell
    }

    /// The most kept of each kind. One left out counts as never seen, so its entry stays.
    public static let most = 2000
    public static let nothing = SeenHere()

    private var ids: [String: Set<String>] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey { case ids }

    /// Anything this build can't read counts as never seen, so nothing is forgotten because of it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ids = ((try? c.decodeIfPresent([String: Lenient<Set<String>>].self, forKey: .ids)) ?? [:]).compactMapValues(\.value)
    }

    public func has(_ kind: Kind, _ id: String) -> Bool { ids[kind.rawValue]?.contains(id) ?? false }

    /// True while anything of this kind is kept.
    public func hasAny(_ kind: Kind) -> Bool { ids[kind.rawValue] != nil }

    /// Something made or chosen on this device is seen here from the start.
    public mutating func saw(_ kind: Kind, _ id: String) {
        keep((ids[kind.rawValue] ?? []).union([id]), as: kind)
    }

    public mutating func forget(_ kind: Kind, _ gone: Set<String>) {
        keep((ids[kind.rawValue] ?? []).subtracting(gone), as: kind)
    }

    /// Looks for everything the vault's entries name, and remembers what is here now.
    /// - Parameter named: every identifier of this kind the vault's entries name. Any other is dropped.
    /// - Returns: those this device has seen before and that are gone now. Never one it has not seen.
    public mutating func gone(_ kind: Kind, named: Set<String>, look: (String) -> Look) -> Set<String> {
        var known = (ids[kind.rawValue] ?? []).intersection(named)
        var gone: Set<String> = []
        for id in named {
            switch look(id) {
            case .here: known.insert(id)
            case .gone: if known.contains(id) { gone.insert(id) }
            case .cantTell: break
            }
        }
        keep(known, as: kind)
        return gone
    }

    private mutating func keep(_ known: Set<String>, as kind: Kind) {
        let kept = known.count > Self.most ? Set(known.sorted().prefix(Self.most)) : known
        ids[kind.rawValue] = kept.isEmpty ? nil : kept
    }
}

extension Vault {
    /// Drops the note of each bill whose reminder this device has seen and that has been gone for a week
    /// (`MissingFor`). One deleted in Inglenook has gone already, with its reminder.
    /// - Returns: whether anything in the vault changed.
    public mutating func forgetGoneBills(now: Date = Date(), look: (String) -> SeenHere.Look) -> Bool {
        let seenBefore = seenHere, missingBefore = dueMissing
        let gone = seenHere.gone(.bill, named: Set(due.keys), look: look)
        let step = MissingFor.step(missing: gone, since: dueMissing, now: now)
        for key in step.gone { due[key] = nil }
        seenHere.forget(.bill, step.gone)
        dueMissing = step.since
        return !step.gone.isEmpty || seenHere != seenBefore || dueMissing != missingBefore
    }

    /// Drops each choice of who an event is for once this device has seen the event and it has been gone
    /// for a week, or has seen the person's profile and that is deleted. The week is for an account signed
    /// out of for a while, which takes every one of its events off the device. A choice whose event was
    /// deleted in Inglenook has gone already (`EventOwners.forget`).
    /// - Returns: whether anything in the vault changed.
    public mutating func forgetGoneEventOwners(now: Date = Date(), look: (EventOccurrenceRef) -> SeenHere.Look) -> Bool {
        let seenBefore = seenHere, missingBefore = eventOwnersMissing
        let people = Set(profiles.people.map(\.id.uuidString))
        // With People unread by this version, no one has been deleted.
        let peopleRead = !unreadSections.contains(CodingKeys.profiles.rawValue)
        let deleted = seenHere.gone(.profile, named: Set(eventOwners.entries.map(\.profile.uuidString))) {
            people.contains($0) ? .here : peopleRead ? .gone : .cantTell
        }
        let gone = seenHere.gone(.event, named: Set(eventOwners.entries.map(\.event))) { look(EventOccurrenceRef(token: $0)) }
        let step = MissingFor.step(missing: gone, since: eventOwnersMissing, now: now)
        let before = eventOwners.entries.count
        eventOwners.entries.removeAll { deleted.contains($0.profile.uuidString) || step.gone.contains($0.event) }
        seenHere.forget(.profile, deleted)
        seenHere.forget(.event, step.gone)
        eventOwnersMissing = step.since
        return eventOwners.entries.count != before || seenHere != seenBefore || eventOwnersMissing != missingBefore
    }

    /// Sets who an event on this device is for (`EventOwners.set`). The event and the person are both here.
    public mutating func chooseEventOwner(_ profile: FamilyProfile.ID, for eventID: String, wholeSeries: Bool, now: Date = Date()) {
        eventOwners.set(profile, for: eventID, wholeSeries: wholeSeries, now: now)
        seenHere.saw(.profile, profile.uuidString)
        if let entry = eventOwners.entries.last { seenHere.saw(.event, entry.event) }
    }
}
