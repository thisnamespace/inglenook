import Foundation

// A page that lists many things, such as a maker's own range: one page can fill in a picture, a price and an
// address for a dozen at once (Michael, 30 Dec 2026). Few of these write their things down for search engines, so
// the page's own links are read: what one leads to, the words in it, the picture in it and the price just after
// it. A picture is taken for a thing only when it is in that thing's own link, or says the thing's name itself,
// and never because it stands near. Plain code, with limits, and nothing in a page is ever run.

public struct ShopRangePage: Sendable, Hashable {
    static let mostTags = 60_000
    static let mostCards = 600

    /// One thing on the list.
    struct Card: Sendable, Hashable {
        var name: String
        var page: URL
        var pictures: [URL]
        /// Numbers in its address and name, which may be a shop's own.
        var codes: Set<String>
        var pence: Int?
    }

    struct Picture: Sendable, Hashable {
        let words: Set<String>
        let url: URL
    }

    let cards: [Card]
    /// Every picture on the page that says what it is of.
    let named: [Picture]
    /// The list's other pages, in order.
    public let more: [URL]

    /// Pictures said to be of this one thing, and of nothing more.
    func pictures(of name: Set<String>) -> [URL] {
        guard name.contains(where: { !RangeWords.weak.contains($0) }) else { return [] }
        // One word, such as "Tunnel", has to be nearly all that is said.
        let most = name.count == 1 ? 3 : name.count + 4
        var found: [URL] = []
        for picture in named where name.isSubset(of: picture.words) && picture.words.count <= most && !found.contains(picture.url) {
            found.append(picture.url)
            if found.count == 3 { break }
        }
        return found
    }

    // MARK: Reading it

    /// A link as it is read, before it is known to be a thing.
    private struct Link {
        let page: URL
        var titles: [String] = []
        var words = ""
        var after = ""
        var alts: [String] = []
        var pictures: [URL] = []
    }

    init(_ data: Data, at address: URL) {
        let page = PageTags(data)
        var links: [URL: Link] = [:], order: [URL] = [], named: [Picture] = [], more: [Int: URL] = [:]
        /// The link last opened, whose price may still be to come.
        var open: URL?
        var inside = false
        page.walk { piece in
            switch piece {
            case .text(let words):
                guard let open else { return }
                if inside {
                    if links[open]?.words.count ?? 0 < 400 { links[open]?.words += " " + words }
                } else if links[open]?.after.count ?? 0 < 400 {
                    links[open]?.after += " " + words
                }
            case .closed("a"):
                inside = false
            case .closed:
                break
            case .opened("a", let attributes):
                inside = false
                // One to a place in a page, such as its reviews, says nothing more of the thing.
                guard let href = attributes["href"], !href.contains("#"), let url = ShopAddress.product(href, on: address) else { return }
                if let number = Self.pageNumber(url, of: address) {
                    more[number] = more[number] ?? url
                    return
                }
                guard !Self.isAButton(url), url.path != address.path, url.path.count > 1 else { return }
                if links[url] == nil {
                    guard order.count < Self.mostCards * 3 else { return }
                    links[url] = Link(page: url)
                    order.append(url)
                }
                open = url
                inside = true
                for key in ["title", "aria-label"] { if let words = attributes[key], !words.isEmpty { links[url]?.titles.append(words) } }
            case .opened("link", let attributes):
                if attributes["rel"]?.lowercased() == "next", let href = attributes["href"], let url = ShopAddress.product(href, on: address),
                   let number = Self.pageNumber(url, of: address) { more[number] = more[number] ?? url }
            case .opened(let name, let attributes):
                guard name == "img" || name == "source", let url = Self.picture(attributes, on: address) else { return }
                let alt = attributes["alt"] ?? ""
                if !alt.isEmpty { named.append(Picture(words: RangeWords.set(alt), url: url)) }
                guard inside, let open else { return }
                if !alt.isEmpty { links[open]?.alts.append(alt) }
                if links[open]?.pictures.count ?? 0 < 4, links[open]?.pictures.contains(url) == false { links[open]?.pictures.append(url) }
            }
        }
        cards = Array(order.compactMap { links[$0].flatMap(Self.card) }.prefix(Self.mostCards))
        self.named = named
        self.more = more.sorted { $0.key < $1.key }.map(\.value)
    }

    /// A thing, when a link has a name and either a picture or a price. The site's own menus have neither.
    private static func card(_ link: Link) -> Card? {
        let pence = ShopPrice.pence(onCard: link.words) ?? ShopPrice.pence(onCard: link.after)
        guard pence != nil || !link.pictures.isEmpty else { return nil }
        let words = cleaned(link.words), others = (link.titles + link.alts).map(cleaned).filter { !$0.isEmpty }
        // The words it is called by twice over are its name. Failing that its own words, unless they run on.
        let agreed = others.first { !words.isEmpty && ProfileText.folded(words).contains(ProfileText.folded($0)) }
        let name = agreed ?? (words.isEmpty || words.count > 100 ? others.first : words) ?? ""
        guard name.filter(\.isLetter).count > 2, name.count <= CollectionItem.maxNameLength else { return nil }
        return Card(name: name, page: link.page, pictures: link.pictures, codes: codes(in: name + " " + link.page.lastPathComponent), pence: pence)
    }

    /// The words of a link without its price, its stars and what a shop writes over a picture.
    static func cleaned(_ text: String) -> String {
        var text = NumberCheck.withoutPrices(PageTags.unescaped(text))
        text = text.replacingOccurrences(of: #"\(\s*\d+\s*\)"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?i)\b(?:quick view|add to (?:basket|bag|cart|trolley|wish ?list)|in stock|out of stock|sold out|view (?:product|details|more)|more info|shop now|buy now|best ?seller|sale price|special price|regular price|was|now|save|only)\b:?"#,
                                         with: " ", options: .regularExpression)
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -\u{2013}|,:;."))
        // "New" over the picture, and a name written twice, once for a small screen.
        if text.hasPrefix("New "), text.count > 12 { text = String(text.dropFirst(4)) }
        let words = text.split(separator: " ")
        if words.count > 1, words.count.isMultiple(of: 2), words.prefix(words.count / 2).elementsEqual(words.suffix(words.count / 2)) {
            text = words.prefix(words.count / 2).joined(separator: " ")
        }
        return text
    }

    /// "5127" in "sheep-family-5127": three figures or more, for telling two of a name apart.
    static func codes(in text: String) -> Set<String> {
        let pieces = text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return Set(pieces.filter { $0.count > 2 && $0.contains(where: \.isNumber) })
    }

    /// A link that does something and shows no thing.
    private static func isAButton(_ url: URL) -> Bool {
        // Whole folders, since a thing may be called a cart or a bag: "/thimble-row-acorn-cart-4101/".
        let folders = url.path.lowercased().split(separator: "/").map(String.init)
        let buttons: Set<String> = ["cart", "basket", "bag", "wishlist", "compare", "login", "signin", "sign-in", "account", "checkout", "review", "reviews"]
        return folders.contains { buttons.contains($0) || $0.hasPrefix("add-to-") }
    }

    /// 2 for "?p=2" on the page being read: another page of the same list.
    static func pageNumber(_ url: URL, of address: URL) -> Int? {
        func trimmed(_ path: String) -> String { path.hasSuffix("/") ? String(path.dropLast()) : path }
        guard trimmed(url.path) == trimmed(address.path), let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems, items.count <= 4 else { return nil }
        let keys: Set<String> = ["p", "pg", "page", "pagenumber", "pageno"]
        guard let number = items.first(where: { keys.contains($0.name.lowercased()) })?.value.flatMap({ Int($0) }), (2...200).contains(number) else { return nil }
        return number
    }

    // MARK: The picture a tag names

    /// The largest a tag gives up to what is kept, from wherever a shop puts it until the page is scrolled.
    static func picture(_ attributes: [String: String], on page: URL) -> URL? {
        for key in ["data-srcset", "data-lazy-srcset", "srcset"] {
            if let set = attributes[key], let best = largest(in: set), let url = shown(best, on: page) { return url }
        }
        for key in ["data-src", "data-original", "data-lazy-src", "data-lazy", "data-image", "src"] {
            if let text = attributes[key], let url = shown(text, on: page) { return url }
        }
        return nil
    }

    /// Nothing for a blank kept in its place until the picture comes, or a shop's own marks.
    private static func shown(_ text: String, on page: URL) -> URL? {
        let text = text.replacingOccurrences(of: "{width}", with: "600").replacingOccurrences(of: "%7Bwidth%7D", with: "600")
        guard !text.lowercased().hasPrefix("data:"), let url = ShopAddress.picture(text, on: page) else { return nil }
        let file = url.lastPathComponent.lowercased()
        return ["placeholder", "loading", "blank.", "spacer", "pixel.", "1x1", "transparent", "logo", "sprite"].contains(where: file.contains) ? nil : url
    }

    /// "a.jpg 300w, b.jpg 900w" gives b: the widest of no more than 1,200, or the narrowest over it.
    static func largest(in set: String) -> String? {
        let choices = set.replacingOccurrences(of: #",\s+"#, with: "\n", options: .regularExpression).split(whereSeparator: \.isNewline).compactMap { part -> (text: String, wide: Double)? in
            let words = part.split(whereSeparator: \.isWhitespace).map(String.init)
            guard let text = words.first else { return nil }
            let size = words.count > 1 ? Double(words[1].dropLast()) ?? 1 : 1
            // "2x" is of an ordinary one.
            return (text, words.count > 1 && words[1].hasSuffix("w") ? size : size * 400)
        }
        let fits = choices.filter { $0.wide <= 1_200 }
        return (fits.max { $0.wide < $1.wide } ?? choices.min { $0.wide < $1.wide })?.text
    }
}

extension PageTags {
    enum Piece {
        case opened(String, [String: String])
        case closed(String)
        case text(String)
    }

    /// Tags with no end near them before a page is given up on, each of which takes a look at ten thousand letters.
    static let mostBroken = 100

    /// Every tag a list is made of, with the words between them. Scripts, styles and comments are stepped over.
    func walk(_ found: (Piece) -> Void) {
        let names = ["a", "img", "source", "link"], skipped = ["script", "style", "svg", "select"]
        var at = 0, tags = 0, broken = 0
        while at < bytes.count {
            guard let open = bytes[at...].firstIndex(of: 0x3C) else { return }
            // A run of words longer than any name isn't one.
            if open > at, open - at < 2_000 {
                let words = String(decoding: bytes[at..<open], as: UTF8.self)
                if words.contains(where: { !$0.isWhitespace }) { found(.text(Self.unescaped(words))) }
            }
            at = open + 1
            tags += 1
            guard tags <= ShopRangePage.mostTags else { return }
            if starts("!--", at: at) {
                guard let end = find("-->", from: at) else { return }
                at = end + 3
                continue
            }
            if let name = skipped.first(where: { starts($0, at: at) && isEnd(at + $0.count) }) {
                guard let end = find("</" + name, from: at) else { return }
                at = end + 2
                continue
            }
            let closes = at < bytes.count && bytes[at] == 0x2F
            let start = closes ? at + 1 : at
            guard let close = tagEnd(from: start) else {
                broken += 1
                if broken > Self.mostBroken { return }
                continue
            }
            if let name = names.first(where: { starts($0, at: start) && isEnd(start + $0.count) }) {
                found(closes ? .closed(name) : .opened(name, Self.attributes(bytes[(start + name.count)..<close])))
            }
            at = close + 1
        }
    }
}
