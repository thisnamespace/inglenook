import XCTest

/// Story friends (1 Jan 2027): a friend made a question at a time, and one drawn on the sketchpad. Invented words only.
extension FlowTests {
    @MainActor
    private func startAFriend(_ start: String) throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "storyfriends"])
        reach(app.buttons["friend-start-\(start)"].firstMatch)
        XCTAssertTrue(app.buttons["form-save"].firstMatch.waitForExistence(timeout: 10), "The maker didn't open.")
    }

    @MainActor
    func testMakesAStoryFriend() throws {
        try startAFriend("telling")
        type("Juno", into: app.descendants(matching: .any)["friend-answer"].firstMatch)
        hideKeyboard()
        reach(app.buttons["friend-next"].firstMatch)
        // "I don't know yet" moves on by itself.
        reach(app.buttons["friend-dont-know"].firstMatch)
        XCTAssertTrue(find(text(containing: "What do they always wear?")), "It didn't move on.")
        reach(app.buttons["form-save"].firstMatch)
        XCTAssertTrue(find(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Juno")).firstMatch), "Juno isn't listed.")
        snap("A story friend made")
    }

    @MainActor
    func testDrawsAStoryFriend() throws {
        try startAFriend("drawing")
        reach(app.buttons["friend-draw"].firstMatch)
        let paper = app.descendants(matching: .any)["sketch-paper"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 10), "There is no paper.")
        paper.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: paper.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)))
        snap("Drawing a friend")
        app.buttons["sketch-done"].firstMatch.tap()
        XCTAssertTrue(app.images["Their drawing"].firstMatch.waitForExistence(timeout: 10), "The drawing isn't on the form.")
    }
}
