import Foundation

/// What a friend is called, out of what was said when asked. A child asked for a name often tells you all about them:
/// "His name is Pluto and he is a snowman". Put in place of "Friend A", all of that would be in every line of a story.
/// What was said is kept as it was. This only finds the name in it, and makes none up.
enum StoryName {
    static let mostWords = 4, mostLetters = 40

    static func from(_ said: String) -> String {
        let all = StoryText.oneLine(said)
        guard !all.isEmpty else { return said }
        for asked in told {
            guard let found = all.range(of: asked, options: [.regularExpression, .caseInsensitive]) else { continue }
            let name = start(of: String(all[found.upperBound...]))
            if !name.isEmpty { return name }
        }
        // Short enough to be a name, and nothing but one.
        if all.count <= mostLetters, words(all).count <= mostWords + 1, all.range(of: #"(?i)\b(?:is|was|has|lives)\b|[,;:]"#, options: .regularExpression) == nil {
            return trimmed(all)
        }
        let name = start(of: all)
        return name.isEmpty ? trimmed(words(all).prefix(mostWords).joined(separator: " ")) : name
    }

    private static let told = [#"\bnames? (?:is|was|are|will be)\s+"#, #"\bnamed\s+"#, #"\b(?:is|are|was|am|be|we|'s|\x{2019}s|'re|\x{2019}re) (?:call(?:ed|s)?)(?: (?:him|her|it|them))?\s+"#,
                               #"\b(?:call|calls|called) (?:him|her|it|them)\s+"#, #"^called\s+"#]

    /// As far as the name goes: up to a full stop or comma, or a word that starts to say what they are.
    private static func start(of text: String) -> String {
        let end = text.range(of: #"(?i)[.,;:!?(]|\s(?:and (?:he|she|they|it|his|her|their|has|is|lives|likes|wears)\b|is|was|are|has|have|who|that|which|with|because|but|he|she|they|it|his|her|their|lives|likes|wears)\b|\s[-\x{2013}\x{2014}]\s"#, options: .regularExpression)
        let name = words(String(text[..<(end?.lowerBound ?? text.endIndex)]))
        guard name.count > mostWords || name.joined(separator: " ").count > mostLetters else { return trimmed(name.joined(separator: " ")) }
        // Still long: the words with a capital at the start of it.
        return trimmed(name.prefix(mostWords).prefix { $0.first?.isUppercase == true }.joined(separator: " "))
    }

    private static func words(_ text: String) -> [Substring] { text.split(separator: " ") }

    private static func trimmed(_ text: String) -> String { String(text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:!\"\u{201C}\u{201D}")).prefix(mostLetters)).trimmingCharacters(in: .whitespaces) }
}
