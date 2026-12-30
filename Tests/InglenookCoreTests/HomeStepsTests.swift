import Foundation
import Testing
@testable import InglenookCore

/// Steps together by way of the linked home: Sam's figure is left there sealed, and Alex's phone collects it. The home
/// is played here, and the family is invented (rule 7).
@Suite("Steps by way of the home")
struct HomeStepsTests {
    static let now = StepsTogetherTests.now

    /// Two adults' phones linked to one home, with what goes over the network kept to look at.
    actor Wire {
        var home: PretendHome
        var links: [String: HomeLinkState] = [:]
        var clear: [String] = []
        var now = HomeStepsTests.now

        init() throws {
            let first = try HomeLinkTests.linked(at: HomeStepsTests.now)
            home = first.home
            links["sam"] = first.phone
            home.showAnother("YW5vdGhlci1jb2RlLTE", until: HomeStepsTests.now.addingTimeInterval(300))
            let offer = try HomeLinkOffer.read(try home.offer(), now: HomeStepsTests.now)
            let keys = HomeLinkKeys.make(), id = UUID().uuidString.lowercased()
            let ask = try HomeLinkAsk.link(code: offer.code, phoneName: "Alex's iPhone", keys: try keys.publicKeys())
            let message = try HomeLinkSeal.seal(ask, .toHome, kind: .link, phone: id, n: 1, at: HomeStepsTests.now, to: offer.home, by: keys)
            _ = try HomeLinkTests.post(message, to: &home, now: HomeStepsTests.now)
            links["alex"] = HomeLinkState(phone: id, keys: keys, home: offer.home, address: offer.address, name: offer.name, linkedAt: HomeStepsTests.now, counter: 1)
        }

        func ask(_ who: String, _ plain: Data) throws -> Data {
            guard var link = links[who] else { throw HomeLinkError.unreadable }
            let message = try HomeLinkSeal.seal(plain, .toHome, kind: .steps, phone: link.phone, n: link.nextCounter(), at: now, to: link.home, by: link.keys)
            links[who] = link
            clear.append(String(decoding: try HomeLink.json().encode(message), as: UTF8.self))
            let answer = try HomeLinkTests.post(message, to: &home, now: now)
            clear.append(String(decoding: answer, as: UTF8.self))
            return try HomeLinkSeal.openAnswer(answer, to: message, from: link.home, with: link.keys)
        }

        func set(now: Date) { self.now = now }
        func forgetSteps() { home.knowsSteps = false }
        func removePhone(_ who: String) { if let link = links[who] { home.forget(link.phone) } }
        var held: Int { home.letters.count }

        nonisolated func carrier(_ who: String) -> HomeStepsCarrier {
            HomeStepsCarrier { _, plain in try await self.ask(who, plain) }
        }
    }

    static func names(_ phone: StepsTogetherTests.Phone, at date: Date = now) -> Set<String> {
        phone.steps.mailboxes(for: phone.replica, now: date, calendar: StepsTogetherTests.calendar)
    }

    @Test func aFigureGoesByWayOfTheHome() async throws {
        var (sam, alex) = try await StepsTogetherTests.phones()
        let wire = try Wire()
        let letters = try sam.seal(StepsTogetherTests.figure())
        let taken = try await wire.carrier("sam").put(letters)
        #expect(taken == Set(letters.map(\.envelope.mailbox)) && !taken.isEmpty)
        let found = try await wire.carrier("alex").collect(Self.names(alex))
        #expect(found == letters.map(\.envelope))
        let kept = alex.steps.take(found, from: alex.replica, now: Self.now, calendar: StepsTogetherTests.calendar)
        #expect(kept && alex.showing() == [6_200])
        // It may be collected again, and names that aren't there give nothing.
        let again = try await wire.carrier("alex").collect(Self.names(alex))
        #expect(again.count == 1)
        let nothing = try await wire.carrier("alex").collect([String(repeating: "0", count: 32)])
        #expect(nothing.isEmpty)
    }

    /// Someone listening on the network sees only the outer message, and the home only the envelope.
    @Test func nothingSaysWhoOrWhat() async throws {
        var (sam, alex) = try await StepsTogetherTests.phones()
        let wire = try Wire()
        let letters = try sam.seal(StepsTogetherTests.figure())
        _ = try await wire.carrier("sam").put(letters)
        _ = try await wire.carrier("alex").collect(Self.names(alex))
        let clear = await wire.clear
        #expect(clear.count == 4)
        let letter = try #require(letters.first)
        for text in clear {
            let fields = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            #expect(Set(fields.keys) == ["v", "kind", "phone", "n", "t", "box", "sig"])
            for word in [letter.envelope.mailbox, letter.to.uuidString, letter.to.uuidString.lowercased(), "Sam", "Alex", "goal"] {
                #expect(!text.contains(word), "\(word)")
            }
        }
        // What the home itself reads never has the family's id for the phone it is for.
        let plain = String(decoding: try HomeLink.json().encode(HomeStepsCarrier.Message(put: letters.map(\.envelope), for: [])), as: UTF8.self)
        let object = try #require(JSONSerialization.jsonObject(with: Data(plain.utf8)) as? [String: Any])
        let envelope = try #require((object["put"] as? [[String: Any]])?.first)
        #expect(Set(object.keys) == ["put", "for"] && Set(envelope.keys) == ["v", "mailbox", "n", "until", "key", "box"])
        #expect(!plain.lowercased().contains(letter.to.uuidString.lowercased()) && !plain.contains("goal"))
    }

    @Test func theHomeKeepsTheNewestAndNothingPastMidnight() async throws {
        var (sam, alex) = try await StepsTogetherTests.phones()
        let wire = try Wire()
        let first = try sam.seal(StepsTogetherTests.figure(4_000)), second = try sam.seal(StepsTogetherTests.figure(5_000))
        _ = try await wire.carrier("sam").put(second)
        let late = try await wire.carrier("sam").put(first)
        #expect(late.isEmpty)
        let found = try await wire.carrier("alex").collect(Self.names(alex))
        #expect(found == second.map(\.envelope))
        await wire.set(now: StepsTogetherTests.midnight.addingTimeInterval(1))
        let after = try await wire.carrier("alex").collect(Self.names(alex))
        #expect(after.isEmpty)
        let held = await wire.held
        #expect(held == 0)
    }

    @Test func removingAPhoneTakesWhatItLeft() async throws {
        var (sam, _) = try await StepsTogetherTests.phones()
        let wire = try Wire()
        _ = try await wire.carrier("sam").put(try sam.seal(StepsTogetherTests.figure()))
        let before = await wire.held
        await wire.removePhone("sam")
        let after = await wire.held
        #expect(before == 1 && after == 0)
    }

    /// A home built before this answers that it doesn't know the message, and isn't asked again.
    @Test func aHomeThatDoesNotKnowItSaysSo() async throws {
        var (sam, _) = try await StepsTogetherTests.phones()
        let wire = try Wire()
        await wire.forgetSteps()
        let letters = try sam.seal(StepsTogetherTests.figure())
        do {
            _ = try await wire.carrier("sam").put(letters)
            Issue.record("A home that doesn't know steps took one.")
        } catch {
            #expect(HomeStepsCarrier.isUnknown(to: error))
        }
        #expect(HomeStepsCarrier.isUnknown(to: BrainError.provider(status: 404, message: "404: Not Found")))
        // Being out of reach, or not linked, is something else.
        #expect(!HomeStepsCarrier.isUnknown(to: BrainError.provider(status: 403, message: #"{"error":"not_linked"}"#)))
        #expect(!HomeStepsCarrier.isUnknown(to: NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotFindHost)))
    }

    @Test func nothingToSayAsksNothing() async throws {
        let carrier = HomeStepsCarrier { _, _ in throw HomeLinkError.unreadable }
        let put = try await carrier.put([]), found = try await carrier.collect([])
        #expect(put.isEmpty && found.isEmpty)
    }

    /// A home can't slip in an envelope under a name that wasn't asked for, or say it took one it wasn't given.
    @Test func onlyWhatWasAskedForIsTaken() async throws {
        var (sam, _) = try await StepsTogetherTests.phones()
        let letters = try sam.seal(StepsTogetherTests.figure())
        let stray = try HomeLink.json().encode(HomeStepsCarrier.Message(put: letters.map(\.envelope), for: []))
        let object = try #require(JSONSerialization.jsonObject(with: stray) as? [String: Any])
        let envelopes = try #require(object["put"] as? [Any])
        let fields: [String: Any] = ["put": ["made-up"], "found": envelopes + ["odd" as Any]]
        let answer = try JSONSerialization.data(withJSONObject: fields)
        let carrier = HomeStepsCarrier { _, _ in answer }
        let found = try await carrier.collect([String(repeating: "a", count: 32)]), put = try await carrier.put(letters)
        #expect(found.isEmpty && put.isEmpty)
    }

    /// Every message to the home has its line from the one place that sends them, so steps add none of their own.
    @Test func eachSendIsListedOnce() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared/Model", "Sources/InglenookCore/HomeLink"])
        let steps = try #require(files.first { $0.path.hasSuffix("AppModel+Steps.swift") }).source
        for word in ["recordSend(", "beginSend(", "EgressRecord"] { #expect(!steps.contains(word), "\(word)") }
        let carrier = try #require(files.first { $0.path.hasSuffix("HomeStepsCarrier.swift") }).source
        #expect(!carrier.contains("EgressRecord"))
        let link = try #require(files.first { $0.path.hasSuffix("AppModel+HomeLink.swift") }).source
        #expect(link.components(separatedBy: "beginSend(").count - 1 == 1)
    }

    // MARK: Only by way of the home

    /// Steps go through the home and no other way (Michael's decision, 30 Dec 2026).
    @Test func thereIsNoOtherWay() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Steps.swift")
        #expect(app.contains("guard stepsTogetherOn, vault.stepsTogether.isActive(now: now)"))
        #expect(app.contains("guard let home = homeStepsCarrier else"))
        #expect(app.components(separatedBy: ".put(").count == 2 && app.components(separatedBy: ".collect(").count == 2)
        // Its messages are sent where every other to the home is, so `NetworkGuard` sees each one.
        let link = try OutsideClearingSourceTests.source("Shared/Model/AppModel+HomeLink.swift")
        #expect(link.contains("try await askHome(.steps, plain") && link.contains("GuardedHTTP."))
        // iOS isn't asked to look for other phones.
        let project = try OutsideClearingSourceTests.source("project.yml")
        #expect(!project.contains("NSBonjourServices"))
        let why = project.split(separator: "\n").filter { $0.contains("NSLocalNetworkUsageDescription:") }
        #expect(why.count == 2 && why.allSatisfy { !$0.contains("steps") && !$0.contains("phone") })
    }

    @Test func itStopsAtALockAndOnLeaving() throws {
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        for name in ["func lock()", "func leftForeground()"] {
            let body = try #require(OutsideClearingSourceTests.body(of: name, in: model))
            #expect(body.contains("stopSteps()"), "\(name) leaves it running")
        }
    }

    @Test func withNoHomeLinkedTheScreenSaysSo() throws {
        var vault = Vault.fresh
        func home(_ knowsSteps: Bool = true, shown: Bool = true) -> StepsHome { StepsHome(vault, knowsSteps: knowsSteps, shown: shown) }
        #expect(home() == .notLinked)
        let link = try HomeLinkTests.linked(at: Self.now).phone
        vault.setHomeLink(link)
        #expect(home() == .ready && home(false) == .tooOld && home(shown: false) == .notLinked)
        vault.homeLink?.isRefused = true
        #expect(home() == .refused)
        vault.policy.set(.off, for: .homeLink)
        #expect(home() == .paused)
        vault.forgetHomeLink()
        #expect(home() == .notLinked)
        for state in StepsHome.allCases {
            #expect((state.notice == nil) == (state == .ready))
            if let notice = state.notice { #expect(notice.contains("nothing is shared") && notice.contains("Your own steps still show")) }
        }
        let notLinked = try #require(StepsHome.notLinked.notice)
        #expect(notLinked.contains("both phones") && StepsHome.needsHome.contains("both phones"))
        // Your own line needs no home, and no family either.
        let alone = StepsRow.rows(mine: StepsTogetherTests.figure(), together: .off, members: [], profiles: try Self.justSam(), now: Self.now)
        #expect(alone.map(\.name) == ["Sam"] && alone.map(\.isYou) == [true])
    }

    static func justSam() throws -> ProfileBook {
        var book = ProfileBook.empty
        let sam = try book.addProfile(named: "Sam", now: now)
        book.owner = sam.id
        return book
    }
}
