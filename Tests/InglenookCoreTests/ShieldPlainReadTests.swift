import Foundation
import Testing
@testable import InglenookCore

// The check for personal details, answered as a plain list. Every name is invented (rule 7).

@Suite("The shield: Apple's check as a plain list")
struct ShieldPlainReadTests {
    private let text = "Can Juno\u{2019}s friend Ottilie come after Hillside Primary? She has a nut allergy."

    @Test func aListIsRead() throws {
        let read = try #require(ShieldPlainRead.found(in: "- name: Ottilie\nSchool: \u{201C}Hillside Primary\u{201D}\n\nhealth: nut allergy\nwork: none", of: text))
        #expect(read.found == [ShieldFinding("Ottilie", .otherName), ShieldFinding("Hillside Primary", .school), ShieldFinding("nut allergy", .health)])
        #expect(ShieldPlainRead.found(in: "name: Juno's friend", of: text)?.found.count == 1, "A straight apostrophe for a curly one.")
    }

    @Test(arguments: ["none", "None.", " none\n"]) func noneIsNone(_ reply: String) {
        #expect(ShieldPlainRead.found(in: reply, of: text)?.found.isEmpty == true)
    }

    @Test("Anything else is a check that didn't finish", arguments: [
        "", "I'm sorry, I can't help with that.", "Sorry: I can't help with that.", "Yes, she can come.", "name: Ottilie\nI hope that helps.", "name: Bartholomew",
        "There are none, but the school is Hillside Primary.",
    ]) func notAList(_ reply: String) {
        #expect(ShieldPlainRead.found(in: reply, of: text) == nil)
    }

    @Test func onlyWhatSomeoneTypedIsReadWhereTheRestIsOurs() async throws {
        actor Seen { var parts: [String] = []; func add(_ part: String) { parts.append(part) } }
        let seen = Seen(), shield = CloudShield(names: nil)
        let question = "Goal: get stronger\nAnswer: I climb with Ottilie, ring me on 07700 900123"
        let clean = try await shield.clean(CloudWords(question: question, theirs: ["I climb with Ottilie, ring me on 07700 900123"]), model: { part in
            await seen.add(part)
            return ShieldModelResult(found: [ShieldFinding("Ottilie", .otherName)])
        })
        #expect(await seen.parts.count == 1)
        #expect(await seen.parts.allSatisfy { $0.contains("I climb") && !$0.contains("Goal") && !$0.contains("07700") })
        #expect(clean.words.question.contains("Goal: get stronger"))
        for secret in ["07700", "900123"] { #expect(!clean.words.question.contains(secret)) }
        // Nothing typed, so there is nothing for it to read, and plain code still checks the whole.
        let ours = try await shield.clean(CloudWords(question: "Goal: get stronger\nRing 07700 900123", theirs: []), model: { _ in throw CloudShieldStop.modelFailed })
        #expect(!ours.words.question.contains("07700"))
    }

    @Test func aWorkoutAskSaysWhatWasTyped() throws {
        var book = WorkoutBook()
        book.kit = [.dumbbells]
        #expect(try WorkoutAsk(book).typed.isEmpty)
        let asked = try WorkoutAsk(book, answers: [.init(question: "What do you like?", answer: "Rowing,\nmostly"), .init(question: "And?", answer: ""),
                                                 .init(question: "How long?", answer: "A little", isPicked: true)])
        #expect(asked.typed == ["Rowing, mostly"])
        #expect(asked.typed.allSatisfy(asked.words.contains))
    }
}
