import Foundation
import Testing
@testable import InglenookCore

/// What two phones nearby say to each other, with no network, and what the one file with a network in it may do.
@Suite("Steps together, nearby")
struct NearbyTalkTests {
    typealias Phone = StepsTogetherTests.Phone

    struct Outcome {
        var sent = 0, arrived: [StepsEnvelope] = [], delivered = 0, isDone = false
    }

    /// Passes frames between two phones until neither has more to say.
    static func talk(_ one: inout NearbyTalk, _ other: inout NearbyTalk) throws -> (Outcome, Outcome) {
        var first = Outcome(), second = Outcome()
        var toOther = [one.hello], toOne = [other.hello]
        func note(_ turn: NearbyTalk.Turn, _ outcome: inout Outcome) {
            if turn.sent != nil { outcome.sent += 1 }
            if turn.delivered != nil { outcome.delivered += 1 }
            outcome.arrived += turn.arrived
            outcome.isDone = turn.isDone
        }
        for _ in 0..<10 where !(toOther.isEmpty && toOne.isEmpty) {
            var next: [Data] = []
            for frame in toOther {
                let turn = try other.receive(frame)
                note(turn, &second)
                next += turn.replies
            }
            toOther = []
            for frame in toOne {
                let turn = try one.receive(frame)
                note(turn, &first)
                toOther += turn.replies
            }
            toOne = next
        }
        return (first, second)
    }

    @Test func familyPassAnEnvelopeAndSayItCame() async throws {
        var (sam, alex) = try await StepsTogetherTests.phones()
        let letters = try sam.seal(StepsTogetherTests.figure())
        var here = NearbyTalk(try #require(NearbyIdentity(sam.replica)), letters: letters)
        var there = NearbyTalk(try #require(NearbyIdentity(alex.replica)), letters: [])
        let (sent, came) = try Self.talk(&here, &there)
        #expect(sent.sent == 1 && sent.delivered == 1 && sent.isDone && sent.arrived.isEmpty)
        #expect(came.arrived == letters.map(\.envelope) && came.sent == 0 && came.isDone)
        alex.steps.take(came.arrived, from: alex.replica, now: StepsTogetherTests.now, calendar: StepsTogetherTests.calendar)
        #expect(alex.showing() == [6_200])
    }

    @Test func bothMayHaveSomethingToSay() async throws {
        var (sam, alex) = try await StepsTogetherTests.phones()
        alex.steps.share(with: sam.member, true, in: alex.replica)
        var here = NearbyTalk(try #require(NearbyIdentity(sam.replica)), letters: try sam.seal(StepsTogetherTests.figure()))
        var there = NearbyTalk(try #require(NearbyIdentity(alex.replica)), letters: try alex.seal(StepsTogetherTests.figure(4_000)))
        let (one, other) = try Self.talk(&here, &there)
        for outcome in [one, other] { #expect(outcome.sent == 1 && outcome.delivered == 1 && outcome.arrived.count == 1 && outcome.isDone) }
    }

    @Test func aStrangersPhoneIsToldNothing() async throws {
        var (sam, _) = try await StepsTogetherTests.phones()
        let (stranger, _) = try await StepsTogetherTests.phones()
        let letters = try sam.seal(StepsTogetherTests.figure())
        var here = NearbyTalk(try #require(NearbyIdentity(sam.replica)), letters: letters)
        var there = NearbyTalk(try #require(NearbyIdentity(stranger.replica)), letters: [])
        let (one, other) = try Self.talk(&here, &there)
        #expect(one.sent == 0 && one.isDone && other.arrived.isEmpty && other.isDone)
        // Its proofs are as many as anyone's, so not even the size of the family shows.
        let reply = try #require(try NearbyTalkTests.proofs(sam.replica))
        #expect(reply == NearbyTalk.proofs)
    }

    static func proofs(_ replica: FamilyReplica) throws -> Int? {
        var talk = NearbyTalk(try #require(NearbyIdentity(replica)), letters: [])
        let hello = try JSONSerialization.data(withJSONObject: ["v": 1, "hello": Data(repeating: 7, count: 16).base64EncodedString()])
        let reply = try #require(try talk.receive(hello).replies.first)
        return ((try JSONSerialization.jsonObject(with: reply) as? [String: Any])?["proofs"] as? [Any])?.count
    }

    @Test func framesOutOfTurnTooBigOrRepeatedAreRefused() async throws {
        let (sam, _) = try await StepsTogetherTests.phones()
        let identity = try #require(NearbyIdentity(sam.replica))
        let nonce = Data(repeating: 7, count: 16).base64EncodedString()
        func refuses(_ frames: [[String: Any]]) throws {
            var talk = NearbyTalk(identity, letters: [])
            for frame in frames.dropLast() { _ = try talk.receive(JSONSerialization.data(withJSONObject: frame)) }
            let last = try JSONSerialization.data(withJSONObject: frames.last!)
            #expect(throws: NearbyTalk.Problem.notUnderstood) { try talk.receive(last) }
        }
        try refuses([["v": 1, "proofs": []]])
        try refuses([["v": 1, "steps": []]])
        try refuses([["v": 1, "got": []]])
        try refuses([["v": 2, "hello": nonce]])
        try refuses([["v": 1, "hello": "AAAA"]])
        try refuses([["v": 1]])
        try refuses([["v": 1, "hello": nonce], ["v": 1, "hello": nonce]])
        // Before it has proved it is family, a phone's envelopes aren't looked at.
        try refuses([["v": 1, "hello": nonce], ["v": 1, "steps": []]])
        var talk = NearbyTalk(identity, letters: [])
        #expect(throws: NearbyTalk.Problem.notUnderstood) { try talk.receive(Data(count: NearbyTalk.maxFrameBytes + 1)) }
        // Its own greeting sent back to it.
        let own = talk.hello
        #expect(throws: NearbyTalk.Problem.notUnderstood) { try talk.receive(own) }
    }
}

/// The one file besides `GuardedHTTP`'s that opens a connection (rules 1 and 2).
@Suite("Steps together, the nearby file")
struct NearbyRulesTests {
    @Test func itStaysOnTheLocalLinkAndSendsOnlyEnvelopes() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Sources/StepsNearby.swift")
        #expect(source.hasPrefix("#if os(iOS)"))
        for word in ["parameters.acceptLocalOnly = true", "parameters.prohibitedInterfaceTypes = [.cellular]", "NearbyTalk(identity"] { #expect(source.contains(word), "\(word)") }
        // To a phone it found nearby and nowhere else: no host, no port, no address.
        for word in ["URL", "hostPort", ".host(", "SharedSteps", "replica", "vault", "memberName", "CloudKit"] { #expect(!source.contains(word), "\(word)") }
        #expect(source.components(separatedBy: "NWConnection(to: endpoint").count == 2)
        #expect(source.components(separatedBy: "NWConnection(").count == 2)
        // Each envelope is told to the app as it goes, for the Sent log.
        #expect(source.contains("onSend?(letter)"))
    }

    @Test func itRunsOnlyWhileOpenUnlockedAndSwitchedOn() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Steps.swift")
        #expect(app.contains("MultiDevice.allows(.family") && app.contains("nearby.start(identity)"))
        #expect(app.contains("guard stepsTogetherOn, vault.stepsTogether.isActive(now: now)"))
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        for name in ["func lock()", "func leftForeground()"] {
            let body = try #require(OutsideClearingSourceTests.body(of: name, in: model))
            #expect(body.contains("stopSteps()"), "\(name) leaves it running")
        }
        // Nothing else starts it.
        let starting = try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders).filter { $0.source.contains("StepsNearby.shared") }
        #expect(starting.map { ($0.path as NSString).lastPathComponent } == ["AppModel+Steps.swift"])
    }

    @Test func iOSIsToldTheServiceAndWhy() throws {
        let project = try OutsideClearingSourceTests.source("project.yml")
        #expect(project.contains("NSBonjourServices: [\(NearbyTalk.serviceType)]"))
        let why = try #require(project.split(separator: "\n").first { $0.contains("NSLocalNetworkUsageDescription:") })
        #expect(why.contains("another adult's phone nearby"))
    }
}
