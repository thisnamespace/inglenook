import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// A friend, a story and pictures, all invented. Nothing here reaches a network.
@Suite("Painted pictures for stories")
struct StoryPaintingTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000), percy = UUID(), portrait = UUID()

    private func vault(painted: Bool = true, visitors: [String] = [], pages: [String]? = nil) throws -> Vault {
        var vault = Vault.fresh
        var child = FamilyProfile(name: "Percy", stage: .child)
        child.id = percy
        vault.profiles.people = [child, FamilyProfile(name: "Ella")]
        var juno = StoryFriend(now: now)
        juno.say("Juno", to: .name)
        juno.say("a hedgehog who drives a bus", to: .kind)
        juno.say("a hat Ella gave her", to: .wears)
        juno.say("the dark", to: .scared)
        juno.neverChanges = ["one red welly, left foot"]
        juno.madeBy = percy
        juno.isSettled = true
        if painted { juno.painted = portrait }
        try vault.storyFriends.add(juno)
        var wish = StoryWish()
        wish.madeBy = percy
        wish.friends = [juno.id]
        wish.visitors = visitors
        let draft = HomeStoryDraft(title: "The Bus", pages: pages ?? ["Juno parked the bus. The wind blew.", "It coughed.", "Juno pushed.", "Juno was home and safe and happy."])
        let id = try vault.storyFriends.keep(draft, wish: wish, brain: "Claude", now: now)
        vault.storyFriends.stories[0].state = .ready
        #expect(vault.storyFriends.story(id) != nil)
        return vault
    }

    private func ask(_ vault: Vault, page: Int = 0) throws -> StoryPaintAsk { try vault.paintAsk(.page(vault.storyFriends.stories[0].id, page)) }
    private func friendAsk(_ vault: Vault) throws -> StoryPaintAsk { try vault.paintAsk(.friend(vault.storyFriends.friends[0].id)) }

    private func picture() throws -> CleanPicture { FoodPhotoTests.clean() }
    private func findings(_ picture: CleanPicture, _ change: (inout FoodPhotoFindings) -> Void = { _ in }) -> FoodPhotoFindings {
        var found = FoodPhotoFindings(picture: picture.id, labels: [:], faces: 0, people: 0, document: 0, codes: [], text: [])
        change(&found)
        return found
    }

    // MARK: Off

    @Test func aBuildWithoutItOpensNothing() throws {
        var vault = try vault()
        vault.policy.set(Grant(access: .read), for: .storyPictures)
        vault.setBrainKey("key", for: .gemini)
        #expect(!vault.storyPicturesOn(offered: false) && vault.storyPicturesGuard(offered: false).allowedHosts.isEmpty)
        // Switched on, it opens the company to nothing else.
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        #expect(vault.storyPicturesGuard(offered: true).allowedHosts == [StoryPainting.company.host])
        #expect(ConnectorManifest.manifest(for: .storyPictures).maxCloudVisibility == .none)
    }

    @Test func itNeedsItsSwitchAndThePersonsOwnKey() throws {
        var vault = try vault()
        #expect(!Vault.fresh.policy.allows(.read, on: .storyPictures) && !vault.storyPicturesOn(offered: true))
        vault.policy.set(Grant(access: .read), for: .storyPictures)
        #expect(!vault.storyPicturesOn(offered: true))
        #expect(throws: StoryPaintProblem.noKey) { try friendAsk(vault).paintRequest(words: "a", pictures: [], apiKey: " ") }
    }

    // MARK: What goes

    @Test func noNameGoesAndOnlyWhatTheyLookLike() throws {
        let vault = try vault(), asks = [try friendAsk(vault), try ask(vault)]
        for ask in asks {
            for name in ["Juno", "Percy", "Ella"] { #expect(!ask.words.contains(name)) }
            #expect(ask.words.contains("one red welly") && ask.words.contains("Friend A"))
            #expect(!ask.words.contains("dark"))
            #expect(ask.linesKeptBack == 1)
            let body = String(decoding: try #require(try ask.paintRequest(words: ask.words, pictures: [], apiKey: "key").httpBody), as: UTF8.self)
            #expect(body.contains("\"store\":false") && body.contains("No writing") && !body.contains("Percy"))
        }
        #expect(asks[1].words.contains("The wind blew"))
    }

    @Test func aCoverIsPaintedAsAPageIs() throws {
        var vault = try vault()
        let cover = try ask(vault, page: HomeStory.cover), id = vault.storyFriends.stories[0].id
        #expect(cover.words.contains("This is the cover") && cover.words.contains("The wind blew") && cover.paintSystem.contains("the front cover") && cover.paintSystem.contains("No writing"))
        #expect(vault.storyFriends.stories[0].unpainted == [-1, 0, 1, 2, 3])
        let picture = UUID()
        #expect(try vault.storyFriends.keepPainting(picture, of: .page(id, HomeStory.cover)) == nil)
        #expect(vault.storyFriends.stories[0].unpainted == [0, 1, 2, 3] && vault.storyFriends.stories[0].pictures.isEmpty)
        #expect(try vault.storyFriends.answerPainting(true, picture: picture, of: .page(id, HomeStory.cover)) == nil)
        let back = try JSONDecoder().decode(StoryFriends.self, from: JSONEncoder().encode(vault.storyFriends))
        #expect(back.stories[0].pictures == [HomeStory.cover: picture] && back.stories[0].pictureIDs == [picture])
        #expect(throws: StoryPaintProblem.gone) { try ask(vault, page: -2) }
    }

    @Test func aStoryInAnotherWorldIsPaintedOnlyWithFavouritesOn() throws {
        var vault = try vault()
        var wish = StoryWish()
        (wish.visitors, wish.isTheirWorld) = (["Captain Thimble Row"], true)
        let draft = HomeStoryDraft(title: "The Row", pages: ["Thimble waved to Pip Squeak.", "They sang.", "They ran.", "All were home and safe."])
        let id = try vault.storyFriends.keep(draft, wish: wish, brain: "Claude", now: now)
        vault.storyFriends.stories[1].state = .ready
        #expect(throws: StoryPaintProblem.favouritesOff) { try vault.paintAsk(.page(id, 0)) }
        vault.storyFriends.paintsFavourites = true
        let ask = try vault.paintAsk(.page(id, 1))
        #expect(ask.who.isEmpty && ask.paintSystem.contains("characters from the world the ideas name") && ask.words.contains("Set in the world of: Visitor A"))
    }

    @Test func aFavouriteIsNeverNamedToWhoeverPaints() throws {
        let pages = ["Juno waved. Captain Thimble Row waved back. Thimble laughed.", "Captain Thimble Row sang.", "Juno pushed.", "Juno was home and safe and happy."]
        let vault = try vault(visitors: ["Captain Thimble Row"], pages: pages)
        let first = try ask(vault), second = try ask(vault, page: 1)
        #expect(!first.words.contains("Thimble") && first.words.contains("Friend A waved."))
        #expect(!second.words.contains("Thimble") && second.words.contains("together, happy and safe"))
    }

    @Test func aFavouriteIsPaintedOnlyOnceSwitchedOn() async throws {
        let pages = ["Juno waved. Captain Thimble Row waved back. Thimble laughed.", "Juno drove.", "Juno pushed.", "Juno was home and safe and happy."]
        var vault = try vault(visitors: ["Captain Thimble Row"], pages: pages)
        let off = try ask(vault)
        #expect(!vault.storyFriends.paintsFavourites && !off.paintSystem.contains("exception"))
        vault.storyFriends.paintsFavourites = true
        #expect(try JSONDecoder().decode(StoryFriends.self, from: JSONEncoder().encode(vault.storyFriends)).paintsFavourites)
        let first = try ask(vault), second = try ask(vault, page: 1)
        // A label goes through the shield, and the name takes its place afterwards, on the sheet and as it is sent.
        #expect(!first.words.contains("Thimble") && first.words.contains("Visitor A waved back. Visitor A laughed."))
        let shown = first.namingFavourites(try await vault.storyShield.clean(CloudWords(question: first.words), model: { _ in ShieldModelResult(found: []) }).words.question)
        #expect(shown.contains("Visiting, from a book or a programme: Captain Thimble Row") && shown.contains("Captain Thimble Row waved back") && !shown.contains("Visitor A"))
        for system in [first.paintSystem, first.lookSystem] { #expect(system.contains("One exception")) }
        // Nobody who isn't on the page.
        #expect(second.favourites.isEmpty && !second.paintSystem.contains("One exception"))
        #expect(vault.storyFriends.stories[0].paper(madeBy: nil) == nil)
        // Never somebody real, or in the family.
        for name in ["Taylor Swift", "Ella"] {
            var other = try self.vault(visitors: [name], pages: ["Juno waved. \(name) sang."] + pages.dropFirst())
            other.storyFriends.paintsFavourites = true
            let ask = try ask(other)
            #expect(ask.favourites.isEmpty && !ask.words.contains(name))
        }
    }

    @Test func onlyAnAgeGroupIsTold() async throws {
        #expect([1, 4, 5, 7, 8, 14].map(StoryAge.init(years:)) == [.twoToFour, .twoToFour, .fiveToSeven, .fiveToSeven, .eightToEleven, .eightToEleven])
        var vault = try vault()
        vault.profiles.people[0].birthYear = 2021
        let words = try ask(vault).words
        #expect(words.contains("age group 5 to 7") && !words.contains("2021"))
        #expect(try await vault.storyShield.clean(CloudWords(question: words), model: { _ in ShieldModelResult(found: []) }).words.question.contains("age group 5 to 7"))
    }

    @Test func aNameIsPutInHereAndToldToNoOne() throws {
        var vault = try vault(pages: ["Juno parked. \u{201C}Juno!\u{201D} called the wind.", "It was Juno's bus.", "Junoesque hills.", "Juno was home and safe and happy."])
        vault.profiles.people[0].name = "Percy Row"
        let story = vault.storyFriends.stories[0], juno = vault.storyFriends.friends[0].id
        #expect(vault.reading(story).belongsTo == nil && vault.reading(story).pages == story.pages)
        try vault.storyFriends.name(story.id, for: HomeStory.Named(child: percy, friend: juno))
        let named = vault.storyFriends.stories[0], reading = vault.reading(named)
        #expect(reading.belongsTo == "Percy")
        #expect(reading.pages == ["Percy parked. \u{201C}Percy!\u{201D} called the wind.", "It was Percy's bus.", "Junoesque hills.", "Percy was home and safe and happy."])
        // What is kept, and so what is painted from, never has it.
        let painted = try ask(vault)
        #expect(named.pages == story.pages && !painted.words.contains("Percy"))
        #expect(named.paper(madeBy: "Percy", as: reading)?.hasAName == true)
        let plain = try #require(named.paper(madeBy: nil))
        #expect(!plain.hasAName && plain.pages == story.pages)
        #expect(try JSONDecoder().decode(StoryFriends.self, from: JSONEncoder().encode(vault.storyFriends)) == vault.storyFriends)
        // On the cover only, for a friend who isn't in it.
        try vault.storyFriends.name(story.id, for: HomeStory.Named(child: percy, friend: UUID()))
        #expect(vault.reading(vault.storyFriends.stories[0]).pages == story.pages)
        // It goes with the child, and comes back with Undo.
        let before = vault.storyFriends
        vault.storyFriends.forget(percy)
        #expect(vault.storyFriends.stories[0].named == nil)
        vault.storyFriends.giveBack(percy, from: before)
        #expect(vault.storyFriends.stories[0].named == before.stories[0].named)
    }

    @Test func whatIsLeftOutGoesWithoutWhoseItIs() throws {
        var vault = try vault()
        vault.storyFriends.setLeaveOut(["thunder"], for: percy)
        let words = try ask(vault).words
        #expect(words.contains("no thunder") && !words.contains("Percy"))
    }

    @Test func aFriendIsPaintedFirstAndOnlyOnceSettled() throws {
        var vault = try vault(painted: false)
        #expect(throws: StoryPaintProblem.paintFirst("Juno")) { try ask(vault) }
        vault.storyFriends.friends[0].isSettled = false
        #expect(throws: StoryPaintProblem.needsSettling) { try friendAsk(vault) }
    }

    @Test func onlyAStorySomeoneSaidYesToIsPainted() throws {
        var vault = try vault()
        vault.storyFriends.stories[0].state = .toRead
        #expect(throws: StoryPaintProblem.gone) { try ask(vault) }
    }

    @Test func aDrawingGoesOnlyWhenEveryCheckRanAndFoundNothing() throws {
        let picture = try picture()
        func make(_ change: (inout FoodPhotoFindings) -> Void = { _ in }) -> StoryPaintReference? {
            StoryPaintReference(picture, findings: findings(picture, change), what: .drawing, label: "Friend A")
        }
        #expect(make() != nil)
        #expect(make { $0.faces = 1 } == nil)
        #expect(make { $0.people = 1 } == nil)
        #expect(make { $0.text = ["by Percy"] } == nil)
        #expect(make { $0.codes = [""] } == nil)
        #expect(make { $0.faces = nil } == nil)
        #expect(make { $0.people = nil } == nil)
        #expect(make { $0.text = nil } == nil)
        #expect(make { $0.codes = nil } == nil)
        #expect(make { $0.picture = "another" } == nil)
    }

    // MARK: What comes back

    private func reply(_ parts: String, reason: String = "STOP") -> Data { Data("{\"candidates\":[{\"finishReason\":\"\(reason)\",\"content\":{\"parts\":[\(parts)]}}]}".utf8) }
    private func part(_ bytes: Data, type: String = "image/png") -> String { "{\"inlineData\":{\"mimeType\":\"\(type)\",\"data\":\"\(bytes.base64EncodedString())\"}}" }

    @Test func onlyOnePictureIsRead() throws {
        let company = StoryPaintCompany.gemini, bytes = Data([1, 2, 3])
        #expect(try company.picture(from: reply(part(bytes))) == bytes)
        #expect(try company.picture(from: reply("{\"thought\":true,\"inlineData\":{\"mimeType\":\"image/png\",\"data\":\"AAAA\"}}," + part(bytes))) == bytes)
        #expect(throws: StoryPaintProblem.declined) { try company.picture(from: reply("", reason: "IMAGE_SAFETY")) }
        #expect(throws: StoryPaintProblem.declined) { try company.picture(from: Data("{\"promptFeedback\":{\"blockReason\":\"SAFETY\"}}".utf8)) }
        for bad in [reply(""), reply(part(bytes) + "," + part(bytes)), reply(part(bytes, type: "image/svg+xml")), reply(part(Data())), Data("no".utf8)] {
            #expect(throws: StoryPaintProblem.unreadable) { try company.picture(from: bad) }
        }
    }

    private func paint(look: String?, _ change: @escaping @Sendable (inout FoodPhotoFindings) -> Void = { _ in }, checks: Bool = true) async throws -> CleanPicture {
        let picture = try picture(), painted = reply(part(Data([1])))
        var found = findings(picture)
        change(&found)
        let seen = found
        let painter = StoryPainter(try ask(vault()), send: { _, purpose in
            if purpose == StoryPainting.purpose { return painted }
            guard let look else { throw URLError(.timedOut) }
            return Data("{\"candidates\":[{\"finishReason\":\"STOP\",\"content\":{\"parts\":[{\"text\":\"\(look)\"}]}}]}".utf8)
        }, check: { _ in checks ? (picture, seen) : nil })
        return try await painter.paint(words: "words", pictures: [], apiKey: "key")
    }

    @Test func aPictureNeedsEveryCheck() async throws {
        let yes = #"{\"ok\": true}"#
        #expect(try await paint(look: yes) == picture())
        await #expect(throws: StoryPaintProblem.hasWriting) { try await paint(look: yes, { $0.text = ["ONCE UPON"] }) }
        await #expect(throws: StoryPaintProblem.notChecked) { try await paint(look: yes, { $0.text = nil }) }
        await #expect(throws: StoryPaintProblem.notChecked) { try await paint(look: yes, checks: false) }
        await #expect(throws: StoryRefusal.secondLook) { try await paint(look: #"{\"ok\": false}"#) }
        await #expect(throws: StoryRefusal.secondLook) { try await paint(look: "Looks lovely") }
        await #expect(throws: URLError.self) { try await paint(look: nil) }
    }

    // MARK: Keeping them

    @Test func nothingIsShownUntilAGrownUpSaysYes() throws {
        var friends = try vault().storyFriends
        let story = friends.stories[0].id, first = UUID(), second = UUID()
        #expect(try friends.keepPainting(first, of: .page(story, 1)) == nil)
        #expect(friends.stories[0].pictures.isEmpty && friends.stories[0].paper(madeBy: nil)?.pictures.isEmpty == true)
        #expect(friends.pictureIDs == [portrait, first])
        #expect(try friends.keepPainting(second, of: .page(story, 1)) == first)
        #expect(throws: StoryPaintProblem.gone) { try friends.answerPainting(true, picture: first, of: .page(story, 1)) }
        #expect(try friends.answerPainting(true, picture: second, of: .page(story, 1)) == nil)
        #expect(friends.stories[0].paper(madeBy: nil)?.pictures == [1: second])
        let friend = friends.friends[0].id
        try friends.keepPainting(first, of: .friend(friend))
        #expect(try friends.answerPainting(false, picture: first, of: .friend(friend)) == first)
        #expect(friends.friends[0].painted == portrait)
        #expect(try JSONDecoder().decode(StoryFriends.self, from: JSONEncoder().encode(friends)) == friends)
    }
}
