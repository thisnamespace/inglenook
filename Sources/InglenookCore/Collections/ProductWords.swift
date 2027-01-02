import Foundation

// Which names in a collection may be looked up (Michael, 30 Dec 2026). The shield takes a school, a clinic, a club
// or a word near a family name out of a question, since there it says where the family goes or who is in it. In a
// range of toys, "Country Tree School" and "Village Clinic Nurse" are things on a shelf, and holding them back
// left them with no picture and no reason. So for the names in a collection being looked up for its own range,
// only what is the family's own is held: their names exactly, a school, club or surgery their profiles mention,
// their address and other contact details, a health word, and anything they listed in What is taken out.

extension Vault {
    /// Whether a thing's name may be looked up. As it is or not at all: nothing is swapped for a label (rule 8).
    public func productWordsAreClear(now: Date = Date(), calendar: Calendar = .current) -> @Sendable (String) -> Bool {
        var shield = appShield(now: now, calendar: calendar)
        shield.areProducts = true
        // One the family set a rule for in What is taken out keeps it.
        for kind in ShieldRules.changeable where kind != .health && shield.rules.chosen(kind) == nil { shield.rules.set(.keep, for: kind) }
        let people = webSearchPeople(query: "", now: now, calendar: calendar), places = webSearchPlaces, mentioned = placesMentioned, ready = shield
        return { words in
            guard ready.leavesAlone(words) else { return false }
            // Each word is marked as no misheard name. A name the family has is looked for first, and exactly.
            var own = PlaceWords()
            for word in SearchShield.words(in: SearchShield.normalised(words)) { own.add(word) }
            let found = SearchShield.check(words, people: people, places: places, now: now, calendar: calendar, placeWords: own)
            let may = Set(ShieldRules.changeable + [.other, .school, .club]).subtracting([.health])
            guard found.allSatisfy(may.contains) else { return false }
            let folded = " " + SearchShield.words(in: SearchShield.normalised(words)).map(SearchShield.folded).joined(separator: " ") + " "
            return !mentioned.contains { folded.contains(" \($0) ") }
        }
    }

    /// The schools, clubs and surgeries the family's profiles name, folded: "hillside primary".
    private var placesMentioned: [String] {
        let written = profiles.people.flatMap { person in
            [person.notes] + person.memberships.map(\.text) + person.likes.map(\.text) + person.access.map(\.text)
        }
        return written.flatMap { text -> [String] in
            let line = SearchShield.normalised(text)
            return SearchShield.namedPlaces(in: line).map { range, _, _ in
                SearchShield.words(in: String(line[range])).map(SearchShield.folded).joined(separator: " ")
            }
        }.filter { !$0.isEmpty }
    }
}
