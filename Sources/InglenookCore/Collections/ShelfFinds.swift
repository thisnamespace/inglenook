import Foundation

/// What a photo of a shelf shows of one collection, from the words on it and where they are, read on the
/// device. What it is sure of is marked in one go, with one Undo (Michael, 29 Dec 2026). What it isn't sure of
/// is asked about, and never marked by itself. Only things on the list are looked for.
public struct ShelfFinds: Sendable, Hashable {
    /// One thing, and the words in the photo that say so.
    public struct Find: Sendable, Hashable, Identifiable {
        public let id: CollectionItem.ID
        public let name: String
        /// The line it was read from: "Bonsai", for a bonsai tree.
        public let read: String
        public let box: PageBox
    }

    /// Had for certain, whether or not the list says so yet, in the list's order.
    public let sure: [Find]
    /// Might be there. None the list says they have already.
    public let unsure: [Find]

    /// The most it asks about: more is a photo it can't read.
    public static let mostAsked = 12

    public init(_ lines: [PlacedLine], in collection: ItemCollection) {
        var certain: [CollectionItem.ID: PlacedLine] = [:], likely: [CollectionItem.ID: PlacedLine] = [:]
        let about = CollectionWords.core(collection.name)
        func own(_ words: Set<String>) -> Set<String> {
            let left = words.subtracting(about)
            return left.isEmpty ? words : left
        }
        let named = collection.items.map { (item: $0, words: own(CollectionWords.core($0.name))) }.filter { !$0.words.isEmpty }
        for (index, line) in lines.enumerated() {
            let words = own(CollectionWords.core(line.text))
            for (item, isSure) in Self.byCode(line, in: collection, near: lines) + Self.byName(words, among: named) {
                if isSure { certain[item.id] = certain[item.id] ?? line } else { likely[item.id] = likely[item.id] ?? line }
            }
            // A name printed on two lines, one under the other: "Goods", "wagon".
            for next in lines[(index + 1)...] where Self.isUnder(next.box, line.box) {
                let both = own(CollectionWords.core(line.text + " " + next.text))
                let whole = named.filter { $0.words == both }
                guard both.count > 1, whole.count == 1 else { continue }
                certain[whole[0].item.id] = PlacedLine(line.text + " " + next.text, box: Self.around(line.box, next.box))
            }
        }
        func finds(_ found: [CollectionItem.ID: PlacedLine], _ takes: (CollectionItem) -> Bool) -> [Find] {
            collection.items.filter(takes).compactMap { item in
                found[item.id].map { Find(id: item.id, name: item.name, read: ProfileText.oneLine($0.text), box: $0.box) }
            }
        }
        sure = finds(certain) { _ in true }
        unsure = Array(finds(likely) { certain[$0.id] == nil && $0.state != .have }.prefix(Self.mostAsked))
    }

    // MARK: Matching

    /// A code in a line, and whether it could be anything else. "4" or "2026" on a box could be.
    private static func byCode(_ line: PlacedLine, in collection: ItemCollection, near lines: [PlacedLine]) -> [(CollectionItem, Bool)] {
        let words = ProfileText.oneLine(line.text).split(whereSeparator: \.isWhitespace)
        return words.flatMap { word -> [(CollectionItem, Bool)] in
            guard !word.contains("£"), !word.contains("$"), !word.contains("€"),
                  let code = ProductCode(printed: word.trimmingCharacters(in: CharacterSet(charactersIn: ".,:;#()[]"))) else { return [] }
            let exact = collection.items.filter { $0.itsCodes.contains(code) }
            guard !exact.isEmpty else {
                // A barcode with one thing's number inside it is only likely.
                return code.kind == .barcode ? collection.item(coded: code).map { [($0, false)] } ?? [] : []
            }
            guard exact.count == 1 else { return exact.map { ($0, false) } }
            let value = code.value, alone = words.count == 1
            if value.count <= 2 { return alone ? [(exact[0], false)] : [] }
            let isMixed = value.contains(where: \.isNumber) && value.contains { !$0.isNumber }
            let isYear = value.count == 4 && Int(value).map { (1900...2099).contains($0) } == true
            let isLong = value.count >= 5 || isMixed
            let named = CollectionWords.core(exact[0].name).filter { $0.count >= 3 && $0 != ProfileText.folded(value) }
            let saysSo = lines.contains { other in
                (other == line || isBeside(other.box, line.box)) && !named.isDisjoint(with: CollectionWords.core(other.text))
            }
            return [(exact[0], isLong || saysSo || (alone && value.count == 4 && !isYear))]
        }
    }

    /// A name in a line's words, and whether it is certainly that one.
    private static func byName(_ words: Set<String>, among named: [(item: CollectionItem, words: Set<String>)]) -> [(CollectionItem, Bool)] {
        guard letters(words) >= 4 else { return [] }
        let same = named.filter { $0.words == words }
        if !same.isEmpty { return same.map { ($0.item, same.count == 1) } }
        let inside = named.filter { $0.words.isSubset(of: words) && letters($0.words) >= 4 }
        // "Flower bouquet" and not "Flower" as well.
        let best = inside.filter { one in !inside.contains { one.words.isStrictSubset(of: $0.words) } }
        if !best.isEmpty {
            return best.compactMap { one in
                // A thing named in passing, in a sentence, is no box on a shelf.
                guard words.count - one.words.count <= 3 else { return nil }
                return (one.item, best.count == 1 && one.words.count > 1)
            }
        }
        // Part of a name, such as "Bonsai", when it is part of only one.
        let part = named.filter { words.isSubset(of: $0.words) }
        return part.count == 1 ? [(part[0].item, false)] : []
    }

    private static func letters(_ words: Set<String>) -> Int { words.reduce(0) { $0 + $1.count(where: \.isLetter) } }

    /// The next line of the same words.
    private static func isUnder(_ next: PageBox, _ line: PageBox) -> Bool {
        let tall = max(line.height, next.height)
        return next.y > line.y && next.y - line.maxY <= tall && next.y - line.maxY >= -tall / 2 && next.across(line) >= min(next.width, line.width) / 2
    }

    /// On the same box, as far as the words' own places can say.
    private static func isBeside(_ a: PageBox, _ b: PageBox) -> Bool {
        let tall = max(a.height, b.height) * 3
        return a.x - b.maxX <= tall && b.x - a.maxX <= tall && a.y - b.maxY <= tall && b.y - a.maxY <= tall
    }

    private static func around(_ a: PageBox, _ b: PageBox) -> PageBox {
        let x = min(a.x, b.x), y = min(a.y, b.y)
        return PageBox(x: x, y: y, width: max(a.maxX, b.maxX) - x, height: max(a.maxY, b.maxY) - y)
    }

    // MARK: Its picture

    /// The part of the photo that is this one thing: the smallest that has its words on it and nobody else's.
    /// Nil when there is no such part, and it is left for "Add pictures".
    /// - Parameter things: where things stand in the photo, as Vision sees them.
    public func picture(of find: Find, things: [PageBox], photo: PageBox) -> PageBox? {
        let others = (sure + unsure).filter { $0.id != find.id }.map(\.box)
        return things.filter { thing in
            thing.holds(find.box) && thing.height >= find.box.height * 3 && thing.area >= photo.area * 0.01 && thing.area <= photo.area * 0.9
                && !others.contains { thing.shared(with: $0) > $0.area * 0.3 }
        }.min { $0.area < $1.area }
    }

    // MARK: Words

    /// "Added 5.", "Added 5, with 3 pictures.", "Added 1 picture. The rest was marked already."
    public static func doneWords(added: Int, pictures: Int, asking: Int) -> String {
        var words = if added > 0 {
            "Added \(added)\(pictures > 0 ? ", with \(CataloguePlan.count(pictures, "picture"))" : "")."
        } else if pictures > 0 {
            "Added \(CataloguePlan.count(pictures, "picture")). What it read was marked already."
        } else if asking == 0 {
            "What it read was marked already."
        } else {
            "Nothing was clear enough to add."
        }
        if asking > 0 { words += " \(asking) to check." }
        return words
    }
}

extension ItemCollection {
    /// Marks things as had, as a tap on each would.
    public mutating func markHad(_ ids: Set<CollectionItem.ID>) {
        for index in items.indices where ids.contains(items[index].id) && items[index].state != .have {
            items[index].state = .have
            items[index].bought = nil
        }
    }
}
