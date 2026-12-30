import UIKit
import XCTest

/// Collections from files: a catalogue read into a checklist with its pictures. The file is made here, of
/// invented things, and handed over as the app launches, since a test can't work the system's file picker.
extension FlowTests {
    @MainActor
    func testACatalogueAddsThingsWithTheirPictures() throws {
        try launchCollection(["InglenookUITestCatalogue": CollectionPages.catalogue])
        let confirm = app.buttons["catalogue-confirm"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 30), "The catalogue wasn't read.")
        snap("What a catalogue showed")
        // Two are on the list already, with no picture. Two are new. A price and a year are no code.
        XCTAssertEqual(confirm.label, "Add 2 things and 4 pictures")
        confirm.tap()
        let result = app.descendants(matching: .any)["result.text"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        XCTAssertTrue(result.label.contains("Added 2 things and 4 pictures"))
        let progress = app.descendants(matching: .any)["collection-progress"].firstMatch
        XCTAssertTrue(progress.label.contains("4 of 10"), progress.label)
        snap("A collection with a catalogue's pictures")
        app.buttons["Undo"].firstMatch.tap()
        let back = NSPredicate(format: "label CONTAINS 'of 8'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: back, object: progress)], timeout: 10), .completed)
    }

    /// Everything clear in one photo of a shelf is marked at once, the rest is asked about, and one Undo takes
    /// it all back.
    @MainActor
    func testAPhotoOfAShelfMarksWhatItShows() throws {
        try launchCollection(["InglenookUITestShelf": CollectionPages.shelf])
        let result = app.descendants(matching: .any)["result.text"].firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 40), "The photo wasn't read.")
        XCTAssertTrue(result.label.contains("Added 2"), result.label)
        let yes = app.buttons["Yes, Percy has Footbridge"].firstMatch
        XCTAssertTrue(yes.waitForExistence(timeout: 5), "It didn't ask about the footbridge.")
        snap("What a photo of a shelf showed")
        yes.tap()
        let more = NSPredicate(format: "label CONTAINS 'Added 3'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: more, object: result)], timeout: 10), .completed)
        XCTAssertFalse(yes.exists)
        app.buttons["Undo"].firstMatch.tap()
        let progress = app.descendants(matching: .any)["collection-progress"].firstMatch
        let back = NSPredicate(format: "label CONTAINS '4 of 8'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: back, object: progress)], timeout: 10), .completed)
    }

    /// The switch under More shows a table on an iPad and isn't offered on an iPhone. A heading sorts it, the
    /// search narrows it, and a tap opens a thing.
    @MainActor
    func testACollectionAsATable() throws {
        try launchCollection([:])
        app.buttons["collection-more"].firstMatch.tap()
        let table = app.buttons["Table"].firstMatch
        guard UIDevice.current.userInterfaceIdiom == .pad else {
            XCTAssertTrue(app.buttons["List"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertFalse(table.exists)
            return
        }
        XCTAssertTrue(table.waitForExistence(timeout: 5))
        table.tap()
        let wagon = app.staticTexts["Goods wagon"].firstMatch, water = app.staticTexts["Water tower"].firstMatch
        XCTAssertTrue(wagon.waitForExistence(timeout: 5))
        XCTAssertLessThan(wagon.frame.minY, water.frame.minY)
        snap("A collection as a table")
        let heading = app.descendants(matching: .any)["Price"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 5), "The table has no Price heading to sort by.")
        heading.tap()
        // The lamp is the cheapest, and the tunnel has no price, so it is last.
        XCTAssertLessThan(app.staticTexts["Station lamp"].firstMatch.frame.minY, wagon.frame.minY)
        XCTAssertGreaterThan(app.staticTexts["Tunnel"].firstMatch.frame.minY, wagon.frame.minY)
        wagon.tap()
        XCTAssertTrue(app.navigationBars["Goods wagon"].waitForExistence(timeout: 5))
    }

    /// Find pictures from nothing switched on: one switch, one sheet for the sites, everything found on one
    /// screen, one tap to keep it and one Undo. The web is invented (`CollectionJobSeed`).
    @MainActor
    func testFindPicturesFillsACollection() throws {
        try launchCollection([:], arguments: ["-InglenookSeedPictures"])
        let find = app.buttons["collection-find-pictures"].firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 10))
        XCTAssertEqual(find.label, "Find 3 missing pictures")
        find.tap()
        let on = app.buttons["product-pictures-on"].firstMatch
        XCTAssertTrue(on.waitForExistence(timeout: 5), "It didn't say what is sent first.")
        snap("Before Product pictures is on")
        reach(on)
        let use = app.buttons["picture-sites-use"].firstMatch
        XCTAssertTrue(use.waitForExistence(timeout: 15), "It didn't ask which sites it may use.")
        XCTAssertTrue(app.switches["picture-site-sidings.example"].firstMatch.exists)
        // The two that have everything between them come up ticked, and nothing goes to either before this tap.
        XCTAssertEqual(use.label, "Allow these 2 sites")
        snap("Which sites it may ask")
        use.tap()
        let add = app.buttons["collection-job-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 15), "Nothing came to look through.")
        XCTAssertEqual(add.label, "Keep 2 pictures and 3 prices")
        XCTAssertTrue(app.descendants(matching: .any)["collection-job-missing"].firstMatch.label.contains("Level crossing"))
        // And why, with what to do about it.
        let why = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'The page at sidings.example has no picture'")).firstMatch
        XCTAssertTrue(why.exists || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'has no picture'")).firstMatch.exists,
                      "It doesn't say why the crossing has none.")
        snap("What Find pictures found")
        add.tap()
        let undo = app.buttons["collection-job-undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 10), "The pictures weren't kept.")
        undo.tap()
        XCTAssertTrue(app.staticTexts["Put back as it was."].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        XCTAssertEqual(find.label, "Find 3 missing pictures")
    }

    /// Fix does the names, the rest of the range, the numbers and the pictures in one go, for one tap at the end.
    @MainActor
    func testFixDoesItAllInOneGo() throws {
        try launchCollection([:], arguments: ["-InglenookSeedPictures", "agreed"])
        app.buttons["collection-fix-open"].firstMatch.tap()
        let add = app.buttons["collection-job-add"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20), "Nothing came to look through.")
        XCTAssertEqual(add.label, "Add 2 things, 1 corrected name, 1 number, 4 pictures and 10 prices")
        let tunnel = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stone tunnel, Was Tunnel'")).firstMatch
        XCTAssertTrue(tunnel.exists, "The corrected name doesn't say what it was.")
        snap("What Fix found")
        tunnel.tap()
        let fewer = NSPredicate(format: "label == 'Add 2 things, 3 pictures and 9 prices'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: fewer, object: add)], timeout: 5), .completed)
        add.tap()
        let done = app.buttons["collection-job-done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "It wasn't added.")
        done.tap()
        let progress = app.descendants(matching: .any)["collection-progress"].firstMatch
        let more = NSPredicate(format: "label CONTAINS '4 of 10'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: more, object: progress)], timeout: 10), .completed)
    }

    /// Two rough names: one that may be either of two things, chosen by its picture, and one that is two run together.
    @MainActor
    func testChoosingWhatARoughNameMeans() throws {
        try launchCollection([:], arguments: ["-InglenookSeedPictures", "rough"])
        app.buttons["collection-fix-open"].firstMatch.tap()
        let choice = app.buttons.matching(identifier: "collection-choice").matching(NSPredicate(format: "label BEGINSWITH 'Express engine'")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 20), "It didn't offer what the green engine may be.")
        snap("What a rough name may be")
        reach(choice)
        let both = app.buttons["collection-choice-both"].firstMatch
        XCTAssertTrue(both.waitForExistence(timeout: 5), "It didn't offer both.")
        XCTAssertEqual(both.label, "Both: Buffer stop and Goods shed")
        reach(both)
        let gone = NSPredicate(format: "exists == false")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: gone, object: both)], timeout: 5), .completed)
        let engine = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Express engine, Was green engine'")).firstMatch
        XCTAssertTrue(engine.waitForExistence(timeout: 5), "The name chosen isn't there to add.")
        snap("After choosing what each is")
        reach(app.buttons["collection-job-add"].firstMatch)
        let done = app.buttons["collection-job-done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "It wasn't added.")
        done.tap()
        // What was chosen is listed, to delete.
        app.buttons["collection-more"].firstMatch.tap()
        let names = app.buttons["Names you've chosen"].firstMatch
        XCTAssertTrue(names.waitForExistence(timeout: 5))
        names.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'green engine'")).firstMatch.waitForExistence(timeout: 5))
        snap("Names you've chosen")
    }

    /// "Has she got it?" with a name that isn't on the list asks which it is, and answers.
    @MainActor
    func testARoughNameInTheShopIsAnswered() throws {
        try launchCollection([:])
        app.buttons["collection-look-up"].firstMatch.tap()
        let words = app.textFields["collection-look-up-words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5))
        words.tap()
        words.typeText("footbrige")
        let near = app.buttons["did-you-mean"].firstMatch
        XCTAssertTrue(near.waitForExistence(timeout: 5), "It didn't ask what was meant.")
        snap("Did you mean")
        near.tap()
        XCTAssertTrue(app.descendants(matching: .any)["collection-look-up-answer"].firstMatch.waitForExistence(timeout: 5))
    }

    /// With Web search off it says so, with the way to switch it on there.
    @MainActor
    func testFindPicturesSaysWhatToSwitchOn() throws {
        try launchCollection([:], arguments: ["-InglenookSeedPictures", "nosearch"])
        app.buttons["collection-find-pictures"].firstMatch.tap()
        XCTAssertTrue(app.buttons["collection-job-web-search"].firstMatch.waitForExistence(timeout: 10))
        snap("Web search is off")
    }

    /// The first seeded collection, a train set of eight things, with files for it to open.
    @MainActor
    func launchCollection(_ files: [String: Data], arguments: [String] = []) throws {
        try launch(arguments: ["-InglenookSeedBoard", "-InglenookSeedExtras", "-InglenookOpenSettings", "collection"] + arguments,
                   files: files.mapValues { $0.base64EncodedString() })
        // A file opens its sheet over the tabs as the screen appears, so there is nothing to tap.
        if files.isEmpty, !app.tab("Settings").isSelected { open("Settings") }
    }
}

/// Pages made for a test, of things nobody sells.
enum CollectionPages {
    private static let things = [("4536 Level crossing £16.00", UIColor.systemRed), ("4539 Water tower £12.50", .systemTeal),
                                 ("4540 Goods shed £21.00", .systemOrange), ("4541 Buffer stop £4.00", .systemPurple)]

    /// One page, two across and two down, with each picture over its words.
    static var catalogue: Data {
        UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 400, height: 560)).pdfData { context in
            context.beginPage()
            draw("Sidings and Sleepers 2026", at: CGPoint(x: 40, y: 20), size: 16)
            for (index, thing) in things.enumerated() {
                let corner = CGPoint(x: 40 + CGFloat(index % 2) * 180, y: 60 + CGFloat(index / 2) * 220)
                picture(thing.1).draw(in: CGRect(x: corner.x, y: corner.y, width: 140, height: 140))
                draw(thing.0, at: CGPoint(x: corner.x, y: corner.y + 146), size: 9)
            }
        }
    }

    /// Three boxes on a shelf, with a name on each. "Footbridge 2" may be another one than theirs.
    static var shelf: Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 1_200, height: 700), format: format).pngData { context in
            UIColor(white: 0.55, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_200, height: 700))
            for (index, name) in ["Water tower", "Signal box", "Footbridge 2"].enumerated() {
                let left = 40 + CGFloat(index) * 390
                UIColor.white.setFill()
                context.fill(CGRect(x: left, y: 120, width: 340, height: 460))
                things[index].1.setFill()
                context.fill(CGRect(x: left + 50, y: 160, width: 240, height: 240))
                draw(name, at: CGPoint(x: left + 30, y: 450), size: 44)
            }
        }
    }

    private static func draw(_ words: String, at point: CGPoint, size: CGFloat) {
        (words as NSString).draw(at: point, withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black])
    }

    /// A box with a stripe and two wheels, small, so the file is too.
    private static func picture(_ colour: UIColor) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: 70, height: 70), format: format).image { context in
            UIColor(white: 0.93, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 70, height: 70))
            colour.setFill()
            context.fill(CGRect(x: 10, y: 20, width: 50, height: 28))
            UIColor.darkGray.setFill()
            context.fill(CGRect(x: 10, y: 30, width: 50, height: 6))
            context.cgContext.fillEllipse(in: CGRect(x: 14, y: 44, width: 14, height: 14))
            context.cgContext.fillEllipse(in: CGRect(x: 42, y: 44, width: 14, height: 14))
        }
    }
}
