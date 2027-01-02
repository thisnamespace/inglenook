import Foundation

// Where a search "near me" may say you are (Michael, 26 Dec 2026): nothing, your town, or the start of
// your postcode. The device works it out, and plain code puts it into a search only after the shield
// has passed it. Never a point, an address, a full postcode or a distance: circles drawn round
// someone over and over give away the middle, and a postcode area is the same wherever you stand in it.

/// How much of where you are a search may say. Nothing to start with.
public enum SearchAreaLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    case nothing, town, postcodeStart

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .nothing: "Nothing"
        case .town: "My town"
        case .postcodeStart: "Start of my postcode"
        }
    }
}

/// What the area is worked out from.
public enum SearchAreaSource: String, Codable, Sendable, CaseIterable, Identifiable {
    case home, here

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .home: "Home"
        case .here: "Where I am"
        }
    }
}

/// A town and the first half of a postcode, and nothing finer: anything else handed in is dropped.
public struct SearchArea: Sendable, Hashable {
    public let town: String?
    /// "LS6", the first half of a UK postcode.
    public let postcodeStart: String?

    /// - Parameter address: an address Apple Maps gave. Only the first half of its postcode is read.
    public init?(town: String?, address: String?) {
        self.town = town.flatMap(Self.cleanTown)
        self.postcodeStart = address.flatMap(Self.postcodeStart)
        if self.town == nil && self.postcodeStart == nil { return nil }
    }

    /// What a search may say at this level. The town stands in for a postcode that isn't known, never
    /// the other way round, since a town is the wider of the two.
    public func words(_ level: SearchAreaLevel) -> String? {
        switch level {
        case .nothing: nil
        case .town: town
        case .postcodeStart: postcodeStart ?? town
        }
    }

    static func cleanTown(_ text: String) -> String? {
        let name = ProfileText.oneLine(text)
        // Letters, spaces and "St. Helens", "King's Lynn", "Stoke-on-Trent". A number is part of an address.
        let allowed = CharacterSet.letters.union(CharacterSet(charactersIn: " '\u{2019}.-"))
        guard (2...40).contains(name.count), name.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return name
    }

    static func postcodeStart(_ address: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"\b([A-Z]{1,2}[0-9][A-Z0-9]?)\s*[0-9][A-Z]{2}\b"#, options: [.caseInsensitive])
        else { return nil }
        for match in regex.matches(in: address, range: NSRange(address.startIndex..., in: address)).reversed() {
            guard let range = Range(match.range(at: 1), in: address) else { continue }
            let start = address[range].uppercased()
            if SearchShield.isPostcodeArea(start) { return start }
        }
        return nil
    }

    // MARK: In a search

    static let nearMe = #"\b(?:near(?:est)?(?:\s+to)?|close\s+to|around|round|by)\s+(?:me|us|here|(?:my|our)\s+(?:house|home|area|place|town))\b|\bin\s+(?:my|our|this)\s+(?:local\s+)?(?:area|town)\b|\bnearby\b|\blocally\b"#

    /// True when the search asks for something near you.
    public static func isWanted(by query: String) -> Bool {
        query.range(of: nearMe, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The search with the area in it, after the shield passed it: "soft play near me" is "soft play
    /// near Leeds". One that keeps a health word, such as "autism friendly cinema", says the town at
    /// most, so the two together say less about anyone. Unchanged when there is nothing to say.
    public func put(in search: CleanSearch, level: SearchAreaLevel) -> CleanSearch {
        let words = SearchShield.removingHealth(from: search.text), health = words.keptDescribing || words.removed
        guard let words = self.words(health && level == .postcodeStart ? .town : level) else { return search }
        let near = "near " + words
        var done = search
        if let regex = try? NSRegularExpression(pattern: Self.nearMe, options: [.caseInsensitive]),
           let first = regex.firstMatch(in: search.text, range: NSRange(search.text.startIndex..., in: search.text)),
           let range = Range(first.range, in: search.text) {
            done.text.replaceSubrange(range, with: near)
        } else {
            done.text += " " + near
        }
        done.area = words
        return done
    }

    /// The last search with its area back as "near me", so a follow-up built on it goes through the
    /// shield as a fresh one does.
    public static func withoutArea(_ search: CleanSearch) -> String {
        guard let area = search.area else { return search.text }
        return search.text.replacingOccurrences(of: "near " + area, with: "near me")
    }

    // MARK: What's on

    /// "Search the web for National Trust events near me on Saturday 2 January", typed into Ask for
    /// you to read and send. An interest or a membership and the day, never whose it is.
    public static func whatsOn(_ interest: String, day: Date, calendar: Calendar = .current) -> String {
        let format = DateFormatter()
        format.calendar = calendar
        format.timeZone = calendar.timeZone
        format.locale = Locale(identifier: "en_GB")
        format.dateFormat = "EEEE d MMMM"
        return "Search the web for \(ProfileText.oneLine(interest)) events near me on \(format.string(from: day))"
    }
}
