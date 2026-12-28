import Foundation
import InglenookCore

// Who an event is for, when its calendar is no one's (Michael's decision under rule 6, 26 Dec
// 2026). The choice is kept in the vault as the event's identifier and a profile, nothing else of
// the event (`EventOwners`).
extension AppModel {
    /// The events as read, each one whose calendar is no one's given to the person chosen for it,
    /// so Today, the Board, clashes and Ask treat it as theirs.
    func withOwners(_ events: [FamilyEvent]) -> [FamilyEvent] {
        vault.eventOwners.applied(to: events, profiles: vault.profiles)
    }

    /// The profile chosen for an event, or nil.
    func eventOwner(of event: FamilyEvent) -> FamilyProfile? {
        vault.eventOwners.entry(for: event.id).flatMap { vault.profiles.profile($0.profile) }
    }

    /// Whether the event's screen offers "Who is it for?": its calendar is no one's, and the family
    /// has profiles to choose from.
    func mayChooseOwner(of event: FamilyEvent) -> Bool {
        let tagged = vault.personTags[event.calendarID]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return tagged.isEmpty && !vault.profiles.people.isEmpty && state == .unlocked
    }

    /// Sets who an event is for, or takes the choice away with nil. With `wholeSeries`, every day
    /// of a repeating event; otherwise this day alone.
    func setEventOwner(_ profile: FamilyProfile.ID?, for event: FamilyEvent, wholeSeries: Bool) {
        update { vault in
            if let profile {
                vault.chooseEventOwner(profile, for: event.id, wholeSeries: wholeSeries)
            } else {
                vault.eventOwners.clear(for: event.id)
            }
        }
        Task { await refresh() }
    }

    /// Takes away a choice listed in What Inglenook knows.
    func removeEventOwner(_ id: EventOwner.ID) {
        update { $0.eventOwners.remove(id) }
        Task { await refresh() }
    }

    /// Changes the person of a choice listed in What Inglenook knows, keeping which days it is for.
    func changeEventOwner(_ id: EventOwner.ID, to profile: FamilyProfile.ID) {
        update { vault in
            guard let index = vault.eventOwners.entries.firstIndex(where: { $0.id == id }) else { return }
            vault.eventOwners.entries[index].profile = profile
            vault.seenHere.saw(.profile, profile.uuidString)
        }
        Task { await refresh() }
    }

    /// After a delete from Inglenook: the choice for what was deleted goes with it.
    func forgetEventOwner(deleted id: String, span: EventSpan, repeats: Bool) {
        guard !vault.eventOwners.entries.isEmpty else { return }
        update { $0.eventOwners.forget(deleted: id, span: span, repeats: repeats) }
    }

    /// Deletes each choice whose event went from the calendar a week ago, or whose profile is gone. Asked
    /// live, as the calendar is read; one it can't tell about, or that this device never saw, is kept
    /// (`Vault.forgetGoneEventOwners`).
    func pruneEventOwners() {
        guard state == .unlocked, !isUITest,
              !vault.eventOwners.entries.isEmpty || vault.seenHere.hasAny(.event) else { return }
        var next = vault
        let changed = next.forgetGoneEventOwners { sources.lookForEvent($0) }
        if changed { update { $0 = next } }
    }

    /// One line of What Inglenook knows, Who events are for: the event's title read live, or "An
    /// event" when Calendars can't be read now.
    struct EventOwnerRow: Identifiable {
        let id: EventOwner.ID
        let title: String
        let person: String
        let profile: FamilyProfile.ID
        let scope: String
    }

    var eventOwnerRows: [EventOwnerRow] {
        let readable = vault.policy.allows(.read, on: .calendar)
        return vault.eventOwners.entries.compactMap { entry in
            guard let profile = vault.profiles.profile(entry.profile) else { return nil }
            let title = readable ? sources.eventTitle(of: entry.reference) : nil
            return EventOwnerRow(id: entry.id, title: title ?? "An event", person: profile.name, profile: profile.id,
                                 scope: EventOwners.scope(of: entry))
        }
    }
}
