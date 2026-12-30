import Foundation

// Places on a page or in a photo, as plain rectangles, so the matching is plain code and tested on Linux.
// The app reads them on this device, with PDFKit and Vision, and hands only them and the words here.

/// A rectangle on a page, in points or pixels, from the top left corner.
public struct PageBox: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = max(width, 0)
        self.height = max(height, 0)
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
    public var midX: Double { x + width / 2 }
    public var midY: Double { y + height / 2 }
    public var area: Double { width * height }

    /// How much of the two are side by side, across the page.
    func across(_ other: PageBox) -> Double { max(min(maxX, other.maxX) - max(x, other.x), 0) }
    /// And down it.
    func down(_ other: PageBox) -> Double { max(min(maxY, other.maxY) - max(y, other.y), 0) }

    /// The area both cover.
    func shared(with other: PageBox) -> Double { across(other) * down(other) }

    /// Whether nearly all of the other is inside this one.
    func holds(_ other: PageBox) -> Bool { other.area > 0 && shared(with: other) >= other.area * 0.9 }

    /// Part of a line of words, by where its letters are: near enough when only the line's own box is known.
    public func part(_ range: NSRange, of text: String) -> PageBox {
        let length = Double(max((text as NSString).length, 1))
        return PageBox(x: x + width * Double(range.location) / length, y: y, width: width * Double(range.length) / length, height: height)
    }
}

/// A line of words and where it is.
public struct PlacedLine: Sendable, Hashable {
    public var text: String
    public var box: PageBox

    public init(_ text: String, box: PageBox) {
        self.text = text
        self.box = box
    }
}
