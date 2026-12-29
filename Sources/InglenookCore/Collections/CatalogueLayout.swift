import Foundation

// Which picture on a catalogue's page is of which thing (step 2 of the collections' build order). It knows
// no maker's layout: it looks at where the codes are and where the pictures are, and works out how that page
// is laid out. Rectangles in, pairs out. Anything unclear is left for "Add pictures".

/// A code found in a page's words.
public struct CodeInText: Sendable, Hashable {
    public let code: ProductCode
    /// Where it is in the words, as PDFKit counts them.
    public let range: NSRange
}

public enum CatalogueLayout {
    /// A code and where it is printed.
    public struct Spot: Sendable, Hashable {
        public let code: ProductCode
        public let box: PageBox

        public init(code: ProductCode, box: PageBox) {
            self.code = code
            self.box = box
        }
    }

    /// One picture and the code it is of.
    public struct Pair: Sendable, Hashable {
        public let code: ProductCode
        public let picture: PageBox
    }

    /// The most codes one picture is taken to be of. More is a list beside a picture of something else.
    public static let mostSharing = 4

    // MARK: Codes in the words

    /// Every one of the known codes in some words. A price is never one, and a number of one or two digits
    /// only at the start of its line, so "12 months" further along isn't sticker 12.
    public static func codes(in text: String, known: Set<ProductCode>) -> [CodeInText] {
        guard !known.isEmpty, let regex = try? NSRegularExpression(pattern: #"[A-Za-z0-9]+(?:[-/.][A-Za-z0-9]+)*"#) else { return [] }
        let all = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: all.length)).compactMap { match in
            let word = all.substring(with: match.range)
            guard word.count <= 13, let code = ProductCode(printed: word), known.contains(code) else { return nil }
            let line = all.lineRange(for: NSRange(location: match.range.location, length: 0))
            let before = all.substring(with: NSRange(location: line.location, length: match.range.location - line.location))
                .trimmingCharacters(in: .whitespaces)
            guard before.last != "£", before.last != "$", before.last != "€" else { return nil }
            if code.value.count <= 2, !before.trimmingCharacters(in: CharacterSet(charactersIn: "#(")).isEmpty { return nil }
            return CodeInText(code: code, range: match.range)
        }
    }

    // MARK: Matching

    /// Each code with the picture that is clearly of it. A code with no picture, or with two as likely, isn't here.
    /// - Parameter page: the page's own size, from 0, 0.
    public static func pairs(_ spots: [Spot], pictures: [PageBox], page: PageBox) -> [Pair] {
        var free = usable(pictures, page: page)
        var left = spots
        var pairs: [Pair] = []
        var reach = 1.0
        // The whole page's own way first, then what is laid out differently, such as one large thing at
        // the top with its words beside it. That second look reaches half as far, since it is a guess.
        while !left.isEmpty, !free.isEmpty, let side = clearest(left, free, reach: reach) {
            let found = matched(left, free, side, reach: reach)
            guard !found.isEmpty else { break }
            pairs += found.map { Pair(code: left[$0.spot].code, picture: free[$0.picture]) }
            let doneSpots = Set(found.map(\.spot)), donePictures = Set(found.map(\.picture))
            left = left.enumerated().filter { !doneSpots.contains($0.offset) }.map(\.element)
            free = free.enumerated().filter { !donePictures.contains($0.offset) }.map(\.element)
            reach = 0.5
        }
        // One code by two pictures is of neither for certain.
        let places = Dictionary(grouping: pairs, by: \.code)
        var seen = Set<ProductCode>()
        return pairs.filter { Set(places[$0.code, default: []].map(\.picture)).count == 1 && seen.insert($0.code).inserted }
    }

    /// The pictures a file says it placed, with those found by looking at the page where it placed none.
    public static func together(placed: [PageBox], drawn: [PageBox], page: PageBox) -> [PageBox] {
        let placed = usable(placed, page: page)
        return placed + usable(drawn, page: page).filter { box in !placed.contains { $0.shared(with: box) > min($0.area, box.area) * 0.1 } }
    }

    /// Without backgrounds, rules, tiny marks, the same picture twice, and a panel behind several others.
    static func usable(_ pictures: [PageBox], page: PageBox) -> [PageBox] {
        let least = max(16, min(page.width, page.height) * 0.025)
        var kept: [PageBox] = []
        for box in pictures.sorted(by: { $0.area > $1.area }) {
            guard min(box.width, box.height) >= least, max(box.width, box.height) <= min(box.width, box.height) * 6,
                  box.area <= page.area * 0.7,
                  !kept.contains(where: { $0.shared(with: box) > box.area * 0.8 && box.area > $0.area * 0.8 }) else { continue }
            kept.append(box)
        }
        return kept.filter { outer in kept.count { $0 != outer && outer.holds($0) && $0.area > outer.area * 0.02 } < 2 }
    }

    /// Where a code is, seen from its picture.
    private enum Side: CaseIterable {
        case inside, under, over, after, before
    }

    private struct Match {
        let spot: Int
        let picture: Int
        let gap: Double
    }

    /// The side that suits this page's codes best: the most of them, and the nearest. Nil when two suit it equally.
    private static func clearest(_ spots: [Spot], _ pictures: [PageBox], reach: Double) -> Side? {
        let letters = spots.map(\.box.height).reduce(0, +) / Double(spots.count)
        let tries = Side.allCases.compactMap { side -> (side: Side, score: Double, places: [Int: Int])? in
            let found = matched(spots, pictures, side, reach: reach)
            guard !found.isEmpty else { return nil }
            let gap = found.map(\.gap).reduce(0, +) / Double(found.count)
            let score = Double(Set(found.map { spots[$0.spot].code }).count) / (1 + gap / max(letters * 6, 1))
            return (side, score, Dictionary(found.map { ($0.spot, $0.picture) }) { first, _ in first })
        }.sorted { $0.score > $1.score }
        guard let best = tries.first else { return nil }
        // Two ways as good as each other only matter if they disagree.
        if tries.count > 1, tries[1].score * 1.1 > best.score,
           best.places.contains(where: { spot, picture in tries[1].places[spot].map { $0 != picture } ?? false }) { return nil }
        return best.side
    }

    /// Each code on that side of a picture, with codes that share one sorted out.
    private static func matched(_ spots: [Spot], _ pictures: [PageBox], _ side: Side, reach: Double) -> [Match] {
        let nearest = spots.indices.compactMap { spot -> Match? in
            let near = pictures.indices.compactMap { picture in
                distance(spots[spot].box, pictures[picture], side, reach: reach).map { (picture, $0) }
            }.sorted { $0.1.cost < $1.1.cost }
            guard let best = near.first else { return nil }
            // As near to a second picture: it could be either's.
            if near.count > 1, near[1].1.cost - best.1.cost < max(4, spots[spot].box.height / 2) { return nil }
            return Match(spot: spot, picture: best.0, gap: best.1.gap)
        }
        return Dictionary(grouping: nearest, by: \.picture).values.flatMap { group -> [Match] in
            guard group.count > 1 else { return group }
            // The nearest code, and any printed right beside it: three colours of one thing, say.
            let ordered = group.sorted { $0.gap < $1.gap }
            var together = [ordered[0]], rest = Array(ordered.dropFirst())
            while let index = rest.firstIndex(where: { match in
                together.contains { beside(spots[$0.spot].box, spots[match.spot].box) }
            }) { together.append(rest.remove(at: index)) }
            // Beside a picture, two codes apart from each other are as near as each other. Under or over
            // it, the nearer one is its own, and the other's picture is missing.
            if !rest.isEmpty, side != .under, side != .over { return [] }
            return Set(together.map { spots[$0.spot].code }).count <= mostSharing ? together : []
        }.sorted { $0.spot < $1.spot }
    }

    /// How far a code is from a picture on that side, or nil when it isn't on that side or is too far.
    private static func distance(_ code: PageBox, _ picture: PageBox, _ side: Side, reach: Double) -> (gap: Double, cost: Double)? {
        if side == .inside { return picture.holds(code) ? (0, min(picture.width, picture.height)) : nil }
        guard !picture.holds(code) else { return nil }
        let gap: Double, along: Double, drift: Double
        switch side {
        case .under, .over:
            guard code.across(picture) >= min(code.width, picture.width) / 2 else { return nil }
            gap = side == .under ? code.y - picture.maxY : picture.y - code.maxY
            along = picture.height
            drift = min(abs(code.x - picture.x), abs(code.midX - picture.midX), abs(code.maxX - picture.maxX)) / 2
        case .after, .before:
            guard code.down(picture) >= min(code.height, picture.height) / 2 else { return nil }
            gap = side == .after ? code.x - picture.maxX : picture.x - code.maxX
            along = picture.width
            drift = 0
        case .inside:
            return nil
        }
        guard gap >= -code.height, gap <= max(along * 0.75, code.height * 4) * reach else { return nil }
        let clear = max(gap, 0)
        return (clear, clear + drift)
    }

    /// Whether two codes are printed as one caption: on lines one under the other, or along one line.
    private static func beside(_ a: PageBox, _ b: PageBox) -> Bool {
        let letters = max(a.height, b.height)
        let stacked = (a.across(b) > 0 || abs(a.x - b.x) <= letters * 2) && max(a.y, b.y) - min(a.maxY, b.maxY) <= letters * 1.5
        let inLine = a.down(b) >= min(a.height, b.height) / 2 && max(a.x, b.x) - min(a.maxX, b.maxX) <= letters * 4
        return stacked || inLine
    }
}
