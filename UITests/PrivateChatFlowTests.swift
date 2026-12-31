import XCTest

/// Private chats (30 Dec 2026): started and ended in words and by a tap, with nothing of one in Past conversations.
/// Every word is invented.
extension FlowTests {
    @MainActor
    private func tell(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
    }

    @MainActor
    private var bar: XCUIElement { app.descendants(matching: .any).matching(identifier: "private-chat-bar").firstMatch }

    /// "Don't save this", part-way through an ordinary conversation: a new private one, with the old one as it was.
    @MainActor
    func testAPrivateChatIsNeverKept() throws {
        try launch(brain: .scripted, script: ["move house": ["reply": "Choose a quiet moment."]],
                   arguments: ["-InglenookSeedAskThread", "-InglenookOpenTab", "Ask"])
        XCTAssertTrue(text(containing: "Add the vet for Percy").waitForExistence(timeout: 8))
        tell("Don't save this")
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Nothing says that it is private.")
        XCTAssertFalse(text(containing: "Add the vet for Percy").exists, "The ordinary conversation is still on screen.")
        XCTAssertTrue(find(text(containing: "comes back when you end it, as it was")), "It doesn't say where the old one is.")
        XCTAssertFalse(app.buttons["Past conversations"].exists)
        snap("A private chat, as it starts")
        tell("How do I tell Ella we might move house?")
        XCTAssertTrue(answer("Choose a quiet moment.").waitForExistence(timeout: 10), "It wasn't answered.")
        XCTAssertTrue(bar.exists)
        snap("A private chat, answered")
        app.buttons["private-end"].firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "It didn't end.")
        XCTAssertFalse(text(containing: "How do I tell Ella").exists, "Its words are still there.")
        XCTAssertTrue(find(text(containing: "The private chat has ended. None of it was saved.")), "It doesn't say it ended.")
        // The screen is on how it ended, at the foot of the thread, so the old question is above.
        XCTAssertTrue(findAbove(text(containing: "Add the vet for Percy")), "The conversation from before didn't come back.")
        snap("After a private chat")
        app.buttons["Past conversations"].firstMatch.tap()
        let open = app.descendants(matching: .any).matching(identifier: "conversation-open-now").firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5) && open.label.contains("What's on this week?"), "Past conversations doesn't say which is open.")
        XCTAssertFalse(button(startingWith: "How do I tell Ella").exists, "The private one is in Past conversations.")
        snap("Past conversations after a private chat")
    }

    /// From the conversation's menu, and ended there.
    @MainActor
    func testAPrivateChatStartsFromTheMenu() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookOpenTab", "Ask"])
        let menu = app.buttons["conversation-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "The conversation has no menu.")
        menu.tap()
        let start = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start a private chat'")).firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        snap("The conversation's menu")
        start.tap()
        XCTAssertTrue(bar.waitForExistence(timeout: 5), "Nothing says that it is private.")
        menu.tap()
        app.buttons.matching(NSPredicate(format: "label == 'End private chat' AND identifier != 'private-end'")).firstMatch.tap()
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "The menu didn't end it.")
    }

    /// Ended in words, with a change nobody confirmed: it goes too, and that is said.
    @MainActor
    func testAnUnconfirmedChangeGoesWithAPrivateChat() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedPrivateChat", "turns", "-InglenookOpenTab", "Ask"])
        XCTAssertTrue(bar.waitForExistence(timeout: 8))
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "Its change has no button.")
        snap("A private chat with a change waiting")
        tell("End the private chat")
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "Saying so didn't end it.")
        XCTAssertTrue(find(text(containing: "1 change you hadn't confirmed went with it")))
        XCTAssertFalse(app.buttons["Confirm"].exists, "A change nobody confirmed is still waiting.")
    }

    /// Something that would be kept is asked about first, and kept only on a yes.
    @MainActor
    func testAPrivateChatAsksBeforeItKeepsSomething() throws {
        try launch(brain: .scripted, arguments: ["-InglenookSeedBoard", "-InglenookSeedBooks", "-InglenookSeedPrivateChat", "empty", "-InglenookOpenTab", "Ask"])
        XCTAssertTrue(bar.waitForExistence(timeout: 8))
        tell("I've finished The Orchard Keeper's Map")
        XCTAssertTrue(text(containing: "Shall I keep it?").waitForExistence(timeout: 10), "It didn't ask first.")
        XCTAssertTrue(find(app.buttons["private-leave-out"].firstMatch))
        snap("Shall I keep it?")
        tell("Yes")
        XCTAssertTrue(text(containing: "is down as finished").waitForExistence(timeout: 10), "A yes didn't keep it.")
    }
}
