import Foundation
import Testing
@testable import InglenookCore

// Collections (Michael's decision of 26 Dec 2026). Every name, code and price is invented (rule 7).

enum CollectionFixtures {
    static let catalogue = """
    Brickworld Botanical 2026
    Set   Name   Price
    10311 Orchid £39.99
    Bonsai Tree (10281) - £44.99
    10280 Flower Bouquet £29.99
    10313 Wildflowers £24.99
    40461 Tulips £9.99
    Page 3 of 12
    10311 Orchid £39.99
    EAN 5012345678900 Succulents £27.50
    """

    static func book() -> CollectionBook {
        var book = CollectionBook()
        book.add(Catalogue.checklist(named: "Brickworld Botanical", for: "Isla", from: catalogue, catalogue: "/tmp/shared/botanical.pdf"))
        return book
    }

    static var isla: ItemCollection { book().collections[0] }
}

@Suite("Collections: codes and catalogues")
struct CatalogueTests {
    @Test func shortCodesAreKeptAsPrinted() {
        for (text, value) in [("FS-53", "FS-53"), ("25/165", "25/165"), ("12", "12"), ("cc1722", "CC1722"), ("10311", "10311")] {
            #expect(ProductCode(printed: text)?.value == value, "\(text)")
        }
        #expect(ProductCode(printed: "5012345678900")?.kind == .barcode)
        for text in ["Orchid", "", "5012345678901", "-12", "3 bears", "AVERYLONGCODE1"] { #expect(ProductCode(printed: text) == nil, "\(text)") }
    }

    @Test func aBoxIsMatchedByTheNumberInsideItsBarcode() throws {
        var collection = ItemCollection(name: "Thimble Row", owner: "Isla", items: [
            CollectionItem(name: "Acorn cart", code: ProductCode("4531")), CollectionItem(name: "Bramble cottage", code: ProductCode("4532"))])
        // 4531 sits before the check digit of an invented barcode.
        let body = "50000000" + "4531"
        let scanned = try #require((0...9).lazy.compactMap { ProductCode(body + "\($0)") }.first)
        let found = try #require(collection.item(coded: scanned))
        #expect(found.name == "Acorn cart" && collection.isOnlyLikely(found, for: scanned))
        collection.scanned(found.id, as: scanned)
        let again = try #require(collection.item(coded: scanned))
        #expect(again.state == .have && !collection.isOnlyLikely(again, for: scanned))
        // Two that fit equally well match neither.
        collection.items = [CollectionItem(name: "One", code: ProductCode("4531")), CollectionItem(name: "Two", code: ProductCode("4531"))]
        #expect(collection.item(coded: scanned) == nil)
    }

    @Test func aListOfShortCodesMakesAChecklist() {
        let list = "Hedgerow friends, series 2\n1/40 Percy the badger\n2/40 Old oak\n3/40 Millpond\n4/40 Lantern moth\n5/40 Dew cap £1.50"
        let entries = Catalogue.entries(in: list)
        #expect(entries.map(\.code.value) == ["1/40", "2/40", "3/40", "4/40", "5/40"])
        #expect(entries.last?.name == "Dew cap" && entries.last?.pricePence == 150)
        #expect(Catalogue.entries(in: "3 pieces included\n12 months or over").isEmpty)
    }

    @Test func searchingFindsNamesAndCodes() {
        let collection = ItemCollection(name: "Thimble Row", owner: "Isla", items: [
            CollectionItem(name: "Acorn cart", code: ProductCode("4531")), CollectionItem(name: "Bramble cottage", code: ProductCode("4532"))])
        #expect(collection.items(searching: "bram").map(\.name) == ["Bramble cottage"])
        #expect(collection.items(searching: "4531").map(\.name) == ["Acorn cart"])
        #expect(collection.items(searching: " ").count == 2)
    }

    @Test func barcodesAreChecked() {
        #expect(ProductCode("5012345678900")?.kind == .barcode)
        #expect(ProductCode("5012345678901") == nil, "wrong check digit")
        #expect(ProductCode("036000291452")?.value == "0036000291452", "UPC-A matches its EAN-13")
        #expect(ProductCode("50000005")?.kind == .barcode)
        #expect(ProductCode("10311")?.kind == .makersNumber)
        #expect(ProductCode("12") == nil)
        #expect(ProductCode("A10311") == nil)
    }

    @Test func aChecklistFromACatalogue() {
        let entries = Catalogue.entries(in: CollectionFixtures.catalogue)
        #expect(entries.map(\.name) == ["Orchid", "Bonsai Tree", "Flower Bouquet", "Wildflowers", "Tulips", "Succulents"])
        #expect(entries.map(\.pricePence) == [3999, 4499, 2999, 2499, 999, 2750])
        #expect(entries[1].code.value == "10281")
        #expect(entries[5].code.kind == .barcode)
        let collection = CollectionFixtures.isla
        #expect(collection.items.allSatisfy { $0.state == .missing })
        #expect(collection.catalogue == "botanical.pdf", "only the file's name")
    }

    /// Inglenook ships no catalogue: a checklist comes only from one you share.
    @Test func noCatalogueShipsWithTheApp() throws {
        let root = RepositoryRulesTests.repo
        for folder in ["Shared", "Sources", "Assets", "Widget", "ShareExtension"] {
            guard let walker = FileManager.default.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: nil) else { continue }
            while let file = walker.nextObject() as? URL {
                #expect(!["pdf", "csv"].contains(file.pathExtension.lowercased()), "\(file.path) ships a catalogue")
            }
        }
    }
}

@Suite("Collections: adding, each confirmed")
struct CollectionAddingTests {
    @Test func byBarcode() throws {
        var book = CollectionFixtures.book()
        let draft = CollectionReading.barcode("5012345678900", owner: "Isla", in: book)
        #expect(draft.name == "Succulents")
        #expect(draft.question == nil)
        // Nothing changes until it is confirmed.
        #expect(book.collections[0].items.first { $0.name == "Succulents" }?.state == .missing)
        book.apply(draft)
        #expect(book.collections[0].items.first { $0.name == "Succulents" }?.state == .have)
    }

    @Test func anUnknownBarcodeAsksWhatItIs() {
        let draft = CollectionReading.barcode("5000000001231", owner: "Isla", in: CollectionFixtures.book())
        #expect(draft.question == .what)
        #expect(CollectionReading.barcode("5000000001231", owner: "Daisy", in: CollectionFixtures.book()).question == .whose)
    }

    @Test(arguments: [
        ("Isla has the orchid", "Orchid", CollectionItem.State.have),
        ("Isla's got 10281", "Bonsai Tree", .have),
        ("Isla wants the tulips", "Tulips", .want),
        ("add the wildflowers to Isla's wishlist", "Wildflowers", .want)
    ])
    func byWords(text: String, name: String, state: CollectionItem.State) {
        let draft = CollectionReading.words(text, in: CollectionFixtures.book())
        #expect(draft.name == name)
        #expect(draft.state == state)
        #expect(draft.itemID != nil)
        #expect(draft.question == nil)
    }

    @Test func somethingNewByWords() {
        var book = CollectionFixtures.book()
        let draft = CollectionReading.words("Isla has the Sunflower Pot", in: book)
        #expect(draft.itemID == nil)
        #expect(draft.question == nil)
        book.apply(draft)
        #expect(book.collections[0].items.last?.name == "Sunflower Pot")
        #expect(CollectionReading.words("Isla has it", in: book).question == .what)
        #expect(CollectionReading.words("Daisy has a pony", in: book).question == .whose)
    }

    @Test func fromAShelfPhotosWords() {
        let lines = ["BRICKWORLD", "Orchid", "10280", "Ages 18+", "some other box"]
        let placed = lines.enumerated().map { PlacedLine($0.element, box: PageBox(x: 0, y: Double($0.offset) * 100, width: 80, height: 10)) }
        let finds = ShelfFinds(placed, in: CollectionFixtures.isla)
        #expect(finds.sure.map(\.name) == ["Orchid", "Flower Bouquet"] && finds.unsure.isEmpty)
    }

    /// A shelf photo is read on the device and only its words reach the collection.
    @Test func aPictureIsNeverKept() throws {
        let book = CollectionFixtures.book()
        let json = try String(decoding: JSONEncoder().encode(book), as: UTF8.self)
        for word in ["image", "photo", "picture", "jpeg", "png"] { #expect(!json.lowercased().contains(word)) }
    }
}

@Suite("Collections: questions and prices")
struct CollectionQuestionTests {
    func book() -> CollectionBook {
        var book = CollectionFixtures.book()
        book.apply(CollectionReading.words("Isla has the orchid", in: book))
        book.apply(CollectionReading.words("Isla wants the tulips", in: book))
        return book
    }

    @Test func hasSheGotThis() {
        let book = book()
        #expect(CollectionAnswers.has("10311", owner: "Isla", in: book) == "Yes, Isla has Orchid.")
        #expect(CollectionAnswers.has("tulips", owner: "Isla", in: book) == "No, Isla wants Tulips.")
        #expect(CollectionAnswers.has("5012345678900", owner: "Isla", in: book) == "No, Succulents is missing from Isla's Brickworld Botanical.")
        #expect(CollectionAnswers.has("a kite", owner: "Isla", in: book) == "I can't find that in Isla's collections.")
    }

    @Test func whatsMissingUnderABudget() {
        let book = book()
        #expect(CollectionAnswers.budget(in: "What's missing under £25?") == 2500)
        #expect(CollectionAnswers.missing(owner: "Isla", under: 2500, in: book) == "Missing under £25: Tulips, £9.99; Wildflowers, £24.99.")
        var withUnpriced = book
        withUnpriced.apply(CollectionReading.words("Isla wants the Sunflower Pot", in: withUnpriced))
        #expect(CollectionAnswers.missing(owner: "Isla", under: 1000, in: withUnpriced)
                == "Missing under £10: Tulips, £9.99. No price known for Sunflower Pot.")
    }

    @Test func thePriceSearchNeverSaysWhoItIsFor() throws {
        let collection = book().collections[0]
        let item = try #require(collection.items.first { $0.name == "Wildflowers" })
        let query = CollectionPriceQuery.make(item, in: collection, budgetPence: 2500)
        #expect(query == "Brickworld Botanical Wildflowers 10313 under £25")
        #expect(!query.contains("Isla"))
    }
}

@Suite("Collections: bought is yours alone")
struct CollectionPrivacyTests {
    @Test func boughtNeverGoesToThePersonOrTheFamily() throws {
        var book = CollectionFixtures.book()
        let collection = book.collections[0]
        let tulips = try #require(collection.items.first { $0.name == "Tulips" })
        book.markBought(tulips.id, in: collection.id, on: Date(timeIntervalSince1970: 1_800_000_000), occasion: "Birthday")
        #expect(book.collections[0].items.first { $0.id == tulips.id }?.bought != nil)
        // Still not had, and no longer missing for you.
        #expect(book.collections[0].items.first { $0.id == tulips.id }?.state == .missing)
        #expect(!book.collections[0].missing().contains { $0.id == tulips.id })
        #expect(book.forSharing.collections.allSatisfy { $0.items.allSatisfy { $0.bought == nil } })
        #expect(FamilyRules.mayShare(.collectionBought, by: .user) != .allowed)
    }

    @Test func listedToChangeDeleteAndExport() throws {
        var book = CollectionFixtures.book()
        let collection = book.collections[0]
        let csv = book.exportCSV()
        #expect(csv.split(separator: "\n").count == 7)
        #expect(csv.contains("Isla,Brickworld Botanical,Orchid,10311,£39.99,Missing,"))
        book.deleteItem(collection.items[0].id, from: collection.id)
        #expect(book.collections[0].items.count == 5)
        book.delete(collection.id)
        #expect(book.collections.isEmpty)
    }

    @Test func linkedToAProfileAndKeptInTheVault() throws {
        let profiles = ProfileBook(people: [FamilyProfile(name: "Isla Okafor", stage: .child)])
        var book = CollectionBook()
        let added = book.add(ItemCollection(name: "Shells", owner: "Isla"), profiles: profiles)
        #expect(added?.profileID == profiles.people[0].id)
        var vault = Vault()
        vault.collections = CollectionFixtures.book()
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.collections == vault.collections)
    }
}

@Suite("Collections: backups")
struct CollectionBackupTests {
    /// Your passphrase backup is yours, so collections and Bought go in it (Michael's decision of 26 Dec 2026).
    @Test func collectionsAreInYourBackup() throws {
        var vault = Vault()
        vault.collections = CollectionFixtures.book()
        let first = vault.collections.collections[0]
        vault.collections.markBought(first.items[0].id, in: first.id, on: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(vault.forAnotherDevice().collections == vault.collections)
        #expect(Vault().restoring(vault).collections == vault.collections)
    }
}
