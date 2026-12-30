import Foundation

// Collections: what someone has and wants, with product codes (Michael's decision of 26 Dec 2026).
// A checklist is made only from a catalogue you share: Inglenook ships no catalogue of its own.
// Things are added by barcode, by words or from a photo of a shelf, and each waits for your
// confirm; a photo is read on the device and never kept, so only the words it found reach here.
// "Bought" is yours alone: it never goes to the family, and the person sees their collection
// without it. Everything is listed in Settings to change, delete and export (rule 6).

/// A barcode (EAN-13, UPC-A or EAN-8) or a maker's number, such as a Lego set's "10311", a card's
/// "25/165" or "FS-53".
public struct ProductCode: Codable, Sendable, Hashable, CustomStringConvertible {
    public enum Kind: String, Codable, Sendable, Hashable {
        case barcode
        case makersNumber
    }

    public var kind: Kind
    public var value: String

    /// A barcode whose check digit is right, or a maker's number of 3 to 7 digits.
    public init?(_ text: String) {
        let digits = text.filter(\.isNumber)
        guard digits.count == text.filter({ !$0.isWhitespace && $0 != "-" }).count, !digits.isEmpty else { return nil }
        if [8, 12, 13].contains(digits.count) {
            guard Self.checkDigitIsRight(digits) else { return nil }
            // A UPC-A is an EAN-13 with a leading 0, so both match the same box.
            kind = .barcode
            value = digits.count == 12 ? "0" + digits : digits
        } else if (3...7).contains(digits.count) {
            kind = .makersNumber
            value = digits
        } else {
            return nil
        }
    }

    /// Any short code as it is printed, where the words are known to be one: "FS-53", "25/165", "12",
    /// "CC1722". Not for a name somebody typed: `init(_:)` is stricter, so "3 bears" is never a code.
    public init?(printed text: String) {
        if let strict = ProductCode(text) {
            self = strict
            return
        }
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (1...12).contains(code.count), code.contains(where: \.isNumber),
              code.allSatisfy({ ($0.isASCII && ($0.isLetter || $0.isNumber)) || "-/.".contains($0) }),
              code.first.map({ $0.isLetter || $0.isNumber }) == true, code.last.map({ $0.isLetter || $0.isNumber }) == true,
              // A long run of digits is a barcode, and this one's check digit is wrong.
              !(code.allSatisfy(\.isNumber) && code.count > 7) else { return nil }
        kind = .makersNumber
        value = code
    }

    /// Whether this maker's number sits inside a barcode, just before its check digit, as many makers
    /// print them: 5341 in 5054131053416. A likely match and no more, since not every maker does.
    func isInside(_ barcode: ProductCode) -> Bool {
        guard kind == .makersNumber, barcode.kind == .barcode, (3...7).contains(value.count), value.allSatisfy(\.isNumber) else { return false }
        return barcode.value.dropLast().hasSuffix(value)
    }

    public var description: String { value }

    static func checkDigitIsRight(_ digits: String) -> Bool {
        let numbers = digits.compactMap(\.wholeNumberValue)
        guard let check = numbers.last else { return false }
        let body = numbers.dropLast().reversed()
        let sum = body.enumerated().reduce(0) { total, pair in total + pair.element * (pair.offset % 2 == 0 ? 3 : 1) }
        return (10 - sum % 10) % 10 == check
    }
}

/// Bought by you, as a gift: never shown to the person or the family.
public struct BoughtMark: Codable, Sendable, Hashable {
    public var on: Date
    public var occasion: String?

    public init(on: Date, occasion: String? = nil) {
        self.on = on
        self.occasion = occasion
    }
}

public struct CollectionItem: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 120

    public enum State: String, Codable, Sendable, Hashable {
        /// They have it.
        case have
        /// They'd like it.
        case want
        /// On the checklist, and neither had nor wanted yet.
        case missing
    }

    public var id: UUID
    public var name: String
    public var code: ProductCode?
    /// The barcode on its box, once it has been scanned, beside the maker's own number.
    public var barcode: ProductCode?
    /// The price the catalogue gave, in pence.
    public var pricePence: Int?
    public var state: State
    public var bought: BoughtMark?
    public var picture: ItemPicture?
    /// What shops asked for it when it was looked up, the newest first (`ShopPrice`). Nil until one is.
    public var prices: [ShopPrice]?
    /// How many they have, when it's more than one.
    public var count: Int?
    /// A line of your own about it.
    public var note: String?

    public static let maxNoteLength = 300

    public init(id: UUID = UUID(), name: String, code: ProductCode? = nil, pricePence: Int? = nil, state: State = .missing,
                bought: BoughtMark? = nil, barcode: ProductCode? = nil) {
        self.barcode = barcode
        self.id = id
        self.name = String(ProfileText.oneLine(name).prefix(Self.maxNameLength))
        self.code = code
        self.pricePence = pricePence
        self.state = state
        self.bought = bought
    }
}

/// One person's collection of one kind of thing: "Lego Botanical", "Pokémon Scarlet cards".
public struct ItemCollection: Codable, Sendable, Hashable, Identifiable {
    public static let maxItems = 2000

    public var id: UUID
    public var name: String
    /// Whose it is: a name, and their profile when they are in Settings, People and invites.
    public var owner: String
    public var profileID: FamilyProfile.ID?
    public var items: [CollectionItem]
    /// The catalogue the checklist came from, by its file name only.
    public var catalogue: String?
    /// What rough names were said to mean (`HeardName`). Nil until one is chosen.
    public var heard: [HeardName]?

    public init(id: UUID = UUID(), name: String, owner: String, profileID: FamilyProfile.ID? = nil,
                items: [CollectionItem] = [], catalogue: String? = nil) {
        self.id = id
        self.name = ProfileText.oneLine(name)
        self.owner = ProfileText.oneLine(owner)
        self.profileID = profileID
        self.items = items
        self.catalogue = catalogue
    }

    /// The item with this code, or whose name is this.
    public func item(matching words: String) -> CollectionItem? {
        if let code = ProductCode(printed: words), let found = item(coded: code) { return found }
        let wanted = CollectionWords.core(words)
        guard !wanted.isEmpty else { return nil }
        let matches = items.filter { CollectionWords.same(wanted, CollectionWords.core($0.name)) }
        // Its own name first, then what those words were said to mean before.
        return (matches.count == 1 ? matches[0] : matches.first { CollectionWords.core($0.name) == wanted }) ?? remembered(words)
    }

    /// The item with this code, or whose maker's number is inside this barcode when only one fits. The
    /// longest number that fits wins, so "341" never beats "5341".
    public func item(coded code: ProductCode) -> CollectionItem? {
        if let exact = items.first(where: { $0.code == code || $0.barcode == code }) { return exact }
        let likely = items.filter { $0.barcode == nil && $0.code?.isInside(code) == true }
        guard let longest = likely.compactMap({ $0.code?.value.count }).max() else { return nil }
        let best = likely.filter { $0.code?.value.count == longest }
        return best.count == 1 ? best[0] : nil
    }

    /// Whether that item was matched by its number inside the barcode, and not by a code known to be its own.
    public func isOnlyLikely(_ item: CollectionItem, for code: ProductCode) -> Bool { item.code != code && item.barcode != code }

    /// Marks an item as had from its box, and keeps the barcode, so the next scan is certain.
    public mutating func scanned(_ id: CollectionItem.ID, as code: ProductCode) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].state = .have
        items[index].bought = nil
        if code.kind == .barcode, items[index].code != code { items[index].barcode = code }
    }

    /// The items whose name or code has these words, in the order they are listed.
    public func items(searching words: String) -> [CollectionItem] {
        let wanted = ProfileText.folded(words).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !wanted.isEmpty else { return items }
        return items.filter { item in
            let text = ProfileText.folded([item.name, item.code?.value ?? "", item.barcode?.value ?? ""].joined(separator: " "))
            return wanted.allSatisfy(text.contains)
        }
    }

    /// The collection as the person and the family may see it: no "Bought", and none of your own ways of saying a name.
    public var forSharing: ItemCollection {
        var copy = self
        copy.heard = nil
        for index in copy.items.indices { copy.items[index].bought = nil }
        return copy
    }

    /// What's still to get: missing or wanted, and not bought by you. Known to cost no more than
    /// the budget, cheapest first, then the ones with no price.
    public func missing(under budgetPence: Int? = nil) -> [CollectionItem] {
        let open = items.filter { $0.state != .have && $0.bought == nil }
        let priced = open.filter { item in
            guard let price = item.knownPence else { return false }
            return budgetPence.map { price <= $0 } ?? true
        }.sorted { ($0.knownPence ?? 0, $0.name) < ($1.knownPence ?? 0, $1.name) }
        return priced + open.filter { $0.knownPence == nil }
    }
}

/// Everyone's collections.
public struct CollectionBook: Codable, Sendable, Hashable {
    public static let maxCollections = 100

    public var collections: [ItemCollection]

    public init(collections: [ItemCollection] = []) {
        self.collections = collections
    }

    public static let empty = CollectionBook()

    enum CodingKeys: String, CodingKey { case collections }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        collections = (try? c.decodeIfPresent([Lenient<ItemCollection>].self, forKey: .collections))?.compactMap(\.value) ?? []
    }

    /// Whose collections, by name: "Isla", "Isla Okafor", ignoring case.
    public func collections(of owner: String) -> [ItemCollection] {
        let wanted = ProfileText.folded(owner)
        return collections.filter { collection in
            let name = ProfileText.folded(collection.owner)
            return name == wanted || name.split(separator: " ").first.map(String.init) == wanted
        }
    }

    @discardableResult
    public mutating func add(_ collection: ItemCollection, profiles: ProfileBook = .empty) -> ItemCollection? {
        guard collections.count < Self.maxCollections, !collection.name.isEmpty, !collection.owner.isEmpty else { return nil }
        var collection = collection
        if collection.profileID == nil {
            let wanted = ProfileText.folded(collection.owner)
            collection.profileID = profiles.people.first { ProfileText.folded($0.name) == wanted
                || ProfileText.folded($0.name).split(separator: " ").first.map(String.init) == wanted }?.id
        }
        collection.items = Array(collection.items.prefix(ItemCollection.maxItems))
        collections.append(collection)
        return collection
    }

    public mutating func update(_ collection: ItemCollection) {
        guard let index = collections.firstIndex(where: { $0.id == collection.id }) else { return }
        collections[index] = collection
    }

    public mutating func delete(_ id: ItemCollection.ID) {
        collections.removeAll { $0.id == id }
    }

    /// Changes one item in place.
    public mutating func change(_ item: CollectionItem.ID, in id: ItemCollection.ID, _ edit: (inout CollectionItem) -> Void) {
        guard let index = collections.firstIndex(where: { $0.id == id }),
              let at = collections[index].items.firstIndex(where: { $0.id == item }) else { return }
        edit(&collections[index].items[at])
    }

    public mutating func deleteItem(_ item: CollectionItem.ID, from id: ItemCollection.ID) {
        guard let index = collections.firstIndex(where: { $0.id == id }) else { return }
        collections[index].items.removeAll { $0.id == item }
        for heard in collections[index].heard ?? [] where heard.item == item { collections[index].forget(heard.id) }
    }

    /// Adds what you confirmed: a new item, or a change of state to one already there.
    public mutating func apply(_ draft: CollectionDraft) {
        guard draft.question == nil, let id = draft.collectionID,
              let index = collections.firstIndex(where: { $0.id == id }) else { return }
        if let itemID = draft.itemID, let at = collections[index].items.firstIndex(where: { $0.id == itemID }) {
            collections[index].items[at].state = draft.state
        } else if collections[index].items.count < ItemCollection.maxItems {
            collections[index].items.append(CollectionItem(name: draft.name, code: draft.code, pricePence: draft.pricePence,
                                                           state: draft.state))
        }
    }

    /// Marks something bought by you. Yours alone: see `ItemCollection.forSharing`.
    public mutating func markBought(_ item: CollectionItem.ID, in id: ItemCollection.ID, on date: Date, occasion: String? = nil) {
        guard let index = collections.firstIndex(where: { $0.id == id }),
              let at = collections[index].items.firstIndex(where: { $0.id == item }) else { return }
        collections[index].items[at].bought = BoughtMark(on: date, occasion: occasion)
    }

    /// Their collections as they and the family may see them.
    public var forSharing: CollectionBook {
        CollectionBook(collections: collections.map(\.forSharing))
    }

    /// Every item as CSV, for Settings, Export. "Bought" is in it, since the export is yours.
    public func exportCSV(calendar: Calendar = .current) -> String {
        func day(_ date: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        }
        var lines = ["Owner,ItemCollection,Item,Code,Price,State,Bought,Last price seen,Seen at,Seen on"]
        for collection in collections {
            for item in collection.items {
                let bought = item.bought.map { day($0.on) } ?? "", seen = item.lastPrice
                let fields = [collection.owner, collection.name, item.name, item.code?.value ?? "",
                              item.pricePence.map(CollectionWords.price) ?? "", item.state.rawValue.capitalized, bought,
                              seen?.amount ?? "", seen?.site ?? "", seen.map { day($0.seen) } ?? ""]
                lines.append(fields.map(CollectionWords.csvField).joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

enum CollectionWords {
    static let ignored: Set<String> = ["a", "an", "the", "set", "kit", "pack", "of", "and", "new", "lego", "edition", "box"]

    static func core(_ text: String) -> Set<String> {
        Set(ProfileText.folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !ignored.contains($0) })
    }

    /// "orchid" and "Lego Icons Orchid".
    static func same(_ a: Set<String>, _ b: Set<String>) -> Bool {
        !a.isEmpty && !b.isEmpty && (a.isSubset(of: b) || b.isSubset(of: a))
    }

    static func price(_ pence: Int) -> String {
        pence % 100 == 0 ? "£\(pence / 100)" : String(format: "£%d.%02d", pence / 100, pence % 100)
    }

    /// 3999 for "£39.99".
    static func pence(in text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"£\s?(\d{1,5})(?:\.(\d{2}))?"#),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let pounds = Range(match.range(at: 1), in: text).flatMap({ Int(text[$0]) }) else { return nil }
        let pence = Range(match.range(at: 2), in: text).flatMap { Int(text[$0]) } ?? 0
        return pounds * 100 + pence
    }

    static func csvField(_ text: String) -> String {
        var text = text
        if let first = text.first, "=+-@".contains(first) { text = "'" + text }
        guard text.contains(where: { ",\"\n".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
