import Foundation

// Whose place a question about the weather names (Michael, 30 Dec 2026). A town in your own question is
// what you want looked up, whether or not you live there. Only two things stop it going to Apple Maps:
// a family member's name, and a street address. Then Inglenook says so and offers the weather at home. It
// never asks about a place with the place taken out.

/// What to do with a question about the weather.
public enum WeatherAsk: Sendable, Hashable {
    case look(WeatherQuestion)
    /// The place isn't sent. The question is the same one about home, for "yes".
    case held(Held, home: WeatherQuestion)

    public enum Held: Sendable, Hashable { case name(String), address }

    public static let homeInstead = "Shall I give you the weather at home instead?"

    /// What Inglenook says when it holds the place back.
    public static func words(_ held: Held) -> String {
        switch held {
        case .name(let place): "I haven't looked up \u{201C}\(place)\u{201D}, because that has a family name in it. \(homeInstead)"
        case .address: "I don't send a street address to find a place, so I haven't looked. Name the town and I will. \(homeInstead)"
        }
    }

    /// The question, or nil when it isn't plainly about the weather.
    /// - Parameters:
    ///   - people: everyone the family knows by name (`Vault.webSearchPeople`).
    ///   - area: the home area in Settings, People and invites.
    ///   - address: home as it was typed in Home, work and travel.
    public static func read(_ text: String, after last: WeatherQuestion? = nil, people: [ShieldPerson], area: String, address: String?,
                            now: Date = Date(), calendar: Calendar = .current) -> WeatherAsk? {
        let home = SearchShield.privateParts(area: area, address: address)
        if let question = WeatherQuestion.read(text, after: last, now: now, calendar: calendar) {
            guard let place = question.place, !question.isAbout(home: area, address: address) else { return .look(question) }
            var atHome = question
            atHome.place = nil
            // The family's own street is home, and its name goes nowhere.
            if isOwn(place, home) { return .look(atHome) }
            return isSomeone(place, people) ? .held(.name(place), home: atHome) : .look(question)
        }
        // "What's the weather at 14 Larch Grove?", "in LS6?": a number stops `WeatherQuestion`, so it is read
        // again without them.
        let plain = SearchShield.normalised(text)
        let (left, found) = SearchShield.removingDetails(from: plain, places: home, now: now, calendar: calendar, ownWords: true)
        guard !found.isEmpty, Set(found).isSubset(of: [.address, .postcode]),
              let question = WeatherQuestion.read(SearchShield.tidied(left), after: last, now: now, calendar: calendar), question.place == nil else { return nil }
        if home.contains(where: { isIn(plain, $0) }) { return .look(question) }
        // The first half of a postcode is an area, like a town. The rest of it goes no further.
        if !found.contains(.address), let district = SearchShield.words(in: plain).first(where: SearchShield.isPostcodeArea) {
            var there = question
            there.place = district.uppercased()
            return .look(there)
        }
        return .held(.address, home: question)
    }

    /// True for "Sam", "Grandad James" and "Sam's party", and not for King's Lynn when someone is called Lynn.
    static func isSomeone(_ place: String, _ people: [ShieldPerson]) -> Bool {
        let words = SearchShield.words(in: SearchShield.normalised(place))
        let names = Set(SearchShield.nameEntries(people).flatMap(\.words))
        guard !names.isEmpty else { return false }
        if words.allSatisfy({ names.contains(SearchShield.folded($0)) }) { return true }
        return words.contains { word in
            let (name, owns) = SearchShield.stripPossessive(word, allowBareS: false)
            return owns && names.contains(SearchShield.folded(name))
        }
    }

    private static func isOwn(_ place: String, _ home: [String]) -> Bool {
        home.contains { part in
            let street = part.drop { $0.isNumber || $0 == " " }
            return [part, String(street)].contains { SearchShield.folded($0) == SearchShield.folded(place) }
        }
    }

    private static func isIn(_ text: String, _ part: String) -> Bool {
        text.range(of: #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: SearchShield.normalised(part)) + #"(?![\p{L}\p{N}])"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }
}

extension SearchShield {
    /// Counties and countries an address may end with, so "Thornbury, Kent" is known to be a town.
    static let counties: Set<String> = Set("""
    bedfordshire|berkshire|bristol|buckinghamshire|cambridgeshire|cheshire|cornwall|county durham|cumbria|derbyshire|devon|dorset|durham|\
    east sussex|east yorkshire|essex|gloucestershire|greater london|greater manchester|hampshire|herefordshire|hertfordshire|isle of wight|\
    kent|lancashire|leicestershire|lincolnshire|merseyside|middlesex|norfolk|north yorkshire|northamptonshire|northumberland|nottinghamshire|\
    oxfordshire|rutland|shropshire|somerset|south yorkshire|staffordshire|suffolk|surrey|sussex|tyne and wear|warwickshire|west midlands|\
    west sussex|west yorkshire|wiltshire|worcestershire|yorkshire|aberdeenshire|angus|argyll|ayrshire|fife|highland|lanarkshire|\
    clwyd|dyfed|glamorgan|gwent|gwynedd|pembrokeshire|powys|county antrim|county armagh|county down|county fermanagh|county londonderry|\
    county tyrone|england|scotland|wales|northern ireland|uk|united kingdom|great britain
    """.split(separator: "|").map(String.init))

    /// Home's town, as it was typed: the home area, or the first part of the address that isn't the house,
    /// the street or the postcode. Nil when neither says one.
    static func homeTowns(area: String, address: String?) -> [String] {
        let kept = Set(privateParts(area: area, address: address).map(folded))
        func towns(_ text: String) -> [String] {
            text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !kept.contains(folded($0)) && !isHouseOrCode($0) && !counties.contains(folded($0)) }
        }
        let typed = address.flatMap { $0.hasPrefix("Where I was") ? nil : $0 } ?? ""
        return [towns(area).first, towns(typed).first].compactMap { $0 }
    }
}
