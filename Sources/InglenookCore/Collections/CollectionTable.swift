import Foundation

/// How a collection's things are shown: the switch under More.
public enum CollectionLayout: String, Codable, CaseIterable, Sendable, Hashable, Identifiable {
    case pictures, list, table

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pictures: "Pictures"
        case .list: "List"
        case .table: "Table"
        }
    }

    /// The ones to choose from. The table needs an iPad's or a Mac's width, and letters small enough for columns.
    public static func offered(hasRoom: Bool) -> [CollectionLayout] { hasRoom ? allCases : [.pictures, .list] }

    /// What is shown where there is no room for the one chosen: the pictures in place of a table.
    public func shown(hasRoom: Bool) -> CollectionLayout { self == .table && !hasRoom ? .pictures : self }
}

/// One thing as a row of the table (Michael, 29 Dec 2026).
public struct CollectionTableRow: Sendable, Hashable, Identifiable {
    public enum Column: String, Sendable, Hashable, CaseIterable {
        case name, code, status, count, price, note
    }

    public let item: CollectionItem

    public init(_ item: CollectionItem) { self.item = item }

    public var id: CollectionItem.ID { item.id }
    public var name: String { item.name }
    public var code: String { item.code?.value ?? "" }
    /// "Has it", "Wanted", "Still needed". "Bought by you" is with it, as beside a picture: this is your own
    /// page, and `ItemCollection.forSharing` has no such mark to show.
    public var status: String {
        switch item.state {
        case .have: "Has it"
        case .want: item.bought == nil ? "Wanted" : "Wanted, bought by you"
        case .missing: item.bought == nil ? "Still needed" : "Still needed, bought by you"
        }
    }
    /// How many they have: none until they have one.
    public var count: Int { item.state == .have ? item.count ?? 1 : 0 }
    /// The last a shop asked, with the day it was seen, or the catalogue's.
    public var price: String { item.shortPrice() ?? "" }
    public var note: String { item.note ?? "" }

    /// Which comes first by one column. A thing with no code, price or note is last whichever way it is
    /// sorted, and two that are level go by name.
    public func compare(_ other: CollectionTableRow, by column: Column, descending: Bool = false) -> ComparisonResult {
        func turned(_ result: ComparisonResult) -> ComparisonResult {
            guard descending else { return result }
            return switch result {
            case .orderedAscending: .orderedDescending
            case .orderedDescending: .orderedAscending
            case .orderedSame: .orderedSame
            }
        }
        func numbers(_ a: Int, _ b: Int) -> ComparisonResult { a == b ? .orderedSame : a < b ? .orderedAscending : .orderedDescending }
        func words(_ a: String, _ b: String) -> ComparisonResult {
            // "Sticker 9" before "Sticker 10", and "É" beside "E".
            a.compare(b, options: [.caseInsensitive, .diacriticInsensitive, .numeric])
        }
        /// Those with nothing in the column after the rest.
        func blanksLast(_ a: Bool, _ b: Bool, _ result: () -> ComparisonResult) -> ComparisonResult {
            if a != b { return a ? .orderedDescending : .orderedAscending }
            return a ? .orderedSame : turned(result())
        }
        let first: ComparisonResult = switch column {
        case .name: turned(words(name, other.name))
        case .code: blanksLast(code.isEmpty, other.code.isEmpty) { words(code, other.code) }
        case .status: turned(numbers(Self.rank(item.state), Self.rank(other.item.state)))
        case .count: turned(numbers(count, other.count))
        case .price: blanksLast(item.knownPence == nil, other.item.knownPence == nil) { numbers(item.knownPence ?? 0, other.item.knownPence ?? 0) }
        case .note: blanksLast(note.isEmpty, other.note.isEmpty) { words(note, other.note) }
        }
        return first == .orderedSame && column != .name ? words(name, other.name) : first
    }

    private static func rank(_ state: CollectionItem.State) -> Int {
        switch state {
        case .have: 0
        case .want: 1
        case .missing: 2
        }
    }
}
