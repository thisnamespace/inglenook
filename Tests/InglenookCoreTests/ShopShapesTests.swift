import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

// Pages laid out the ways makers and toy shops really lay them out (30 Dec 2026), with invented shops, things,
// numbers and prices (rule 7): a list with no data for search engines, one in JSON-LD, a page with only its tags to
// share, a price said in two or three places, and addresses written every way there is.

private func url(_ text: String) -> URL { URL(string: text)! }
private func read(_ html: String, at address: String = "https://www.thimblerow.example/figures/families") -> ShopPage {
    ShopPage(Data(html.utf8), at: url(address))
}
private func data(_ json: String) -> String { "<script type=\"application/ld+json\">\(json)</script>" }

@Suite("Collections: a page that lists many")
struct ShopListTests {
    /// A maker's own shop: a dozen to a page, the picture in one link with nothing said of it, the name in another,
    /// the price after, and the rest of the list behind "?p=2".
    private static let maker = """
    <html><head><title>Families | Thimble Row</title></head><body>
    <nav><a href="/">Home</a><a href="/vehicles">Vehicles</a><a href="/checkout/cart/">Basket</a></nav>
    <a href="/buildings"><img src="/media/banner.webp" alt="Our buildings"></a>
    <ol>
    <li><a href="https://thimblerow.example/products/otter-family"><img class="product" src="/media/cache/9f/4/1/4108_otter.webp" alt=""></a>
      <strong><a href="https://thimblerow.example/products/otter-family"> Otter Family </a></strong>
      <div class="reviews">96% <a href="https://thimblerow.example/products/otter-family#reviews">17 Reviews</a></div>
      <span class="price">&pound;26.99</span><a href="/wishlist/add/3">Add to wish list</a></li>
    <li><a href="https://thimblerow.example/products/tabby-cat-family"><img src="data:image/gif;base64,R0lGODlhAQAB" data-src="/media/cache/9f/tabby.webp" alt="Tabby Cat Family"></a>
      <strong><a href="https://thimblerow.example/products/tabby-cat-family">Tabby Cat Family</a></strong>
      <span class="special-price">Special Price £20.00</span> <span class="old-price">Regular Price £25.00</span></li>
    </ol>
    <a href="?p=3">3</a><a href="https://www.thimblerow.example/figures/families?p=2">Next</a><a href="/figures/babies?p=2">Babies</a>
    </body></html>
    """

    @Test func theMakersOwnListFillsInMany() throws {
        let page = read(Self.maker)
        let entries = page.entries(seen: Date()).filter(\.isSold)
        #expect(entries.map(\.name) == ["Otter Family", "Tabby Cat Family"])
        #expect(entries.map { $0.price?.pence } == [2_699, 2_000])
        #expect(entries[0].page?.absoluteString == "https://thimblerow.example/products/otter-family")
        #expect(entries[0].leads.map(\.picture.absoluteString) == ["https://www.thimblerow.example/media/cache/9f/4/1/4108_otter.webp"])
        // The blank kept until it is scrolled to is no picture.
        #expect(entries[1].leads.map(\.picture.path) == ["/media/cache/9f/tabby.webp"])
        // The rest of this list, in order, and not of another.
        #expect(page.more.map { $0.query ?? "" } == ["p=2", "p=3"])
        // A tile that leads to more of them has no price, so it is no thing to add.
        #expect(!entries.contains { $0.name.contains("uildings") })
    }

    /// One page's worth, set against a rough list: each by its name or number, and none by where it stands.
    @Test func eachIsMatchedByNameAndNeverByPlace() {
        var list = RangeList(range: "Thimble Row")
        for entry in read(Self.maker).entries(seen: Date()) { list.add(entry) }
        #expect(list.same(as: "tabby cat family", code: nil)?.leads.first?.picture.path == "/media/cache/9f/tabby.webp")
        #expect(list.meant(by: "tabby cart family").sure?.name == "Tabby Cat Family")
        #expect(list.same(as: "Hedgehog Family", code: nil) == nil)
    }

    /// A department store: the range's name before each, written twice, with the maker's number only in the address.
    @Test func aShopsListIsReadToo() throws {
        let page = read("""
            <a href="/thimble-row/thimble-row-acorn-cart-4101/" title="Thimble Row - Acorn Cart"><img src="/image_resize/w300/h300/products/6115/4101-cart.jpg" alt="Thimble Row - Acorn Cart">
              <span>Thimble Row - Acorn Cart</span><span>Thimble Row - Acorn Cart</span> (1) £22.50 In Stock</a>
            <a href="/thimble-row/thimble-row-treehouse-4104/"><img srcset="https://media.barn.example/i/tree?w=300 300w, https://media.barn.example/i/tree?w=900 900w, https://media.barn.example/i/tree?w=2400 2400w" alt="Thimble Row Treehouse">
              Thimble Row Treehouse Was £40 Now £32 Save £8</a>
            """, at: "https://www.barn.example/thimble-row/")
        var list = RangeList(range: "Thimble Row")
        for entry in page.entries(seen: Date()) { list.add(entry) }
        #expect(list.entries.map(\.name) == ["Acorn Cart", "Treehouse"])
        #expect(list.entries.map { $0.price?.pence } == [2_250, 3_200])
        // Found by a number in the address, which is not taken for the maker's.
        #expect(list.same(as: "The cart", code: ProductCode("4101"))?.name == "Acorn Cart" && list.entries[0].number == nil)
        #expect(list.entries[1].pictures.map { $0.query ?? "" } == ["w=900"])
    }

    @Test func aListInDataIsRead() throws {
        let page = read(data(#"{"@context":"https://schema.org","@type":"ItemList","itemListElement":[{"@type":"ListItem","position":1,"name":"Acorn Cart","url":"https://www.barn.example/p/1"},{"@type":"ListItem","position":2,"item":{"@type":"Product","name":"Treehouse","mpn":"4104","url":"/p/2","image":"/i/2.jpg","offers":{"@type":"Offer","price":32,"priceCurrency":"GBP"}}}]}"#)
            + data(#"{"@type":"BreadcrumbList","itemListElement":[{"@type":"ListItem","position":1,"name":"Toys","item":"https://www.barn.example/toys"}]}"#),
                        at: "https://www.barn.example/toys/thimble-row")
        let entries = page.entries(seen: Date())
        #expect(entries.map(\.name) == ["Acorn Cart", "Treehouse"])
        #expect(entries[0].page?.path == "/p/1" && entries[0].pictures.isEmpty)
        #expect(entries[1].number == ProductCode("4104") && entries[1].price?.pence == 3_200 && entries[1].leads.map(\.picture.path) == ["/i/2.jpg"])
    }

    @Test func aStrangeListIsReadAsNothing() {
        for html in ["", "<", "<a", "<a href=", "<a href='/x'><img src='/x.jpg'", "<img", "</", "<a href='javascript:alert(1)'>Cart £4</a>",
                     "<a href='https://192.168.1.1/x'>Router £4</a>", "<a href='https://elsewhere.example/x'>Cart £4</a>", String(repeating: "<a ", count: 400),
                     "<script>var a = \"<a href='/x'>Cart £4</a>\"</script>", "<!-- <a href='/x'>Cart £4</a> -->"] {
            #expect(read(html).entries(seen: Date()).isEmpty, "\(html.prefix(40))")
        }
        let bytes = ShopRangePage(Data([0xFF, 0x3C, 0x61, 0x20, 0x00, 0x3E, 0x3C]), at: url("https://www.barn.example/"))
        #expect(bytes.cards.isEmpty)
    }
}

@Suite("Collections: a product's page in the shapes shops write")
struct ShopShapesTests {
    private let shop = "https://www.barn.example/thimble-row/acorn-cart-4101/"
    private func match(_ html: String, _ name: String = "Acorn Cart", code: String? = nil) -> ShopPage.Match? {
        read(html, at: shop).match(name, code: code.flatMap { ProductCode($0) }, range: "Thimble Row", alone: true)
    }

    /// Tags to share and nothing else, with the price in the title too.
    @Test func onlyTagsToShare() throws {
        let found = try #require(match("""
            <title>Thimble Row - Acorn Cart only £22.50</title><meta property="og:title" content="Thimble Row - Acorn Cart">
            <meta property="og:image" content="//images.barn.example/i/4101?$pdp$&amp;fmt=auto"><meta property="og:price:amount" content="22.50">
            <meta property="og:price:currency" content="GBP">
            """))
        #expect(found.pictures.map(\.absoluteString) == ["https://images.barn.example/i/4101?$pdp$&fmt=auto"])
        #expect(found.pence == 2_250)
    }

    @Test(arguments: [
        #"<meta property="og:image:secure_url" content="https://cdn.shopkeep.example/a.webp">"#, #"<meta name="twitter:image" content="//cdn.shopkeep.example/a.webp">"#,
        #"<link rel="image_src" href="https://cdn.shopkeep.example/a.webp">"#, #"<meta itemprop="image" content="http://cdn.shopkeep.example/a.webp">"#,
        #"<img alt="Thimble Row Acorn Cart" src="/loading.gif" data-src="https://cdn.shopkeep.example/a.webp">"#,
        #"<img alt="Acorn Cart" srcset="https://cdn.shopkeep.example/a.webp 2x">"#
    ])
    func aPictureIsFoundWhereverItIsSaid(tag: String) {
        #expect(match("<title>Acorn Cart</title>" + tag)?.pictures.map(\.absoluteString) == ["https://cdn.shopkeep.example/a.webp"], "\(tag)")
    }

    @Test func aPictureOfSomethingElseOnThePageIsNotTaken() {
        #expect(match(#"<title>Acorn Cart</title><img alt="Treehouse" src="/tree.jpg"><img src="/banner.jpg"><img alt="Barn" src="/logo.png">"#)?.pictures.isEmpty == true)
    }

    /// A shop's own number, or the barcode, where the maker's belongs is not another thing's number.
    @Test(arguments: ["BRN-88123", "5012345678900", "TR4101", "88123456"])
    func aShopsOwnNumberDoesNotHideThePicture(number: String) {
        let page = data(#"{"@type":"Product","name":"Thimble Row Acorn Cart","mpn":"\#(number)","image":"/a.jpg"}"#)
        #expect(match(page, code: "4101")?.pictures.map(\.path) == ["/a.jpg"], "\(number)")
    }

    @Test func anotherMakersNumberStillDoes() {
        #expect(match(data(#"{"@type":"Product","name":"Acorn Cart","mpn":"4199","image":"/a.jpg"}"#), code: "4101") == nil)
    }

    /// One of the things beside it isn't it, and doesn't stop it being found.
    @Test func whatElseYouMightLikeIsNotIt() throws {
        let page = "<title>Acorn Cart</title><meta property=\"og:image\" content=\"/share.jpg\">"
            + data(#"[{"@type":"Product","name":"Thimble Row Acorn Cart","image":["/a.jpg"]},{"@type":"Product","name":"Thimble Row Acorn Cart Horse","image":"/horse.jpg"}]"#)
        let found = try #require(match(page))
        #expect(found.pictures.map(\.path) == ["/a.jpg", "/share.jpg"])
    }

    @Test func pluralsAndTheRangesNameDoNotMatter() {
        #expect(match(data(#"{"@type":"Product","name":"Thimble Row Tabby Cats Family","image":"/a.jpg"}"#), "tabby cat family")?.pictures.count == 1)
    }

    /// A line break inside a name, or a comma too many, is a slip and not the end of the page.
    @Test func dataWithASlipInItIsStillRead() {
        let slip = data("<!-- {\"@type\":\"Product\",\n\"name\":\"Acorn\n Cart\",\"image\":[\"/a.jpg\",],\"offers\":{\"price\":\"22.50\",\"priceCurrency\":\"GBP\"},} -->")
        #expect(match(slip)?.pictures.map(\.path) == ["/a.jpg"] && match(slip)?.pence == 2_250)
    }

    @Test func whatAPageIsAboutIsOfferedWhenItIsNotWhatWasAsked() throws {
        let page = read("<title>Family Oak Cart | Barn</title><meta property=\"og:image\" content=\"/a.jpg\"><meta property=\"product:price:amount\" content=\"12\"><meta property=\"product:price:currency\" content=\"GBP\">", at: shop)
        #expect(page.match("large car family", code: nil, alone: true) == nil)
        let about = try #require(page.about(seen: Date()))
        #expect(about.name == "Family Oak Cart" && about.price?.pence == 1_200 && about.leads.count == 1)
        // A page with nothing for sale on it is about nothing.
        #expect(read("<title>Our story</title><meta property=\"og:image\" content=\"/a.jpg\">").about(seen: Date()) == nil)
    }

    // MARK: Prices

    @Test(arguments: [
        (#"{"@type":"Offer","price":"22.50","priceCurrency":"GBP"}"#, 2_250), (#"[{"price":22.5,"priceCurrency":"GBP"}]"#, 2_250),
        (#"{"@type":"AggregateOffer","lowPrice":"22.50","highPrice":"22.50","priceCurrency":"GBP"}"#, 2_250),
        (#"{"@type":"Offer","priceSpecification":[{"price":"1,022.50","priceCurrency":"GBP"}]}"#, 102_250),
        // Another country's, one with no currency, one of several, a range, and nothing.
        (#"{"price":"22.50","priceCurrency":"EUR"}"#, nil), (#"{"price":"22.50"}"#, nil), (#"[{"price":"20","priceCurrency":"GBP"},{"price":"30","priceCurrency":"GBP"}]"#, nil),
        (#"{"@type":"AggregateOffer","lowPrice":"10","highPrice":"22.50","priceCurrency":"GBP"}"#, nil), (#"{"price":"0.00","priceCurrency":"GBP"}"#, nil),
        (#"{"price":"from 20","priceCurrency":"GBP"}"#, nil)
    ] as [(String, Int?)])
    func onlyOnePlainPriceInPoundsIsTaken(offer: String, pence: Int?) {
        let found = match(data(#"{"@type":"Product","name":"Acorn Cart","image":"/a.jpg","offers":\#(offer)}"#))
        #expect(found != nil && found?.pence == pence, "\(offer)")
    }

    @Test(arguments: [("£26.99", 2_699), ("Now £49.99 Was £79.99 Save £30", 4_999), ("Special Price £20 Regular Price £25.00", 2_000), ("RRP £30 £24", 2_400),
                      ("£1,299.00", 129_900), ("From £10", nil), ("£10 £20", nil), ("3 for £20", nil), ("Free delivery over £40", nil), ("26.99", nil), ("€26.99", nil), ("", nil)]
          as [(String, Int?)])
    func aCardsPriceIsTheOneItAsksNow(words: String, pence: Int?) {
        #expect(ShopPrice.pence(onCard: words) == pence, "\(words)")
    }
}

@Suite("Collections: where a search and a page lead")
struct PageAddressTests {
    private let shop = "https://www.thimblerow.example/shop/"

    private func reply(_ text: String, _ pages: [String]) -> WebSearch.Reply {
        WebSearch.Reply(text: text, citations: [], pages: Dictionary(uniqueKeysWithValues: pages.map { ($0, String?.none) }), searches: 1, paused: nil)
    }

    private func asked(_ names: [String]) -> [CollectionSearch.Asked] {
        CollectionSearch.askable(names.map { (UUID(), $0, nil) }, isClear: { _ in true }).asked
    }

    @Test func aPageIsTheSearchsOwnHoweverItIsWritten() {
        let pages = reply("", ["http://www.thimblerow.example/shop/a", shop + "product.php?id=12", shop + "product.php?id=7", shop + "b?utm_source=x"])
        // Said with http, and asked for with https.
        #expect(CollectionSearch.page(shop + "a", in: pages)?.absoluteString == shop + "a")
        // Two things at one address told apart after the "?".
        #expect(CollectionSearch.page(shop + "product.php?id=7", in: pages)?.query == "id=7")
        #expect(CollectionSearch.page(shop + "product.php?id=12&utm_source=ai", in: pages)?.query == "id=12")
        #expect(CollectionSearch.page(shop + "b", in: pages) != nil)
        // Never one it didn't return.
        #expect(CollectionSearch.page(shop + "c", in: pages) == nil)
    }

    @Test func aPageTheReplyLeftOutIsFoundByItsAddress() throws {
        let things = asked(["Tabby cat family", "Treehouse", "Moon boat"])
        let found = CollectionSearch.pages(from: reply("LIST|\(shop)all\nPAGE|2|\(shop)t", [shop + "all", shop + "t", shop + "thimble-row-tabby-cat-family-4103", shop + "tabby-cat-triplets"]),
                                           asked: things, range: "Thimble Row")
        #expect(found[things[0].id]?.map(\.lastPathComponent) == ["thimble-row-tabby-cat-family-4103"])
        #expect(found[things[1].id]?.map(\.lastPathComponent) == ["t"] && found[things[2].id] == nil)
    }

    @Test func thePagesThatListTheRangeAreTaken() {
        let text = "RANGE|Thimble Row|\(shop)all\nLIST|\(shop)figures\nLIST|https://made-up.example/all\nLIST|\(shop)all\nITEM|Moon Boat|none|\(shop)figures\nITEM|Treehouse|none|\(shop)figures"
        let finds = CollectionSearch.finds(from: reply(text, [shop + "all", shop + "figures"]), asked: [], quotesPages: true)
        #expect(finds.lists.map(\.lastPathComponent) == ["all", "figures"] && finds.allLists == finds.lists)
        var range = RangeList(range: "Thimble Row")
        range.add(finds)
        // A list is no one thing's own page.
        #expect(range.entries.map(\.name) == ["Moon Boat", "Treehouse"] && range.entries.allSatisfy { $0.page == nil })
    }

    @Test func anotherCountrysSiteIsNamedAndNotFollowed() throws {
        let page = url("https://www.thimblerow.example/shop/a")
        #expect(ShopAddress.next("https://www.thimblerow.co.uk/a", from: page) == nil)
        #expect(ShopAddress.elsewhere("https://www.thimblerow.co.uk/a", from: page).map(ShopAddress.site(of:)) == "thimblerow.co.uk")
        for place in ["/b", "https://192.168.1.1/a", "https://thimblerow.example/a", ""] { #expect(ShopAddress.elsewhere(place, from: page) == nil, "\(place)") }
    }

    /// The fewest sites that have everything come up ticked, a list's first, and one that wouldn't answer counts for nothing.
    @Test func theBestSitesAreReadyToAgreeTo() {
        let a = UUID(), b = UUID(), c = UUID()
        let pages = [a: [url("https://barn.example/a"), url("https://sidings.example/a")], b: [url("https://barn.example/b")], c: [url("https://quay.example/c")]]
        var sites = PictureSites.none
        #expect(sites.offers(for: pages).filter(\.isBest).map(\.site) == ["barn.example", "quay.example"])
        let listed = sites.offers(for: pages, lists: [url("https://www.thimblerow.example/all")], wanting: 3)
        #expect(listed.first?.site == "thimblerow.example" && listed.first?.things == 3 && listed.first?.isBest == true)
        sites.set("barn.example", allowed: true)
        #expect(sites.offers(for: pages).map(\.site) == ["quay.example"])
        // The other site with a page for one of them is offered once the first wouldn't answer.
        #expect(Set(sites.offers(for: pages, refusing: ["barn.example"]).map(\.site)) == ["quay.example", "sidings.example"])
    }

    // MARK: Which names go

    private func isClear(_ words: String) -> Bool {
        var vault = Vault()
        vault.profiles = ShieldFamily.book
        return vault.productWordsAreClear(now: ShieldFamily.now, calendar: ShieldFamily.calendar)(words)
    }

    /// Names on a shelf that read like a place, a job or a person's name heard wrong.
    @Test(arguments: ["Country Tree School", "Village Clinic Nurse", "Cosy Cottage Hospital", "Hilltop Riding Club", "Elsa the Otter", "Seaside Ice Cream Van", "Family Oak Cart (4102)"])
    func aToysOwnNameIsLookedUp(name: String) {
        #expect(isClear(name), "\(name)")
    }

    /// What is the family's own stays: a name, a school a profile mentions, a health word, an address and a number.
    @Test(arguments: ["Isla's cart", "The wagon Theo painted", "Okafor family boat", "Hillside Primary", "Izzy", "Cart for her eczema", "Cart from 14 Larch Grove", "Ring 07700 900123"])
    func whatIsTheFamilysOwnIsNot(name: String) {
        #expect(!isClear(name), "\(name)")
    }
}
