#if os(iOS)
import UIKit

/// Plain text to a printer, through iOS's own print sheet, on the person's tap. Nothing is kept of it.
@MainActor
enum PlainPaper {
    static func print(_ text: String) {
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        // What a printer's queue shows, so it says nothing of what is on the page.
        info.jobName = "Inglenook"
        printer.printInfo = info
        let paper = UISimpleTextPrintFormatter(text: text)
        paper.font = .preferredFont(forTextStyle: .body)
        paper.perPageContentInsets = UIEdgeInsets(top: 56, left: 56, bottom: 56, right: 56)
        printer.printFormatter = paper
        printer.present(animated: true, completionHandler: nil)
    }

    /// The same for pages already drawn.
    static func print(pages: Data) {
        guard UIPrintInteractionController.canPrint(pages) else { return }
        let printer = UIPrintInteractionController.shared
        let info = UIPrintInfo(dictionary: nil)
        info.outputType = .general
        info.jobName = "Inglenook"
        printer.printInfo = info
        printer.printFormatter = nil
        printer.printingItem = pages
        printer.present(animated: true, completionHandler: nil)
    }
}
#endif
