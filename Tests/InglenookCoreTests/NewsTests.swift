import Foundation
import Testing
@testable import InglenookCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The BBC's headlines after a spoken morning, and what to play next. Every headline here is invented.
@Suite("News headlines")
struct NewsTests {
    static func item(_ title: String, _ link: String = "https://www.bbc.co.uk/news/articles/c1") -> String {
        "<item>\n<title>\(title)</title>\n<description>Words</description>\n<link>\(link)</link>\n</item>"
    }
    static func feed(_ items: String..., head: String = "") -> Data {
        Data("<?xml version=\"1.0\"?>\(head)<rss version=\"2.0\"><channel><title>BBC News</title><link>https://www.bbc.co.uk/news</link>\(items.joined())</channel></rss>".utf8)
    }
    static let titles = ["Harbour bridge opens a year early", "Two hurt in motorway crash", "Rare owl seen on city library roof", "Village bakes its longest loaf",
                         "Lost tortoise found four miles from home"]
    static var headlines: [Headline] {
        titles.enumerated().compactMap { index, title in URL(string: "https://www.bbc.co.uk/news/articles/c\(index)").map { Headline(title: title, link: $0) } }
    }

    // MARK: The look-up

    @Test func itIsOffAndOpensOneHostForOneLookUp() throws {
        let manifest = ConnectorManifest.manifest(for: .news)
        #expect(manifest.hosts == ["feeds.bbci.co.uk"] && manifest.maxAccess == .read)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none)
        #expect(!Vault.fresh.newsOn && Vault.fresh.newsGuard.allowedHosts.isEmpty)
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .news)
        #expect(vault.newsOn && vault.newsGuard.allowedHosts == ["feeds.bbci.co.uk"])
        #expect(vault.networkGuard.allowedHosts.isEmpty, "Nothing else may use it")
        #expect(vault.policy.cloudVisibility(for: .news, yourKey: true) == CloudVisibility.none)
        let hasTool = ToolDescriptor.all.contains { $0.connector == .news }
        #expect(!hasTool, "No brain can ask for it")
    }

    @Test func theRequestSaysNothingAboutAnyone() throws {
        let request = try #require(BBCNews.request())
        #expect(request.url?.absoluteString == "https://feeds.bbci.co.uk/news/rss.xml" && request.url?.query == nil)
        #expect(request.httpMethod == "GET" && request.httpBody == nil)
        let headers = request.allHTTPHeaderFields ?? [:]
        #expect(Set(headers.keys) == ["User-Agent", "Accept", "Accept-Language"])
        #expect(headers["User-Agent"] == FoodLabels.userAgent && headers["Accept-Language"] == "en-GB")
    }

    // MARK: Reading the list

    @Test func headlinesAreAsTheBBCWroteThem() throws {
        let read = try HeadlineFeed.read(Self.feed(Self.item("<![CDATA[Minister says 'no' & leaves]]>", "https://www.bbc.co.uk/news/articles/c1?at_medium=RSS"),
                                                   Self.item("Caf&#233; wins &quot;best scone&quot; &amp; a cup", "https://www.bbc.com/news/c2")))
        #expect(read.map(\.title) == ["Minister says 'no' & leaves", "Caf\u{E9} wins \"best scone\" & a cup"])
        #expect(read.first?.link.absoluteString == "https://www.bbc.co.uk/news/articles/c1?at_medium=RSS")
    }

    static let badItems: [String] = [
        item("Click <b>here</b>", "https://www.bbc.co.uk/news/x"), item("&lt;script&gt;go()&lt;/script&gt;", "https://www.bbc.co.uk/news/x"),
        item("<![CDATA[<img src=x>]]>", "https://www.bbc.co.uk/news/x"), item("Hidden\u{202E} words", "https://www.bbc.co.uk/news/x"),
        item("A mark nobody knows &boom;", "https://www.bbc.co.uk/news/x"), item(String(repeating: "Long ", count: 60), "https://www.bbc.co.uk/news/x"),
        item("", "https://www.bbc.co.uk/news/x"), item("12345", "https://www.bbc.co.uk/news/x"),
        item("Over http", "http://www.bbc.co.uk/news/x"), item("Somewhere else", "https://www.bbc.co.uk.bad.example/news"),
        item("A script", "javascript:alert(1)"), item("Another app", "shortcuts://run-shortcut?name=x"),
        item("With a name in it", "https://robin@www.bbc.co.uk/news/x"), item("Another door", "https://www.bbc.co.uk:8443/news/x"),
        item("The same story", "https://www.bbc.co.uk/news/good"), "<item><title>No link</title></item>", "<item><link>https://www.bbc.co.uk/news/x</link></item>"
    ]

    /// One that can't be trusted whole is dropped, and the good one beside it stays.
    @Test(arguments: NewsTests.badItems)
    func aHostileItemIsDropped(bad: String) throws {
        let read = try HeadlineFeed.read(Self.feed(Self.item("A good one", "https://www.bbc.co.uk/news/good"), bad))
        #expect(read.map(\.title) == ["A good one"])
    }

    @Test func aListThatIsNotOneIsRefused() {
        let good = Self.item("A good one")
        let swelling = Self.feed(good, head: "<!DOCTYPE rss [<!ENTITY a \"aaaa\"><!ENTITY b \"&a;&a;&a;\">]>")
        let huge = Self.feed(good, String(repeating: " ", count: HeadlineFeed.maxBytes))
        for data in [swelling, huge, Data("<html><title>Sign in to the wifi</title></html>".utf8), Data([0xFF, 0xFE, 0x00]), Data(), Self.feed()] {
            #expect(throws: HeadlineFeed.Problem.unreadable) { try HeadlineFeed.read(data) }
        }
    }

    @Test func onlySoManyAreEverRead() throws {
        let many = (0..<500).map { Self.item("Story \($0)", "https://www.bbc.co.uk/news/c\($0)") }.joined()
        #expect(try HeadlineFeed.read(Self.feed(many)).count == HeadlineFeed.maxItems)
    }

    // MARK: Reading them out

    @Test func theyAreSaidAfterWhoTheyAreFrom() {
        let round = HeadlineRound.choose(from: Self.headlines, count: 3, gentle: false)
        let said = ["From the BBC."] + Array(Self.titles.prefix(3))
        #expect(round.spoken == said)
        #expect(round.headline(at: 0) == nil && round.headline(at: 1) == 0 && round.headline(at: 3) == 2 && round.headline(at: 4) == nil)
        #expect(round.line == "3 headlines from the BBC.")
    }

    @Test func upsettingOnesAreLeftOutAndCounted() {
        let round = HeadlineRound.choose(from: Self.headlines, count: 3, gentle: true)
        #expect(round.headlines.map(\.title) == [Self.titles[0], Self.titles[2], Self.titles[3]] && round.leftOut == 1)
        #expect(round.spoken.last == "I left out 1 that may upset children.")
        let none = HeadlineRound.choose(from: [Self.headlines[1]], count: 3, gentle: true)
        #expect(none.headlines.isEmpty && none.line == "The only one may upset children, so I left it out.")
        // What the conversation keeps never holds a headline.
        for title in Self.titles { #expect(!round.line.contains(title)) }
    }

    @Test func thePlainWordListLeavesOrdinaryNewsAlone() {
        for title in ["Man charged with murder", "Dozens killed in blast", "War enters second year", "Bombing inquiry opens", "Teenager stabbed"] {
            #expect(UpsettingWords.isIn(title), "\(title)")
        }
        for title in ["Stable owners celebrate", "Explorers reach the pole", "Warm weather on the way", "Executive steps down", "Sussex win the cup"] {
            #expect(!UpsettingWords.isIn(title), "\(title)")
        }
        var mornings = MorningExtras.none
        let calendar = MailDatesTests.calendar
        #expect(mornings.isGentle(at: MailDatesTests.date(2027, 1, 14, 7), calendar: calendar))
        #expect(!mornings.isGentle(at: MailDatesTests.date(2027, 1, 14, 22), calendar: calendar))
        mornings.gentle = false
        #expect(!mornings.isGentle(at: MailDatesTests.date(2027, 1, 14, 7), calendar: calendar))
    }

    // MARK: What is said to it

    @Test func theNewsIsAskedForInPlainWords() {
        for words in ["What's the news?", "Read me the headlines", "news", "The news please, Inglenook", "What\u{2019}s in the news today?"] {
            #expect(NewsAsk.isForHeadlines(words), "\(words)")
        }
        for words in ["Any news from school?", "Tell Gran the news", "What's new?", "Add newspaper to the shopping"] {
            #expect(!NewsAsk.isForHeadlines(words), "\(words)")
        }
    }

    @Test func tellMeMoreIsAboutTheOneBeingRead() {
        func story(_ words: String, said: Int? = nil) -> NewsAsk.Story? { NewsAsk.story(words, among: Self.headlines, said: said) }
        #expect(story("Tell me more", said: 2) == .open(2))
        #expect(story("Tell me more") == .which)
        #expect(story("Open that one", said: 0) == .open(0))
        #expect(story("Tell me more about the second one", said: 0) == .open(1))
        #expect(story("Tell me more about number four") == .open(3))
        #expect(story("Open the last one") == .open(4))
        #expect(story("Tell me more about the eighth one") == .which)
        #expect(story("Tell me more about the tortoise") == .open(4))
        #expect(story("More about the owl", said: 0) == .open(2))
        #expect(story("Open the kitchen blinds", said: 0) == nil, "Not about a story")
        #expect(story("What's for dinner?", said: 0) == nil)
        #expect(NewsAsk.story("Tell me more", among: [Self.headlines[0]], said: nil) == .open(0))
        #expect(NewsAsk.isForMore("Tell me more") && NewsAsk.isForMore("open it") && NewsAsk.isForMore("more about the owl"))
        #expect(!NewsAsk.isForMore("open the back door") && !NewsAsk.isForMore("stop"))
    }

    // MARK: Then play

    @Test func aPodcastIsOnlyEverApples() throws {
        #expect(Podcast.offered.map(\.name) == ["Today in Focus", "The Daily"])
        #expect(Podcast.offered.first?.link?.absoluteString == "https://podcasts.apple.com/podcast/id1440133626")
        let read = try Podcast.read("https://podcasts.apple.com/gb/podcast/garden-hour/id123456789?i=1000681234567")
        #expect(read.id == "123456789" && read.name == "Garden hour")
        let named = try Podcast.read("Gran's favourite, https://podcasts.apple.com/podcast/id123456789")
        #expect(named.name == "Gran's favourite" && named.link?.query == nil)
        for bad in ["Today in Focus", "https://podcasts.apple.com.bad.example/podcast/id123456789", "http://podcasts.apple.com/podcast/id123456789",
                    "https://bad.example/podcast/id123456789", "shortcuts://run-shortcut?name=id123456789", "https://podcasts.apple.com/podcast/idea",
                    "https://podcasts.apple.com/gb/browse"] {
            #expect(throws: Podcast.Problem.noLink) { try Podcast.read(bad) }
        }
    }

    @Test func playIsForOneOnTheList() throws {
        var mornings = MorningExtras.none
        #expect(mornings.playWords == nil && mornings.podcast(askedFor: "Play The Daily", afterMorning: true) == nil, "Nothing until one is chosen")
        for podcast in Podcast.offered { try mornings.add(podcast) }
        func asked(_ words: String, after: Bool = false) -> String? { mornings.podcast(askedFor: words, afterMorning: after)?.name }
        #expect(mornings.playWords == "Say play for Today in Focus.")
        #expect(asked("Play", after: true) == "Today in Focus" && asked("Play") == nil)
        #expect(asked("Then play") == "Today in Focus" && asked("Play my podcast") == "Today in Focus")
        #expect(asked("Play the Daily podcast, please") == "The Daily" && asked("open Daily") == "The Daily")
        #expect(asked("Play music in the kitchen", after: true) == nil && asked("Play the day", after: true) == nil)
        mornings.putFirst("1200361736")
        #expect(asked("Then play") == "The Daily")
        var full = mornings
        let twice = Result { try full.add(Podcast.offered[0]) }
        #expect(throws: Podcast.Problem.alreadyThere) { try twice.get() }
    }

    // MARK: Kept

    @Test func anOlderVaultOpensAndTheChoicesAreKept() throws {
        var vault = Vault.fresh
        #expect(vault.mornings == .none && vault.mornings.podcasts.isEmpty && vault.mornings.count == 3)
        vault.mornings.setCount(8)
        vault.mornings.setCount(500)
        #expect(vault.mornings.count == 3)
        vault.mornings.setCount(5)
        try vault.mornings.add(Podcast.offered[0])
        let data = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).mornings == vault.mornings)
        #expect(vault.forAnotherDevice().mornings == vault.mornings)
        var json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["mornings"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).mornings == .none)
        json["mornings"] = "later"
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).mornings == .none)
        json["mornings"] = ["count": 40, "podcasts": [["id": "../../x", "name": "Bad"], ["id": "1200361736", "name": "The Daily"]]] as [String: Any]
        let odd = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).mornings
        #expect(odd.count == 3 && odd.podcasts.map(\.name) == ["The Daily"] && odd.inMorning && odd.gentle)
        #expect(VaultLoss.sections["mornings"] != nil)
    }

    /// The app's side: one guarded request, logged, and no headline handed to a conversation's history or a brain.
    @Test func theAppSendsOneGuardedRequestAndKeepsNoHeadline() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"])
        let source = try #require(files.first { $0.path.hasSuffix("/AppModel+News.swift") }).source
        func times(_ words: String) -> Int { source.components(separatedBy: words).count - 1 }
        #expect(times("GuardedHTTP.fetch(request, networkGuard: networkGuard") == 1 && times("GuardedHTTP.") == 1)
        #expect(times("networkGuard = vault.newsGuard") == 1 && times("beginSend(") == 1 && times("finishSend(") == 2)
        #expect(times("conversation.") == 0 && times("vault.memory") == 0 && times("update {") == 0)
        #expect(times("reply: round.line") == 1 && times("reply: round.spoken") == 0)
        let app = try #require(files.first { $0.path.hasSuffix("/AppModel.swift") }).source
        #expect(app.components(separatedBy: "news.clear()").count - 1 == 2, "Gone at a lock and at Erase")
    }
}
