import Foundation

// Only me at the family's gate (Michael, 26 Dec 2026). `FamilyShareGate` asks a `FamilyPrivateMarks`
// whether an item must stay on this phone; this is the one the app gives it, read from the vault's
// `OnlyMe`. And before every sync `FamilyReplica.keepBack` takes back anything marked since it was
// shared, so an Only me item is never sealed into an outbox, whenever the mark was made.
//
// What each shared kind is checked against:
// - a fact: its mark, by the memory fact's id (a fact shared from memory keeps that id);
// - who does a chore, and a child's stars for it: whether the reminder is in an Only me list;
// - who an event is for: whether the event is only in Only me calendars;
// - a child's collection: the marks on its items, which are left out rather than the whole list.
// Members, requests, answers and meals carry no mark.

public struct FamilyOnlyMe: FamilyPrivateMarks {
    public var onlyMe: OnlyMe
    /// External ids of reminders in an Only me list, read live from Reminders.
    public var privateReminders: Set<String>
    /// External ids of events that are only in Only me calendars, read live from Calendar.
    public var privateEvents: Set<String>

    public init(_ onlyMe: OnlyMe, privateReminders: Set<String> = [], privateEvents: Set<String> = []) {
        self.onlyMe = onlyMe
        self.privateReminders = privateReminders
        self.privateEvents = privateEvents
    }

    /// Reads the private reminders from this phone's reminders: those in a list marked Only me.
    public init(_ onlyMe: OnlyMe, reminders: [FamilyReminder], privateEvents: Set<String> = []) {
        self.init(onlyMe, privateReminders: Set(reminders.filter { onlyMe.isPrivate($0) }.compactMap(\.externalID)),
                  privateEvents: privateEvents)
    }

    public static let none = FamilyOnlyMe(.none)

    public func hides(_ item: FamilyItem, from adult: UUID) -> Bool {
        switch item {
        case .fact(let fact):
            return !onlyMe.maySend(.fact, fact.id.uuidString, to: adult)
        case .chore(let chore):
            return privateReminders.contains(chore.reminderExternalID)
        case .star(let star):
            return privateReminders.contains(star.choreExternalID)
        case .eventOwner(let owner):
            return privateEvents.contains(owner.eventExternalID)
        case .collection(let collection):
            return collection.items.contains { !onlyMe.maySend(.listItem, $0.id.uuidString, to: adult) }
        case .member, .request, .answer, .personTag, .recipe, .meal, .eatsElsewhere, .voicePick, .conversation:
            return false
        }
    }

    /// A collection without the items marked Only me from any of these adults, ready to share.
    public func stripped(_ collection: SharedCollection, from adults: [UUID]) -> SharedCollection {
        var copy = collection
        copy.items.removeAll { item in adults.contains { !onlyMe.maySend(.listItem, item.id.uuidString, to: $0) } }
        return copy
    }
}

extension FamilyReplica {
    /// Takes back what this phone shared that is now marked Only me. Run before every sync, so a
    /// mark made after sharing still keeps the item out of what is sealed and sent:
    /// - not yet sent: dropped, and nothing about it leaves;
    /// - already in iCloud: taken back, with its words left out of the record that says so;
    /// - a child's collection: shared again without the marked items.
    /// Only what this phone's adult shared is checked. Returns how many items were taken back.
    @discardableResult
    public mutating func keepBack(_ marks: FamilyOnlyMe, now: Date = Date()) -> Int {
        guard phase == .member, let me = memberID else { return 0 }
        let others = adults.map(\.id).filter { $0 != me }
        guard !others.isEmpty else { return 0 }
        var count = 0
        for (name, entry) in entries.sorted(by: { $0.key < $1.key }) {
            let record = entry.record
            guard !record.deleted, record.author == me,
                  others.contains(where: { marks.hides(record.item, from: $0) }) else { continue }
            count += 1
            if case .collection(let collection) = record.item {
                let kept = marks.stripped(collection, from: others)
                if (try? FamilyItem.collection(kept).validate()) != nil {
                    write(.collection(kept), now: now)
                    continue
                }
            }
            if entry.serverTag == nil {
                // Never reached iCloud: nothing to take back, so nothing is sent.
                entries[name] = nil
            } else {
                write(Self.wordless(record.item), deleted: true, now: now)
            }
        }
        return count
    }

    /// The item as the record that takes it back carries it: a fact's words replaced, since the
    /// other phones only need to know it is gone.
    static func wordless(_ item: FamilyItem) -> FamilyItem {
        switch item {
        case .fact(var fact):
            fact.text = "Taken back"
            return .fact(fact)
        case .collection(var collection):
            collection.items = []
            return .collection(collection)
        default:
            return item
        }
    }
}
