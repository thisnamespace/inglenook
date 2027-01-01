import Foundation

// An answer as a document to save: a title, then the same pieces the screen shows, in the same order. The PDF and the
// Word file are both made from this, on the device, by plain code. Nothing here is kept or sent.

public struct AnswerDocument: Sendable, Hashable {
    /// The heading the answer opens with, or the question when it opens with something else.
    public let title: String
    /// The rest of the answer. The heading used as the title isn't said twice.
    public let blocks: [AnswerBlock]
    /// The same words as they were written, with their marks, for a Markdown file.
    public let text: String

    /// A table wider than this has no room for its words on A4, so each of its rows is written as a line.
    static let mostColumns = 14
    private static let longestTitle = 120

    public init(answer: String, question: String) {
        var blocks = AnswerText.parse(answer)
        var title = ""
        if case .heading(_, let spans)? = blocks.first {
            title = Self.oneLine(AnswerText.words(spans))
            if !title.isEmpty { blocks.removeFirst() }
        }
        if title.isEmpty {
            title = Self.oneLine(question)
            if title.count > Self.longestTitle { title = title.prefix(Self.longestTitle).trimmingCharacters(in: .whitespaces) + "\u{2026}" }
        }
        self.title = title.isEmpty ? "Answer" : title
        self.blocks = blocks.flatMap(Self.fitted)
        text = Self.words(under: answer)
    }

    /// A document the person has gone over: their own title and words, with the same marks an answer has.
    public init(title: String, text: String) {
        let title = Self.oneLine(title)
        self.title = title.isEmpty ? "Document" : String(title.prefix(Self.longestTitle))
        self.text = text
        blocks = AnswerText.parse(text).flatMap(Self.fitted)
    }

    /// What the boxes start with: the title an answer would be saved under, and the rest of it as it was written.
    public static func draft(answer: String, question: String) -> (title: String, text: String) {
        let whole = AnswerDocument(answer: answer, question: question)
        return (whole.title, whole.text)
    }

    private static func words(under answer: String) -> String {
        var lines = answer.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false)
        // The heading it opens with is the title, so it isn't in the words as well.
        if case .heading(_, let spans)? = AnswerText.parse(answer).first, !oneLine(AnswerText.words(spans)).isEmpty, !lines.isEmpty { lines.removeFirst() }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The title as a heading and the words as they are, in UTF-8.
    public static func markdown(title: String, text: String) -> Data {
        Data("# \(oneLine(title))\n\n\(text.trimmingCharacters(in: .whitespacesAndNewlines))\n".utf8)
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The title as a file's name, with no ending: letters, numbers, spaces, hyphens and apostrophes only.
    public var fileName: String {
        let kept = title.map { letter -> Character in
            letter.isLetter || letter.isNumber || "-'\u{2019}".contains(letter) ? letter : " "
        }
        var name = String(Self.oneLine(String(kept)).prefix(60))
        // A file's name has a limit in bytes, and some letters take several.
        while name.utf8.count > 180 { name.removeLast() }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Answer" : name
    }

    private static func fitted(_ block: AnswerBlock) -> [AnswerBlock] {
        guard case .table(let header, let rows) = block, columns(header: header, rows: rows) > mostColumns else { return [block] }
        return ([header] + rows).map { row -> AnswerBlock in
            .paragraph(row.enumerated().flatMap { index, cell -> [AnswerSpan] in index == 0 ? cell : [AnswerSpan(", ")] + cell })
        }
    }

    /// How many columns a table needs: an answer's rows aren't always the same length.
    public static func columns(header: [[AnswerSpan]], rows: [[[AnswerSpan]]]) -> Int {
        ([header] + rows).map(\.count).max() ?? 0
    }

    /// Words as they go on paper, where a link can't be tapped: its words, then its address in brackets. A link whose
    /// words are the address already is written once.
    public static func written(_ spans: [AnswerSpan]) -> [AnswerSpan] {
        var all: [AnswerSpan] = []
        var said = ""
        for (index, span) in spans.enumerated() {
            var plain = span
            plain.link = nil
            all.append(plain)
            guard let link = span.link else { continue }
            said += span.text
            // One link can be several runs, when some of its words are bold.
            if index + 1 < spans.count, spans[index + 1].link == link { continue }
            if said != link { all.append(AnswerSpan(" (\(link))")) }
            said = ""
        }
        return all
    }

    /// How wide each column of a table is drawn. Each is as wide as its longest cell where they all fit. Where they
    /// don't, the narrow ones keep that width and the wide ones share what is left, and wrap.
    /// - Parameters:
    ///   - natural: the width each column would take with nothing wrapped.
    ///   - total: the room there is for all of them.
    public static func columnWidths(natural: [Double], total: Double) -> [Double] {
        guard !natural.isEmpty, natural.reduce(0, +) > total else { return natural }
        let share = total / Double(natural.count)
        let narrow = natural.filter { $0 <= share }
        let wide = (total - narrow.reduce(0, +)) / Double(max(natural.count - narrow.count, 1))
        return natural.map { $0 <= share ? $0 : wide }
    }
}
