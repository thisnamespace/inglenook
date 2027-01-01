import CoreGraphics
import CoreText
import Foundation
import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

// An answer as a file to keep: a PDF drawn here, or a Word file the core writes. Both are made on the device, in
// memory, when the person asks, and iOS's own save sheet puts them where they choose. Inglenook keeps no copy.

/// The kinds of file an answer can be saved as.
enum AnswerFileKind: CaseIterable, Sendable {
    case pdf, word, markdown

    init(_ asked: DocumentRequest.Kind) {
        switch asked {
        case .pdf: self = .pdf
        case .word: self = .word
        case .markdown: self = .markdown
        }
    }

    var name: String {
        switch self {
        case .pdf: "PDF"
        case .word: "Word document"
        case .markdown: "Markdown file"
        }
    }

    var symbol: String {
        switch self {
        case .pdf: "doc.richtext"
        case .word: "doc.text"
        case .markdown: "doc.plaintext"
        }
    }

    var ending: String {
        switch self {
        case .pdf: "pdf"
        case .word: "docx"
        case .markdown: "md"
        }
    }

    var type: UTType {
        switch self {
        case .pdf: .pdf
        // The system has known Word's own files by this name since iOS 14.
        case .word: UTType("org.openxmlformats.wordprocessingml.document") ?? .data
        case .markdown: UTType("net.daringfireball.markdown") ?? .plainText
        }
    }

    /// Nil when the pages couldn't be drawn.
    func data(_ document: AnswerDocument) -> Data? {
        switch self {
        case .pdf: AnswerPaper.pdf(document)
        case .word: AnswerWord.file(document)
        case .markdown: AnswerDocument.markdown(title: document.title, text: document.text)
        }
    }
}

/// A made file for the save sheet.
struct AnswerFile: FileDocument {
    static var readableContentTypes: [UTType] { AnswerFileKind.allCases.map(\.type) }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// A document to share as a file, made only when it is shared.
struct SharedDocument: Transferable {
    let document: AnswerDocument
    let kind: AnswerFileKind

    private var fileName: String { document.fileName + "." + kind.ending }

    /// A representation's type is fixed, so there is one for each kind.
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: AnswerFileKind.pdf.type) { try $0.made() }
            .exportingCondition { $0.kind == .pdf }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: AnswerFileKind.word.type) { try $0.made() }
            .exportingCondition { $0.kind == .word }
            .suggestedFileName { $0.fileName }
        DataRepresentation(exportedContentType: AnswerFileKind.markdown.type) { try $0.made() }
            .exportingCondition { $0.kind == .markdown }
            .suggestedFileName { $0.fileName }
    }

    private func made() throws -> Data {
        guard let data = kind.data(document) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

/// An answer on A4 pages. Core Text, so it is the same on a Mac, and its words can be selected and searched.
enum AnswerPaper {
    static func pdf(_ document: AnswerDocument) -> Data? {
        let made = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: made as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return nil }
        let pen = Pen(context, page: page)
        pen.write([AnswerSpan(document.title, isBold: true)], size: 22, after: 14)
        for block in document.blocks {
            switch block {
            case .paragraph(let spans):
                pen.write(spans, after: 9)
            case .heading(let level, let spans):
                pen.space(6)
                pen.keepTogether(60)
                pen.write(spans.map { AnswerSpan($0.text, isBold: true, isItalic: $0.isItalic, isCode: $0.isCode, link: $0.link) },
                          size: max(18 - CGFloat(level) * 2, 12), after: 6)
            case .quote(let spans):
                pen.write(spans.map { AnswerSpan($0.text, isBold: $0.isBold, isItalic: true, isCode: $0.isCode, link: $0.link) }, indent: 20, after: 9)
            case .code(let text):
                pen.write([AnswerSpan(text, isCode: true)], size: 10, indent: 12, after: 9)
            case .list(let items):
                for item in items {
                    pen.write(item.spans, mark: item.number.map { "\($0)." } ?? "\u{2022}", indent: CGFloat(item.depth) * 18 + 22, after: 4)
                }
                pen.space(5)
            case .table(let header, let rows):
                pen.table(header: header, rows: rows)
            }
        }
        pen.finish()
        return made as Data
    }

    /// Writes down a page, and starts another when there is no more room.
    private final class Pen {
        private let context: CGContext
        private let page: CGRect
        private let margin: CGFloat = 56
        /// How far up the page the next thing goes, from the bottom.
        private var top: CGFloat = 0
        private var isOpen = false
        private static let size: CGFloat = 11.5
        private static let cellSize: CGFloat = 10
        private static let cellGap: CGFloat = 5

        init(_ context: CGContext, page: CGRect) {
            self.context = context
            self.page = page
            newPage()
        }

        private var width: CGFloat { page.width - 2 * margin }
        private var room: CGFloat { top - margin }
        private var isFresh: Bool { top == page.height - margin }

        private func newPage() {
            if isOpen { context.endPDFPage() }
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            isOpen = true
            top = page.height - margin
        }

        func finish() {
            if isOpen { context.endPDFPage() }
            isOpen = false
            context.closePDF()
        }

        func space(_ height: CGFloat) { if !isFresh { top -= height } }

        /// A new page unless this much fits, so a heading isn't left at the foot of one.
        func keepTogether(_ height: CGFloat) { if room < height, !isFresh { newPage() } }

        private func styled(_ spans: [AnswerSpan], size: CGFloat) -> NSAttributedString {
            let all = NSMutableAttributedString()
            for span in AnswerDocument.written(spans) {
                let name: String
                switch (span.isCode, span.isBold, span.isItalic) {
                case (true, true, _): name = "Courier-Bold"
                case (true, false, _): name = "Courier"
                case (false, true, true): name = "HelveticaNeue-BoldItalic"
                case (false, true, false): name = "HelveticaNeue-Bold"
                case (false, false, true): name = "HelveticaNeue-Italic"
                case (false, false, false): name = "HelveticaNeue"
                }
                let font = CTFontCreateWithName(name as CFString, size, nil)
                all.append(NSAttributedString(string: span.text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font]))
            }
            return all
        }

        private static func height(_ setter: CTFramesetter, from range: CFRange = CFRange(location: 0, length: 0), width: CGFloat) -> CGFloat {
            ceil(CTFramesetterSuggestFrameSizeWithConstraints(setter, range, nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil).height)
        }

        /// Words down the page, and on to the next one where they don't fit. A mark, such as a bullet, stands in the margin
        /// the indent leaves.
        func write(_ spans: [AnswerSpan], size: CGFloat = Pen.size, mark: String? = nil, indent: CGFloat = 0, after: CGFloat) {
            let words = styled(spans, size: size)
            // A list's item can have no words, and keeps its number.
            var mark = mark
            func writeMark() {
                guard let said = mark else { return }
                mark = nil
                let line = CTLineCreateWithAttributedString(styled([AnswerSpan(said)], size: size) as CFAttributedString)
                let long = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
                context.textPosition = CGPoint(x: max(margin, margin + indent - 6 - long), y: top - size)
                CTLineDraw(line, context)
            }
            guard words.length > 0 else {
                keepTogether(size * 1.6)
                writeMark()
                top -= (size * 1.3) + after
                return
            }
            let setter = CTFramesetterCreateWithAttributedString(words as CFAttributedString)
            var start = 0
            while start < words.length {
                keepTogether(size * 1.6)
                let box = CGRect(x: margin + indent, y: margin, width: width - indent, height: room)
                let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), CGPath(rect: box, transform: nil), nil)
                let shown = CTFrameGetVisibleStringRange(frame)
                guard shown.length > 0 else {
                    // Not even one line on an empty page: nothing more can be done with it.
                    if isFresh { break }
                    newPage()
                    continue
                }
                writeMark()
                context.textPosition = .zero
                CTFrameDraw(frame, context)
                top -= Self.height(setter, from: shown, width: box.width)
                start += shown.length
                if start < words.length { newPage() }
            }
            top -= after
        }

        // MARK: A table

        /// Lines round every cell, and the header again at the top of each page. A row is kept whole, unless it is taller
        /// than a page, which is written out as lines.
        func table(header: [[AnswerSpan]], rows: [[[AnswerSpan]]]) {
            let count = max(AnswerDocument.columns(header: header, rows: rows), 1)
            let bold = header.map { cell in cell.map { AnswerSpan($0.text, isBold: true, isItalic: $0.isItalic, isCode: $0.isCode, link: $0.link) } }
            let gaps = 2 * Self.cellGap
            let natural = (0..<count).map { column -> Double in
                let longest = ([bold] + rows).map { row -> CGFloat in
                    guard column < row.count else { return 0 }
                    return ceil(styled(row[column], size: Self.cellSize).widestLine)
                }.max() ?? 0
                return Double(max(longest, 12) + gaps + 1)
            }
            let widths = AnswerDocument.columnWidths(natural: natural, total: Double(width)).map { CGFloat($0) }
            let head = made(bold, widths: widths)
            let whole = page.height - 2 * margin
            guard head.height < whole / 2 else { return asLines([bold] + rows) }
            space(4)
            var isHeadDue = true
            for row in rows.map({ made($0, widths: widths) }) {
                if head.height + row.height > whole {
                    asLines([row.cells])
                    isHeadDue = true
                    continue
                }
                if room < row.height + (isHeadDue ? head.height : 0), !isFresh {
                    newPage()
                    isHeadDue = true
                }
                if isHeadDue { draw(head, widths: widths) }
                isHeadDue = false
                draw(row, widths: widths)
            }
            if rows.isEmpty {
                keepTogether(head.height)
                draw(head, widths: widths)
            }
            top -= 12
        }

        private struct Row {
            let cells: [[AnswerSpan]]
            let setters: [CTFramesetter]
            let height: CGFloat
        }

        private func made(_ cells: [[AnswerSpan]], widths: [CGFloat]) -> Row {
            let setters = cells.map { CTFramesetterCreateWithAttributedString(styled($0, size: Self.cellSize) as CFAttributedString) }
            let gaps = 2 * Self.cellGap
            let tallest = zip(setters, widths).map { Self.height($0, width: $1 - gaps) }.max() ?? 0
            return Row(cells: cells, setters: setters, height: max(tallest, ceil(Self.cellSize * 1.3)) + gaps)
        }

        private func draw(_ row: Row, widths: [CGFloat]) {
            var left = margin
            context.setStrokeColor(CGColor(gray: 0.6, alpha: 1))
            context.setLineWidth(0.5)
            for (column, width) in widths.enumerated() {
                let cell = CGRect(x: left, y: top - row.height, width: width, height: row.height)
                context.stroke(cell)
                if column < row.setters.count {
                    // A point more below, or a last line that only just fits isn't drawn.
                    let inside = CGRect(x: cell.minX + Self.cellGap, y: cell.minY + Self.cellGap - 1,
                                        width: width - 2 * Self.cellGap, height: cell.height - 2 * Self.cellGap + 1)
                    context.textPosition = .zero
                    CTFrameDraw(CTFramesetterCreateFrame(row.setters[column], CFRange(location: 0, length: 0), CGPath(rect: inside, transform: nil), nil), context)
                }
                left += width
            }
            top -= row.height
        }

        private func asLines(_ rows: [[[AnswerSpan]]]) {
            for row in rows {
                write(row.enumerated().flatMap { index, cell -> [AnswerSpan] in index == 0 ? cell : [AnswerSpan(", ")] + cell }, after: 6)
            }
        }
    }
}

private extension NSAttributedString {
    /// How wide these words are with nothing wrapped.
    var widestLine: CGFloat { CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(self as CFAttributedString), nil, nil, nil)) }
}
