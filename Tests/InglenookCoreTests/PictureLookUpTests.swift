import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

// Looking a picture up by barcode (Michael, 29 Dec 2026). Every name, code and reply is invented (rule 7).

@Suite("Collections: looking a picture up")
struct PictureLookUpTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let code = ProductCode("5012345678900")!
    private let front = "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg"

    private func reply(_ product: [String: Any], status: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["status": status, "product": product])
    }

    /// A thing with everything about it that must never go.
    private var secretItem: CollectionItem {
        var item = CollectionItem(name: "Acorn cart", code: ProductCode("4101"), pricePence: 2_200, state: .want,
                                  bought: BoughtMark(on: now, occasion: "Birthday"), barcode: code)
        item.note = "Hidden in the loft"
        item.count = 2
        return item
    }

    @Test func aFreshInstallContactsNothing() throws {
        let vault = Vault.fresh
        #expect(vault.policy.grant(for: .productPictures).access == .off)
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        let request = try #require(PictureLookUp.request(for: code))
        let url = try #require(request.url), picture = try #require(URL(string: front))
        #expect(throws: NetworkGuardError.hostNotAllowed(PictureLookUp.host)) { try vault.networkGuard.check(url) }
        #expect(throws: NetworkGuardError.hostNotAllowed(PictureLookUp.imageHost)) { try vault.networkGuard.check(picture) }
    }

    @Test func switchedOnItReachesItsTwoHostsAndNoBrainSeesIt() throws {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .productPictures)
        #expect(policy.grant(for: .productPictures).access == .read)
        #expect(NetworkGuard(policy: policy, brain: .onDevice).allowedHosts == ["world.openproductsfacts.org", "images.openproductsfacts.org"])
        #expect(policy.cloudVisibility(for: .productPictures, yourKey: true) == .none)
    }

    /// The whole request, so anything added to it later fails here.
    @Test func onlyTheBarcodeGoes() throws {
        let sent = try #require(secretItem.pictureCode)
        let request = try #require(PictureLookUp.request(for: sent))
        #expect(request.url?.absoluteString
            == "https://world.openproductsfacts.org/api/v2/product/5012345678900?fields=code,product_name,image_front_url")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        #expect(request.allHTTPHeaderFields == ["User-Agent": FoodLabels.userAgent, "Accept": "application/json"])

        let answer = try #require(try PictureLookUp.answer(from: try reply(["image_front_url": front]), for: code))
        let picture = try #require(answer.picture)
        let download = PictureLookUp.request(forPicture: picture)
        #expect(download.url?.absoluteString == front)
        #expect(download.httpMethod == "GET" && download.httpBody == nil)
        #expect(download.allHTTPHeaderFields == ["User-Agent": FoodLabels.userAgent, "Accept": "image/jpeg"])
        for each in [request, download] {
            let words = "\(each.url?.absoluteString ?? "") \(each.allHTTPHeaderFields ?? [:])".lowercased()
            for secret in ["acorn", "4101", "2200", "birthday", "loft", "want"] { #expect(!words.contains(secret), "\(secret)") }
        }
    }

    @Test func aMakersNumberIsNeverSent() throws {
        let number = try #require(ProductCode("4101"))
        #expect(PictureLookUp.request(for: number) == nil)
        #expect(CollectionItem(name: "Acorn cart", code: ProductCode("4101")).pictureCode == nil)
        #expect(CollectionItem(name: "A picture book", code: ProductCode("9780306406157")).pictureCode?.value == "9780306406157")
    }

    @Test func aReplyGivesThePictureAndANameToOffer() throws {
        let answer = try #require(try PictureLookUp.answer(from: try reply([
            "code": "5012345678900", "product_name": "  Acorn\ncart, large ", "image_front_url": front
        ]), for: code))
        #expect(answer.picture?.absoluteString == front)
        #expect(answer.title == "Acorn cart, large")
        let long = try #require(try PictureLookUp.answer(from: try reply(["product_name": String(repeating: "a", count: 5_000)]), for: code))
        #expect(long.title?.count == CollectionItem.maxNameLength && long.picture == nil)
        // Not known, and known with nothing to show.
        #expect(try PictureLookUp.answer(from: try reply([:], status: 0), for: code) == nil)
        let bare = try #require(try PictureLookUp.answer(from: try reply([:]), for: code))
        #expect(bare.picture == nil && bare.title == nil)
    }

    @Test func aBadReplyIsRefused() throws {
        #expect(throws: PictureLookUp.Problem.unreadable) { try PictureLookUp.answer(from: Data("<html>".utf8), for: code) }
        let other = try reply(["code": "4006381333931", "image_front_url": front])
        #expect(throws: PictureLookUp.Problem.unreadable) { try PictureLookUp.answer(from: other, for: code) }
    }

    @Test(arguments: [
        "http://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.example.com/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org.example.com/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://someone@images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org:8443/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg?who=1",
        "https://images.openproductsfacts.org/images/products/400/638/133/3931/front_en.4.400.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/../front_en.4.400.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.full.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.svg",
        "https://images.openproductsfacts.org/front_en.4.400.jpg",
        "", "not an address"
    ])
    func aPictureAnywhereElseIsRefused(address: String) throws {
        let answer = try #require(try PictureLookUp.answer(from: try reply(["image_front_url": address]), for: code))
        #expect(answer.picture == nil)
    }

    @Test func aShortBarcodeMatchesTheirPaddedOne() throws {
        let short = try #require(ProductCode("96385074"))
        let padded = "https://images.openproductsfacts.org/images/products/000/009/638/5074/front_en.12.400.jpg"
        let answer = try #require(try PictureLookUp.answer(from: try reply(["code": "0000096385074", "image_front_url": padded]), for: short))
        #expect(answer.picture?.absoluteString == padded)
    }

    @Test func onlyAPictureOfASensibleSizeIsTaken() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0, 0, 0, 0]), png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        try PictureLookUp.check(jpeg)
        try PictureLookUp.check(png)
        for bad in [Data(), Data("<svg/>".utf8), Data("<html>not here</html>".utf8), Data("GIF89a".utf8)] {
            #expect(throws: PictureLookUp.Problem.notAPicture) { try PictureLookUp.check(bad) }
        }
        #expect(throws: PictureLookUp.Problem.tooLarge) { try PictureLookUp.check(jpeg + Data(count: PictureLookUp.maxBytes)) }
    }

    @Test func theLimitIsKeptFromTheSentLog() {
        func line(_ ago: TimeInterval, _ host: String = PictureLookUp.host) -> EgressRecord {
            EgressRecord(date: now.addingTimeInterval(-ago), host: host, purpose: "Picture look-up", sources: [.productPictures], bytesSent: 13)
        }
        let full = (0..<PictureLookUp.perMinute).map { line(Double($0)) }
        #expect(PictureLookUp.perMinute < 15)
        #expect(PictureLookUp.mayAsk(sent: [], now: now))
        #expect(PictureLookUp.mayAsk(sent: Array(full.dropLast()), now: now))
        #expect(!PictureLookUp.mayAsk(sent: full, now: now))
        // A minute later it may, and neither a picture's own download nor another source counts.
        #expect(PictureLookUp.mayAsk(sent: full, now: now.addingTimeInterval(61)))
        #expect(PictureLookUp.mayAsk(sent: full.map { line(now.timeIntervalSince($0.date), PictureLookUp.imageHost) }, now: now))
        // A clock put back doesn't stop it for good.
        #expect(PictureLookUp.mayAsk(sent: full, now: now.addingTimeInterval(-3_600)))
    }

    @Test func yourOwnPhotoAlwaysWins() {
        var mine = CollectionItem(name: "Acorn cart", barcode: code)
        mine.picture = ItemPicture(from: .yourPhoto, added: now)
        let bare = CollectionItem(name: "Treehouse", barcode: code)
        let collection = ItemCollection(name: "Thimble Row", owner: "Ella", items: [mine, bare, CollectionItem(name: "Bicycle", code: ProductCode("4152"))])
        #expect(collection.picturesToFind().map(\.name) == ["Treehouse"])
        #expect(collection.picturesToFind(skipping: [bare.id]).isEmpty)
        var book = CollectionBook(collections: [collection])
        let found = ItemPicture(from: .openProductsFacts, added: now, barcode: code.value)
        let overMine = book.addLookedUp(found, to: mine.id, in: collection.id)
        #expect(!overMine)
        #expect(book.collections[0].items[0].picture == mine.picture)
        let overNone = book.addLookedUp(found, to: bare.id, in: collection.id)
        #expect(overNone)
        // The picture and nothing else.
        var expected = bare
        expected.picture = found
        #expect(book.collections[0].items[1] == expected)
        let toNothing = book.addLookedUp(found, to: UUID(), in: collection.id)
        #expect(!toNothing)
    }

    @Test func undoTakesBackOnlyWhatWasAdded() {
        let items = ["Acorn cart", "Treehouse", "Bicycle", "Piano"].map { CollectionItem(name: $0, barcode: code) }
        let collection = ItemCollection(name: "Thimble Row", owner: "Ella", items: items)
        var book = CollectionBook(collections: [collection])
        func looked() -> ItemPicture { ItemPicture(from: .openProductsFacts, added: now, barcode: code.value) }
        let earlier = looked(), first = looked(), second = looked(), mine = ItemPicture(from: .yourPhoto, added: now)
        book.addLookedUp(earlier, to: items[0].id, in: collection.id)
        book.addLookedUp(first, to: items[1].id, in: collection.id)
        book.addLookedUp(second, to: items[2].id, in: collection.id)
        // Replaced with a photo, a note written and one marked as had since: all of that stays.
        book.change(items[2].id, in: collection.id) { $0.picture = mine }
        book.change(items[1].id, in: collection.id) { $0.note = "From Gran"; $0.state = .have }
        book.takeBack([first.id, second.id, mine.id])
        let after = book.collections[0].items
        #expect(after.map(\.picture) == [earlier, nil, mine, nil])
        #expect(after[1].note == "From Gran" && after[1].state == .have)
    }

    @Test func whereItCameFromIsKeptAndAnOlderVaultOpens() throws {
        let found = ItemPicture(from: .openProductsFacts, added: now, barcode: code.value)
        #expect(found.from.words == "Open Products Facts")
        #expect(PictureLookUp.page(for: found)?.absoluteString == "https://world.openproductsfacts.org/product/5012345678900")
        #expect(PictureLookUp.page(for: ItemPicture(from: .yourPhoto, added: now)) == nil)
        var item = CollectionItem(name: "Acorn cart")
        item.picture = found
        var vault = Vault()
        vault.collections = CollectionBook(collections: [ItemCollection(name: "Thimble Row", owner: "Ella", items: [item])])
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).collections == vault.collections)
        // Written before a picture had a barcode: the photo is still there.
        let old = try JSONDecoder().decode(ItemPicture.self, from: Data(#"{"id":"5B2E0F5A-9C1B-4F0B-8A55-3B0C6C0E7A11","from":"yourPhoto","added":0}"#.utf8))
        #expect(old.from == .yourPhoto && old.barcode == nil)
    }
}
