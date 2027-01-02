import XCTest

/// Changing who you are, and Just me things kept aside (30 Dec 2026): each asks for the phone's owner first. A UI test has
/// no Face ID, so "-InglenookOwnerSaysNo" refuses and without it the owner agrees.
extension FlowTests {
    private static let firsts = ["-InglenookSeedBoard", "-InglenookSeedFirsts"]

    @MainActor private var youAre: XCUIElement { button(startingWith: "You are") }

    @MainActor
    private func pick(_ name: String) {
        reach(youAre)
        let choice = app.buttons[name].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "\(name) isn't offered.")
        choice.tap()
    }

    /// Whether the picker says this person is you, once it has settled.
    @MainActor
    private func isYou(_ name: String) -> Bool {
        for _ in 0..<10 {
            let row = youAre
            if row.exists, row.label.contains(name) || (row.value as? String ?? "").contains(name) { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }

    @MainActor
    func testChangingWhoYouAreAsksFirst() throws {
        try launch(arguments: Self.firsts + ["-InglenookOwnerSaysNo", "-InglenookOpenSettings", "people"])
        XCTAssertTrue(find(youAre), "People doesn't say who you are.")
        XCTAssertTrue(isYou("Sam"), "The seed isn't Sam's device.")
        pick("Ella")
        XCTAssertTrue(text(containing: "nothing has changed").waitForExistence(timeout: 5), "It doesn't say it wasn't changed.")
        XCTAssertTrue(isYou("Sam"), "It changed without the phone's owner.")
        snap("Who you are, not changed")
        app.terminate()

        try launch(arguments: Self.firsts + ["-InglenookOpenSettings", "people"])
        pick("Ella")
        XCTAssertTrue(isYou("Ella"), "It didn't change once the owner agreed.")
        XCTAssertFalse(text(containing: "nothing has changed").exists)
        snap("Who you are, changed")
    }

    /// "Me" and a calendar's Robin are suggested as one person, and joined only once the question is read and answered.
    @MainActor
    func testYouTwiceIsSuggestedAndJoinedOnlyOnAYes() throws {
        try launch(arguments: ["-InglenookSeedTwice", "-InglenookUndoFor", "30", "-InglenookOpenSettings", "people"])
        XCTAssertTrue(text(containing: "Is Robin you?").waitForExistence(timeout: 5), "It doesn't suggest who you are.")
        XCTAssertTrue(text(containing: "New events on this device go in Robin's calendar").exists, "It doesn't say why.")
        snap("The same person, suggested")
        reach(app.buttons["same-yes"].firstMatch)
        let yes = app.alerts.buttons["Yes, make them one"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "It joins without saying what it does.")
        app.alerts.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Is Robin you?").waitForExistence(timeout: 5), "Cancel answered it.")
        reach(app.buttons["same-yes"].firstMatch)
        XCTAssertTrue(yes.waitForExistence(timeout: 5))
        yes.tap()
        XCTAssertTrue(button(startingWith: "Robin, You").waitForExistence(timeout: 5), "Robin isn't you.")
        XCTAssertFalse(text(containing: "Is Robin you?").exists, "It asks again.")
        snap("The same person, joined")
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Undo isn't offered.")
        undo.tap()
        XCTAssertTrue(text(containing: "Is Robin you?").waitForExistence(timeout: 5), "Undo didn't put it back.")
        app.buttons["same-no"].firstMatch.tap()
        XCTAssertTrue(text(containing: "Is Robin you?").waitForNonExistence(timeout: 5), "No didn't answer it.")
    }

    /// Your own profile, and whether it is an adult's, are who you are too. Someone else's is not.
    @MainActor
    func testYourOwnProfileAsksBeforeItIsChangedOrDeleted() throws {
        try launch(arguments: Self.firsts + ["-InglenookOwnerSaysNo", "-InglenookOpenSettings", "people"])
        reach(button(startingWith: "Sam, You"))
        let stage = button(startingWith: "Adult or child")
        reach(stage)
        let child = app.buttons["Child"].firstMatch
        XCTAssertTrue(child.waitForExistence(timeout: 5), "Child isn't offered.")
        child.tap()
        let ok = app.alerts.buttons["OK"].firstMatch
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "It doesn't say it wasn't changed.")
        snap("Adult or child, not changed")
        ok.tap()
        reach(app.buttons["Delete profile"].firstMatch)
        let confirm = app.alerts.buttons["Delete profile"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Delete doesn't ask.")
        confirm.tap()
        XCTAssertTrue(ok.waitForExistence(timeout: 5), "It doesn't say it wasn't deleted.")
        ok.tap()
        XCTAssertTrue(find(app.buttons["Delete profile"].firstMatch), "It went without the phone's owner.")
        goBack()
        XCTAssertTrue(isYou("Sam"), "Sam isn't you any more.")
    }

    @MainActor
    func testWhatIsKeptAsideAsksBeforeItIsClaimedOrDeleted() throws {
        let aside = Self.firsts + ["-InglenookSeedJustMeAside", "-InglenookOpenSettings", "knows"]
        try launch(arguments: aside + ["-InglenookOwnerSaysNo"])
        let mine = app.buttons["They're mine"].firstMatch
        XCTAssertTrue(find(mine, swipes: 25), "What is kept aside isn't listed.")
        mine.tap()
        XCTAssertTrue(text(containing: "nothing has changed").waitForExistence(timeout: 5), "It doesn't say it wasn't changed.")
        reach(app.buttons["Delete them"].firstMatch)
        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "Delete doesn't ask.")
        delete.tap()
        XCTAssertTrue(mine.waitForExistence(timeout: 5), "It went without the phone's owner.")
        snap("Kept aside, not claimed")
        app.terminate()

        try launch(arguments: aside)
        XCTAssertTrue(find(mine, swipes: 25))
        mine.tap()
        XCTAssertTrue(mine.waitForNonExistence(timeout: 5), "They're mine did nothing once the owner agreed.")
        snap("Claimed")
    }
}
