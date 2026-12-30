import Foundation
import Testing
@testable import InglenookCore

// What a rough name means (Michael, 30 Dec 2026). The range, its names and its numbers are invented (rule 7).

enum ThimbleRow {
    static let names = ["Acorn Cart", "Family Oak Cart", "Tabby Cat Family", "Treehouse", "Moon Boat", "Honey Bakery", "Hedgehog Family", "Otter Family",
                        "Chocolate Rabbit Family", "Rabbit Twins", "Country Tree School", "Village Clinic Nurse", "Seaside Ice Cream Van", "Signal Box",
                        "Goods Wagon", "Bathroom Set", "Lantern Cottage", "Lantern Lamp", "Double Decker Bus"]

    /// Each numbered from 4101, in that order.
    static let list = RangeList(range: "Thimble Row", entries: names.enumerated().map { place, name in
        RangeEntry(name: name, number: ProductCode("\(4101 + place)"))
    })

    static func entry(_ name: String) -> RangeEntry { list.entries.first { $0.name == name }! }
}

@Suite("Collections: what a rough name means")
struct RangeMatchTests {
    /// Misspelt, misheard, short of a word, in another order, or with a word too many.
    @Test(arguments: [
        ("large cart cart family", "Family Oak Cart"), ("akorn kart", "Acorn Cart"), ("thimble row honey bakry", "Honey Bakery"),
        ("hedgehogs", "Hedgehog Family"), ("choc rabbit family", "Chocolate Rabbit Family"), ("ice cream", "Seaside Ice Cream Van"),
        ("seaside van", "Seaside Ice Cream Van"), ("village nurse", "Village Clinic Nurse"), ("country school", "Country Tree School"),
        ("bathroom", "Bathroom Set"), ("dubble decker bus", "Double Decker Bus"), ("tabby cart family", "Tabby Cat Family"),
        // By its number, whatever it is called.
        ("the cart 4102", "Family Oak Cart"), ("4104", "Treehouse")
    ])
    func aClearOneIsFound(said: String, name: String) {
        #expect(ThimbleRow.list.meant(by: said).sure?.name == name, "\(said)")
    }

    @Test(arguments: [
        ("rabbit", ["Rabbit Twins", "Chocolate Rabbit Family"]), ("lantern", ["Lantern Cottage", "Lantern Lamp"]),
        ("large cat cart family", ["Family Oak Cart", "Tabby Cat Family", "Acorn Cart"])
    ])
    func anUnclearOneIsOfferedAndNotChosen(said: String, names: [String]) {
        let meant = ThimbleRow.list.meant(by: said)
        #expect(meant.sure == nil && meant.already == nil)
        #expect(meant.maybe.map(\.name) == names, "\(said)")
    }

    @Test(arguments: [("goods wagon signal box", ["Goods Wagon", "Signal Box"]), ("otter family and honey bakery", ["Otter Family", "Honey Bakery"]),
                      ("treehouse moon boat", ["Treehouse", "Moon Boat"])])
    func twoRunTogetherAreOfferedAsBoth(said: String, names: [String]) {
        let meant = ThimbleRow.list.meant(by: said)
        #expect(meant.both.map(\.name) == names && meant.sure == nil, "\(said)")
    }

    @Test(arguments: ["Family Oak Cart", "acorn carts", "tree house", "moonboat", "The Moon Boat", "Thimble Row Treehouse", "bakery honey"])
    func aRightNameIsLeftAlone(said: String) {
        let meant = ThimbleRow.list.meant(by: said)
        #expect(meant.already != nil && meant.sure == nil && meant.maybe.isEmpty, "\(said)")
    }

    @Test(arguments: ["wooden spoon", "family", "large family", "teddy bear", "", "?!"])
    func nothingLikeItOffersNothing(said: String) {
        let meant = ThimbleRow.list.meant(by: said)
        #expect(meant.sure == nil && meant.maybe.isEmpty && meant.both.isEmpty, "\(said)")
    }

    /// What Michael said, with the two things it might have been.
    @Test func hisOwnKindOfMuddle() {
        let list = RangeList(range: "Thimble Row", entries: ["Family Classic Car", "Persian Cat Family", "Otter Twins"].map { RangeEntry(name: $0) })
        let meant = list.meant(by: "large car car family")
        #expect(meant.maybe.map(\.name) == ["Family Classic Car", "Persian Cat Family"])
        #expect(meant.sure?.name == "Family Classic Car")
    }

    /// Its own number says another thing of the same words isn't it.
    @Test func anotherNumberIsAnotherThing() throws {
        let code = try #require(ProductCode("4199"))
        #expect(ThimbleRow.list.meant(by: "akorn kart", code: code).sure == nil)
        // Its number is one thing's and its name another's: the name it has is right.
        #expect(ThimbleRow.list.meant(by: "Moon boat", code: code).already == nil)
        let boat = try #require(ProductCode("4105"))
        #expect(ThimbleRow.list.meant(by: "Moon boat", code: boat).already?.name == "Moon Boat")
    }

    @Test func aShopsWayOfWritingANameIsTheSameThing() throws {
        var list = RangeList(range: "Thimble Row")
        list.add(RangeEntry(name: "Thimble Row - Acorn Cart", codes: ["4101"], pictures: [URL(string: "https://images.thimblerow.example/1.jpg")!]))
        list.add(RangeEntry(name: "Acorn Cart", number: ProductCode("4101")))
        #expect(list.entries.count == 1)
        let cart = try #require(list.entries.first)
        #expect(cart.name == "Acorn Cart" && cart.number == ProductCode("4101") && cart.pictures.count == 1)
        #expect(list.same(as: "acorn cart", code: nil)?.id == cart.id)
        // Two of one name are neither without a number.
        list.add(RangeEntry(name: "Lantern", number: ProductCode("4120")))
        list.add(RangeEntry(name: "Lantern", number: ProductCode("4121")))
        #expect(list.same(as: "Lantern", code: nil) == nil && list.same(as: "Lantern", code: ProductCode("4121"))?.number == ProductCode("4121"))
    }

    // MARK: A brain's pick

    @Test func onlyANumberFromTheListIsTaken() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let options = ["Acorn Cart", "Treehouse", "Moon Boat"].map(ThimbleRow.entry)
        let questions = [a, b, c, d].map { RangePick.Question(id: $0, said: "acorn thing", options: options) }
        let picked = RangePick.read("PICK|1|2\nPICK|2|9\nPICK|3|1+3\nPICK|4|0\nPICK|7|1\nPICK|1|3\nDELETE|1|1\nITEM|Invented|4999", questions)
        #expect(picked[a]?.map(\.name) == ["Treehouse"])
        #expect(picked[b] == nil && picked[d] == nil)
        #expect(picked[c]?.map(\.name) == ["Acorn Cart", "Moon Boat"])
        #expect(picked.count == 2)
    }

    @Test func aBrainIsSentTheNamesAndNothingElse() {
        var entry = ThimbleRow.entry("Acorn Cart")
        entry.price = ShopPrice(pence: 2_250, site: "thimblerow.example", seen: Date())
        let sent = RangePick.prompt([RangePick.Question(id: UUID(), said: "akorn thing", options: [entry])], range: "Thimble Row")
        #expect(sent == "The range is called Thimble Row.\nName 1: akorn thing\n1. Acorn Cart")
    }
}

@Suite("Collections: choosing what a rough name is")
struct CollectionChoiceTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let cart = CollectionItem(name: "akorn kart", state: .have)
    private let rabbit = CollectionItem(name: "rabbit", state: .have)
    private let two = CollectionItem(name: "goods wagon signal box", state: .want)
    private let spoon = CollectionItem(name: "Wooden spoon", state: .have)

    private func collection(_ more: [CollectionItem] = []) -> ItemCollection {
        ItemCollection(name: "Thimble Row", owner: "Ella", items: [cart, rabbit, two, spoon] + more)
    }

    private func review(_ collection: ItemCollection) -> CollectionReview {
        var review = CollectionReview(collection, finds: CollectionSearch.RangeFinds())
        review.sortOut(with: ThimbleRow.list, of: collection)
        return review
    }

    private func row(_ item: CollectionItem, _ review: CollectionReview) throws -> CollectionReview.Row {
        try #require(review.rows.first { $0.id == item.id })
    }

    @Test func aClearOneIsTickedAndAnUnclearOneWaits() throws {
        let review = review(collection())
        let fixed = try row(cart, review), open = try row(rabbit, review), pair = try row(two, review), left = try row(spoon, review)
        #expect(fixed.name == "Acorn Cart" && fixed.was == "akorn kart" && fixed.isOn && !fixed.needsChoice)
        #expect(open.name == "rabbit" && !open.hasChange && open.needsChoice && open.choiceWords == "2 to choose from")
        #expect(pair.pair.map(\.name) == ["Goods Wagon", "Signal Box"] && pair.needsChoice)
        #expect(!left.needsChoice && !left.hasChange)
        #expect(review.toChoose.map(\.id) == [rabbit.id, two.id] && review.shown.map(\.id) == [cart.id])
        #expect(review.statusWords == "1 name put right and 1 number. 2 to choose. Look through them.")
        // Nothing open is ever changed by Add.
        var after = collection()
        review.apply(to: &after, at: now)
        #expect(after.items.map(\.name) == ["Acorn Cart", "rabbit", "goods wagon signal box", "Wooden spoon"])
    }

    @Test func choosingOneOrBothIsWhatAddDoes() throws {
        let before = collection()
        var review = review(before)
        review.choose([ThimbleRow.entry("Rabbit Twins")], for: rabbit.id)
        review.choose([ThimbleRow.entry("Goods Wagon"), ThimbleRow.entry("Signal Box")], for: two.id)
        #expect(review.toChoose.isEmpty)
        var after = before
        review.apply(to: &after, at: now)
        #expect(after.items.map(\.name) == ["Acorn Cart", "Rabbit Twins", "Goods Wagon", "Wooden spoon", "Signal Box"])
        // The second is wanted as the first was, with its own number.
        let box = try #require(after.items.last)
        #expect(box.state == .want && box.code == ProductCode("4114"))
        #expect(after.items[1].id == rabbit.id && after.items[1].state == .have && after.items[1].code == ProductCode("4110"))
        // The same words mean it from now on, wherever they are typed, and it isn't asked again.
        #expect(after.item(matching: "Rabbit")?.id == rabbit.id)
        #expect(after.remembered("akorn kart")?.name == "Acorn Cart")
        #expect(self.review(after).toChoose.isEmpty)
    }

    /// A checklist's own line for a thing they had under a rough name: one thing, with what the checklist knew.
    @Test func aRoughNameTakesThePlaceOfItsLineOnTheChecklist() throws {
        let listed = CollectionItem(name: "Acorn Cart", code: ProductCode("4101"), pricePence: 1_400)
        let before = collection([listed])
        let review = review(before)
        #expect(try row(listed, review).isTaken)
        var after = before
        review.apply(to: &after, at: now)
        #expect(after.items.count { $0.name == "Acorn Cart" } == 1)
        let one = try #require(after.items.first)
        #expect(one.id == cart.id && one.state == .have && one.code == ProductCode("4101") && one.pricePence == 1_400)
    }

    /// One they have already by its right name is never offered for another.
    @Test func whatTheyHaveIsNotOffered() throws {
        let twins = CollectionItem(name: "Rabbit Twins", state: .have)
        let review = review(collection([twins]))
        #expect(try row(rabbit, review).suggestions.map(\.name) == ["Chocolate Rabbit Family"])
        #expect(try !row(rabbit, review).hasChange)
    }

    @Test func leftAsItIsIsNotAskedAgain() throws {
        var whole = collection()
        whole.remember("rabbit", as: rabbit.id, at: now)
        #expect(whole.isLeftAsItIs(rabbit))
        #expect(try !row(rabbit, review(whole)).needsChoice)
        whole.forget("rabbit")
        #expect(try row(rabbit, review(whole)).needsChoice)
    }

    /// The web's own answer for a name is checked: one plain code can't see the sense of is asked about.
    @Test func anAnswerThatLooksWrongIsAskedAbout() throws {
        let whole = collection(), page = URL(string: "https://www.thimblerow.example/shop/a")!
        var finds = CollectionSearch.RangeFinds()
        finds.known = [cart.id: .init(name: "Double Decker Bus", number: nil, page: page), spoon.id: .init(name: "Moon Boat", number: nil, page: page)]
        var review = CollectionReview(whole, finds: finds)
        review.sortOut(with: ThimbleRow.list, of: whole)
        let kart = try row(cart, review), wood = try row(spoon, review)
        #expect(kart.was == nil && kart.needsChoice && kart.suggestions.map(\.name) == ["Double Decker Bus", "Acorn Cart"])
        #expect(wood.was == nil && wood.suggestions.map(\.name) == ["Moon Boat"])
    }

    @Test func aBrainsPickIsTickedOnlyWhenItIsNear() throws {
        var review = review(collection())
        review.pick([rabbit.id: [ThimbleRow.entry("Chocolate Rabbit Family")], two.id: [ThimbleRow.entry("Treehouse")]], from: ThimbleRow.list)
        #expect(try row(rabbit, review).name == "Chocolate Rabbit Family")
        let open = try row(two, review)
        #expect(open.needsChoice && open.suggestions.first?.name == "Treehouse" && open.was == nil)
    }

    /// Find pictures matches a rough name for its picture and leaves the name.
    @Test func findPicturesNeverRenames() throws {
        let whole = collection()
        var review = CollectionReview(picturesFor: whole)
        review.sortOut(with: ThimbleRow.list, of: whole)
        review.choose([ThimbleRow.entry("Rabbit Twins")], for: rabbit.id)
        review.setPicture(true, for: rabbit.id)
        #expect(!review.changesNames && review.confirmWords == "Keep 1 picture")
        #expect(try row(rabbit, review).choice == .one(ThimbleRow.entry("Rabbit Twins")))
        var after = whole
        review.apply(to: &after, at: now)
        #expect(after == whole)
    }

    @Test func eachWithoutAPictureSaysWhy() {
        let whole = collection()
        var review = CollectionReview(picturesFor: whole)
        review.setOutcome(.noPage, for: cart.id)
        review.setOutcome(.refused("thimblerow.example"), for: cart.id)
        review.setOutcome(.notAllowed(["sidings.example", "barn.example"]), for: cart.id)
        review.setOutcome(.held, for: spoon.id)
        // The reason nearest to a picture is the one that is said.
        #expect(review.without.map { $0.outcome?.words } == ["thimblerow.example wouldn't answer Inglenook.",
                                                             "Its name has a name or something private in it, so it wasn't looked up."])
        #expect(PictureOutcome.notAllowed(["sidings.example", "barn.example"]).words == "You haven't allowed sidings.example or barn.example.")
        #expect(!review.isEmpty && review.statusWords == "No pictures found." && review.confirmWords == nil)
        review.setPicture(true, for: cart.id)
        #expect(review.without.map(\.id) == [spoon.id])
    }

    @Test func theRestOfTheRangeComesFromTheSiteThatListsIt() {
        let whole = ItemCollection(name: "Thimble Row", owner: "Ella", items: [CollectionItem(name: "Treehouse", state: .have)])
        let maker = URL(string: "https://www.thimblerow.example/shop"), shop = URL(string: "https://www.barn.example/toys")
        let list = RangeList(range: "Thimble Row", entries: [
            RangeEntry(name: "Thimble Row Treehouse", list: maker), RangeEntry(name: "Moon Boat", list: maker), RangeEntry(name: "Vehicles", list: maker, isSold: false),
            RangeEntry(name: "Paint pots", list: shop)
        ])
        var review = CollectionReview(whole, finds: CollectionSearch.RangeFinds())
        review.addRest(of: list, listedAt: "thimblerow.example")
        #expect(review.rows.filter(\.isNew).map(\.name) == ["Moon Boat"])
    }

    // MARK: Wherever a name is typed

    @Test func aNameNotOnTheListIsAnsweredWithTheNearest() {
        let whole = ItemCollection(name: "Thimble Row", owner: "Ella", items: ThimbleRow.names.map { CollectionItem(name: $0, state: .have) })
        #expect(whole.suggestions(for: "akorn kart").map(\.name) == ["Acorn Cart"])
        #expect(whole.suggestions(for: "tree house").map(\.name) == ["Treehouse"])
        #expect(whole.suggestions(for: "Treehouse").isEmpty && whole.suggestions(for: "wooden spoon").isEmpty)
        let look = CollectionLookUp("akorn kart", in: [whole])
        #expect(look.isGuess && look.answer == nil && look.matches.map(\.item.name) == ["Acorn Cart"])
        #expect(!CollectionLookUp("wooden spoon", in: [whole]).isGuess)
        let book = CollectionBook(collections: [whole])
        #expect(CollectionAnswers.has("akorn kart", owner: "Ella", in: book) == "I can't find that in Ella's collections. Did you mean Acorn Cart?")
        #expect(CollectionAnswers.has("wooden spoon", owner: "Ella", in: book) == "I can't find that in Ella's collections.")
    }

    @Test func whatWasChosenIsRememberedListedAndGoesWithTheThing() throws {
        var book = CollectionBook(collections: [collection()])
        let id = book.collections[0].id
        book.collections[0].remember("floppy ears", as: rabbit.id, at: now)
        #expect(CollectionLookUp("Floppy ears", in: book.collections).answer == "Yes, Ella has it")
        #expect(book.collections[0].heardNames.map(\.name.said) == ["floppy ears"])
        // It is theirs alone: no family copy has it.
        #expect(book.collections[0].forSharing.heard == nil)
        let shared = String(decoding: try JSONEncoder().encode(SharedCollection(book.collections[0], childID: UUID())), as: UTF8.self)
        #expect(!shared.contains("floppy"))
        book.deleteItem(rabbit.id, from: id)
        #expect(book.collections[0].heard == nil)
    }

    /// A vault from before any of this opens as it was.
    @Test func anOlderCollectionOpens() throws {
        let old = #"{"id":"0F0E0D0C-0B0A-0908-0706-050403020100","name":"Thimble Row","owner":"Ella","items":[{"id":"1F0E0D0C-0B0A-0908-0706-050403020100","name":"Treehouse","state":"have"}]}"#
        let read = try JSONDecoder().decode(ItemCollection.self, from: Data(old.utf8))
        #expect(read.heard == nil && read.items.map(\.name) == ["Treehouse"] && read.items[0].prices == nil)
        let whole = collection()
        #expect(try JSONDecoder().decode(ItemCollection.self, from: JSONEncoder().encode(whole)) == whole)
    }

    // MARK: Across a lock

    @Test func whatWasFoundIsKeptAcrossALock() throws {
        var review = review(collection())
        let picture = ItemPicture(from: .productPage, added: now, site: "thimblerow.example"), other = ItemPicture(from: .productPage, added: now, site: "barn.example")
        review.setPicture(true, for: cart.id)
        review.setPicture(true, for: spoon.id)
        let job = KeptCollectionJob(collectionID: UUID(), name: "Thimble Row", review: review, pictures: [cart.id: picture, spoon.id: other], choices: [:], wasLooking: true)
        var vault = Vault()
        vault.keptPlace = KeptPlace(savedAt: now, collectionJob: job)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.keptPlace == vault.keptPlace && back.keptPlace?.isEmpty == false)
        #expect(back.keptPlace?.listing == "Thimble Row, what was found for it to look through, with 2 pictures")
        #expect(vault.forAnotherDevice().keptPlace == nil)
        // One whose file couldn't be opened is without a picture again.
        let reopened = job.reopened(with: [cart.id])
        let opened = try row(cart, reopened), lost = try row(spoon, reopened)
        #expect(opened.hasFoundPicture && !lost.hasFoundPicture)
    }
}
