import Foundation

/// What a catalogue would add to a collection, worked out before anything changes, for one screen and one
/// confirm: a catalogue is somebody else's words, so nothing in it is added without a tap (rule 4).
public struct CataloguePlan: Sendable, Hashable {
    /// The most pages read of one file, the most pictures taken at once and the largest file.
    public static let mostPages = 120
    public static let mostPictures = 600
    public static let mostBytes = 300 * 1024 * 1024
    /// The longer side a picture cut from a page or a shelf is kept at, in pixels.
    public static let longestSide = 700

    /// New to the list, still to find until they are marked.
    public let adding: [CollectionItem]
    /// Each thing that gets a picture, and the code it was found by. Never one that has a picture already.
    public let pictured: [CollectionItem.ID: ProductCode]
    /// The things already on the list that get one, in the list's order.
    public let gaining: [CollectionItem]
    /// Things left out because the collection is full.
    public let noRoom: Int
    /// The catalogue's file name, when things from it are added.
    public let catalogue: String?

    /// - Parameters:
    ///   - pictured: the codes a clear picture was found for.
    ///   - picturesOnly: for a list that is there already: nothing is added to it but pictures.
    public init(_ entries: [CatalogueEntry], pictured: Set<ProductCode>, to collection: ItemCollection, from file: String?, picturesOnly: Bool) {
        let known = collection.codes
        var adding: [CollectionItem] = [], seen = Set<ProductCode>()
        let new = picturesOnly ? [] : entries.filter { !known.contains($0.code) && seen.insert($0.code).inserted }
        for entry in new.prefix(max(ItemCollection.maxItems - collection.items.count, 0)) {
            adding.append(CollectionItem(name: entry.name, code: entry.code, pricePence: entry.pricePence))
        }
        noRoom = new.count - adding.count
        gaining = collection.items.filter { item in item.picture == nil && item.itsCodes.contains(where: pictured.contains) }
        var places: [CollectionItem.ID: ProductCode] = [:]
        for item in gaining + adding { places[item.id] = item.itsCodes.first(where: pictured.contains) }
        self.pictured = places
        self.adding = adding
        catalogue = picturesOnly ? nil : file.map { ($0 as NSString).lastPathComponent }
    }

    public var isEmpty: Bool { adding.isEmpty && pictured.isEmpty }

    /// Everything on the screen that shows what was found.
    public var shown: [CollectionItem] { adding + gaining }

    /// "Add 42 things", "Add 42 things and 38 pictures", "Add 38 pictures".
    public var confirmWords: String { "Add " + counted }
    /// After it: "Added 42 things and 38 pictures."
    public var doneWords: String { "Added \(counted)." }

    private var counted: String {
        let things = adding.isEmpty ? nil : Self.count(adding.count, "thing"), pictures = pictured.isEmpty ? nil : Self.count(pictured.count, "picture")
        return [things, pictures].compactMap { $0 }.joined(separator: " and ")
    }

    /// What was left alone, and what to do about it. Nil when there is nothing to say.
    public var leftWords: String? {
        var parts: [String] = []
        let bare = adding.count { pictured[$0.id] == nil }
        if bare > 0, !pictured.isEmpty { parts.append("\(bare) had no clear picture. Add pictures, on the collection's page, goes through them one by one.") }
        if bare > 0, pictured.isEmpty { parts.append("No picture was clearly of one thing, so none are added.") }
        if noRoom > 0 { parts.append("A collection holds \(ItemCollection.maxItems) things, so \(noRoom) more \(noRoom == 1 ? "is" : "are") left out.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }
}

extension CollectionItem {
    /// Its maker's number and its barcode.
    var itsCodes: [ProductCode] { [code, barcode].compactMap { $0 } }
}

extension ItemCollection {
    /// Every code on the list.
    public var codes: Set<ProductCode> { Set(items.flatMap(\.itsCodes)) }

    /// Codes of the things with no picture.
    public var codesWithoutPicture: Set<ProductCode> { Set(items.filter { $0.picture == nil }.flatMap(\.itsCodes)) }

    /// Adds what was confirmed. What has come onto the list since is left as it is.
    public mutating func add(_ plan: CataloguePlan) {
        let known = codes
        let new = plan.adding.filter { item in !item.itsCodes.contains(where: known.contains) }
        items += new.prefix(max(Self.maxItems - items.count, 0))
        if let catalogue = plan.catalogue { self.catalogue = catalogue }
    }

    /// Puts each picture on its thing, only where there is none: your own photo always wins.
    public mutating func setPictures(_ pictures: [CollectionItem.ID: ItemPicture]) {
        for index in items.indices where items[index].picture == nil { items[index].picture = pictures[items[index].id] }
    }
}
