import Foundation
@testable import InglenookCore
import Testing

// The conversation of 30 Dec 2026, turn by turn. The family, their collections and the towns are invented.

/// A follow-up keeps its subject, and is never searched for word for word.
@Suite("Follow-ups keep what they are about") struct FollowUpTests {
    static let last = "kids wellies size 12"

    @Test(arguments: [
        ("I don't mind where you get them from just get the images", WebSearchIntent.followUp("images, any shop or site")),
        ("I don\u{2019}t mind where", .followUp("any shop or site")),
        ("we don't care which site", .followUp("any shop or site")),
        ("anywhere will do", .followUp("any shop or site")),
        ("just do it", .sameAgain),
        ("OK, go on", .sameAgain),
        ("any of them", .sameAgain),
        ("it doesn't matter", .sameAgain),
        ("look again", .followUp("")),
        ("The cheapest one", .followUp("The cheapest one")),
        ("what about in blue", .followUp("what about in blue")),
        ("the blue one", .followUp("the blue one")),
        ("how much is it?", .followUp("how much is it")),
        ("are any of those in stock", .followUp("are any of those in stock")),
        ("which one has the best reviews", .followUp("which one has the best reviews")),
        ("google it", .followUp("")),
        // Something new, or nothing to do with the search.
        ("how much is a PS5", .search("how much is a PS5")),
        ("find me a slow cooker", .search("a slow cooker")),
        ("thanks", .none),
        ("what's for tea", .none),
        ("remind me to buy them on Friday", .none),
        ("And Saturday?", .none)
    ])
    func afterASearch(said: String, intent: WebSearchIntent) {
        #expect(WebSearchIntent.read(said, lastSearch: Self.last) == intent, "\(said)")
    }

    /// With no search to be about, the words are never the search, whatever the model makes of them.
    @Test(arguments: ["I don't mind where you get them from just get the images", "the cheapest one", "google it", "how much is it", "look it up"])
    func withNothingBefore(said: String) async {
        for need in WebSearchIntent.Need.allCases {
            let intent = await WebSearchIntent.decide(said) { _, _ in need }
            #expect(intent == .unclear || intent == .none, "\(said), \(need): \(intent)")
        }
    }

    /// "Just do it" after an answer from a brain is about that answer, not a search from before it.
    @Test(arguments: ["just do it", "try again", "I don't mind"])
    func afterSomethingElseItIsNotTheSearchs(said: String) async {
        #expect(await WebSearchIntent.decide(said, lastSearch: Self.last, justSearched: false) { _, _ in .web } == .none)
    }

    @Test func theModelsSayGoesWithTheLastSearchToo() async {
        for need in [WebSearchIntent.Need.web, .followUp, .unsure] {
            #expect(await WebSearchIntent.decide("anything good nearby", lastSearch: Self.last) { _, _ in need } == .followUp("anything good nearby"))
        }
    }

    @Test func theSameSearchAgainAddsNothing() {
        #expect(WebSearchIntent.followUpQuery("", lastSearch: Self.last) == Self.last)
        #expect(WebSearchIntent.askAgain(for: Self.last) == "Shall I search again for \u{201C}kids wellies size 12\u{201D}?")
    }

    @Test func whatToLookUpIsReadFromTheNextWords() {
        #expect(WebSearchIntent.answersWhat("Air fryers, please") == "Air fryers, please")
        #expect(WebSearchIntent.answersWhat("search for air fryers") == "air fryers")
        for other in ["never mind", "no", "add milk to the list", "And Saturday?", "it"] {
            #expect(WebSearchIntent.answersWhat(other) == nil, "\(other)")
        }
    }
}

/// A search the shield has taken the subject out of is held back, not sent with a hole in it.
@Suite("A search keeps its subject or doesn't go") struct SearchSubjectTests {
    static func clean(_ query: String, found: [ShieldFinding] = []) async -> ShieldOutcome {
        await WebSearchShield.clean(query, people: ShieldFamily.people(query: query), places: ShieldFamily.places,
                                    now: ShieldFamily.now, calendar: ShieldFamily.calendar, ownWords: true) { _ in ShieldModelResult(found: found) }
    }

    @Test(arguments: [("What's the weather at 14 Larch Grove today?", ShieldDetail.address), ("opening times for Hillside Primary", .school),
                      ("how much is it for Isla", .name)])
    func heldBackWithTheReason(query: String, detail: ShieldDetail) async {
        guard case .blocked(let block) = await Self.clean(query), case .subjectHeldBack(let found) = block.reason else {
            Issue.record("sent: \(query)")
            return
        }
        #expect(found.contains(detail))
        // No way to send it anyway, and it says what to do.
        #expect(block.fallback == nil)
        #expect(block.spoken.contains("I don't send") && block.spoken.hasSuffix("Say it another way and I'll look. Nothing was sent."))
    }

    /// The medicine is the subject, and it goes without who it is for.
    @Test func aMedicineGoesWithoutTheName() async {
        guard case .ready(let search) = await Self.clean("Calpol for Isla") else {
            Issue.record("held back")
            return
        }
        #expect(search.text.contains("Calpol") && !search.text.contains("Isla"))
    }

    /// The on-device model can take a town for a name. The rest isn't sent, and neither is the town.
    @Test func whatTheModelTakesOutCountsToo() async {
        guard case .blocked(let block) = await Self.clean("What's the weather in Thornbury today?", found: [ShieldFinding("Thornbury", .otherName)]) else {
            Issue.record("sent")
            return
        }
        #expect(block.reason == .subjectHeldBack([.otherName]) && block.fallback == nil)
    }

    @Test(arguments: ["goggles for Isla", "school shoes for Izzy size 2", "What's the weather in Thornbury today?", "swimming lessons near LS6 2QT",
                      "Headingley swimming club kit", "present for Rose"])
    func aSearchWithItsSubjectStillGoes(query: String) async {
        guard case .ready = await Self.clean(query) else {
            Issue.record("held back: \(query)")
            return
        }
    }

    @Test func plainWordsSayNothingOfTheSubject() {
        #expect(!SearchSubject.isNamed(in: "What's the weather in today?"))
        #expect(!SearchSubject.isNamed(in: "get the images"))
        #expect(SearchSubject.isNamed(in: "find me something to do on Sunday"))
        #expect(SearchSubject.isNamed(in: "is Argos open"))
    }
}

/// A town in your own question is what you want looked up, home's or not.
@Suite("The place in a weather question") struct WeatherPlaceTests {
    static let people = [ShieldPerson(names: ["Ella"], description: "a child"), ShieldPerson(names: ["James Mensah", "Grandad James"], description: "an adult"),
                         ShieldPerson(names: ["Lynn"], description: "an adult"), ShieldPerson(names: ["Thornley"], description: "a child")]

    static func read(_ text: String, area: String = "Thornbury", address: String? = "14 Larch Grove, Thornbury, LS6 2QT") -> WeatherAsk? {
        WeatherAsk.read(text, people: people, area: area, address: address, now: WeatherQuestionTests.now, calendar: WeatherQuestionTests.calendar)
    }

    @Test(arguments: [("Thornbury", nil), ("Thornbury, Kent", nil), ("", "Thornbury, Kent"), ("LS6", "Thornbury, Kent, LS6 2QT"),
                      ("LS6", "14 Larch Grove, Thornbury"), ("", "The Laurels, Larch Grove, Thornbury, LS6 2QT")] as [(String, String?)])
    func homesOwnTownIsLookedUpAsHome(area: String, address: String?) {
        guard case .look(let question)? = Self.read("What's the weather in Thornbury today?", area: area, address: address) else {
            Issue.record("held back or not read: \(area), \(address ?? "none")")
            return
        }
        #expect(question.place == "Thornbury")
        #expect(question.isAbout(home: area, address: address), "\(area), \(address ?? "none")")
        // Web search is left the town too, for when Apple Weather can't answer.
        #expect(!SearchShield.privateParts(area: area, address: address).contains("Thornbury"))
    }

    @Test func aHouseBeforeACountyIsStillPrivate() {
        #expect(SearchShield.privateParts(area: "", address: "The Laurels, Kent") == ["The Laurels"])
        #expect(SearchShield.privateParts(area: "", address: "The Laurels, Thornbury") == ["The Laurels"])
    }

    /// A town that only sounds like someone, or has their name in it, is a town.
    @Test(arguments: ["Leeds", "King's Lynn", "Thornbury", "Thornlea"])
    func otherTownsAreLookedUp(town: String) {
        guard case .look(let question)? = Self.read("What's the weather in \(town) today?", area: "York", address: nil) else {
            Issue.record("held back: \(town)")
            return
        }
        #expect(question.place == town && !question.isAbout(home: "York"))
    }

    @Test(arguments: ["What's the weather for Ella's party?", "What's the weather in Ella?", "Will it rain at Grandad James's?"])
    func aNameIsHeldBackAndHomeOffered(text: String) {
        guard case .held(.name(let place), let home)? = Self.read(text) else {
            Issue.record("looked up: \(text)")
            return
        }
        #expect(home.place == nil && !place.isEmpty)
        #expect(WeatherAsk.words(.name(place)).hasSuffix(WeatherAsk.homeInstead))
    }

    @Test func anAddressIsHeldBackUnlessItIsHome() {
        #expect(Self.read("What's the weather at 9 Oak Road today?") == .held(.address, home: WeatherQuestion(days: [WeatherQuestionTests.today])))
        for own in ["What's the weather at 14 Larch Grove today?", "What's the weather in Larch Grove today?", "What's the weather in LS6 2QT?"] {
            #expect(Self.read(own) == .look(WeatherQuestion(days: [WeatherQuestionTests.today])), "\(own)")
        }
        // The first half of a postcode is an area, like a town.
        #expect(Self.read("What's the weather in ls7 today?") == .look(WeatherQuestion(place: "LS7", days: [WeatherQuestionTests.today])))
        #expect(Self.read("Who's at swimming at 9 Oak Road?") == nil)
    }
}

/// A job for one of the family's collections is not a search.
@Suite("Asking for something for a collection") struct CollectionAskTests {
    static let ellas = ItemCollection(name: "Thimble Row family", owner: "Ella"), sams = ItemCollection(name: "Thimble Row", owner: "Sam")
    static let trains = ItemCollection(name: "Train set", owner: "Percy")
    static let one = CollectionBook(collections: [ellas, trains]), two = CollectionBook(collections: [ellas, sams, trains])

    @Test(arguments: ["Can you get the product images for the Thimble Row family??", "find pictures for Thimble Row", "Add the photos for Ella's Thimble Row please",
                      "I want pictures of all the Thimble Row figures", "look up pictures for the Thimble Row collection"])
    func pictures(said: String) {
        #expect(CollectionAsk.read(said, in: Self.one) == CollectionAsk(job: .pictures, collections: [Self.ellas.id]), "\(said)")
    }

    @Test(arguments: ["Fix Ella's Thimble Row", "Build out the rest of Thimble Row", "Can you complete the Thimble Row family", "add the rest of the Thimble Row range",
                      "get the names and pictures of the items in Thimble Row"])
    func fix(said: String) {
        #expect(CollectionAsk.read(said, in: Self.one) == CollectionAsk(job: .fix, collections: [Self.ellas.id]), "\(said)")
    }

    /// The whole of the second and fourth turns: what was said, then a follow-up with no name in it.
    @Test func aFollowUpKeepsTheCollection() throws {
        let first = try #require(CollectionAsk.read("Can you get the product images for the Thimble Row family??", in: Self.one))
        for more in ["I don't mind where you get them from just get the images", "just do it", "just get the images", "go on"] {
            #expect(CollectionAsk.read(more, in: Self.one, after: first) == first, "\(more)")
            #expect(CollectionAsk.read(more, in: Self.one) == nil, "\(more), with nothing before it")
        }
        #expect(CollectionAsk.read("Now build out the rest of the catalogue", in: Self.one, after: first)
                == CollectionAsk(job: .fix, collections: [Self.ellas.id]))
        #expect(CollectionAsk.read("What's on Saturday?", in: Self.one, after: first) == nil)
    }

    @Test func itAsksWhichWhenItCantTell() throws {
        let asked = try #require(CollectionAsk.read("Fix the three added and build out the rest of the catalogue", in: Self.one))
        #expect(asked.job == .fix && asked.collections == [Self.ellas.id, Self.trains.id] && asked.one == nil)
        #expect(CollectionAsk.which([Self.ellas, Self.trains]) == "Which one: Ella's Thimble Row family or Percy's Train set?")
        #expect(CollectionAsk.read("Percy's", in: Self.one, after: asked)?.one == Self.trains.id)
        // Two people with the same one: the name says whose.
        let same = try #require(CollectionAsk.read("find pictures for Thimble Row", in: Self.two))
        #expect(same.collections == [Self.ellas.id, Self.sams.id])
        #expect(CollectionAsk.read("find pictures for Sam's Thimble Row", in: Self.two)?.one == Self.sams.id)
    }

    @Test(arguments: ["find my photos of the garden", "get the pictures from the party", "fix the bin collection", "finish the homework", "complete the set",
                      "what's missing from Ella's Thimble Row", "search the web for Thimble Row pictures", "add the rest of the shopping to the list",
                      "find photos from last summer", "is Thimble Row any good", "fix the squeaky gate"])
    func otherThingsAreLeftAlone(said: String) {
        #expect(CollectionAsk.read(said, in: Self.one) == nil, "\(said)")
    }

    @Test func withNoCollectionsNothingIsOne() {
        #expect(CollectionAsk.read("Fix the collection", in: .empty) == nil)
    }
}

/// The conversation shows what the person typed, and the brain gets the whole instruction.
@Suite("What an instruction shows as") struct ShownAskTests {
    @Test func whatWasTypedShowsForEveryScreen() throws {
        let words = "Fix the three added and build out the rest of the catalogue"
        let builds: [AskToBuild] = [.collection(owner: "Ella", named: "Thimble Row"), .collection(owner: "Ella", named: nil), .recipe,
                                    .mealWeek(days: ["2027-01-04", "2027-01-10"]), .person(named: nil), .person(named: "Robin"),
                                    .chores(person: nil), .chores(person: "Sam"), .bills, .aim]
        for build in builds {
            let prompt = try #require(build.prompt(words))
            #expect(prompt != words && prompt.contains(words))
            #expect(ShownAsk.short(prompt) == words, "\(prompt)")
        }
    }

    @Test func aButtonShowsAShortLine() throws {
        var collection = ItemCollection(name: "Thimble Row", owner: "Ella", items: [CollectionItem(name: "Mill")])
        #expect(ShownAsk.short(CollectionBuild.fixPrompt(collection)) == "Fix Ella's Thimble Row and add the rest")
        collection.items = []
        #expect(ShownAsk.short(CollectionBuild.fixPrompt(collection)) == "Fill in Ella's Thimble Row")
        #expect(ShownAsk.short(try #require(DayShaping.breakDown(title: "Clear the shed"))) == "Break down \u{201C}Clear the shed\u{201D}")
        #expect(ShownAsk.short(try #require(DayShaping.brainDump("post the parcel\nring the vet"))) == "post the parcel\nring the vet")
        #expect(ShownAsk.short(try #require(MealIdeas.prompt(days: ["2027-01-04"]))) == "Suggest dinners for the days with none planned")
        #expect(!ShownAsk.short(CheckInLearning.askPrompt(checkInID: "a1")).contains("a1"))
    }

    @Test func aPersonsOwnWordsAreLeftAsTheyAre() {
        for own in ["Build a den from this: two sheets and a chair", "What's on this week?", "Add milk to the list", "Write a recipe from this: eggs and rice", ""] {
            #expect(ShownAsk.short(own) == own)
        }
    }

    /// A turn kept before this shows its short form too, and so does its title. The brain's own copy is whole.
    @Test func anOldKeptTurnOpensAndShowsTheShortForm() throws {
        let prompt = try #require(AskToBuild.collection(owner: "Ella", named: "Thimble Row").prompt("Add the mill"))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let kept = KeptExchange(question: "PLACE", brain: BrainSettings(kind: .claude), reply: "I've drafted it.", done: ["Added"], sentTo: "api.anthropic.com")
        let old = String(decoding: try encoder.encode(kept), as: UTF8.self).replacingOccurrences(of: "PLACE", with: prompt)
        let opened = try JSONDecoder().decode(KeptExchange.self, from: Data(old.utf8))
        #expect(opened.question == "Add the mill")
        #expect(opened.reply == kept.reply && opened.done == kept.done && opened.sentTo == kept.sentTo && opened.brain == kept.brain)
        var conversation = Conversation()
        conversation.record(question: prompt, reply: kept.reply, brain: .claude, policy: AccessPolicy())
        let thread = KeptThread(touchedAt: Date(), conversation: conversation, exchanges: [opened])
        #expect(PastConversation(thread: thread).title == "Add the mill")
        #expect(thread.conversation.turns.first?.text == prompt)
    }

    /// Asked about a collection they have, the brain is given its names and numbers, and nothing else.
    @Test func aCollectionGoesWithItsThings() throws {
        var mill = CollectionItem(name: "Mill", code: ProductCode("5341"), pricePence: 4299, state: .have, bought: BoughtMark(on: Date(timeIntervalSince1970: 0)))
        mill.note = "From Gran"
        let prompt = try #require(AskToBuild.collection(owner: "Ella", named: "Thimble Row", items: [mill, CollectionItem(name: "Bakery")]).prompt("Fix the two added"))
        #expect(prompt.contains("Mill (5341)\nBakery"))
        #expect(!prompt.contains("42") && !prompt.contains("Gran") && !prompt.lowercased().contains("bought"))
        #expect(ShownAsk.short(prompt) == "Fix the two added")
        // A new one has nothing to say.
        let new = try #require(AskToBuild.collection(owner: "Ella", named: nil, items: [mill]).prompt("Lego"))
        #expect(!new.contains("Mill"))
    }
}

/// Results that say something, and small print one tap away.
@Suite("What a search says it found") struct WebResultWordsTests {
    static let now = ShieldFamily.now
    static func result(_ shop: String, _ url: String, price: String? = nil, age: String? = nil) -> WebResult {
        WebResult(shop: shop, what: "A page", price: price, url: url, seenAt: now, pageAge: age)
    }

    @Test func severalPagesOfOneSiteAreOne() {
        let four = [Self.result("Thimble Row Official Website (UK)", "https://www.thimblerow.example.com/catalogue"),
                    Self.result("Thimble Row Official UK Store", "https://thimblerow.co.uk/"),
                    Self.result("Thimble Row Official Website (UK)", "https://www.thimblerow.com/"),
                    Self.result("Thimble Row 40th Anniversary", "https://www.thimblerow.com/40")]
        #expect(WebSearch.oneEach(Array(four.dropFirst())).map(\.url) == ["https://thimblerow.co.uk/"])
        // Another maker's page on a shared host is its own.
        #expect(WebSearch.siteName("https://a.wordpress.com/x") != WebSearch.siteName("https://b.wordpress.com/x"))
        #expect(WebSearch.siteName("https://weather.metoffice.gov.uk/x") == "metoffice" && WebSearch.siteName("https://www.nhs.uk/") == "nhs")
    }

    @Test func pricesAreKept() {
        let shop = [Self.result("Argos", "https://www.argos.co.uk/"), Self.result("Argos", "https://www.argos.co.uk/1", price: "£5.00"),
                    Self.result("Argos", "https://www.argos.co.uk/2", price: "£7.00"), Self.result("Argos", "https://www.argos.co.uk/help")]
        #expect(WebSearch.oneEach(shop).map(\.price) == ["£5.00", "£7.00"])
    }

    @Test func noReplyIsAListOfSiteNames() {
        let two = [Self.result("Thimble Row", "https://www.thimblerow.com/"), Self.result("Toy Barn", "https://www.toybarn.co.uk/")]
        let said = WebSearch.reply(two, answer: nil, search: "Thimble Row")
        #expect(said == "I didn't find a short answer, but these may help: Thimble Row and Toy Barn.")
        #expect(WebSearch.reply(two, answer: nil, search: "x", aloud: true).hasSuffix("The links are on the screen."))
        for text in [said, WebSearch.reply([], answer: nil, search: "x"), WebSearch.reply([Self.result("A", "https://a.co.uk/", price: "£1")], answer: nil, search: "x")] {
            #expect(!text.contains("on screen") && !text.contains("on the screen") && !text.contains("results"))
        }
    }

    /// "Your question didn't name a place. Tell me your town" is no answer.
    @Test func anAnswerThatTalksBackIsDropped() {
        let page = "https://www.example-weather.co.uk/today"
        func answer(_ words: String) -> WebAnswer? {
            WebSearch.answer(from: WebSearch.Reply(text: "ANSWER|\(words)|\(page)", citations: [], pages: [page: nil], searches: 1), seenAt: Self.now)
        }
        #expect(answer("Your question didn't name a place. For London, today is cloudy. Tell me your town for a local forecast.") == nil)
        #expect(answer("The maker's site has the whole catalogue, with pictures.") != nil)
        #expect(answer("The shop's page doesn't name a price.") != nil)
    }

    @Test func aPagesAgeIsSaidOnlyWhenItMatters() {
        func note(_ age: String?, price: String? = "£5.00") -> String? {
            WebSearch.ageNote(Self.result("Argos", "https://www.argos.co.uk/1", price: price, age: age), calendar: ShieldFamily.calendar)
        }
        #expect(note("3325 days ago") == "This is an old page, so check the price.")
        #expect(note("3325 days ago", price: nil) == nil)
        #expect(note("3 weeks ago") == "The page was last updated 3 weeks ago.")
        #expect(note("a month ago") == "The page was last updated 4 weeks ago.")
        #expect(note("April 30, 2026") == "The page was last updated 7 months ago.")
        for nothing in ["2 days ago", "5 hours ago", "recently", "", nil] { #expect(note(nothing) == nil) }
    }

    @Test func theBadgeOpensWhatWasSent() {
        var search = CleanSearch(text: "soft play near Leeds", removed: [.name], byModel: true)
        search.area = "Leeds"
        let sent = WhatWasSent.webSearch(search, with: .claude)
        #expect(sent.searched == "soft play near Leeds" && sent.listedInSentLog)
        let words = sent.lines.joined(separator: " ")
        for part in ["Claude searched the web", "Anthropic", "a family name", "Leeds", "30 days"] { #expect(words.contains(part), "\(part)") }
        // Apple Weather's answer never says a brain's company got it.
        for plain in [WhatWasSent.weather(named: true), .weather(named: false), .plainly, .mail, .placeNotFound, .dayOut(weather: true)] {
            #expect(!plain.lines.joined().contains("Anthropic") && plain.lines.joined().contains("No AI was asked"))
        }
        let brain = WhatWasSent.brain(AskFooterWords.words(.init(brain: .claude, outcome: .answered, sentTo: "api.anthropic.com", sources: [])), removed: [.school])
        #expect(brain.lines.count == 2 && brain.lines[1].contains("a school") && brain.listedInSentLog)
    }
}
