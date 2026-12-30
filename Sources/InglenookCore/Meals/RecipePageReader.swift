import Foundation

// A recipe on a printed page (30 Dec 2026): from the lines of words the device read in a photo, with where each one
// is, to a name, how many it serves, the time, the ingredients and the steps. Plain code, with no brain and nothing
// sent. A page is laid out for the eye and not in reading order, so the lines are put in order first: a title across
// the top, a column of ingredients, the method beside it. What isn't sure is marked, never guessed at quietly.

/// One line of words read from a photo of a page, and how sure the device was of it.
public struct PrintedLine: Codable, Sendable, Hashable {
    public var text: String
    /// In the picture's own pixels, from the top left.
    public var box: PageBox
    public var isSure: Bool

    public init(_ text: String, box: PageBox, isSure: Bool = true) {
        self.text = text
        self.box = box
        self.isSure = isSure
    }
}

/// An ingredient or a step as it was read.
public struct ReadLine: Sendable, Hashable {
    public var text: String
    /// Hard to read, or with something in it that a recipe wouldn't say.
    public var isUnsure: Bool
}

/// What was found on one page, or on several read as one.
struct PageFindings: Sendable, Hashable {
    var title: String?
    /// The name was the biggest thing on the page, not only the first words on it.
    var isTitleClear = false
    var serves: Int?
    var minutes: Int?
    var page: Int?
    var ingredients: [ReadLine] = []
    var steps: [ReadLine] = []
    var hasTwoLists = false
}

enum RecipePageReader {
    private static let ingredientHeadings: Set<String> = ["ingredients", "you will need", "youll need", "what you need", "what youll need",
                                                          "for this recipe you will need", "shopping list"]
    private static let methodHeadings: Set<String> = ["method", "directions", "instructions", "how to make it", "how to make", "preparation", "steps", "what to do"]
    private static let endings: Set<String> = ["tip", "tips", "note", "notes", "cooks note", "cooks notes", "cooks tip", "top tip", "variation", "variations",
                                               "nutrition", "nutritional information", "per serving", "make ahead", "storage", "freezing", "leftovers"]
    /// Words a step starts with.
    private static let verbs: Set<String> = [
        "heat", "preheat", "put", "place", "mix", "stir", "add", "boil", "bring", "cook", "fry", "chop", "slice", "peel", "cut", "whisk", "beat", "pour",
        "drain", "season", "serve", "bake", "roast", "grill", "melt", "combine", "toss", "blend", "simmer", "spread", "remove", "leave", "cover", "turn",
        "meanwhile", "when", "once", "in", "for", "to", "first", "next", "tip", "using", "lay", "warm", "drop", "scatter", "spoon", "return", "wash",
        "rinse", "grease", "line", "sift", "rub", "roll", "make", "divide", "arrange", "crush", "grate", "finely", "cool", "transfer", "reduce", "finish",
        "then", "soak", "steam", "marinate", "knead", "soften", "brush", "press", "sprinkle", "strain", "mash", "check", "take", "set"
    ]
    private static let fractions = "\u{00BD}\u{00BC}\u{00BE}\u{2153}\u{2154}\u{215B}"

    // MARK: The page as a whole

    /// Reads some pages, in order, as one recipe.
    static func read(_ pages: [[PrintedLine]]) -> PageFindings {
        var found = PageFindings()
        var lines: [Placed] = []
        for (number, page) in pages.enumerated() {
            let height = usualHeight(page)
            var rest = joiningAmounts(page.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }, height)
            let top = rest.map(\.box.y).min() ?? 0, foot = rest.map(\.box.maxY).max() ?? 0
            if found.title == nil, let title = Self.title(of: rest, height) {
                found.title = sentenceCase(title.map(\.text).joined(separator: " "))
                found.isTitleClear = true
                rest.removeAll { title.contains($0) }
            }
            for line in inOrder(rest, height) {
                let isEdge = line.box.maxY <= top + height * 1.6 || line.box.y >= foot - height * 1.6
                if isEdge, let printed = pageNumber(line, among: rest, height) {
                    found.page = found.page ?? printed
                } else if isEdge, number > 0, isRunningHead(line, among: rest, height) {
                    continue
                } else {
                    lines.append(Placed(line: line, page: number, height: height))
                }
            }
        }
        sort(lines, pages: pages.count, into: &found)
        return found
    }

    /// A line in reading order, with the page it is on and the usual height of a line there.
    private struct Placed {
        var line: PrintedLine
        var page: Int
        var height: Double
        var text: String { line.text.trimmingCharacters(in: .whitespaces) }
        var box: PageBox { line.box }
    }

    private enum Part { case before, ingredients, steps, after }

    /// Goes down the lines once, taking each as part of the ingredients or of the method.
    private static func sort(_ lines: [Placed], pages: Int, into found: inout PageFindings) {
        let texts = lines.map(\.text), headed = texts.contains { methodHeadings.contains(heading($0)) }
        var part = Part.before, previous: Placed?, isNumbered = false, lists: [Int: Int] = [:]
        var opening: [Placed] = [], facts: [String] = [], skip = false

        for (index, placed) in lines.enumerated() {
            if skip {
                skip = false
                continue
            }
            let text = placed.text, folded = heading(text)
            if ingredientHeadings.contains(folded) {
                part = .ingredients
                lists[placed.page, default: 0] += 1
                previous = nil
                continue
            }
            if methodHeadings.contains(folded) {
                part = .steps
                previous = nil
                continue
            }
            if endings.contains(folded) || has(text, "^(cook.?s )?(top )?(tip|note)s?\\s*:") {
                if part != .before { part = .after }
                previous = nil
                continue
            }
            if isFact(text, inSteps: part == .steps) {
                facts.append(text)
                // "Serves" with the number under it or beside it.
                if !text.contains(where: \.isNumber), texts.indices.contains(index + 1), texts[index + 1].count < 20, texts[index + 1].first?.isNumber == true {
                    facts[facts.count - 1] += " " + texts[index + 1]
                    skip = true
                }
                previous = nil
                continue
            }
            if part == .after { continue }
            if part == .before {
                let after = texts.dropFirst(index + 1)
                if isIngredient(text), after.prefix(2).contains(where: isIngredient) {
                    part = .ingredients
                } else if step(text) != nil || startsWithVerb(text), !zip(after, after.dropFirst()).contains(where: { isIngredient($0) && isIngredient($1) }) {
                    // A page that carries on from another, with only its method on it.
                    part = .steps
                } else {
                    opening.append(placed)
                    continue
                }
            }
            if part == .ingredients {
                if step(text)?.number == 1 || !headed && isStep(text) && !isIngredient(text) {
                    part = .steps
                    previous = nil
                } else {
                    // "For the topping".
                    if has(text, "^for (the|a) ") && text.split(separator: " ").count <= 5 || text.hasSuffix(":") {
                        previous = nil
                        continue
                    }
                    if let last = previous, last.page == placed.page, !found.ingredients.isEmpty, !startsWithAmount(text), isUnfinished(last.text) {
                        found.ingredients[found.ingredients.count - 1].text += " " + text
                        if !placed.line.isSure { found.ingredients[found.ingredients.count - 1].isUnsure = true }
                    } else {
                        found.ingredients.append(ReadLine(text: text, isUnsure: !placed.line.isSure))
                    }
                    previous = placed
                    continue
                }
            }
            // The method.
            if let numbered = step(text), numbered.number == 1 && !isNumbered || numbered.number == found.steps.count + 1 || isNumbered {
                isNumbered = true
                found.steps.append(ReadLine(text: numbered.text, isUnsure: !placed.line.isSure))
            } else if has(text, "^\\d{1,2}[.)]?$") {
                // The number stands by itself, and its words follow.
                isNumbered = true
                found.steps.append(ReadLine(text: "", isUnsure: false))
            } else if startsStep(placed, after: previous, isNumbered: isNumbered) || found.steps.isEmpty {
                found.steps.append(ReadLine(text: text, isUnsure: !placed.line.isSure))
            } else {
                let last = found.steps.count - 1, so = found.steps[last].text
                // A word broken over two lines is one word again.
                if so.isEmpty {
                    found.steps[last].text = text
                } else if has(so, "[a-z]-$"), text.first?.isLowercase == true {
                    found.steps[last].text = String(so.dropLast()) + text
                } else {
                    found.steps[last].text = so + " " + text
                }
                if !placed.line.isSure { found.steps[last].isUnsure = true }
            }
            previous = placed
        }

        if found.title == nil, let first = opening.first(where: { $0.page == 0 && isName($0.text) }) { found.title = sentenceCase(first.text) }
        let short = facts + opening.map(\.text).filter { $0.count < 60 }
        found.serves = short.compactMap(Self.serves).first
        found.minutes = Self.minutes(facts)
        found.hasTwoLists = lists.values.contains { $0 > 1 }
        found.steps = found.steps.filter { !$0.text.isEmpty }.flatMap(cutToLength)
        found.ingredients = found.ingredients.map { marked($0, isIngredient: true) }
        found.steps = found.steps.map { marked($0, isIngredient: false) }
    }

    /// Whether an unnumbered line starts a new step: after a gap, or at the top of the next page, once the last ended.
    private static func startsStep(_ placed: Placed, after previous: Placed?, isNumbered: Bool) -> Bool {
        guard !isNumbered else { return false }
        guard let previous else { return true }
        guard has(previous.text, "[.!?]$") else { return false }
        return previous.page != placed.page || placed.box.y - previous.box.maxY > placed.height * 0.7
    }

    /// A step longer than a recipe holds is cut at the ends of its sentences.
    private static func cutToLength(_ step: ReadLine) -> [ReadLine] {
        guard step.text.count > Recipe.maxStepLength else { return [step] }
        var parts: [ReadLine] = [], current = ""
        for sentence in CaptureReader.lines(in: step.text) {
            if !current.isEmpty, current.count + sentence.count >= Recipe.maxStepLength {
                parts.append(ReadLine(text: current, isUnsure: step.isUnsure))
                current = ""
            }
            current += (current.isEmpty ? "" : " ") + sentence
        }
        if !current.isEmpty { parts.append(ReadLine(text: current, isUnsure: step.isUnsure)) }
        return parts
    }

    /// Marks a line with a letter where a figure should be, a stray mark, or an amount nobody cooks with.
    private static func marked(_ line: ReadLine, isIngredient: Bool) -> ReadLine {
        var line = line
        if has(line.text, "\\d[lIoO]\\d|\\b[lIO]\\d|\\d[oO]+ ?(g|ml|kg)\\b|[|\\\\~^{}<>_=]", caseMatters: true) { line.isUnsure = true }
        if isIngredient {
            guard let read = IngredientParser.ingredient(from: line.text) else { return ReadLine(text: line.text, isUnsure: true) }
            var amount = GroceryAmount()
            if let size = read.amount { amount.add(size, read.unit) }
            if amount.grams > 5_000 || amount.millilitres > 5_000 || line.text.count > 120 { line.isUnsure = true }
        }
        return line
    }

    // MARK: Reading order

    /// The usual height of a line on the page.
    static func usualHeight(_ page: [PrintedLine]) -> Double {
        let heights = page.map(\.box.height).filter { $0 > 0 }.sorted()
        return heights.isEmpty ? 1 : heights[heights.count / 2]
    }

    private static func isAmountAlone(_ text: String) -> Bool {
        has(text, "^[\\d\(fractions)][\\d\(fractions)./ \u{2013}-]*(g|kg|ml|l|tsp|tbsp|oz|lb|tins?|cloves?)?\\.?$")
    }

    /// Amounts set in a column of their own, each put back with its food: "200 g" and "rice noodles".
    private static func joiningAmounts(_ page: [PrintedLine], _ height: Double) -> [PrintedLine] {
        var lines = page
        for amount in page where isAmountAlone(amount.text) {
            guard let place = lines.firstIndex(of: amount) else { continue }
            let beside = lines.filter {
                $0 != amount && $0.box.x >= amount.box.maxX - height * 0.3 && abs($0.box.midY - amount.box.midY) < height * 0.5 && !isAmountAlone($0.text)
            }.min { $0.box.x < $1.box.x }
            guard let beside, beside.box.x - amount.box.maxX <= height * 8, let other = lines.firstIndex(of: beside) else { continue }
            let y = min(amount.box.y, beside.box.y)
            lines[place] = PrintedLine(amount.text + " " + beside.text,
                                       box: PageBox(x: amount.box.x, y: y, width: beside.box.maxX - amount.box.x,
                                                    height: max(amount.box.maxY, beside.box.maxY) - y),
                                       isSure: amount.isSure && beside.isSure)
            lines.remove(at: other)
        }
        return lines
    }

    /// The name: the biggest words on the page, over one line or two.
    private static func title(of lines: [PrintedLine], _ height: Double) -> [PrintedLine]? {
        let big = lines.filter { line in
            let folded = heading(line.text)
            return line.box.height >= height * 1.35 && line.text.filter(\.isLetter).count >= 3 && line.text.split(separator: " ").count <= 10
                && !ingredientHeadings.contains(folded) && !methodHeadings.contains(folded) && !endings.contains(folded)
        }
        guard let tallest = big.map(\.box.height).max() else { return nil }
        let near = big.filter { $0.box.height >= tallest * 0.75 }.sorted { $0.box.y < $1.box.y }
        var run: [PrintedLine] = []
        for line in near where run.last.map({ line.box.y - $0.box.maxY < tallest * 1.2 }) ?? true { run.append(line) }
        return run
    }

    /// The lines as they are read: down one column and then the next, with anything across the top or the foot in its place.
    static func inOrder(_ lines: [PrintedLine], _ height: Double, depth: Int = 0) -> [PrintedLine] {
        let down = lines.sorted { ($0.box.y, $0.box.x) < ($1.box.y, $1.box.x) }
        guard down.count >= 4, depth < 6 else { return down }
        func order(_ part: [PrintedLine]) -> [PrintedLine] { inOrder(part, height, depth: depth + 1) }
        if let gap = gutter(down, height) { return order(down.filter { $0.box.x < gap }) + order(down.filter { $0.box.x >= gap }) }
        // Where a clear band runs right across.
        var cuts: [Int] = [], reach = down[0].box.maxY
        for (index, line) in down.enumerated().dropFirst() {
            if line.box.y >= reach - height * 0.2 { cuts.append(index) }
            reach = max(reach, line.box.maxY)
        }
        if let cut = cuts.first(where: { gutter(Array(down[$0...]), height) != nil }) { return order(Array(down[..<cut])) + order(Array(down[cut...])) }
        if let cut = cuts.last(where: { gutter(Array(down[..<$0]), height) != nil }) { return order(Array(down[..<cut])) + order(Array(down[cut...])) }
        return down
    }

    /// The middle of the widest clear gap between two columns that stand side by side, or nil.
    private static func gutter(_ lines: [PrintedLine], _ height: Double) -> Double? {
        guard lines.count >= 4 else { return nil }
        let across = lines.sorted { $0.box.x < $1.box.x }
        var reach = across[0].box.maxX, best: (width: Double, at: Double)?
        for (index, line) in across.enumerated().dropFirst() {
            let width = line.box.x - reach
            if width > height * 0.6, width > best?.width ?? 0 {
                let left = across[..<index], right = across[index...]
                let top = max(left.map(\.box.y).min() ?? 0, right.map(\.box.y).min() ?? 0)
                let foot = min(left.map(\.box.maxY).max() ?? 0, right.map(\.box.maxY).max() ?? 0)
                // The numbers of the steps are not a column.
                if left.count >= 2, right.count >= 2, foot - top > height * 2, !left.allSatisfy({ isAmountAlone($0.text) }) { best = (width, reach + width / 2) }
            }
            reach = max(reach, line.box.maxX)
        }
        return best?.at
    }

    // MARK: Head and foot

    /// Clear of whatever is above and below it.
    private static func standsAlone(_ line: PrintedLine, among lines: [PrintedLine], _ height: Double) -> Bool {
        !lines.contains { $0 != line && $0.box.across(line.box) > 0 && max($0.box.y - line.box.maxY, line.box.y - $0.box.maxY) <= height * 1.2 }
    }

    /// "84", or "84 Sunday Pots" at the very top or foot.
    private static func pageNumber(_ line: PrintedLine, among lines: [PrintedLine], _ height: Double) -> Int? {
        let text = line.text.trimmingCharacters(in: .whitespaces)
        let isBare = has(text, "^\\W*\\d{1,4}\\W*$")
        guard isBare || standsAlone(line, among: lines, height) && !isFact(text, inSteps: false) && has(text, "^\\d{1,4}\\s+[^\\d]{3,40}$|^[^\\d]{3,40}\\s\\d{1,4}$")
        else { return nil }
        return Int(text.filter { $0.isASCII && $0.isNumber })
    }

    /// The book's or the chapter's name at the head of a page that carries on.
    private static func isRunningHead(_ line: PrintedLine, among lines: [PrintedLine], _ height: Double) -> Bool {
        let folded = heading(line.text)
        return line.text.split(separator: " ").count <= 4 && !has(line.text, "[.!?]$") && !isIngredient(line.text) && !ingredientHeadings.contains(folded)
            && !methodHeadings.contains(folded) && standsAlone(line, among: lines, height)
    }

    // MARK: What a line is

    private static func has(_ text: String, _ pattern: String, caseMatters: Bool = false) -> Bool {
        text.range(of: pattern, options: caseMatters ? .regularExpression : [.regularExpression, .caseInsensitive]) != nil
    }

    /// Letters and spaces only, for telling a heading.
    private static func heading(_ text: String) -> String {
        MealText.oneLine(String(MealText.folded(text).filter { $0.isLetter || $0 == " " }))
    }

    private static func firstWord(_ text: String) -> String {
        String(MealText.folded(text).prefix { $0.isLetter })
    }

    private static func startsWithVerb(_ text: String) -> Bool { text.first?.isUppercase == true && verbs.contains(firstWord(text)) && text.split(separator: " ").count >= 4 }

    /// "2 Stir in the beans", "2. Stir in the beans": the number and the words. Never "2 onions" or "2 Onions".
    private static func step(_ text: String) -> (number: Int, text: String)? {
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        guard (1...2).contains(digits.count), let number = Int(digits), number > 0 else { return nil }
        let after = text.dropFirst(digits.count)
        let mark = after.drop { $0 == " " }.first.map { ".):".contains($0) } ?? false
        let words = String(after.drop { " .):".contains($0) })
        guard mark || after.first == " ", words.first?.isUppercase == true, !words.isEmpty else { return nil }
        guard mark || verbs.contains(firstWord(words)) || words.split(separator: " ").count >= 7 else { return nil }
        return (number, words)
    }

    private static func startsWithAmount(_ text: String) -> Bool {
        has(text, "^([\\d\(fractions)]|(a|an|half|one|two|three|four|five|six) )")
    }

    private static func isIngredient(_ text: String) -> Bool {
        let words = text.split(separator: " ").count
        return words > 1 && words <= 14 && startsWithAmount(text) && step(text) == nil && (!text.hasSuffix(".") || words <= 5)
    }

    private static func isStep(_ text: String) -> Bool {
        if step(text) != nil || startsWithVerb(text) && text.split(separator: " ").count >= 5 { return true }
        return text.split(separator: " ").count >= 8 && text.first?.isUppercase == true && has(text, "[.,]$")
    }

    /// The line runs on to the next: "400 g tin butter beans," or "salt and".
    private static func isUnfinished(_ text: String) -> Bool {
        has(text, "(,|\\band|\\bor|\\bof|\\bwith)$") || text.filter { $0 == "(" }.count > text.filter { $0 == ")" }.count
    }

    private static func isName(_ text: String) -> Bool {
        (1...8).contains(text.split(separator: " ").count) && !text.hasSuffix(".") && text.filter(\.isLetter).count >= 3
    }

    /// "LEEK PIE" as "Leek pie". Anything already in small letters is left.
    private static func sentenceCase(_ text: String) -> String {
        let line = MealText.oneLine(text).trimmingCharacters(in: CharacterSet(charactersIn: " .:"))
        guard line == line.uppercased() else { return line }
        return line.prefix(1) + line.dropFirst().lowercased()
    }

    // MARK: Serves and time

    /// "Serves 4", "Prep 15 mins", "Cooking time: 40 minutes", "Ready in half an hour".
    private static func isFact(_ text: String, inSteps: Bool) -> Bool {
        guard text.count < 60 else { return false }
        let word = firstWord(text)
        if ["serves", "feeds", "serving", "servings"].contains(word) || word.hasPrefix("prep") && word != "prepare" || word == "total" { return true }
        if word == "makes" || has(text, "^cook(ing)? time") { return true }
        guard !inSteps else { return false }
        // "Cook 40 mins", never "Cook the onions".
        if has(text, "^cook(s|ing)?\\W*(\\d|$)") { return true }
        if ["takes", "ready", "time", "hands"].contains(word) {
            let words = text.split(separator: " ").count
            return !text.hasSuffix(".") && (words <= 3 || words <= 8 && text.contains(where: \.isNumber))
        }
        return ["difficulty", "kcal", "calories", "energy"].contains(word)
    }

    private static let numberWords = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "eight": 8, "ten": 10, "twelve": 12]

    /// Letters and figures apart, so "15mins" is "15" and "mins".
    private static func tokens(_ text: String) -> [String] {
        var tokens: [String] = [], current = ""
        for character in MealText.folded(text) {
            let kind = character.isLetter ? 1 : character.isASCII && character.isNumber ? 2 : 0
            let last = current.last.map { $0.isLetter ? 1 : 2 } ?? 0
            if kind != last, !current.isEmpty {
                tokens.append(current)
                current = ""
            }
            if kind != 0 { current.append(character) }
            if character == "\u{00BD}" { tokens.append("half") }
        }
        return current.isEmpty ? tokens : tokens + [current]
    }

    static func serves(_ text: String) -> Int? {
        let words = tokens(text)
        func number(_ word: String) -> Int? { (Int(word) ?? numberWords[word]).flatMap { (1...Recipe.maxServes).contains($0) ? $0 : nil } }
        for (index, word) in words.enumerated() where ["serves", "feeds", "makes", "servings", "portions"].contains(word) {
            let after = words.dropFirst(index + 1).drop { ["about", "up", "to", "around", "for"].contains($0) }
            if let found = after.first.flatMap(number) { return found }
            // "4 servings".
            if index > 0, ["servings", "portions"].contains(word), let found = number(words[index - 1]) { return found }
        }
        return nil
    }

    /// The total if it is given, or the preparation and the cooking added up. Time to chill or rest isn't counted.
    static func minutes(_ facts: [String]) -> Int? {
        enum Label { case part, total, other }
        var label: Label?, parts = 0, total = 0
        for fact in facts {
            let words = tokens(fact)
            // The label goes over to the next line only while its number is still to come.
            var index = 0, saw = false
            while index < words.count {
                let word = words[index], next = index + 1 < words.count ? words[index + 1] : ""
                var spent = 0
                if word.hasPrefix("prep") || word.hasPrefix("cook") { label = .part }
                if ["total", "ready", "takes"].contains(word) || word == "time" && label == nil { label = .total }
                if ["chill", "chilling", "rest", "resting", "marinating", "soaking", "proving", "rising", "serves", "makes"].contains(word) { label = .other }
                let isHour = ["h", "hr", "hrs", "hour", "hours"].contains(next), isMinute = ["m", "min", "mins", "minute", "minutes"].contains(next)
                if let count = Int(word), count < 1_000 {
                    if isHour {
                        spent = count * 60
                    } else if isMinute || next == "half" {
                        spent = next == "half" ? count * 60 + 30 : count
                    }
                } else if word == "an" || word == "a", isHour {
                    spent = index > 0 && words[index - 1] == "half" ? 30 : 60
                }
                if spent > 0 {
                    saw = true
                    switch label {
                    case .part: parts += spent
                    case .total: total += spent
                    case .other, nil: break
                    }
                }
                index += 1
            }
            if saw { label = nil }
        }
        let found = total > 0 ? total : parts
        return (1...1440).contains(found) ? found : nil
    }
}
