import Foundation

// A sticker drawn for the family (Michael, 29 Dec 2026). What a brain sends back is only ever read as a
// short list of simple shapes, on a 100 by 100 square, and drawn on the device. The reader below decides
// what is allowed, never the words sent to the brain: anything that isn't a plain shape in a plain colour
// refuses the whole drawing.

/// One point or size on the 100 by 100 square, to a tenth.
public struct StickerPoint: Codable, Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }

    /// Kept as "[33.1, 20]", so a drawing is small.
    public init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        x = try list.decode(Double.self)
        y = try list.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var list = encoder.unkeyedContainer()
        try list.encode(x)
        try list.encode(y)
    }
}

/// A plain colour, "#7B3FE4".
public struct StickerColour: Codable, Sendable, Hashable {
    /// 0 to 255 each.
    public let red: Int
    public let green: Int
    public let blue: Int

    public init?(_ text: String) {
        let digits = text.dropFirst()
        guard text.first == "#", digits.count == 6, digits.allSatisfy({ $0.isASCII && $0.isHexDigit }), let value = Int(digits, radix: 16) else { return nil }
        red = value >> 16
        green = (value >> 8) & 0xFF
        blue = value & 0xFF
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let colour = StickerColour(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a colour")
        }
        self = colour
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

public struct StickerShape: Codable, Sendable, Hashable {
    public enum Step: Codable, Sendable, Hashable {
        case move(StickerPoint)
        case line(StickerPoint)
        case curve(StickerPoint, StickerPoint, StickerPoint)
        case bend(StickerPoint, StickerPoint)
        case close
    }

    public enum Form: Codable, Sendable, Hashable {
        case ellipse(centre: StickerPoint, across: Double, down: Double)
        case rectangle(corner: StickerPoint, width: Double, height: Double, rounded: Double)
        case polygon([StickerPoint])
        case path([Step])
    }

    public var form: Form
    public var fill: StickerColour?
    public var line: StickerColour?
    public var lineWidth: Double
}

public struct StickerDrawing: Codable, Sendable, Hashable {
    /// The square it is drawn on.
    public static let side = 100.0
    public static let maxShapes = 40
    /// Every point in it, whatever shapes they are in.
    public static let maxPoints = 300
    /// The most of a reply that is read at all.
    public static let maxBytes = 24 * 1024
    static let maxLineWidth = 12.0
    /// A shape may run a little over the edge, and no further.
    static let range = -20.0...120.0

    public private(set) var shapes: [StickerShape]

    public enum Refusal: Error, Equatable, Sendable {
        case unreadable
        case tooBig
        case empty
        case tooManyShapes
        /// Not a path, circle, ellipse, rectangle or polygon.
        case shape(String)
        /// Something a plain shape doesn't have, such as a link or text.
        case part(String)
        case colour
        case number
        case path

        /// What to tell the brain when it is asked once more (`AskAgain`).
        public var again: String {
            switch self {
            case .unreadable: "It wasn't one JSON object in the form asked for."
            case .tooBig: "It was too big. Use fewer, larger shapes and fewer points."
            case .empty: "It had no shapes in it."
            case .tooManyShapes: "It had too many shapes. Use 30 at most."
            case .shape, .part: "It used something that isn't on the list of shapes and their parts. Use only those."
            case .colour: "Every shape needs a fill or a stroke, and every colour must be #RRGGBB."
            case .number: "A number was out of range. Keep every point between 0 and 100, and a stroke-width to \(Int(StickerDrawing.maxLineWidth)) at most."
            case .path: "A path or a polygon couldn't be read. Use capital M, L, H, V, C, Q and Z only, starting with M, and three points or more in a polygon."
            }
        }
    }

    /// Reads a drawing, or refuses all of it.
    public init(json data: Data) throws {
        guard data.count <= Self.maxBytes else { throw Refusal.tooBig }
        guard let whole = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Refusal.unreadable }
        if let other = whole.keys.sorted().first(where: { $0 != "shapes" }) { throw Refusal.part(String(other.prefix(20))) }
        guard let list = whole["shapes"] as? [Any] else { throw Refusal.unreadable }
        guard !list.isEmpty else { throw Refusal.empty }
        guard list.count <= Self.maxShapes else { throw Refusal.tooManyShapes }
        var reader = Reader()
        shapes = try list.map { item in
            guard let fields = item as? [String: Any] else { throw Refusal.unreadable }
            return try reader.shape(fields)
        }
    }

    /// Reads a brain's drawing a shape at a time (rule 13): one that isn't a plain shape in a plain colour, or that goes past
    /// the limits, is left out, and the rest is drawn. With more than a third gone it is no longer the drawing, so it is
    /// refused, with the reason the first shape was.
    public init(keepingPlainShapesIn data: Data) throws {
        guard data.count <= Self.maxBytes else { throw Refusal.tooBig }
        guard let whole = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = whole["shapes"] as? [Any] else { throw Refusal.unreadable }
        guard !list.isEmpty else { throw Refusal.empty }
        var reader = Reader(), kept: [StickerShape] = [], first: Error?
        for item in list.prefix(Self.maxShapes) {
            let before = reader.points
            do {
                guard let fields = item as? [String: Any] else { throw Refusal.unreadable }
                kept.append(try reader.shape(fields))
            } catch {
                reader.points = before
                first = first ?? error
            }
        }
        guard !kept.isEmpty, kept.count * 3 >= list.count * 2 else { throw first ?? Refusal.tooManyShapes }
        shapes = kept
        try check()
    }

    /// Checked again whenever it is opened, from the vault or another phone, so nothing that breaks a
    /// limit is ever drawn.
    public init(from decoder: Decoder) throws {
        shapes = try decoder.container(keyedBy: CodingKeys.self).decode([StickerShape].self, forKey: .shapes)
        do { try check() } catch {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a drawing Inglenook draws"))
        }
    }

    enum CodingKeys: String, CodingKey { case shapes }

    private func check() throws {
        guard !shapes.isEmpty else { throw Refusal.empty }
        guard shapes.count <= Self.maxShapes else { throw Refusal.tooManyShapes }
        var points = 0
        func held(_ point: StickerPoint) throws {
            points += 1
            guard points <= Self.maxPoints else { throw Refusal.tooBig }
            guard Self.range.contains(point.x), Self.range.contains(point.y) else { throw Refusal.number }
        }
        func size(_ value: Double) throws {
            guard value > 0, value <= Self.range.upperBound else { throw Refusal.number }
        }
        for shape in shapes {
            guard shape.fill != nil || shape.line != nil else { throw Refusal.colour }
            guard (0...Self.maxLineWidth).contains(shape.lineWidth) else { throw Refusal.number }
            switch shape.form {
            case .ellipse(let centre, let across, let down):
                try held(centre)
                try size(across)
                try size(down)
            case .rectangle(let corner, let width, let height, let rounded):
                try held(corner)
                try size(width)
                try size(height)
                guard (0...Self.side).contains(rounded) else { throw Refusal.number }
            case .polygon(let corners):
                guard corners.count >= 3 else { throw Refusal.path }
                for corner in corners { try held(corner) }
            case .path(let steps):
                guard steps.count > 1, case .move? = steps.first else { throw Refusal.path }
                for step in steps {
                    switch step {
                    case .move(let to), .line(let to): try held(to)
                    case .curve(let one, let two, let to):
                        try held(one)
                        try held(two)
                        try held(to)
                    case .bend(let one, let to):
                        try held(one)
                        try held(to)
                    // Counted, so a path of nothing but closes has an end too.
                    case .close: try held(StickerPoint(0, 0))
                    }
                }
            }
        }
    }

    /// Reads each shape's fields. Only the ones named here are known: any other refuses the drawing.
    private struct Reader {
        static let common: Set<String> = ["type", "fill", "stroke", "stroke-width"]
        static let fields: [String: Set<String>] = [
            "circle": ["cx", "cy", "r"], "ellipse": ["cx", "cy", "rx", "ry"], "rect": ["x", "y", "width", "height", "rx"],
            "polygon": ["points"], "path": ["d"],
        ]
        var points = 0

        mutating func shape(_ fields: [String: Any]) throws -> StickerShape {
            guard let type = fields["type"] as? String else { throw Refusal.unreadable }
            guard let own = Self.fields[type] else { throw Refusal.shape(String(type.prefix(20))) }
            if let other = fields.keys.sorted().first(where: { !Self.common.contains($0) && !own.contains($0) }) {
                throw Refusal.part(String(other.prefix(20)))
            }
            let form: StickerShape.Form
            switch type {
            case "circle":
                let radius = try size(fields["r"])
                form = .ellipse(centre: try point(fields["cx"], fields["cy"]), across: radius, down: radius)
            case "ellipse":
                form = .ellipse(centre: try point(fields["cx"], fields["cy"]), across: try size(fields["rx"]), down: try size(fields["ry"]))
            case "rect":
                let rounded = fields["rx"] == nil ? 0 : try number(fields["rx"])
                guard (0...StickerDrawing.side).contains(rounded) else { throw Refusal.number }
                form = .rectangle(corner: try point(fields["x"], fields["y"]), width: try size(fields["width"]),
                                  height: try size(fields["height"]), rounded: rounded)
            case "polygon":
                guard let text = fields["points"] as? String else { throw Refusal.path }
                let numbers = try Self.numbers(text)
                guard numbers.count >= 6, numbers.count.isMultiple(of: 2) else { throw Refusal.path }
                form = .polygon(try stride(from: 0, to: numbers.count, by: 2).map { try held(numbers[$0], numbers[$0 + 1]) })
            default:
                guard let text = fields["d"] as? String else { throw Refusal.path }
                form = .path(try steps(text))
            }
            let fill = try colour(fields["fill"]), line = try colour(fields["stroke"])
            // Nothing to see would be a spot that looks blank.
            guard fill != nil || line != nil else { throw Refusal.colour }
            let width = fields["stroke-width"] == nil ? (line == nil ? 0 : 1) : try number(fields["stroke-width"])
            guard (0...StickerDrawing.maxLineWidth).contains(width) else { throw Refusal.number }
            return StickerShape(form: form, fill: fill, line: line, lineWidth: width)
        }

        /// "#RRGGBB", or "none" or nothing for no colour. Never a gradient, a name or a link.
        private func colour(_ value: Any?) throws -> StickerColour? {
            guard let value else { return nil }
            guard let text = value as? String else { throw Refusal.colour }
            if text == "none" { return nil }
            guard let colour = StickerColour(text) else { throw Refusal.colour }
            return colour
        }

        private func number(_ value: Any?) throws -> Double {
            guard let number = (value as? Double) ?? (value as? Int).map(Double.init) else { throw Refusal.number }
            return try Self.tidy(number)
        }

        private func size(_ value: Any?) throws -> Double {
            let size = try number(value)
            guard size > 0, size <= StickerDrawing.range.upperBound else { throw Refusal.number }
            return size
        }

        private mutating func point(_ x: Any?, _ y: Any?) throws -> StickerPoint { try held(number(x), number(y)) }

        private mutating func held(_ x: Double, _ y: Double) throws -> StickerPoint {
            points += 1
            guard points <= StickerDrawing.maxPoints else { throw Refusal.tooBig }
            guard StickerDrawing.range.contains(x), StickerDrawing.range.contains(y) else { throw Refusal.number }
            return StickerPoint(x, y)
        }

        static func tidy(_ value: Double) throws -> Double {
            guard value.isFinite, abs(value) <= 1_000 else { throw Refusal.number }
            return (value * 10).rounded() / 10
        }

        /// Digits, points, minus signs, spaces and commas, and nothing else.
        static func numbers(_ text: String) throws -> [Double] {
            var found: [Double] = []
            var word = ""
            func end() throws {
                guard !word.isEmpty else { return }
                guard let value = Double(word) else { throw Refusal.number }
                found.append(try tidy(value))
                word = ""
            }
            for character in text {
                switch character {
                case "0"..."9" where character.isASCII: word.append(character)
                case ".":
                    // "1.5.5" is how a short path writes 1.5 and 0.5.
                    if word.contains(".") { try end() }
                    word.append(character)
                case "-":
                    try end()
                    word.append(character)
                case " ", ",", "\n", "\t": try end()
                default: throw Refusal.path
                }
            }
            try end()
            return found
        }

        /// The path letters M, L, H, V, C, Q and Z, from the corner of the square.
        private mutating func steps(_ text: String) throws -> [StickerShape.Step] {
            var steps: [StickerShape.Step] = []
            var at = StickerPoint(0, 0)
            var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
            while let letter = rest.first {
                guard "MLHVCQZ".contains(letter) else { throw Refusal.path }
                rest = rest.dropFirst()
                let end = rest.firstIndex { $0.isLetter } ?? rest.endIndex
                let numbers = try Self.numbers(String(rest[..<end]))
                rest = rest[end...]
                guard !steps.isEmpty || letter == "M" else { throw Refusal.path }
                let each = ["M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "Q": 4][letter] ?? 0
                if each == 0 {
                    guard numbers.isEmpty else { throw Refusal.path }
                    _ = try held(0, 0)
                    steps.append(.close)
                    continue
                }
                guard !numbers.isEmpty, numbers.count.isMultiple(of: each) else { throw Refusal.path }
                for start in stride(from: 0, to: numbers.count, by: each) {
                    let n = Array(numbers[start..<(start + each)])
                    switch letter {
                    case "M":
                        at = try held(n[0], n[1])
                        // More pairs after a move are lines, as the letters are read everywhere.
                        steps.append(start == 0 ? .move(at) : .line(at))
                    case "L":
                        at = try held(n[0], n[1])
                        steps.append(.line(at))
                    case "H":
                        at = try held(n[0], at.y)
                        steps.append(.line(at))
                    case "V":
                        at = try held(at.x, n[0])
                        steps.append(.line(at))
                    case "C":
                        let one = try held(n[0], n[1]), two = try held(n[2], n[3])
                        at = try held(n[4], n[5])
                        steps.append(.curve(one, two, at))
                    default:
                        let one = try held(n[0], n[1])
                        at = try held(n[2], n[3])
                        steps.append(.bend(one, at))
                    }
                }
            }
            guard steps.count > 1 else { throw Refusal.path }
            return steps
        }
    }
}

/// A drawing a grown-up approved, with the words that asked for it.
public struct DrawnSticker: Codable, Sendable, Hashable, Identifiable {
    public static let most = 20
    /// The longest description there is.
    public static let maxWords = 60

    public var id: UUID
    /// What was asked for, "a purple dragon": what VoiceOver says for it.
    public var words: String
    public var drawing: StickerDrawing
    public var at: Date

    public init(id: UUID = UUID(), words: String, drawing: StickerDrawing, at: Date) {
        self.id = id
        self.words = words
        self.drawing = drawing
        self.at = StickerBook.moment(at)
    }

    /// How a chore names it, in place of a name from the pack.
    public var name: String { "drawn." + id.uuidString }
}
