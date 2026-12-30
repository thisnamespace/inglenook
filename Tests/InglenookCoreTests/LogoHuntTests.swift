import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

/// Finding a company's logo on its own site (Michael, 30 Dec 2026): the fewest requests that will do, never to anybody
/// else's site, and with nothing about anyone in them. The pages are invented, for one real address on the list, since
/// only those may be asked.
@Suite("Company logos: finding one on its company's own site")
struct LogoHuntTests {
    private static let home = URL(string: "https://www.tesco.com/")!

    private static func hunt() throws -> LogoHunt { try #require(LogoHunt(domain: "tesco.com")) }

    /// One whose known icon wasn't there, and whose home page says this.
    private static func hunt(afterReading page: String) throws -> LogoHunt {
        var hunt = try Self.hunt()
        _ = hunt.next()
        let step = hunt.next()
        #expect(step?.want == .page && step?.url == home)
        hunt.read(page: Data(page.utf8), at: home)
        return hunt
    }

    private static func rest(_ hunt: LogoHunt) -> [String] {
        var hunt = hunt, found: [String] = []
        while let step = hunt.next() { found.append(step.url.absoluteString) }
        return found
    }

    @Test func aGoodIconAtTheKnownNameIsTheOnlyRequest() throws {
        var hunt = try Self.hunt()
        let start = hunt.next()
        let step = try #require(start)
        #expect(step.url.absoluteString == "https://www.tesco.com/apple-touch-icon.png" && step.want == .picture)
        let better = hunt.took(side: 180), next = hunt.next()
        #expect(better && next == nil)
    }

    @Test func aRequestSaysNothingAboutAnyone() throws {
        var hunt = try Self.hunt()
        let next = hunt.next()
        let step = try #require(next), request = step.request(at: step.url)
        #expect(request.httpMethod == "GET" && request.httpBody == nil && !request.httpShouldHandleCookies)
        #expect(request.value(forHTTPHeaderField: "Referer") == nil && request.value(forHTTPHeaderField: "Cookie") == nil && request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == FoodLabels.userAgent && request.url?.query == nil)
    }

    @Test func theSmallestIconThatIsLargeEnoughIsTriedFirst() throws {
        let page = """
        <html><head><!-- <link rel="icon" href="/hidden.png" sizes="192x192"> -->
        <link rel="stylesheet" href="/site.css"><link rel="icon" type="image/svg+xml" href="/icon.svg">
        <link rel="mask-icon" href="/mask.png"><link rel="icon" sizes="16x16" href="/16.png">
        <LINK REL="shortcut icon" SIZES="96x96" HREF="/96.png"><link rel="icon" sizes="512x512" href="/512.png">
        <link rel="apple-touch-icon" sizes="152x152" href="/152.png"><link rel="apple-touch-icon" href="img/touch.png">
        """
        let hunt = try Self.hunt(afterReading: page)
        #expect(Self.rest(hunt) == ["https://www.tesco.com/152.png", "https://www.tesco.com/img/touch.png", "https://www.tesco.com/favicon.ico"])
    }

    @Test func nobodyElsesSiteIsEverNext() throws {
        let page = """
        <link rel="apple-touch-icon" href="https://cdn.example.com/icon.png"><link rel="icon" sizes="192x192" href="//tesco.com.example.com/a.png">
        <link rel="manifest" href="https://example.com/site.webmanifest"><link rel="icon" sizes="192x192" href="https://assets.tesco.com/b.png">
        """
        let hunt = try Self.hunt(afterReading: page)
        #expect(Self.rest(hunt) == ["https://assets.tesco.com/b.png", "https://www.tesco.com/favicon.ico"])
        // A page that turned out to be on another site is nobody's to read.
        var other = try Self.hunt()
        _ = other.next()
        _ = other.next()
        other.read(page: Data(#"<link rel="apple-touch-icon" href="/a.png">"#.utf8), at: try #require(URL(string: "https://www.example.com/")))
        #expect(Self.rest(other).isEmpty)
    }

    @Test func aManifestIsReadOnlyWhenThePageNamesNoGoodIcon() throws {
        var hunt = try Self.hunt(afterReading: #"<link rel="manifest" href="/app/site.webmanifest">"#)
        let next = hunt.next()
        let step = try #require(next)
        #expect(step.want == .manifest && step.url.absoluteString == "https://www.tesco.com/app/site.webmanifest")
        let json = #"""
        {"icons": [{"src": "one-colour.png", "sizes": "192x192", "purpose": "monochrome"}, {"src": "cut.png", "sizes": "192x192", "purpose": "maskable"},
                   {"src": "small.png", "sizes": "48x48"}, {"src": "192.png", "sizes": "192x192", "purpose": "any maskable"}, {"src": "drawn.svg", "sizes": "any"}]}
        """#
        hunt.read(manifest: Data(json.utf8), at: step.url)
        #expect(Self.rest(hunt) == ["https://www.tesco.com/app/192.png", "https://www.tesco.com/app/small.png", "https://www.tesco.com/favicon.ico"])
        let both = try Self.hunt(afterReading: #"<link rel="manifest" href="/m.json"><link rel="apple-touch-icon" href="/t.png">"#)
        #expect(!Self.rest(both).contains("https://www.tesco.com/m.json"))
    }

    @Test func aSmallOneIsKeptWhileABetterIsLookedFor() throws {
        var hunt = try Self.hunt()
        _ = hunt.next()
        let first = hunt.took(side: 57), page = hunt.next()
        #expect(first && page?.want == .page)
        hunt.read(page: Data(#"<link rel="icon" sizes="48x48" href="/48.png"><link rel="icon" sizes="96x96" href="/96.png">"#.utf8), at: Self.home)
        #expect(Self.rest(hunt) == ["https://www.tesco.com/96.png", "https://www.tesco.com/favicon.ico"], "Nothing smaller than it has")
        let worse = hunt.took(side: 48), better = hunt.took(side: 96)
        #expect(!worse && better)
    }

    @Test func theBareNameIsTriedOnceWhereWWWDoesNotAnswer() throws {
        var hunt = try Self.hunt()
        _ = hunt.next()
        let again = hunt.triesWithoutWWW(), step = hunt.next()
        #expect(again && step?.url.absoluteString == "https://tesco.com/apple-touch-icon.png")
        let twice = hunt.triesWithoutWWW()
        #expect(!twice)
    }

    @Test func noSiteIsAskedMoreThanAFewTimes() throws {
        var hunt = try Self.hunt(), asked = 0
        while let step = hunt.next(), asked < 50 {
            asked += 1
            // A page that always names two more.
            hunt.read(page: Data(#"<link rel="icon" sizes="192x192" href="/\#(asked)a.png"><link rel="icon" sizes="192x192" href="/\#(asked)b.png">"#.utf8), at: step.url)
        }
        #expect(asked == LogoHunt.mostSteps)
    }

    @Test func onlyAPictureThatCouldBeALogoWillDo() {
        #expect(LogoHunt.isPicture(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) && LogoHunt.isPicture(Data([0, 0, 1, 0, 1, 0])))
        #expect(!LogoHunt.isPicture(Data("<svg>".utf8)) && !LogoHunt.isPicture(Data("<html>".utf8)) && !LogoHunt.isPicture(Data()))
        #expect(!LogoHunt.isPicture(Data([0xFF, 0xD8, 0xFF]) + Data(count: LogoHunt.mostPictureBytes)))
        #expect(LogoHunt.isLogo(width: 180, height: 180) && LogoHunt.isLogo(width: 100, height: 120))
        #expect(!LogoHunt.isLogo(width: 32, height: 32) && !LogoHunt.isLogo(width: 600, height: 200) && !LogoHunt.isLogo(width: 9_000, height: 9_000) && !LogoHunt.isLogo(width: 0, height: 0))
        #expect(LogoHunt.side("16x16 32x32") == 32 && LogoHunt.side("any") == nil && LogoHunt.side(nil) == nil)
    }

    /// Reading a shop's page for a collection takes no notice of icons, as before.
    @Test func linksAreOnlyReadWhenAskedFor() {
        let page = Data(#"<title>Tunnel</title><link rel="icon" href="/a.png"><meta property="og:title" content="Tunnel">"#.utf8)
        func count(links: Bool) -> Int {
            var tags = 0
            PageTags(page).read(links: links) { _ in tags += 1 }
            return tags
        }
        #expect(count(links: false) == 2 && count(links: true) == 3)
    }
}
