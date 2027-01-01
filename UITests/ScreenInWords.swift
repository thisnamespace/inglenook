import XCTest

/// What is on screen when a step fails: each element with its place, its words and its name for the tests. The report has the
/// pictures, and this is what the log can hold. Everything in it is invented (rule 7).
enum ScreenInWords {
    static func log(after issue: XCTIssue) {
        // An audit's findings say what and where already.
        guard !issue.compactDescription.contains("audit findings") else { return }
        MainActor.assumeIsolated {
            let app = XCUIApplication()
            guard app.state == .runningForeground else { return }
            let lines = app.debugDescription.split(separator: "\n").filter { $0.contains("label:") || $0.contains("identifier:") || $0.contains("Window") }
            print("ON SCREEN WHEN IT FAILED\n" + lines.prefix(160).joined(separator: "\n") + "\nEND OF THE SCREEN")
        }
    }
}
