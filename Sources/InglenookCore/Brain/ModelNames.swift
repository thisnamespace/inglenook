import Foundation

// A company's models by names people can read, and in an order that puts the newest first (Michael, 31 Dec 2026). A
// provider lists identifiers, "claude-opus-5-5-20270101", and two of them can read the same without their dates.

extension BrainRouting {
    /// What each of a company's models is called on screen, by identifier: "Claude Opus 5.6". Where two read the same,
    /// the one with a date or a number left out says it: "Claude Opus 5.5 (1 January 2027)". Models on the user's own
    /// computer keep the names they were given there.
    public static func names(_ models: [String], of kind: BrainKind) -> [String: String] {
        let all = Set(models)
        var names: [String: String] = [:]
        guard kind.usesYourKey else {
            for model in all { names[model] = model }
            return names
        }
        for (words, alike) in Dictionary(grouping: all, by: { readable($0) }) {
            for model in alike {
                let left = alike.count > 1 ? leftOut(of: model) : ""
                names[model] = left.isEmpty ? words : "\(words) (\(left))"
            }
        }
        // Still the same: then only the identifier tells them apart.
        for alike in Dictionary(grouping: all, by: { names[$0] ?? $0 }).values where alike.count > 1 {
            for model in alike { names[model] = model }
        }
        return names
    }

    /// One model's name, told apart from the others it is shown with.
    public static func name(_ model: String, of kind: BrainKind, among others: [String] = []) -> String {
        names(others + [model], of: kind)[model] ?? model
    }

    /// The date or number `readable` leaves out of a name: "1 January 2027", or "0613".
    private static func leftOut(of model: String) -> String {
        let plain = ModelPrices.plainName(model), undated = ModelPrices.withoutDate(plain)
        let digits = String(plain.dropFirst(undated.count).filter { $0.isNumber })
        if digits.count == 8, let year = Int(digits.prefix(4)), let month = Int(digits.dropFirst(4).prefix(2)), let day = Int(digits.suffix(2)),
           (1...12).contains(month) {
            return "\(day) \(CostDay.months[month - 1]) \(year)"
        }
        return undated.split(separator: "-").filter { part in part.count > 2 && part.allSatisfy { $0.isNumber } }.joined(separator: " ")
    }

    /// The highest version first, then by name. The same model without its date comes before the same with one. A name with
    /// no version, such as "gemini-flash-latest", comes last.
    static func newestFirst(_ models: [String]) -> [String] {
        let read = models.map { model -> (model: String, plain: String, name: String, version: [Int]) in
            let plain = ModelPrices.plainName(model), name = ModelPrices.withoutDate(plain)
            return (model, plain, name, version(name))
        }
        let sorted = read.sorted { left, right in
            if left.version != right.version { return right.version.lexicographicallyPrecedes(left.version) }
            if left.name != right.name { return left.name < right.name }
            let isDated = (left: left.plain != left.name, right: right.plain != right.name)
            if isDated.left != isDated.right { return isDated.right }
            return left.plain > right.plain
        }
        return sorted.map { $0.model }
    }

    /// "claude-opus-5-6" is 5, 6. "gpt-4o" is 4. A number of three figures or more is a date or a size, and no version.
    private static func version(_ name: String) -> [Int] {
        var found: [Int] = []
        for part in name.split(whereSeparator: { $0 == "-" || $0 == "." }) {
            if found.isEmpty {
                let digits = part.drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber })
                guard digits.count < 3, let number = Int(digits) else { continue }
                found.append(number)
                // "4o" and "o3" say theirs inside a word, and nothing after it belongs to it.
                if digits.count < part.count { break }
            } else if part.count < 3, let number = Int(part) {
                found.append(number)
            } else {
                break
            }
        }
        return found
    }
}
