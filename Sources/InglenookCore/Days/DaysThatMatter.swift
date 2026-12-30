import Foundation

/// What is kept for the days that matter: choices the person made, listed in Settings, Privacy, What Inglenook knows, to change
/// or delete (rule 6). Nothing in it is a copy of an event, a letter or an email.
public struct DaysThatMatter: Codable, Sendable, Hashable {
    /// The calendar the family already shares, chosen once, by its identifier.
    public var familyCalendar: String?
    /// Which of your events the family sees as something else. This device's own.
    public var covers: FamilyCovers
    /// When this phone goes quiet in the evening, and the one line about tomorrow.
    public var evening: EveningSettings
    /// Home has a button in the morning that plays the day. Off to start with; saying "Good morning" works either way.
    public var morningButton: Bool
    /// What a sitter needs beside the children's profiles (`SitterSheet`).
    public var sitter: SitterSheet
    /// Occasions said to be sorted, by a one-way hash, with their day, after which each is forgotten.
    public private(set) var sorted: [String: Date] = [:]

    public init(familyCalendar: String? = nil, covers: FamilyCovers = FamilyCovers(), evening: EveningSettings = .standard, morningButton: Bool = false,
                sitter: SitterSheet = .empty) {
        self.familyCalendar = familyCalendar
        self.covers = covers
        self.evening = evening
        self.morningButton = morningButton
        self.sitter = sitter
    }

    public static let none = DaysThatMatter()

    enum CodingKeys: String, CodingKey { case familyCalendar, covers, evening, morningButton, sitter, sorted }

    /// Every part may be missing, or be one this version can't read, without losing the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        familyCalendar = try? c.decodeIfPresent(String.self, forKey: .familyCalendar)
        covers = (try? c.decodeIfPresent(FamilyCovers.self, forKey: .covers)) ?? FamilyCovers()
        evening = (try? c.decodeIfPresent(EveningSettings.self, forKey: .evening)) ?? .standard
        morningButton = (try? c.decodeIfPresent(Bool.self, forKey: .morningButton)) ?? false
        sitter = (try? c.decodeIfPresent(SitterSheet.self, forKey: .sitter)) ?? .empty
        sorted = (try? c.decodeIfPresent([String: Date].self, forKey: .sorted)) ?? [:]
    }

    public mutating func sort(_ occasion: Occasion, now: Date) {
        sorted = sorted.filter { $0.value > now.addingTimeInterval(-86_400) }
        sorted[occasion.id] = occasion.date
    }

    public mutating func forgetSorted() { sorted = [:] }

    /// For a copy opened on another device, where these events have other identifiers. What the family sees stays in
    /// their calendar, as an event like any other.
    var forAnotherDevice: DaysThatMatter {
        var copy = self
        copy.covers = FamilyCovers()
        copy.evening = .standard
        copy.morningButton = false
        return copy
    }

    /// This device's own part put back after a copy was restored over it.
    func keepingOwn(of mine: DaysThatMatter) -> DaysThatMatter {
        var next = self
        next.covers = mine.covers
        next.evening = mine.evening
        next.morningButton = mine.morningButton
        return next
    }
}
