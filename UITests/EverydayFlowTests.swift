import XCTest

/// Everyday questions (31 Dec 2026): a long answer with steps, a table and its sources, and a follow-up that stays with
/// it. Claude is on an invented key and nothing goes: `EverydaySeed` writes the reply.
extension FlowTests {
    @MainActor
    private func put(_ words: String) {
        // The box itself: an answer's words can be picked out, so they are text views too.
        let box = app.otherElements["ask-box"].firstMatch
        let field = box.textViews.firstMatch
        type(words, into: field.exists ? field : box.textFields.firstMatch.exists ? box.textFields.firstMatch : growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    func testAnEverydayQuestionIsAnsweredAtLengthWithItsSources() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch", "-InglenookSeedEveryday"])
        open("Ask")
        put("How do I make pancakes?")
        let agree = app.buttons["Agree and send"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        XCTAssertTrue(text(containing: "Whisk flour, egg and milk.").waitForExistence(timeout: 10), "The steps aren't there.")
        XCTAssertTrue(find(text(containing: "Table. Kind: Thin, Time: 15 minutes")), "The table isn't there.")
        XCTAssertTrue(find(text(containing: "Easy pancakes")), "The answer doesn't name its sources.")
        XCTAssertFalse(app.buttons["Search the web"].exists, "It offers a search it has already made.")
        snap("An everyday answer")
        try auditElements(labelled: ["Easy pancakes", "Better batter"], on: "An everyday answer's sources")

        put("Which one?")
        XCTAssertTrue(answer("The thin one. It is the quickest to make.").waitForExistence(timeout: 10),
                      "The follow-up wasn't answered.")

        // Holding an answer offers it as a file. iOS's own save sheet says where it goes, so this stops before it.
        answer("The thin one. It is the quickest to make.").press(forDuration: 1.2)
        for choice in ["Save as PDF", "Save as Word", "Make a document"] {
            XCTAssertTrue(app.buttons[choice].firstMatch.waitForExistence(timeout: 5), "Holding an answer has no \(choice).")
        }
        snap("Holding an answer")

        // Made into a document, its words can be gone over first.
        app.buttons["Make a document"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Make a document"].waitForExistence(timeout: 5), "Make a document didn't open.")
        XCTAssertTrue(find(app.buttons["document-pdf"].firstMatch) && app.buttons["document-word"].firstMatch.exists, "It can't be saved as a file.")
        snap("Make a document")
    }

    /// "Put this conversation in a document": Claude writes up what it has already seen, and a card offers it.
    @MainActor
    func testMakesADocumentOfTheConversation() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch", "-InglenookSeedEveryday"])
        open("Ask")
        put("How do I make pancakes?")
        let agree = app.buttons["Agree and send"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        XCTAssertTrue(text(containing: "Whisk flour, egg and milk.").waitForExistence(timeout: 10), "The answer didn't come.")

        put("Put this conversation in a document")
        XCTAssertTrue(text(containing: "I've made a PDF of what we've found.").waitForExistence(timeout: 10), "No document was made.")
        let open = app.buttons["document-card-open"].firstMatch
        XCTAssertTrue(find(open) && find(app.buttons["document-card-save"].firstMatch), "The card has no way to open or save it.")
        snap("A document of the conversation")
        open.tap()
        XCTAssertTrue(app.navigationBars["Make a document"].waitForExistence(timeout: 5), "The document didn't open.")
        XCTAssertTrue(find(app.buttons["document-markdown"].firstMatch), "It can't be saved as Markdown.")
    }

    /// A message that got no answer still goes with the next ones (Michael's recording, 31 Dec 2026). The first question
    /// fails, as when the connection drops ("-InglenookEverydayFailsFirst"), and `EverydaySeed` answers the last one
    /// from what the request carried. The PC is invented.
    @MainActor
    func testAMessageThatGotNoAnswerStillGoesWithTheNext() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedWebSearch", "-InglenookSeedEveryday", "-InglenookEverydayFailsFirst"])
        open("Ask")
        put("Gaming PC parts: Ryzen 5 5600X, 16 GB DDR4, RTX 3060 Ti")
        let agree = app.buttons["Agree and send"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        put("Should I upgrade my gaming device?")
        XCTAssertTrue(text(containing: "It depends on what you have now.").waitForExistence(timeout: 15),
                      "The question after one that failed wasn't answered.")
        put("Can you see the specs higher in the conversation?")
        XCTAssertTrue(text(containing: "Yes. You have a Ryzen in it.").waitForExistence(timeout: 15),
                      "The message that got no answer didn't go with the next ones.")
        XCTAssertFalse(text(containing: "I can't see any specs").exists, "Claude says nothing was shared.")
        snap("An earlier message that got no answer is still seen")
    }

    private static let withAPicture = ["-InglenookSeedWebSearch", "-InglenookSeedEveryday", "-InglenookSeedAskPicture"]

    /// A picture with a person in it, on a child's device (1 Jan 2027): it says why it can't go, and the only thing to do is
    /// take it out. The picture is drawn, and what was found in it is invented (`AskPictureSeed`).
    @MainActor
    func testAChildsPictureWithAPersonStops() throws {
        try launch(brain: .scripted, arguments: Self.withAPicture + ["person", "child"])
        open("Ask")
        let why = "There's a person in this picture, so it can't be sent."
        XCTAssertTrue(app.descendants(matching: .any)["picture-stopped"].firstMatch.waitForExistence(timeout: 15), "It doesn't say why.")
        XCTAssertTrue(text(containing: why).exists)
        snap("A child's picture that can't go")
        for way in ["Crop", "Crop it", "Send to Claude", "Don't send"] {
            XCTAssertFalse(app.buttons[way].firstMatch.exists, "A child is offered \(way).")
        }
        app.navigationBars.buttons["Take it out"].firstMatch.tap()
        XCTAssertTrue(text(containing: why).waitForNonExistence(timeout: 5), "The picture is still there.")
        // The sheet came up over the day, before the conversation could be opened.
        let send = app.buttons["ask-send"].firstMatch
        if !send.waitForExistence(timeout: 2) { open("Ask") }
        XCTAssertTrue(send.waitForExistence(timeout: 5), "The conversation has no Send.")
        XCTAssertFalse(send.isEnabled, "There is something left to send.")
    }

    /// An adult is told of a person and a page before either goes. Don't send keeps the picture by the box, and only
    /// the tap sends it.
    @MainActor
    func testAnAdultIsToldWhatWasFound() throws {
        try launch(brain: .scripted, arguments: Self.withAPicture + ["both"])
        open("Ask")
        XCTAssertTrue(text(containing: "You'll be asked before it goes to Claude.").waitForExistence(timeout: 15), "Nothing is said beside the box.")
        let send = app.buttons["ask-send"].firstMatch, told = app.descendants(matching: .any)["picture-check"].firstMatch
        send.tap()
        let agree = app.buttons["Agree and send"].firstMatch
        if agree.waitForExistence(timeout: 5) { agree.tap() }
        XCTAssertTrue(told.waitForExistence(timeout: 15), "It went without being asked about.")
        XCTAssertTrue(told.label.contains("There's a person and a page of writing in this picture."), told.label)
        XCTAssertTrue(told.label.contains("api.anthropic.com") && told.label.contains("can't be called back"), told.label)
        snap("What was found in a picture")
        app.navigationBars.buttons["Don't send"].firstMatch.tap()
        XCTAssertTrue(text(containing: "OK, not sent.").waitForExistence(timeout: 5), "It doesn't say that nothing went.")

        send.tap()
        XCTAssertTrue(told.waitForExistence(timeout: 15), "The second time it wasn't asked about.")
        XCTAssertTrue(find(app.buttons["picture-check-send"].firstMatch), "There is no way to send it.")
        app.buttons["picture-check-send"].firstMatch.tap()
        XCTAssertTrue(text(containing: "It is an invented drawing of a blue square.").waitForExistence(timeout: 15), "The tap didn't send it.")
    }
}
