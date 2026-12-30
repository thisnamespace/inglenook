#if os(iOS)
import UIKit

/// Plain text to a printer, through iOS's own print sheet, on the person's tap. Nothing is kept of it: it goes once it is
/// printed or put away, and as Inglenook locks.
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
        present(printer)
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
        present(printer)
    }

    private static var isHeld = false

    private static func present(_ printer: UIPrintInteractionController) {
        isHeld = true
        printer.present(animated: true) { _, _, _ in Task { @MainActor in letGo() } }
    }

    /// As Inglenook locks: iOS's sheet, which shows the pages, is closed, and what was to be printed is let go.
    static func putAway() {
        guard isHeld else { return }
        UIPrintInteractionController.shared.dismiss(animated: false)
        letGo()
    }

    /// iOS keeps one printing controller for good, so what it was given is taken out of it.
    private static func letGo() {
        isHeld = false
        let printer = UIPrintInteractionController.shared
        printer.printingItem = nil
        printer.printFormatter = nil
    }
}
#endif
