import Foundation

// Reading a catalogue, a barcode, some words or a shelf photo's text into things to confirm, and
// answering "has she got this?" and "what's missing under £25?". Plain code, on this device. The
// app reads a shared PDF's text and a photo's text on the device (PDFKit and Vision) and hands
// only the words here; the picture is never kept.

/// One line of a catalogue: a name, its code and the price it gave.
public struct CatalogueEntry: Sendable, Hashable {
    public var name: String
    public var code: ProductCode
    public var pricePence: Int?
}

public enum Catalogue {
    public static let maxEntries = 2000

    /// The checklist in a catalogue's text: each line with a code and a name, such as
    /// "10311 Orchid £39.99" or "Orchid (10311) - £39.99". A heading or a line with no code is
    /// skipped, and a code seen twice is kept once.
    public static func entries(in text: String) -> [CatalogueEntry] {
        var found: [CatalogueEntry] = []
        var seen = Set<ProductCode>()
        let codePattern = #"(?<![\d£.,])(\d{3,7}|\d{8}|\d{12,13})(?![\d.,]*\d)"#
        guard let regex = try? NSRegularExpression(pattern: codePattern) else { return [] }
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = ProfileText.oneLine(String(raw))
            guard line.count <= 200 else { continue }
            let range = NSRange(line.startIndex..., in: line)
            // The code is the first number that isn't a price or part of one.
            let codes = regex.matches(in: line, range: range).compactMap { match -> (String, Range<String.Index>)? in
                guard let r = Range(match.range(at: 1), in: line) else { return nil }
                return (String(line[r]), r)
            }
            guard let (digits, codeRange) = codes.first(where: { ProductCode($0.0) != nil }), let code = ProductCode(digits),
                  !seen.contains(code) else { continue }
            var name = line
            name.removeSubrange(codeRange)
            let price = CollectionWords.pence(in: name)
            // "Brickworld Botanical 2026" is a heading with a year, not a set.
            if price == nil, digits.count == 4, let year = Int(digits), (1900...2099).contains(year) { continue }
            name = name.replacingOccurrences(of: #"£\s?\d{1,5}(?:\.\d{2})?"#, with: "", options: .regularExpression)
            name = name.replacingOccurrences(of: #"(?i)\b(?:set|item|no\.?|number|ref|ean|upc|code)\s*[:#]?\s*(?=$|\s|\()"#, with: " ",
                                             options: .regularExpression)
            name = name.replacingOccurrences(of: #"[()\[\]|•·\t]"#, with: " ", options: .regularExpression)
            name = name.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–:,."))
            guard name.contains(where: \.isLetter), name.count >= 2 else { continue }
            seen.insert(code)
            found.append(CatalogueEntry(name: String(name.prefix(CollectionItem.maxNameLength)), code: code, pricePence: price))
            if found.count == maxEntries { break }
        }
        // Cards, stickers and small figures: "25/165 Pip the badger", "FS-53 Acorn cart", "12 Hollow oak".
        if found.isEmpty { found = shortCodes(in: text) }
        return found.isEmpty ? codesOnTheirOwnLines(in: text) : found
    }

    /// The fewest codes on lines of their own before the line beside each is taken for its name.
    static let fewestOwnLines = 3

    /// "Goods wagon", then "4531" on the next line, as under a picture; or the code first and the name after
    /// it, whichever way more of them are. Only for a catalogue with no code and name on one line.
    private static func codesOnTheirOwnLines(in text: String) -> [CatalogueEntry] {
        let lines = text.split(whereSeparator: \.isNewline).map { ProfileText.oneLine(String($0)) }.filter { !$0.isEmpty }
        func withoutPrice(_ line: String) -> String {
            line.replacingOccurrences(of: #"£\s?\d{1,5}(?:\.\d{2})?"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–:,.#()"))
        }
        let codes = lines.map { line -> ProductCode? in
            let word = withoutPrice(line)
            return word.contains(" ") || word.count < 3 ? nil : ProductCode(printed: word)
        }
        func name(at index: Int) -> String? {
            guard lines.indices.contains(index), codes[index] == nil else { return nil }
            let name = withoutPrice(lines[index])
            return name.filter(\.isLetter).count >= 2 && name.count <= 80 ? name : nil
        }
        let own = lines.indices.filter { codes[$0] != nil }
        let before = own.filter { name(at: $0 - 1) != nil }.count, after = own.filter { name(at: $0 + 1) != nil }.count
        let step = after > before ? 1 : -1
        var seen = Set<ProductCode>()
        let found = own.compactMap { index -> CatalogueEntry? in
            guard let code = codes[index], let name = name(at: index + step), seen.insert(code).inserted else { return nil }
            return CatalogueEntry(name: name, code: code, pricePence: CollectionWords.pence(in: lines[index]) ?? CollectionWords.pence(in: lines[index + step]))
        }
        return found.count >= fewestOwnLines ? Array(found.prefix(maxEntries)) : []
    }

    /// The fewest lines that start with a short code before they are taken for a list of them, so "3 pieces
    /// included" in a leaflet makes no checklist.
    static let fewestShortCodes = 5

    private static func shortCodes(in text: String) -> [CatalogueEntry] {
        var found: [CatalogueEntry] = []
        var seen = Set<ProductCode>()
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = ProfileText.oneLine(String(raw))
            guard line.count <= 200, let space = line.firstIndex(of: " "),
                  let code = ProductCode(printed: line[..<space].trimmingCharacters(in: CharacterSet(charactersIn: ".:#()"))),
                  !seen.contains(code) else { continue }
            var name = String(line[space...])
            let price = CollectionWords.pence(in: name)
            name = name.replacingOccurrences(of: #"£\s?\d{1,5}(?:\.\d{2})?"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: " -–:,."))
            guard name.filter(\.isLetter).count >= 2 else { continue }
            seen.insert(code)
            found.append(CatalogueEntry(name: String(name.prefix(CollectionItem.maxNameLength)), code: code, pricePence: price))
            if found.count == maxEntries { break }
        }
        return found.count >= fewestShortCodes ? found : []
    }

    /// A new collection for someone, every entry missing until they're marked had or wanted.
    public static func checklist(named name: String, for owner: String, from text: String, catalogue: String?) -> ItemCollection {
        ItemCollection(name: name, owner: owner,
                       items: entries(in: text).map { CollectionItem(name: $0.name, code: $0.code, pricePence: $0.pricePence) },
                       catalogue: catalogue.map { ($0 as NSString).lastPathComponent })
    }
}

/// Something read for a collection, waiting for your confirm.
public struct CollectionDraft: Sendable, Hashable {
    public enum Question: Sendable, Hashable {
        case whose
        case which
        case what

        public var text: String {
            switch self {
            case .whose: "Whose collection is it?"
            case .which: "Which collection is it in?"
            case .what: "What is it?"
            }
        }
    }

    public enum From: String, Sendable, Hashable {
        case barcode, words, shelfPhoto
    }

    public var collectionID: ItemCollection.ID?
    /// The item already in the collection that this matches.
    public var itemID: CollectionItem.ID?
    public var name: String
    public var code: ProductCode?
    public var pricePence: Int?
    public var state: CollectionItem.State
    public var from: From
    public var question: Question?
}

public enum CollectionReading {
    /// A scanned barcode or a typed code: the item it is, in this person's collections.
    public static func barcode(_ scanned: String, owner: String, in book: CollectionBook, state: CollectionItem.State = .have) -> CollectionDraft {
        let code = ProductCode(scanned)
        let theirs = book.collections(of: owner)
        for collection in theirs {
            if let code, let item = collection.item(coded: code) {
                return CollectionDraft(collectionID: collection.id, itemID: item.id, name: item.name, code: code,
                                       pricePence: item.pricePence, state: state, from: .barcode, question: nil)
            }
        }
        // Not on a checklist: a new item that still needs a name.
        return CollectionDraft(collectionID: theirs.count == 1 ? theirs[0].id : nil, itemID: nil, name: "", code: code,
                               pricePence: nil, state: state, from: .barcode,
                               question: theirs.isEmpty ? .whose : theirs.count > 1 ? .which : .what)
    }

    /// "Isla has the orchid", "Isla's got 10311", "Isla wants the bonsai", "add the bonsai to Isla's wants".
    public static func words(_ text: String, in book: CollectionBook) -> CollectionDraft {
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'"))
            .trimmingCharacters(in: CharacterSet(charactersIn: " .!?"))
        let patterns: [(String, CollectionItem.State, Bool)] = [
            (#"^(?i:add|put)\s+(.+?)\s+(?i:to)\s+(.+?)'s\s+(?i:wants|wishlist|wish list|list)$"#, .want, true),
            (#"^(?i:add|put)\s+(.+?)\s+(?i:to)\s+(.+?)'s\s+(?i:collection)$"#, .have, true),
            (#"^(.+?)(?:\s+(?i:has got|has|got|owns|already has)|(?i:'s\s+got))\s+(.+)$"#, .have, false),
            (#"^(.+?)\s+(?i:wants|would like|'d like|is after|is saving for)\s+(.+)$"#, .want, false)
        ]
        for (pattern, state, thingFirst) in patterns {
            guard let groups = groups(pattern, line) else { continue }
            let owner = thingFirst ? groups[1] : groups[0]
            let thing = (thingFirst ? groups[0] : groups[1])
                .replacingOccurrences(of: #"(?i)^(?:the|a|an)\s+"#, with: "", options: .regularExpression)
            return draft(thing, owner: owner, state: state, from: .words, in: book)
        }
        return CollectionDraft(collectionID: nil, itemID: nil, name: line, code: nil, pricePence: nil, state: .have,
                               from: .words, question: .whose)
    }

    /// The text a shelf photo showed, read on the device: one draft for each line that is
    /// something on this person's checklists, by code or by name. Nothing else is kept.
    public static func shelf(_ lines: [String], owner: String, in book: CollectionBook) -> [CollectionDraft] {
        var found: [CollectionDraft] = []
        var seen = Set<CollectionItem.ID>()
        for line in lines {
            for collection in book.collections(of: owner) {
                let words = ProfileText.oneLine(line)
                let byCode = words.split { !$0.isNumber }.compactMap { ProductCode(String($0)) }
                    .compactMap { code in collection.items.first { $0.code == code } }.first
                guard let item = byCode ?? collection.item(matching: words), item.state != .have,
                      seen.insert(item.id).inserted else { continue }
                found.append(CollectionDraft(collectionID: collection.id, itemID: item.id, name: item.name, code: item.code,
                                             pricePence: item.pricePence, state: .have, from: .shelfPhoto, question: nil))
            }
        }
        return found
    }

    static func draft(_ thing: String, owner: String, state: CollectionItem.State, from: CollectionDraft.From,
                      in book: CollectionBook) -> CollectionDraft {
        let owner = owner.replacingOccurrences(of: #"(?i)^(?:my|our)\s+"#, with: "", options: .regularExpression)
        let theirs = book.collections(of: owner)
        let name = thing.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !["it", "that", "this", "one", "something"].contains(name.lowercased()) else {
            return CollectionDraft(collectionID: theirs.count == 1 ? theirs[0].id : nil, itemID: nil, name: "", code: nil,
                                   pricePence: nil, state: state, from: from, question: theirs.isEmpty ? .whose : .what)
        }
        for collection in theirs {
            if let item = collection.item(matching: name) {
                return CollectionDraft(collectionID: collection.id, itemID: item.id, name: item.name, code: item.code,
                                       pricePence: item.pricePence, state: state, from: from, question: nil)
            }
        }
        return CollectionDraft(collectionID: theirs.count == 1 ? theirs[0].id : nil, itemID: nil, name: name,
                               code: ProductCode(name), pricePence: nil, state: state, from: from,
                               question: theirs.isEmpty ? .whose : theirs.count > 1 ? .which : nil)
    }

    static func groups(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }
}

// MARK: Questions

public enum CollectionAnswers {
    /// "Has she got this?" for a code, a scanned barcode or a name.
    public static func has(_ thing: String, owner: String, in book: CollectionBook) -> String {
        let theirs = book.collections(of: owner)
        guard !theirs.isEmpty else { return "I don't have a collection for \(owner) yet." }
        for collection in theirs {
            guard let item = collection.item(matching: thing) else { continue }
            let bought = item.bought != nil ? " You've bought it for them." : ""
            switch item.state {
            case .have: return "Yes, \(owner) has \(item.name).\(bought)"
            case .want: return "No, \(owner) wants \(item.name).\(bought)"
            case .missing: return "No, \(item.name) is missing from \(owner)'s \(collection.name).\(bought)"
            }
        }
        return "I can't find that in \(owner)'s collections."
    }

    /// "What's missing under £25?" for one person, cheapest first. Unpriced ones are named after.
    public static func missing(owner: String, under budgetPence: Int?, in book: CollectionBook) -> String {
        let theirs = book.collections(of: owner)
        guard !theirs.isEmpty else { return "I don't have a collection for \(owner) yet." }
        let budget = budgetPence.map { " under " + CollectionWords.price($0) } ?? ""
        let items = theirs.flatMap { $0.missing(under: budgetPence) }
        guard !items.isEmpty else { return "Nothing missing from \(owner)'s collections\(budget)." }
        let priced = items.compactMap { item in item.pricePence.map { "\(item.name), \(CollectionWords.price($0))" } }.prefix(8)
        let unpriced = items.filter { $0.pricePence == nil }.prefix(4).map(\.name)
        var parts: [String] = []
        if !priced.isEmpty { parts.append("Missing\(budget): " + priced.joined(separator: "; ") + ".") }
        if !unpriced.isEmpty { parts.append("No price known for " + unpriced.joined(separator: ", ") + ".") }
        return parts.joined(separator: " ")
    }

    /// Reads "what's missing under £25", "what is Isla missing under 25 pounds".
    public static func budget(in question: String) -> Int? {
        guard let match = CollectionReading.groups(#"(?i)(?:under|below|less than|up to)\s+(?:£\s?(\d{1,5})|(\d{1,5})\s?(?:pounds|quid))"#,
                                                   question) else { return nil }
        return Int(match[0].isEmpty ? match[1] : match[0]).map { $0 * 100 }
    }
}

/// What a price check sends, to go through web search's shield: the item, its code and the
/// budget, and never who it is for.
public enum CollectionPriceQuery {
    public static func make(_ item: CollectionItem, in collection: ItemCollection, budgetPence: Int?) -> String {
        var name = item.name
        // The collection's name says what it is ("Lego Botanical orchid"); the owner's never goes.
        for word in collection.owner.split(separator: " ") where word.count > 1 {
            name = name.replacingOccurrences(of: #"(?i)\b"# + NSRegularExpression.escapedPattern(for: String(word)) + #"(?:'s)?\b"#,
                                             with: "", options: .regularExpression)
        }
        var parts = [collection.name, name.trimmingCharacters(in: .whitespaces)]
        if let code = item.code { parts.append(code.value) }
        if let budgetPence { parts.append("under " + CollectionWords.price(budgetPence)) }
        return parts.filter { !$0.isEmpty }.joined(separator: " ").replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
    }
}
