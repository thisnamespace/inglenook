import Foundation
import Testing
@testable import InglenookCore

/// Company logos by way of the home: the whole fixed list and never a part of it, what counts as a logo, and the few places
/// somebody ticked.
@Suite("Logos from the home")
struct HomeLogosTests {
    static let now = HomeLinkTests.now

    /// The start of a PNG that says it is so big.
    static func png(_ width: UInt32 = 128, _ height: UInt32 = 128, bytes: Int = 200) -> Data {
        var head = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13])
        head.append(Data("IHDR".utf8))
        for number in [width, height] { withUnsafeBytes(of: number.bigEndian) { head.append(contentsOf: $0) } }
        return head + Data(count: max(0, bytes - head.count))
    }

    static func ask(_ errand: HomeLogos.Errand, _ phone: inout HomeLinkState, _ home: inout PretendHome) throws -> HomeLogos.Answer {
        try HomeLinkAnswer.read(HomeLogos.Answer.self, from: try HomeLinkTests.ask(.logos, try HomeLogos.plain(errand), &phone, &home))
    }

    static func collect(_ phone: inout HomeLinkState, _ home: inout PretendHome, before: [String: Data] = [:]) throws -> HomeLogosRun {
        var run = HomeLogosRun(before: before)
        while let errand = run.next { run.take(try ask(errand, &phone, &home)) }
        return run
    }

    static func linked() throws -> (phone: HomeLinkState, home: PretendHome) {
        var (phone, home) = try HomeAbilityTests.linked()
        home.abilities.pictures = ["logo": png()]
        phone.abilities.logos.setOn(true)
        return (phone, home)
    }

    @Test func theAgreedVectorOpensAndReadsAsWritten() throws {
        let V = HomeLinkVectors.self
        let home = HomeLinkKeys(seal: HomeLinkTests.hex(V.homeSealPrivate), sign: HomeLinkTests.hex(V.homeSignPrivate))
        let phone = HomeLinkKeys(seal: HomeLinkTests.hex(V.phoneSealPrivate), sign: HomeLinkTests.hex(V.phoneSignPrivate))
        let phonePublic = try phone.publicKeys()
        let envelope = try JSONDecoder().decode(HomeLinkEnvelope.self, from: Data(V.logosEnvelope.utf8))
        #expect(envelope.kind == .logos && envelope.n == 15)
        #expect(HomeLinkSeal.header(.toHome, kind: .logos, phone: envelope.phone, n: envelope.n, t: envelope.t) == Data(V.logosHeader.utf8))
        #expect(V.logosPlain.utf8.count == 90)
        #expect(try HomeLinkSeal.open(envelope, .toHome, from: phonePublic, with: home) == Data(V.logosPlain.utf8))
        // What this version writes is what it holds.
        let sites = [HomeLogos.Site(id: "acorn", site: "acorn.example"), HomeLogos.Site(id: "harbour", site: "harbour.example")]
        #expect(try HomeLink.json().encode(HomeLogos.Ask(list: sites)) == Data(V.logosPlain.utf8))
        #expect(try HomeLogos.plain(.page(100)) == Data(#"{"from":100}"#.utf8))
        #expect(try HomeLogos.find(["quayside.example"]) == Data(#"{"find":["quayside.example"]}"#.utf8))
    }

    /// It is given nothing of the family's, so nothing of theirs could change it.
    @Test func theWholeListIsAlwaysSentInItsOwnOrder() throws {
        let sent = try JSONDecoder().decode(HomeLogos.Ask.self, from: try HomeLogos.plain(.list))
        #expect(sent.from == nil && sent.find == nil && sent.list?.map(\.id) == KnownPlaces.all.map(\.id) && sent.list?.map(\.site) == KnownPlaces.all.map(\.domain))
        #expect(KnownPlaces.all.count <= HomeLogos.mostListed)
        for place in KnownPlaces.all { #expect(HomeLogos.isID(place.id), "\(place.id)") }
    }

    @Test func theListIsSentOnceAndThenCollected() throws {
        var (phone, home) = try Self.linked()
        let run = try Self.collect(&phone, &home)
        let count = KnownPlaces.all.count
        #expect(home.abilities.logoAsks.prefix(3) == ["from 0", "list \(count)", "from 0"] && run.logos.count == count && run.next == nil)
        #expect(run.ready == count && run.of == count)
        let later = try Self.collect(&phone, &home, before: run.logos)
        #expect(later.logos == run.logos && home.abilities.logoAsks.filter { $0.hasPrefix("list") }.count == 1)
    }

    @Test func aHomeStillGettingThemIsAskedAnotherDay() throws {
        var (phone, home) = try Self.linked()
        home.abilities.ready = 12
        let run = try Self.collect(&phone, &home)
        #expect(run.logos.count == 12 && run.ready == 12 && run.of == KnownPlaces.all.count)
        var state = phone.abilities.logos
        #expect(state.isDue(now: Self.now))
        state.collected(run, at: Self.now)
        #expect(state.isWaiting && !state.isDue(now: Self.now.addingTimeInterval(3_600)) && state.isDue(now: Self.now.addingTimeInterval(24 * 3_600)))
        home.abilities.ready = KnownPlaces.all.count
        state.collected(try Self.collect(&phone, &home, before: run.logos), at: Self.now)
        #expect(!state.isWaiting && !state.isDue(now: Self.now.addingTimeInterval(24 * 3_600)) && state.words == "Got \(KnownPlaces.all.count) of \(KnownPlaces.all.count)")
        state.setOn(false)
        #expect(state == HomeLogosState() && state.fileKey == nil && !state.isDue(now: Self.now))
    }

    /// A home that never has a list, never ends, or sends what wasn't asked for.
    @Test func aHostileHomeIsHeldToTheList() throws {
        func answer(_ json: String) throws -> HomeLogos.Answer { try HomeLinkAnswer.read(HomeLogos.Answer.self, from: Data(json.utf8)) }
        var run = HomeLogosRun(), asked = 0
        while run.next != nil {
            asked += 1
            run.take(try answer(#"{"logos":[],"ready":0,"of":0}"#))
        }
        #expect(asked == 2, "A page, and the list once")
        var round = HomeLogosRun()
        round.take(try answer(#"{"logos":[],"next":5,"ready":9,"of":9}"#))
        #expect(round.next == .page(5))
        round.take(try answer(#"{"logos":[],"next":5,"ready":9,"of":9}"#))
        #expect(round.next == nil)

        let good = HomeLinkSeal.text(Self.png()), big = HomeLinkSeal.text(Self.png(bytes: 20_001)), wide = HomeLinkSeal.text(Self.png(129, 10)), none = HomeLinkSeal.text(Self.png(0, 10))
        let known = KnownPlaces.all[0].id, other = KnownPlaces.all[1].id, third = KnownPlaces.all[2].id
        var hostile = HomeLogosRun()
        hostile.take(try answer(#"{"logos":[{"id":"\#(known)","png":"\#(good)"},{"id":"\#(other)","png":"\#(big)"},{"id":"\#(third)","png":"\#(wide)"},{"id":"evil.example","png":"\#(good)"},{"id":"../vault","png":"\#(good)"},{"id":"x","png":"\#(none)"},{"id":"y","png":"PHN2Zz4"},7],"ready":9,"of":9}"#))
        #expect(Set(hostile.logos.keys) == [known])
    }

    // MARK: Ticked places

    @Test func onlyTickedPlacesAreFound() throws {
        var (phone, home) = try Self.linked()
        let ticked = ["quayside.example", "acorn.example"]
        let plain = try HomeLogos.find(ticked)
        let answer = try HomeLinkAnswer.read(HomeLogos.Answer.self, from: try HomeLinkTests.ask(.logos, plain, &phone, &home))
        #expect(Set(HomeLogos.found(answer, for: ticked).keys) == Set(ticked) && home.abilities.found == ticked)
        #expect(HomeLogos.found(answer, for: ["quayside.example"]).count == 1, "One nobody ticked isn't taken in")
        // A list, a page and a find are never one message.
        #expect(throws: HomeRefusal.self) { try HomeLogos.find([]) }
        #expect(throws: HomeRefusal.self) { try HomeLogos.find((0..<11).map { "place\($0).example" }) }
        #expect(throws: HomeRefusal.self) { try HomeLogos.find(["192.168.1.1", "https://quayside.example/page", "facebook.com", "router.local"]) }
    }

    // MARK: Where they go

    @Test func theHomesComeAfterTheOnesInTheAppAndBeforeDownloads() {
        let face = PlaceFace(payee: "TESCO STORES 3021"), id = "tesco.com"
        #expect(face.sources(look: nil, bundled: [id], home: true, downloads: true) == [.bundled(id), .fromHome(id), .downloaded(id)])
        #expect(face.sources(look: nil, bundled: [], home: true, downloads: false) == [.fromHome(id)])
        #expect(face.sources(look: PlaceLook(symbol: "star.fill", colour: .teal), bundled: [], home: true, downloads: true).isEmpty)
    }

    @Test func theirFileOpensOnlyWithItsKey() throws {
        let book = HomeLogoBook(["tesco.com": Self.png()]), key = SealedPicture.newKey()
        let sealed = try book.sealed(key: key)
        #expect(try HomeLogoBook.open(sealed, key: key) == book)
        #expect(throws: LogoBook.Problem.cannotOpen) { try HomeLogoBook.open(sealed, key: SealedPicture.newKey()) }
        // Neither file opens as the other.
        #expect(throws: LogoBook.Problem.cannotOpen) { try LogoBook.open(sealed, key: key) }
    }

    @Test func theyAreCollectedOnlyOnAnAdultsPhoneWithTheSwitchOn() throws {
        let (phone, _) = try Self.linked()
        var vault = Vault.fresh
        vault.profiles = ProfileBook(people: [HomeAbilityTests.sam, HomeAbilityTests.ella], owner: HomeAbilityTests.sam.id)
        vault.setHomeLink(phone)
        #expect(!vault.homeLogosOn(shown: true), "The switch over it is off")
        vault.setHomeAbilities(.read)
        #expect(vault.homeLogosOn(shown: true) && !vault.homeLogosOn(shown: false))
        // The logos of ticked places need their own source on as well.
        #expect(!vault.placeLogosAtHomeOn(shown: true))
        vault.policy.set(Grant(access: .read), for: .placeLogos)
        #expect(vault.placeLogosAtHomeOn(shown: true) && !vault.placeLogosAtHomeOn(shown: false))
        vault.setHomeAbilities(.off)
        #expect(!vault.placeLogosAtHomeOn(shown: true))
        vault.setHomeAbilities(.read)
        vault.profiles.owner = HomeAbilityTests.ella.id
        #expect(!vault.homeLogosOn(shown: true) && !vault.placeLogosAtHomeOn(shown: true))
        // Nothing about collecting names a payment, a place or a bill.
        let app = try #require(try RepositoryRulesTests.swiftFiles(in: ["Shared/Model"]).first { $0.path.hasSuffix("AppModel+HomeLogos.swift") }).source
        let collecting = try #require(app.components(separatedBy: "func collectHomeLogos").last?.components(separatedBy: "var findsLogosAtHome").first)
        for word in ["moneyOpen", "payee", "PlaceTotal", "bills", "placeLooks"] { #expect(!collecting.contains(word), "\(word)") }
    }
}
