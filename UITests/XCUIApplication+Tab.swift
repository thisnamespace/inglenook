import XCTest

extension XCUIApplication {
    /// A tab's control. iPhone draws it in a tab bar. iPad draws a floating tab bar or a sidebar.
    /// Up to Xcode 27.2 the floating tab bar's items were buttons; Xcode 27.3 reports them as cells,
    /// so a query for buttons finds nothing there (run 50562625073).
    @MainActor
    func tab(_ name: String) -> XCUIElement {
        let inTabBar = tabBars.buttons[name]
        if inTabBar.waitForExistence(timeout: 3) { return inTabBar }
        // Cells before buttons: on iPad a button with the tab's name still exists, but tapping it
        // doesn't switch tabs (run 50684182938), so the floating tab bar's cell has to win.
        let cell = cells[name].firstMatch
        if cell.waitForExistence(timeout: 2) { return pagedIntoView(cell) }
        return pagedIntoView(buttons[name].firstMatch)
    }

    /// At a large text size a narrow iPad's floating tab bar doesn't fit every tab: on an iPad mini
    /// it shows four and a "Next Page" arrow drawn over the fifth, Settings. The hidden tab still
    /// exists and answers as hittable, but a tap on it lands on nothing, so the bar is paged along
    /// until the arrow is clear of the tab (main's iPad audit, 21 and 22 Dec 2026). Once paged
    /// along, Today is off the other end, behind "Previous Page", and may not exist at all.
    @MainActor
    private func pagedIntoView(_ tab: XCUIElement) -> XCUIElement {
        let next = buttons["Next Page"].firstMatch
        let previous = buttons["Previous Page"].firstMatch
        for _ in 0..<3 {
            if next.exists, next.isHittable, !tab.exists || next.frame.minX < tab.frame.maxX {
                next.tap()
                // The bar slides, and on its last page the arrow goes: asking again mid-slide
                // found the arrow, then failed to tap it.
                _ = next.waitForNonExistence(timeout: 1)
            } else if previous.exists, previous.isHittable, !tab.exists || tab.frame.minX < previous.frame.maxX {
                previous.tap()
                _ = previous.waitForNonExistence(timeout: 1)
            } else {
                break
            }
        }
        return tab
    }
}
