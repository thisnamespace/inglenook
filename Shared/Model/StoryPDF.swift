import CoreTransferable
import CoreGraphics
import Foundation
import InglenookCore
import UniformTypeIdentifiers

/// A story about the family's story friends as A4 pages, in large type, each page of it on a page of its own. Drawn in
/// memory, and only from a story that may leave Inglenook (`HomeStoryPaper`).
enum StoryPDF {
    static func pages(_ story: HomeStoryPaper, pictures: [Int: StoryPageImage] = [:]) -> Data? {
        let made = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: made as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return nil }
        let pen = StoryPaper.Pen(context, page: page)
        if story.pictures[HomeStoryPaper.cover] != nil, let cover = pictures[HomeStoryPaper.cover] { pen.draw(cover.image) }
        pen.write(story.title, size: 36, isBold: true, after: 20)
        if let name = story.madeBy { pen.write("Made by \(name)", size: 18, after: 0) }
        for (index, words) in story.pages.enumerated() {
            // More than is left on any page with something on it, so each starts a new one.
            pen.keepTogether(page.height)
            // Only one the paper itself names.
            if story.pictures[index] != nil, let picture = pictures[index] { pen.draw(picture.image) }
            pen.write(words, size: 20, after: 0)
        }
        pen.finish()
        return made as Data
    }
}

/// A painted picture, opened. It never changes, so it can go from thread to thread.
struct StoryPageImage: @unchecked Sendable {
    let image: CGImage
}

/// The pages for iOS's own share sheet, made when the person chooses where they go.
struct StoryToShare: Transferable {
    let paper: HomeStoryPaper
    var pictures: [Int: StoryPageImage] = [:]

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { story in
            guard let pages = StoryPDF.pages(story.paper, pictures: story.pictures) else { throw CocoaError(.fileWriteUnknown) }
            return pages
        }
        .suggestedFileName("Story.pdf")
    }
}
