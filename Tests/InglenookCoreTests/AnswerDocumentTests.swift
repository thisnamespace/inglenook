import Foundation
import Testing
#if canImport(FoundationXML)
import FoundationXML
#endif
@testable import InglenookCore

@Suite("An answer saved as a document")
struct AnswerDocumentTests {
    private static let answer = """
    # Lemon drizzle cake

    Mix **butter** and *sugar* & eggs. See [the recipe](https://example.com/cake?a=1&b=2).

    - Flour
      - Self-raising
    - Eggs

    1. Heat the oven
    2. Mix

    Then later:

    5. Cool
    6. Ice

    | Size | Time |
    |---|---|
    | Small | 30 min |
    | Large |

    > Best eaten warm

    ```
    a < b
    \tc
    ```
    """

    private func part(_ name: String, of document: AnswerDocument) throws -> String {
        let part = try #require(AnswerWord.parts(document).first { $0.name == name })
        return String(decoding: part.data, as: UTF8.self)
    }

    // MARK: The title and the file's name

    @Test("The heading an answer opens with is its title, and isn't said twice")
    func headingIsTheTitle() {
        let document = AnswerDocument(answer: Self.answer, question: "How do I make a cake?")
        #expect(document.title == "Lemon drizzle cake")
        #expect(!document.blocks.contains { if case .heading = $0 { true } else { false } })
    }

    @Test("With no heading the question is the title, on one line and cut when it is long")
    func questionIsTheTitle() {
        #expect(AnswerDocument(answer: "Yes.", question: "Is it\n open?").title == "Is it open?")
        #expect(AnswerDocument(answer: "Yes.", question: "  ").title == "Answer")
        let long = AnswerDocument(answer: "Yes.", question: String(repeating: "word ", count: 80)).title
        #expect(long.count <= 121)
        #expect(long.hasSuffix("\u{2026}"))
    }

    @Test("A file's name has nothing in it that a folder could be read from", arguments: [
        ("../../etc/passwd", "etc passwd"), ("What's 1/2 of 3?", "What's 1 2 of 3"), (".hidden", "hidden"), ("???", "Answer")
    ])
    func fileName(question: String, name: String) {
        #expect(AnswerDocument(answer: "Yes.", question: question).fileName == name)
    }

    @Test("A name in letters that take several bytes still fits")
    func longName() {
        let name = AnswerDocument(answer: "Yes.", question: String(repeating: "\u{6F22}", count: 100)).fileName
        #expect(name.utf8.count <= 180)
        #expect(!name.isEmpty)
    }

    @Test("A Markdown file keeps tables and headings as they were written")
    func markdownKeepsTablesAndHeadings() {
        let document = AnswerDocument(answer: "# Cake\n\n## Method\n\n| Size | Time |\n|---|---|\n| Small | 30 min |", question: "?")
        let file = String(decoding: AnswerDocument.markdown(title: document.title, text: document.text), as: UTF8.self)
        #expect(file == "# Cake\n\n## Method\n\n| Size | Time |\n|---|---|\n| Small | 30 min |\n")
    }

    // MARK: What goes on paper

    @Test("A link is written out once, however many runs its words are in")
    func links() {
        func written(_ text: String) -> String { AnswerText.words(AnswerDocument.written(AnswerText.spans(text))) }
        #expect(written("See [the recipe](https://example.com/a) now") == "See the recipe (https://example.com/a) now")
        #expect(written("See [the **best** recipe](https://example.com/a)") == "See the best recipe (https://example.com/a)")
        #expect(written("See https://example.com/a") == "See https://example.com/a")
    }

    @Test("A table too wide for the page becomes lines, and keeps every word")
    func wideTable() {
        let row = "|" + (1...20).map { "c\($0)" }.joined(separator: "|") + "|"
        let document = AnswerDocument(answer: "\(row)\n|" + String(repeating: "---|", count: 20) + "\n\(row)", question: "Q")
        #expect(document.blocks.count == 2)
        #expect(document.blocks.allSatisfy { $0.plain.contains("c1, c2") && $0.plain.hasSuffix("c20") })
    }

    @Test("Columns keep their width where they fit, and never take more than there is")
    func widths() {
        #expect(AnswerDocument.columnWidths(natural: [10, 20], total: 100) == [10, 20])
        #expect(AnswerDocument.columnWidths(natural: [10, 200, 300], total: 100) == [10, 45, 45])
        #expect(AnswerDocument.columnWidths(natural: [], total: 100).isEmpty)
    }

    // MARK: Word

    @Test("Every part of a Word file is well-formed XML")
    func wellFormed() throws {
        let nasty = Self.answer + "\n\nOdd: \u{0}\u{8}\u{1F}\u{FFFE} ]]> <script> \"quoted\" 'single' \u{1F370}"
        for part in AnswerWord.parts(AnswerDocument(answer: nasty, question: "Q")) {
            #expect(XMLParser(data: part.data).parse(), "\(part.name) doesn't parse")
        }
    }

    @Test("Headings, bold, a table's header and new lines are Word's own")
    func looks() throws {
        let words = try part("word/document.xml", of: AnswerDocument(answer: Self.answer + "\n\n## More\n", question: "Q"))
        #expect(words.contains(#"<w:pStyle w:val="Title"/>"#))
        #expect(words.contains(#"<w:pStyle w:val="Heading2"/>"#))
        #expect(words.contains(#"<w:b/><w:bCs/></w:rPr><w:t xml:space="preserve">butter</w:t>"#))
        #expect(words.contains("<w:tblHeader/>"))
        #expect(words.contains("a &lt; b</w:t><w:br/>"))
        #expect(words.contains("<w:tab/>"))
        #expect(words.contains("example.com/cake?a=1&amp;b=2"))
    }

    @Test("A short row still has a cell for every column")
    func shortRow() throws {
        let words = try part("word/document.xml", of: AnswerDocument(answer: Self.answer, question: "Q"))
        #expect(words.components(separatedBy: "<w:tc>").count - 1 == 6)
    }

    @Test("Each run of numbers starts where it does on the screen")
    func numbers() throws {
        let document = AnswerDocument(answer: Self.answer, question: "Q")
        let numbering = try part("word/numbering.xml", of: document)
        #expect(numbering.contains(#"<w:start w:val="5"/>"#))
        #expect(numbering.components(separatedBy: "<w:num ").count - 1 == 3)
        let words = try part("word/document.xml", of: document)
        #expect(words.components(separatedBy: #"<w:numId w:val="2"/>"#).count - 1 == 2)
        #expect(words.components(separatedBy: #"<w:numId w:val="3"/>"#).count - 1 == 2)
    }

    @Test("The file says nothing of who made it, in what or when")
    func saysNothingElse() {
        let document = AnswerDocument(answer: Self.answer, question: "How do I make a cake for Ella?")
        #expect(AnswerWord.file(document) == AnswerWord.file(document))
        #expect(!AnswerWord.parts(document).contains { $0.name.hasPrefix("docProps") })
        let all = AnswerWord.parts(document).map { String(decoding: $0.data, as: UTF8.self) }.joined()
        #expect(!all.contains("Inglenook"))
        // The question isn't in it when the answer has a heading of its own.
        #expect(!all.contains("Ella"))
    }

    // MARK: The ZIP it is in

    @Test("The checksum is the one every ZIP uses")
    func checksum() {
        #expect(StoredZip.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(StoredZip.crc32(Data()) == 0)
    }

    @Test("The directory at the end points at each part")
    func directory() {
        let parts = [StoredZip.Part(name: "a.txt", data: Data("one".utf8)), StoredZip.Part(name: "b/c.txt", data: Data("three".utf8))]
        let file = [UInt8](StoredZip.data(parts))
        func number(_ at: Int, _ bytes: Int) -> Int { (0..<bytes).reduce(0) { $0 | Int(file[at + $1]) << (8 * $1) } }
        let end = file.count - 22
        #expect(number(end, 4) == 0x0605_4B50)
        #expect(number(end + 10, 2) == 2)
        var entry = number(end + 16, 4)
        #expect(entry + number(end + 12, 4) == end)
        for part in parts {
            #expect(number(entry, 4) == 0x0201_4B50)
            let start = number(entry + 42, 4), name = number(entry + 28, 2)
            #expect(number(start, 4) == 0x0403_4B50)
            let words = start + 30 + name
            #expect(String(decoding: file[(start + 30)..<words], as: UTF8.self) == part.name)
            #expect(Data(file[words..<(words + part.data.count)]) == part.data)
            entry += 46 + name
        }
    }

    // MARK: Make a document

    @Test func aDocumentStartsWithTheAnswersOwnTitleAndWords() {
        let headed = AnswerDocument.draft(answer: "# Packing for Wales\n\n- Boots\n- **Two** coats", question: "What do we need?")
        #expect(headed.title == "Packing for Wales" && headed.text == "- Boots\n- **Two** coats")
        let plain = AnswerDocument.draft(answer: "Take boots.", question: "What do we need?")
        #expect(plain.title == "What do we need?" && plain.text == "Take boots.")
    }

    @Test func whatThePersonChangedIsWhatIsSaved() {
        let made = AnswerDocument(title: " Our  list ", text: "## First\n\nBoots")
        #expect(made.title == "Our list" && made.fileName == "Our list" && made.blocks.count == 2)
        #expect(AnswerDocument(title: "  ", text: "Boots").title == "Document")
        // Left as it came, it is the same document the menu saves.
        let answer = "# Packing\n\nTake boots."
        let draft = AnswerDocument.draft(answer: answer, question: "What?")
        #expect(AnswerDocument(title: draft.title, text: draft.text) == AnswerDocument(answer: answer, question: "What?"))
    }
}
