import XCTest

/// Ask about this (1 Jan 2027): from a thing's own page, with the chip over the box. Every event is invented.
extension FlowTests {
    @MainActor
    private var chip: XCUIElement { app.descendants(matching: .any).matching(identifier: "ask-about-chip").firstMatch }

    /// The piano lesson, asked about from its own page: the chip names it, its words aren't put in the question, and the
    /// cross takes it off.
    @MainActor
    func testAsksAboutAnEvent() throws {
        try launch(brain: .scripted, script: ["should I bring": ["reply": "The grade 2 book and the practice diary."]], arguments: ["-InglenookSeedToday"])
        open("Today")
        reach(eventRow("Piano lesson"))
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "The piano lesson didn't open.")
        reach(app.buttons["ask-about-this"].firstMatch)
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "Nothing says what it is about.")
        XCTAssertTrue(chip.label.contains("Piano lesson"), "The chip doesn't name it: \(chip.label)")
        XCTAssertTrue(text(containing: "Apple's AI on this device will see all of it").exists, "It doesn't say what the AI will see.")
        snap("Asking about an event")

        type("What should I bring?", into: growingField)
        app.buttons["ask-send"].firstMatch.tap()
        XCTAssertTrue(answer("The grade 2 book and the practice diary.").waitForExistence(timeout: 10), "It wasn't answered.")
        XCTAssertTrue(text(containing: "You asked: What should I bring?").exists, "The question isn't as it was typed.")
        XCTAssertTrue(chip.exists, "The chip went with the first question.")
        snap("An answer about an event")

        // It is over the keyboard, which is left up: a drag to put it away took the sheet down with it (2 Jan 2027).
        app.buttons["ask-about-off"].firstMatch.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5), "The cross didn't take it off.")
        // Closing the conversation comes back to the event, and it starts with no chip next time it isn't asked for.
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Event"].waitForExistence(timeout: 5), "Close didn't come back to the event.")
    }
}
