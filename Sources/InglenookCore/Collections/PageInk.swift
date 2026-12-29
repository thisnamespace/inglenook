import Foundation

/// A page drawn very small, for finding the pictures on it when the file doesn't say where they are. A
/// picture is a patch that isn't the page's own colour and isn't words. Plain code over the colours, so it
/// is tested with pages made up of squares.
public struct PageInk: Sendable {
    /// The longer side a page is drawn at, in cells: about 3.5 points of an A4 page each.
    public static let longestSide = 240

    public let columns: Int
    public let rows: Int
    private let colours: [Colour]

    private struct Colour: Sendable {
        let red: Int, green: Int, blue: Int
        var key: Int { (red >> 4) << 8 | (green >> 4) << 4 | blue >> 4 }
        func isLike(_ other: Colour) -> Bool { max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue)) <= 24 }
    }

    /// - Parameter rgba: four bytes for each cell, a row at a time from the top.
    public init?(rgba: [UInt8], columns: Int, rows: Int) {
        guard columns > 0, rows > 0, rgba.count >= columns * rows * 4 else { return nil }
        self.columns = columns
        self.rows = rows
        colours = (0..<columns * rows).map { Colour(red: Int(rgba[$0 * 4]), green: Int(rgba[$0 * 4 + 1]), blue: Int(rgba[$0 * 4 + 2])) }
    }

    /// The patches that may be pictures, in the page's own points.
    /// - Parameter words: where the page's lines of words are, which are never part of a patch.
    public func pictures(page: PageBox, words: [PageBox]) -> [PageBox] {
        guard page.width > 0, page.height > 0 else { return [] }
        let wide = page.width / Double(columns), tall = page.height / Double(rows)
        var hidden = [Bool](repeating: false, count: columns * rows)
        for box in words {
            let left = max(Int(box.x / wide), 0), right = min(Int((box.maxX / wide).rounded(.up)), columns)
            let top = max(Int(box.y / tall), 0), bottom = min(Int((box.maxY / tall).rounded(.up)), rows)
            guard left < right, top < bottom else { continue }
            for row in top..<bottom { for column in left..<right { hidden[row * columns + column] = true } }
        }
        return patches(in: Cells(left: 0, top: 0, right: columns, bottom: rows), hidden: hidden, deeper: 2).map {
            PageBox(x: Double($0.left) * wide, y: Double($0.top) * tall, width: Double($0.right - $0.left) * wide, height: Double($0.bottom - $0.top) * tall)
        }
    }

    /// Cells from left to right and top to bottom, without the last of each.
    private struct Cells {
        var left: Int, top: Int, right: Int, bottom: Int
        var count: Int { max(right - left, 0) * max(bottom - top, 0) }
    }

    /// The colour most of an area is, and how much of it.
    private func ground(of area: Cells, hidden: [Bool]) -> (colour: Colour, share: Double)? {
        var counts: [Int: Int] = [:], total = 0
        for row in area.top..<area.bottom {
            for column in area.left..<area.right where !hidden[row * columns + column] {
                counts[colours[row * columns + column].key, default: 0] += 1
                total += 1
            }
        }
        // The lower key when two are level, so the answer is always the same.
        guard let most = counts.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), total > 0 else { return nil }
        var red = 0, green = 0, blue = 0
        for row in area.top..<area.bottom {
            for column in area.left..<area.right where !hidden[row * columns + column] {
                let colour = colours[row * columns + column]
                if colour.key == most.key { red += colour.red; green += colour.green; blue += colour.blue }
            }
        }
        return (Colour(red: red / most.value, green: green / most.value, blue: blue / most.value), Double(most.value) / Double(total))
    }

    private func patches(in area: Cells, hidden: [Bool], deeper: Int) -> [Cells] {
        guard area.right - area.left >= 5, area.bottom - area.top >= 5, let page = ground(of: area, hidden: hidden)?.colour else { return [] }
        var waiting = [Bool](repeating: false, count: columns * rows)
        for row in area.top..<area.bottom {
            for column in area.left..<area.right {
                let index = row * columns + column
                waiting[index] = !hidden[index] && !colours[index].isLike(page)
            }
        }
        var found: [Cells] = []
        for row in area.top..<area.bottom {
            for column in area.left..<area.right where waiting[row * columns + column] {
                let (box, ink) = patch(from: (column, row), in: area, waiting: &waiting)
                // Too small to be a picture, or a frame or a rule, which is mostly empty.
                guard box.right - box.left >= 5, box.bottom - box.top >= 5, Double(ink) >= Double(box.count) * 0.12,
                      let inside = ground(of: box, hidden: hidden) else { continue }
                let hasWords = (box.top..<box.bottom).contains { row in (box.left..<box.right).contains { hidden[row * columns + $0] } }
                if hasWords, inside.share >= 0.35, !inside.colour.isLike(page) {
                    // A tinted card with a picture and its words on it: the picture is what isn't the card.
                    if deeper > 0 {
                        found += patches(in: Cells(left: box.left + 1, top: box.top + 1, right: box.right - 1, bottom: box.bottom - 1),
                                         hidden: hidden, deeper: deeper - 1)
                    }
                } else if inside.share < 0.92 || inside.colour.isLike(page) {
                    // Not a plain block of colour, such as a heading's band.
                    found.append(box)
                }
            }
        }
        return found
    }

    /// Everything within two cells of a cell, and of those, and so on: a picture's parts are taken together.
    private func patch(from start: (Int, Int), in area: Cells, waiting: inout [Bool]) -> (box: Cells, ink: Int) {
        var box = Cells(left: start.0, top: start.1, right: start.0 + 1, bottom: start.1 + 1), ink = 0
        var next = [start]
        waiting[start.1 * columns + start.0] = false
        while let (column, row) = next.popLast() {
            ink += 1
            box.left = min(box.left, column); box.right = max(box.right, column + 1)
            box.top = min(box.top, row); box.bottom = max(box.bottom, row + 1)
            for y in max(row - 2, area.top)...min(row + 2, area.bottom - 1) {
                for x in max(column - 2, area.left)...min(column + 2, area.right - 1) where waiting[y * columns + x] {
                    waiting[y * columns + x] = false
                    next.append((x, y))
                }
            }
        }
        return (box, ink)
    }
}
