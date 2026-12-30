import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

// The pages a collection's pictures come from (asked for by Michael, 30 Dec 2026). Every shop, page and thing is
// invented (rule 7).

@Suite("Collections: which addresses may be asked")
struct ShopAddressTests {
    @Test(arguments: [
        "http://www.thimblerow.example/acorn-cart", "ftp://www.thimblerow.example/a", "javascript:alert(1)", "data:text/html,hello",
        "https://192.168.1.1/admin", "https://127.0.0.1/", "https://10.0.0.4/", "https://[::1]/", "https://localhost/", "https://router.local/",
        "https://nas.lan/", "https://printer/", "https://server.tail1234.ts.net/", "https://192-168-1-1.sslip.io/", "https://home.nabu.casa/",
        "https://someone:secret@www.thimblerow.example/", "https://someone@www.thimblerow.example/", "https://www.thimblerow.example:8443/", "", "acorn cart"
    ])
    func aPrivateOrOddAddressIsRefused(address: String) {
        #expect(ShopAddress.safe(address) == nil, "\(address)")
    }

    @Test func aShopsAddressIsTakenWithoutItsFragment() {
        #expect(ShopAddress.safe(" https://www.thimblerow.example/shop/acorn-cart?size=2#reviews ")?.absoluteString
                == "https://www.thimblerow.example/shop/acorn-cart?size=2")
        #expect(ShopAddress.safe("https://www.thimblerow.example:443/a") != nil)
        #expect(ShopAddress.safe("https://www.thimblerow.example/" + String(repeating: "a", count: 3_000)) == nil)
    }

    @Test func aSiteIsNamedAsItIsKnown() {
        #expect(ShopAddress.site(ofHost: "www.thimblerow.example") == "thimblerow.example")
        #expect(ShopAddress.site(ofHost: "Shop.Trains.Thimblerow.example") == "thimblerow.example")
        #expect(ShopAddress.site(ofHost: "www.acorntoys.co.uk") == "acorntoys.co.uk")
        #expect(ShopAddress.site(ofHost: "acorntoys.co.uk") == "acorntoys.co.uk")
        // Two shops on one host are two sites.
        #expect(ShopAddress.site(ofHost: "acorntoys.myshopify.com") == "acorntoys.myshopify.com")
    }

    @Test func aRedirectIsFollowedOnlyWithinTheSite() throws {
        let page = try #require(URL(string: "https://www.thimblerow.example/shop/4101"))
        #expect(ShopAddress.next("/shop/acorn-cart", from: page)?.absoluteString == "https://www.thimblerow.example/shop/acorn-cart")
        #expect(ShopAddress.next("https://shop.thimblerow.example/a", from: page) != nil)
        for place in ["https://elsewhere.example/shop/4101", "https://thimblerow.example.elsewhere.example/", "http://www.thimblerow.example/shop/4101",
                      "https://192.168.1.1/", "//elsewhere.example/a", "/login?next=/shop/4101", "/account/login", "/captcha",
                      "https://www.thimblerow.example/shop/4101"] {
            #expect(ShopAddress.next(place, from: page) == nil, "\(place)")
        }
        #expect(ShopAddress.next(nil, from: page) == nil)
    }

    /// The whole of what a shop is sent: its own address and the app's name.
    @Test func aShopIsSentItsOwnAddressAndNothingElse() throws {
        let page = try #require(URL(string: "https://www.thimblerow.example/shop/acorn-cart"))
        for request in [ShopAddress.request(page: page), ShopAddress.request(picture: page)] {
            #expect(request.url == page && request.httpMethod == "GET" && request.httpBody == nil && !request.httpShouldHandleCookies)
            let headers = request.allHTTPHeaderFields ?? [:]
            #expect(Set(headers.keys) == ["User-Agent", "Accept", "Accept-Language"])
            #expect(headers["User-Agent"] == FoodLabels.userAgent && headers["Accept-Language"] == "en-GB")
        }
    }

    @Test func aShopThatSaysNoIsLeftAlone() {
        for status in [401, 403, 429, 451, 503] { #expect(ShopAddress.isRefusal(status)) }
        for status in [200, 404, 500] { #expect(!ShopAddress.isRefusal(status)) }
    }

    @Test func onlyAPictureIsTakenForOne() {
        #expect(ShopPicture.isOne(Data([0xFF, 0xD8, 0xFF, 0xE0])))
        #expect(ShopPicture.isOne(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])))
        #expect(ShopPicture.isOne(Data("RIFF1234WEBPVP8 ".utf8)))
        for bad in ["", "<svg xmlns='x'/>", "<html>not here</html>", "RIFF1234WAVEfmt ", "%PDF-1.7 aaaaaaa"] {
            #expect(!ShopPicture.isOne(Data(bad.utf8)), "\(bad)")
        }
        #expect(!ShopPicture.isOne(Data([0xFF, 0xD8, 0xFF]) + Data(count: ShopPicture.mostBytes)))
    }
}

@Suite("Collections: reading a product's page")
struct ShopPageTests {
    private let address = URL(string: "https://www.thimblerow.example/shop/acorn-cart")!

    private func page(_ head: String, at url: URL? = nil) -> ShopPage {
        ShopPage(Data("<!doctype html><html><head>\(head)</head><body><p>Hello</p></body></html>".utf8), at: url ?? address)
    }

    private func data(_ json: String) -> String { "<script type=\"application/ld+json\">\(json)</script>" }

    @Test func thePictureAndNumberComeFromThePagesOwnWords() throws {
        let read = page("""
            <title>Acorn Cart | Thimble Row</title>
            <META content='https://images.thimblerow.example/share.jpg?w=1200&amp;q=80' property="og:image">
            <meta name="twitter:image" content="//images.thimblerow.example/card.jpg">
            \(data(#"{"@context":"https://schema.org","@graph":[{"@type":"BreadcrumbList"},{"@type":["Product"],"name":"Acorn Cart","mpn":4101,"sku":"TR-9","image":["/i/one.jpg",{"@type":"ImageObject","url":"/i/two.jpg"}]}]}"#))
            """)
        let made1 = read.match("acorn cart", code: nil, alone: true)
        let match = try #require(made1)
        #expect(match.pictures.map(\.absoluteString) == ["https://www.thimblerow.example/i/one.jpg", "https://www.thimblerow.example/i/two.jpg",
                                                         "https://images.thimblerow.example/share.jpg?w=1200&q=80",
                                                         "https://images.thimblerow.example/card.jpg"])
        #expect(match.number == ProductCode("4101"))
        // A page found for several things is a list, so its own picture is of none of them.
        #expect(read.match("Acorn cart", code: nil, alone: false)?.pictures.count == 2)
    }

    @Test func aPageWithOnlyAPictureToShareIsReadToo() throws {
        let read = page("<title>Acorn Cart</title><meta property=\"og:image\" content=\"http://www.thimblerow.example/cart.jpg\">")
        let made2 = read.match("Acorn cart", code: nil, alone: true)
        let match = try #require(made2)
        // Written with http, asked for with https.
        #expect(match.pictures.map(\.absoluteString) == ["https://www.thimblerow.example/cart.jpg"])
        #expect(match.number == nil)
        #expect(read.match("Acorn cart", code: nil, alone: false) == nil)
        #expect(read.match("Moon boat", code: nil, alone: true) == nil)
    }

    @Test func theRightThingIsPickedFromAList() throws {
        let read = page(data(#"{"@type":"ItemList","itemListElement":[{"item":{"@type":"Product","name":"Acorn Cart","mpn":"4101","image":"/a.jpg"}},{"item":{"@type":"Product","name":"Treehouse","mpn":"4120","image":"/t.jpg"}}]}"#))
        #expect(read.match("Treehouse", code: nil, alone: false)?.pictures.map(\.path) == ["/t.jpg"])
        // By its number, whatever it is called here.
        #expect(read.match("The oak treehouse with a rope swing", code: ProductCode("4120"), alone: false)?.pictures.map(\.path) == ["/t.jpg"])
        #expect(read.match("Moon boat", code: nil, alone: false) == nil)
        // The same name with another maker's number is another thing.
        #expect(read.match("Treehouse", code: ProductCode("4199"), alone: true) == nil)
    }

    @Test func aNumberIsOnlyThatOfTheThingNamed() throws {
        let deluxe = page(data(#"{"@type":"Product","name":"Acorn Cart Deluxe","mpn":"4109","image":"/d.jpg"}"#))
        #expect(deluxe.match("Acorn cart", code: nil, alone: true)?.number == nil)
        // The range's name, the maker and the number itself may stand beside it.
        let whole = page(data(#"{"@type":"Product","name":"Thimble Row Acorn Cart 4101 by Oakley","brand":{"name":"Oakley"},"mpn":"4101","image":"/d.jpg"}"#))
        #expect(whole.match("Acorn cart", code: nil, range: "Thimble Row", alone: true)?.number == ProductCode("4101"))
        // A shop's own number is not the maker's.
        let shops = page(data(#"{"@type":"Product","name":"Acorn Cart","sku":"88123","image":"/d.jpg"}"#))
        #expect(shops.match("Acorn cart", code: nil, alone: true)?.number == nil)
    }

    @Test func hostileAddressesAreDropped() {
        let bad = ["javascript:alert(1)", "data:image/png;base64,AAAA", "https://192.168.1.1/cam.jpg", "https://router.local/a.jpg", "file:///etc/passwd",
                   "https://a:b@www.thimblerow.example/a.jpg", "https://www.thimblerow.example/a.svg", ""]
        for one in bad {
            let read = page("<title>Acorn Cart</title><meta property=\"og:image\" content=\"\(one)\">"
                + data(#"{"@type":"Product","name":"Acorn Cart","image":"\#(one)"}"#))
            #expect(read.match("Acorn cart", code: nil, alone: true)?.pictures.isEmpty == true, "\(one)")
        }
    }

    @Test func aStrangePageIsReadAsNothing() {
        let deep = String(repeating: "{\"@graph\":[", count: 300) + String(repeating: "]}", count: 300)
        for text in ["", "<", "<meta", "<title>", "<script type='application/ld+json'>{\"@type\":", "<!-- never closed", "\u{0}\u{1}\u{2}", data(deep), data("[[[[null]]]]"),
                     "<meta property=og:image content=>", String(repeating: "<meta ", count: 5_000)] {
            #expect(page(text).match("Acorn cart", code: nil, alone: true)?.pictures.isEmpty != false)
        }
        let bytes = ShopPage(Data([0xFF, 0xFE, 0x3C, 0x00, 0x3C]), at: address)
        #expect(bytes.products.isEmpty && bytes.pictures.isEmpty)
    }

    /// Words in a script or a comment are not the page's own.
    @Test func onlyTheTagsThemselvesAreRead() {
        let read = page("""
            <!-- <meta property="og:image" content="/comment.jpg"> -->
            <script>var a = '<meta property="og:image" content="/script.jpg">';</script>
            <title>Acorn Cart</title><meta property="og:image" content="/real.jpg">
            """)
        #expect(read.pictures.map(\.path) == ["/real.jpg"])
    }

    @Test func aHugePageIsReadOnlyToItsLimit() {
        let start = "<title>Acorn Cart</title><meta property=\"og:image\" content=\"/near.jpg\">"
        let huge = start + String(repeating: "<p>word</p>", count: 200_000) + "<meta property=\"twitter:image\" content=\"/far.jpg\">"
        #expect(huge.utf8.count > ShopPage.mostBytes)
        #expect(ShopPage(Data(huge.utf8), at: address).pictures.map(\.path) == ["/near.jpg"])
    }

    @Test func aPictureSeveralPagesShareIsNotTheThing() throws {
        let logo = try #require(URL(string: "https://images.thimblerow.example/logo.png")), one = try #require(URL(string: "https://images.thimblerow.example/1.jpg"))
        let first = try #require(URL(string: "https://www.thimblerow.example/1")), second = try #require(URL(string: "https://www.thimblerow.example/2"))
        let a = UUID(), b = UUID()
        let kept = PictureLead.withoutShared([a: [PictureLead(picture: logo, page: first), PictureLead(picture: one, page: first)],
                                              b: [PictureLead(picture: logo, page: second)]])
        #expect(kept[a]?.map(\.picture) == [one])
        #expect(kept[b]?.isEmpty == true)
    }
}

/// A number is kept only when a page's own words show it beside the name (Michael, 30 Dec 2026).
@Suite("Collections: a number a page shows")
struct NumberCheckTests {
    private let number = ProductCode("4101")!

    @Test(arguments: ["Acorn Cart 4101", "4101 Acorn cart, £12.00", "Thimble Row 4101 Acorn Cart (2026)", "New! Acorn Cart - 4101 - in stock", "ACORN CART: 4101. Ages 3 and up"])
    func oneBesideTheNameIsKept(words: String) {
        #expect(NumberCheck.shows(number, beside: "Acorn cart", in: words), "\(words)")
    }

    @Test(arguments: [
        "", "Acorn Cart", "4101", "Acorn Cart 4102", "Treehouse 4101", "Acorn Cart £41.01", "Acorn Cart 41010",
        // As near on both sides, so it could be either's.
        "4101 Acorn cart 4120 Treehouse",
        // In another sentence, or a long way off.
        "Acorn Cart is made of oak. Treehouse 4101", "Acorn Cart is a sturdy wooden toy that comes with a mouse and the number 4101",
        // Said twice, and not the same.
        "Acorn Cart 4101 | Acorn Cart 4109"
    ])
    func anythingElseIsNot(words: String) {
        #expect(!NumberCheck.shows(number, beside: "Acorn cart", in: words), "\(words)")
    }

    @Test func lettersAndDashesAreReadEitherWay() throws {
        let code = try #require(ProductCode(printed: "FS-53"))
        #expect(NumberCheck.shows(code, beside: "Honey bakery", in: "Honey Bakery FS53, £9.99"))
        #expect(NumberCheck.shows(code, beside: "Honey bakery", in: "FS-53 Honey Bakery"))
        #expect(!NumberCheck.shows(code, beside: "Honey bakery", in: "Honey Bakery FS-54"))
    }
}
