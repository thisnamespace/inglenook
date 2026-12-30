import XCTest

/// Invite an adult when iCloud won't get the invite ready (30 Dec 2026). iCloud isn't asked: "-InglenookInviteTrouble" gives
/// the answer, for Sam's invented family.
extension FlowTests {
    @MainActor
    func testAnInviteThatIsNotReadySaysWhy() throws {
        for (trouble, words) in [("signInAgain", "Open Settings and tap your name"), ("tookTooLong", "taking too long")] {
            try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedSteps", "-InglenookInviteTrouble", trouble, "-InglenookOpenSettings", "family"])
            let invite = app.buttons["family-invite"].firstMatch
            XCTAssertTrue(find(invite, swipes: 15), "Family has no Invite an adult.")
            invite.tap()
            XCTAssertTrue(text(containing: words).waitForExistence(timeout: 5), "It doesn't say why there is no invite.")
            XCTAssertTrue(invite.isEnabled, "It can't be tried again.")
            snap("Invite, \(trouble)")
            app.terminate()
        }
    }
}
