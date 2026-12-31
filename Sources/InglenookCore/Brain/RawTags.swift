import Foundation

/// What a model copies out of its own instructions into words for a person: an action's id ("[reminders.create]"), the
/// name of a part of its answer ("[memories]"), and an event's or a reminder's identifier ("[calendar 72B5F8D2-...]").
/// None of them means anything to a person, so they come out of every answer and every skill, whoever wrote it and
/// whenever it was kept. Ordinary words in brackets stay.
public enum RawTags {
    private static let actions = Dictionary(ToolDescriptor.all.map { ($0.id, $0.summary) }, uniquingKeysWith: { first, _ in first })
    private static let sources = Set(ConnectorID.allCases.map(\.rawValue))
    /// "calendar" and "create" in "calendar.create", with what models make up in their place.
    private static let subjects = sources.union(ToolDescriptor.all.map { part(0, of: $0.id) }).union(["events", "tasks", "files", "skills"])
    private static let verbs = Set(ToolDescriptor.all.map { part(1, of: $0.id) })
        .union(["run", "read", "list", "find", "get", "search", "check", "add", "remove", "save", "view", "query", "show", "send", "notify", "schedule"])
    /// The parts of `BrainReply`, as the model is told of them.
    private static let parts: Set<String> = ["reply", "actions", "skills", "memories", "mentions"]

    private static let uuid = "[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}"

    /// The words without any of them. Text that has none comes back exactly as it was.
    public static func removed(from text: String) -> String {
        // Not a link's words, as in "[Swimming](https://example.com)".
        var out = replacing(#"`?\[[^\[\]\n]{1,300}\]`?(?!\()"#, in: text) { isTag($0, isSquare: true) ? "" : nil }
        out = replacing(#"\([^()\n]{1,300}\)"#, in: out) { isTag($0, isSquare: false) ? "" : nil }
        // An identifier left in the open, with whatever hangs on the end of it. Not part of an address.
        out = replacing("(?<![\\w/=-])\(uuid)(?:[:/#][^\\s\\]),;]*[^\\s\\]),;.!?:])?", in: out) { _ in "" }
        // An action's id in the open reads as what it does.
        out = replacing(#"(?<![\w.@/-])`?[a-z][A-Za-z]*\.[a-z][A-Za-z]*`?(?![\w@/-]|\.\w)"#, in: out) { found in
            let id = found.trimmingCharacters(in: CharacterSet(charactersIn: "`"))
            if let summary = actions[id] { return String(summary.prefix(1)).lowercased() + String(summary.dropFirst()) }
            return isAction(id) ? "" : nil
        }
        guard out != text else { return text }
        // What stood after a tag at the start of a line: ": Post a letter".
        out = out.replacingOccurrences(of: #"(?m)^[ \t]*[:,;][ \t]*"#, with: "", options: .regularExpression)
        return BrainReply.tidied(out)
    }

    /// Whether some words name an action by its id that Inglenook doesn't have, such as "calendar.run".
    static func namesUnknownAction(_ text: String) -> Bool {
        var found = false
        _ = replacing(#"(?<![\w.@/-])[a-z][A-Za-z]*\.[a-z][A-Za-z]*(?![\w@/-]|\.\w)"#, in: text) { id in
            if actions[id] == nil, isAction(id) { found = true }
            return nil
        }
        return found
    }

    /// Whether what is in some brackets is a tag and not words.
    private static func isTag(_ bracketed: String, isSquare: Bool) -> Bool {
        let words = bracketed.trimmingCharacters(in: CharacterSet(charactersIn: "`[]() ")).split(separator: " ").map(String.init)
        guard let start = words.first else { return false }
        // One among other words goes by itself, and the words stay.
        if words.count <= 3, bracketed.range(of: uuid, options: .regularExpression) != nil { return true }
        let first = start.trimmingCharacters(in: CharacterSet(charactersIn: ":,"))
        if actions[first] != nil || isAction(first) { return isSquare || words.count == 1 }
        guard isSquare else { return false }
        if parts.contains(first) { return words.count == 1 || start.hasSuffix(":") }
        // "[calendar]" or "[calendar E1]", and not "[family only]".
        return sources.contains(first) && (words.count == 1 || words.dropFirst().contains { $0.contains(where: \.isNumber) })
    }

    /// Whether it has the shape of an action's id, whether or not there is one: "calendar.run".
    private static func isAction(_ word: String) -> Bool {
        let subject = part(0, of: word), verb = part(1, of: word)
        return word == subject + "." + verb && subjects.contains(subject) && verbs.contains(verb)
    }

    private static func part(_ place: Int, of id: String) -> String {
        let parts = id.split(separator: ".", omittingEmptySubsequences: false)
        return parts.indices.contains(place) ? String(parts[place]) : ""
    }

    /// Each match changed to what `change` says, or left as it is where it says nil.
    private static func replacing(_ pattern: String, in text: String, with change: (String) -> String?) -> String {
        var out = "", place = text.startIndex
        while place < text.endIndex, let found = text.range(of: pattern, options: .regularExpression, range: place..<text.endIndex), !found.isEmpty {
            let match = String(text[found])
            out += text[place..<found.lowerBound]
            out += change(match) ?? match
            place = found.upperBound
        }
        return out + text[place...]
    }
}
