import XCTest

/// Flows for the promise itself: what may leave the device, and that it can all be taken back.
/// Nothing here reaches the network: the cloud brain is chosen, but the send is declined.
final class PrivacyFlowTests: FlowTestCase {
    /// Choosing a cloud brain allows its host and no other, and the first question shows what
    /// would go before anything is sent. Don't send sends nothing.
    @MainActor
    func testACloudBrainAsksBeforeTheFirstSend() throws {
        try launch()
        openSettings("ai")
        choose("Claude (Anthropic)", for: "AI")
        type("not-a-real-key", into: app.secureTextFields["API key"].firstMatch)
        reach(app.buttons["Save key"].firstMatch)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Saved")).firstMatch.waitForExistence(timeout: 5), "The key was not saved.")
        snap("Claude chosen with a key")
        openSettings("privacy")
        XCTAssertTrue(find(text(containing: "It goes to Anthropic's servers.")),
                      "Privacy doesn't say where the chosen brain sends.")
        // The host is a row of its own, never in a footer (Michael's answer 97, 27 Dec 2026).
        XCTAssertTrue(find(app.staticTexts["api.anthropic.com"].firstMatch),
                      "Privacy doesn't list the one host the brain may reach.")
        snap("Only the brain's host is allowed")

        open("Ask")
        type("What's on this week?", into: growingField)
        // Not the keyboard's send key, whose identifier is also Send.
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        let decline = app.buttons["Don't send"].firstMatch
        XCTAssertTrue(decline.waitForExistence(timeout: 5), "The first send to a cloud brain didn't ask first.")
        XCTAssertTrue(app.staticTexts["Inglenook has no server and sees none of it."].exists)
        snap("Consent before the first send")
        decline.tap()
        XCTAssertTrue(text(containing: "Not sent. Nothing went to").waitForExistence(timeout: 5),
                      "Ask doesn't say the question was not sent.")
        snap("Declined, nothing sent")

        openPrivacy("Sent log")
        XCTAssertTrue(app.staticTexts["Nothing sent"].waitForExistence(timeout: 5), "The Sent log lists a send that was declined.")
        snap("Sent log is empty")
    }

    /// Everything about privacy is on one page, one tap from Settings: what the AI sends in a line, the Sent log and What
    /// Inglenook knows first, and Erase last. Help has the set-up and the tips.
    @MainActor
    func testPrivacyIsOnePageAndHelpAnother() throws {
        try launch()
        openSettings()
        XCTAssertTrue(app.buttons["settings-privacy"].firstMatch.isHittable, "Privacy is not on Settings' first screen.")
        openSettings("privacy")
        XCTAssertTrue(find(app.staticTexts["The AI runs on this device, and Inglenook may not contact any server right now."].firstMatch), "Privacy doesn't say in one line that nothing is sent.")
        XCTAssertTrue(app.buttons["Sent log"].firstMatch.isHittable, "The Sent log is not on Privacy's first screen.")
        XCTAssertTrue(app.buttons["What Inglenook knows"].firstMatch.isHittable, "What Inglenook knows is not on Privacy's first screen.")
        snap("Privacy")
        XCTAssertTrue(find(app.buttons["Done without asking"].firstMatch), "Done without asking is gone from Privacy.")
        XCTAssertTrue(find(button(startingWith: "Keep conversations for")), "Keep conversations for is gone from Privacy.")
        XCTAssertTrue(find(app.buttons["Erase all Inglenook data"].firstMatch, swipes: 8), "Erase is gone from Privacy.")

        openSettings("help")
        XCTAssertTrue(find(app.switches["Show tips"].firstMatch), "Show tips is gone from Help.")
        reach(app.buttons["settings-what-i-use"].firstMatch)
        XCTAssertTrue(app.buttons["use-days"].firstMatch.waitForExistence(timeout: 5), "Help doesn't open the set-up.")
        snap("The set-up from Help")
    }

    /// Erase takes back grants and everything Inglenook has kept.
    @MainActor
    func testEraseForgetsGrantsAndMemory() throws {
        try launch()
        turnOn("Memory")
        openSettings()
        XCTAssertTrue(button(startingWith: "Connections").label.contains("1 on"))
        openPrivacy("What Inglenook knows")
        let fact = "Robin drives on Tuesdays"
        type(fact, into: app.textFields["Add a fact"].firstMatch)
        app.buttons["Remember"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[fact].waitForExistence(timeout: 5))
        goBack()

        reach(button(startingWith: "Erase all Inglenook data"))
        let erase = app.buttons["Erase"].firstMatch
        XCTAssertTrue(erase.waitForExistence(timeout: 5), "Erase did not ask first.")
        snap("Erase asks first")
        erase.tap()

        // Back to the start: Home, with the short set-up over it, as on a first run.
        let skip = app.buttons["use-skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "The short set-up doesn't open after Erase.")
        snap("The short set-up after Erase")
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))

        openSettings()
        XCTAssertTrue(find(button(startingWith: "Connections")))
        XCTAssertTrue(button(startingWith: "Connections").label.contains("All off"), "A source is still on after Erase.")
        openPrivacy("What Inglenook knows")
        XCTAssertFalse(app.staticTexts[fact].waitForExistence(timeout: 2), "A fact is still in What Inglenook knows after Erase.")
        snap("What Inglenook knows empty after Erase")
    }
}
