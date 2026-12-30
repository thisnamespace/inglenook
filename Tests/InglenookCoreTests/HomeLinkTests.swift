import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

/// The link with the family's Home Assistant: what goes, how it is sealed, where it may go, and what is done
/// with what comes back. Every name, key and address is invented.
@Suite("Home link")
struct HomeLinkTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    /// Wednesday 30 December 2026, 08:10 in London.
    static let now = Date(timeIntervalSince1970: 1_798_618_200)

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    static func event(_ id: String, _ title: String, _ start: Date, hours: Double = 1, allDay: Bool = false, in calendarID: String = "cal-family",
                      who: String? = nil) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(hours * 3_600), isAllDay: allDay, calendarID: calendarID,
                    calendarTitle: "Family", location: "CANARY-PLACE", notes: "CANARY-NOTES", person: who)
    }

    static func chore(_ id: String, _ title: String, due: Date?, who: String? = nil, list: String = "list-home", listTitle: String = "Home") -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: due, listID: list, listTitle: listTitle, person: who, repeats: .weekly)
    }

    static func seen(events: [FamilyEvent] = [], reminders: [FamilyReminder] = [], meals: MealBook = .empty, onlyMe: OnlyMe = .none,
                     readsReminders: Bool = true, now: Date = HomeLinkTests.now) -> HomeLinkSeen {
        HomeLinkSeen(events: events, reminders: reminders, meals: meals, onlyMe: onlyMe, readsCalendars: true, readsReminders: readsReminders,
                     now: now, calendar: calendar)
    }

    static let everything = HomeLinkChoices(calendars: ["cal-family"], meals: true, chores: true, shopping: true)

    static func hex(_ text: String) -> Data {
        let digits = Array(text)
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }

    /// A phone linked to a pretend home, with everything switched on.
    static func linked(at now: Date = HomeLinkTests.now) throws -> (phone: HomeLinkState, home: PretendHome) {
        var home = PretendHome(until: now.addingTimeInterval(300))
        let offer = try HomeLinkOffer.read(try home.offer(), now: now)
        let keys = HomeLinkKeys.make()
        let id = UUID().uuidString.lowercased()
        let ask = try HomeLinkAsk.link(code: offer.code, phoneName: "Robin's iPhone", keys: try keys.publicKeys())
        let message = try HomeLinkSeal.seal(ask, .toHome, kind: .link, phone: id, n: 1, at: now, to: offer.home, by: keys)
        let answer = try post(message, to: &home, now: now)
        let plain = try HomeLinkSeal.openAnswer(answer, to: message, from: offer.home, with: keys)
        let name = try HomeLinkAnswer.read(HomeLinkAnswer.Linked.self, from: plain).name
        var phone = HomeLinkState(phone: id, keys: keys, home: offer.home, address: offer.address, name: name ?? offer.name, linkedAt: now, counter: 1)
        phone.choose { $0 = everything }
        return (phone, home)
    }

    static func post(_ message: HomeLinkEnvelope, to home: inout PretendHome, now: Date) throws -> Data {
        let request = try HomeLink.request(message, to: home.address)
        let url = try #require(request.url), body = try #require(request.httpBody)
        return try home.answer(path: url.path, body: body, now: now)
    }

    /// One message and its answer, as the app does it.
    static func ask(_ kind: HomeLinkKind, _ plain: Data, _ phone: inout HomeLinkState, _ home: inout PretendHome, now: Date = HomeLinkTests.now) throws -> Data {
        let message = try HomeLinkSeal.seal(plain, .toHome, kind: kind, phone: phone.phone, n: phone.nextCounter(), at: now, to: phone.home, by: phone.keys)
        return try HomeLinkSeal.openAnswer(try post(message, to: &home, now: now), to: message, from: phone.home, with: phone.keys)
    }

    @discardableResult
    static func send(_ seen: HomeLinkSeen, _ phone: inout HomeLinkState, _ home: inout PretendHome) throws -> HomeLinkOutgoing {
        let message = phone.prepare(seen)
        phone.leaving(message)
        let answer = try ask(.fridge, try message.plain(), &phone, &home, now: seen.now)
        phone.answered(message, try HomeLinkAnswer.read(HomeLinkAnswer.Accepted.self, from: answer), at: seen.now)
        return message
    }

    static func changes(_ phone: inout HomeLinkState, _ home: inout PretendHome, now: Date = HomeLinkTests.now) throws -> HomeLinkChanges {
        try HomeLinkAnswer.read(HomeLinkChanges.self, from: try ask(.changes, try HomeLinkAsk.changes(since: phone.cursor), &phone, &home, now: now))
    }

    /// What would go next, with nothing noted.
    static func next(_ phone: HomeLinkState, _ seen: HomeLinkSeen) -> HomeLinkOutgoing {
        var phone = phone
        return phone.prepare(seen)
    }

    static func shoppingBook(_ names: String...) -> MealBook {
        var book = MealBook.empty
        for name in names { book.list.add(name, reason: .added(by: nil), at: now) }
        return book
    }

    // MARK: The same bytes on both sides

    @Test func theVectorsOpenAndAreSigned() throws {
        let V = HomeLinkVectors.self
        let home = HomeLinkKeys(seal: Self.hex(V.homeSealPrivate), sign: Self.hex(V.homeSignPrivate))
        let phone = HomeLinkKeys(seal: Self.hex(V.phoneSealPrivate), sign: Self.hex(V.phoneSignPrivate))
        let homePublic = try home.publicKeys(), phonePublic = try phone.publicKeys()
        #expect(homePublic.seal == Self.hex(V.homeSealPublic) && homePublic.sign == Self.hex(V.homeSignPublic))
        #expect(phonePublic.seal == Self.hex(V.phoneSealPublic) && phonePublic.sign == Self.hex(V.phoneSignPublic))
        func envelope(_ text: String) throws -> HomeLinkEnvelope { try JSONDecoder().decode(HomeLinkEnvelope.self, from: Data(text.utf8)) }

        let link = try envelope(V.linkEnvelope), fridge = try envelope(V.fridgeEnvelope), changes = try envelope(V.changesEnvelope)
        #expect(HomeLinkSeal.header(.toHome, kind: .link, phone: link.phone, n: link.n, t: link.t) == Data(V.linkHeader.utf8))
        #expect(HomeLinkSeal.header(.toPhone, kind: .changes, phone: changes.phone, n: changes.n, t: changes.t) == Data(V.changesHeader.utf8))
        #expect(try HomeLinkSeal.open(link, .toHome, from: phonePublic, with: home) == Data(V.linkPlain.utf8))
        #expect(try HomeLinkSeal.open(fridge, .toHome, from: phonePublic, with: home) == Data(V.fridgePlain.utf8))
        #expect(try HomeLinkSeal.open(changes, .toPhone, from: homePublic, with: phone) == Data(V.changesPlain.utf8))

        let control = try envelope(V.controlEnvelope), secure = try envelope(V.secureEnvelope)
        #expect(HomeLinkSeal.header(.toHome, kind: .secure, phone: secure.phone, n: secure.n, t: secure.t) == Data(V.secureHeader.utf8))
        #expect(try HomeLinkSeal.open(control, .toHome, from: phonePublic, with: home) == Data(V.controlPlain.utf8))
        #expect(try HomeLinkSeal.open(secure, .toHome, from: phonePublic, with: home) == Data(V.securePlain.utf8))
        let change = try JSONDecoder().decode(HomeControlAsk.Control.self, from: Data(V.controlPlain.utf8))
        #expect(change.do.map(\.act) == ["off", "temperature"] && change.do.last?.to == "20.5")
        let unlock = try JSONDecoder().decode(HomeControlAsk.Secure.self, from: Data(V.securePlain.utf8))
        #expect(unlock.act == .unlock && unlock.checked == "biometric" && unlock.checkedAt == "2026-12-30T18:05:02Z")

        // What each holds reads as this version writes it.
        let offer = try HomeLinkOffer.read(V.code, now: Date(timeIntervalSince1970: 1_798_617_600))
        #expect(offer.name == "Seaview" && offer.address == "http://homeassistant.local:8123" && offer.home == homePublic)
        let read = try JSONDecoder().decode(HomeLinkFridge.self, from: Data(V.fridgePlain.utf8))
        #expect(read.events.first?.id == HomeLinkSeal.id("event", "event-1|2026-12-30"))
        #expect(read.chores.first?.id == HomeLinkSeal.id("chore", "chore-1"))
        #expect(read.shopping.map(\.gone) == [nil, true])
        let back = try JSONDecoder().decode(HomeLinkChanges.self, from: Data(V.changesPlain.utf8))
        #expect(back.changes.map(\.what) == ["shopping.tick", "chore.tick", "shopping.add"] && back.last == 43 && !back.more)
    }

    // MARK: Sealing

    @Test func onlyTheOtherSideOpensIt() throws {
        let phone = HomeLinkKeys.make(), home = HomeLinkKeys.make(), stranger = HomeLinkKeys.make()
        let id = UUID().uuidString.lowercased()
        let sealed = try HomeLinkSeal.seal(Data("CANARY".utf8), .toHome, kind: .fridge, phone: id, n: 3, at: Self.now, to: try home.publicKeys(), by: phone)
        let phonePublic = try phone.publicKeys(), strangerPublic = try stranger.publicKeys()
        #expect(try HomeLinkSeal.open(sealed, .toHome, from: phonePublic, with: home) == Data("CANARY".utf8))
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.open(sealed, .toHome, from: phonePublic, with: stranger) }
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.open(sealed, .toHome, from: strangerPublic, with: home) }
        // The other way round is another message.
        #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.open(sealed, .toPhone, from: phonePublic, with: home) }
        let text = String(decoding: try JSONEncoder().encode(sealed), as: UTF8.self)
        #expect(!text.contains("CANARY"))
    }

    @Test func aChangeAnywhereIsRefused() throws {
        let phone = HomeLinkKeys.make(), home = HomeLinkKeys.make()
        let phonePublic = try phone.publicKeys(), homePublic = try home.publicKeys()
        let good = try HomeLinkSeal.seal(Data("milk".utf8), .toHome, kind: .fridge, phone: UUID().uuidString.lowercased(), n: 3, at: Self.now, to: homePublic, by: phone)
        var changed: [HomeLinkEnvelope] = []
        var next = good
        next.n = 4
        changed.append(next)
        next = good
        next.kind = .leave
        changed.append(next)
        next = good
        next.t = HomeLink.stamp(Self.now.addingTimeInterval(60))
        changed.append(next)
        next = good
        next.phone = UUID().uuidString.lowercased()
        changed.append(next)
        next = good
        next.v = 2
        changed.append(next)
        var box = try #require(HomeLinkSeal.data(good.box))
        box[box.startIndex + 40] ^= 1
        next = good
        next.box = HomeLinkSeal.text(box)
        changed.append(next)
        next = good
        next.sig = HomeLinkSeal.text(Data(repeating: 7, count: 64))
        changed.append(next)
        // The unsealing alone holds the header too, whatever is done with the signature.
        for message in changed {
            #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.open(message, .toHome, from: phonePublic, with: home) }
        }
        for message in changed.prefix(4) {
            #expect(throws: HomeLinkError.cannotOpen) { try HomeLinkSeal.unseal(message, .toHome, with: home) }
        }
    }

    @Test func aMessageSentAgainIsRefusedAndSoIsAnOldAnswer() throws {
        var (phone, home) = try Self.linked()
        let ask = try HomeLinkAsk.changes(since: 0)
        let first = try HomeLinkSeal.seal(ask, .toHome, kind: .changes, phone: phone.phone, n: phone.nextCounter(), at: Self.now, to: phone.home, by: phone.keys)
        let answer = try Self.post(first, to: &home, now: Self.now)
        #expect(throws: BrainError.provider(status: 409, message: #"{"error":"counter","last":2}"#)) { try Self.post(first, to: &home, now: Self.now) }
        // The first answer can't stand in for the next one's.
        let second = try HomeLinkSeal.seal(ask, .toHome, kind: .changes, phone: phone.phone, n: phone.nextCounter(), at: Self.now, to: phone.home, by: phone.keys)
        #expect(throws: HomeLinkError.notTheAnswer) { try HomeLinkSeal.openAnswer(answer, to: second, from: phone.home, with: phone.keys) }
    }

    @Test func theCounterCatchesUpButNotFar() throws {
        var (phone, _) = try Self.linked()
        #expect(phone.counter == 1)
        let second = phone.nextCounter(), close = phone.catchUp(to: 40), after = phone.nextCounter()
        #expect(second == 2 && close && after == 41)
        let far = phone.catchUp(to: 1_000_000)
        #expect(!far && phone.counter == 41)
        let back = phone.catchUp(to: 3)
        #expect(!back)
    }

    // MARK: Linking

    @Test func aCodeWorksOnceAndForFiveMinutes() throws {
        var home = PretendHome(until: Self.now.addingTimeInterval(300))
        let text = try home.offer()
        #expect(throws: HomeLinkOffer.Problem.ended) { try HomeLinkOffer.read(text, now: Self.now.addingTimeInterval(301)) }
        let offer = try HomeLinkOffer.read("  \(text)\n", now: Self.now)
        func link(_ id: String, _ keys: HomeLinkKeys, n: Int) throws -> Data {
            let ask = try HomeLinkAsk.link(code: offer.code, phoneName: "Phone", keys: try keys.publicKeys())
            return try Self.post(try HomeLinkSeal.seal(ask, .toHome, kind: .link, phone: id, n: n, at: Self.now, to: offer.home, by: keys), to: &home, now: Self.now)
        }
        let mine = HomeLinkKeys.make(), id = UUID().uuidString.lowercased()
        _ = try link(id, mine, n: 1)
        // The answer was lost: the same phone may ask again. Another may not.
        _ = try link(id, mine, n: 2)
        let used = BrainError.provider(status: 403, message: #"{"error":"code_ended"}"#)
        #expect(throws: used) { try link(UUID().uuidString.lowercased(), .make(), n: 1) }
        #expect(throws: used) { try link(id, .make(), n: 3) }
        #expect(home.phones.count == 1)
        #expect(HomeLinkRefusal.read(used)?.code == .codeEnded)
    }

    @Test func aCodeFromAnywhereElseIsRefused() throws {
        let home = PretendHome(until: Self.now.addingTimeInterval(300))
        for text in ["", "https://example.com", "{}", #"{"inglenook":"something-else","v":1}"#, String(repeating: "x", count: 5_000)] {
            #expect(throws: HomeLinkOffer.Problem.notACode) { try HomeLinkOffer.read(text, now: Self.now) }
        }
        let good = try home.offer()
        #expect(throws: HomeLinkOffer.Problem.newer) { try HomeLinkOffer.read(good.replacingOccurrences(of: #""v":1"#, with: #""v":2"#), now: Self.now) }
        #expect(throws: HomeLinkOffer.Problem.notAtHome) {
            try HomeLinkOffer.read(good.replacingOccurrences(of: "homeassistant.local", with: "home.example.com"), now: Self.now)
        }
        // A field this version doesn't know is passed over.
        let more = good.replacingOccurrences(of: #""v":1"#, with: #""v":1,"also":["x"]"#)
        #expect(try HomeLinkOffer.read(more, now: Self.now).name == "Seaview")
    }

    /// Someone else may have used it first, and Home Assistant is then asking about their phone.
    @Test func aCodeSomeoneElseUsedSaysToChooseNo() {
        #expect(HomeLinkRefusal(code: .codeEnded).message.hasSuffix("If you've only just made this code, choose No in Home Assistant."))
    }

    /// Home Assistant asks whether the phone says it is linked, so it says so only for the home's own signed answer.
    @Test func itIsLinkedOnlyByTheHomesOwnAnswer() throws {
        var home = PretendHome(until: Self.now.addingTimeInterval(300))
        let offer = try HomeLinkOffer.read(try home.offer(), now: Self.now)
        let keys = HomeLinkKeys.make(), id = UUID().uuidString.lowercased()
        let ask = try HomeLinkAsk.link(code: offer.code, phoneName: "Robin's iPhone", keys: try keys.publicKeys())
        let message = try HomeLinkSeal.seal(ask, .toHome, kind: .link, phone: id, n: 3, at: Self.now, to: offer.home, by: keys)
        func link(_ answer: Data) throws -> HomeLinkState { try .linked(by: answer, to: message, offer: offer, keys: keys, at: Self.now) }

        let good = try Self.post(message, to: &home, now: Self.now)
        let linked = try link(good)
        #expect(linked.phone == id && linked.name == "Seaview" && linked.counter == 3 && linked.choices.isEmpty)

        // Sealed to this phone, as anyone who saw its public key could, but signed by someone else.
        let stranger = HomeLinkKeys.make(), plain = Data(#"{"name":"Seaview"}"#.utf8)
        func answer(n: Int = 3, by signer: HomeLinkKeys, to other: HomeLinkPublicKeys) throws -> Data {
            try HomeLink.json().encode(try HomeLinkSeal.seal(plain, .toPhone, kind: .link, phone: id, n: n, at: Self.now, to: other, by: signer))
        }
        let mine = try keys.publicKeys()
        let forged = try answer(by: stranger, to: mine)
        #expect(throws: HomeLinkError.cannotOpen) { try link(forged) }
        // Signed by the home, and for another phone's key or another message.
        let elsewhere = try answer(by: home.keys, to: try stranger.publicKeys())
        #expect(throws: HomeLinkError.cannotOpen) { try link(elsewhere) }
        let older = try answer(n: 2, by: home.keys, to: mine)
        #expect(throws: HomeLinkError.notTheAnswer) { try link(older) }
        #expect(throws: HomeLinkError.unreadable) { try link(plain) }
        var changed = try JSONDecoder().decode(HomeLinkEnvelope.self, from: good)
        changed.t = "2026-12-30T08:10:01Z"
        let moved = try HomeLink.json().encode(changed)
        #expect(throws: HomeLinkError.cannotOpen) { try link(moved) }
    }

    /// After linking, the home waits for a yes from whoever looks after it. That isn't a refusal, and nothing is lost.
    @Test func untilTheYesItSaysItIsWaiting() throws {
        var (phone, home) = try Self.linked()
        home.saidYes = false
        home.happen("shopping.tick", "milk", at: Self.now)
        #expect(phone.mayWaitForYes(now: Self.now) && phone.waitingWords.hasPrefix("This phone is linked to Seaview."))
        let off = try HomeLinkAnswer.read(HomeThings.self, from: try Self.ask(.things, HomeControlAsk.things(), &phone, &home))
        phone.heard(off)
        let waiting = HomeThings.offWords(for: phone, now: Self.now)
        #expect(!off.on && waiting.contains("waiting for a yes") && !waiting.contains("doesn't let"))
        let none = try Self.changes(&phone, &home)
        #expect(none.changes.isEmpty)
        // Even if the home gives its highest number with the empty list, the tick isn't passed over.
        phone.moveOn(past: [], last: 1)
        #expect(phone.cursor == 0 && phone.mayWaitForYes(now: Self.now))

        home.saidYes = true
        let some = try Self.changes(&phone, &home)
        #expect(some.changes.map(\.number) == [1])
        phone.deal(with: [1])
        phone.moveOn(past: some.changes.map(\.number), last: some.last)
        #expect(phone.cursor == 1 && !phone.mayWaitForYes(now: Self.now))
        #expect(HomeThings.offWords(for: phone, now: Self.now).contains("doesn't let this phone"))

        // Being let control something shows it too, and it never waits for more than a day or once it is refused.
        var other = try Self.linked().phone
        other.heard(HomeControlTests.home)
        #expect(!other.mayWaitForYes(now: Self.now))
        var last = try Self.linked().phone
        #expect(!last.mayWaitForYes(now: Self.now.addingTimeInterval(25 * 3_600)))
        last.isRefused = true
        #expect(!last.mayWaitForYes(now: Self.now))
    }

    // MARK: Only at home

    @Test(arguments: ["http://100.64.0.10:8123", "https://100.127.255.254", "http://100.100.1.1:8123/"])
    func aTailscaleAddressIsTakenAsTheSecond(text: String) throws {
        let home = PretendHome(away: text, until: Self.now.addingTimeInterval(300))
        let offer = try HomeLinkOffer.read(try home.offer(), now: Self.now)
        #expect(offer.address == "http://homeassistant.local:8123" && offer.away == HomeLink.address(text) && offer.away != nil)
        #expect(HomeLink.networkGuard(for: offer.address, away: offer.away).allowedHosts.count == 2)
    }

    @Test(arguments: ["http://192.168.1.20:8123", "http://homeassistant.local:8123", "http://100.64.0.1.local", "http://100.63.0.1", "http://100.128.0.1",
                      "http://100.64.0.1/path", "http://100.64.0.1@example.com", "http://example.com", "http://server.tail1234.ts.net", "100.64.0.1", ""])
    func nothingElseIsTakenAsTheSecond(text: String) throws {
        #expect(HomeLink.awayAddress(text) == nil)
        let home = PretendHome(away: text, until: Self.now.addingTimeInterval(300))
        let code = try home.offer()
        #expect(throws: HomeLinkOffer.Problem.notAtHome) { try HomeLinkOffer.read(code, now: Self.now) }
        #expect(HomeLink.networkGuard(for: "http://192.168.1.20:8123", away: text).allowedHosts == ["192.168.1.20"])
    }

    @Test func aLinkWithTwoAddressesMayReachThoseTwoOnly() throws {
        let (old, _) = try Self.linked()
        #expect(old.away == nil && HomeLink.order(old.address, away: old.away, missedAt: Self.now, now: Self.now) == [old.address])
        let phone = HomeLinkState(phone: old.phone, keys: old.keys, home: old.home, address: old.address, away: "http://100.64.0.10:8123", name: "Seaview",
                                  linkedAt: Self.now, counter: 1)
        var vault = Vault.fresh
        vault.setHomeLink(phone)
        #expect(vault.homeLinkGuard(shown: true).allowedHosts == ["homeassistant.local", "100.64.0.10"])
        #expect(vault.homeLinkGuard(shown: false).allowedHosts.isEmpty && vault.networkGuard.allowedHosts.isEmpty)
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(phone)) as? [String: Any])
        #expect(try JSONDecoder().decode(HomeLinkState.self, from: try JSONSerialization.data(withJSONObject: fields)) == phone)
        // Kept by an older version, and one that was changed to lead elsewhere.
        for kept in [nil, "http://203.0.113.9"] as [String?] {
            fields["away"] = kept
            let read = try JSONDecoder().decode(HomeLinkState.self, from: try JSONSerialization.data(withJSONObject: fields))
            #expect(read.away == nil && read.address == phone.address && read.keys == phone.keys)
        }
        // The first address first, unless it was missed a moment ago.
        let both = [phone.address, "http://100.64.0.10:8123"]
        func order(_ missed: TimeInterval?) -> [String] {
            HomeLink.order(phone.address, away: phone.away, missedAt: missed.map { Self.now.addingTimeInterval(-$0) }, now: Self.now)
        }
        #expect(order(nil) == both && order(60) == both.reversed() && order(301) == both && order(-60) == both)
    }

    // MARK: One message, two addresses

    static let noConnection = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost)
    static let timedOut = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)

    /// The first address took it and the answer was lost. The same message at the second is refused, not done again.
    @Test func oneMessageIsNeverDoneTwice() throws {
        var (phone, home) = try HomeControlTests.linked()
        let play = try HomeCommand.make(.next, for: HomeControlTests.thing("m1"))
        let message = try HomeLinkSeal.seal(try HomeControlAsk.control([play], in: HomeControlTests.home), .toHome, kind: .control, phone: phone.phone,
                                            n: phone.nextCounter(), at: Self.now, to: phone.home, by: phone.keys)
        var tries = HomeLinkTries(["http://192.168.1.20:8123", "http://100.64.0.10:8123"])
        #expect(tries.next == "http://192.168.1.20:8123")
        _ = try Self.post(message, to: &home, now: Self.now)
        try tries.failed(Self.timedOut)
        #expect(tries.next == "http://100.64.0.10:8123")
        do {
            _ = try Self.post(message, to: &home, now: Self.now)
            Issue.record("The home took one message twice.")
        } catch {
            #expect(HomeLinkRefusal.read(error)?.code == .counter)
            // Not a refusal to catch up with, which would seal it afresh and send it again.
            #expect(throws: HomeLinkError.mayHaveArrived) { try tries.failed(error) }
        }
        #expect(tries.next == nil)
        #expect(HomeLink.words(for: HomeLinkError.mayHaveArrived, during: .change).contains("couldn't be confirmed"))
    }

    @Test func whatMayHaveArrivedIsNotForgotten() throws {
        let two = ["http://192.168.1.20:8123", "http://100.64.0.10:8123"]
        func end(_ first: NSError, _ second: NSError) throws -> Int {
            var tries = HomeLinkTries(two)
            try tries.failed(first)
            do { try tries.failed(second) } catch { return (error as NSError).code }
            return 0
        }
        #expect(try end(Self.timedOut, Self.noConnection) == NSURLErrorTimedOut)
        #expect(try end(Self.noConnection, Self.timedOut) == NSURLErrorTimedOut)
        #expect(try end(Self.noConnection, Self.noConnection) == NSURLErrorCannotConnectToHost)
        // The home's own refusal ends it: the other address is the same home.
        var refused = HomeLinkTries(two)
        let no = BrainError.provider(status: 403, message: #"{"error":"not_allowed"}"#)
        #expect(throws: no) { try refused.failed(no) }
        #expect(refused.next == nil)
        // Its count was behind and nothing had gone before, so that is still caught up with.
        var behind = HomeLinkTries(two)
        try behind.failed(Self.noConnection)
        let counter = BrainError.provider(status: 409, message: #"{"error":"counter","last":12}"#)
        #expect(throws: counter) { try behind.failed(counter) }
        // Another device at that address on someone else's network isn't the home, so the second is tried.
        var cafe = HomeLinkTries(two)
        try cafe.failed(BrainError.provider(status: 404, message: "<html>Not found</html>"))
        #expect(cafe.next == two[1])
        var alone = HomeLinkTries([two[0]])
        #expect(throws: (any Error).self) { try alone.failed(Self.timedOut) }
    }

    @Test(arguments: ["http://homeassistant.local:8123", "https://homeassistant.local", "http://192.168.1.20:8123", "http://10.0.0.4:8123",
                      "http://172.16.0.9", "http://172.31.255.1", "http://169.254.3.3:8123", "http://100.64.0.1:8123", "http://100.127.255.254:8123/"])
    func anAddressAtHomeIsTaken(text: String) throws {
        let address = try #require(HomeLink.address(text))
        #expect(!address.hasSuffix("/"))
        #expect(HomeLink.networkGuard(for: text).allowedHosts.count == 1)
    }

    @Test(arguments: ["http://example.com", "https://home.example.com:8123", "http://8.8.8.8:8123", "http://203.0.113.9:8123", "http://100.63.255.255",
                      "http://100.128.0.1", "http://172.32.0.1", "http://172.15.0.1", "http://192.169.1.1", "http://192.168.1.20.example.com",
                      "http://010.0.0.1", "http://3232235796", "http://user@192.168.1.20", "http://192.168.1.20@example.com", "http://homeassistant.local.example.com",
                      "http://.local", "http://homeassistant", "http://localhost:8123", "http://127.0.0.1:8123", "http://server.tail1234.ts.net",
                      "ftp://192.168.1.20", "192.168.1.20:8123", "http://192.168.1.20/path", "http://192.168.1.20?x=1", "http://[fe80::1]", ""])
    func anAddressAnywhereElseIsNot(text: String) throws {
        #expect(HomeLink.address(text) == nil)
        #expect(HomeLink.networkGuard(for: text).allowedHosts.isEmpty)
        let envelope = HomeLinkEnvelope(v: 1, kind: .fridge, phone: UUID().uuidString, n: 1, t: "2026-12-30T08:10:00Z", box: "AA", sig: "AA")
        #expect(throws: HomeLinkError.notAtHome) { try HomeLink.request(envelope, to: text) }
    }

    @Test func onlyTheLinkedHomeIsAllowedAndOnlyWhileItIsOn() throws {
        var vault = Vault.fresh
        #expect(!vault.homeLinkOn(shown: true) && vault.homeLinkGuard(shown: true).allowedHosts.isEmpty)
        vault.setHomeLink(try Self.linked().phone)
        #expect(vault.homeLinkGuard(shown: true).allowedHosts == ["homeassistant.local"])
        // Hidden in a normal build, and its host is never one the rest of Inglenook may reach.
        #expect(vault.homeLinkGuard(shown: false).allowedHosts.isEmpty)
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        vault.policy.set(.off, for: .homeLink)
        #expect(vault.homeLinkGuard(shown: true).allowedHosts.isEmpty)
        vault.setHomeLink(try Self.linked().phone)
        vault.forgetHomeLink()
        #expect(vault.homeLink == nil && vault.homeLinkGuard(shown: true).allowedHosts.isEmpty)
    }

    // MARK: What goes

    @Test func onlyWhatWasPickedGoes() throws {
        var (phone, _) = try Self.linked()
        var book = Self.shoppingBook("2 pints of milk")
        let robin = UUID()
        book.plan.set([Dish(title: "Cottage pie", eaters: [robin], swaps: [DishSwap(eaters: [robin], title: "CANARY-SWAP")])], on: "2026-12-30", at: .dinner)
        book.plan.set([Dish(title: "Too far off", eaters: [])], on: "2027-01-06", at: .dinner)
        let events = [Self.event("e1", "Swimming lesson", Self.at(30, 16), who: "Percy"),
                      Self.event("e2", "CANARY-OTHER", Self.at(30, 17), in: "cal-work"),
                      Self.event("e3", "Too far off", Self.at(6, 9, month: 1, year: 2027)),
                      Self.event("e4", "Farmers' market", Self.at(31, 0), hours: 24, allDay: true)]
        let reminders = [Self.chore("r1", "Feed the fish", due: Self.at(30, 0), who: "Percy"),
                         FamilyReminder(id: "r2", title: "CANARY-ONE-OFF", listID: "list-home"),
                         Self.chore("r3", "CANARY-COUNCIL-TAX", due: Self.at(30, 0), listTitle: "Bills and renewals")]
        let seen = Self.seen(events: events, reminders: reminders, meals: book)

        let message = phone.prepare(seen)
        let fridge = message.fridge
        #expect(fridge.parts == [.events, .meals, .chores, .shopping])
        #expect(fridge.events.map(\.title) == ["Swimming lesson", "Farmers' market"])
        #expect(fridge.events[0].start == "2026-12-30T16:00:00Z" && fridge.events[0].end == "2026-12-30T17:00:00Z" && fridge.events[0].who == ["Percy"])
        #expect(fridge.events[1].allDay && fridge.events[1].start == "2026-12-31" && fridge.events[1].end == "2027-01-01")
        #expect(fridge.meals == [.init(day: "2026-12-30", slot: "dinner", title: "Cottage pie")])
        #expect(fridge.chores.map(\.title) == ["Feed the fish"] && fridge.chores[0].due == "2026-12-30" && fridge.chores[0].who == "Percy")
        #expect(fridge.shopping.map(\.done) == [false])
        let text = String(decoding: try message.plain(), as: UTF8.self)
        #expect(!text.contains("CANARY"))
        // Neither the calendar's own identifiers nor the reminder's.
        for id in ["\"e1\"", "\"r1\"", "cal-family", "list-home", robin.uuidString] { #expect(!text.contains(id)) }
        #expect(message.readable().contains("Swimming lesson"))

        // Nothing chosen, nothing in it.
        phone.choose { $0 = HomeLinkChoices() }
        let empty = phone.prepare(seen)
        #expect(empty.fridge == HomeLinkFridge(parts: [], events: [], meals: [], chores: [], shopping: []))
    }

    @Test(arguments: ["Flight to Lisbon", "Holiday in Spain", "Hotel check-in", "Weekend away", "Camping", "Night away", "Airport", "Staying with Gran", "Trip to the coast"])
    func aTripByItsWordsStaysOff(title: String) throws {
        var (phone, _) = try Self.linked()
        let message = phone.prepare(Self.seen(events: [Self.event("e1", title, Self.at(31, 9))]))
        #expect(message.fridge.events.isEmpty && message.leftOut == 1)
    }

    @Test func anythingOvernightStaysOff() throws {
        var (phone, _) = try Self.linked()
        let events = [Self.event("e1", "Cornwall", Self.at(31, 0), hours: 72, allDay: true),
                      Self.event("e2", "Cousins", Self.at(31, 17), hours: 22),
                      // Neither of these is a night away.
                      Self.event("e3", "Party", Self.at(31, 20), hours: 5),
                      Self.event("e4", "Bank holiday", Self.at(1, 0, month: 1, year: 2027), hours: 24, allDay: true)]
        let message = phone.prepare(Self.seen(events: events))
        #expect(message.fridge.events.map(\.title) == ["Party", "Bank holiday"])
        #expect(message.leftOut == 2)
        #expect(!String(decoding: try message.plain(), as: UTF8.self).contains("Cornwall"))
    }

    /// The earlier dish a meal is made from, as Meals says it, and only while Meals is sent.
    @Test func aMealSaysWhatItUses() throws {
        var (phone, _) = try Self.linked()
        var book = MealBook(recipes: [])
        let roast = Dish(title: "Roast chicken", eaters: []), long = Dish(title: "Slow roast shoulder of lamb with rosemary and garlic", eaters: [])
        book.plan.add(roast, on: "2026-12-30", at: .dinner)
        book.plan.add(Dish(title: "Chicken curry", eaters: [], madeFrom: roast.id), on: "2026-12-31", at: .dinner)
        book.plan.add(long, on: "2026-12-31", at: .lunch)
        book.plan.add(Dish(title: long.title, eaters: [], leftoverOf: long.id), on: "2027-01-01", at: .dinner)
        // With Use what we have off, Meals has no such line, so nothing goes.
        #expect(phone.prepare(Self.seen(meals: book)).fridge.meals.allSatisfy { $0.uses == nil })
        book.useWhatWeHave(now: Self.now, calendar: Self.calendar)
        let message = phone.prepare(Self.seen(meals: book))
        #expect(message.fridge.meals.map(\.uses) == [nil, nil, "Wednesday's roast chicken", "Thursday's slow roast shoulder of lamb"])
        #expect(message.fridge.meals.allSatisfy { ($0.uses?.unicodeScalars.count ?? 0) <= 40 })
        // It is in what the person can read first, and a meal with none has no such field.
        let text = message.readable()
        #expect(text.contains("Wednesday's roast chicken") && text.components(separatedBy: "\"uses\"").count == 3)
        phone.choose { $0.meals = false }
        let without = phone.prepare(Self.seen(meals: book))
        #expect(without.fridge.meals.isEmpty && !without.readable().contains("roast"))
    }

    @Test func onlyMeNeverGoes() throws {
        var (phone, _) = try Self.linked()
        phone.choose { $0.calendars = ["cal-family", "cal-private"] }
        var book = Self.shoppingBook("Milk", "CANARY present")
        let present = try #require(book.list.items.last)
        book.list.tick(present.id, false)
        let onlyMe = OnlyMe(calendars: ["cal-private", "list-private"], marks: [OnlyMeMark(kind: .listItem, itemID: present.id.uuidString)])
        // One event in both calendars goes as the shared one's.
        var both = Self.event("e2", "Dentist", Self.at(30, 9), who: "Sam")
        both.copies = [CalendarCopy(id: "p2", calendarID: "cal-private", calendarTitle: "Private", person: "CANARY-NAME"),
                       CalendarCopy(id: "e2", calendarID: "cal-family", calendarTitle: "Family", person: "Sam")]
        let seen = Self.seen(events: [Self.event("e1", "CANARY party", Self.at(30, 12), in: "cal-private"), both],
                             reminders: [Self.chore("r1", "CANARY chore", due: Self.at(30, 0), list: "list-private")], meals: book, onlyMe: onlyMe)
        let message = phone.prepare(seen)
        #expect(!String(decoding: try message.plain(), as: UTF8.self).contains("CANARY"))
        #expect(message.fridge.events.map(\.who) == [["Sam"]] && message.fridge.chores.isEmpty)
        #expect(message.fridge.shopping.map(\.id) == ["milk"])
        // Nothing says that something was left out.
        #expect(message.leftOut == 0)
    }

    @Test func aCancelledOrDeclinedEventStaysOff() throws {
        var (phone, _) = try Self.linked()
        var off = Self.event("e1", "Choir", Self.at(30, 19))
        off.cancelled = true
        var no = Self.event("e2", "Quiz", Self.at(30, 20))
        no.declined = true
        #expect(Self.next(phone, Self.seen(events: [off, no])).fridge.events.isEmpty)
    }

    @Test func aVeryLongWeekStillFits() throws {
        var (phone, _) = try Self.linked()
        let long = String(repeating: "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}", count: 400)
        let events = (0..<400).map { Self.event("e\($0)", long, Self.at(30, 9).addingTimeInterval(Double($0) * 60), who: long) }
        let message = phone.prepare(Self.seen(events: events))
        let plain = try message.plain()
        #expect(plain.count <= HomeLink.maxPlain)
        let sealed = try HomeLinkSeal.seal(plain, .toHome, kind: .fridge, phone: phone.phone, n: 2, at: Self.now, to: phone.home, by: phone.keys)
        let body = try #require(try HomeLink.request(sealed, to: phone.address).httpBody)
        #expect(body.count <= HomeLink.maxBody)
    }

    // MARK: Chores and shopping go as single changes

    @Test func onlyWhatChangedGoesAgain() throws {
        var (phone, home) = try Self.linked()
        var book = Self.shoppingBook("Milk", "Bread")
        try Self.send(Self.seen(meals: book), &phone, &home)
        #expect(home.lines.keys.sorted() == ["bread", "milk"])
        #expect(!Self.next(phone, Self.seen(meals: book)).isDue)

        // Ticked here: that line alone goes, with its own time.
        let milk = try #require(book.list.items.first)
        book.list.tick(milk.id)
        let later = Self.now.addingTimeInterval(60)
        let ticked = phone.prepare(Self.seen(meals: book, now: later))
        #expect(ticked.isDue && ticked.fridge.shopping.map(\.id) == ["milk"] && ticked.fridge.shopping.first?.done == true)
        #expect(ticked.fridge.shopping.first?.at == HomeLink.stamp(later))

        // No answer came: it is still waiting an hour later, with the time it changed and not the time it went.
        let again = try Self.send(Self.seen(meals: book, now: Self.now.addingTimeInterval(3_600)), &phone, &home)
        #expect(again.fridge.shopping.first?.at == HomeLink.stamp(later))
        #expect(home.lines["milk"]?.done == true)

        // Cleared from the list: the home is told it has gone, once.
        book.list.removeTicked()
        let cleared = try Self.send(Self.seen(meals: book, now: Self.now.addingTimeInterval(3_700)), &phone, &home)
        #expect(cleared.fridge.shopping.map(\.gone) == [true])
        #expect(home.lines.keys.sorted() == ["bread"])
        #expect(Self.next(phone, Self.seen(meals: book, now: Self.now.addingTimeInterval(3_700))).fridge.shopping.isEmpty)
    }

    @Test func aQuietDayStillSaysHello() throws {
        var (phone, home) = try Self.linked()
        try Self.send(Self.seen(), &phone, &home)
        #expect(!Self.next(phone, Self.seen(now: Self.now.addingTimeInterval(3_600))).isDue)
        #expect(Self.next(phone, Self.seen(now: Self.now.addingTimeInterval(13 * 3_600))).isDue)
        #expect(phone.lastSent == Self.now)
    }

    @Test func aPartSwitchedOffIsNoLongerNamed() throws {
        var (phone, home) = try Self.linked()
        let book = Self.shoppingBook("Milk")
        try Self.send(Self.seen(meals: book), &phone, &home)
        phone.choose { $0.shopping = false }
        let message = try Self.send(Self.seen(meals: book), &phone, &home)
        #expect(!message.fridge.parts.contains(.shopping) && message.fridge.shopping.isEmpty && home.lines.isEmpty)
        // On again, it all goes afresh.
        phone.choose { $0.shopping = true }
        #expect(Self.next(phone, Self.seen(meals: book)).fridge.shopping.map(\.id) == ["milk"])
    }

    @Test func theHomeCanAskForItAllAgain() throws {
        var (phone, home) = try Self.linked()
        let book = Self.shoppingBook("Milk")
        try Self.send(Self.seen(meals: book), &phone, &home)
        home.again = [.shopping]
        phone.choose { $0.meals = false }
        try Self.send(Self.seen(meals: book), &phone, &home)
        #expect(phone.hasMore)
        #expect(Self.next(phone, Self.seen(meals: book)).fridge.shopping.map(\.id) == ["milk"])
    }

    // MARK: Ticked off at home

    @Test func ticksAtHomeAreTakenInAndNotToldBack() throws {
        var (phone, home) = try Self.linked()
        var vault = Vault.fresh
        vault.meals = Self.shoppingBook("Milk", "Bread")
        let fish = Self.chore("r1", "Feed the fish", due: Self.at(30, 0), who: "Percy")
        try Self.send(Self.seen(reminders: [fish], meals: vault.meals), &phone, &home)
        home.happen("shopping.tick", "milk", at: Self.now.addingTimeInterval(60))
        home.happen("chore.tick", HomeLinkSeal.id("chore", "r1"), at: Self.now.addingTimeInterval(61), day: "2026-12-30")
        home.happen("chore.dance", "x", at: Self.now.addingTimeInterval(62))

        let later = Self.now.addingTimeInterval(120)
        let answer = try Self.changes(&phone, &home, now: later)
        let seen = Self.seen(reminders: [fish], meals: vault.meals, now: later)
        let plan = phone.plan(for: answer.changes, seen: seen, mayTickChores: true)
        #expect(plan.tickItems == [vault.meals.list.items[0].id] && plan.tickChores.map(\.reminder.id) == ["r1"])
        #expect(plan.questions.isEmpty && plan.handled == [1, 2, 3])
        vault.setHomeLink(phone)
        vault.tick(plan)
        vault.homeLink?.deal(with: plan.handled)
        vault.homeLink?.moveOn(past: answer.changes.map(\.number), last: answer.last)
        #expect(vault.meals.list.items.map(\.ticked) == [true, false] && vault.homeLink?.cursor == 3)
        var after = try #require(vault.homeLink)
        #expect(Self.next(after, Self.seen(reminders: [fish], meals: vault.meals, now: later)).fridge.shopping.isEmpty)
        let nothing = try Self.changes(&after, &home, now: later)
        #expect(nothing.changes.isEmpty)
    }

    @Test func theNewestChangeWins() throws {
        var (phone, home) = try Self.linked()
        var book = Self.shoppingBook("Milk")
        try Self.send(Self.seen(meals: book), &phone, &home)
        // Bought at home at 08:11, then wanted again here at 08:20, before this phone heard.
        home.happen("shopping.tick", "milk", at: Self.now.addingTimeInterval(60))
        book.list.removeTicked()
        book.list.items = []
        _ = phone.prepare(Self.seen(meals: book, now: Self.now.addingTimeInterval(500)))
        book.list.add("Milk", reason: .added(by: nil), at: Self.now.addingTimeInterval(600))
        let later = Self.seen(meals: book, now: Self.now.addingTimeInterval(600))
        _ = phone.prepare(later)
        let answer = try Self.changes(&phone, &home, now: later.now)
        let plan = phone.plan(for: answer.changes, seen: later, mayTickChores: true)
        #expect(plan.tickItems.isEmpty && plan.handled == [1])
    }

    @Test func aChoreIsTickedOnlyForItsOwnDay() throws {
        let (phone, _) = try Self.linked()
        let id = HomeLinkSeal.id("chore", "r1")
        func plan(due: Date, day: String?, may: Bool = true) -> HomeLinkPlan {
            phone.plan(for: [HomeLinkChange(number: 1, at: Self.now, what: "chore.tick", itemID: id, day: day)],
                       seen: Self.seen(reminders: [Self.chore("r1", "Bins", due: due)]), mayTickChores: may)
        }
        #expect(plan(due: Self.at(30, 0), day: "2026-12-30").tickChores.count == 1)
        // Late, and ticked today.
        #expect(plan(due: Self.at(28, 0), day: "2026-12-30").tickChores.count == 1)
        // Another phone ticked it already, so it has moved on.
        #expect(plan(due: Self.at(6, 0, month: 1, year: 2027), day: "2026-12-30").tickChores.isEmpty)
        // No day, no such day, and a day that hasn't come.
        for day in [nil, "soon", "2027-02-31", "2027-01-30"] { #expect(plan(due: Self.at(30, 0), day: day).tickChores.isEmpty) }
        // Reminders is read only here: it waits, and isn't lost.
        let held = plan(due: Self.at(30, 0), day: "2026-12-30", may: false)
        #expect(held.heldChores == 1 && held.handled.isEmpty && held.tickChores.isEmpty)
    }

    /// Rule 4: words someone else wrote wait for a tap, and so does undoing a tick.
    @Test func anythingElseWaitsForATap() throws {
        var (phone, home) = try Self.linked()
        var vault = Vault.fresh
        vault.meals = Self.shoppingBook("Milk", "Bread")
        vault.meals.list.tick(vault.meals.list.items[0].id)
        try Self.send(Self.seen(meals: vault.meals), &phone, &home)
        let then = Self.now.addingTimeInterval(60)
        home.happen("shopping.add", "add-1", at: then, text: "Oat\nmilk")
        home.happen("shopping.untick", "milk", at: then)
        home.happen("shopping.add", "add-2", at: then, text: "bread")
        home.happen("shopping.add", "add-3", at: then, text: "  ")
        let answer = try Self.changes(&phone, &home, now: then)
        let plan = phone.plan(for: answer.changes, seen: Self.seen(meals: vault.meals, now: then), mayTickChores: true)
        #expect(plan.tickItems.isEmpty && plan.questions.map(\.text) == ["Oat milk", "Milk"] && plan.handled == [3, 4])

        // Unanswered, both are asked about again, and nothing has changed.
        phone.deal(with: plan.handled)
        phone.moveOn(past: answer.changes.map(\.number), last: answer.last)
        #expect(phone.cursor == 0)
        vault.setHomeLink(phone)
        let before = vault.meals
        vault.tick(plan)
        #expect(vault.meals == before)

        vault.accept(plan.questions[0], now: then)
        vault.accept(plan.questions[1], now: then)
        #expect(vault.meals.list.items.map(\.name) == ["Milk", "Bread", "Oat milk"] && vault.meals.list.items.allSatisfy { !$0.ticked })
        #expect(vault.meals.list.items.last?.reasons == [.outside(list: "Seaview")])
        var link = try #require(vault.homeLink)
        let next = try Self.changes(&link, &home, now: then)
        link.moveOn(past: next.changes.map(\.number), last: next.last)
        #expect(link.cursor == 4 && link.handled.isEmpty)
    }

    @Test func aHomeThatStartedAgainIsFollowed() throws {
        var (phone, _) = try Self.linked()
        phone.deal(with: [1, 2, 3])
        phone.moveOn(past: [1, 2, 3], last: 3)
        #expect(phone.cursor == 3)
        phone.moveOn(past: [], last: 0)
        #expect(phone.cursor == 0)
    }

    @Test func oneChangeThatCannotBeReadIsPassedOver() throws {
        let text = #"{"changes":[{"seq":1},{"seq":2,"at":"2026-12-30T08:10:00Z","what":"shopping.tick","id":"milk","who":"Ella"},"odd"],"last":3,"chores":[{"often":true}]}"#
        let read = try HomeLinkAnswer.read(HomeLinkChanges.self, from: Data(text.utf8))
        #expect(read.changes.map(\.number) == [2] && read.last == 3 && !read.more)
        #expect(throws: HomeLinkError.unreadable) { try HomeLinkAnswer.read(HomeLinkChanges.self, from: Data("[]".utf8)) }
    }

    // MARK: Leaving, and refusals

    @Test func leavingDeletesItAtHome() throws {
        var (phone, home) = try Self.linked()
        try Self.send(Self.seen(meals: Self.shoppingBook("Milk")), &phone, &home)
        _ = try Self.ask(.leave, HomeLinkAsk.leave(), &phone, &home)
        #expect(home.phones.isEmpty && home.lines.isEmpty)
        do {
            try Self.send(Self.seen(), &phone, &home)
            Issue.record("A phone that left was answered.")
        } catch {
            #expect(HomeLinkRefusal.read(error)?.code == .notLinked)
        }
    }

    @Test func onlyTheHomesOwnRefusalsAreRead() {
        #expect(HomeLinkRefusal.read(BrainError.provider(status: 409, message: #"{"error":"counter","last":12,"x":1}"#)) == HomeLinkRefusal(code: .counter, last: 12))
        // Another device at that address, in a café.
        #expect(HomeLinkRefusal.read(BrainError.provider(status: 404, message: "<html>Not found</html>")) == nil)
        #expect(HomeLinkRefusal.read(BrainError.provider(status: 403, message: #"{"error":"something"}"#)) == nil)
        for code in HomeLinkRefusal.Code.allCases { #expect(!HomeLinkRefusal(code: code).message.isEmpty) }
        #expect(HomeLink.neverLeft(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)))
        #expect(!HomeLink.neverLeft(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
    }

    // MARK: The vault

    @Test func aFreshInstallIsNotLinkedAndHidesIt() {
        #expect(!HomeLink.inThisBuild && !HomeLink.isShown)
        #expect(Vault.fresh.homeLink == nil && !Vault.fresh.homeLinkOn)
        #expect(Vault.fresh.homeLinkGuard.allowedHosts.isEmpty && Vault.fresh.networkGuard.allowedHosts.isEmpty)
        #expect(Vault.fresh.policy.grant(for: .homeLink).access == .off)
        let manifest = ConnectorManifest.manifest(for: .homeLink)
        #expect(manifest.hosts.isEmpty && manifest.status == .planned && !manifest.isSwitchable)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none)
        #expect(HomeLinkChoices().isEmpty)
    }

    @Test func anOlderVaultOpens() throws {
        let old = #"{"version":1,"policy":{"grants":{}},"brain":{"kind":"onDevice","model":"system","ollamaHost":""},"homeAssistantHost":"","personTags":{"c1":"Ella"},"skills":[],"memory":[],"ledger":[]}"#
        let vault = try JSONDecoder().decode(Vault.self, from: Data(old.utf8))
        #expect(vault.homeLink == nil && vault.personTags == ["c1": "Ella"])
        #expect(VaultLoss.sections["homeLink"] != nil)
    }

    @Test func theLinkIsKeptHereAndGoesNowhereElse() throws {
        var (phone, home) = try Self.linked()
        try Self.send(Self.seen(events: [Self.event("e1", "CANARY event", Self.at(30, 16))],
                                reminders: [Self.chore("r1", "CANARY chore", due: Self.at(30, 0))]), &phone, &home)
        phone.isRefused = true
        var vault = Vault.fresh
        vault.setHomeLink(phone)
        let key = VaultCrypto.newKey()
        let opened = try VaultCrypto.open(try VaultCrypto.seal(vault, key: key), key: key)
        #expect(opened == vault && opened.homeLink == phone)
        // Not the events or chores it sent (rule 6).
        let kept = String(decoding: try JSONEncoder().encode(phone), as: UTF8.self)
        #expect(!kept.contains("CANARY"))
        // Not in an encrypted copy, nor taken from one, nor on the person's other devices.
        #expect(vault.forAnotherDevice().homeLink == nil)
        #expect(Vault.fresh.restoring(vault).homeLink == nil)
        let restored = vault.restoring(Vault.fresh)
        #expect(restored.homeLink == phone && restored.homeLinkOn(shown: true))
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("homeLink"))
        // Not outside the lock.
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        #expect(!outside.contains(phone.phone) && !outside.contains("Seaview"))
    }

    /// A field a later version adds, or one that can't be read, loses nothing that matters.
    @Test func aLinkWithMissingPartsStillOpens() throws {
        let (phone, _) = try Self.linked()
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(phone)) as? [String: Any])
        for gone in ["choices", "lastSent", "digest", "chores", "shopping", "cursor", "handled", "isRefused", "name"] { fields[gone] = nil }
        fields["something"] = 1
        let read = try JSONDecoder().decode(HomeLinkState.self, from: try JSONSerialization.data(withJSONObject: fields))
        #expect(read.keys == phone.keys && read.address == phone.address && read.choices.isEmpty && read.counter == phone.counter)
        #expect(phone.choices == Self.everything)
    }

    /// No AI, on this device or off it, is told a word of it.
    @Test func noBrainSeesTheHome() throws {
        #expect(!ToolDescriptor.all.contains { $0.connector == .homeLink })
        // What can be controlled is never in what a brain is told (`HomeControlTests`).
        let files = try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Brain", "Sources/InglenookCore/Skills", "Sources/InglenookCore/Tools",
                                                             "Sources/InglenookCore/Connector", "Shared/Brain", "Widget", "Shared/Briefing", "Shared/Intents"])
        #expect(!files.isEmpty)
        for file in files { #expect(!file.source.contains("HomeLink") && !file.source.contains("homeLink"), "\(file.path) mentions the home link") }
    }
}
