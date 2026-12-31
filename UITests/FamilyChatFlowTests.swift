import XCTest

/// The family's chat (30 Dec 2026) on one phone, with an invented Robin on the other (`FamilyChatSeed`). Nothing is sent:
/// what two phones do together is tested in core with a fake iCloud.
extension FlowTests {
    private static let chat = ["-InglenookSeedBoard", "-InglenookSeedFamilyChat", "-InglenookOpenSettings", "familychat"]

    @MainActor
    private func write(_ words: String) {
        type(words, into: app.textFields["family-chat-words"].exists ? app.textFields["family-chat-words"] : app.textViews["family-chat-words"])
    }

    /// Inglenook says nothing to a message to Robin, and answers one that calls it by name.
    @MainActor
    func testInglenookAnswersInTheFamilyChatOnlyWhenAsked() throws {
        try launch(brain: .scripted, script: ["lighter": ["reply": "The grey one is lighter."]], arguments: Self.chat)
        XCTAssertTrue(text(containing: "The red one looks good to me").waitForExistence(timeout: 10), "Robin's message isn't there.")
        write("Which one is lighter?")
        app.buttons["family-chat-send"].tap()
        XCTAssertTrue(text(containing: "Which one is lighter?").waitForExistence(timeout: 5), "It wasn't sent.")
        XCTAssertFalse(text(containing: "The grey one is lighter").waitForExistence(timeout: 3), "It answered without being asked.")
        // With nothing typed, it answers the last message.
        app.buttons["family-chat-ask"].tap()
        XCTAssertTrue(text(containing: "The grey one is lighter").waitForExistence(timeout: 10), "It didn't answer when asked.")
        XCTAssertTrue(find(text(containing: "Answered by Apple's on-device AI")), "It doesn't say which brain answered.")
        snap("Asked in the family chat")
    }

    /// Whatever it proposes waits on this phone.
    @MainActor
    func testAChangeProposedInTheFamilyChatWaits() throws {
        let reply: [String: Any] = ["reply": "I can put that on your list.", "actions": [["tool": "reminders.create", "arguments": ["title": "Measure the cupboard"]]]]
        try launch(brain: .scripted, script: ["cupboard": reply], arguments: Self.chat)
        write("Ingle, remind me to measure the cupboard")
        app.buttons["family-chat-send"].tap()
        // Reminders are at Read only in the seed, so it says why nothing was put down, and never does it.
        XCTAssertTrue(text(containing: "A change wasn't put down").waitForExistence(timeout: 10), "It didn't say the change was refused.")
        snap("A change refused in the family chat")
    }

    /// The way in is over Family's places, and only while the chat is on.
    @MainActor
    func testFamilyOpensTheFamilyChat() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedFamilyChat"])
        openFamily()
        let row = app.buttons["family-chat"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Family has no way to its chat.")
        snap("Family, with its chat")
        row.tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5) || app.buttons["way-out"].firstMatch.waitForExistence(timeout: 5), "The chats don't open.")
        app.terminate()

        try launch(arguments: ["-InglenookSeedBoard"])
        openFamily()
        XCTAssertFalse(row.exists, "The chat shows while it is off.")
    }

    @MainActor
    func testAnOptionIsTypedLikedAndChosen() throws {
        try launch(arguments: Self.chat)
        write("option: the blue one, £99")
        app.buttons["family-chat-send"].tap()
        XCTAssertTrue(find(text(containing: "the blue one")), "The option isn't there.")
        reach(app.buttons["Like it"].firstMatch)
        XCTAssertTrue(app.buttons["You like it"].firstMatch.waitForExistence(timeout: 5), "It wasn't liked.")
        reach(app.buttons["family-chat-choose"].firstMatch)
        reach(app.buttons["family-chat-shopping"].firstMatch)
        // Said over the button just tapped, in view of it.
        XCTAssertTrue(text(containing: "On your shopping list").waitForExistence(timeout: 5), "It isn't on the list.")
        snap("An option chosen")
        reach(app.buttons["Undo, we're still deciding"].firstMatch)
        XCTAssertTrue(app.buttons["family-chat-shopping"].waitForNonExistence(timeout: 5), "Undo left it chosen.")
    }

    /// A security code is refused with a plain line, and what was typed stays to be put right.
    @MainActor
    func testASecurityCodeIsRefusedInTheFamilyChat() throws {
        try launch(arguments: Self.chat)
        write("Your verification code is 482913")
        app.buttons["family-chat-send"].tap()
        XCTAssertTrue(find(text(containing: "looks like a security code")), "It didn't say why.")
        snap("Refused in the family chat")
    }

    /// A conversation is looked over first, and only what the other adult may see goes.
    @MainActor
    func testAConversationBecomesAFamilyChat() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedFamilyChat", "-InglenookSeedFamilyChatEmpty", "-InglenookOpenSettings", "familychats"])
        XCTAssertTrue(app.staticTexts["No chats yet"].waitForExistence(timeout: 10), "It isn't the empty screen.")
        type("We need a new hoover", into: app.textFields["family-chat-first"].exists ? app.textFields["family-chat-first"] : app.textViews["family-chat-first"])
        hideKeyboard()
        reach(app.buttons["family-chat-start"])
        XCTAssertTrue(app.buttons["family-chat-ask"].waitForExistence(timeout: 5), "The chat didn't open.")
        snap("A family chat, started")

        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedFamilyChat", "-InglenookOpenSettings", "familychatstart"])
        XCTAssertTrue(text(containing: "an amount of money").waitForExistence(timeout: 10), "It doesn't warn about the price.")
        snap("A conversation, looked over")
        reach(app.buttons["start-family-chat-without"])
        XCTAssertTrue(text(containing: "Which hoovers are good on stairs?").waitForExistence(timeout: 5), "The conversation isn't in the chat.")
        XCTAssertFalse(text(containing: "Is £95 a fair price").exists, "What was left out is in the chat.")
    }

    /// Robin has said yes to a company. Sam is asked once, and can take it back.
    @MainActor
    func testAYesToACompanyIsAskedForOnce() throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedFamilyChat", "-InglenookSeedFamilyChatYes", "-InglenookOpenSettings", "familychat"])
        XCTAssertTrue(find(text(containing: "May this chat's messages go to Anthropic")), "It isn't asked.")
        snap("A yes to give")
        reach(app.buttons["family-chat-agree"].firstMatch)
        XCTAssertTrue(app.buttons["family-chat-agree"].waitForNonExistence(timeout: 5), "It asked again.")
    }
}
