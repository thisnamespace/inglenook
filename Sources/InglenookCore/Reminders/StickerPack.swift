import Foundation

/// The stickers a child can choose from, and where each is on the sheet (`Assets/Stickers`): Microsoft's
/// Fluent Emoji, under the MIT licence, whose notice is in Settings, About, Acknowledgements. The names
/// are the pack's own. A name that isn't in it leaves its spot blank.
public struct StickerPack: Sendable, Equatable {
    public struct Group: Sendable, Equatable, Identifiable {
        public let name: String
        public let stickers: [String]
        public var id: String { name }
    }

    public enum Problem: Error, Equatable, Sendable { case unreadable }

    /// The side of one sticker on the sheet, in pixels.
    public static let side = 104

    /// How many stickers are in each row of the sheet.
    public let across: Int
    /// In the pack's order. Put end to end, that is each sticker's number.
    public let groups: [Group]
    private let numbers: [String: Int]

    /// No pack: every sticker is unknown, so every spot is blank.
    public static let empty = StickerPack(across: 1, groups: [])

    init(across: Int, groups: [Group]) {
        self.across = max(across, 1)
        self.groups = groups
        numbers = Dictionary(groups.flatMap(\.stickers).enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public init(json: Data) throws {
        struct File: Decodable {
            let across: Int
            let groups: [String: [String]]
        }
        guard let file = try? JSONDecoder().decode(File.self, from: json), file.across > 0, !file.groups.isEmpty,
              let text = String(data: json, encoding: .utf8) else { throw Problem.unreadable }
        // The order of the groups is part of the numbering, and a JSON object is read in no order. Each
        // group is the only list under its name, so where it starts in the file is its place.
        let placed = try file.groups.map { name, stickers -> (at: String.Index, group: Group) in
            let pattern = "\"" + NSRegularExpression.escapedPattern(for: name) + "\"\\s*:\\s*\\["
            guard let start = text.range(of: pattern, options: .regularExpression)?.lowerBound else { throw Problem.unreadable }
            return (start, Group(name: name, stickers: stickers))
        }
        self.init(across: file.across, groups: placed.sorted { $0.at < $1.at }.map(\.group))
    }

    public var count: Int { numbers.count }

    public func knows(_ sticker: String) -> Bool { numbers[sticker] != nil }

    /// Where a sticker is on the sheet, or nil when it isn't in the pack.
    public func place(of sticker: String) -> (column: Int, row: Int)? {
        numbers[sticker].map { ($0 % across, $0 / across) }
    }

    /// A sticker's name as VoiceOver says it: "cat-face" is "cat".
    public static func spoken(_ sticker: String) -> String {
        if sticker == "t-rex" { return "T. rex" }
        if sticker == "yo-yo" { return "yo-yo" }
        var words = sticker.split(separator: "-").map(String.init)
        if words.count > 1, words.last == "face" { words.removeLast() }
        if words.count > 1, words.last == "with" { words.removeLast() }
        return words.joined(separator: " ")
    }
}
