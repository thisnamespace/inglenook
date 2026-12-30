import XCTest

/// The family's AI key (30 Dec 2026), with an invented family and invented keys: one is added once and never shown again,
/// one someone else added can be deleted from this phone, and at the month's limit a person's own key is used only when
/// they say so. Nothing goes anywhere: `FamilyKeySeed`.
extension FlowTests {
    private func familyKey(_ mode: String, opening screen: String? = nil) -> [String] {
        ["-InglenookSeedBoard", "-InglenookSeedFamilyKey", mode] + (screen.map { ["-InglenookOpenSettings", $0] } ?? [])
    }

    @MainActor
    func testAFamilyKeyIsAddedOnceAndNotShownAgain() throws {
        try launch(arguments: familyKey("none", opening: "familykey"))
        let field = app.secureTextFields["family-key-field"].firstMatch
        XCTAssertTrue(find(field), "There is nowhere to type the family's key.")
        field.tap()
        field.typeText("typed-family-key-0001")
        hideKeyboard()
        reach(app.buttons["family-key-add"].firstMatch)
        XCTAssertTrue(text(containing: "Added by you").waitForExistence(timeout: 5), "The key wasn't added.")
        XCTAssertFalse(app.secureTextFields["family-key-field"].exists, "There is still a field with the key in it.")
        XCTAssertFalse(text(containing: "typed-family-key").exists, "The key is on the screen.")
        snap("The family's AI key, added")
    }

    @MainActor
    func testSomeoneElsesFamilyKeyIsDeletedFromThisPhone() throws {
        try launch(arguments: familyKey("theirs", opening: "familykey"))
        XCTAssertTrue(text(containing: "Added by Robin").waitForExistence(timeout: 10), "It doesn't say who added it.")
        XCTAssertFalse(app.buttons["$50 a month"].exists, "Someone who didn't add it can change its limit.")
        reach(app.buttons["family-key-delete"].firstMatch)
        app.buttons["Delete"].firstMatch.tap()
        XCTAssertTrue(app.buttons["family-key-again"].firstMatch.waitForExistence(timeout: 5), "It wasn't deleted, or can't be had again.")
        XCTAssertFalse(text(containing: "Added by Robin").exists, "The key is still there.")
        snap("The family's AI key, deleted from this phone")
    }

    @MainActor
    func testAtTheFamilysLimitTheirOwnKeyWaitsToBeChosen() throws {
        try launch(brain: .scripted, script: ["goldfish": ["reply": "How about Biscuit?"]], arguments: familyKey("used"))
        open("Ask")
        type("Think of a name for a goldfish", into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        hideKeyboard()
        XCTAssertTrue(text(containing: "The family key's $20 for the month is used.").waitForExistence(timeout: 10), "It went past the family's limit.")
        XCTAssertFalse(app.buttons["Agree and send"].exists, "It got as far as sending.")
        XCTAssertFalse(app.buttons["cost-once"].exists, "Someone who doesn't pay for it may go over.")
        snap("The family's month is used")
        reach(app.buttons["cost-ownKey"].firstMatch)
        let agree = app.buttons["Agree and send"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 10), "Their own key wasn't used.")
        agree.tap()
        XCTAssertTrue(answer("How about Biscuit?").waitForExistence(timeout: 10), "The question that waited wasn't answered.")
    }
}
