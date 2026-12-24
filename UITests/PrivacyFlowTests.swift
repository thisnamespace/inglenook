import XCTest

/// Flows for the promise itself: what may leave the device, and that it can all be taken back.
/// Nothing here reaches the network: the cloud brain is chosen, but the send is declined.
final class PrivacyFlowTests: FlowTestCase {
    /// Choosing a cloud brain allows its host and no other, and the first question shows what
    /// would go before anything is sent. Don't send sends nothing.
    @MainActor
    func testACloudBrainAsksBeforeTheFirstSend() throws {
        try launch()
        openSettings()
        reach(button(startingWith: "Brain"))
        choose("Claude (Anthropic)", for: "Brain")
        type("not-a-real-key", into: app.secureTextFields["API key"].firstMatch)
        app.buttons["Save key"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Saved")).firstMatch.waitForExistence(timeout: 5), "The key was not saved.")
        snap("Claude chosen with a key")
        goBack()
        XCTAssertTrue(find(app.staticTexts["Inglenook may contact only: api.anthropic.com."].firstMatch),
                      "Settings doesn't list the one host the brain may reach.")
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

        openSettings()
        reach(app.buttons["Sent log"].firstMatch)
        XCTAssertTrue(app.staticTexts["Nothing sent"].waitForExistence(timeout: 5), "The Sent log lists a send that was declined.")
        snap("Sent log is empty")
    }

    /// Erase takes back grants and everything Inglenook has kept.
    @MainActor
    func testEraseForgetsGrantsAndMemory() throws {
        try launch()
        turnOn("Memory")
        openSettings()
        XCTAssertTrue(button(startingWith: "Connections").label.contains("1 on"))
        reach(app.buttons["What Inglenook knows"].firstMatch)
        let fact = "Robin drives on Tuesdays"
        type(fact, into: app.textFields["Add a fact, such as who drives on Tuesdays"].firstMatch)
        app.buttons["Remember"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[fact].waitForExistence(timeout: 5))
        goBack()

        reach(button(startingWith: "Erase all Inglenook data"))
        let erase = app.buttons["Erase"].firstMatch
        XCTAssertTrue(erase.waitForExistence(timeout: 5), "Erase did not ask first.")
        snap("Erase asks first")
        erase.tap()

        openSettings()
        XCTAssertTrue(find(button(startingWith: "Connections")))
        XCTAssertTrue(button(startingWith: "Connections").label.contains("All off"), "A source is still on after Erase.")
        reach(app.buttons["What Inglenook knows"].firstMatch)
        XCTAssertFalse(app.staticTexts[fact].waitForExistence(timeout: 2), "A fact is still in What Inglenook knows after Erase.")
        snap("What Inglenook knows empty after Erase")
    }
}
