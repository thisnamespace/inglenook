import CoreGraphics
import Foundation
import InglenookCore
import PDFKit

/// Reads a catalogue on this device, a page at a time: its codes and names, then the picture of each thing,
/// cut out of the page. The file is opened where it is and never held in memory whole, nothing is sent, and
/// nothing is kept until it is confirmed (rules 4 and 6). It stops when its task is cancelled.
actor CatalogueReader {
    enum File: Sendable {
        case url(URL)
        /// A file a test handed over.
        case data(Data, name: String)
    }

    enum Step: Sendable, Hashable {
        case words(page: Int, of: Int)
        case pictures(page: Int, of: Int)

        /// "Reading page 3 of 40".
        var line: String {
            switch self {
            case .words(let page, let all): "Reading page \(page) of \(all)"
            case .pictures(let page, let all): "Looking for pictures on page \(page) of \(all)"
            }
        }

        /// The words are the first half and the pictures the second.
        var progress: Double {
            switch self {
            case .words(let page, let all): Double(page) / Double(max(all, 1)) / 2
            case .pictures(let page, let all): 0.5 + Double(page) / Double(max(all, 1)) / 2
            }
        }
    }

    struct Found: Sendable {
        var entries: [CatalogueEntry] = []
        /// Each picture as a small JPEG, by the code it is of.
        var pictures: [ProductCode: Data] = [:]
        var name = ""
        /// What wasn't read, when the file is longer than Inglenook reads.
        var note: String?
    }

    enum Failure: LocalizedError {
        case unreadable, locked, tooLarge, noCodes, noneOfTheirs

        var errorDescription: String? {
            switch self {
            case .unreadable: "Inglenook couldn't open that PDF."
            case .locked: "That PDF has a password, so Inglenook can't read it."
            case .tooLarge: "That catalogue is too large to read. The limit is \(CataloguePlan.mostBytes / 1_048_576) MB."
            case .noCodes: "Inglenook found no names with product codes in that catalogue."
            case .noneOfTheirs: "None of the things without a picture are in that catalogue, by their codes."
            }
        }
    }

    /// The longer side a page is drawn at to cut from, in pixels.
    private static let drawnSide: CGFloat = 2_400

    /// - Parameter picturesOnly: only pictures, for the things on the list that have none.
    func read(_ file: File, for collection: ItemCollection, picturesOnly: Bool,
              step: @escaping @MainActor @Sendable (Step) -> Void) async throws -> Found {
        var opened: URL?
        if case .url(let url) = file, url.startAccessingSecurityScopedResource() { opened = url }
        defer { opened?.stopAccessingSecurityScopedResource() }
        var found = Found()
        let document = try Self.document(file, name: &found.name)
        let pages = min(document.pageCount, CataloguePlan.mostPages)
        guard pages > 0 else { throw Failure.unreadable }
        if document.pageCount > pages {
            found.note = "Only the first \(pages) of its \(document.pageCount) pages were read. Save the rest as a file of its own to add them."
        }

        var words: [Words] = []
        for index in 0..<pages {
            try Task.checkCancellation()
            await step(.words(page: index + 1, of: pages))
            words.append(autoreleasepool { document.page(at: index).map(Self.words) ?? Words(text: "", scanned: nil) })
        }
        // Every code there is, so a picture of something else on the page is known to be its own.
        var inFile = Catalogue.entries(in: words.map(\.text).joined(separator: "\n"))
        if words.contains(where: { Catalogue.hasCodesApart($0.text) }) {
            try Task.checkCancellation()
            // Codes on lines of their own: the name of each is the line beside it on the page.
            let placed = Catalogue.entries(placed: words.indices.map { index in
                autoreleasepool { words[index].scanned ?? document.page(at: index).map { Self.parts(of: words[index].text, on: $0) } ?? [] }
            })
            if placed.count > inFile.count { inFile = placed }
        }
        if !picturesOnly {
            guard !inFile.isEmpty else { throw Failure.noCodes }
            found.entries = inFile
        }
        let known = collection.codes.union(inFile.map(\.code))
        let wanted = collection.codesWithoutPicture.union(picturesOnly ? [] : Set(inFile.map(\.code)).subtracting(collection.codes))
        let places = words.map { CatalogueLayout.codes(in: $0.text, known: known) }
        if picturesOnly, !places.contains(where: { $0.contains { wanted.contains($0.code) } }) { throw Failure.noneOfTheirs }

        var sizes: [ProductCode: Double] = [:]
        for index in 0..<pages where places[index].contains(where: { wanted.contains($0.code) }) {
            try Task.checkCancellation()
            await step(.pictures(page: index + 1, of: pages))
            let cuts = autoreleasepool { document.page(at: index).map { Self.cut(from: $0, words: words[index], codes: places[index], wanted: wanted) } ?? [] }
            for cut in cuts where cut.area > sizes[cut.code] ?? 0 {
                // The larger, when a thing is shown on two pages.
                guard sizes[cut.code] != nil || sizes.count < CataloguePlan.mostPictures else { continue }
                sizes[cut.code] = cut.area
                found.pictures[cut.code] = cut.jpeg
            }
            if sizes.count >= CataloguePlan.mostPictures {
                let enough = "Inglenook takes \(CataloguePlan.mostPictures) pictures at a time. For the rest, choose Pictures from a catalogue afterwards."
                found.note = [found.note, enough].compactMap { $0 }.joined(separator: " ")
                break
            }
        }
        try Task.checkCancellation()
        return found
    }

    private static func document(_ file: File, name: inout String) throws -> PDFDocument {
        let opened: PDFDocument?
        switch file {
        case .url(let url):
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > CataloguePlan.mostBytes { throw Failure.tooLarge }
            // From the address, so only the pages being read are in memory.
            opened = PDFDocument(url: url)
            name = url.lastPathComponent
        case .data(let data, let called):
            opened = PDFDocument(data: data)
            name = called
        }
        guard let document = opened else { throw Failure.unreadable }
        guard !document.isLocked else { throw Failure.locked }
        return document
    }

    // MARK: A page

    /// A page's words, and where its lines are when it is a scan, read with Vision.
    private struct Words {
        let text: String
        let scanned: [PlacedLine]?
    }

    private struct Cut {
        let code: ProductCode
        let area: Double
        let jpeg: Data
    }

    private static func words(on page: PDFPage) -> Words {
        if let text = page.string, text.rangeOfCharacter(from: .alphanumerics) != nil {
            // Captions side by side on one row are each on a line of their own first.
            return Words(text: Catalogue.apart(text, box: Sheet(page).map { letters(on: page, $0) } ?? { _ in nil }), scanned: nil)
        }
        guard let sheet = Sheet(page), let image = sheet.drawn(longestSide: drawnSide) else { return Words(text: "", scanned: []) }
        let scale = Double(sheet.size.width) / Double(image.width)
        let lines = PlacedWords.lines(in: image).map { line in
            PlacedLine(line.text.replacingOccurrences(of: "\n", with: " "),
                       box: PageBox(x: line.box.x * scale, y: line.box.y * scale, width: line.box.width * scale, height: line.box.height * scale))
        }
        return Words(text: lines.map(\.text).joined(separator: "\n"), scanned: lines)
    }

    /// Where each letter of a page's words is. By selecting it: `characterBounds(at:)` has given the place of
    /// another letter since iOS 18 (Apple's FB14843671), which ran two captions on one row together.
    private static func letters(on page: PDFPage, _ sheet: Sheet) -> (Int) -> PageBox? {
        let count = page.numberOfCharacters
        return { index in
            guard index < count, let letter = page.selection(for: NSRange(location: index, length: 1)) else { return nil }
            let bounds = letter.bounds(for: page)
            return bounds.isEmpty ? nil : sheet.box(bounds)
        }
    }

    private static func parts(of text: String, on page: PDFPage) -> [PlacedLine] {
        guard let sheet = Sheet(page) else { return [] }
        return Catalogue.parts(of: text, box: letters(on: page, sheet))
    }

    /// The clear pictures on one page, cut out.
    private static func cut(from page: PDFPage, words: Words, codes: [CodeInText], wanted: Set<ProductCode>) -> [Cut] {
        guard let sheet = Sheet(page) else { return [] }
        let whole = PageBox(x: 0, y: 0, width: Double(sheet.size.width), height: Double(sheet.size.height))
        let lines: [PageBox], spots: [CatalogueLayout.Spot]
        if let scanned = words.scanned {
            lines = scanned.map(\.box)
            spots = codes.compactMap { found -> CatalogueLayout.Spot? in place(of: found.range, in: scanned).map { CatalogueLayout.Spot(code: found.code, box: $0) } }
        } else {
            lines = (page.selection(for: page.bounds(for: .cropBox))?.selectionsByLine() ?? []).map { sheet.box($0.bounds(for: page)) }
            spots = codes.compactMap { found -> CatalogueLayout.Spot? in
                guard let selection = page.selection(for: found.range) else { return nil }
                let box = sheet.box(selection.bounds(for: page))
                return box.area > 0 ? CatalogueLayout.Spot(code: found.code, box: box) : nil
            }
        }
        guard !spots.isEmpty, let image = sheet.drawn(longestSide: drawnSide) else { return [] }
        let placed = PlacedPictures.boxes(on: sheet.ref).map { sheet.box($0) }.compactMap { inside(whole, $0) }
        let drawn = ink(image)?.pictures(page: whole, words: lines) ?? []
        let pictures = CatalogueLayout.together(placed: placed, drawn: drawn, page: whole)
        let scale = CGFloat(image.width) / sheet.size.width
        return CatalogueLayout.pairs(spots, pictures: pictures, page: whole).filter { wanted.contains($0.code) }.compactMap { pair in
            let box = pair.picture
            let part = CGRect(x: box.x * scale, y: box.y * scale, width: box.width * scale, height: box.height * scale).integral
            guard let cut = image.cropping(to: part), let jpeg = PictureSizing.jpeg(of: cut, longestSide: CataloguePlan.longestSide) else { return nil }
            return Cut(code: pair.code, area: box.area, jpeg: jpeg)
        }
    }

    /// A code's own part of the line it is on, in a scan's words joined one line to a row.
    private static func place(of range: NSRange, in lines: [PlacedLine]) -> PageBox? {
        var start = 0
        for line in lines {
            let length = (line.text as NSString).length
            if range.location >= start, range.location + range.length <= start + length {
                return line.box.part(NSRange(location: range.location - start, length: range.length), of: line.text)
            }
            start += length + 1
        }
        return nil
    }

    /// What of a box is on the page: a picture may run off its edge.
    private static func inside(_ page: PageBox, _ box: PageBox) -> PageBox? {
        let x = max(box.x, 0), y = max(box.y, 0)
        let width = min(box.maxX, page.maxX) - x, height = min(box.maxY, page.maxY) - y
        return width > 0 && height > 0 ? PageBox(x: x, y: y, width: width, height: height) : nil
    }

    /// The page very small, as colours to look for pictures in.
    private static func ink(_ image: CGImage) -> PageInk? {
        let scale = CGFloat(PageInk.longestSide) / CGFloat(max(image.width, image.height))
        let columns = max(Int(CGFloat(image.width) * scale), 1), rows = max(Int(CGFloat(image.height) * scale), 1)
        var cells = [UInt8](repeating: 255, count: columns * rows * 4)
        let drew = cells.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return drew ? PageInk(rgba: cells, columns: columns, rows: rows) : nil
    }

    /// A page the right way up, however the file turns it.
    private struct Sheet {
        let ref: CGPDFPage
        let size: CGSize
        /// From the page's own space to upright, still from the bottom left.
        private let upright: CGAffineTransform

        init?(_ page: PDFPage) {
            guard let ref = page.pageRef else { return nil }
            let box = ref.getBoxRect(.cropBox)
            guard box.width > 0, box.height > 0 else { return nil }
            self.ref = ref
            size = ref.rotationAngle % 180 == 0 ? box.size : CGSize(width: box.height, height: box.width)
            upright = ref.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true)
        }

        func box(_ rect: CGRect) -> PageBox {
            let turned = rect.applying(upright)
            return PageBox(x: Double(turned.minX), y: Double(size.height - turned.maxY), width: Double(turned.width), height: Double(turned.height))
        }

        /// The page on white.
        func drawn(longestSide: CGFloat) -> CGImage? {
            let scale = longestSide / max(size.width, size.height)
            let width = max(Int(size.width * scale), 1), height = max(Int(size.height * scale), 1)
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.scaleBy(x: scale, y: scale)
            context.concatenate(upright)
            context.drawPDFPage(ref)
            return context.makeImage()
        }
    }
}
