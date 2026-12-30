import Foundation

// The words on a day out's card, what is said aloud, and what goes into the calendar (Michael, 30 Dec 2026).

public enum DayOutWords {
    /// "Leave at 09:45, arrive 10:30. Lunch at 12:30. Home by 15:30."
    public static func order(_ times: DayOutTimes, calendar: Calendar) -> String {
        func at(_ date: Date) -> String { BriefingBuilder.time(date, calendar) }
        let lunch = times.lunch.map { "Lunch at \(at($0))." } ?? times.lunchNote.map { "\($0)." }
        return ["Leave at \(at(times.leave)), arrive \(at(times.arrive)).", lunch, "Home by \(at(times.home))."].compactMap { $0 }.joined(separator: " ")
    }

    /// Where to park, or why nothing is said. Only for a car.
    public static func parking(_ day: DayOut) -> String? {
        guard day.mode == .driving, let parking = day.parking else { return nil }
        guard let first = parking.first else { return "Apple Maps shows no car park close by. Look before you go." }
        let walk = walkWords(first)
        let others = parking.dropFirst().map { "\($0.name), \(walkWords($0))" }
        let own = first.isItsOwn ? "Its own car park, \(walk)." : "\(first.name), \(walk)."
        return own + (others.isEmpty ? "" : " Or " + others.joined(separator: "; ") + ".") + " Check the charge."
    }

    static func walkWords(_ place: NearPlace) -> String { "about \(place.walkMinutes) \(place.walkMinutes == 1 ? "minute's" : "minutes'") walk" }

    /// Two or three places to eat, a picnic when the weather suits, and what can't be known about allergies.
    public static func food(_ day: DayOut) -> [String] {
        guard let food = day.food else { return [] }
        var lines: [String] = []
        if food.isEmpty {
            lines.append("Apple Maps shows nowhere to eat close by" + (day.suitsAPicnic ? ". Take a picnic." : ". Take something with you."))
        } else {
            lines.append(food.map { "\($0.name), \(walkWords($0))" }.joined(separator: "; ") + ".")
            if day.suitsAPicnic { lines.append("Or take a picnic: it should be dry and \(day.weather.day.map { "\($0.high)°" } ?? "mild").") }
        }
        let allergies = unique(day.going.flatMap(\.allergies).map(\.text))
        if !allergies.isEmpty { lines.append("Allergies going: \(Recipients.list(allergies)). Inglenook can't check a menu, so ask before anyone eats.") }
        return lines
    }

    public static func weather(_ day: DayOut) -> String? {
        switch day.weather {
        case .off: nil
        case .tooFar: "It's too far ahead for a forecast."
        case .unknown: "Apple Weather didn't answer."
        case .day(let weather): "\(weather.words), \(weather.short)."
        }
    }

    /// "If it rains: Sample Museum, 10 minutes away."
    public static func wetDay(_ day: DayOut) -> String? {
        day.ifWet.map { "If it rains: \($0.place.name), \($0.minutes) \($0.minutes == 1 ? "minute" : "minutes") away." }
    }

    /// What it costs while nothing has been found: only what the kind of place says.
    public static func costUnknown(_ day: DayOut) -> String {
        if let covered = membership(day) { return covered }
        guard day.place.kind.usuallyFree else { return "Inglenook doesn't know what it costs." }
        return "Usually free to go in." + (day.mode == .driving ? " Check the parking charge." : "")
    }

    /// A membership whose name is in the place's own name or web address: "National Trust" for nationaltrust.org.uk.
    /// Only the people who have it are said to be covered.
    public static func membership(_ day: DayOut) -> String? {
        let covered = members(day)
        guard let tag = covered.first?.tag else { return nil }
        let who = covered.map(\.person)
        return who.count == day.going.count ? "Usually free with your \(tag) membership."
            : "\(Recipients.list(who.map(\.name))) usually \(who.count == 1 ? "goes" : "go") free with \(tag) membership."
    }

    static func members(_ day: DayOut) -> [(person: FamilyProfile, tag: String)] {
        let place = OutingPlace.key(day.place.name), host = day.site?.host.map { OutingPlace.key($0) } ?? ""
        return day.going.compactMap { person in
            person.memberships.first { tag in
                let key = OutingPlace.key(tag.text)
                return key.count >= 5 && (place.contains(key) || host.contains(key))
            }.map { (person: person, tag: $0.text) }
        }
    }

    // MARK: Aloud

    /// Two sentences about one day, and nothing from the calendar: somebody else may be in the room.
    public static func spoken(_ day: DayOut, calendar: Calendar) -> String {
        func at(_ date: Date) -> String { BriefingBuilder.time(date, calendar) }
        let why = day.reasons.first { $0.contains(" likes ") || $0.contains(" loved ") }.map { ", because \($0)" } ?? ""
        var second = "Leave at \(at(day.times.leave))"
        if let lunch = day.times.lunch { second += ", lunch at \(at(lunch))" }
        second += " and home by \(at(day.times.home))"
        if let weather = day.weather.day { second += weather.rainChance >= 50 ? ", but rain is likely" : ", and it looks \(weather.rainChance < 30 ? "dry" : "fair") at \(weather.high) degrees" }
        return "\(day.place.name), \(day.mode.words(day.minutes))\(why). \(second)."
    }

    public static let ask = "Shall I plan that one, or would you like to hear the next?"
    public static let askLast = "That's the last one. Shall I plan it?"
    public static let nothing = "Nothing fits that time and distance. Try a longer day, or ask for something small."

    // MARK: In the calendar

    /// What goes in the event's notes: when to leave, where to park and eat, and what to bring. Never who is
    /// going, an allergy or a price, since a calendar may be shared.
    public static func notes(_ day: DayOut, pack: [String], calendar: Calendar) -> String {
        var lines = ["Leave at \(BriefingBuilder.time(day.times.leave, calendar)), \(day.mode.words(day.minutes))."]
        if day.mode == .driving, let car = day.parking?.first { lines.append("Park: \(car.name).") }
        if let lunch = day.times.lunch {
            let names = (day.food ?? []).map(\.name)
            lines.append("Lunch at \(BriefingBuilder.time(lunch, calendar))" + (names.isEmpty ? "." : ": \(names.joined(separator: ", or "))."))
        }
        if let wet = wetDay(day) { lines.append(wet) }
        if !pack.isEmpty { lines.append("Bring: \(pack.joined(separator: ", ")).") }
        if let site = day.site { lines.append(site.absoluteString) }
        return lines.joined(separator: "\n")
    }

    static func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { seen.insert(ProfileText.folded($0)).inserted }
    }
}
