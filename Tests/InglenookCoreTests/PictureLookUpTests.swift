import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

// Looking a picture up by barcode (Michael, 29 Dec 2026). Every name, code and reply is invented (rule 7).

@Suite("Collections: a picture by barcode")
struct PictureLookUpTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let code = ProductCode("5012345678900")!
    private let front = "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg"

    private func reply(_ product: [String: Any], status: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["status": status, "product": product])
    }

    /// The whole request, so anything added to it later fails here.
    @Test func onlyTheBarcodeGoes() throws {
        var item = CollectionItem(name: "Acorn cart", code: ProductCode("4101"), pricePence: 2_200, state: .want,
                                  bought: BoughtMark(on: now, occasion: "Birthday"), barcode: code)
        item.note = "Hidden in the loft"
        let sent = try #require(item.pictureCode)
        let request = try #require(PictureLookUp.request(for: sent))
        #expect(request.url?.absoluteString == "https://world.openproductsfacts.org/api/v2/product/5012345678900?fields=code,image_front_url")
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        let words = "\(request.url?.absoluteString ?? "") \(request.allHTTPHeaderFields ?? [:])".lowercased()
        for secret in ["acorn", "4101", "2200", "birthday", "loft", "want"] { #expect(!words.contains(secret), "\(secret)") }
    }

    @Test func aMakersNumberIsNeverSent() throws {
        let number = try #require(ProductCode("4101"))
        #expect(PictureLookUp.request(for: number) == nil)
        #expect(CollectionItem(name: "Acorn cart", code: ProductCode("4101")).pictureCode == nil)
        #expect(CollectionItem(name: "A picture book", code: ProductCode("9780306406157")).pictureCode?.value == "9780306406157")
    }

    @Test func aReplyGivesThePictureOrNone() throws {
        let known = try reply(["code": "5012345678900", "image_front_url": front])
        #expect(try PictureLookUp.picture(from: known, for: code)?.absoluteString == front)
        let unknown = try reply([:], status: 0), bare = try reply([:])
        #expect(try PictureLookUp.picture(from: unknown, for: code) == nil)
        #expect(try PictureLookUp.picture(from: bare, for: code) == nil)
        #expect(throws: PictureLookUp.Problem.unreadable) { try PictureLookUp.picture(from: Data("<html>".utf8), for: code) }
        let other = try reply(["code": "4006381333931", "image_front_url": front])
        #expect(throws: PictureLookUp.Problem.unreadable) { try PictureLookUp.picture(from: other, for: code) }
    }

    @Test(arguments: [
        "http://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.example.com/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org.example.com/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://someone@images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org:8443/images/products/501/234/567/8900/front_en.4.400.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.jpg?who=1",
        "https://images.openproductsfacts.org/images/products/400/638/133/3931/front_en.4.400.jpg",
        "https://images.openproductsfacts.org/images/products/501/234/567/8900/front_en.4.400.svg",
        "https://images.openproductsfacts.org/front_en.4.400.jpg",
        "", "not an address"
    ])
    func aPictureAnywhereElseIsRefused(address: String) throws {
        let answer = try reply(["image_front_url": address])
        #expect(try PictureLookUp.picture(from: answer, for: code) == nil)
    }

    @Test func itWaitsRatherThanGoOverTheirLimit() {
        let full = (0..<PictureLookUp.perMinute).map { now.addingTimeInterval(-Double($0)) }
        #expect(PictureLookUp.perMinute < 15)
        #expect(PictureLookUp.wait(after: [], now: now) == 0)
        #expect(PictureLookUp.wait(after: Array(full.dropLast()), now: now) == 0)
        let wait = PictureLookUp.wait(after: full, now: now)
        #expect(wait > 50 && wait <= 60)
        #expect(PictureLookUp.wait(after: full, now: now.addingTimeInterval(61)) == 0)
    }

    @Test func itsCreditOpensItsOwnPage() {
        let found = ItemPicture(from: .openProductsFacts, added: now, barcode: code.value)
        #expect(found.fromWords == "From Open Products Facts")
        #expect(PictureLookUp.page(for: found)?.absoluteString == "https://world.openproductsfacts.org/product/5012345678900")
        #expect(PictureLookUp.page(for: ItemPicture(from: .yourPhoto, added: now)) == nil)
    }
}
