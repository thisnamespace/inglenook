import Foundation

// "Something to make", "What can we make this afternoon with no mess?", "We've run out of glue" and, once something is
// chosen, "next" (Michael, 30 Dec 2026). Read by plain code, and only when every word of it is understood: "What can we
// make for tea?" is about food and goes on as before.

public struct CraftQuestion: Sendable, Hashable {
    /// Named in the question, as `FamilyProfile` ids. Empty for whoever is home.
    public var who: [UUID]
    /// "In half an hour". Nil when no time was said.
    public var minutes: Int?
    /// "With no mess". Nil when it wasn't said.
    public var mess: CraftMess?

    private static let openings = [
        "something to make", "something to make with", "something we can make", "give us something to make", "give me something to make", "find us something to make",
        "find me something to make", "suggest something to make", "what can we make", "what could we make", "what shall we make", "what can i make", "a craft", "a craft idea",
        "give us a craft", "give me a craft", "find us a craft", "suggest a craft", "an easy craft", "any craft ideas", "craft ideas", "some craft ideas", "something crafty",
        "let us make something", "lets make something", "can we make something", "what craft can we do", "what crafts can we do"
    ]
    private static let filler: Set<String> = [
        "with", "the", "for", "a", "an", "us", "and", "at", "home", "today", "now", "this", "morning", "afternoon", "evening", "kids", "children", "to", "do", "in", "please",
        "together", "from", "what", "we", "have", "got", "easy", "quick", "out", "of", "that", "is", "using", "things", "stuff", "house", "else"
    ]
    private static let times: [(words: String, minutes: Int)] = [
        ("half an hour", 30), ("an hour", 60), ("one hour", 60), ("a quarter of an hour", 15), ("ten minutes", 10), ("fifteen minutes", 15), ("twenty minutes", 20),
        ("thirty minutes", 30), ("10 minutes", 10), ("15 minutes", 15), ("20 minutes", 20), ("30 minutes", 30), ("45 minutes", 45)
    ]
    private static let messes: [(words: String, mess: CraftMess)] = [
        ("without any mess", .clean), ("without mess", .clean), ("with no mess", .clean), ("no mess", .clean), ("not messy", .clean), ("not too messy", .little),
        ("a bit messy", .little), ("really messy", .lots), ("messy", .lots)
    ]

    public static func read(_ text: String, people: [FamilyProfile] = []) -> CraftQuestion? {
        guard text.count <= 120 else { return nil }
        var line = " " + plain(text) + " "
        var minutes: Int?, mess: CraftMess?
        // The longest first, so "a quarter of an hour" isn't an hour.
        for entry in times.sorted(by: { $0.words.count > $1.words.count }) where line.contains(" \(entry.words) ") {
            minutes = minutes ?? entry.minutes
            line = line.replacingOccurrences(of: " \(entry.words) ", with: " ")
        }
        for entry in messes where line.contains(" \(entry.words) ") {
            mess = mess ?? entry.mess
            line = line.replacingOccurrences(of: " \(entry.words) ", with: " ")
        }
        line = line.trimmingCharacters(in: .whitespaces)
        guard let opening = openings.filter({ line == $0 || line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
        var who: [UUID] = []
        for word in line.dropFirst(opening.count).split(separator: " ").map(String.init) {
            if let person = people.first(where: { ([$0.name] + $0.alsoCalled).contains { ProfileText.folded($0) == word } }) {
                if !who.contains(person.id) { who.append(person.id) }
            } else if !filler.contains(word) {
                return nil
            }
        }
        return CraftQuestion(who: who, minutes: minutes, mess: mess)
    }

    /// Lower case, no punctuation, "we've" written out.
    static func plain(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "we've", with: "we have").replacingOccurrences(of: "we're", with: "we are")
            .replacingOccurrences(of: "i've", with: "i have").replacingOccurrences(of: "let's", with: "lets").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber && $0 != "-" }.joined(separator: " ")
    }
}

/// "We've run out of glue", "We've got paint again": a change to what is in. Only for things on the list, and only when
/// every one of them is known, so a sentence about food goes on as before.
public enum CraftStock: Sendable, Hashable {
    case have([CraftMaterial])
    case gone([CraftMaterial])

    public var things: [CraftMaterial] {
        switch self {
        case .have(let things), .gone(let things): things
        }
    }

    /// Flour, fruit and the like are food first. It is noted here, and the sentence still goes on to the kitchen's own
    /// list and the brain.
    public var isAboutFood: Bool { things.contains { $0.group == .kitchen } }

    private static let haveOpenings = ["we have got", "we have", "we have bought", "i have bought", "i have got", "there is", "there are"]
    private static let goneOpenings = ["we have run out of", "i have run out of", "we have ran out of", "we are out of", "we have used up", "there is no more", "there is no", "we have no more", "we have no"]

    public static func read(_ text: String) -> CraftStock? {
        guard text.count <= 120, !text.contains("?") else { return nil }
        // The commas are kept, to tell one thing from the next.
        let line = text.split(separator: ",").map { CraftQuestion.plain(String($0)) }.joined(separator: ",")
        func things(after openings: [String]) -> [CraftMaterial]? {
            guard let opening = openings.filter({ line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
            var rest = String(line.dropFirst(opening.count + 1))
            for ending in [" again", " now", " in"] where rest.hasSuffix(ending) { rest = String(rest.dropLast(ending.count)) }
            let named = rest.replacingOccurrences(of: " and ", with: ",").split(separator: ",").map { CraftMaterial.named(String($0)) }
            let known = named.compactMap { $0 }
            return known.isEmpty || known.count != named.count ? nil : known
        }
        if let gone = things(after: goneOpenings) { return .gone(gone) }
        return things(after: haveOpenings).map(CraftStock.have)
    }
}

/// What was said to the last craft offered, or to the step just read.
public enum CraftReply: Sendable, Hashable {
    case yes, another, next, again, back, stop

    private static let phrases: [CraftReply: Set<String>] = [
        .yes: ["yes", "yes please", "yeah", "yep", "ok", "okay", "sure", "that one", "make that", "make that one", "lets make that", "lets do that", "lets make it", "start", "read me the steps", "read it out"],
        .another: ["no", "another", "another one", "something else", "not that one", "what else", "anything else", "the next one"],
        .next: ["next", "next step", "done", "whats next", "what is next", "go on", "ready", "carry on", "and then"],
        .again: ["again", "say it again", "repeat", "repeat that", "say that again", "pardon", "what was that"],
        .back: ["back", "go back", "the one before", "last step", "previous"],
        .stop: ["stop", "never mind", "leave it", "no thanks", "no thank you", "not now", "that is enough", "thats enough", "we are done", "finished"]
    ]

    public static func read(_ said: String) -> CraftReply? {
        guard said.count <= 40 else { return nil }
        var line = CraftQuestion.plain(said)
        if line != "yes please", line.hasSuffix(" please") { line = String(line.dropLast(7)) }
        return phrases.first { $0.value.contains(line) }?.key
    }
}

public enum CraftWords {
    /// "Leaf crown, about 30 minutes. You need card, leaves, tape and scissors."
    public static func offer(_ idea: CraftIdea, hasSaid: Bool) -> String {
        let craft = idea.craft
        let need = craft.needWords
        var words = "\(craft.name), about \(craft.minutes) minutes. You need \(need.prefix(1).lowercased() + need.dropFirst())"
        if hasSaid, !(idea.missing.isEmpty && craft.alsoNeeds.isEmpty) { words += " " + idea.missingWords }
        return words
    }

    public static let ask = "Shall we make that, or would you like another?"
    public static let nothing = "Nothing I know fits that. Try longer, or allow a bit more mess."

    /// One step, with the safety lines said before the first.
    public static func step(_ number: Int, of craft: Craft, safety: [String] = []) -> String {
        guard craft.steps.indices.contains(number) else { return "" }
        let isLast = number == craft.steps.count - 1
        let before = number == 0 && !safety.isEmpty ? safety.joined(separator: " ") + " " : ""
        return before + (number == 0 ? "First: " : isLast ? "Last one: " : "") + craft.steps[number] + (isLast ? "" : " Say next when you're ready.")
    }

    public static func noted(_ stock: CraftStock) -> String {
        switch stock {
        case .have(let things): "Noted: you have \(Recipients.list(things.map(\.name)))."
        case .gone(let things): "Noted: no \(Recipients.list(things.map(\.name)))."
        }
    }
}
