import XCTest

/// What the family's own home can do through the services it holds, with an invented home played on the simulator
/// (`HomeAbilitySeed`). Nothing is sent.
extension FlowTests {
    private static let linked = ["-InglenookSeedBoard", "-InglenookHomeLink", "YES", "-InglenookSeedHomeLink", "-InglenookSeedFromHome"]

    /// A card is read and said yes to, a request waits for a tap, and it is taken back.
    @MainActor
    func testARequestWaitsForATapAndIsTakenBack() throws {
        try launch(arguments: Self.linked + ["-InglenookSeedFromHomeNew", "-InglenookOpenSettings", "fromhomechange"])
        let yes = app.switches["home-ability-yes"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 10), "There is no card to say yes on.")
        XCTAssertFalse(app.buttons["home-ability-ask"].exists, "It can be asked for before anybody said yes.")
        if yes.switches.firstMatch.exists { yes.switches.firstMatch.tap() } else { yes.tap() }
        let field = app.textFields["Film"].firstMatch.waitForExistence(timeout: 5) ? app.textFields["Film"].firstMatch : app.textViews["Film"].firstMatch
        type("The Clockwork Kite", into: field)
        reach(app.buttons["home-ability-ask"].firstMatch)
        XCTAssertTrue(find(text(containing: "Film: The Clockwork Kite")), "It doesn't say what will happen.")
        snap("A request, waiting")
        reach(app.buttons["home-ability-do"].firstMatch)
        XCTAssertTrue(find(text(containing: "Done. Ask for a film.")), "It wasn't done.")
        reach(app.buttons["home-ability-undo"].firstMatch)
        XCTAssertTrue(find(text(containing: "Taken back.")), "It wasn't taken back.")
    }

    /// A photo's question is answered in words, a fact is kept from it, and the next one never asks who a child is.
    @MainActor
    func testAPhotoIsRemembered() throws {
        try launch(arguments: Self.linked + ["-InglenookOpenSettings", "homeremember"])
        XCTAssertTrue(find(text(containing: "Who's this with")), "The first photo isn't asked about.")
        let field = app.textFields["remember-answer"].firstMatch.exists ? app.textFields["remember-answer"].firstMatch : app.textViews["remember-answer"].firstMatch
        type("That's Auntie Jo", into: field)
        reach(app.buttons["remember-keep"].firstMatch)
        XCTAssertTrue(find(text(containing: "Kept with the photo.")), "The words weren't kept.")
        reach(app.buttons["home-fact-keep"].firstMatch)
        XCTAssertTrue(find(text(containing: "Where was this?")), "The next photo isn't asked about.")
        snap("Remember this?")
        reach(app.buttons["Skip"].firstMatch)
        // The home couldn't say that the third isn't a child.
        XCTAssertTrue(find(text(containing: "doing here?")), "The third photo isn't asked about in another way.")
        XCTAssertFalse(text(containing: "Who's this").exists, "It asked who somebody's child is.")
        reach(app.buttons["Don't ask about this one"].firstMatch)
        XCTAssertTrue(find(text(containing: "That's all for now")), "It doesn't end.")
    }
}
