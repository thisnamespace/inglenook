import Foundation
import Testing
@testable import InglenookCore

/// The family's photos by way of the home: what may be shown, what is asked and never asked, what an album is called, what is
/// kept, and that none of it reaches a brain off the device. Every person and place is invented.
@Suite("Home photos")
struct HomePhotoTests {
    static let now = HomeLinkTests.now, calendar = HomeLinkTests.calendar
    static let picture = HomePicture(Data([0xFF, 0xD8, 0xFF, 1, 2, 3]))!

    static func photo(_ id: String, type: String? = "photo", shared: Bool = true, place: String? = nil, people: [HomePerson] = []) -> HomeItem {
        HomeItem(id: id, title: "", picture: picture, day: "2026-08-14", place: place, people: people, type: type, shared: shared)
    }

    static let ella = HomePerson(id: "u-ella", name: "Ella"), gran = HomePerson(id: "u-gran", name: "Gran"), somebody = HomePerson(id: "u-7", name: "")

    static func who(_ unknown: Int, child: Bool, people: [HomePerson] = [ella, somebody], place: String? = nil) -> HomeQuestion {
        HomeQuestion(about: .who, photo: photo("a", place: place, people: people), unknown: unknown, mayBeAChild: child)
    }

    // MARK: What may be shown

    @Test func onlySharedPhotosAreShown() {
        let items = [Self.photo("a"), Self.photo("b", shared: false), Self.photo("c", type: "screenshot"), Self.photo("d", type: "document"), Self.photo("e", type: "hidden"),
                     Self.photo("f", type: "locked"), Self.photo("g", type: nil), Self.photo("h", type: "album"), Self.photo("i", type: "video")]
        for kind in HomePhotoAbility.allCases {
            let shown = HomePhotos.fit(HomeAnswer(shapes: [.list(nil, items)]), for: kind, resting: [])
            #expect(shown.shapes.flatMap(\.items).map(\.id) == ["a", "h"], "\(kind)")
        }
        // Left out by the home, a photo isn't taken as shared.
        let read = try? JSONDecoder().decode(HomeItem.self, from: Data(#"{"id":"a","title":"A","type":"photo"}"#.utf8))
        #expect(read.map(HomePhotos.mayShow) == false)
    }

    @Test func thePretendHomesPrivatePhotosNeverShow() throws {
        var (phone, home) = try HomeAbilityTests.linked()
        let list = try HomeAbilityTests.list(&phone, &home)
        let search = try #require(list.ability(HomePhotoAbility.search.rawValue))
        var ids: [String] = [], from: Int?
        repeat {
            let answer = try HomeAbilityTests.run(try HomeDo.make(search, [:], from: from).plain(), &phone, &home)
            ids += HomePhotos.fit(answer, for: .search, resting: []).shapes.flatMap(\.items).map(\.id)
            from = answer.next
        } while from != nil
        #expect(ids == ["h1", "h2", "h3", "h4", "h5", "h6"], "Neither the receipt nor the hidden one")
    }

    @Test func somebodyAtRestIsBroughtUpOnlyWhenLookedFor() {
        let answer = HomeAnswer(shapes: [.list(nil, [Self.photo("a", people: [Self.gran]), Self.photo("b", people: [Self.ella])])])
        for kind in HomePhotoAbility.allCases {
            let shown = HomePhotos.fit(answer, for: kind, resting: ["u-gran"]).shapes.flatMap(\.items).map(\.id)
            #expect(shown == (kind == .search || kind == .picture ? ["a", "b"] : ["b"]), "\(kind)")
        }
        var book = HomeAbilityBook()
        book.rest(["u-gran"])
        #expect(book.resting == ["u-gran"])
        book.endRest(["u-gran"])
        #expect(book.resting.isEmpty)
    }

    // MARK: "Remember this?"

    @Test func theAppPutsTheQuestionAndNotTheHome() {
        #expect(HomePhotoWords.ask(Self.who(1, child: false)) == "Who's this with Ella?")
        #expect(HomePhotoWords.ask(Self.who(1, child: false, people: [Self.somebody])) == "Who's this?")
        #expect(HomePhotoWords.ask(Self.who(3, child: false, people: [Self.ella, Self.gran])) == "Who else is here with Ella and Gran?")
        #expect(HomePhotoWords.ask(HomeQuestion(about: .place, photo: Self.photo("a"))) == "Where was this?")
        #expect(HomePhotoWords.ask(HomeQuestion(about: .what, photo: Self.photo("a", people: [Self.ella]))) == "What was Ella doing here?")
        #expect(HomePhotoWords.ask(HomeQuestion(about: .what, photo: Self.photo("a", people: [Self.ella, Self.gran]))) == "What were Ella and Gran doing here?")
    }

    /// When it could be somebody else's child, who it is is never asked.
    @Test func theNameOfAChildOutsideTheFamilyIsNeverAsked() throws {
        let asked = HomePhotos.questions(in: HomeAnswer(shapes: [.question(Self.who(1, child: true)), .question(HomeQuestion(about: .who, photo: Self.photo("b", place: "The park"), unknown: 2))]))
        #expect(asked.map(\.about) == [.place, .what])
        for question in asked { #expect(!HomePhotoWords.ask(question).lowercased().contains("who")) }
        // Left out by the home, it is taken as yes.
        let text = #"{"show":[{"is":"question","about":"who","photo":{"id":"a","type":"photo","shared":true,"picture":"\#(HomeLinkSeal.text(Self.picture.data))"},"unknown":1}]}"#
        let answer = try HomeLinkAnswer.read(HomeAnswer.self, from: Data(text.utf8))
        guard case .question(let question)? = answer.shapes.first else {
            Issue.record("The question wasn't read.")
            return
        }
        #expect(question.mayBeAChild && HomePhotos.questions(in: answer).map(\.about) == [.place])
        // Nobody to ask about, and nothing to look at.
        #expect(HomePhotos.mayAsk(Self.who(0, child: false))?.about == .place)
        var blank = Self.who(1, child: false)
        blank.photo.picture = nil
        #expect(HomePhotos.mayAsk(blank) == nil)
        let many = (0..<20).map { HomeShape.question(HomeQuestion(about: .place, photo: Self.photo("p\($0)"))) }
        #expect(HomePhotos.questions(in: HomeAnswer(shapes: many)).count == HomePhotos.atATime)
    }

    @Test func whatSomebodySaysBackIsUnderstood() {
        for words in ["skip", "Don't know", "I don\u{2019}t remember", "I'm not sure", "Skip this one", "pass"] { #expect(HomePhotoWords.read(words) == .skip, "\(words)") }
        #expect(HomePhotoWords.read("don't ask about this one") == .dontAsk && HomePhotoWords.read("  ") == .nothing)
        for words in ["He died last year", "That's Grandad, he passed away in March", "She's no longer with us", "Please don't show him", "don't bring her up"] {
            #expect(HomePhotoWords.read(words) == .rest, "\(words)")
        }
        // Anything else goes with the photo just as it was said.
        #expect(HomePhotoWords.read("Auntie Jo, at the 2nd lighthouse!") == .words("Auntie Jo, at the 2nd lighthouse!"))
        #expect(HomePhotoWords.whoRests(Self.who(1, child: false), reply: "He died last year") == ["u-7"])
        #expect(HomePhotoWords.whoRests(Self.who(1, child: false, people: [Self.ella, Self.gran, Self.somebody]), reply: "Gran died") == ["u-gran"])
        #expect(!HomePhotoWords.resting.contains("?") && !HomePhotoWords.resting.lowercased().contains("sorry for your loss"))
    }

    @Test func wordsAboutAPhotoGoToTheHomeAndCanBeTakenBack() throws {
        var (phone, home) = try HomeAbilityTests.linked()
        let list = try HomeAbilityTests.list(&phone, &home)
        let describe = try #require(list.ability(HomePhotoAbility.describe.rawValue)), ask = try #require(list.ability(HomePhotoAbility.ask.rawValue))
        #expect(HomeAbilityRules.alwaysWaits(describe))
        // What somebody says about a photo may be about a door.
        let wanted = try HomeDo.make(describe, ["photo": "h1", "words": "Jo, opening the garage door"])
        _ = try HomeAbilityTests.run(try wanted.plain(once: "w1"), &phone, &home)
        #expect(home.abilities.words == ["h1": "Jo, opening the garage door"])
        _ = try HomeAbilityTests.run(try HomeDo.undo(describe, change: "w1", once: "w2"), &phone, &home)
        #expect(home.abilities.words.isEmpty)

        let rest = try #require(list.ability(HomePhotoAbility.rest.rawValue))
        _ = try HomeAbilityTests.run(try HomeDo.make(rest, ["person": "u-ella"]).plain(once: "w3"), &phone, &home)
        let left = try HomeAbilityTests.run(try HomeDo.make(ask, [:]).plain(), &phone, &home)
        #expect(left.shapes.flatMap(\.items).allSatisfy { item in !item.people.contains { $0.id == "u-ella" } })
    }

    // MARK: What is kept

    @Test func aFactWorthHavingIsOfferedAndNothingElse() {
        let profiles = ProfileBook(people: [HomeAbilityTests.sam, HomeAbilityTests.ella], owner: HomeAbilityTests.sam.id)
        var book = HomeAbilityBook()
        func fact(_ question: HomeQuestion, _ reply: String) -> String? { HomePhotoWords.fact(from: question, reply: reply, book: book, profiles: profiles, now: Self.now)?.text }
        let grownUp = Self.who(1, child: false), place = HomeQuestion(about: .place, photo: Self.photo("a"))
        #expect(fact(grownUp, "That's Auntie Jo") == "Ella knows Auntie Jo")
        #expect(fact(place, "It was at Sandy Bay.") == "The family has been to Sandy Bay")
        // A child, somebody already in the family, a long story, a private word, two at once, and what was going on.
        for reply in ["Her friend from nursery", "Tom, he's 5 years old", "Sam", "The man who sold us the boat that sank", "Doctor from the cancer clinic"] { #expect(fact(grownUp, reply) == nil, "\(reply)") }
        #expect(fact(Self.who(1, child: true), "Jo") == nil && fact(Self.who(2, child: false), "Jo") == nil && fact(HomeQuestion(about: .what, photo: Self.photo("a")), "Paddling") == nil)
        #expect(fact(place, "St Mary's church") == nil)
        book.setLearning(.off, .photos)
        #expect(fact(grownUp, "That's Auntie Jo") == nil)
    }

    /// Nothing in what is kept could be a picture, a photo's id or a place in time.
    @Test func noPictureIsEverKept() throws {
        var book = HomeAbilityBook()
        book.keep(HomeFact(text: "Ella knows Auntie Jo", sort: .photos, at: Self.now))
        book.rest(["u-7"])
        let fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(book)) as? [String: Any])
        #expect(Set(fields.keys) == ["yeses", "people", "learning", "facts", "passed", "asked", "routines", "resting", "logos"])
        // Pictures have no way to be written down: nothing here encodes one.
        let held: [Any] = [Self.picture, Self.photo("a"), HomeAnswer(), Self.who(1, child: false)]
        for one in held { #expect(!(one is any Encodable)) }
        for name in ["AppModel+HomePhotos.swift", "HomePhotosViews.swift", "AppModel+HomeAbilities.swift"] {
            let source = try #require(try RepositoryRulesTests.swiftFiles(in: ["Shared"]).first { $0.path.hasSuffix("/" + name) }).source
            for word in [".write(to:", "FileManager", "UNUserNotificationCenter", "UserDefaults", "PHAsset", "ContextItem", "WidgetCenter"] { #expect(!source.contains(word), "\(name) mentions \(word)") }
        }
    }

    // MARK: Albums

    @Test func anAlbumIsNamedFromWhatThePhoneKnows() {
        func group(_ day: String?, _ until: String? = nil, _ place: String? = "Sandy Bay") -> HomeItem { HomeItem(id: "g", title: "", day: day, until: until, place: place, type: "album", shared: true) }
        var clues = HomeAlbumClues()
        #expect(clues.name(for: group("2026-08-14", "2026-08-16"), calendar: Self.calendar) == "Sandy Bay, 14 to 16 August 2026")
        #expect(clues.name(for: group("2026-08-30", "2026-09-02"), calendar: Self.calendar) == "Sandy Bay, 30 August to 2 September 2026")
        #expect(clues.name(for: group("2026-12-31", "2027-01-01", nil), calendar: Self.calendar) == "31 December 2026 to 1 January 2027")
        clues.visits = [.init(from: "2026-08-10", until: "2026-08-20", words: "Gran's visit")]
        #expect(clues.name(for: group("2026-08-14"), calendar: Self.calendar) == "Gran's visit, 14 August 2026")
        clues.birthdays = [.init(from: "2026-08-14", words: "Ella's birthday")]
        #expect(clues.name(for: group("2026-08-14"), calendar: Self.calendar) == "Ella's birthday, 14 August 2026")
        clues.outings = [.init(from: "2026-08-14", words: "Harbour Farm")]
        #expect(clues.name(for: group("2026-08-14"), calendar: Self.calendar) == "Harbour Farm, 14 August 2026")
        #expect(clues.name(for: group("2026-08-21"), calendar: Self.calendar) == "Sandy Bay, 21 August 2026")
        #expect(clues.name(for: group(nil), calendar: Self.calendar) == "Sandy Bay")
    }

    @Test func aDayOutMarkedOnlyMeNamesNothing() {
        var vault = Vault.fresh
        let outing = Outing(place: OutingPlace(name: "Harbour Farm", kind: .castle), day: "2026-08-14", who: [])
        vault.outings.set(outing)
        #expect(HomeAlbumClues.make(vault).outings.map(\.words) == ["Harbour Farm"])
        vault.onlyMe.set(OnlyMeMark(kind: .outing, itemID: outing.id.uuidString))
        #expect(HomeAlbumClues.make(vault).outings.isEmpty)
    }

    @Test func aSharedPhotoCarriesNoPicture() {
        let shared = HomePhotos.shared(Self.photo("a", place: "Sandy Bay", people: [Self.ella, Self.somebody]))
        #expect(shared == SharedPhoto(id: "a", day: "2026-08-14", place: "Sandy Bay", people: ["Ella"]))
        #expect(HomePhotos.title(Self.photo("a", place: "Sandy Bay", people: [Self.ella, Self.gran]), calendar: Self.calendar) == "Photo of Ella and Gran, 14 August 2026, Sandy Bay")
    }
}
