import XCTest

/// Your devices with a shared setup: a device that was set up already chooses once, and can go back
/// (`seedSharedSetup`). Nothing goes anywhere.
extension FlowTests {
    @MainActor
    func testASetUpDeviceChoosesWhichSetupToKeep() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSetup", "choose", "-InglenookOpenSettings", "devices"])
        let theirs = app.buttons["Use the setup from your other devices"].firstMatch
        XCTAssertTrue(find(theirs), "The question of which setup to keep isn't there.")
        theirs.tap()
        XCTAssertTrue(find(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Go back to how this ")).firstMatch, swipes: 10),
                      "There is no way back to the setup not chosen.")
        XCTAssertFalse(app.buttons["Use the setup from your other devices"].exists, "It asks a second time.")
    }
}
