import Foundation

// Family aims between the linked adults' phones (health plan, H5, agreed by Michael 28 Dec 2026). Off until each
// adult switches it on, behind Family itself, and sealed as everything of the family's is. An aim is one record.
// Each day it was done is another, named after the aim and the day, so a day ticked on both phones, offline or
// not, is one record and counts once, as a child's star does.
//
// What travels has no figure from Apple Health and nothing to say a workout offered the tick: only the day.
//
// Each sync, the app shares what changed here since the last one (`shareAims`), syncs, and takes in what the
// other phones changed (`receiveAims`), as it does for stickers.

/// What travels: an aim, or a day it was done.
public enum SharedAims: Codable, Sendable, Hashable {
    case aim(SharedAim)
    case done(SharedAimDay)

    static let prefix = "aim."

    static func recordName(_ aim: FamilyAim.ID) -> String { prefix + "set." + aim.uuidString }

    /// The record's name, the same on every phone. A day's is a hash, so Apple doesn't see it.
    var recordName: String {
        switch self {
        case .aim(let aim): Self.recordName(aim.id)
        case .done(let done): Self.prefix + "done." + FamilyItem.hashed(done.aimID.uuidString + "|" + done.day)
        }
    }

    func validate() throws {
        switch self {
        case .aim(let aim): try aim.validate()
        case .done(let done): try FamilyLimits.day(done.day)
        }
    }
}

public struct SharedAim: Codable, Sendable, Hashable {
    static let maxMembers = 30

    public var id: UUID
    public var title: String
    public var memberIDs: [UUID]
    public var times: Int
    public var starts: String
    public var ends: String
    public var endedOn: String?
    public var givesStars: Bool
    /// When its details last changed. The days it was done have records of their own.
    public var at: Date

    func validate() throws {
        try FamilyLimits.text(title, max: FamilyAim.maxTitleLength, what: "Aim")
        guard memberIDs.count <= Self.maxMembers else { throw FamilyModelError.invalid("More than \(Self.maxMembers) people") }
        guard FamilyAim.timesRange.contains(times) else { throw FamilyModelError.invalid("Times are out of range") }
        try FamilyLimits.day(starts)
        try FamilyLimits.day(ends)
        if let endedOn { try FamilyLimits.day(endedOn) }
    }
}

/// A day an aim was done. No person, no time of day and no reason.
public struct SharedAimDay: Codable, Sendable, Hashable {
    public var aimID: UUID
    public var day: String
}

/// Which person here is which member. Someone who isn't linked to a member stays on this phone.
public struct FamilyAimPeople: Sendable {
    let members: [FamilyProfile.ID: UUID]
    let profiles: [UUID: FamilyProfile.ID]

    public init(_ book: ProfileBook) {
        let linked = book.people.compactMap { profile in profile.memberID.map { (profile.id, $0) } }
        members = Dictionary(linked, uniquingKeysWith: { first, _ in first })
        profiles = Dictionary(linked.map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    func shared(_ aim: FamilyAim) -> SharedAims {
        .aim(SharedAim(id: aim.id, title: aim.title, memberIDs: aim.people.compactMap { members[$0] }, times: aim.times, starts: aim.starts,
                       ends: aim.ends, endedOn: aim.endedOn, givesStars: aim.givesStars, at: aim.at))
    }

    /// Everything of the aims' that the family shares, by record name.
    func items(of book: AimBook) -> [String: SharedAims] {
        let items = book.aims.flatMap { aim in [shared(aim)] + aim.days.map { SharedAims.done(SharedAimDay(aimID: aim.id, day: $0)) } }
        return Dictionary(items.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension FamilyReplica {
    /// What the family has of the aims, by record name.
    var aims: [String: SharedAims] {
        entries.filter { $0.key.hasPrefix(SharedAims.prefix) }.compactMapValues { entry in
            if case .aims(let shared)? = entry.record.item { return shared }
            return nil
        }
    }

    /// The names of those taken back, by anyone.
    var aimsTakenBack: Set<String> {
        Set(entries.filter { $0.key.hasPrefix(SharedAims.prefix) && $0.value.record.deleted }.keys)
    }
}

extension FamilyState {
    /// Before a sync: shares what changed on this phone since the last one. Nothing while it is off. An aim the
    /// gate refuses stays on this phone, and so do its days.
    public mutating func shareAims(_ book: AimBook, people: FamilyAimPeople, marks: FamilyOnlyMe, now: Date = Date()) {
        guard sharing.aims, var replica, replica.phase == .member else { return }
        let mine = people.items(of: book), known = aimsKnown ?? [], theirs = replica.aims, gone = replica.aimsTakenBack
        for aim in book.aims {
            let name = SharedAims.recordName(aim.id)
            guard case .aim(var item)? = mine[name] else { continue }
            if case .aim(let held)? = theirs[name] {
                guard item.at > held.at else { continue }
                // Someone taking part who isn't linked on this phone isn't dropped by a change made here.
                let others = held.memberIDs.filter { people.profiles[$0] == nil && !item.memberIDs.contains($0) }
                item.memberIDs += others
            } else if known.contains(name), replica.takenBackByAnother(name) {
                continue
            }
            try? replica.share(.aims(.aim(item)), choices: sharing, marks: marks, now: now)
        }
        // A day goes only once its aim has.
        let live = replica.aims
        for (name, item) in mine.sorted(by: { $0.key < $1.key }) {
            guard case .done(let done) = item, theirs[name] == nil, live[SharedAims.recordName(done.aimID)] != nil else { continue }
            if known.contains(name), replica.takenBackByAnother(name) { continue }
            try? replica.share(.aims(item), choices: sharing, marks: marks, now: now)
        }
        for (name, held) in theirs.sorted(by: { $0.key < $1.key }) where mine[name] == nil {
            // Taken off here since the last sync, or a day of an aim someone has deleted.
            var isOrphan = false
            if case .done(let done) = held { isOrphan = gone.contains(SharedAims.recordName(done.aimID)) }
            guard known.contains(name) || isOrphan else { continue }
            try? replica.unshare(.aims(held), now: now)
        }
        self.replica = replica
    }

    /// After a sync: takes in what the other phones changed.
    /// - Parameter snapshot: the aims as `shareAims` read them. One taken off here since then isn't put back, and
    ///   goes at the next sync.
    public mutating func receiveAims(into book: inout AimBook, sharedFrom snapshot: AimBook, people: FamilyAimPeople) {
        guard sharing.aims, let replica, replica.phase == .member else { return }
        let before = people.items(of: snapshot), here = people.items(of: book), known = aimsKnown ?? []
        for name in replica.aimsTakenBack where known.contains(name) && replica.takenBackByAnother(name) {
            if let mine = here[name] { book.drop(mine) }
        }
        var next: Set<String> = []
        // Backwards, so an aim ("aim.set.") comes before its days ("aim.done."), and each day finds its own.
        for (name, held) in replica.aims.sorted(by: { $0.key > $1.key }) {
            // Its aim hasn't come yet, so it isn't known here, and nothing takes it back for being missing.
            if case .done(let done) = held, book.aim(done.aimID) == nil, before[name] == nil { continue }
            next.insert(name)
            if before[name] != nil, here[name] == nil { continue }
            book.take(held, people: people)
        }
        aimsKnown = next
    }

    /// Switches it on or off on this phone. Off keeps what the family already has, and shares nothing more.
    public mutating func setSharingAims(_ on: Bool) {
        sharing.aims = on
        aimsKnown = nil
    }
}

extension AimBook {
    mutating func take(_ shared: SharedAims, people: FamilyAimPeople) {
        switch shared {
        case .aim(let theirs):
            let index = aims.firstIndex { $0.id == theirs.id }
            // The later change wins, on every phone. Where two were made in the same second, the family's copy does.
            if let index, aims[index].at > theirs.at { return }
            let kept = index.map { aims[$0].people.filter { people.members[$0] == nil } } ?? []
            let aim = FamilyAim(id: theirs.id, title: theirs.title, people: theirs.memberIDs.compactMap { people.profiles[$0] } + kept,
                                times: theirs.times, starts: theirs.starts, ends: theirs.ends, endedOn: theirs.endedOn, givesStars: theirs.givesStars,
                                at: theirs.at, days: index.map { aims[$0].days } ?? [])
            if let index { aims[index] = aim } else { aims.append(aim) }
        case .done(let done):
            guard let index = aims.firstIndex(where: { $0.id == done.aimID }) else { return }
            aims[index].days.insert(done.day)
        }
    }

    mutating func drop(_ shared: SharedAims) {
        switch shared {
        case .aim(let theirs): delete(theirs.id)
        case .done(let done): untick(done.aimID, on: done.day)
        }
    }
}
