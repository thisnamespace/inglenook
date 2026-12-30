import Foundation
import Testing
@testable import InglenookCore

// The last price a shop asked (Michael, 30 Dec 2026), and that a picture is saved and not linked to. Every shop,
// thing and price is invented (rule 7).

@Suite("Collections: the last price seen")
struct ShopPriceTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private static func day(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }
    private let now = ShopPriceTests.day(2026, 12, 30)

    private func price(_ pence: Int, _ seen: Date, at site: String = "thimblerow.example") -> ShopPrice {
        ShopPrice(pence: pence, site: site, seen: seen, page: URL(string: "https://www.\(site)/shop/acorn-cart"))
    }

    @Test func itSaysWhereWhenAndWhatItWas() {
        var cart = CollectionItem(name: "Acorn Cart", pricePence: 3_000)
        #expect(cart.priceWords(now: now, calendar: Self.calendar).isEmpty && cart.knownPence == 3_000)
        #expect(cart.shortPrice(now: now, calendar: Self.calendar) == "£30")
        cart.saw(price(2_999, Self.day(2026, 10, 4)))
        cart.saw(price(2_499, Self.day(2026, 12, 30)))
        #expect(cart.priceWords(now: now, calendar: Self.calendar) == ["£24.99 at thimblerow.example, seen 30 Dec", "It was £29.99 in October."])
        #expect(cart.shortPrice(now: now, calendar: Self.calendar) == "£24.99, was £29.99" && cart.knownPence == 2_499)
        // Weeks later it says it is old.
        let later = Self.day(2027, 2, 14)
        #expect(cart.priceWords(now: later, calendar: Self.calendar) == ["£24.99 at thimblerow.example, seen 30 Dec 2026", "It was £29.99 in October 2026.",
                                                                       "That was a while ago, so check it before you buy."])
        #expect(cart.shortPrice(now: later, calendar: Self.calendar) == "£24.99, seen 30 Dec 2026")
    }

    @Test func theSamePriceAgainOnlyMovesTheDayAndAnotherShopIsNoDrop() {
        var cart = CollectionItem(name: "Acorn Cart")
        cart.saw(price(2_999, Self.day(2026, 10, 4)))
        cart.saw(price(2_999, Self.day(2026, 11, 4)))
        #expect(cart.prices?.count == 1 && cart.lastPrice?.seen == Self.day(2026, 11, 4))
        cart.saw(price(1_999, Self.day(2026, 12, 1), at: "barn.example"))
        #expect(cart.priceBefore == nil && cart.lastPrice?.site == "barn.example")
        // One seen before the last is no news.
        cart.saw(price(500, Self.day(2026, 9, 1)))
        #expect(cart.lastPrice?.pence == 1_999)
        for month in 1...9 { cart.saw(price(1_000 + month, Self.day(2027, month, 1))) }
        #expect(cart.prices?.count == ShopPrice.mostKept && cart.lastPrice?.pence == 1_009)
    }

    @Test func whatIsLeftToFindIsCountedAtTheLastPrices() {
        var cart = CollectionItem(name: "Acorn Cart", pricePence: 3_000, state: .want), boat = CollectionItem(name: "Moon Boat", pricePence: 1_000)
        cart.saw(price(900, now))
        boat.prices = [price(2_600, now)]
        let whole = ItemCollection(name: "Thimble Row", owner: "Ella", items: [cart, boat, CollectionItem(name: "Treehouse")])
        #expect(whole.toFinish == "£35 to finish, 1 with no price")
        #expect(whole.missing(under: 2_500).map(\.name) == ["Acorn Cart", "Treehouse"])
        #expect(CollectionLookUp.under(1_000, in: [whole]).map(\.item.name) == ["Acorn Cart"])
        #expect(CollectionAnswers.missing(owner: "Ella", under: 2_500, in: CollectionBook(collections: [whole])).contains("Acorn Cart, £9"))
    }

    /// In the vault with its thing and in your own export. Never in a family copy, which has no price in it.
    @Test func itGoesOnlyWhereAPriceMay() throws {
        var cart = CollectionItem(name: "Acorn Cart", state: .want)
        cart.saw(price(2_499, now))
        let whole = ItemCollection(name: "Thimble Row", owner: "Ella", items: [cart])
        let shared = String(decoding: try JSONEncoder().encode(SharedCollection(whole, childID: UUID())), as: UTF8.self)
        #expect(!shared.contains("2499") && !shared.contains("thimblerow") && !shared.contains("price"))
        let csv = CollectionBook(collections: [whole]).exportCSV(calendar: Self.calendar)
        #expect(csv.contains("Last price seen,Seen at,Seen on\n") && csv.contains(",£24.99,thimblerow.example,2026-12-30\n"))
        #expect(try JSONDecoder().decode(ItemCollection.self, from: JSONEncoder().encode(whole)) == whole)
        // What another adult shares never takes this phone's own away.
        var book = CollectionBook(collections: [whole])
        book.receive(SharedCollection(whole, childID: UUID()), owner: "Ella", profileID: nil)
        #expect(book.collections[0].items[0].lastPrice?.pence == 2_499)
    }

    @Test func checkPricesAsksOnlyForPrices() throws {
        var cart = CollectionItem(name: "Acorn Cart", state: .want), boat = CollectionItem(name: "Moon Boat", state: .have)
        cart.picture = ItemPicture(from: .yourPhoto, added: now)
        boat.count = 2
        let whole = ItemCollection(name: "Thimble Row", owner: "Ella", items: [cart, boat, CollectionItem(name: "Treehouse")])
        var review = CollectionReview(pricesFor: whole)
        #expect(review.rows.map(\.name) == ["Acorn Cart", "Treehouse"])
        review.setPrice(price(2_499, now), for: cart.id)
        review.setOutcome(.noPrice("barn.example"), for: review.rows[1].id)
        #expect(review.statusWords == "Found 1 of 2. Look through them." && review.confirmWords == "Keep 1 price" && !review.changesNames)
        #expect(review.without.map(\.name) == ["Treehouse"] && review.missingWords == nil)
        var after = whole
        review.apply(to: &after)
        #expect(after.items[0].lastPrice?.pence == 2_499 && after.items[0].picture == cart.picture && after.items[1] == boat)
        #expect(CollectionReview(pricesFor: whole, only: [boat.id]).rows.map(\.id) == [boat.id])
    }
}

/// "I want to confirm it is saving the image rather than linking to it" (Michael, 30 Dec 2026).
@Suite("Collections: a picture is saved, not linked to")
struct SavedPictureTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The bytes that were fetched are what is kept, sealed. Nothing kept with a thing says where they could be
    /// fetched again, and they open while the guard refuses every address there is.
    @Test func aKeptPictureOpensWithNoNetwork() throws {
        let key = SealedPicture.newKey(), jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + (0..<200).map { UInt8($0) })
        let picture = ItemPicture(from: .productPage, added: now, site: "thimblerow.example")
        let file = try SealedPicture.seal(jpeg, id: picture.id, key: key)
        let closed = NetworkGuard(allowing: [])
        for address in ["https://images.thimblerow.example/a.jpg", "https://www.thimblerow.example/shop/a"] {
            let url = try #require(URL(string: address))
            #expect(throws: (any Error).self) { try closed.check(url) }
        }
        #expect(try SealedPicture.open(file, id: picture.id, key: key) == jpeg)
        var item = CollectionItem(name: "Acorn Cart")
        item.picture = picture
        let kept = String(decoding: try JSONEncoder().encode(item), as: UTF8.self)
        #expect(!kept.contains("http") && !kept.contains("images."))
        #expect(file.range(of: Data(jpeg[4..<60])) == nil)
    }

    @Test func itsPageSaysItIsSaved() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let picture = ItemPicture(from: .productPage, added: now, site: "thimblerow.example")
        #expect(picture.savedWords(now: now, calendar: calendar) == "Saved on this device. From thimblerow.example, 15 Jan.")
        #expect(ItemPicture(from: .yourPhoto, added: now).savedWords(now: now, calendar: calendar) == "Saved on this device. Your photo, 15 Jan.")
    }

    /// No view in the app or the widget loads a picture from an address: not by SwiftUI's own way, and not by
    /// reading one. A collection's pictures are drawn from bytes that are here already.
    @Test func noViewLoadsAPictureFromAnAddress() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared", "Widget"])
        #expect(files.count > 100)
        for file in files {
            for word in ["AsyncImage", "UIImage(contentsOf", "NSImage(contentsOf", "CIImage(contentsOf"] {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word)")
            }
        }
        let views = files.filter { $0.path.contains("/Views/Collection") }
        #expect(views.count >= 6)
        for file in views {
            for word in ["GuardedHTTP", "Data(contentsOf", "CGImageSourceCreateWithURL", "lead.picture", ".pictures.first"] { #expect(!file.source.contains(word), "\(file.path) mentions \(word)") }
        }
        // The one place that opens a kept picture reads the sealed file and nothing else.
        let source = try #require(files.first { $0.path.hasSuffix("Shared/Model/AppModel+Pictures.swift") }).source
        #expect(source.contains("CollectionPictureStore().load(picture.id)") && !source.contains("GuardedHTTP") && !source.contains("URLRequest"))
    }

    /// Each found picture is sealed in its file as it is found, so neither the wait for the tap nor a lock loses it.
    @Test func aFoundPictureIsSavedBeforeItIsLookedThrough() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"])
        func source(_ name: String) throws -> String { try #require(files.first { $0.path.hasSuffix(name) }).source }
        let finds = try source("AppModel+CollectionFinds.swift"), places = try source("AppModel+KeptPlace.swift"), away = try source("AppModel+AwayCollection.swift")
        let hold = try #require(finds.range(of: "func hold(")), saved = try #require(finds.range(of: "await saveWaiting(new)", range: hold.upperBound..<finds.endIndex))
        let shown = try #require(finds.range(of: "collectionJob.pictures[id] = new"))
        #expect(saved.lowerBound < shown.lowerBound)
        #expect(away.contains("let kept = packCollectionJob()") && places.contains("await restoreCollectionJob(job)"))
    }
}
