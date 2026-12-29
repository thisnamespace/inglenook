import Foundation

// A catalogue's columns. A PDF's words come a row at a time, so three captions side by side are one line,
// "4531 Goods wagon 4532 Signal box 4535 Footbridge", and a row of names is followed by a row of codes.
// Where the letters are says which belong together.

extension Catalogue {
    /// The same words, with a new line in place of the space where one caption ends and the next starts on the
    /// same row. No letter moves, so a place in these words is the same place in the page's own.
    /// - Parameter box: where a letter is, by its place in the words as PDFKit counts them.
    public static func apart(_ text: String, box: (Int) -> PageBox?) -> String {
        let all = NSMutableString(string: text)
        for line in lines(of: text) {
            // Only where the row has several codes of one shape, so "4531  Goods wagon  120 pieces" stays whole.
            guard let shape = shapes(in: line.text).filter({ $0.value > 1 }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key else { continue }
            let parts = segments(line, box: box)
            guard parts.count > 1 else { continue }
            let codeFirst = shapes(in: parts[0].text)[shape] != nil
            var hasCode = codeFirst
            for (previous, part) in zip(parts, parts.dropFirst()) {
                let isCode = shapes(in: part.text)[shape] != nil
                // The next caption starts at its code, or at its name where the names come first.
                let isNext = isCode || (!codeFirst && part.text.contains(where: \.isLetter) && !part.text.contains("£"))
                if hasCode, isNext {
                    let space = previous.start + (previous.text as NSString).length
                    if space < part.start { all.replaceCharacters(in: NSRange(location: space, length: 1), with: "\n") }
                    hasCode = isCode
                } else if isCode {
                    hasCode = true
                }
            }
        }
        return all as String
    }

    /// A page's words in the parts they are printed in, each with its place.
    public static func parts(of text: String, box: (Int) -> PageBox?) -> [PlacedLine] {
        lines(of: text).flatMap { segments($0, box: box) }.compactMap { part in part.box.map { PlacedLine(part.text, box: $0) } }
    }

    /// The checklist in a page's placed words, where a code is on a line of its own under or over its name. The
    /// name is the nearest line in the same column, on whichever side more of the codes have one.
    public static func entries(placed pages: [[PlacedLine]]) -> [CatalogueEntry] {
        var above: [CatalogueEntry] = [], below: [CatalogueEntry] = []
        for page in pages {
            let read = page.map { line -> (code: ProductCode?, name: String?, box: PageBox, pence: Int?) in
                let words = withoutPrice(line.text), code = ownLineCode(words)
                let name = code == nil && words.filter(\.isLetter).count >= 2 && words.count <= 80 ? words : nil
                return (code, name, line.box, CollectionWords.pence(in: line.text))
            }
            for thing in read {
                guard let code = thing.code else { continue }
                let near = read.filter { line in
                    line.name != nil && (line.box.across(thing.box) > 0 || abs(line.box.x - thing.box.x) <= thing.box.height)
                }
                func entry(_ gap: (PageBox) -> Double) -> CatalogueEntry? {
                    let close = near.map { ($0, gap($0.box)) }.filter { $0.1 > -thing.box.height / 2 && $0.1 <= thing.box.height * 2 }
                    guard let best = close.min(by: { $0.1 < $1.1 })?.0, let name = best.name else { return nil }
                    return CatalogueEntry(name: String(name.prefix(CollectionItem.maxNameLength)), code: code, pricePence: thing.pence ?? best.pence)
                }
                if let entry = entry({ thing.box.y - $0.maxY }) { above.append(entry) }
                if let entry = entry({ $0.y - thing.box.maxY }) { below.append(entry) }
            }
        }
        var seen = Set<ProductCode>()
        let found = (below.count > above.count ? below : above).filter { seen.insert($0.code).inserted }
        return found.count >= fewestOwnLines ? Array(found.prefix(maxEntries)) : []
    }

    /// Whether many codes stand apart from their names, so `entries(placed:)` is worth the look.
    public static func hasCodesApart(_ text: String) -> Bool {
        var codes = 0
        for line in text.split(whereSeparator: \.isNewline) {
            let words = withoutPrice(String(line)).split(whereSeparator: \.isWhitespace)
            if !words.isEmpty, words.allSatisfy({ ownLineCode(String($0)) != nil }) { codes += words.count }
            if codes >= fewestOwnLines { return true }
        }
        return false
    }

    // MARK: Parts of a line

    private struct Segment {
        let text: String
        /// Where it starts in the page's words.
        let start: Int
        var box: PageBox?
    }

    private static func lines(of text: String) -> [Segment] {
        let all = text as NSString
        var found: [Segment] = [], start = 0
        while start < all.length {
            var end = 0, next = 0
            all.getLineStart(nil, end: &next, contentsEnd: &end, for: NSRange(location: start, length: 0))
            if end > start { found.append(Segment(text: all.substring(with: NSRange(location: start, length: end - start)), start: start)) }
            start = max(next, start + 1)
        }
        return found
    }

    /// A line cut where there is a gap wider than one and a half letters are tall, or where the words jump back.
    private static func segments(_ line: Segment, box: (Int) -> PageBox?) -> [Segment] {
        guard let regex = try? NSRegularExpression(pattern: #"\S+"#) else { return [] }
        let words = line.text as NSString
        var found: [Segment] = []
        for match in regex.matches(in: line.text, range: NSRange(location: 0, length: words.length)) {
            let range = match.range
            guard let first = box(line.start + range.location), let last = box(line.start + range.location + range.length - 1) else { continue }
            let place = PageBox(x: first.x, y: min(first.y, last.y), width: last.maxX - first.x, height: max(first.maxY, last.maxY) - min(first.y, last.y))
            if let previous = found.last, let before = previous.box, place.x - before.maxX <= place.height * 1.5, place.x >= before.x {
                let from = previous.start - line.start
                let joined = PageBox(x: before.x, y: min(before.y, place.y), width: max(before.maxX, place.maxX) - before.x,
                                     height: max(before.maxY, place.maxY) - min(before.y, place.y))
                found[found.count - 1] = Segment(text: words.substring(with: NSRange(location: from, length: range.location + range.length - from)),
                                                 start: previous.start, box: joined)
            } else {
                found.append(Segment(text: words.substring(with: range), start: line.start + range.location, box: place))
            }
        }
        return found
    }

    /// How many codes of each shape a line has: "4531" and "4532" are both "0000", and "FS-53" is "AA-00". A
    /// price isn't one.
    private static func shapes(in text: String) -> [String: Int] {
        var counts: [String: Int] = [:]
        for word in text.split(whereSeparator: \.isWhitespace) where !word.contains("£") {
            let word = word.trimmingCharacters(in: CharacterSet(charactersIn: ".,:#()[]"))
            guard word.count >= 3, ProductCode(printed: word) != nil else { continue }
            counts[String(word.map { $0.isNumber ? "0" : $0.isLetter ? "A" : $0 }), default: 0] += 1
        }
        return counts
    }

    /// A line without a price or the marks round it.
    static func withoutPrice(_ line: String) -> String {
        ProfileText.oneLine(line).replacingOccurrences(of: #"£\s?\d{1,5}(?:\.\d{2})?"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -–:,.#()"))
    }

    /// The code a line is, when it is nothing else.
    static func ownLineCode(_ words: String) -> ProductCode? {
        words.contains(where: \.isWhitespace) || words.count < 3 ? nil : ProductCode(printed: words)
    }
}
