import Foundation
import Testing
@testable import InglenookCore

// A photo of a shelf, as its words and where they are. Every name and code is invented (rule 7).

@Suite("Collections: everything on a shelf from one photo")
struct ShelfFindsTests {
    private func item(_ name: String, _ code: String? = nil, _ state: CollectionItem.State = .missing) -> CollectionItem {
        CollectionItem(name: name, code: code.flatMap(ProductCode.init(printed:)), state: state)
    }

    private var trains: ItemCollection {
        ItemCollection(name: "Pocket Railway", owner: "Percy", items: [
            item("Goods wagon", "4531"), item("Signal box", "4532"), item("Tunnel"), item("Tank engine", "4534", .have),
            item("Bonsai tree", "10281"), item("Flower", "10282"), item("Flower bouquet", "10283"), item("Millennium stop", "2026"),
            item("Hollow oak", "12"), item("Acorn cart", "FS-53"), item("Water tower", "120"), item("Night train", nil, .want),
        ])
    }

    private struct Read: Equatable {
        var sure: [String] = []
        var unsure: [String] = []
    }

    /// Lines a long way apart, as on boxes of their own.
    private func read(_ lines: String..., in collection: ItemCollection? = nil) -> Read {
        let placed = lines.enumerated().map { PlacedLine($0.element, box: PageBox(x: 40, y: Double($0.offset) * 200, width: 100, height: 12)) }
        let finds = ShelfFinds(placed, in: collection ?? trains)
        return Read(sure: finds.sure.map(\.name), unsure: finds.unsure.map(\.name))
    }

    @Test func wholeNamesAndLongCodesAreSure() {
        let found = read("GOODS WAGON", "Pocket Railway Signal Box", "10281", "FS-53", "Ages 5+", "Tunnel")
        #expect(found.sure == ["Goods wagon", "Signal box", "Tunnel", "Bonsai tree", "Acorn cart"])
        #expect(found.unsure.isEmpty)
    }

    @Test func aShortCodeByItselfIsSureOnlyWhenItCouldBeNothingElse() {
        #expect(read("4531").sure == ["Goods wagon"])
        // A year, a number of pieces, and a sticker's number.
        #expect(read("2026").sure.isEmpty && read("2026").unsure == ["Millennium stop"])
        #expect(read("120").unsure == ["Water tower"])
        #expect(read("12").unsure == ["Hollow oak"])
        #expect(read("For 12 months and over") == Read())
        // With words after it, it may be a count of something.
        #expect(read("4531 pcs") == Read(unsure: ["Goods wagon"]))
        #expect(read("4531 wagon").sure == ["Goods wagon"])
        #expect(read("£4531") == Read())
    }

    @Test func partOfANameIsAsked() {
        #expect(read("Bonsai") == Read(unsure: ["Bonsai tree"]))
        #expect(read("Engine shed and the tunnel") == Read(unsure: ["Tunnel"]))
        // Part of two names is a guess, and isn't even asked.
        let twins = ItemCollection(name: "Row", owner: "Ella", items: [item("Red door"), item("Blue door")])
        #expect(read("Door", in: twins) == Read())
    }

    @Test func theLongerNameWins() {
        #expect(read("Flower Bouquet deluxe").sure == ["Flower bouquet"])
        #expect(read("Flower Bouquet deluxe").unsure.isEmpty)
        #expect(read("Flower").sure == ["Flower"])
    }

    @Test func twoThingsOfOneNameOrOneCodeAreAsked() {
        let twins = ItemCollection(name: "Row", owner: "Ella", items: [item("Red door", "77001"), item("Red door", "77001")])
        #expect(read("Red door", in: twins) == Read(unsure: ["Red door", "Red door"]))
        #expect(read("77001", in: twins) == Read(unsure: ["Red door", "Red door"]))
    }

    @Test func aSentenceMarksNothing() {
        #expect(read("Now the goods wagon goes past every sleepy farm tonight") == Read())
    }

    @Test func whatTheyHaveIsNeverAsked() {
        #expect(read("Tank engine").sure == ["Tank engine"])
        #expect(read("Tank") == Read())
    }

    @Test func aNameOnTwoLinesIsOne() {
        func finds(_ second: PageBox) -> ShelfFinds {
            ShelfFinds([PlacedLine("Goods", box: PageBox(x: 40, y: 40, width: 60, height: 14)), PlacedLine("wagon", box: second)], in: trains)
        }
        let under = finds(PageBox(x: 40, y: 58, width: 66, height: 14))
        #expect(under.sure.map(\.name) == ["Goods wagon"] && under.sure[0].box == PageBox(x: 40, y: 40, width: 66, height: 32))
        #expect(finds(PageBox(x: 400, y: 58, width: 66, height: 14)).sure.isEmpty)
    }

    @Test func aCodeWithItsNameNearbyIsSure() {
        let lines = [PlacedLine("120 pieces", box: PageBox(x: 40, y: 60, width: 60, height: 12)), PlacedLine("Tower", box: PageBox(x: 40, y: 40, width: 60, height: 14))]
        #expect(ShelfFinds(lines, in: trains).sure.map(\.name) == ["Water tower"])
        let apart = [lines[0], PlacedLine("Tower", box: PageBox(x: 900, y: 40, width: 60, height: 14))]
        #expect(ShelfFinds(apart, in: trains).sure.isEmpty)
    }

    @Test func aPictureIsOnlyOfOneThing() {
        let photo = PageBox(x: 0, y: 0, width: 1_000, height: 800)
        let finds = ShelfFinds([PlacedLine("Goods wagon", box: PageBox(x: 120, y: 300, width: 120, height: 20)),
                                PlacedLine("Signal box", box: PageBox(x: 520, y: 300, width: 120, height: 20))], in: trains)
        let wagon = finds.sure[0], first = PageBox(x: 100, y: 100, width: 200, height: 300), both = PageBox(x: 90, y: 90, width: 700, height: 400)
        let label = PageBox(x: 115, y: 295, width: 130, height: 30)
        #expect(finds.picture(of: wagon, things: [both, label, first, photo], photo: photo) == first)
        #expect(finds.picture(of: wagon, things: [both, label, photo], photo: photo) == nil)
        #expect(finds.picture(of: wagon, things: [], photo: photo) == nil)
    }

    @Test func markingClearsWhatWasBoughtAndNothingElse() {
        var collection = trains
        collection.items[0].bought = BoughtMark(on: Date())
        collection.items[3].count = 2
        let before = collection
        collection.markHad(Set(collection.items.prefix(4).filter { $0.name != "Tunnel" }.map(\.id)))
        #expect(collection.items[0].state == .have && collection.items[0].bought == nil)
        #expect(collection.items[2] == before.items[2] && collection.items[3] == before.items[3])
    }

    @Test func whatItSays() {
        #expect(ShelfFinds.doneWords(added: 5, pictures: 0, asking: 0) == "Added 5.")
        #expect(ShelfFinds.doneWords(added: 5, pictures: 1, asking: 2) == "Added 5, with 1 picture. 2 to check.")
        #expect(ShelfFinds.doneWords(added: 0, pictures: 2, asking: 0) == "Added 2 pictures. What it read was marked already.")
        #expect(ShelfFinds.doneWords(added: 0, pictures: 0, asking: 0) == "What it read was marked already.")
        #expect(ShelfFinds.doneWords(added: 0, pictures: 0, asking: 1) == "Nothing was clear enough to add. 1 to check.")
    }
}
