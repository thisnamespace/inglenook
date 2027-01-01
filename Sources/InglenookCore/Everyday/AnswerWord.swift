import Foundation

/// An answer as a Word file (.docx), made in memory. The file is a ZIP of XML parts, written here by plain code:
/// headings, paragraphs, lists, tables with a header row, quotes and code. It names no author, app, place or time.
public enum AnswerWord {
    public static func file(_ document: AnswerDocument) -> Data {
        StoredZip.data(parts(document))
    }

    static func parts(_ document: AnswerDocument) -> [StoredZip.Part] {
        var numbers = NumberedRuns()
        let body = Self.body(document, numbers: &numbers)
        return [("[Content_Types].xml", contentTypes), ("_rels/.rels", packageLinks), ("word/document.xml", body),
                ("word/_rels/document.xml.rels", documentLinks), ("word/styles.xml", styles), ("word/numbering.xml", numbering(numbers))]
            .map { StoredZip.Part(name: $0.0, data: Data((declaration + $0.1).utf8)) }
    }

    // MARK: The words

    /// The numbered runs of the document's lists: the number each starts from. Each is a list of its own to Word, so the
    /// numbers in the file are the numbers on the screen.
    private struct NumberedRuns {
        /// The list every bullet is in.
        static let bullets = 1
        private(set) var starts: [Int] = []

        mutating func open(from start: Int) -> Int {
            starts.append(start)
            return Self.bullets + starts.count
        }
    }

    private static func body(_ document: AnswerDocument, numbers: inout NumberedRuns) -> String {
        var body = paragraph([AnswerSpan(document.title)], style: "Title")
        for block in document.blocks {
            switch block {
            case .paragraph(let spans): body += paragraph(spans)
            case .heading(let level, let spans): body += paragraph(spans, style: "Heading\(min(max(level, 1), 6))")
            case .quote(let spans): body += paragraph(spans, style: "Quote")
            case .code(let text): body += paragraph([AnswerSpan(text)], style: "Code")
            case .list(let items): body += list(items, numbers: &numbers)
            case .table(let header, let rows): body += table(header: header, rows: rows)
            }
        }
        // A4, with margins of 2 cm.
        let page = #"<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="567" w:footer="567" w:gutter="0"/></w:sectPr>"#
        return "<w:document \(words)><w:body>\(body)\(page)</w:body></w:document>"
    }

    private static func paragraph(_ spans: [AnswerSpan], style: String? = nil, list: String = "") -> String {
        let look = style.map { #"<w:pStyle w:val="\#($0)"/>"# } ?? ""
        let about = look.isEmpty && list.isEmpty ? "" : "<w:pPr>\(look)\(list)</w:pPr>"
        return "<w:p>\(about)\(AnswerDocument.written(spans).map(run).joined())</w:p>"
    }

    private static func run(_ span: AnswerSpan) -> String {
        var look = ""
        if span.isCode { look += #"<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New"/>"# }
        if span.isBold { look += "<w:b/><w:bCs/>" }
        if span.isItalic { look += "<w:i/><w:iCs/>" }
        if !look.isEmpty { look = "<w:rPr>\(look)</w:rPr>" }
        // A new line and a tab are elements of their own in Word, not letters.
        var inside = "", plain = ""
        func flush() {
            guard !plain.isEmpty else { return }
            inside += #"<w:t xml:space="preserve">\#(escaped(plain))</w:t>"#
            plain = ""
        }
        for letter in span.text.unicodeScalars {
            switch letter {
            case "\n":
                flush()
                inside += "<w:br/>"
            case "\t":
                flush()
                inside += "<w:tab/>"
            default: plain.unicodeScalars.append(letter)
            }
        }
        flush()
        return "<w:r>\(look)\(inside)</w:r>"
    }

    private static func list(_ items: [AnswerItem], numbers: inout NumberedRuns) -> String {
        // At each depth, the run that is open and the last number in it.
        var going: [Int: (id: Int, last: Int)] = [:]
        var all = ""
        for item in items {
            // Coming back out of an inner list ends it.
            going = going.filter { $0.key <= item.depth }
            var id = NumberedRuns.bullets
            if let number = item.number {
                if let run = going[item.depth], number == run.last + 1 { id = run.id } else { id = numbers.open(from: number) }
                going[item.depth] = (id: id, last: number)
            }
            all += paragraph(item.spans, style: "ListParagraph",
                             list: #"<w:numPr><w:ilvl w:val="\#(item.depth)"/><w:numId w:val="\#(id)"/></w:numPr>"#)
        }
        return all
    }

    private static func table(header: [[AnswerSpan]], rows: [[[AnswerSpan]]]) -> String {
        let count = max(AnswerDocument.columns(header: header, rows: rows), 1)
        // The width between the margins, shared out to start with. Word then fits the columns to their words.
        let width = 9638 / count
        func row(_ cells: [[AnswerSpan]], isHeader: Bool) -> String {
            let about = "<w:trPr><w:cantSplit/>\(isHeader ? "<w:tblHeader/>" : "")</w:trPr>"
            let all = (0..<count).map { index -> String in
                var spans = index < cells.count ? cells[index] : []
                if isHeader { for at in spans.indices { spans[at].isBold = true } }
                return #"<w:tc><w:tcPr><w:tcW w:w="\#(width)" w:type="dxa"/></w:tcPr>\#(paragraph(spans, style: "TableText"))</w:tc>"#
            }
            return "<w:tr>\(about)\(all.joined())</w:tr>"
        }
        let edges = ["top", "left", "bottom", "right", "insideH", "insideV"]
            .map { #"<w:\#($0) w:val="single" w:sz="4" w:space="0" w:color="999999"/>"# }.joined()
        let about = #"<w:tblPr><w:tblW w:w="5000" w:type="pct"/><w:tblBorders>\#(edges)</w:tblBorders></w:tblPr>"#
        let grid = String(repeating: #"<w:gridCol w:w="\#(width)"/>"#, count: count)
        let written = row(header, isHeader: true) + rows.map { row($0, isHeader: false) }.joined()
        // Word wants a paragraph after a table, and joins two tables that have none between them.
        return "<w:tbl>\(about)<w:tblGrid>\(grid)</w:tblGrid>\(written)</w:tbl><w:p/>"
    }

    /// Words made safe to sit in XML. The characters XML 1.0 has no way to write are left out.
    static func escaped(_ text: String) -> String {
        var safe = ""
        for letter in text.unicodeScalars {
            switch letter {
            case "&": safe += "&amp;"
            case "<": safe += "&lt;"
            case ">": safe += "&gt;"
            case "\"": safe += "&quot;"
            case "'": safe += "&apos;"
            default:
                switch letter.value {
                case 0x9, 0xA, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: safe.unicodeScalars.append(letter)
                default: break
                }
            }
        }
        return safe
    }

    // MARK: The parts around them

    // The addresses below are names the file format gives its own vocabulary. Nothing is ever fetched from them.
    private static let declaration = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
    private static let words = #"xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main""#
    private static let linkKinds = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let partKinds = "application/vnd.openxmlformats-officedocument.wordprocessingml"

    private static let contentTypes = #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#
        + #"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>"#
        + #"<Default Extension="xml" ContentType="application/xml"/>"#
        + #"<Override PartName="/word/document.xml" ContentType="\#(AnswerWord.partKinds).document.main+xml"/>"#
        + #"<Override PartName="/word/styles.xml" ContentType="\#(AnswerWord.partKinds).styles+xml"/>"#
        + #"<Override PartName="/word/numbering.xml" ContentType="\#(AnswerWord.partKinds).numbering+xml"/></Types>"#

    private static let packageLinks = AnswerWord.links([("officeDocument", "word/document.xml")])
    private static let documentLinks = AnswerWord.links([("styles", "styles.xml"), ("numbering", "numbering.xml")])

    private static func links(_ targets: [(kind: String, target: String)]) -> String {
        let all = targets.enumerated().map { index, link in
            #"<Relationship Id="rId\#(index + 1)" Type="\#(AnswerWord.linkKinds)/\#(link.kind)" Target="\#(link.target)"/>"#
        }
        return #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"# + all.joined() + "</Relationships>"
    }

    private static func style(_ id: String, _ name: String, paragraph: String = "", run: String = "") -> String {
        let base = id == "Normal" ? "" : #"<w:basedOn w:val="Normal"/>"#
        let isDefault = id == "Normal" ? #" w:default="1""# : ""
        return #"<w:style w:type="paragraph"\#(isDefault) w:styleId="\#(id)"><w:name w:val="\#(name)"/>\#(base)<w:qFormat/>"#
            + "<w:pPr>\(paragraph)</w:pPr><w:rPr>\(run)</w:rPr></w:style>"
    }

    private static func size(_ halfPoints: Int) -> String { #"<w:sz w:val="\#(halfPoints)"/><w:szCs w:val="\#(halfPoints)"/>"# }

    private static let styles: String = {
        let base = #"<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Calibri"/>"#
            + AnswerWord.size(22) + #"<w:lang w:val="en-GB"/></w:rPr></w:rPrDefault><w:pPrDefault/></w:docDefaults>"#
        var all = AnswerWord.style("Normal", "Normal", paragraph: #"<w:spacing w:after="160" w:line="264" w:lineRule="auto"/>"#)
        all += AnswerWord.style("Title", "Title", paragraph: #"<w:spacing w:after="240" w:line="240" w:lineRule="auto"/>"#, run: "<w:b/><w:bCs/>" + AnswerWord.size(44))
        for (index, points) in [32, 28, 26, 24, 22, 22].enumerated() {
            all += AnswerWord.style("Heading\(index + 1)", "heading \(index + 1)",
                         paragraph: #"<w:keepNext/><w:keepLines/><w:spacing w:before="240" w:after="80"/><w:outlineLvl w:val="\#(index)"/>"#,
                         run: "<w:b/><w:bCs/>" + AnswerWord.size(points))
        }
        all += AnswerWord.style("ListParagraph", "List Paragraph", paragraph: #"<w:spacing w:after="80"/>"#)
        all += AnswerWord.style("TableText", "Table Text", paragraph: #"<w:spacing w:before="40" w:after="40"/>"#)
        all += AnswerWord.style("Quote", "Quote", paragraph: #"<w:ind w:left="567" w:right="567"/>"#, run: "<w:i/><w:iCs/>")
        all += AnswerWord.style("Code", "Code", paragraph: #"<w:shd w:val="clear" w:color="auto" w:fill="F2F2F2"/>"#,
                     run: #"<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New"/>"# + AnswerWord.size(20))
        return "<w:styles \(AnswerWord.words)>\(base)\(all)</w:styles>"
    }()

    /// The bullets, then a list for each numbered run.
    private static func numbering(_ numbers: NumberedRuns) -> String {
        func levels(start: Int, format: String, mark: (Int) -> String) -> String {
            (0..<4).map { depth in
                #"<w:lvl w:ilvl="\#(depth)"><w:start w:val="\#(start)"/><w:numFmt w:val="\#(format)"/><w:lvlText w:val="\#(mark(depth))"/>"#
                    + #"<w:lvlJc w:val="left"/><w:pPr><w:ind w:left="\#(480 * (depth + 1))" w:hanging="480"/></w:pPr></w:lvl>"#
            }.joined()
        }
        func abstract(_ id: Int, _ all: String) -> String {
            #"<w:abstractNum w:abstractNumId="\#(id)"><w:multiLevelType w:val="multilevel"/>\#(all)</w:abstractNum>"#
        }
        var kinds = abstract(NumberedRuns.bullets, levels(start: 1, format: "bullet") { _ in "\u{2022}" })
        var lists = #"<w:num w:numId="1"><w:abstractNumId w:val="1"/></w:num>"#
        for (index, start) in numbers.starts.enumerated() {
            let id = NumberedRuns.bullets + index + 1
            kinds += abstract(id, levels(start: start, format: "decimal") { "%\($0 + 1)." })
            lists += #"<w:num w:numId="\#(id)"><w:abstractNumId w:val="\#(id)"/></w:num>"#
        }
        return "<w:numbering \(words)>\(kinds)\(lists)</w:numbering>"
    }
}
