import Foundation

/// What is kept for the days that matter: choices the person made, listed in Settings, What Inglenook knows, to change
/// or delete (rule 6). Nothing in it is a copy of an event, a letter or an email.
public struct DaysThatMatter: Codable, Sendable, Hashable {
    /// The calendar the family already shares, chosen once, by its identifier.
    public var familyCalendar: String?
    /// Which of your events the family sees as something else. This device's own.
    public var covers: FamilyCovers
    /// When this phone goes quiet in the evening, and the one line about tomorrow.
    public var evening: EveningSettings

    public init(familyCalendar: String? = nil, covers: FamilyCovers = FamilyCovers(), evening: EveningSettings = .standard) {
        self.familyCalendar = familyCalendar
        self.covers = covers
        self.evening = evening
    }

    public static let none = DaysThatMatter()

    enum CodingKeys: String, CodingKey { case familyCalendar, covers, evening }

    /// Every part may be missing, or be one this version can't read, without losing the rest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        familyCalendar = try? c.decodeIfPresent(String.self, forKey: .familyCalendar)
        covers = (try? c.decodeIfPresent(FamilyCovers.self, forKey: .covers)) ?? FamilyCovers()
        evening = (try? c.decodeIfPresent(EveningSettings.self, forKey: .evening)) ?? .standard
    }

    /// For a copy opened on another device, where these events have other identifiers. What the family sees stays in
    /// their calendar, as an event like any other.
    var forAnotherDevice: DaysThatMatter {
        var copy = self
        copy.covers = FamilyCovers()
        copy.evening = .standard
        return copy
    }

    /// This device's own part put back after a copy was restored over it.
    func keepingOwn(of mine: DaysThatMatter) -> DaysThatMatter {
        var next = self
        next.covers = mine.covers
        next.evening = mine.evening
        return next
    }
}
