import Foundation

// Meals and groceries, step 5c (docs/plans/meals.md, section 7): a Home Assistant to-do list as an
// outside list. This is how Alexa's shopping list is reached: Home Assistant shows it as a to-do
// list, and Inglenook talks only to the Home Assistant address the user gave, never to Amazon.
// Plain code that builds each request's address and body and reads each reply; the app sends them
// through `NetworkGuard`.

/// A to-do list Home Assistant has.
public struct HomeAssistantList: Sendable, Hashable, Identifiable {
    /// The entity, such as "todo.shopping_list".
    public var entity: String
    public var name: String

    public var id: String { entity }

    public init(entity: String, name: String) {
        self.entity = entity
        self.name = name
    }
}

public enum HomeAssistantError: Error, Equatable, Sendable {
    case badAddress
    case noToken
    case noSuchList
    case unreadable

    public var message: String {
        switch self {
        case .badAddress: "That isn't an address Inglenook can use. Try homeassistant.local:8123."
        case .noToken: "Home Assistant needs a long-lived access token."
        case .noSuchList: "Home Assistant no longer has that list."
        case .unreadable: "Home Assistant's reply couldn't be read."
        }
    }
}

public enum HomeAssistantToDo {
    public static let statesPath = "/api/states"
    /// `return_response` asks for the items in the reply.
    public static let getItemsPath = "/api/services/todo/get_items?return_response"
    public static let addItemPath = "/api/services/todo/add_item"
    public static let updateItemPath = "/api/services/todo/update_item"
    public static let maxItems = 500

    /// The address of one call at the user's Home Assistant: "http://homeassistant.local:8123/api/states".
    public static func url(host: String, path: String) throws -> URL {
        guard let hostAndPort = HostName.hostAndPort(of: host),
              let url = URL(string: "\(HostName.scheme(of: host))://\(hostAndPort)\(path)"), url.host != nil else {
            throw HomeAssistantError.badAddress
        }
        return url
    }

    /// True for a to-do entity's id, and nothing else, so no other part of the home can be named.
    public static func isList(_ entity: String) -> Bool {
        guard entity.hasPrefix("todo."), entity.count <= 120 else { return false }
        let name = entity.dropFirst(5)
        return !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_") }
    }

    /// The to-do lists among everything `/api/states` returns. Nothing else in the reply is kept.
    public static func lists(fromStates data: Data) throws -> [HomeAssistantList] {
        guard let states = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw HomeAssistantError.unreadable }
        return states.compactMap { state -> HomeAssistantList? in
            guard let entity = state["entity_id"] as? String, isList(entity) else { return nil }
            let friendly = (state["attributes"] as? [String: Any])?["friendly_name"] as? String
            let name = MealText.oneLine(friendly ?? "")
            return HomeAssistantList(entity: entity, name: String((name.isEmpty ? entity : name).prefix(60)))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func body(_ fields: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])) ?? Data()
    }

    /// Asks for the list's open items only.
    public static func getItemsBody(entity: String) -> Data {
        body(["entity_id": entity, "status": ["needs_action"]])
    }

    public static func addItemBody(entity: String, text: String) -> Data {
        body(["entity_id": entity, "item": text])
    }

    /// Ticks an item off by its id.
    public static func completeBody(entity: String, item: String) -> Data {
        body(["entity_id": entity, "item": item, "status": "completed"])
    }

    /// The open items in a `get_items` reply. Throws when the reply doesn't hold this list, so a
    /// reply that can't be read is never taken for an empty list.
    public static func items(fromReply data: Data, entity: String) throws -> [OutsideItem] {
        guard let reply = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let lists = reply["service_response"] as? [String: Any] else { throw HomeAssistantError.unreadable }
        guard let list = lists[entity] as? [String: Any], let items = list["items"] as? [[String: Any]] else {
            throw HomeAssistantError.noSuchList
        }
        return items.prefix(maxItems).compactMap { item -> OutsideItem? in
            guard let uid = item["uid"] as? String, !uid.isEmpty, let summary = item["summary"] as? String else { return nil }
            if let status = item["status"] as? String, status != "needs_action" { return nil }
            return OutsideItem(id: uid, text: MealText.oneLine(summary))
        }
    }

    /// Finds the ids Home Assistant gave to lines Inglenook just added, which `add_item` doesn't
    /// return: each added line is matched by its text to an open item that wasn't there before.
    public static func ids(forAdded lines: [(id: UUID, text: String)], before: [OutsideItem], after: [OutsideItem]) -> [UUID: String] {
        let known = Set(before.map(\.id))
        var fresh = after.filter { !known.contains($0.id) }
        var found: [UUID: String] = [:]
        for line in lines {
            let wanted = MealText.folded(line.text)
            guard let index = fresh.firstIndex(where: { MealText.folded($0.text) == wanted }) else { continue }
            found[line.id] = fresh[index].id
            fresh.remove(at: index)
        }
        return found
    }
}
