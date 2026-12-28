import Foundation

// Meals and groceries, step 5b (docs/plans/meals.md, section 7): keeping the list in step with a
// list outside Inglenook, so the family can add by voice with what they already own. One piece of
// plain code works out what to change on each side; Reminders and Home Assistant are small
// adapters that fetch the outside list's open items and carry out its side of the plan.

/// How far an outside list is kept in step. Each outside list has its own setting.
public enum OutsideListAccess: String, Codable, Sendable, CaseIterable, Hashable {
    /// Nothing is read or written. Items already there are left alone.
    case off
    /// New items come in to Inglenook and are then ticked off outside: the outside list is an inbox.
    case voiceAddsOnly
    /// The outside list mirrors Inglenook's, the meal plan's items included.
    case bothWays

    public var label: String {
        switch self {
        case .off: "Off"
        case .voiceAddsOnly: "Voice adds only"
        case .bothWays: "Both ways"
        }
    }
}

/// The kinds of outside list Inglenook can reach.
public enum OutsideListKind: String, Codable, Sendable, CaseIterable, Hashable {
    case reminders, homeAssistant

    public var label: String {
        switch self {
        case .reminders: "Reminders"
        case .homeAssistant: "Home Assistant"
        }
    }

    /// Who sees the list's contents once it is switched on, said before the user chooses.
    public func sees(_ access: OutsideListAccess) -> String {
        let who = self == .reminders
            ? "Apple, through iCloud if the list is an iCloud list, and anyone the list is shared with"
            : "your Home Assistant, and Amazon if the list is Alexa's"
        switch access {
        case .off: return "Nothing is read or written. Items already there are left alone."
        case .voiceAddsOnly: return "What you add there comes in to Inglenook and is ticked off there. Nothing from Inglenook is written to it, so \(who) see only what was said."
        case .bothWays: return "The whole shopping list is written to it, the meal plan's items included, so \(who) see all of it."
        }
    }
}

/// One open item on an outside list.
public struct OutsideItem: Sendable, Hashable, Identifiable {
    /// The outside list's own id for it.
    public var id: String
    public var text: String

    public init(id: String, text: String) {
        self.id = id
        self.text = text
    }
}

/// An outside list the family has connected, and which of its items are which of Inglenook's.
public struct OutsideList: Codable, Sendable, Hashable, Identifiable {
    public var kind: OutsideListKind
    /// The list there: a Reminders list's identifier, or a Home Assistant to-do entity.
    public var listID: String
    /// Its name, as the list's reasons and Settings show it: "Groceries", "Alexa shopping list".
    public var name: String
    public var access: OutsideListAccess
    /// Outside item id to the id of the item on Inglenook's list, for items kept in step.
    public var links: [String: UUID]

    public var id: String { kind.rawValue }

    public init(kind: OutsideListKind, listID: String, name: String, access: OutsideListAccess = .bothWays, links: [String: UUID] = [:]) {
        self.kind = kind
        self.listID = listID
        self.name = name
        self.access = access
        self.links = links
    }

    enum CodingKeys: String, CodingKey { case kind, listID, name, access, links }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(OutsideListKind.self, forKey: .kind)
        listID = try c.decode(String.self, forKey: .listID)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? kind.label
        access = (try? c.decodeIfPresent(OutsideListAccess.self, forKey: .access)) ?? .off
        links = (try? c.decodeIfPresent([String: UUID].self, forKey: .links)) ?? [:]
    }
}

/// What one sync has to do. Inglenook's side is applied by `ListBridge.apply`; the outside list's
/// side is carried out by its adapter.
public struct ListBridgePlan: Sendable, Hashable {
    /// Open outside items that are new to Inglenook, to add to its list.
    public var bring: [OutsideItem] = []
    /// Items on Inglenook's list that were ticked off or removed outside, to tick here.
    public var tick: [UUID] = []
    /// Outside items to tick off there: bought or removed in Inglenook, said twice, or taken in from an inbox.
    public var completeOutside: [String] = []
    /// Items on Inglenook's list to write to the outside list.
    public var addOutside: [GroceryItem] = []
    /// Links to drop, by outside id.
    public var unlink: [String] = []

    public var isEmpty: Bool { bring.isEmpty && tick.isEmpty && completeOutside.isEmpty && addOutside.isEmpty && unlink.isEmpty }
}

public enum ListBridge {
    public static let maxBroughtAtOnce = 100

    /// Works out one sync. `open` must be the outside list's open items as just read: never call
    /// this with an empty list because the read failed, or everything linked would be ticked.
    public static func plan(for outside: OutsideList, open: [OutsideItem], list: GroceryList) -> ListBridgePlan {
        var plan = ListBridgePlan()
        guard outside.access != .off else { return plan }
        let byID = Dictionary(list.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let openIDs = Set(open.map(\.id))
        var linked = Set<UUID>()
        var keysSeen = Set<String>()

        for item in open {
            if let id = outside.links[item.id] {
                if let mine = byID[id], !mine.ticked {
                    linked.insert(id)
                    keysSeen.insert(mine.key)
                } else {
                    // Bought or removed in Inglenook.
                    plan.completeOutside.append(item.id)
                    plan.unlink.append(item.id)
                }
                continue
            }
            let key = GroceryBuilder.key(for: name(of: item.text))
            guard !key.isEmpty else { continue }
            if outside.access == .bothWays, !keysSeen.insert(key).inserted {
                // Said twice: bought once.
                plan.completeOutside.append(item.id)
                continue
            }
            // The rest wait for the next sync: only what was taken in is ticked off outside.
            guard plan.bring.count < maxBroughtAtOnce else { continue }
            plan.bring.append(item)
            if outside.access == .voiceAddsOnly { plan.completeOutside.append(item.id) }
        }

        // Linked, and no longer open outside: ticked off or deleted there. Ticked here, never
        // removed, so it can be undone.
        for (outsideID, id) in outside.links where !openIDs.contains(outsideID) {
            if let mine = byID[id], !mine.ticked { plan.tick.append(id) }
            plan.unlink.append(outsideID)
        }

        if outside.access == .bothWays {
            let brought = Set(plan.bring.map { GroceryBuilder.key(for: name(of: $0.text)) })
            let ticking = Set(plan.tick)
            plan.addOutside = list.items.filter { item in
                !item.ticked && !linked.contains(item.id) && !ticking.contains(item.id) && !brought.contains(item.key)
            }
        }
        plan.tick.sort { $0.uuidString < $1.uuidString }
        plan.unlink.sort()
        return plan
    }

    /// Carries out Inglenook's side: brings new items in, ticks what was ticked outside, and keeps
    /// the links. `added` maps the id of each item written outside to the id the outside list gave it;
    /// an item the adapter couldn't write is left out and tried again next time.
    public static func apply(_ plan: ListBridgePlan, to outside: inout OutsideList, list: inout GroceryList,
                             added: [UUID: String] = [:], at now: Date = Date()) {
        for id in plan.unlink { outside.links[id] = nil }
        for id in plan.tick { list.tick(id) }
        for item in plan.bring {
            let parsed = IngredientParser.ingredient(from: item.text)
            let before = Set(list.items.map(\.id))
            // Voice assistants write in lower case; the list starts each line with a capital.
            let said = parsed?.name ?? item.text
            guard let mine = list.add(said.prefix(1).uppercased() + said.dropFirst(), reason: .outside(list: outside.name), at: now) else { continue }
            // "2 pints of milk" keeps its amount, when the item is new.
            if !before.contains(mine.id), let parsed, let amount = parsed.amount,
               let index = list.items.firstIndex(where: { $0.id == mine.id }) {
                list.items[index].amount.add(amount, parsed.unit)
            }
            if outside.access == .bothWays { outside.links[item.id] = mine.id }
        }
        for (id, outsideID) in added { outside.links[outsideID] = id }
    }

    /// The food in a line said or typed outside: "2 pints of milk" is milk.
    static func name(of text: String) -> String {
        IngredientParser.ingredient(from: text)?.name ?? text
    }
}

extension MealBook {
    public func outsideList(_ kind: OutsideListKind) -> OutsideList? {
        outsideLists.first { $0.kind == kind }
    }

    /// Connects an outside list, or changes which list it is or how far it is kept in step.
    /// Choosing a different list, or Off, forgets which items were which; nothing outside is touched.
    public mutating func setOutsideList(_ kind: OutsideListKind, listID: String, name: String, access: OutsideListAccess) {
        var entry = outsideList(kind) ?? OutsideList(kind: kind, listID: listID, name: name, access: access)
        if entry.listID != listID || access != .bothWays { entry.links = [:] }
        entry.listID = listID
        entry.name = String(MealText.oneLine(name).prefix(60))
        entry.access = access
        outsideLists.removeAll { $0.kind == kind }
        outsideLists.append(entry)
        outsideLists.sort { $0.kind.rawValue < $1.kind.rawValue }
    }

    /// Disconnects an outside list. Its items stay where they are, on both sides.
    public mutating func removeOutsideList(_ kind: OutsideListKind) {
        outsideLists.removeAll { $0.kind == kind }
    }
}
