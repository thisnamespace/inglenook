import Foundation

// Joining a family meets the people already on a phone (Michael, 26 Dec 2026). Each family member is
// matched to a profile in Settings, People, and the user is asked before they are linked: never a
// second Ella. Profiles are never shared, so each adult keeps their own, with their own allergies.

/// What to ask about one family member on this phone.
public struct FamilyMatchSuggestion: Sendable, Hashable, Identifiable {
    public enum Proposal: Sendable, Hashable {
        /// Already linked to this profile.
        case linked(FamilyProfile.ID)
        /// "Is Ella here the same as Ella in the family?" Linked only on a yes.
        case same(FamilyProfile.ID)
        /// No one like them here: "Add Ella to People on this phone?"
        case add
    }

    public var member: FamilyMember
    public var proposal: Proposal
    public var id: UUID { member.id }

    /// The question on the screen.
    public var question: String {
        switch proposal {
        case .linked: "\(member.name) is linked."
        case .same: "Is \(member.name) on this phone the same \(member.name) as in the family?"
        case .add: "Add \(member.name) to People on this phone?"
        }
    }
}

public enum FamilyMatch {
    /// For each member: linked already, a profile that may be them, or none. A profile is matched by
    /// name or a name it is also called, and as adult or child. Your own member is matched to the
    /// profile marked as you.
    public static func suggestions(members: [FamilyMember], profiles: ProfileBook, me: UUID?) -> [FamilyMatchSuggestion] {
        var claimed = Set(profiles.people.compactMap(\.memberID))
        return members.map { member in
            if let linked = profiles.people.first(where: { $0.memberID == member.id }) {
                return FamilyMatchSuggestion(member: member, proposal: .linked(linked.id))
            }
            let stage: FamilyProfile.Stage = member.role == .child ? .child : .adult
            let candidate: FamilyProfile?
            if member.id == me, let owner = profiles.ownerProfile, owner.memberID == nil {
                candidate = owner
            } else {
                let wanted = ProfileText.folded(member.name)
                candidate = profiles.people.first { profile in
                    profile.memberID == nil && !claimed.contains(profile.id) && profile.stage == stage
                        && (ProfileText.folded(profile.name) == wanted || profile.alsoCalled.contains { ProfileText.folded($0) == wanted })
                }
            }
            guard let candidate else { return FamilyMatchSuggestion(member: member, proposal: .add) }
            claimed.insert(candidate.id)
            return FamilyMatchSuggestion(member: member, proposal: .same(candidate.id))
        }
    }

    /// Links a member to a profile on the user's yes. The profile keeps its own name, allergies
    /// and everything else.
    public static func link(_ member: FamilyMember, to profileID: FamilyProfile.ID, in book: inout ProfileBook) throws {
        guard let index = book.people.firstIndex(where: { $0.id == profileID }) else {
            throw FamilyReplicaError.refused("That person isn't on this phone any more.")
        }
        if let other = book.people[index].memberID, other != member.id {
            throw FamilyReplicaError.refused("\(book.people[index].name) is already linked to someone else in the family.")
        }
        for i in book.people.indices where book.people[i].memberID == member.id { book.people[i].memberID = nil }
        book.people[index].memberID = member.id
    }

    /// Adds a member to People on this phone, linked. Refused when someone here has that name: the
    /// user links them instead, or renames one, so there is never a second Ella.
    @discardableResult
    public static func add(_ member: FamilyMember, to book: inout ProfileBook, now: Date = Date()) throws -> FamilyProfile {
        var profile = try book.addProfile(named: member.name, stage: member.role == .child ? .child : .adult, now: now)
        profile.memberID = member.id
        if let index = book.people.firstIndex(where: { $0.id == profile.id }) { book.people[index].memberID = member.id }
        return profile
    }

    /// Children on this phone who aren't in the family yet, to offer: "Add Ella to the family?"
    public static func childrenToOffer(profiles: ProfileBook, members: [FamilyMember]) -> [FamilyProfile] {
        let names = Set(members.map { ProfileText.folded($0.name) })
        return profiles.people.filter { $0.stage == .child && $0.memberID == nil && !names.contains(ProfileText.folded($0.name)) }
    }

    /// After leaving: profiles stay, unlinked.
    public static func unlinkAll(in book: inout ProfileBook) {
        for index in book.people.indices { book.people[index].memberID = nil }
    }
}

/// Allergies stay on each phone, so the second adult adds each child's (Michael, 26 Dec 2026).
public enum FamilyAllergies {
    public static let afterJoining = "Allergies aren't shared between phones. Add each child's allergies on this phone, or say they have none, so Meals keeps them safe."

    /// The children whose allergies this phone doesn't know: no profile linked, or a profile with
    /// none entered and not marked as having none.
    public static func missing(children: [FamilyMember], profiles: ProfileBook) -> [FamilyMember] {
        children.filter { child in
            guard let profile = profiles.people.first(where: { $0.memberID == child.id }) else { return true }
            return profile.allergies.isEmpty && !profile.noKnownAllergies
        }
    }

    /// What Meals shows for one of them.
    public static func note(for name: String) -> String { "No allergies entered for \(name)" }

    /// Meals' lines, one per child.
    public static func notes(children: [FamilyMember], profiles: ProfileBook) -> [String] {
        missing(children: children, profiles: profiles).map { note(for: $0.name) }
    }
}

extension CollectionBook {
    /// Takes in a child's collection another adult shared. What they have and want comes from the
    /// family; this phone's own "Bought" marks, prices, pictures and notes stay, and are never sent back.
    public mutating func receive(_ shared: SharedCollection, owner: String, profileID: FamilyProfile.ID?) {
        let old = collections.first { $0.id == shared.id }
        let oldItems = Dictionary((old?.items ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = shared.items.map { item -> CollectionItem in
            let here = oldItems[item.id]
            var next = CollectionItem(id: item.id, name: item.name, code: item.code.flatMap(ProductCode.init(printed:)), pricePence: here?.pricePence,
                                      state: item.state, bought: here?.bought, barcode: here?.barcode)
            next.picture = here?.picture
            next.prices = here?.prices
            next.count = here?.count
            next.note = here?.note
            return next
        }
        var received = ItemCollection(id: shared.id, name: shared.name, owner: owner, profileID: profileID,
                                      items: items, catalogue: old?.catalogue)
        received.heard = old?.heard
        if let index = collections.firstIndex(where: { $0.id == shared.id }) {
            collections[index] = received
        } else {
            collections.append(received)
        }
    }
}

extension SharedEventOwner {
    /// The family's copy of who an event is for, from this phone's choice.
    /// - Parameter externalID: the event's `calendarItemExternalIdentifier`, the same on every phone.
    public init?(_ owner: EventOwner, externalID: String, memberID: UUID) {
        guard !externalID.isEmpty else { return nil }
        let reference = owner.reference
        let day = reference.day == nil ? nil : reference.token.split(separator: "#").last.map(String.init)
        self.init(eventExternalID: externalID, day: day, memberID: memberID)
    }

    /// This phone's token for the event, given its local identifier: `EventOwners` keys on it.
    public func localToken(identifier: String) -> String {
        EventOccurrenceRef(token: day.map { identifier + "#" + $0 } ?? identifier).token
    }
}
