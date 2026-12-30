import Foundation
import Testing
@testable import InglenookCore

/// The children's charts, a room kept warm for a stay, and what was asked aloud, by way of the linked home. The home is
/// played here, and everyone in it is invented.
@Suite("Home charts, stays and spoken")
struct HomeExtrasTests {
    static let now = HomeLinkTests.now
    static let calendar = HomeLinkTests.calendar
    /// Wednesday.
    static let today = "2026-12-30"

    /// An adult's phone linked to a home that lets it have all three.
    static func linked() throws -> (phone: HomeLinkState, home: PretendHome) {
        var (phone, home) = try HomeLinkTests.linked()
        phone.choose { $0 = HomeLinkChoices() }
        home.things = PretendHome.seaview(now: now)
        home.things.also = ["charts", "spoken", "visitors"]
        home.extras = PretendExtras.seaview(now: now, calendar: calendar)
        return (phone, home)
    }

    static func charts(_ phone: inout HomeLinkState, _ home: inout PretendHome) throws -> HomeCharts {
        try HomeLinkAnswer.read(HomeCharts.self, from: try HomeLinkTests.ask(.charts, HomeChartsAsk.read(), &phone, &home))
    }

    static func change(_ change: HomeChartChange, once: String = UUID().uuidString, in charts: HomeCharts, _ phone: inout HomeLinkState,
                       _ home: inout PretendHome) throws -> HomeCharts {
        try HomeLinkAnswer.read(HomeCharts.self, from: try HomeLinkTests.ask(.charts, try change.plain(once: once, in: charts), &phone, &home))
    }

    // MARK: The same bytes on both sides

    @Test func theNewVectorsOpenAndReadAsWritten() throws {
        let V = HomeLinkVectors.self
        let home = HomeLinkKeys(seal: HomeLinkTests.hex(V.homeSealPrivate), sign: HomeLinkTests.hex(V.homeSignPrivate))
        let phone = HomeLinkKeys(seal: HomeLinkTests.hex(V.phoneSealPrivate), sign: HomeLinkTests.hex(V.phoneSignPrivate))
        let homePublic = try home.publicKeys(), phonePublic = try phone.publicKeys()
        func envelope(_ text: String) throws -> HomeLinkEnvelope { try JSONDecoder().decode(HomeLinkEnvelope.self, from: Data(text.utf8)) }
        let charts = try envelope(V.chartsEnvelope), spoken = try envelope(V.spokenEnvelope), visitors = try envelope(V.visitorsEnvelope)
        #expect(HomeLinkSeal.header(.toHome, kind: .charts, phone: charts.phone, n: charts.n, t: charts.t) == Data(V.chartsHeader.utf8))
        #expect(HomeLinkSeal.header(.toPhone, kind: .spoken, phone: spoken.phone, n: spoken.n, t: spoken.t) == Data(V.spokenHeader.utf8))
        #expect(HomeLinkSeal.header(.toHome, kind: .visitors, phone: visitors.phone, n: visitors.n, t: visitors.t) == Data(V.visitorsHeader.utf8))
        #expect(try HomeLinkSeal.open(charts, .toHome, from: phonePublic, with: home) == Data(V.chartsPlain.utf8))
        #expect(try HomeLinkSeal.open(spoken, .toPhone, from: homePublic, with: phone) == Data(V.spokenPlain.utf8))
        #expect(try HomeLinkSeal.open(visitors, .toHome, from: phonePublic, with: home) == Data(V.visitorsPlain.utf8))

        // What this version writes is what they hold.
        let give = try JSONDecoder().decode(HomeChartChange.Body.self, from: Data(V.chartsPlain.utf8))
        #expect(give.do == "give" && give.child == "01JH4Z8Q" && give.chore == "Feed the fish" && give.sticker == "rocket" && give.day == nil)
        #expect(give.once == "a2f4c6e8-1b3d-4f5a-8c7e-9d0b2a4c6e8f")
        let stay = HomeStay(room: "spare_room", from: "2027-01-08", until: "2027-01-11", temperature: 19.5)
        let written = try HomeStayChange.add(stay).plain(once: "0d9c8b7a-6f5e-4d3c-8b2a-1f0e9d8c7b6a")
        let ours = try #require(JSONSerialization.jsonObject(with: written) as? NSDictionary)
        let theirs = try #require(JSONSerialization.jsonObject(with: Data(V.visitorsPlain.utf8)) as? NSDictionary)
        #expect(ours == theirs)
    }

    /// The box inside the seventh, which was sealed by itself when the question was asked.
    @Test func whatWasAskedAloudIsSealedAgainInside() throws {
        let V = HomeLinkVectors.self
        let home = HomeLinkKeys(seal: HomeLinkTests.hex(V.homeSealPrivate), sign: HomeLinkTests.hex(V.homeSignPrivate))
        let phone = HomeLinkKeys(seal: HomeLinkTests.hex(V.phoneSealPrivate), sign: HomeLinkTests.hex(V.phoneSignPrivate))
        let answer = try JSONDecoder().decode(SpokenAtHome.Answer.self, from: Data(V.spokenPlain.utf8))
        let one = try #require(answer.spoken.first)
        let id = try JSONDecoder().decode(HomeLinkEnvelope.self, from: Data(V.spokenEnvelope.utf8)).phone
        #expect(one.id == V.saidID && one.at == V.saidAt && !answer.more && answer.forget.isEmpty)
        #expect(try HomeLinkSeal.openSaid(one.box, id: one.id, at: one.at, phone: id, with: phone) == Data(V.saidPlain.utf8))
        // The home can't open it, and it can't stand for another question, time or phone.
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.openSaid(one.box, id: one.id, at: one.at, phone: id, with: home) }
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.openSaid(one.box, id: String(one.id.dropLast()) + "0", at: one.at, phone: id, with: phone) }
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.openSaid(one.box, id: one.id, at: "2026-12-30T18:20:01Z", phone: id, with: phone) }
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.openSaid(one.box, id: one.id, at: one.at, phone: UUID().uuidString.lowercased(), with: phone) }
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.openSaid(one.box, id: "a\nb-and-more", at: one.at, phone: id, with: phone) }

        // Taken in, it is the question and its answer, by room and time.
        var spoken = SpokenAtHome()
        spoken.setOn(true)
        let more = try spoken.take(Data(V.spokenPlain.utf8), to: spoken.next(), phone: id, keys: phone, now: Self.now.addingTimeInterval(86_400))
        #expect(more && spoken.lines.map(\.question) == ["How long do you boil an egg?"] && spoken.lines.first?.room == "Kitchen")
    }

    // MARK: What the home lets this phone do

    @Test func theHomeSaysWhatElseThisPhoneMayDo() throws {
        var (phone, home) = try Self.linked()
        let seen = try HomeLinkAnswer.read(HomeThings.self, from: try HomeLinkTests.ask(.things, HomeControlAsk.things(), &phone, &home))
        #expect(seen.hasCharts && seen.hasStays && seen.also.contains("spoken"))
        // Ticked for the charts alone, someone has still said yes to this phone.
        let only = try HomeLinkAnswer.read(HomeThings.self, from: Data(#"{"on":false,"also":["charts","later"]}"#.utf8))
        #expect(!only.on && only.hasCharts && !only.hasStays)
        phone.heard(only)
        #expect(!phone.mayWaitForYes(now: Self.now))
        let older = try HomeLinkAnswer.read(HomeThings.self, from: Data(#"{"on":true}"#.utf8))
        #expect(older.also.isEmpty)

        home.things.also = []
        #expect(throws: BrainError.provider(status: 403, message: #"{"error":"not_allowed"}"#)) { try Self.charts(&phone, &home) }
        // A home built before these answers 404, as for steps.
        home.knowsExtras = false
        do {
            _ = try Self.charts(&phone, &home)
            Issue.record("A home that doesn't know the charts answered.")
        } catch {
            #expect(HomeStepsCarrier.isUnknown(to: error))
        }
        #expect(HomeStepsCarrier.isUnknown(to: BrainError.provider(status: 404, message: "404: Not Found")))
    }

    // MARK: Charts

    @Test func aChartIsReadOneChildAtATime() throws {
        var (phone, home) = try Self.linked()
        let charts = try Self.charts(&phone, &home)
        #expect(charts.children.map(\.name) == ["Percy", "Ella"] && charts.themes == ["space", "meadow", "sea"] && charts.draws("rocket") && !charts.draws("unicorn"))
        let percy = try #require(charts.chart("chart-percy"))
        #expect(percy.days.count == 7 && percy.days.first == "2026-12-28" && percy.today == Self.today)
        #expect(percy.openDays == ["2026-12-28", "2026-12-29", "2026-12-30"])
        let rows = percy.rows(on: Self.today)
        #expect(rows.map(\.text) == ["Brush teeth", "Feed the fish", "Tidy toys"] && rows.map(\.sticker) == ["fox", "comet", nil] && rows.map(\.many) == [2, 1, 0])
        #expect(rows[0].takesAnother && !rows[1].takesAnother && !rows[2].takesAnother)
        #expect(percy.pathLine == "4 of 5 stickers towards Swimming with Gran." && !percy.isEarned)
        let ella = try #require(charts.chart("chart-ella"))
        #expect(ella.isEarned && ella.pathLine == "All 3 stickers towards Cinema.")
        // Nothing said of one names another, and nothing says what wasn't done.
        for child in charts.children {
            let said = ([child.pathLine] + percy.openDays.flatMap { child.rows(on: $0).map(\.text) }).joined(separator: " ").lowercased()
            for word in ["missed", "not done", "behind", "ahead", "more than", "best", "streak"] { #expect(!said.contains(word)) }
            for other in charts.children where other.id != child.id { #expect(!said.contains(other.name.lowercased())) }
        }
        // One nobody knows is a star, for VoiceOver as on the screen.
        let pack = StickerPack(across: 1, groups: [.init(name: "Space", stickers: ["rocket"])])
        #expect(charts.spoken("rocket", pack: pack) == "rocket" && charts.spoken("unicorn", pack: pack) == "star")
    }

    @Test func oneChildThatCannotBeReadIsLeftOutAlone() throws {
        let text = #"{"children":[{"id":"a","name":"Percy","days":["2026-12-30"],"today":"2026-12-30","chores":[{"text":"Teeth"},{"no":1}],"goal":-4},{"name":"No id"},7],"stickers":{},"own":[{"id":"own-../x","name":"x"},{"id":"own-3f2504e0-4f89","name":"Boat"}]}"#
        let charts = try HomeLinkAnswer.read(HomeCharts.self, from: Data(text.utf8))
        #expect(charts.children.map(\.id) == ["a"] && charts.own.map(\.name) == ["Boat"] && charts.result == nil)
        let chart = try #require(charts.children.first)
        #expect(chart.chores.map(\.week.count) == [7] && chart.goal == 1 && chart.presents.isEmpty)
        #expect(throws: HomeLinkError.unreadable) { try HomeLinkAnswer.read(HomeCharts.self, from: Data("{}".utf8)) }
    }

    @Test func everyChangeAGrownUpCanMake() throws {
        var (phone, home) = try Self.linked()
        var charts = try Self.charts(&phone, &home)
        func percy() throws -> HomeChart { try #require(charts.chart("chart-percy")) }
        charts = try Self.change(.give(child: "chart-percy", chore: "Tidy toys", sticker: "robot", day: "2026-12-29"), in: charts, &phone, &home)
        #expect(charts.result == HomeResult(ok: true))
        var chart = try percy()
        #expect(chart.rows(on: "2026-12-29").last?.sticker == "robot" && chart.isEarned)
        charts = try Self.change(.given(child: "chart-percy"), in: charts, &phone, &home)
        chart = try percy()
        #expect(chart.path.isEmpty && chart.present?.name == "New crayons" && chart.goal == 10)
        charts = try Self.change(.takeBack(child: "chart-percy", chore: "Feed the fish", day: Self.today), in: charts, &phone, &home)
        charts = try Self.change(.often(child: "chart-percy", chore: "Tidy toys", true), in: charts, &phone, &home)
        charts = try Self.change(.theme(child: "chart-percy", "meadow"), in: charts, &phone, &home)
        charts = try Self.change(.presents(child: "chart-percy", [HomePresent(id: "present-2", name: "New crayons", goal: 8), HomePresent(name: "A den", goal: 12)]), in: charts, &phone, &home)
        chart = try percy()
        #expect(chart.rows(on: Self.today)[1].sticker == nil && chart.chores[2].often && chart.theme == "meadow")
        #expect(chart.presents.map(\.goal) == [8, 12] && chart.presents.first?.id == "present-2" && chart.presents.last?.id != nil)
        // Swapped out, a chore with stickers on it can still have one taken back, and nothing more given.
        charts = try Self.change(.chores(child: "chart-percy", ["Tidy toys", "Water plants"]), in: charts, &phone, &home)
        chart = try percy()
        #expect(chart.chores.map(\.text) == ["Tidy toys", "Water plants"] && chart.known.contains("Brush teeth"))
        let teeth = try #require(chart.rows(on: Self.today).first { $0.text == "Brush teeth" })
        #expect(!teeth.isOnTheChart && !teeth.takesAnother && teeth.sticker == "fox")
    }

    /// Checked here before anything goes, against the charts as they are.
    @Test func whatMakesNoSenseIsNotSent() throws {
        var (phone, home) = try Self.linked()
        let charts = try Self.charts(&phone, &home)
        let wrong: [HomeChartChange] = [
            .give(child: "nobody", chore: "Tidy toys", sticker: "fox", day: Self.today), .give(child: "chart-percy", chore: "Homework", sticker: "fox", day: Self.today),
            .give(child: "chart-percy", chore: "Tidy toys", sticker: "unicorn", day: Self.today), .give(child: "chart-percy", chore: "Tidy toys", sticker: "fox", day: "2026-12-31"),
            .takeBack(child: "chart-percy", chore: "Tidy toys", day: Self.today), .chores(child: "chart-percy", []), .chores(child: "chart-percy", (1...7).map { "Chore \($0)" }),
            .often(child: "chart-percy", chore: "Homework", true), .presents(child: "chart-percy", [HomePresent(name: "Bike", goal: 31)]),
            .presents(child: "chart-percy", [HomePresent(name: "", goal: 5)]), .given(child: "chart-percy"), .theme(child: "chart-percy", "gore"), .forgetSticker("own-3f2504e0"),
        ]
        for change in wrong { #expect(throws: HomeRefusal.self, "\(change)") { try change.plain(once: "a", in: charts) } }
        #expect(HomeChartChange.tidied([" Teeth ", "teeth", "", "Make\nbed"]) == ["Teeth", "Make bed"])
        let presents = HomeChartChange.tidied([HomePresent(id: "p", name: "  Swimming ", goal: 5), HomePresent(name: " ", goal: 5)])
        #expect(presents == [HomePresent(id: "p", name: "Swimming", goal: 5)])
    }

    // MARK: Once, however often it is asked

    @Test func aLostAnswerNeverGivesTwoStickers() throws {
        var (phone, home) = try Self.linked()
        let charts = try Self.charts(&phone, &home)
        let give = HomeChartChange.give(child: "chart-percy", chore: "Brush teeth", sticker: "robot", day: Self.today)
        var once = HomeOnce(word: "one tap")
        // Done at home, and the answer lost on the way.
        _ = try Self.change(give, once: once.word, in: charts, &phone, &home)
        let lost = once.lost(HomeLinkTests.timedOut)
        #expect(lost == .again(after: HomeOnce.pause))
        let after = try Self.change(give, once: once.word, in: charts, &phone, &home)
        #expect(after.result == HomeResult(ok: true, again: true) && after.chart("chart-percy")?.rows(on: Self.today).first?.many == 3)
        let end = once.heard(after.result)
        #expect(end == .done)
        // Another tap is another sticker.
        let next = try Self.change(give, in: after, &phone, &home)
        #expect(next.chart("chart-percy")?.rows(on: Self.today).first?.many == 4)
    }

    @Test func stillDoingItIsAskedAgainAndNoIsNot() throws {
        var (phone, home) = try Self.linked()
        let charts = try Self.charts(&phone, &home)
        home.extras.busyFor = 1
        var once = HomeOnce(word: "w")
        let first = try Self.change(.theme(child: "chart-percy", "sea"), once: once.word, in: charts, &phone, &home)
        #expect(first.result?.why == "doing")
        let step = once.heard(first.result)
        #expect(step == .again(after: HomeOnce.pause))
        let second = try Self.change(.theme(child: "chart-percy", "sea"), once: once.word, in: charts, &phone, &home)
        let done = once.heard(second.result)
        #expect(done == .done && second.chart("chart-percy")?.theme == "sea")

        var refused = HomeOnce(word: "x")
        let no = refused.heard(HomeResult(ok: false, why: "full"))
        #expect(no == .refused("Your home has as many as it can keep. Take one away first."))
        var endless = HomeOnce(word: "y")
        let steps = (0..<HomeOnce.most).map { _ in endless.heard(HomeResult(ok: false, why: "doing")) }
        #expect(steps.last == .unsure && HomeLink.stillDoingWords.contains("still doing") && steps.first == .again(after: HomeOnce.pause))
        // Asking again would only be told the same, or nothing went at all.
        for error in [HomeLinkTests.noConnection, BrainError.provider(status: 404, message: ""), BrainError.provider(status: 403, message: #"{"error":"not_allowed"}"#)] as [any Error] {
            var once = HomeOnce(word: "z")
            let next = once.lost(error)
            #expect(next == .unsure)
        }
        var silent = HomeOnce(word: "s")
        let tries = (0..<HomeOnce.most).map { _ in silent.lost(HomeLinkError.mayHaveArrived) }
        #expect(tries.dropLast().allSatisfy { $0 == .again(after: HomeOnce.pause) } && tries.last == .unsure)
    }

    /// Tapped again after nothing was heard, the same change keeps its word. Once the home has answered, it is a new one.
    @Test func theSameChangeKeepsItsWordUntilTheHomeAnswers() {
        let give = HomeChartChange.give(child: "a", chore: "Teeth", sticker: "fox", day: Self.today), other = HomeChartChange.given(child: "a")
        var words = HomeOnceWords()
        let word = words.word(for: give.key)
        words.keep(word, for: give.key)
        #expect(words.word(for: give.key) == word && words.word(for: other.key) != word && give.key != other.key)
        words.answered()
        #expect(words.word(for: give.key) != word)
    }

    // MARK: The family's own stickers

    static let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 40)

    static func drawn(_ words: String = "a boat") throws -> DrawnSticker {
        let drawing = try StickerDrawing(json: Data(##"{"shapes":[{"type":"ellipse","cx":50,"cy":50,"rx":30,"ry":30,"fill":"#3366cc"}]}"##.utf8))
        return DrawnSticker(words: words, drawing: drawing, at: now)
    }

    @Test func aStickerGoesOnlyOnceAGrownUpHasLooked() throws {
        var (phone, home) = try Self.linked()
        var charts = try Self.charts(&phone, &home)
        let boat = try Self.drawn()
        #expect(throws: HomeRefusal.self) { try HomeStickerToSend(boat, png: Self.png, approved: false) }
        #expect(throws: HomeRefusal.self) { try HomeStickerToSend(boat, png: Data("not a picture".utf8), approved: true) }
        #expect(throws: HomeRefusal.self) { try HomeStickerToSend(boat, png: Self.png + Data(count: HomeOwnSticker.mostBytes), approved: true) }
        let ready = try HomeStickerToSend(boat, png: Self.png, approved: true)
        #expect(ready.id == "own-" + boat.id.uuidString.lowercased() && HomeOwnSticker.isOne(ready.id))
        charts = try Self.change(.sticker(ready), in: charts, &phone, &home)
        #expect(charts.own == [HomeOwnSticker(id: ready.id, name: "a boat")] && charts.draws(ready.id))
        let picture = try HomeChartsAsk.picture(from: try HomeLinkTests.ask(.charts, try HomeChartsAsk.picture(ready.id), &phone, &home))
        #expect(picture == Self.png)
        charts = try Self.change(.give(child: "chart-percy", chore: "Tidy toys", sticker: ready.id, day: Self.today), in: charts, &phone, &home)
        charts = try Self.change(.forgetSticker(ready.id), in: charts, &phone, &home)
        // Taken away, it is a star where it was.
        #expect(charts.own.isEmpty && charts.chart("chart-percy")?.path.last == ready.id && charts.spoken(ready.id, pack: .empty) == "star")
    }

    /// The largest one sent still fits in a message, sealed.
    @Test func theLargestStickerFits() throws {
        var (phone, home) = try Self.linked()
        let charts = try Self.charts(&phone, &home)
        let big = try HomeStickerToSend(try Self.drawn(), png: Self.png + Data(count: HomeOwnSticker.mostBytes - Self.png.count), approved: true)
        let sent = try Self.change(.sticker(big), in: charts, &phone, &home)
        #expect(sent.result?.ok == true)
    }

    // MARK: Keeping a room warm for a stay

    static func stays(_ phone: inout HomeLinkState, _ home: inout PretendHome, _ change: HomeStayChange? = nil) throws -> HomeStays {
        let plain = try change?.plain(once: UUID().uuidString) ?? HomeStayChange.read()
        return try HomeLinkAnswer.read(HomeStays.self, from: try HomeLinkTests.ask(.visitors, plain, &phone, &home))
    }

    @Test func aRoomIsWarmedForAStayAndPutBack() throws {
        var (phone, home) = try Self.linked()
        var stays = try Self.stays(&phone, &home)
        let spare = try #require(stays.rooms.first)
        #expect(stays.stays.isEmpty && spare == HomeStayRoom(id: "spare_room", name: "Spare room", min: 12, max: 24))
        let stay = try HomeStay.make(room: spare, from: HomeLinkTests.at(8, 15, month: 1, year: 2027), until: HomeLinkTests.at(11, 9, month: 1, year: 2027),
                                     temperature: 19.5, in: stays, now: Self.now, calendar: Self.calendar)
        #expect(stay == HomeStay(room: "spare_room", from: "2027-01-08", until: "2027-01-11", temperature: 19.5))
        #expect(stay.sentence(in: stays, calendar: Self.calendar) == "Spare room at 19.5 degrees, from Fri 8 Jan to Mon 11 Jan.")
        let add = HomeStayChange.add(stay)
        #expect(!add.isSeen(in: stays))
        stays = try Self.stays(&phone, &home, add)
        #expect(stays.result?.ok == true && add.isSeen(in: stays) && stays.stay(in: "spare_room") == stay)
        let end = HomeStayChange.end("spare_room")
        stays = try Self.stays(&phone, &home, end)
        #expect(end.isSeen(in: stays) && stays.stays.isEmpty)
    }

    @Test func aStayIsHeldToTheHomesLimits() throws {
        var (phone, home) = try Self.linked()
        let stays = try Self.stays(&phone, &home)
        let spare = try #require(stays.rooms.first), day: TimeInterval = 86_400
        func make(_ from: Double, _ until: Double, _ degrees: Double, room: HomeStayRoom? = nil, in seen: HomeStays? = nil) throws -> HomeStay {
            try HomeStay.make(room: room ?? spare, from: Self.now.addingTimeInterval(from * day), until: Self.now.addingTimeInterval(until * day), temperature: degrees,
                              in: seen ?? stays, now: Self.now, calendar: Self.calendar)
        }
        #expect(throws: Never.self) { try make(0, 0, 20) }
        #expect(throws: Never.self) { try make(300, 360, 24) }
        for (from, until, degrees) in [(-1.0, 2.0, 20.0), (3, 2, 20), (0, 61, 20), (367, 368, 20), (0, 1, 24.5), (0, 1, 11), (0, 1, .nan)] {
            #expect(throws: HomeRefusal.self, "\(from) \(until) \(degrees)") { try make(from, until, degrees) }
        }
        #expect(throws: HomeRefusal.self) { try make(0, 1, 20, room: HomeStayRoom(id: "loft", name: "Loft", min: 5, max: 30)) }
        let full = HomeStays(rooms: stays.rooms, stays: (0..<5).map { HomeStay(room: "room-\($0)", from: Self.today, until: Self.today, temperature: 18) })
        #expect(throws: HomeRefusal.self) { try make(0, 1, 20, in: full) }
        let odd = try HomeLinkAnswer.read(HomeStays.self, from: Data(#"{"rooms":[{"id":"a","name":"Attic","min":2,"max":50},{"id":"b","name":"Box room","min":10,"max":20},4]}"#.utf8))
        #expect(odd.rooms.map(\.name) == ["Box room"] && odd.stays.isEmpty)
    }

    // MARK: Asked aloud

    /// Collects as the app does, saving each time before the next message.
    static func collect(_ spoken: inout SpokenAtHome, _ phone: inout HomeLinkState, _ home: inout PretendHome, now: Date = now) throws -> Int {
        var asked = 0, more = true
        while more, asked < 20 {
            spoken = try JSONDecoder().decode(SpokenAtHome.self, from: JSONEncoder().encode(spoken))
            let errand = spoken.next()
            let plain = try HomeLinkTests.ask(.spoken, try errand.plain(), &phone, &home, now: now)
            more = try spoken.take(plain, to: errand, phone: phone.phone, keys: phone.keys, now: now)
            asked += 1
        }
        return asked
    }

    @Test func whatWasAskedAloudIsCollectedAndThenDeletedAtHome() throws {
        var (phone, home) = try Self.linked()
        for index in 0..<45 { try home.say("Question \(index)", "Answer \(index)", room: index.isMultiple(of: 2) ? "Kitchen" : "Lounge", at: Self.now.addingTimeInterval(Double(index - 60))) }
        var spoken = SpokenAtHome()
        spoken.setOn(true)
        let asked = try Self.collect(&spoken, &phone, &home)
        #expect(spoken.lines.count == 45 && asked == 3 && spoken.got.isEmpty && home.extras.said.allSatisfy { $0.sealed.isEmpty })
        #expect(spoken.rooms == ["Kitchen", "Lounge"] && spoken.days(in: "Lounge", now: Self.now, calendar: Self.calendar).first?.lines.count == 22)
        #expect(spoken.days(in: nil, now: Self.now, calendar: Self.calendar).first?.lines.first?.question == "Question 44")
    }

    /// The home deletes its copies only on "got", and that goes only after they have been written down here.
    @Test func gotIsSaidOnlyInTheMessageAfter() throws {
        var (phone, home) = try Self.linked()
        try home.say("Tell me a joke", "What do you call a sleeping dinosaur? A dino-snore.", room: "Kitchen", at: Self.now)
        var spoken = SpokenAtHome()
        spoken.setOn(true)
        let first = spoken.next()
        #expect(first.ask == SpokenAtHome.Ask(got: [], forgot: []))
        // The answer is lost, so nothing is.
        _ = try HomeLinkTests.ask(.spoken, try first.plain(), &phone, &home)
        let again = try HomeLinkTests.ask(.spoken, try first.plain(), &phone, &home)
        let more = try spoken.take(again, to: first, phone: phone.phone, keys: phone.keys, now: Self.now)
        #expect(more && spoken.lines.count == 1 && home.extras.said.first?.sealed.count == 1)
        // The answer to "got" is lost as well. It is said again, and the words don't come twice.
        let second = spoken.next()
        #expect(second.ask.got == spoken.lines.map(\.id))
        _ = try HomeLinkTests.ask(.spoken, try second.plain(), &phone, &home)
        let asked = try Self.collect(&spoken, &phone, &home)
        #expect(asked == 1 && spoken.lines.count == 1 && spoken.got.isEmpty)
        // Deleted here before the home was told, one isn't brought back.
        try home.say("How long do you boil an egg?", "About eight minutes.", room: "Kitchen", at: Self.now)
        let third = spoken.next()
        let plain = try HomeLinkTests.ask(.spoken, try third.plain(), &phone, &home)
        _ = try spoken.take(plain, to: third, phone: phone.phone, keys: phone.keys, now: Self.now)
        spoken.clear()
        _ = try spoken.take(plain, to: third, phone: phone.phone, keys: phone.keys, now: Self.now)
        #expect(spoken.lines.isEmpty)
    }

    @Test func forgetThatIsObeyed() throws {
        var (phone, home) = try Self.linked()
        try home.say("Tell me a joke", "One about a dinosaur.", room: "Kitchen", at: Self.now)
        try home.say("What's on telly tonight?", "A film at nine.", room: "Lounge", at: Self.now)
        var spoken = SpokenAtHome()
        spoken.setOn(true)
        _ = try Self.collect(&spoken, &phone, &home)
        home.extras.forgetLast(in: "Kitchen")
        let errand = spoken.next()
        _ = try spoken.take(try HomeLinkTests.ask(.spoken, try errand.plain(), &phone, &home), to: errand, phone: phone.phone, keys: phone.keys, now: Self.now)
        #expect(spoken.lines.map(\.room) == ["Lounge"] && spoken.forgot.count == 1)
        _ = try Self.collect(&spoken, &phone, &home)
        #expect(spoken.forgot.isEmpty)
        // Asked and forgotten before this phone ever came for it.
        try home.say("Spell dinosaur", "D, I, N.", room: "Kitchen", at: Self.now)
        home.extras.forgetLast(in: "Kitchen")
        _ = try Self.collect(&spoken, &phone, &home)
        #expect(spoken.lines.map(\.room) == ["Lounge"] && spoken.forgot.isEmpty)
    }

    @Test func itHasATimeLimitAndCanBeCleared() throws {
        var (phone, home) = try Self.linked()
        for days in [40.0, 20, 3, 0] { try home.say("Asked \(Int(days)) days ago", "Yes", room: "Kitchen", at: Self.now.addingTimeInterval(-days * 86_400)) }
        var spoken = SpokenAtHome()
        #expect(!spoken.isOn && spoken.keep == .month)
        spoken.setOn(true)
        _ = try Self.collect(&spoken, &phone, &home)
        // One already past its time is told to the home as got, and not kept.
        #expect(spoken.lines.count == 3 && home.extras.said.allSatisfy { $0.sealed.isEmpty })
        #expect(spoken.wouldGo(keeping: .week, now: Self.now) == 1)
        spoken.setKeep(.week, now: Self.now)
        #expect(spoken.lines.count == 2)
        spoken.purge(now: Self.now.addingTimeInterval(5 * 86_400))
        #expect(spoken.lines.count == 1)
        spoken.setOn(false)
        #expect(spoken.lines.isEmpty && !spoken.isOn)
        // A clock at home that is ahead doesn't keep one for longer.
        try home.say("From tomorrow", "Yes", room: "Kitchen", at: Self.now.addingTimeInterval(300))
        spoken.setOn(true)
        _ = try Self.collect(&spoken, &phone, &home)
        #expect(spoken.lines.last?.at == Self.now)
        let unread = try JSONDecoder().decode(SpokenAtHome.self, from: Data(#"{"isOn":true,"keep":"ages","lines":[{"id":1}]}"#.utf8))
        #expect(unread.isOn && unread.keep == .day && unread.lines.isEmpty)
    }

    /// Off to start with, only for an adult, only here, and gone with the link.
    @Test func whatWasAskedAloudStaysInThisVault() throws {
        var (phone, home) = try Self.linked()
        try home.say("CANARY question", "CANARY answer", room: "Kitchen", at: Self.now)
        phone.spoken.setOn(true)
        var spoken = phone.spoken
        _ = try Self.collect(&spoken, &phone, &home)
        phone.spoken = spoken
        var vault = Vault.fresh
        let robin = try vault.profiles.addProfile(named: "Robin"), percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.setHomeLink(phone)
        #expect(!vault.spokenAtHomeOn(shown: true))
        vault.profiles.owner = robin.id
        #expect(vault.spokenAtHomeOn(shown: true) && !vault.spokenAtHomeOn(shown: false))
        vault.profiles.owner = percy.id
        #expect(!vault.spokenAtHomeOn(shown: true))
        let key = VaultCrypto.newKey()
        let opened = try VaultCrypto.open(try VaultCrypto.seal(vault, key: key), key: key)
        #expect(opened.homeLink?.spoken.lines.map(\.question) == ["CANARY question"])
        // Not in a copy, on another device of theirs or outside the lock.
        #expect(vault.forAnotherDevice().homeLink == nil && Vault.fresh.restoring(vault).homeLink == nil)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains("CANARY"))
        vault.forgetHomeLink()
        #expect(!String(decoding: try JSONEncoder().encode(vault), as: UTF8.self).contains("CANARY"))
        // A link made before any of this still opens, with it off.
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(phone)) as? [String: Any])
        fields["spoken"] = nil
        let older = try JSONDecoder().decode(HomeLinkState.self, from: try JSONSerialization.data(withJSONObject: fields))
        #expect(!older.spoken.isOn && older.spoken.lines.isEmpty && older.phone == phone.phone)
    }

    /// No brain, notification, widget or learning names any of the four.
    @Test func nothingElseSeesThem() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Brain", "Sources/InglenookCore/Skills", "Sources/InglenookCore/Tools",
                                                             "Sources/InglenookCore/Connector", "Shared/Brain", "Widget", "Shared/Briefing", "Shared/Intents"])
        #expect(!files.isEmpty)
        for file in files {
            for word in ["HomeCharts", "HomeChart", "HomeStay", "SpokenAtHome", ".spoken.lines", "HomePin"] { #expect(!file.source.contains(word), "\(file.path) mentions \(word)") }
        }
        #expect(!ToolDescriptor.all.contains { $0.id.contains("chart") && $0.connector == .homeControl })
    }
}
