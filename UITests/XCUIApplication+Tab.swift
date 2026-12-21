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
        if cell.waitForExistence(timeout: 2) { return cell }
        return buttons[name].firstMatch
    }
}
