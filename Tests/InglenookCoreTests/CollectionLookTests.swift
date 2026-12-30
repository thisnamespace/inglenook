import Foundation
import Testing
@testable import InglenookCore

// What a collection's page and shelf say (Michael, 27 Dec 2026). Every name, code and price is invented (rule 7).

@Suite("Collections: how they look")
struct CollectionLookTests {
    private func item(_ name: String, _ state: CollectionItem.State, code: String? = nil, price: Int? = nil, count: Int? = nil,
                      picture: Bool = false) -> CollectionItem {
        var item = CollectionItem(name: name, code: code.flatMap(ProductCode.init(printed:)), pricePence: price, state: state)
        item.count = count
        if picture { item.picture = ItemPicture(from: .yourPhoto, added: Date(timeIntervalSince1970: 0)) }
        return item
    }

    private var set: ItemCollection {
        ItemCollection(name: "Thimble Row", owner: "Ella", items: [
            item("Hedgehog family", .have, code: "4101", price: 2_200),
            item("Seaside caravan", .want, code: "4120", price: 3_200, picture: true),
            item("Upright piano", .have, code: "4140", price: 1_200, count: 2, picture: true),
            item("Treehouse", .missing, code: "4152", price: 1_800),
            item("Bicycle", .missing),
        ])
    }

    @Test("Progress counts each thing once, and spares are to swap")
    func progress() {
        #expect(set.progressWords == "Ella has 2 of 5")
        #expect(set.shortCount == "2 of 5")
        #expect(set.progress == 0.4)
        #expect(set.items[2].stateWords == "Has 2")
        #expect(set.count(.swaps) == 1)
    }

    @Test("Without a list it claims no set is complete")
    func noList() {
        let shells = ItemCollection(name: "Beach finds", owner: "Ella", items: [item("Limpet", .have), item("Whelk", .have)])
        #expect(shells.progress == nil)
        #expect(shells.progressWords == "Ella has 2")
        #expect(shells.shortCount == "2")
        var whole = shells
        whole.catalogue = "shells.pdf"
        #expect(whole.progress == 1)
        #expect(whole.progressWords == "Ella has all 2")
        #expect(ItemCollection(name: "New", owner: "Ella").shortCount == "Empty")
        #expect(ItemCollection(name: "New", owner: "Ella").progress == nil)
    }

    @Test("What is left to pay says when a price isn't known, and leaves out what you've bought")
    func toFinish() {
        #expect(set.toFinish == "£50 to finish, 1 with no price")
        var bought = set
        bought.items[1].bought = BoughtMark(on: Date(timeIntervalSince1970: 0))
        bought.items.removeLast()
        #expect(bought.toFinish == "£18 to finish")
        #expect(ItemCollection(name: "A", owner: "Ella", items: [item("B", .missing)]).toFinish == nil)
    }

    @Test("Only filters with something in them show, in the list's own order")
    func filters() {
        #expect(set.filters == [.all, .have, .want, .missing, .swaps])
        #expect(set.items(.missing).map(\.name) == ["Treehouse", "Bicycle"])
        #expect(set.items(.missing, searching: "415").map(\.name) == ["Treehouse"])
        #expect(ItemCollection(name: "A", owner: "Ella", items: [item("B", .have)]).filters.isEmpty)
    }

    @Test("Covers take the ones they have with a picture first")
    func covers() {
        #expect(set.covers().map(\.name) == ["Upright piano", "Seaside caravan"])
        #expect(ItemCollection(name: "New", owner: "Ella", items: [item("Limpet", .have)]).covers().isEmpty)
    }

    @Test("Pictures are taken of what they have first, and one passed over isn't asked for again")
    func withoutPicture() {
        #expect(set.withoutPicture().map(\.name) == ["Hedgehog family", "Treehouse", "Bicycle"])
        let one = set
        #expect(one.withoutPicture(skipping: [one.items[0].id]).map(\.name) == ["Treehouse", "Bicycle"])
    }

    @Test("A stand-in is a short code, or a letter")
    func standIn() {
        #expect(item("Hedgehog family", .have, code: "4101").standIn == "4101")
        #expect(item("\u{201C}tunnel\u{201D}", .have).standIn == "T")
    }

    @Test("Looking one up answers in a line, by name, code or barcode")
    func lookUp() {
        #expect(CollectionLookUp("4101", in: [set]).answer == "Yes, Ella has it")
        #expect(CollectionLookUp("seaside caravan", in: [set]).answer == "No, Ella wants it")
        #expect(CollectionLookUp("Treehouse", in: [set]).answer == "No, Ella still needs it")
        let few = CollectionLookUp("e", in: [set])
        #expect(few.answer == nil && few.matches.count > 1)
        #expect(CollectionLookUp("  ", in: [set]).matches.isEmpty)
        #expect(CollectionLookUp("5012345678900", in: [set], scanned: true).matches.isEmpty)
    }

    @Test("The same thing in two collections has an answer each")
    func twoOwners() {
        var pips = set
        pips.id = UUID()
        pips.owner = "Percy"
        pips.items = [item("Treehouse", .have, code: "4152")]
        let found = CollectionLookUp("Treehouse", in: [set, pips])
        #expect(found.answer == nil)
        #expect(found.matches.map(CollectionLookUp.answer) == ["No, Ella still needs it", "Yes, Percy has it"])
    }

    @Test("A budget shows what is left within it, wanted first")
    func budget() {
        let found = CollectionLookUp("what's missing under £40", in: [set])
        #expect(found.budgetPence == 4_000)
        #expect(found.matches.map(\.item.name) == ["Seaside caravan", "Treehouse"])
        #expect(CollectionLookUp.budgets(in: [set]) == [2_500, 5_000])
    }
}
