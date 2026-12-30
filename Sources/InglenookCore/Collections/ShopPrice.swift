import Foundation

// The last price a shop's page gave for a thing in a collection (Michael, 30 Dec 2026: "storing last price seen
// would be useful"). Read by plain code from what the page writes for search engines, in pounds only, never from
// an AI's words, and never looked up by itself: only by Find pictures, Fix or Check prices. It is what a shop
// asked, not what was paid. In the vault with the thing, and deleted with it (rule 6).

public struct ShopPrice: Codable, Sendable, Hashable {
    public static let mostKept = 5
    /// From here on a price is said to be old.
    public static let oldAfterDays = 30

    public let pence: Int
    /// "thimblerow.example".
    public let site: String
    /// The day it was last seen at that price.
    public let seen: Date
    /// The page it was on, so Check prices can go back to it with no search.
    public let page: String?

    public init(pence: Int, site: String, seen: Date, page: URL? = nil) {
        self.pence = pence
        self.site = site
        self.seen = seen
        self.page = page?.absoluteString
    }

    /// The page, when it is still an address that may be asked for.
    public var address: URL? { page.flatMap(ShopAddress.safe) }

    /// "£24.99".
    public var amount: String { CollectionWords.price(pence) }

    /// "£24.99 at thimblerow.example, seen 30 Dec".
    public func words(now: Date = Date(), calendar: Calendar = .current) -> String {
        "\(amount) at \(site), seen \(Self.day(seen, now: now, calendar: calendar))"
    }

    public func isOld(now: Date = Date(), calendar: Calendar = .current) -> Bool {
        (calendar.dateComponents([.day], from: seen, to: now).day ?? 0) > Self.oldAfterDays
    }

    static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// "30 Dec", or "30 Dec 2025" in another year.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = String(months[min(max((parts.month ?? 1) - 1, 0), 11)].prefix(3)), day = "\(parts.day ?? 1) \(month)"
        return parts.year == calendar.component(.year, from: now) ? day : "\(day) \(parts.year ?? 0)"
    }

    /// "October", or "October 2025" in another year.
    static func month(_ date: Date, now: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month], from: date), month = months[min(max((parts.month ?? 1) - 1, 0), 11)]
        return parts.year == calendar.component(.year, from: now) ? month : "\(month) \(parts.year ?? 0)"
    }

    // MARK: Reading one

    /// "26.99", "£1,299.00", "26": pounds, and nothing with words round it, a range or a comma for its pence.
    static func pence(_ text: String) -> Int? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "£", with: "").trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^(?:\d{1,3}(?:,\d{3})+|\d{1,6})(?:\.\d{1,4})?$"#, options: .regularExpression) != nil,
              let pounds = Double(text.replacingOccurrences(of: ",", with: "")), pounds > 0, pounds < 100_000 else { return nil }
        return Int((pounds * 100).rounded())
    }

    /// The price now, in the words of a card on a shop's list: "£26.99", "Now £49.99 Was £79.99 Save £30".
    /// Nil when it says two and not which is which, or "from".
    static func pence(onCard text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"£\s?(\d{1,3}(?:,\d{3})+|\d{1,6})(?:\.(\d{2}))?(?!\d)"#) else { return nil }
        var now: [Int] = [], plain: [Int] = [], from = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let whole = Range(match.range, in: text), let amount = pence(String(text[whole])) else { continue }
            let before = text[from..<whole.lowerBound].lowercased().split { !$0.isLetter }.suffix(4).map(String.init)
            from = whole.upperBound
            // "Was", "RRP" and "Save" are what it isn't, "3 for" is of three, and "from" is no one price.
            if !Set(before).isDisjoint(with: ["was", "rrp", "save", "saving", "regular", "old", "from", "for", "off", "over", "spend", "deposit", "delivery"]),
               Set(before.suffix(2)).isDisjoint(with: ["now", "special", "sale"]) {
                if before.contains("from") { return nil }
                continue
            }
            if Set(before).isDisjoint(with: ["now", "special", "sale", "current"]) { plain.append(amount) } else { now.append(amount) }
        }
        let shown = Set(now.isEmpty ? plain : now)
        return shown.count == 1 ? shown.first : nil
    }
}

extension CollectionItem {
    /// The price a shop asked when one was last seen.
    public var lastPrice: ShopPrice? { prices?.first }

    /// What it costs, as far as is known: the last price seen, or the catalogue's.
    public var knownPence: Int? { lastPrice?.pence ?? pricePence }

    /// Takes in a price a page gave. The same one again only moves its date on, so an earlier price stays to compare with.
    public mutating func saw(_ price: ShopPrice) {
        var kept = prices ?? []
        // Anything seen since is newer than this.
        guard kept.first.map({ $0.seen <= price.seen }) ?? true else { return }
        if let last = kept.first, last.site == price.site, last.pence == price.pence { kept.removeFirst() }
        kept.insert(price, at: 0)
        prices = Array(kept.prefix(ShopPrice.mostKept))
    }

    /// The price before, at the same shop: another shop's says nothing about a drop.
    public var priceBefore: ShopPrice? {
        guard let last = lastPrice else { return nil }
        return prices?.dropFirst().first { $0.site == last.site && $0.pence != last.pence }
    }

    /// "£24.99 at thimblerow.example, seen 30 Dec", then what it was, and that it is old.
    public func priceWords(now: Date = Date(), calendar: Calendar = .current) -> [String] {
        guard let last = lastPrice else { return [] }
        var words = [last.words(now: now, calendar: calendar)]
        if let before = priceBefore {
            words.append("It was \(before.amount) in \(ShopPrice.month(before.seen, now: now, calendar: calendar)).")
        }
        if last.isOld(now: now, calendar: calendar) { words.append("That was a while ago, so check it before you buy.") }
        return words
    }

    /// The same in a line for a tile or a row: "£24.99, seen 30 Dec", "£24.99, was £29.99". The catalogue's has no day.
    public func shortPrice(now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let last = lastPrice else { return pricePence.map(CollectionWords.price) }
        if let before = priceBefore, before.pence > last.pence, !last.isOld(now: now, calendar: calendar) { return "\(last.amount), was \(before.amount)" }
        return "\(last.amount), seen \(ShopPrice.day(last.seen, now: now, calendar: calendar))"
    }
}
