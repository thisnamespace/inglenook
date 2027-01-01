import Foundation

// An answer's formatting, read by plain code: paragraphs, headings, lists, a table, a quote and code, with bold, italic,
// inline code and links. An answer still being written reads too. A link is kept only when it is an ordinary web
// address, and is opened by the person's own tap.

/// A run of words with one look.
public struct AnswerSpan: Sendable, Hashable {
    public var text: String
    public var isBold = false
    public var isItalic = false
    public var isCode = false
    public var link: String?

    public init(_ text: String, isBold: Bool = false, isItalic: Bool = false, isCode: Bool = false, link: String? = nil) {
        self.text = text
        self.isBold = isBold
        self.isItalic = isItalic
        self.isCode = isCode
        self.link = link
    }
}

/// One item of a list.
public struct AnswerItem: Sendable, Hashable {
    public var spans: [AnswerSpan]
    /// 0 for the outer list.
    public var depth: Int
    /// The number of a numbered step, or nil for a bullet.
    public var number: Int?

    public init(spans: [AnswerSpan], depth: Int = 0, number: Int? = nil) {
        self.spans = spans
        self.depth = depth
        self.number = number
    }
}

public enum AnswerBlock: Sendable, Hashable {
    case paragraph([AnswerSpan])
    case heading(Int, [AnswerSpan])
    case list([AnswerItem])
    case table(header: [[AnswerSpan]], rows: [[[AnswerSpan]]])
    case quote([AnswerSpan])
    case code(String)

    /// The block in plain words, for VoiceOver, Copy and reading aloud.
    public var plain: String {
        switch self {
        case .paragraph(let spans), .heading(_, let spans), .quote(let spans): AnswerText.words(spans)
        case .list(let items):
            items.map { item in
                String(repeating: "  ", count: item.depth) + (item.number.map { "\($0). " } ?? "\u{2022} ") + AnswerText.words(item.spans)
            }.joined(separator: "\n")
        case .table(let header, let rows):
            ([header] + rows).map { row in row.map { AnswerText.words($0) }.joined(separator: ", ") }.joined(separator: "\n")
        case .code(let text): text
        }
    }
}

public enum AnswerText {
    public static func words(_ spans: [AnswerSpan]) -> String {
        spans.map(\.text).joined()
    }

    /// The whole answer in plain words.
    /// A table as text to copy: a line for the header and one for each row, with tabs between cells, which Notes,
    /// Numbers and a spreadsheet read as columns.
    public static func tableText(header: [[AnswerSpan]], rows: [[[AnswerSpan]]]) -> String {
        ([header] + rows).map { row in row.map { words($0) }.joined(separator: "\t") }.joined(separator: "\n")
    }

    public static func plain(_ text: String) -> String {
        parse(text).map(\.plain).joined(separator: "\n\n")
    }

    public static func parse(_ text: String) -> [AnswerBlock] {
        let lines = text.replacingOccurrences(of: "\r", with: "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [AnswerBlock] = []
        var paragraph: [String] = []
        var quote: [String] = []
        var items: [AnswerItem] = []

        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(spans(paragraph.joined(separator: "\n")))) }
            if !quote.isEmpty { blocks.append(.quote(spans(quote.joined(separator: "\n")))) }
            if !items.isEmpty { blocks.append(.list(items)) }
            paragraph = []
            quote = []
            items = []
        }

        var at = 0
        while at < lines.count {
            let line = lines[at]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flush()
                var code: [String] = []
                at += 1
                while at < lines.count, !lines[at].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[at])
                    at += 1
                }
                blocks.append(.code(code.joined(separator: "\n")))
                at += 1
                continue
            }
            if trimmed.hasPrefix("|") || trimmed.contains("|") && at + 1 < lines.count && isRule(lines[at + 1]) {
                flush()
                var rows: [[[AnswerSpan]]] = []
                while at < lines.count, lines[at].contains("|") {
                    if !isRule(lines[at]) { rows.append(cells(lines[at]).map { spans($0) }) }
                    at += 1
                }
                if let header = rows.first { blocks.append(.table(header: header, rows: Array(rows.dropFirst()))) }
                continue
            }
            at += 1
            if trimmed.isEmpty {
                // A list goes on over a blank line when another item follows it.
                if items.isEmpty || at >= lines.count || item(lines[at]) == nil { flush() }
                continue
            }
            if trimmed.count >= 3, ["-", "*", "_"].contains(where: { mark in trimmed.allSatisfy { String($0) == mark } }) {
                flush()
                continue
            }
            let hashes = trimmed.prefix { $0 == "#" }.count
            if (1...6).contains(hashes), trimmed.dropFirst(hashes).first == " " {
                flush()
                blocks.append(.heading(hashes, spans(trimmed.dropFirst(hashes).trimmingCharacters(in: .whitespaces))))
                continue
            }
            if trimmed.hasPrefix(">") {
                if quote.isEmpty { flush() }
                quote.append(trimmed.dropFirst().trimmingCharacters(in: .whitespaces))
                continue
            }
            if let found = item(line) {
                if items.isEmpty { flush() }
                items.append(found)
                continue
            }
            if !items.isEmpty, line.hasPrefix(" ") {
                items[items.count - 1].spans += spans(" " + trimmed)
                continue
            }
            if paragraph.isEmpty { flush() }
            paragraph.append(trimmed)
        }
        flush()
        return blocks
    }

    private static func item(_ line: String) -> AnswerItem? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.count
        let rest = line.dropFirst(indent)
        let depth = min(indent / 2, 3)
        if let first = rest.first, "-*+\u{2022}".contains(first), rest.dropFirst().first == " " {
            return AnswerItem(spans: spans(rest.dropFirst(2).trimmingCharacters(in: .whitespaces)), depth: depth)
        }
        let digits = rest.prefix { $0.isASCII && $0.isNumber }
        let after = rest.dropFirst(digits.count)
        guard (1...3).contains(digits.count), let number = Int(digits), let mark = after.first, mark == "." || mark == ")",
              after.dropFirst().first == " " else { return nil }
        return AnswerItem(spans: spans(after.dropFirst(2).trimmingCharacters(in: .whitespaces)), depth: depth, number: number)
    }

    /// "|---|:--:|".
    private static func isRule(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.contains("-") && trimmed.contains("|") && trimmed.allSatisfy { "|-: ".contains($0) }
    }

    private static func cells(_ line: String) -> [String] {
        var trimmed = Substring(line.trimmingCharacters(in: .whitespaces))
        if trimmed.hasPrefix("|") { trimmed = trimmed.dropFirst() }
        if trimmed.hasSuffix("|") { trimmed = trimmed.dropLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Within a line

    public static func spans(_ text: String) -> [AnswerSpan] {
        inline(Array(text), AnswerSpan(""))
    }

    private static func inline(_ characters: [Character], _ style: AnswerSpan) -> [AnswerSpan] {
        var found: [AnswerSpan] = []
        var plain = ""
        func flush() {
            guard !plain.isEmpty else { return }
            var span = style
            span.text = plain
            found.append(span)
            plain = ""
        }
        func add(_ more: [AnswerSpan]) {
            flush()
            found += more
        }
        var at = 0
        let count = characters.count
        func starts(_ mark: String, at place: Int) -> Bool {
            let length = mark.count
            return place + length <= count && characters[place..<(place + length)].elementsEqual(mark)
        }
        while at < count {
            let character = characters[at]
            if character == "\\", at + 1 < count, characters[at + 1].isPunctuation || characters[at + 1].isSymbol {
                plain.append(characters[at + 1])
                at += 2
                continue
            }
            if character == "`", let end = characters[(at + 1)...].firstIndex(of: "`"), end > at + 1 {
                var span = style
                span.isCode = true
                span.text = String(characters[(at + 1)..<end])
                add([span])
                at = end + 1
                continue
            }
            if character == "[", let close = characters[at...].firstIndex(of: "]"), close + 1 < count, characters[close + 1] == "(",
               let end = characters[close...].firstIndex(of: ")") {
                var inner = style
                inner.link = web(String(characters[(close + 2)..<end]))
                add(inline(Array(characters[(at + 1)..<close]), inner))
                at = end + 1
                continue
            }
            if style.link == nil, starts("https://", at: at) || starts("http://", at: at) {
                var end = at
                while end < count, !characters[end].isWhitespace, !"<>\"|".contains(characters[end]) { end += 1 }
                while end > at, ".,;:!?)]*_".contains(characters[end - 1]) { end -= 1 }
                let address = String(characters[at..<end])
                var span = style
                span.text = address
                span.link = web(address)
                add([span])
                at = max(end, at + 1)
                continue
            }
            if character == "*" || character == "_" {
                let mark = starts(String([character, character]), at: at) ? String([character, character]) : String(character)
                let open = at + mark.count
                // "5 * 3" and "a_name" are not marks.
                let opens = open < count && !characters[open].isWhitespace
                    && !(character == "_" && at > 0 && (characters[at - 1].isLetter || characters[at - 1].isNumber))
                if opens, let end = closing(mark, in: characters, from: open + 1) {
                    var inner = style
                    if mark.count == 2 { inner.isBold = true } else { inner.isItalic = true }
                    add(inline(Array(characters[open..<end]), inner))
                    at = end + mark.count
                    continue
                }
                plain += mark
                at = open
                continue
            }
            plain.append(character)
            at += 1
        }
        flush()
        return found
    }

    private static func closing(_ mark: String, in characters: [Character], from start: Int) -> Int? {
        let wanted = Array(mark)
        var at = start
        while at + wanted.count <= characters.count {
            if characters[at..<(at + wanted.count)].elementsEqual(wanted), !characters[at - 1].isWhitespace {
                // A single star doesn't close on half of a double one.
                if wanted.count == 1, at + 1 < characters.count, characters[at + 1] == wanted[0] {
                    at += 2
                    continue
                }
                return at
            }
            at += 1
        }
        return nil
    }

    private static func web(_ address: String) -> String? {
        let address = address.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: address), ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil else { return nil }
        return address
    }
}
