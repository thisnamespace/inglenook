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
        XCTAssertTrue(find(text(containing: "It goes to Anthropic's servers.")),
                      "Settings doesn't say where the chosen brain sends.")
        // The host is a row of its own, never in a footer (Michael's answer 97, 27 Dec 2026).
        XCTAssertTrue(find(app.staticTexts["api.anthropic.com"].firstMatch),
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

    /// Settings opens on the brain and the privacy screens: the line under Brain is about the brain
    /// alone, the Sent log and What Inglenook knows need no scroll, and the guide and tips have a
    /// section of their own.
    @MainActor
    func testSettingsPutsPrivacyNearTheTop() throws {
        try launch()
        openSettings()
        XCTAssertTrue(app.staticTexts["The brain runs on this device and sends nothing."].firstMatch.waitForExistence(timeout: 5),
                      "Settings doesn't say the on-device brain sends nothing.")
        let sent = app.buttons["Sent log"].firstMatch
        let knows = app.buttons["What Inglenook knows"].firstMatch
        XCTAssertTrue(sent.isHittable, "The Sent log is not on Settings' first screen.")
        XCTAssertTrue(knows.isHittable, "What Inglenook knows is not on Settings' first screen.")
        // A row below the screen isn't made yet, so People not existing means it is lower down.
        let people = button(startingWith: "People")
        if people.exists {
            XCTAssertLessThan(sent.frame.minY, people.frame.minY, "Privacy is not above the family's rows.")
        }
        snap("Settings opens on the brain and privacy")
        XCTAssertTrue(find(app.buttons["Done without asking"].firstMatch), "Done without asking is gone from Settings.")
        XCTAssertTrue(find(button(startingWith: "Keep conversations for")), "Keep conversations for is gone from Settings.")
        XCTAssertTrue(find(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", "Help")).firstMatch), "Settings has no Help section.")
        XCTAssertTrue(find(app.switches["Show tips"].firstMatch), "Show tips is gone from Settings.")
        reach(app.buttons["Set-up guide"].firstMatch)
        XCTAssertTrue(app.staticTexts["Your answers"].firstMatch.waitForExistence(timeout: 5), "The guide doesn't open on the list of answers.")
        XCTAssertTrue(button(startingWith: "Go through all six again").exists, "The six questions can't be gone through.")
        snap("Set-up guide from Help")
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
        type(fact, into: app.textFields["Add a fact"].firstMatch)
        app.buttons["Remember"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[fact].waitForExistence(timeout: 5))
        goBack()

        reach(button(startingWith: "Erase all Inglenook data"))
        let erase = app.buttons["Erase"].firstMatch
        XCTAssertTrue(erase.waitForExistence(timeout: 5), "Erase did not ask first.")
        snap("Erase asks first")
        erase.tap()

        // Back to the start: Today, with the short set-up over it, as on a first run.
        let skip = app.buttons["use-skip"].firstMatch
        XCTAssertTrue(skip.waitForExistence(timeout: 5), "The short set-up doesn't open after Erase.")
        snap("The short set-up after Erase")
        skip.tap()
        XCTAssertTrue(skip.waitForNonExistence(timeout: 5))

        openSettings()
        XCTAssertTrue(find(button(startingWith: "Connections")))
        XCTAssertTrue(button(startingWith: "Connections").label.contains("All off"), "A source is still on after Erase.")
        reach(app.buttons["What Inglenook knows"].firstMatch)
        XCTAssertFalse(app.staticTexts[fact].waitForExistence(timeout: 2), "A fact is still in What Inglenook knows after Erase.")
        snap("What Inglenook knows empty after Erase")
    }
}
