import Foundation
import Testing
@testable import InglenookCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One person's own books (30 Dec 2026). Every book, author and opinion is invented, and so is the family: Ella, whose
/// books they are, with Sam (rule 7).
@Suite("My books")
struct BooksTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let today = "2027-01-15"

    static func book(_ title: String, _ author: String? = nil, _ state: BookState = .finished, on day: String? = nil, stars: Int? = nil, _ opinion: String? = nil) -> Book {
        Book(title: title, author: author, state: state, startedOn: state == .reading ? day : nil, finishedOn: state == .finished || state == .gaveUp ? day : nil,
             halfStars: stars, opinion: opinion, addedAt: now)
    }

    static let shelf = MyBooks(isOn: true, books: [
        book("The Quiet Harbour", "Nora Fell", on: "2026-07-12", stars: 9, "Slow to start. The lighthouse made me cry."),
        book("Salt and Thread", "Nora Fell", on: "2026-08-30", stars: 10),
        book("A Winter of Small Birds", "Nora Fell", on: "2026-02-03", stars: 8),
        book("Low Water: a Novel", "Jo Reed", .reading, on: "2027-01-02"),
        book("Emma", nil, on: "2025-03-03"),
        book("Nine Letters Home", nil, .wantToRead)
    ])

    static func read(_ text: String, in shelf: MyBooks = shelf, asked: Book.ID? = nil) -> BookAsk? {
        BookAsk.read(text, shelf: shelf, asked: asked, now: now, calendar: calendar)
    }

    static func logged(_ text: String, in shelf: MyBooks = shelf) -> (book: Book, sure: Bool)? {
        if case .log(let book, let sure)? = read(text, in: shelf) { return (book, sure) }
        return nil
    }

    // MARK: Said

    @Test func aBookIsLoggedInOneSentence() throws {
        let said = try #require(Self.logged("I've finished The Salt Road, loved it", in: .empty))
        #expect(said.sure && said.book.title == "The Salt Road" && said.book.state == .finished)
        #expect(said.book.opinion == "loved it" && said.book.halfStars == nil, "Loving it is never made into stars")
        let reading = try #require(Self.logged("I'm reading Tin Roofs by Imran Vale on my Kindle", in: .empty)).book
        #expect(reading.title == "Tin Roofs" && reading.author == "Imran Vale" && reading.state == .reading && reading.format == .kindle)
        let wanted = try #require(Self.logged("I want to read The Salt Road, Gran recommended it", in: .empty)).book
        #expect(wanted.state == .wantToRead && wanted.recommendedBy == "Gran" && wanted.opinion == nil)
        let gone = try #require(Self.logged("I gave up on The Cartographer's Aunt by Imran Vale, too many maps", in: .empty)).book
        #expect(gone.state == .gaveUp && gone.opinion == "too many maps")
        let listed = try #require(Self.logged("Put The Orchard Keeper's Map on my reading list", in: .empty)).book
        #expect(listed.title == "The Orchard Keeper's Map" && listed.state == .wantToRead)
    }

    @Test func whatTheyThoughtIsKeptWordForWord() throws {
        let words = "It was slow to start, but I couldn\u{2019}t put it down. Four and a half stars"
        let said = try #require(Self.logged("I\u{2019}ve finished The Quiet Harbour. " + words)).book
        #expect(said.opinion == words && said.halfStars == 9)
        // A question at the end of an opinion is still part of it, and goes to no brain.
        #expect(Self.logged("I've finished The Quiet Harbour. Loved it, but why did she leave?")?.book.opinion == "Loved it, but why did she leave?")
        // Only stars, or only who lent it, isn't an opinion.
        let stars = try #require(Self.logged("I've read The Salt Road by Jo Reed, which Gran lent me, five stars", in: .empty)).book
        #expect(stars.halfStars == 10 && stars.lentBy == "Gran" && stars.opinion == nil && stars.author == "Jo Reed")
        #expect(Self.logged("I've finished The Salt Road. My sister lent it to me", in: .empty)?.book.lentBy == "Sister")
    }

    @Test func daysAndTitlesWithCommas() {
        #expect(Self.logged("I finished The Salt Road yesterday", in: .empty)?.book.finishedOn == "2027-01-14")
        #expect(Self.logged("I finished The Salt Road on Wednesday, loved it", in: .empty)?.book.finishedOn == "2027-01-13")
        #expect(Self.logged("I've finished The Lion, the Lamp and the Ladder", in: .empty)?.book.title == "The Lion, the Lamp and the Ladder")
        // Said with no capitals, as dictation may write it, one that is here is still the one that is here.
        #expect(Self.logged("i've finished the quiet harbour by nora fell yesterday, loved it")?.book.title == "The Quiet Harbour")
        #expect(Self.logged("I'm reading low water")?.book.title == "Low Water: a Novel")
    }

    @Test func whatMayNotBeABookIsAskedAbout() {
        for text in ["I've started Slimming World", "I'm reading the orchard map", "I've finished the orchard map loved it", "I've finished Dune"] {
            #expect(Self.logged(text, in: .empty)?.sure == false, "\(text)")
        }
    }

    @Test func everydayWordsAreNotBooks() {
        for text in ["I've finished the washing", "I've finished my homework", "I'm reading the news", "I'm reading to Percy", "I want to read more", "I've given up on sugar",
                     "I've read Sam's report", "I've finished Emma's costume", "I've started Emma on solids", "What's on tomorrow?", "Add milk to the shopping list",
                     "I've finished The Quiet Harbour?", "Emma was late for school"] {
            #expect(Self.read(text) == nil, "\(text)")
        }
    }

    @Test func anOpinionComesLaterToo() throws {
        let harbour = Self.shelf.books[0].id, thread = Self.shelf.books[1].id
        #expect(Self.read("I loved The Quiet Harbour") == .thought(harbour, words: "I loved The Quiet Harbour", halfStars: nil))
        #expect(Self.read("Four stars for The Quiet Harbour") == .thought(harbour, words: nil, halfStars: 8))
        #expect(Self.read("Salt and Thread was her best") == .thought(thread, words: "Salt and Thread was her best", halfStars: nil))
        // To "How was it?", and only then.
        #expect(Self.read("The ending was a cheat", asked: harbour) == .thought(harbour, words: "The ending was a cheat", halfStars: nil))
        #expect(Self.read("The ending was a cheat") == nil)
        #expect(Self.read("four and a half stars", asked: harbour) == .thought(harbour, words: nil, halfStars: 9))
        #expect(Self.read("Good, but too long", asked: harbour) == .thought(harbour, words: "Good, but too long", halfStars: nil))
        #expect(Self.read("not now", asked: harbour) == .leaveIt)
        for text in ["What's on tomorrow?", "Add milk to the list", "Thanks", "Good morning", "Remind me to call Gran"] {
            #expect(Self.read(text, asked: harbour) == nil, "\(text)")
        }
    }

    @Test func questionsAreReadFromTheList() {
        let harbour = Self.shelf.books[0].id
        #expect(Self.read("What did I think of The Quiet Harbour?") == .whatIThought(harbour))
        #expect(Self.read("What did I think of the quiet harbour by Nora Fell?") == .whatIThought(harbour))
        #expect(Self.read("What did I think of The Salt Road?") == .notHere("The Salt Road"))
        #expect(Self.read("What did I think of the plan for Saturday?") == nil)
        #expect(Self.read("What did I read last summer?") == .span(BookSpan(from: "2026-06-01", to: "2026-09-01", label: "last summer")))
        #expect(Self.read("How many books have I read this year?") == .span(BookSpan.year(2027, label: "this year")))
        #expect(Self.read("What have I read by Nora Fell?") == .by("nora fell"))
        #expect(Self.read("Which books did I give five stars?") == .stars(atLeast: 10))
        #expect(Self.read("Which book did I say was about the sea?") == .mentioning("the sea"))
        #expect(Self.read("What should I read next?") == .next)
        #expect(Self.read("What am I reading?") == .reading)
        #expect(Self.read("My books") == .open && BookAsk.opens("Open my books, please"))
    }

    @Test func seasonsAndMonths() {
        func span(_ words: String, _ day: String) -> BookSpan? {
            MealDay.date(day, calendar: Self.calendar).flatMap { BookSpan.read(words, now: $0, calendar: Self.calendar) }
        }
        #expect(span("last summer", "2026-07-10")?.from == "2025-06-01")
        #expect(span("this summer", "2026-07-10")?.from == "2026-06-01")
        #expect(span("last winter", "2027-01-15")?.from == "2025-12-01")
        #expect(span("last winter", "2027-01-15")?.to == "2026-03-01")
        #expect(span("in june", "2027-01-15") == BookSpan(from: "2026-06-01", to: "2026-07-01", label: "in June"))
        #expect(span("last month", "2027-01-15")?.from == "2026-12-01")
        #expect(span("in 2025", "2027-01-15") == BookSpan.year(2025))
        #expect(span("in the news", "2027-01-15") == nil)
    }

    @Test func starsAsPeopleSayThem() {
        let said: [(String, Int?)] = [("four stars", 8), ("4.5 stars", 9), ("4\u{00BD} stars", 9), ("three and a half stars", 7), ("4/5", 8), ("five out of five", 10), ("half a star", 1),
                                      ("\u{2605}\u{2605}\u{2605}\u{2605}", 8), ("no stars", nil), ("loved it", nil)]
        for (words, halves) in said { #expect(BookStars.read(words) == halves, "\(words)") }
        #expect(BookStars.halves(4.25) == 9 && BookStars.halves(0) == nil && BookStars.halves(6) == nil)
    }

    // MARK: Answers

    @Test func answersUseTheirOwnWordsAndNothingWorkedOut() {
        let harbour = Self.shelf.books[0]
        #expect(BookAnswers.whatTheyThought(harbour, now: Self.now, calendar: Self.calendar)
            == "You finished The Quiet Harbour by Nora Fell on 12 July 2026, and gave it 4\u{00BD} stars. You said: \u{201C}Slow to start. The lighthouse made me cry.\u{201D}")
        let summer = BookSpan(from: "2026-06-01", to: "2026-09-01", label: "last summer")
        #expect(BookAnswers.span(summer, in: Self.shelf) == "2 books last summer: Salt and Thread by Nora Fell, 5 stars; The Quiet Harbour by Nora Fell, 4\u{00BD} stars.")
        #expect(BookAnswers.mentioning("the lighthouse", in: Self.shelf).contains("The Quiet Harbour"))
        #expect(BookAnswers.by("fell", in: Self.shelf).hasPrefix("By Nora Fell: "))
        // A goal is said only once they have typed one.
        let year = BookSpan.year(2026)
        #expect(!BookAnswers.span(year, in: Self.shelf).contains(" set for "))
        var withGoal = Self.shelf
        withGoal.goal = BookGoal(year: 2026, count: 12)
        #expect(BookAnswers.span(year, in: withGoal).hasSuffix("That's 3 of the 12 you set for 2026."))
    }

    @Test func whatToReadNextIsFromTheirList() {
        var shelf = Self.shelf
        #expect(BookAnswers.next(in: shelf) == "How about Nine Letters Home? It has waited longest.")
        shelf.log(Self.book("Harbour Lights", "Nora Fell", .wantToRead), on: Self.today)
        #expect(BookNext.picks(in: shelf).first?.why == "You gave Salt and Thread 5 stars")
        shelf.log(Book(title: "Tin Roofs", state: .wantToRead, lentBy: "Gran"), on: Self.today)
        #expect(BookNext.picks(in: shelf).map { $0.book.title } == ["Tin Roofs", "Harbour Lights", "Nine Letters Home"])
        #expect(BookAnswers.next(in: .empty).hasPrefix("Your want to read list is empty"))
    }

    // MARK: Keeping

    @Test func oneBookIsOneBookHoweverItIsSaid() throws {
        var shelf = MyBooks(isOn: true)
        shelf.log(Self.book("The Quiet Harbour", nil, .wantToRead), on: "2027-01-01")
        let made4 = shelf.log(Self.book("Quiet Harbour", "Nora Fell", .reading), on: "2027-01-05")
        let started = try #require(made4)
        shelf.log(Self.book("the quiet harbour", "Fell, Nora"), on: Self.today)
        #expect(shelf.books.count == 1 && started.before?.state == .wantToRead)
        let book = shelf.books[0]
        #expect(book.author == "Nora Fell" && book.startedOn == "2027-01-05" && book.finishedOn == Self.today)
        // Said again, it is the same reading. Months later it is another.
        shelf.log(Self.book("The Quiet Harbour"), on: "2027-01-18")
        #expect(shelf.books[0].finishes == [Self.today])
        shelf.log(Self.book("The Quiet Harbour"), on: "2027-09-01")
        #expect(shelf.books[0].finishes == [Self.today, "2027-09-01"])
        // The same title by someone else is another book.
        shelf.log(Self.book("The Quiet Harbour", "Imran Vale"), on: Self.today)
        #expect(shelf.books.count == 2)
    }

    @Test func undoPutsItBackAsItWas() throws {
        var shelf = Self.shelf
        let before = shelf
        let made5 = shelf.keep(words: "Better the second time.", halfStars: 10, for: shelf.books[0].id)
        let changed = try #require(made5)
        #expect(shelf.books[0].opinion == "Slow to start. The lighthouse made me cry.\n\nBetter the second time." && shelf.books[0].halfStars == 10)
        shelf.undo(changed)
        #expect(shelf == before)
        let made6 = shelf.log(Self.book("Tin Roofs"), on: Self.today)
        let new = try #require(made6)
        shelf.undo(new)
        #expect(shelf == before)
    }

    @Test func fromTheFormADayLeftOutIsLeftOut() {
        var shelf = MyBooks(isOn: true)
        shelf.log(Self.book("Tin Roofs"), on: nil)
        #expect(shelf.books[0].finishedOn == nil && shelf.books[0].state == .finished && shelf.read.count == 1)
        shelf.log(Self.book("Harbour Lights"), on: Self.today)
        #expect(shelf.books[1].finishedOn == Self.today)
    }

    @Test func nothingIsLoggedWithoutATitle() {
        var shelf = MyBooks(isOn: true)
        let nothing = shelf.log(Self.book("  "), on: Self.today)
        #expect(nothing == nil && shelf.books.isEmpty)
    }

    // MARK: Learning

    @Test func aHabitIsOfferedUnderTheLearningSwitch() {
        #expect(LearningSettings.standard.mode(for: .books) == .askMe && LearningSource.books.modes == [.off, .askMe])
        let offer = BookHabits.offer(in: Self.shelf, likes: [], learning: .askMe)
        #expect(offer?.like == "Books by Nora Fell")
        #expect(BookHabits.offer(in: Self.shelf, likes: [], learning: .off) == nil)
        #expect(BookHabits.offer(in: Self.shelf, likes: [ProfileTag(text: "books by nora fell")], learning: .askMe) == nil)
        var passed = Self.shelf
        passed.passOver("Nora Fell")
        #expect(BookHabits.offer(in: passed, likes: [], learning: .askMe) == nil)
    }

    // MARK: The vault

    static func filled() -> Vault {
        var vault = Vault.fresh
        let ella = FamilyProfile(name: "Ella"), sam = FamilyProfile(name: "Sam")
        vault.profiles.people = [ella, sam]
        vault.profiles.owner = ella.id
        vault.startBooks()
        vault.books.log(Book(title: "CANARY-title", author: "CANARY-author", state: .finished, halfStars: 9, opinion: "CANARY-opinion",
                             quotes: [BookQuote(text: "CANARY-quote")]), on: today)
        return vault
    }

    @Test func anOlderVaultOpensAndANewOneComesBackWhole() throws {
        let vault = Self.filled()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        let whole = try opened()
        #expect(whole.books == vault.books)
        #expect(Vault.fresh.books == .empty && !Vault.fresh.booksOpen)
        json["books"] = nil
        let older = try opened()
        #expect(older.books == .empty)
        json["books"] = "later"
        let odd = try opened()
        #expect(odd.books == .empty)
        // A detail from a newer version is left out, and the book is kept. Privacy that can't be read is read as on.
        json["books"] = ["isOn": true, "keepsOnlyMe": "sometimes", "books": [["id": UUID().uuidString, "title": "Tin Roofs", "state": "finished", "format": "hologram"]]] as [String: Any]
        let newer = try opened()
        #expect(newer.books.books.map(\.title) == ["Tin Roofs"] && newer.books.books[0].format == nil && newer.books.keepsOnlyMe)
    }

    @Test func oneThatCannotBeReadIsNoticed() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.filled())) as? [String: Any])
        json["books"] = ["isOn": true, "books": [["title": "No state"]]] as [String: Any]
        let read = try VaultCrypto.read(plain: JSONSerialization.data(withJSONObject: json))
        #expect(read.lost == ["books"] && VaultLoss.sections["books"] == "My books")
    }

    /// Hers wherever she is: in her encrypted copy and on her own devices, and out of sight on anyone else's.
    @Test func theyFollowHerAndNobodyElse() throws {
        let vault = Self.filled()
        let ella = try #require(vault.profiles.owner)
        let copy = vault.forAnotherDevice()
        #expect(copy.books == vault.books)
        var hers = Vault.fresh.restoring(copy)
        hers.chooseOwner(ella)
        #expect(hers.booksOpen)
        var his = Vault.fresh.restoring(copy)
        let sam = try #require(his.profiles.people.first { $0.name == "Sam" })
        his.chooseOwner(sam.id)
        #expect(!his.booksOpen && !his.booksAreYours && his.booksAreFrom == "Ella")
        #expect(BrainKind.allCases.allSatisfy { !his.booksMayGo(to: $0) })
        // Between her own devices, by the code that is there and off in this build.
        let sent = try vault.ownDeviceRecords()
        var tablet = vault
        tablet.books = .empty
        try tablet.applyOwnDeviceRecords([.books: try #require(sent[.books])])
        #expect(tablet.books == vault.books)
    }

    @Test func aFormHalfFilledIsKeptAcrossALock() throws {
        let form = KeptForm.book(KeptBook(bookID: nil, book: Self.book("Tin Roofs", nil, .finished, on: Self.today, "Half an opinion")))
        let place = KeptPlace(savedAt: Self.now, form: form)
        let back = try JSONDecoder().decode(KeptPlace.self, from: JSONEncoder().encode(place))
        #expect(back.form == form && back.listing == "A new book, \u{201C}Tin Roofs\u{201D}")
    }

    // MARK: Where it never goes

    @Test func nothingAboutBooksLeavesByDefault() throws {
        var vault = Self.filled()
        vault.briefing = BriefingSettings(level: .details)
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains("CANARY") && NeverOutside.Kind.allCases.contains(.books))
        // No brain, at the start.
        for kind in BrainKind.allCases { #expect(!vault.booksMayGo(to: kind), "\(kind)") }
        #expect(!vault.policy.allows(.read, on: .myBooks) && !vault.policy.allows(.read, on: .bookDetails))
        // No tool adds, reads or changes one, for a brain or a Mac app.
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .myBooks && $0.connector != .bookDetails })
        // What a brain is shown of the family, at its fullest.
        let brief = ProfileBrief.items(vault.profiles, level: .full, now: Self.now, calendar: Self.calendar)
        #expect(brief.allSatisfy { !"\($0)".contains("CANARY") })
    }

    /// With the source on, Apple's own model here may see them. A cloud brain needs the level raised and Only me taken off.
    @Test func aBrainSeesOnlyWhatWasAllowed() {
        var vault = Self.filled()
        func shown(_ kind: BrainKind) -> [ContextItem] {
            let items = BookBrief.items(vault.books, for: "Which of my books are sad?", onDevice: kind == .onDevice, now: Self.now, calendar: Self.calendar)
            return ContextGate.filter(items, policy: vault.policy, brain: kind)
        }
        vault.policy.set(Grant(access: .read), for: .myBooks)
        #expect(vault.booksMayGo(to: .onDevice) && shown(.onDevice).count == 1)
        #expect(!vault.booksMayGo(to: .claude) && shown(.claude).isEmpty)
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .myBooks)
        #expect(vault.policy.grant(for: .myBooks).access == .read, "No brain can write to it")
        #expect(!vault.booksMayGo(to: .claude) && shown(.claude).isEmpty, "Only me never leaves the device")
        vault.books.keepsOnlyMe = false
        #expect(vault.booksMayGo(to: .claude) && shown(.claude).first?.detail?.contains("CANARY-opinion") == true)
        for kind in [BrainKind.privateCloud, .ollama] { #expect(!vault.booksMayGo(to: kind) && shown(kind).isEmpty, "\(kind)") }
        vault.policy.set(Grant(access: .read, cloudVisibility: .summary), for: .myBooks)
        #expect(shown(.claude).first?.title == "CANARY-title by CANARY-author" && shown(.claude).first?.detail == nil)
        #expect(ConnectorManifest.manifest(for: .myBooks).label(for: CloudVisibility.summary) == "Titles and authors")
    }

    @Test func onlyAQuestionAboutTheirBooksShowsThem() {
        for text in ["Which of my books had a lighthouse in it?", "Which authors have I read most?", "Is there a book I liked with maps in?"] { #expect(BookBrief.isAbout(text), "\(text)") }
        for text in ["What's on today?", "Book a table for two", "What books should Percy have for school?", "Add my books to the shopping list", "Remind me to return my books"] {
            #expect(!BookBrief.isAbout(text), "\(text)")
        }
    }

    /// No Board, widget, notification, Siri intent, Mac connector or home code so much as names them.
    @Test func nothingThatCouldShowThemNamesThem() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "ShareExtension", "Shared/Briefing", "Shared/Intents", "Shared/Brain", "Sources/InglenookCore/Connector",
                                                            "Sources/InglenookCore/HomeLink", "Sources/InglenookCore/Brain", "Sources/InglenookCore/WebSearch",
                                                            "Sources/InglenookCore/Skills", "Sources/InglenookCore/Family"])
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") || $0.path.contains("ChildFrame") || $0.path.contains("HomeLink") }
        files += try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).filter { file in
            ["Scheduler", "Nudges", "DockedBoard", "HomeLink", "HomeControl", "WebSearch"].contains { file.path.contains($0) }
        }
        #expect(files.count > 40)
        for file in files {
            for word in ["MyBooks", "vault.books", "BookBrief", "BookAnswers", "BookAsk", "BooksView"] { #expect(!file.source.contains(word), "\(file.path) names \(word)") }
        }
    }

    /// What is said is read here before a brain, or a web search, could be asked, and the turn goes no further.
    @Test func aTurnAboutBooksStaysHere() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: app))
        let kept = try #require(say.range(of: "answerBooks(asked")), asked = try #require(say.range(of: "try await ask(asked")), web = try #require(say.range(of: "answerFromWeb(asked"))
        #expect(kept.lowerBound < asked.lowerBound && kept.lowerBound < web.lowerBound)
        #expect(app.contains("if !result.staysHere { conversation.record(question: asked"))
        #expect(app.contains("let showsBooks = aboutBooks && vault.booksMayGo(to: kind)"))
        #expect(app.contains("let history = aboutBooks ? [] : isEveryday ? everydayHistory("))
        #expect(app.contains("let mayBeEveryday = feature == .ask && (brain == nil || brain?.kind == .claude) && !aboutHealth && !aboutBooks"))
        let books = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Books.swift")
        #expect(books.contains("if handedOver { return finish(BookAnswers.handedOver(book), .maybe(book)) }"), "A Shortcut's words wait for a tap (rule 4)")
        for word in ["GuardedHTTP", "OnDeviceBrain", "UNUserNotification", "remember(id"] { #expect(!books.contains(word), "\(word)") }
        // Nothing is shared but from a tap on the share sheet, and no cover is fetched.
        let views = try OutsideClearingSourceTests.source("Shared/Views/BooksViews.swift")
        for word in ["GuardedHTTP", "ItemPicture", "PictureLookUp"] { #expect(!views.contains(word), "\(word)") }
    }

    @Test func whatIsShownToSomeoneIsTitlesAndNothingElse() {
        var secret = Self.book("Tin Roofs")
        secret.onlyMe = true
        #expect(BookText.share([Self.shelf.books[0], secret], called: "Books I've read") == "Books I've read\n- The Quiet Harbour by Nora Fell")
        #expect(BookText.share(Self.shelf.books[0], withWords: false) == "The Quiet Harbour by Nora Fell")
        #expect(BookText.share(Self.shelf.books[0], withWords: true).contains("The lighthouse made me cry."))
    }

    // MARK: Looking details up

    @Test func aLookUpIsSentOnlyTheBook() throws {
        var book = Self.shelf.books[0]
        book.lentBy = "Gran"
        let byTitle = try #require(BookLookUp.request(for: book)?.url)
        let items = URLComponents(url: byTitle, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(byTitle.scheme == "https" && byTitle.host == "openlibrary.org" && byTitle.path == "/search.json")
        #expect(items.map(\.name) == ["title", "author", "fields", "limit"])
        for word in ["lighthouse", "Gran", "2026", "finished"] { #expect(!byTitle.absoluteString.contains(word), "\(word)") }
        // With an ISBN, that alone.
        book.isbn = "9780000000002"
        let byNumber = try #require(BookLookUp.request(for: book)?.url)
        #expect(byNumber.absoluteString.contains("9780000000002") && !byNumber.absoluteString.contains("Harbour"))
        #expect(BookLookUp.request(for: Book(title: "")) == nil)
        let manifest = ConnectorManifest.manifest(for: .bookDetails)
        #expect(manifest.hosts == ["openlibrary.org"] && manifest.ownKeyMaxCloudVisibility == CloudVisibility.none)
    }

    @Test func whatComesBackFillsOnlyTheGaps() throws {
        let reply = #"{"docs":[{"title":"The Quiet Harbour","author_name":["Nora Fell"],"first_publish_year":2019,"number_of_pages_median":312,"series_name":["Harbour"],"series_position":["1"]},{"author_name":["Nobody"]},{"title":"The Quiet Harbour","first_publish_year":3,"number_of_pages_median":-4}]}"#
        let found = try BookLookUp.found(in: Data(reply.utf8))
        #expect(found.count == 2 && found[0].line == "Nora Fell, 2019, 312 pages, Harbour, book 1")
        #expect(found[1].year == nil && found[1].pages == nil)
        var mine = Self.book("My title for it", "N. Fell", stars: 7, "Mine")
        mine.take(found[0])
        #expect(mine.title == "My title for it" && mine.author == "N. Fell" && mine.year == 2019 && mine.opinion == "Mine" && mine.halfStars == 7)
        #expect(throws: BookLookUp.Problem.unreadable) { try BookLookUp.found(in: Data("<html>".utf8)) }
        let none = try BookLookUp.found(in: Data(#"{"docs":[]}"#.utf8))
        #expect(none.isEmpty)
    }

    @Test func numbersOnTheBack() {
        #expect(BookISBN.clean("978-0-00-000000-2") == "9780000000002")
        #expect(BookISBN.clean("=\"9780000000002\"") == "9780000000002")
        #expect(BookISBN.clean("0000000000") == "9780000000002")
        #expect(BookISBN.clean("9780000000003") == nil && BookISBN.clean("5012345678900") == nil && BookISBN.clean("") == nil)
    }

    // MARK: Bringing them in

    static let goodreads = #"""
        Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies
        1,"The Quiet Harbour (Harbour, #1)",Nora Fell,"Fell, Nora",,"=""0000000000""","=""9780000000002""",4,3.90,Invented Press,Paperback,312,2020,2019,2026/07/12,2026/07/01,,,read,"Slow to start.<br/>Then, <i>wonderful</i> &amp; sad.",,,1,0
        2,Tin Roofs,Imran Vale,"Vale, Imran",,"=""""","=""""",0,3.10,,Kindle Edition,,,,,2026/12/01,to-read,,to-read,,,,0,0
        3,Low Water,Jo Reed,"Reed, Jo",,,,0,3.10,,Audiobook,,,,,2026/12/01,,,currently-reading,,,,1,0
        """#

    @Test func goodreadsOwnExportIsRead() throws {
        let found = try BookFiles.read(csv: Self.goodreads, shelf: Self.shelf)
        #expect(found.from == .goodreads && !found.asksState && found.rows.count == 3)
        let harbour = found.rows[0].book
        #expect(harbour.title == "The Quiet Harbour" && harbour.series == "Harbour, book 1" && harbour.halfStars == 8 && harbour.finishedOn == "2026-07-12")
        #expect(harbour.opinion == "Slow to start.\nThen, wonderful & sad." && harbour.isbn == "9780000000002" && harbour.year == 2019 && harbour.pages == 312)
        #expect(found.rows[1].book.state == .wantToRead && found.rows[1].book.halfStars == nil && found.rows[1].book.format == .kindle)
        #expect(found.rows[2].book.state == .reading && found.rows[2].book.format == .audio)
        // Low Water is here with a longer title, and the harbour is here already.
        #expect(found.rows.map(\.isHere) == [true, false, true] && found.line == "3 books. 1 is new, and 2 are here already.")
    }

    @Test func storyGraphsExportIsRead() throws {
        let text = """
            Title,Authors,Contributors,ISBN/UID,Format,Read Status,Date Added,Last Date Read,Dates Read,Read Count,Moods,Star Rating,Review,Tags,Owned?
            Salt and Thread,"Nora Fell, Jo Reed",,9780000000002,digital,read,2025/01/01,2026/08/30,"2025/02/01-2025/02/09, 2026/08/12-2026/08/30",2,sad,4.25,<div>My favourite.</div>,,No
            Tin Roofs,Imran Vale,,,paperback,did-not-finish,2025/01/01,,,0,,,,,No
            """
        let found = try BookFiles.read(csv: text, shelf: .empty)
        let thread = found.rows[0].book
        #expect(found.from == .storyGraph && thread.author == "Nora Fell and Jo Reed" && thread.halfStars == 9 && thread.opinion == "My favourite.")
        #expect(thread.finishes == ["2025-02-09", "2026-08-30"] && thread.startedOn == "2026-08-12" && thread.format == .kindle)
        #expect(found.rows[1].book.state == .gaveUp)
    }

    @Test func bringingInJoinsWhatIsHereAndChangesNoWordOfIt() throws {
        var shelf = Self.shelf
        let found = try BookFiles.read(csv: Self.goodreads, shelf: shelf)
        let result = shelf.bringIn(found.chosen)
        #expect(result.added == 1 && result.joined == 2 && shelf.books.count == Self.shelf.books.count + 1)
        let harbour = shelf.books[0]
        #expect(harbour.halfStars == 9 && harbour.opinion?.hasPrefix("Slow to start. The lighthouse made me cry.") == true && harbour.pages == 312)
        #expect(harbour.finishes == ["2026-07-12"])
        // Again, it changes nothing more.
        let once = shelf
        shelf.bringIn(found.chosen)
        #expect(shelf == once)
    }

    @Test func aListAndAShelf() throws {
        let list = try BookFiles.read(list: "Want to read:\n1. Tin Roofs by Imran Vale\n- Harbour Lights \u{2013} Nora Fell\nRead\nTin Roofs\nThe Salt Road 4/5\n", shelf: .empty)
        #expect(list.asksState && list.rows.map { $0.book.title } == ["Tin Roofs", "Harbour Lights", "The Salt Road"] && list.joined == 1)
        #expect(list.rows[1].book.author == "Nora Fell" && list.rows[1].book.state == .wantToRead && list.rows[2].book.halfStars == 8)
        var shelf = try BookFiles.read(shelfPhoto: "THE QUIET HARBOUR\nNORA FELL\nPenguin\n9780000000002\nTin Roofs", shelf: Self.shelf)
        #expect(shelf.rows.map { $0.book.title } == ["The Quiet Harbour", "Nora Fell", "Tin Roofs"] && shelf.rows[0].isHere)
        shelf.isAuthorOfOneAbove(shelf.rows[1].id)
        #expect(shelf.rows.count == 2 && shelf.rows[0].book.author == "Nora Fell")
        #expect(throws: BookFiles.Problem.noBooks) { try BookFiles.read(list: " \n ", shelf: .empty) }
        #expect(throws: BookFiles.Problem.noTitles) { try BookFiles.read(csv: "Date,Amount\n1,2", shelf: .empty) }
    }

    @Test func whatGoesOutComesBackTheSame() throws {
        var shelf = MyBooks(isOn: true)
        shelf.bringIn([
            Book(title: "=Sums, and \"Other\" Stories", author: "Jo Reed", state: .finished, startedOn: "2026-01-02", finishedOn: "2026-02-03", earlier: ["2024-05-06"], halfStars: 7,
                 opinion: "Two lines,\nand a \"quote\".", format: .audio, lentBy: "Gran", recommendedBy: "Robin", quotes: [BookQuote(text: "One."), BookQuote(text: "Two.")],
                 isbn: "9780000000002", year: 2001, pages: 90, series: "Sums, book 2", addedAt: Self.now)
        ])
        let back = try BookFiles.read(csv: BookFiles.csv(shelf), shelf: .empty)
        var read = back.rows[0].book, sent = shelf.books[0]
        #expect(back.from == .table && read.quotes.map(\.text) == ["One.", "Two."])
        // The number each has here, and the time of day it was added, are the only things that differ.
        read.id = sent.id
        read.quotes = sent.quotes
        read.addedAt = sent.addedAt
        sent.onlyMe = nil
        #expect(read == sent)
        let words = BookFiles.words(shelf, now: Self.now, calendar: Self.calendar)
        #expect(words.contains("Finished 3 February 2026, 3\u{00BD} stars") && words.contains("Two lines,\nand a \"quote\"."))
    }
}
