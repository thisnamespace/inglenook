import Foundation

// What a product's page says about itself, for its picture and the maker's number (asked for by Michael,
// 30 Dec 2026). Shops write this for search engines: the thing's name, codes and pictures as JSON-LD, and one
// picture for a link that is shared. Read here by plain code, with limits, and nothing in a page is ever run.

public struct ShopPage: Sendable, Hashable {
    /// What is read of a page. The rest of a longer one is never downloaded.
    public static let mostBytes = 2_000_000
    static let mostTags = 1_500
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
        /// What it asks for it, in pence, when it plainly says pounds and one price.
        var pence: Int?
        /// The page about it, when this one lists several.
        var page: URL?
    }

    public let address: URL
    let title: String
    let products: [Product]
    /// The pictures for the page as a whole, for a link that is shared.
    let pictures: [URL]
    /// The price for the page as a whole.
    let pence: Int?
    /// What its links and pictures say, for a page that lists many or writes nothing for search engines.
    let list: ShopRangePage

    /// - Parameter address: where the page was in the end, so a picture named without its site is on this one.
    public init(_ data: Data, at address: URL) {
        self.address = address
        let kept = data.prefix(Self.mostBytes)
        var said: [String: String] = [:], linked: [String] = [], products: [Product] = []
        var left = 4_000
        PageTags(kept).read(links: true) { tag in
            switch tag {
            case .title(let words):
                if said["title"] == nil { said["title"] = words }
            case .meta(let key, let content):
                if !content.isEmpty, said[key] == nil { said[key] = content }
            case .data(let bytes):
                guard bytes.count <= Self.mostData, let json = Self.json(bytes) else { return }
                Self.collect(json, on: address, depth: 0, left: &left, into: &products)
            case .link(let attributes):
                let rels = (attributes["rel"] ?? "").lowercased().split(separator: " ")
                if rels.contains("image_src") || attributes["itemprop"]?.lowercased() == "image", let place = attributes["href"] { linked.append(place) }
            }
        }
        title = ["og:title", "title", "twitter:title"].compactMap { said[$0] }.joined(separator: " ")
        var pictures: [URL] = []
        let named = ["og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src", "itemprop:image"].compactMap { said[$0] }
        for text in named + linked {
            if let url = ShopAddress.picture(text, on: address), !pictures.contains(url) { pictures.append(url) }
        }
        self.pictures = pictures
        self.products = products
        pence = [("product:price:amount", "product:price:currency"), ("og:price:amount", "og:price:currency"), ("itemprop:price", "itemprop:pricecurrency")]
            .compactMap { Self.pounds(said[$0.0], said[$0.1]) }.first
        list = ShopRangePage(kept, at: address)
    }

    /// A price only in pounds: one with no currency is taken only when it says "£" itself.
    private static func pounds(_ amount: String?, _ currency: String?) -> Int? {
        guard let amount, currency.map({ $0.trimmingCharacters(in: .whitespaces).uppercased() == "GBP" }) ?? amount.contains("£") else { return nil }
        return ShopPrice.pence(amount)
    }

    /// The data as JSON. Many shops leave a line break or a tab inside a name, or a comment round it all, which a
    /// strict reader refuses, so it is read again without them.
    private static func json(_ bytes: Data) -> Any? {
        if let json = try? JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed) { return json }
        var text = String(decoding: bytes, as: UTF8.self)
        for mark in ["<!--", "-->", "//<![CDATA[", "//]]>", "<![CDATA[", "]]>"] { text = text.replacingOccurrences(of: mark, with: " ") }
        text = String(String.UnicodeScalarView(text.unicodeScalars.map { $0.value < 0x20 ? " " : $0 }))
        // A comma after the last of a list.
        text = text.replacingOccurrences(of: #",\s*([}\]])"#, with: "$1", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ;"))
        return try? JSONSerialization.jsonObject(with: Data(text.utf8))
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
        // Where the page is on the site, which names shelves and not things.
        if kinds.contains(where: { $0.hasSuffix("breadcrumblist") }) { return }
        if kinds.contains(where: { $0.hasSuffix("product") || $0.hasSuffix("productgroup") }), let product = Self.product(object, on: page) {
            found.append(product)
        }
        // A place in a list with only a name and an address: the page about it.
        if kinds.contains(where: { $0.hasSuffix("listitem") }), object["item"] as? [String: Any] == nil, let listed = Self.product(object, on: page), listed.page != nil {
            found.append(listed)
        }
        for key in ["@graph", "itemListElement", "item", "mainEntity", "hasVariant", "itemOffered", "about"] {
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
        // A place in a list may give its address as the "item" itself.
        let place = (object["url"] as? String) ?? (object["item"] as? String) ?? (object["@id"] as? String)
        let own = place.flatMap { ShopAddress.product($0, on: page) }
        return Product(name: name, brand: String(brand.prefix(100)), number: words("mpn"), codes: Set(codes.map(NumberCheck.bare)), pictures: pictures,
                       pence: asked(object["offers"]), page: own)
    }

    /// The one price in what a page offers: an offer, a list of them, or the lowest and highest of several. Nil when
    /// they differ, or any is in another currency.
    private static func asked(_ offers: Any?) -> Int? {
        let all = offers as? [Any] ?? [offers].compactMap { $0 }
        guard !all.isEmpty, all.count <= 50 else { return nil }
        var found = Set<Int>()
        for case let offer as [String: Any] in all {
            func text(_ value: Any?) -> String? { (value as? String) ?? (value as? NSNumber)?.stringValue }
            let kind = text(offer["@type"])?.lowercased() ?? ""
            if kind.hasSuffix("aggregateoffer"), let low = text(offer["lowPrice"]) {
                if let high = text(offer["highPrice"]), pounds(high, "GBP") != pounds(low, "GBP") { return nil }
                guard let amount = pounds(low, text(offer["priceCurrency"])) else { return nil }
                found.insert(amount)
                continue
            }
            // Written in full, or a step further in as its specification.
            var amount = text(offer["price"]), currency = text(offer["priceCurrency"])
            if amount == nil {
                let given = (offer["priceSpecification"] as? [String: Any]) ?? (offer["priceSpecification"] as? [[String: Any]])?.first
                amount = text(given?["price"])
                currency = text(given?["priceCurrency"]) ?? currency
            }
            guard let read = pounds(amount, currency) else { return nil }
            found.insert(read)
        }
        return found.count == 1 ? found.first : nil
    }

    // MARK: Which thing it is about

    /// What the page gives for one thing in a collection.
    public struct Match: Sendable, Hashable {
        /// Best first: the thing's own, then the page's.
        public let pictures: [URL]
        /// The maker's number, only when the page gives it to a thing of exactly this name.
        public let number: ProductCode?
        /// What the page asks for it, in pence.
        public let pence: Int?

        init(pictures: [URL], number: ProductCode?, pence: Int? = nil) {
            self.pictures = pictures
            self.number = number
            self.pence = pence
        }
    }

    /// The thing on this page with this name or code, or nil when the page isn't clearly about it.
    /// - Parameters:
    ///   - range: the collection's name, whose words may stand beside a thing's own.
    ///   - alone: the search gave this page for this one thing. A page given for several is a list, so its own
    ///     picture is of none of them.
    public func match(_ name: String, code: ProductCode?, barcode: ProductCode? = nil, range: String = "", alone: Bool) -> Match? {
        let wanted = CollectionWords.core(name)
        guard !wanted.isEmpty else { return nil }
        let about = Set(RangeWords.list(range)), plain = Set(RangeWords.own(name, without: about))
        guard !plain.isEmpty else { return nil }
        // A short one, such as a sticker's "12", is on every page that sells a dozen.
        let codes = Set([code, barcode].compactMap { $0 }.map { NumberCheck.bare($0.value) }.filter { $0.count > 2 })
        func score(_ product: Product) -> Int {
            // A barcode is padded with a nought or not, as each shop likes it.
            if let barcode, product.codes.contains(where: { $0.drop { $0 == "0" } == barcode.value.drop { $0 == "0" } }) { return 4 }
            if !codes.isDisjoint(with: product.codes) || Self.holds(codes, product.name) { return 3 }
            // The maker's number is another one, so this is another thing with a name like it.
            if let code, let number = product.number, NumberCheck.differs(number, from: code.value) { return 0 }
            // Without the range's name and the maker's, which a shop writes before the thing's own.
            let own = RangeWords.own(product.name, without: about.union(RangeWords.list(product.brand)))
            return Set(own) == plain ? 2 : Self.names(plain, RangeWords.set(product.name)) ? 1 : 0
        }
        let scored = products.map { (product: $0, score: score($0)) }
        if let best = scored.map(\.score).max(), best > 0 {
            let top = scored.filter { $0.score == best }.map(\.product)
            // Two different things with these words in common are neither of them.
            if Set(top.map { CollectionWords.core($0.name) }).count == 1 {
                var found: [URL] = []
                // The page is about this one, though it may name others beside it.
                let whole = alone && (products.count == 1 || (top.contains(products[0]) && Self.names(plain, RangeWords.set(title))))
                for url in top.flatMap(\.pictures) + (whole ? pictures : []) + list.pictures(of: plain) where !found.contains(url) { found.append(url) }
                let asked = Set(top.compactMap(\.pence))
                return Match(pictures: found, number: self.number(of: top, wanted: wanted, range: range),
                             pence: asked.count == 1 ? asked.first : asked.isEmpty && whole ? pence : nil)
            }
            if !alone { return nil }
        }
        // The page gives this name another maker's number, so it is about another one of them.
        if let code, products.contains(where: { product in
            product.number.map { NumberCheck.differs($0, from: code.value) } == true && Self.names(plain, RangeWords.set(product.name))
        }) { return nil }
        guard alone, Self.names(plain, RangeWords.set(title)) || Self.holds(codes, title) || Self.holds(codes, address.path) else { return nil }
        // With nothing to share, the picture on the page that is said to be of it.
        return Match(pictures: pictures + list.pictures(of: plain).filter { !pictures.contains($0) }, number: nil, pence: pence)
    }

    /// The one thing the page is about, in its own words, for when that isn't clearly what was looked for. Nil for a
    /// list, or a page with no picture to know it by.
    public func about(seen: Date) -> RangeEntry? {
        guard Set(products.map(\.name)).count <= 1 else { return nil }
        let product = products.first
        // "Acorn Cart | Thimble Row": the part before the shop's own name.
        let written = product?.name ?? ShopRangePage.cleaned(title.components(separatedBy: CharacterSet(charactersIn: "|\u{2013}")).first ?? "")
        let shown = (product?.pictures ?? []) + pictures, asked = product?.pence ?? pence
        guard written.filter(\.isLetter).count > 2, written.count <= 100, !shown.isEmpty, asked != nil || product != nil else { return nil }
        let price = asked.map { ShopPrice(pence: $0, site: ShopAddress.site(of: address), seen: seen, page: address) }
        return RangeEntry(name: written, page: address, pictures: shown, list: address, price: price)
    }

    /// The other pages of the list this is, in order.
    public var more: [URL] { list.more }

    /// Everything the page lists, by its own data and by its links, each with what it says of itself. The same thing
    /// said both ways is there twice, for `RangeList` to put together.
    public func entries(seen: Date) -> [RangeEntry] {
        let site = ShopAddress.site(of: address)
        func price(_ pence: Int?, _ page: URL?) -> ShopPrice? { pence.map { ShopPrice(pence: $0, site: site, seen: seen, page: page ?? address) } }
        // One product alone is what the page is about, and not a list.
        let told: [RangeEntry] = products.count < 2 ? [] : products.map { product in
            RangeEntry(name: product.name, number: product.number.flatMap(ProductCode.init(printed:)).flatMap { $0.kind == .makersNumber ? $0 : nil },
                       codes: product.codes, page: product.page, pictures: product.pictures, list: address, price: price(product.pence, product.page),
                       isSold: product.pence != nil || !product.pictures.isEmpty)
        }
        return told + list.cards.map { card in
            RangeEntry(name: card.name, codes: card.codes, page: card.page, pictures: card.pictures, list: address, price: price(card.pence, card.page), isSold: card.pence != nil)
        }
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

    let bytes: [UInt8]

    init(_ data: Data) { bytes = [UInt8](data) }

    func read(links: Bool = false, _ found: (Tag) -> Void) {
        let names = links ? ["meta", "script", "title", "style", "link"] : ["meta", "script", "title", "style"]
        let firsts = Set(names.compactMap(\.utf8.first))
        var at = 0, tags = 0, scripts = 0, broken = 0, hasTitle = false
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
            guard tags <= ShopPage.mostTags else { return }
            // One with no end near, such as a picture written into the page itself: on to the next.
            guard let close = tagEnd(from: at) else {
                broken += 1
                if broken > Self.mostBroken { return }
                continue
            }
            let attributes = Self.attributes(bytes[(at + name.count)..<close])
            at = close + 1
            switch name {
            case "meta":
                if let key = attributes["property"] ?? attributes["name"], let content = attributes["content"] { found(.meta(key.lowercased(), content)) }
                if let key = attributes["itemprop"], let content = attributes["content"] { found(.meta("itemprop:" + key.lowercased(), content)) }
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

    func isEnd(_ index: Int) -> Bool { index >= bytes.count || !Self.isLetter(bytes[index]) }

    private static func isLetter(_ byte: UInt8) -> Bool { (0x61...0x7A).contains(byte | 0x20) }

    /// Whether these lowercase words are here, in any case.
    func starts(_ words: String, at index: Int) -> Bool {
        let wanted = Array(words.utf8)
        guard index + wanted.count <= bytes.count else { return false }
        return wanted.indices.allSatisfy { Self.lower(bytes[index + $0]) == wanted[$0] }
    }

    private static func lower(_ byte: UInt8) -> UInt8 { (0x41...0x5A).contains(byte) ? byte + 32 : byte }

    func find(_ words: String, from start: Int) -> Int? {
        var at = start
        let first = Array(words.utf8)[0]
        while at < bytes.count, let next = bytes[at...].firstIndex(of: first) {
            if starts(words, at: next) { return next }
            at = next + 1
        }
        return nil
    }

    /// The ">" that ends the tag, not one inside a value. Nil when there is none near.
    func tagEnd(from start: Int) -> Int? {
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
