import Foundation

/// Whether a page's own words show a maker's number beside a thing's name. A wrong number answers "has she
/// got this?" wrongly in a shop, so one is kept only when this says so, and never on an AI's word (Michael,
/// 30 Dec 2026). The same idea as `WebSearch.checkedPrice`, and stricter.
public enum NumberCheck {
    /// The furthest a number may stand from the name, in words.
    static let near = 5

    /// True when, in every sentence or line with the name in it, the nearest number is this one. Another number
    /// as near on the other side leaves it open which is whose, and that is a no.
    public static func shows(_ number: ProductCode, beside name: String, in text: String) -> Bool {
        let wanted = tokens(name), code = bare(number.value)
        guard !wanted.isEmpty else { return false }
        var text = text
        for end in [". ", "! ", "? ", "|", ";", "\u{2022}"] { text = text.replacingOccurrences(of: end, with: "\n") }
        var shown = false
        for line in text.split(whereSeparator: \.isNewline) {
            let words = tokens(String(line))
            guard words.count > wanted.count else { continue }
            for start in 0...(words.count - wanted.count) where Array(words[start..<(start + wanted.count)]) == wanted {
                let end = start + wanted.count
                var nearest: [Int: Set<String>] = [:]
                for step in 1...near {
                    for index in [start - step, end + step - 1] where words.indices.contains(index) && !isPrice(words[index])
                        && (bare(words[index]) == code || isNumber(words[index])) {
                        nearest[step, default: []].insert(bare(words[index]))
                    }
                }
                guard let first = nearest.keys.min() else { continue }
                guard nearest[first] == [code] else { return false }
                shown = true
            }
        }
        return shown
    }

    /// Words and codes in lower case, each without the punctuation round it: "FS-53", "25/165", "£12.99".
    static func tokens(_ text: String) -> [String] {
        ProfileText.folded(text).split { !$0.isLetter && !$0.isNumber && !"-/.£$€".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-/.")) }
            .filter { !$0.isEmpty }
    }

    /// Something that could be another maker's number: not a year, and not a lone digit.
    private static func isNumber(_ token: String) -> Bool {
        token.count > 1 && token.contains(where: \.isNumber) && token.range(of: #"^(?:19|20)\d{2}$"#, options: .regularExpression) == nil
    }

    /// "£41.01", or "41.01": never 4101.
    private static func isPrice(_ token: String) -> Bool {
        token.contains { "£$€".contains($0) } || token.range(of: #"^\d+\.\d{2}$"#, options: .regularExpression) != nil
    }

    /// The words without any price in them.
    static func withoutPrices(_ text: String) -> String {
        text.replacingOccurrences(of: #"[£$€]\s?\d[\d,]*(?:\.\d{2})?|\b\d+\.\d{2}\b"#, with: " ", options: .regularExpression)
    }

    /// "fs53" for "FS-53", so the two ways of writing one are the same.
    static func bare(_ code: String) -> String { code.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "/" } }

    /// Whether these are two different maker's numbers. Many shops put a number of their own, or the barcode, where
    /// the maker's belongs, so only one written the same way says it is another thing: "4120" and "4199", and not
    /// "4101" and "88123-A", "TR4101" or "5012345641012".
    static func differs(_ a: String, from b: String) -> Bool {
        let a = bare(a), b = bare(b)
        func shape(_ code: String) -> String { String(code.map { $0.isNumber ? "9" : $0.isLetter ? "a" : $0 }) }
        return a != b && shape(a) == shape(b)
    }
}
