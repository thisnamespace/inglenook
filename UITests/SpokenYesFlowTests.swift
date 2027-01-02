import UIKit
import XCTest

/// Asked for in the person's own words, said back, and added with a yes (30 Dec 2026). `-InglenookReadsAdds` lets plain
/// code read them beside the scripted brain, as it does in the app.
extension FlowTests {
    @MainActor
    private func send(_ words: String) {
        type(words, into: growingField)
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
    }

    /// Done as soon as it is asked for, and said back: "add dentist tomorrow at 10", "no, make it eleven", then "stop".
    @MainActor
    func testWhatIsAskedForIsDoneAndSaidBack() throws {
        let title = unique("Dentist")
        try launch(brain: .scripted, arguments: ["-InglenookReadsAdds"])
        turnOn("Calendars")
        open("Ask")
        send("Add \(title) tomorrow at 10")
        XCTAssertTrue(text(containing: "Added \(title) on ").waitForExistence(timeout: 10), "It wasn't added and said back.")
        XCTAssertTrue(text(containing: "from 10:00 to 11:00").exists, "It doesn't say when.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "It waited for a tap.")
        XCTAssertTrue(find(app.buttons["Undo"].firstMatch), "There is no Undo.")
        snap("Done and said back")
        send("No, make it eleven")
        XCTAssertTrue(text(containing: "from 11:00 to 12:00").waitForExistence(timeout: 10), "It wasn't put right.")
        open("Today")
        showDay(1)
        XCTAssertTrue(find(eventRow(title)), "It isn't in the calendar.")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS '10:00'", title)).firstMatch.exists, "The first one is still there.")
        open("Ask")
        send("Stop")
        XCTAssertTrue(text(containing: "OK, that's undone.").waitForExistence(timeout: 10), "It wasn't taken back.")
        open("Today")
        showDay(1)
        XCTAssertFalse(eventRow(title).exists, "It is still in the calendar.")
    }

    /// Settings, AI, When I ask, starts at doing it.
    @MainActor
    func testWhenIAskIsInSettings() throws {
        try launch()
        openSettings("ai")
        XCTAssertTrue(find(text(containing: "Ask me first")), "The choice isn't there.")
        XCTAssertTrue(find(text(containing: "I do what you ask, say what I did")), "It doesn't start at doing it.")
        snap("When I ask")
        reach(text(containing: "Ask me first"))
        XCTAssertTrue(find(text(containing: "I say it back and your yes does it")), "It didn't change.")
        snap("When I ask, asking first")
    }

    /// With Ask me first: "Add dentist tomorrow at 10", "make it eleven", "yes", then "undo".
    @MainActor
    func testAYesAddsWhatWasSaidBack() throws {
        let title = unique("Dentist")
        try launch(brain: .scripted, arguments: ["-InglenookReadsAdds", "-InglenookAsksFirst"])
        turnOn("Calendars")
        open("Ask")
        send("Add \(title) tomorrow at 10")
        XCTAssertTrue(text(containing: "from 10:00 to 11:00").waitForExistence(timeout: 10), "It wasn't said back.")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "The tap has gone.")
        snap("Said back, with its card")
        send("No, make it eleven")
        XCTAssertTrue(text(containing: "from 11:00 to 12:00").waitForExistence(timeout: 10), "It wasn't put right.")
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Confirm'")).count, 1, "The first one is still waiting.")
        send("Yes please")
        XCTAssertTrue(text(containing: "Added \(title) to ").waitForExistence(timeout: 10), "A yes didn't add it.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "Its card is still there.")
        XCTAssertTrue(find(app.buttons["Undo"].firstMatch), "There is no Undo.")
        snap("Added with a yes")
        send("No, take it off")
        XCTAssertTrue(text(containing: "OK, that's undone.").waitForExistence(timeout: 10), "It wasn't taken off.")
        open("Today")
        showDay(1)
        XCTAssertFalse(eventRow(title).exists, "It is still in the calendar.")
    }

    /// Asked to delete an event, a yes to hearing it said back does it, with Undo, and the question says a file can't be
    /// put back. With a bank holiday or an invitation in sight the brain was shown someone else's words, so only the tap
    /// does it, on a card that says where the event goes.
    @MainActor
    func testAnEventAskedToGoIsSaidBackOrTakesTheTap() throws {
        let title = unique("Vet")
        try launch(brain: .scripted, script: [
            "cancel": ["reply": "I can delete it.", "actions": [["tool": "calendar.delete", "arguments": ["eventID": "{{id:\(title)}}"]]]]
        ])
        turnOn("Calendars")
        addEvent(title)
        open("Ask")
        send("Please cancel the vet")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "The delete has no card.")
        if text(containing: "I'll delete \(title) on ").exists {
            XCTAssertTrue(text(containing: "but not a file attached to it").exists, "It doesn't say a file is lost.")
            snap("A delete said back")
            send("Yes, delete it")
            XCTAssertTrue(find(app.buttons["Undo"].firstMatch), "A yes didn't delete it, or there is no Undo.")
        } else {
            XCTAssertTrue(find(text(containing: "Recently deleted for 30 days")), "The card doesn't say where it goes.")
            snap("A delete on its card")
            reach(app.buttons["Confirm"].firstMatch)
        }
        XCTAssertTrue(app.buttons["Confirm"].firstMatch.waitForNonExistence(timeout: 5), "Its card is still there.")
        open("Today")
        XCTAssertFalse(eventRow(title).exists, "It is still in the calendar.")
    }

    /// "No" takes the card away, and a yes after something else has been talked about adds nothing.
    @MainActor
    func testANoLeavesItOutAndALateYesNeedsTheTap() throws {
        let title = unique("Dentist")
        try launch(brain: .scripted, script: ["joke": ["reply": "Why did the chicken cross the road."]], arguments: ["-InglenookReadsAdds", "-InglenookAsksFirst"])
        turnOn("Calendars")
        open("Ask")
        send("Add \(title) tomorrow at 10")
        XCTAssertTrue(text(containing: "Shall I?").waitForExistence(timeout: 10), "It wasn't said back.")
        send("No thanks")
        XCTAssertTrue(text(containing: "OK, I've left it out.").waitForExistence(timeout: 10), "A no wasn't taken.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "Its card is still there.")

        send("Add \(title) tomorrow at 3")
        XCTAssertTrue(text(containing: "from 15:00 to 16:00").waitForExistence(timeout: 10), "It wasn't said back.")
        send("Tell me a joke")
        XCTAssertTrue(answer("Why did the chicken cross the road.").waitForExistence(timeout: 10), "It didn't answer.")
        send("Yes")
        XCTAssertTrue(text(containing: "We've talked about something else since, so it needs your tap").waitForExistence(timeout: 10), "The yes was taken for it.")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "The tap has gone.")
        snap("A late yes")
        reach(app.buttons["Skip"].firstMatch)
    }

    /// The same words pasted in may be someone else's: they go on a card, and nothing is said back for a yes.
    @MainActor
    func testPastedWordsAreNotSaidBackForAYes() throws {
        let title = unique("Dentist")
        try launch(brain: .scripted, script: [title: ["reply": "That reads like an appointment."]],
                   arguments: ["-InglenookReadsAdds", "-InglenookGuessesPastes"])
        turnOn("Calendars")
        open("Ask")
        UIPasteboard.general.string = "Add \(title) tomorrow at 10"
        let field = growingField
        XCTAssertTrue(field.waitForExistence(timeout: 5), "There is nowhere to type.")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "The keyboard didn't come up.")
        field.press(forDuration: 1.2)
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Paste'")).firstMatch
        XCTAssertTrue(paste.waitForExistence(timeout: 5), "The box doesn't offer Paste.")
        paste.tap()
        app.buttons.matching(NSPredicate(format: "label == %@", "Send")).firstMatch.tap()
        XCTAssertTrue(text(containing: "came from words someone else wrote, so it needs your tap").waitForExistence(timeout: 10), "It doesn't say that it needs a tap.")
        XCTAssertTrue(find(app.buttons["Confirm"].firstMatch), "What was pasted has no card.")
        XCTAssertFalse(text(containing: "Shall I?").exists, "A yes would add what was pasted.")
    }

    /// "Add milk to the shopping list" with a brain: straight on Inglenook's own list, with Undo, and nothing switched on.
    @MainActor
    func testMilkGoesStraightOnTheShoppingList() throws {
        try launch(brain: .scripted)
        open("Ask")
        send("Add milk to the shopping list")
        XCTAssertTrue(text(containing: "Added milk to the shopping list.").waitForExistence(timeout: 10), "It isn't on the list.")
        XCTAssertFalse(app.buttons["Confirm"].exists, "It waited for a tap.")
        snap("Milk on the list")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(text(containing: "Undone.").waitForExistence(timeout: 5), "It wasn't taken off.")
    }

    /// The same with no brain, from Quick add.
    @MainActor
    func testMilkGoesOnTheShoppingListWithNoBrain() throws {
        try launch()
        open("Ask")
        type("Add milk to the shopping list", into: growingField)
        hideKeyboard()
        let add = app.buttons["quick-add-shopping"].firstMatch
        XCTAssertTrue(find(add), "Quick add doesn't see that it is shopping.")
        add.tap()
        XCTAssertTrue(text(containing: "Added milk to the shopping list.").waitForExistence(timeout: 5), "It isn't on the list.")
        snap("Milk on the list, with no brain")
        reach(app.buttons["Undo"].firstMatch)
        XCTAssertTrue(text(containing: "Undone.").waitForExistence(timeout: 5), "It wasn't taken off.")
    }
}
