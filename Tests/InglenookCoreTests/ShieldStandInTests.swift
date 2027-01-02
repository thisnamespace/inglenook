import Foundation
import Testing
@testable import InglenookCore

// Plain code's own check, where Apple's model can't finish. Every name is invented (rule 7).

@Suite("The shield: when Apple's model can't finish")
struct ShieldStandInTests {
    private struct Refused: Error {}
    private func names(_ text: String, marks: @escaping ShieldStandIn.Marks = { _ in [] }) -> [String] {
        ShieldStandIn.read(text, marks: marks).found.map(\.text)
    }

    @Test func itIsOffUntilTheRuleIsAgreed() async {
        #expect(!ShieldStandIn.isAgreed)
        let shield = CloudShield(names: nil)
        #expect(shield.standIn == nil)
        await #expect(throws: CloudShieldStop.modelFailed) { try await shield.clean(CloudWords(question: "Tea with Ottilie"), model: { _ in throw Refused() }) }
        await #expect(throws: CloudShieldStop.modelUnavailable) { try await shield.clean(CloudWords(question: "Tea with Ottilie"), model: nil) }
    }

    @Test func namesAreFound() {
        #expect(names("Can we have tea with Ottilie Finch on Saturday, and I'll ask Robin's sister?") == ["Ottilie Finch", "Robin"])
        #expect(names("mrs pennywhistle has a dog called biscuit") == ["pennywhistle", "biscuit"])
        #expect(names("What should we cook? Something quick for Monday in December.").isEmpty)
        // What the device calls a person goes, even at the start, and what it calls a place stays.
        #expect(names("Ottilie wants a day out in Whitby", marks: { _ in [("Ottilie", .person), ("Whitby", .place)] }) == ["Ottilie"])
    }

    @Test func theRestStillGoesWithTheDetailsTakenOut() async throws {
        var shield = CloudShield(names: NameMask(labels: ["Child A": "Percy"]))
        shield.standIn = { ShieldStandIn.read($0, marks: { _ in [] }) }
        let words = CloudWords(question: "Plan a picnic for Percy with Ottilie Finch, ring 07700 900123")
        for model in [nil, { @Sendable (_: String) async throws -> ShieldModelResult in throw Refused() }] {
            let clean = try await shield.clean(words, model: model)
            #expect(clean.usedStandIn && clean.words.question.contains("Plan a picnic for Child A with ["))
            for secret in ["Percy", "Ottilie", "Finch", "07700", "900123"] { #expect(!clean.words.question.contains(secret), "\(secret)") }
            #expect(clean.restoring.unmasking(clean.words.question) == words.question)
        }
        #expect(try await !shield.clean(words, model: { _ in ShieldModelResult(found: []) }).usedStandIn)
        await #expect(throws: CloudShieldStop.securityCode) { try await shield.clean(CloudWords(question: "Your security code is 482913"), model: nil) }
    }
}
