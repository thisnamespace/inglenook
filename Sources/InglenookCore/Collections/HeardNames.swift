import Foundation

// What a rough name was said to mean, so it isn't asked again (Michael, 30 Dec 2026). Each is a choice the person
// made: "large car car family" is Family Classic Car, or is right as it is. Kept with the collection, listed on
// its page under Names you've chosen, deletable there, and gone with the thing or the collection (rule 6). It is
// theirs alone, so a family copy leaves it out.

public struct HeardName: Codable, Sendable, Hashable, Identifiable {
    /// As it was typed or said.
    public let said: String
    /// The thing it means. One whose own name this is was left as it is.
    public let item: CollectionItem.ID
    public let chosen: Date

    public var id: String { said }

    public init(said: String, item: CollectionItem.ID, chosen: Date) {
        self.said = said
        self.item = item
        self.chosen = chosen
    }
}

extension ItemCollection {
    static let mostHeard = 300

    /// Remembers what a rough name means. One said before is written over.
    public mutating func remember(_ said: String, as item: CollectionItem.ID, at date: Date = Date()) {
        let said = CollectionItem(name: said).name, key = Self.heardKey(said)
        guard !key.isEmpty, items.contains(where: { $0.id == item }) else { return }
        let kept = (heard ?? []).filter { Self.heardKey($0.said) != key }
        heard = Array(([HeardName(said: said, item: item, chosen: date)] + kept).prefix(Self.mostHeard))
    }

    public mutating func forget(_ heardName: HeardName.ID) {
        heard?.removeAll { $0.id == heardName }
        if heard?.isEmpty == true { heard = nil }
    }

    /// The thing a rough name was said to mean before.
    public func remembered(_ said: String) -> CollectionItem? {
        let key = Self.heardKey(said)
        guard !key.isEmpty, let found = heard?.first(where: { Self.heardKey($0.said) == key }) else { return nil }
        return items.first { $0.id == found.item }
    }

    /// This thing's name was looked at and left as it is, so it isn't asked about again.
    public func isLeftAsItIs(_ item: CollectionItem) -> Bool { remembered(item.name)?.id == item.id }

    /// Those still on the list, each with what it means, for the page that lists them.
    public var heardNames: [(name: HeardName, item: CollectionItem)] {
        (heard ?? []).compactMap { one in items.first { $0.id == one.item }.map { (name: one, item: $0) } }
    }

    /// "Did you mean ...?" for a name that is on the list by no name it has: the likeliest first, none when nothing is near.
    public func suggestions(for said: String) -> [CollectionItem] {
        guard !items.isEmpty, item(matching: said) == nil else { return [] }
        let list = RangeList(self), meant = list.meant(by: said)
        let first = [meant.already].compactMap { $0 } + meant.both
        let likely = first + meant.maybe.filter { one in !first.contains { $0.id == one.id } }
        return likely.prefix(RangeList.mostOffered).compactMap { entry in items.first { $0.id == entry.id } }
    }

    /// "Did you mean Family Oak Cart or Tabby Cat Family?" Nil with nothing to offer.
    public static func didYouMean(_ items: [CollectionItem]) -> String? {
        guard let last = items.last else { return nil }
        let first = items.dropLast().map(\.name).joined(separator: ", ")
        return "Did you mean \(first.isEmpty ? last.name : first + " or " + last.name)?"
    }

    private static func heardKey(_ said: String) -> String { RangeWords.list(said).joined(separator: " ") }
}
