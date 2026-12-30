import Foundation

// What a product's page says about itself, for its picture and the maker's number (asked for by Michael,
// 30 Dec 2026). Shops write this for search engines: the thing's name, codes and pictures as JSON-LD, and one
// picture for a link that is shared. Read here by plain code, with limits, and nothing in a page is ever run.

public struct ShopPage: Sendable, Hashable {
    /// What is read of a page. The rest of a longer one is never downloaded.
    public static let mostBytes = 2_000_000
    static let mostTags = 600
    static let mostScripts = 40
    static let mostData = 600_000

    /// One thing the page says it sells.
    struct Product: Sendable, Hashable {
        var name: String
        var brand: String
        /// The maker's own number, as the page gives it. A shop's number is only among `codes`.
        var number: String?
        /// Every code it gives: the maker's, the shop's and the barcode.
        var codes: Set<String>
        var pictures: [URL]
    }

    public let address: URL
    let title: String
    let products: [Product]
    /// The pictures for the page as a whole, for a link that is shared.
    let pictures: [URL]

    /// - Parameter address: where the page was in the end, so a picture named without its site is on this one.
    public init(_ data: Data, at address: URL) {
        self.address = address
        var titles: [String: String] = [:], shared: [String: String] = [:], products: [Product] = []
        var left = 4_000
        PageTags(data.prefix(Self.mostBytes)).read { tag in
            switch tag {
            case .title(let words):
                if titles["title"] == nil { titles["title"] = words }
            case .meta(let key, let content):
                if ["og:title", "twitter:title"].contains(key) { titles[key] = titles[key] ?? content }
                if ["og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src"].contains(key) {
                    shared[key] = shared[key] ?? content
                }
            case .data(let bytes):
                guard bytes.count <= Self.mostData, let json = try? JSONSerialization.jsonObject(with: bytes) else { return }
                Self.collect(json, on: address, depth: 0, left: &left, into: &products)
            case .link: break
            }
        }
        title = ["og:title", "title", "twitter:title"].compactMap { titles[$0] }.joined(separator: " ")
        var pictures: [URL] = []
        for key in ["og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src"] {
            if let url = shared[key].flatMap({ ShopAddress.picture($0, on: address) }), !pictures.contains(url) { pictures.append(url) }
        }
        self.pictures = pictures
        self.products = products
    }

    // MARK: The data for search engines

    private static func collect(_ json: Any, on page: URL, depth: Int, left: inout Int, into found: inout [Product]) {
        guard depth < 10, left > 0 else { return }
        left -= 1
        if let list = json as? [Any] {
            for each in list { collect(each, on: page, depth: depth + 1, left: &left, into: &found) }
            return
        }
        guard let object = json as? [String: Any] else { return }
        let kinds = (object["@type"] as? [String] ?? [object["@type"] as? String].compactMap { $0 }).map { $0.lowercased() }
        if kinds.contains(where: { $0.hasSuffix("product") || $0.hasSuffix("productgroup") }), let product = Self.product(object, on: page) {
            found.append(product)
        }
        for key in ["@graph", "itemListElement", "item", "mainEntity", "hasVariant"] {
            if let inner = object[key] { collect(inner, on: page, depth: depth + 1, left: &left, into: &found) }
        }
    }

    private static func product(_ object: [String: Any], on page: URL) -> Product? {
        func words(_ key: String) -> String? {
            let value = (object[key] as? String) ?? (object[key] as? NSNumber)?.stringValue
            let line = ProfileText.oneLine(PageTags.unescaped(value ?? ""))
            return line.isEmpty ? nil : String(line.prefix(200))
        }
        guard let name = words("name") else { return nil }
        let brand = (object["brand"] as? String) ?? ((object["brand"] as? [String: Any])?["name"] as? String) ?? ""
        var pictures: [URL] = []
        for each in object["image"] as? [Any] ?? [object["image"]].compactMap({ $0 }) {
            let named = each as? [String: Any]
            guard let text = (each as? String) ?? (named?["contentUrl"] as? String) ?? (named?["url"] as? String),
                  let url = ShopAddress.picture(PageTags.unescaped(text), on: page), !pictures.contains(url) else { continue }
            pictures.append(url)
            if pictures.count == 6 { break }
        }
        let codes = ["mpn", "sku", "gtin", "gtin8", "gtin12", "gtin13", "gtin14", "productID", "model"].compactMap(words)
        return Product(name: name, brand: String(brand.prefix(100)), number: words("mpn"), codes: Set(codes.map(NumberCheck.bare)), pictures: pictures)
    }

    // MARK: Which thing it is about

    /// What the page gives for one thing in a collection.
    public struct Match: Sendable, Hashable {
        /// Best first: the thing's own, then the page's.
        public let pictures: [URL]
        /// The maker's number, only when the page gives it to a thing of exactly this name.
        public let number: ProductCode?
    }

    /// The thing on this page with this name or code, or nil when the page isn't clearly about it.
    /// - Parameters:
    ///   - range: the collection's name, whose words may stand beside a thing's own.
    ///   - alone: the search gave this page for this one thing. A page given for several is a list, so its own
    ///     picture is of none of them.
    public func match(_ name: String, code: ProductCode?, barcode: ProductCode? = nil, range: String = "", alone: Bool) -> Match? {
        let wanted = CollectionWords.core(name)
        guard !wanted.isEmpty else { return nil }
        // A short one, such as a sticker's "12", is on every page that sells a dozen.
        let codes = Set([code, barcode].compactMap { $0 }.map { NumberCheck.bare($0.value) }.filter { $0.count > 2 })
        func score(_ product: Product) -> Int {
            // A barcode is padded with a nought or not, as each shop likes it.
            if let barcode, product.codes.contains(where: { $0.drop { $0 == "0" } == barcode.value.drop { $0 == "0" } }) { return 4 }
            if !codes.isDisjoint(with: product.codes) || Self.holds(codes, product.name) { return 3 }
            // The maker's number is another one, so this is another thing with a name like it.
            if let code, let number = product.number, NumberCheck.bare(number) != NumberCheck.bare(code.value) { return 0 }
            let words = CollectionWords.core(product.name)
            return words == wanted ? 2 : Self.names(wanted, words) ? 1 : 0
        }
        let scored = products.map { (product: $0, score: score($0)) }
        if let best = scored.map(\.score).max(), best > 0 {
            let top = scored.filter { $0.score == best }.map(\.product)
            // Two different things with these words in common are neither of them.
            if Set(top.map { CollectionWords.core($0.name) }).count == 1 {
                var found: [URL] = []
                for url in top.flatMap(\.pictures) + (alone && products.count == 1 ? pictures : []) where !found.contains(url) { found.append(url) }
                return Match(pictures: found, number: self.number(of: top, wanted: wanted, range: range))
            }
            if !alone { return nil }
        }
        // The page gives this name another maker's number, so it is about another one of them.
        if let code, products.contains(where: { product in
            product.number.map { NumberCheck.bare($0) != NumberCheck.bare(code.value) } == true && Self.names(wanted, CollectionWords.core(product.name))
        }) { return nil }
        guard alone, Self.names(wanted, CollectionWords.core(title)) || Self.holds(codes, title) || Self.holds(codes, address.path) else { return nil }
        return Match(pictures: pictures, number: nil)
    }

    /// The one number the page gives, beside this name and no other: the page's own words for the thing may add
    /// the range, the maker and the number itself, and nothing else.
    private func number(of products: [Product], wanted: Set<String>, range: String) -> ProductCode? {
        let numbers = Set(products.compactMap(\.number).map(NumberCheck.bare))
        guard numbers.count == 1, let product = products.first(where: { $0.number != nil }), let written = product.number,
              let number = ProductCode(printed: written), number.kind == .makersNumber else { return nil }
        let words = CollectionWords.core(product.name)
        let spare = words.subtracting(wanted).subtracting(CollectionWords.core(range)).subtracting(CollectionWords.core(product.brand))
            .subtracting(CollectionWords.core(written)).subtracting(["by", "from", "with", "in", "for", "uk"])
        return wanted.isSubset(of: words) && spare.isEmpty ? number : nil
    }

    /// Every word of the name is there. One word alone, such as "Tunnel", has to be most of what is said.
    private static func names(_ wanted: Set<String>, _ words: Set<String>) -> Bool {
        wanted.isSubset(of: words) && (wanted.count > 1 || words.count <= 6)
    }

    /// One of these codes stands by itself in the words, or in an address: "4531" and "FS-53" in
    /// "/shop/fs-53-acorn-cart".
    private static func holds(_ codes: Set<String>, _ words: String) -> Bool {
        let words = NumberCheck.withoutPrices(words)
        let pieces = words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let pairs = zip(pieces, pieces.dropFirst()).map { $0 + $1 }
        return !codes.isDisjoint(with: pieces + pairs) || !codes.isDisjoint(with: NumberCheck.tokens(words).map(NumberCheck.bare))
    }
}

/// The few tags read from a page: its title, its meta tags, its data for search engines and, when asked for, its links
/// to icons (`LogoHunt`). Everything else, scripts included, is stepped over.
struct PageTags {
    enum Tag {
        case title(String)
        case meta(String, String)
        case data(Data)
        /// A link tag's attributes.
        case link([String: String])
    }

    private let bytes: [UInt8]

    init(_ data: Data) { bytes = [UInt8](data) }

    func read(links: Bool = false, _ found: (Tag) -> Void) {
        let names = links ? ["meta", "script", "title", "style", "link"] : ["meta", "script", "title", "style"]
        let firsts = Set(names.compactMap(\.utf8.first))
        var at = 0, tags = 0, scripts = 0, hasTitle = false
        while at < bytes.count, let open = bytes[at...].firstIndex(of: 0x3C) {
            at = open + 1
            if starts("!--", at: at) {
                guard let end = find("-->", from: at) else { return }
                at = end + 3
                continue
            }
            // Nearly every tag is none of these, and this is the quick way to say so.
            guard at < bytes.count, firsts.contains(Self.lower(bytes[at])),
                  let name = names.first(where: { starts($0, at: at) && isEnd(at + $0.count) }) else { continue }
            tags += 1
            guard tags <= ShopPage.mostTags, let close = tagEnd(from: at) else { return }
            let attributes = Self.attributes(bytes[(at + name.count)..<close])
            at = close + 1
            switch name {
            case "meta":
                if let key = attributes["property"] ?? attributes["name"], let content = attributes["content"] { found(.meta(key.lowercased(), content)) }
            case "link":
                found(.link(attributes))
            case "script":
                guard let end = find("</script", from: at) else { return }
                if attributes["type"]?.lowercased().contains("ld+json") == true, scripts < ShopPage.mostScripts {
                    scripts += 1
                    found(.data(Data(bytes[at..<end])))
                }
                at = end
            case "title":
                guard let end = find("</title", from: at) else { return }
                if !hasTitle { found(.title(Self.unescaped(String(decoding: bytes[at..<min(end, at + 500)], as: UTF8.self)))) }
                hasTitle = true
                at = end
            default:
                guard let end = find("</style", from: at) else { return }
                at = end
            }
        }
    }

    private func isEnd(_ index: Int) -> Bool { index >= bytes.count || !Self.isLetter(bytes[index]) }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }

    /// Whether these lowercase words are here, in any case.
    private func starts(_ words: String, at index: Int) -> Bool {
        let wanted = Array(words.utf8)
        guard index + wanted.count <= bytes.count else { return false }
        return wanted.indices.allSatisfy { Self.lower(bytes[index + $0]) == wanted[$0] }
    }

    private static func lower(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte + 32 : byte }

    private func find(_ words: String, from start: Int) -> Int? {
        var at = start
        let first = Array(words.utf8)[0]
        while at < bytes.count, let next = bytes[at...].firstIndex(of: first) {
            if starts(words, at: next) { return next }
            at = next + 1
        }
        return nil
    }

    /// The ">" that ends the tag, not one inside a value. Nil when there is none near.
    private func tagEnd(from start: Int) -> Int? {
        var quote: UInt8?
        for index in start..<min(bytes.count, start + 10_000) {
            let byte = bytes[index]
            if let open = quote {
                if byte == open { quote = nil }
            } else if byte == 0x22 || byte == 0x27 {
                quote = byte
            } else if byte == 0x3E {
                return index
            }
        }
        return nil
    }

    static func attributes(_ bytes: ArraySlice<UInt8>) -> [String: String] {
        func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }
        var found: [String: String] = [:]
        var at = bytes.startIndex
        while at < bytes.endIndex {
            guard !isSpace(bytes[at]), bytes[at] != 0x2F, bytes[at] != 0x3D else { at += 1; continue }
            let start = at
            while at < bytes.endIndex, !isSpace(bytes[at]), bytes[at] != 0x3D { at += 1 }
            let name = String(decoding: bytes[start..<at], as: UTF8.self).lowercased()
            while at < bytes.endIndex, isSpace(bytes[at]) { at += 1 }
            guard at < bytes.endIndex, bytes[at] == 0x3D else { continue }
            at += 1
            while at < bytes.endIndex, isSpace(bytes[at]) { at += 1 }
            guard at < bytes.endIndex else { break }
            let quote = bytes[at] == 0x22 || bytes[at] == 0x27 ? bytes[at] : nil
            if quote != nil { at += 1 }
            let from = at
            while at < bytes.endIndex, quote.map({ bytes[at] != $0 }) ?? !isSpace(bytes[at]) { at += 1 }
            if found[name] == nil { found[name] = unescaped(String(decoding: bytes[from..<at], as: UTF8.self)) }
            if quote != nil { at += 1 }
        }
        return found
    }

    /// "&amp;" as "&" and the like: only the few that turn up in a name or an address.
    static func unescaped(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let known = ["amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": " ", "eacute": "é", "pound": "£", "ndash": "–", "rsquo": "’"]
        var pieces = text.split(separator: "&", omittingEmptySubsequences: false).map(String.init)
        for index in pieces.indices.dropFirst() {
            let piece = pieces[index]
            guard let end = piece.prefix(12).firstIndex(of: ";") else { pieces[index] = "&" + piece; continue }
            let name = String(piece[..<end]), rest = String(piece[piece.index(after: end)...])
            let number = name.hasPrefix("#x") || name.hasPrefix("#X") ? UInt32(name.dropFirst(2), radix: 16)
                : name.hasPrefix("#") ? UInt32(name.dropFirst()) : nil
            if let word = known[name] {
                pieces[index] = word + rest
            } else if let number, number >= 0x20, let scalar = Unicode.Scalar(number) {
                pieces[index] = String(Character(scalar)) + rest
            } else {
                pieces[index] = "&" + piece
            }
        }
        return pieces.joined()
    }
}
