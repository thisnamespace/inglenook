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

    /// Story books (1 Jan 2027): a story isn't on the shelf until a grown-up has read it and said yes.
    @MainActor
    func testAStoryWaitsForAGrownUp() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "storybooks"])
        reach(app.buttons["make-a-story"].firstMatch)
        switchOn("story-who")
        reach(app.buttons["story-ways"].firstMatch)
        reach(app.buttons["story-way-1"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any)["story-read-title"].firstMatch.waitForExistence(timeout: 15), "It didn't open to be read.")
        snap("A story to read first")
        app.buttons["way-out"].firstMatch.tap()
        XCTAssertTrue(find(app.buttons["story-to-read"].firstMatch), "It isn't waiting to be read.")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "The Bus and the Wind")).count, 1, "It is on the shelf unread.")
        reach(app.buttons["story-to-read"].firstMatch)
        reach(app.buttons["story-yes"].firstMatch)
        reach(app.buttons["The Bus and the Wind"].firstMatch)
        reach(app.buttons["story-read"].firstMatch)
        XCTAssertTrue(app.buttons["story-next-page"].firstMatch.waitForExistence(timeout: 10), "It can't be read.")
        snap("A story being read")
    }

    /// A long book (2 Jan 2027): a full page with its picture, and the next page starts at its top.
    @MainActor
    func testALongBookReadsWell() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookOpenSettings", "storybooks", "-InglenookStoryBooksPart", "longreader"])
        defer { XCUIDevice.shared.orientation = .portrait }
        let next = app.buttons["story-next-page"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 15), "It can't be read.")
        snap("A long book, the cover")
        next.tap()
        XCTAssertTrue(text(containing: "Page 1 of 16").waitForExistence(timeout: 10), "It didn't turn to the first page.")
        snap("A long book, a page with its picture")
        app.swipeUp()
        snap("A long book, the end of that page")
        next.tap()
        XCTAssertTrue(text(containing: "Page 2 of 16").waitForExistence(timeout: 10), "It didn't turn.")
        snap("A long book, the next page from its top")
        app.buttons["Back"].firstMatch.tap()
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(text(containing: "Page 1 of 16").waitForExistence(timeout: 10), "It didn't go back.")
        snap("A long book, on its side")
    }
}
