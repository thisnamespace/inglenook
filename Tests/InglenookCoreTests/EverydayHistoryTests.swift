import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

// What goes back with an everyday question, what a paste is taken for, and Apple's check tried again in smaller parts
// (Michael's recording, 31 Dec 2026). The PC, the people and the letters are invented (rule 7).

private let partsList = [
    "Thimble Row gaming PC, built in 2022",
    "Case: Meshify 2 Compact, black, with three 120 mm fans",
    "Processor: Ryzen 5 5600X, 6 cores, 3.7 GHz",
    "Cooler: Pure Rock 2 tower cooler",
    "Motherboard: B550 Tomahawk, ATX",
    "Memory: 16 GB DDR4, 3200 MHz, two sticks",
    "Graphics card: GeForce RTX 3060 Ti, 8 GB",
    "Storage: 1 TB NVMe drive and a 2 TB hard disk",
    "Power supply: 650 W, 80 Plus Gold, modular",
    "Screen: 27 inch, 1440p, 144 Hz",
    "Windows 11 Home, with the latest drivers"
].joined(separator: "\n")

private func user(_ text: String) -> ConversationTurn { ConversationTurn(role: .user, text: text) }
private func assistant(_ text: String) -> ConversationTurn { ConversationTurn(role: .assistant, text: text) }

@Suite("Everyday questions: what was said before")
struct EverydayHistoryTests {
    typealias Said = EverydayHistory.Said

    /// Michael's steps: a paste that got no answer, a question, and then "Can you see the specs?".
    @Test func aMessageThatFailedStillGoes() {
        let told = EverydayHistory.told([
            Said(words: partsList, isEveryday: true, wasStopped: true),
            Said(words: "Should I upgrade my gaming PC?", isEveryday: true, reply: "It depends on what you have now.")
        ])
        #expect(told.turns == [user(partsList + "\n\nShould I upgrade my gaming PC?"), assistant("It depends on what you have now.")])
        #expect(told.leftOut == 0)
        #expect(told.note == nil)
    }

    @Test func oneAnotherAIAnsweredGoesWithoutThatAnswer() {
        let told = EverydayHistory.told([Said(words: "What is DDR5?", isEveryday: true, reply: "A newer kind of memory.", sameBrain: false)])
        #expect(told.turns == [user("What is DDR5?")])
        #expect(told.answersLeftOut == 1)
        #expect(told.note?.contains("different assistant") == true)
    }

    @Test func nothingFromTheFamilysLaneGoes() {
        let told = EverydayHistory.told([
            Said(words: "How do I bleed a radiator?", isEveryday: true, reply: "Open the valve with a key."),
            Said(words: "What has Ella got on tomorrow?", isEveryday: false, reply: "Ella has swimming at 5 with Gran."),
            Said(words: "And a towel rail?", isEveryday: true, reply: "The same way.")
        ])
        #expect(told.turns.map(\.text) == ["How do I bleed a radiator?", "Open the valve with a key.", "And a towel rail?", "The same way."])
        #expect(!told.turns.contains { $0.text.contains("Ella") || $0.text.contains("swimming") })
        #expect(told.leftOut == 1)
        #expect(told.note?.contains("not passed on") == true)
    }

    @Test func oneTheShieldStoppedCanBeLeftOut() {
        let said = [Said(words: "Here is the letter from the school.", isEveryday: true, wasStopped: true),
                    Said(words: "What is a phonics check?", isEveryday: true, reply: "A short reading test.")]
        #expect(EverydayHistory.told(said).turns.count == 2)
        let without = EverydayHistory.told(said, withStopped: false)
        #expect(without.turns == [user("What is a phonics check?"), assistant("A short reading test.")])
        #expect(without.leftOut == 1)
    }

    @Test func onlyTheLatestGoAndTheyStartWithThePersonsOwn() {
        let turns = [user("One"), assistant("Two"), user("Three"), assistant("Four")]
        #expect(EverydayHistory.latest(turns, limit: 3) == [user("Three"), assistant("Four")])
        #expect(EverydayHistory.latest(turns, limit: 10) == turns)
    }

    @Test func twoOfTheirMessagesInARowGoToClaudeAsOne() throws {
        let request = try EverydayRequest.make(model: "claude-haiku-5-5", apiKey: "test-key", system: "Fixed words.",
                                               history: [user(partsList)], question: "Can you see the specs?", searches: 0)
        let body = try #require(request.httpBody)
        let sent = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try #require(sent["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages.first?["role"] as? String == "user")
        #expect(messages.first?["content"] as? String == partsList + "\n\nCan you see the specs?")
    }

    @Test func theOtherAIsHaveAWordForTheFamilysLane() {
        #expect(EverydayHandBack.saysWord(" needs-family. "))
        #expect(EverydayHandBack.saysWord("\"NEEDS-FAMILY\""))
        #expect(!EverydayHandBack.saysWord("It needs family time."))
        #expect(EverydayHandBack.mayBeWord("NEEDS-F"))
        #expect(EverydayHandBack.mayBeWord(""))
        #expect(!EverydayHandBack.mayBeWord("Need a hand?"))
        #expect(EverydayHandBack.elsewhere.contains(EverydayHandBack.word))
    }
}

@Suite("Everyday questions: what a paste is taken for")
struct EverydayPasteTests {
    @Test func aLongListIsOrdinary() {
        #expect(partsList.count > 200)
        #expect(EverydayRisk.found(question: partsList, pasted: true) == [])
    }

    @Test(arguments: [
        "func total(_ prices: [Double]) -> Double {\n    var sum = 0.0\n    for price in prices { sum += price }\n    return sum\n}\nprint(total([1.5, 2.25, 3]))",
        "Pancakes\n200 g plain flour\n2 eggs\n400 ml milk\nWhisk it all together, rest the batter for half an hour, then fry in a hot pan with a little butter.",
        "The Severn is the longest river in Great Britain.\nIt rises in the Cambrian Mountains and flows for 220 miles through Shrewsbury, Worcester and Gloucester to the Bristol Channel."
    ])
    func codeARecipeAndAnArticleAreOrdinary(_ pasted: String) {
        #expect(EverydayRisk.found(question: pasted, pasted: true) == [], "\(pasted)")
    }

    @Test(arguments: [
        "Dear Mrs Okafor,\nThank you for coming to parents' evening. Juno has settled in well this term.\nYours sincerely,\nMr Thimble",
        "From: percy@example.com\nSubject: Rota for next week\nCan you swap Tuesday for Thursday?",
        "Hi Robin,\nAre we still on for Saturday? Let me know.\nThanks,\nOttilie",
        "Statement\n03/11/2026 Card payment Thimble Stores £24.10\n05/11/2026 Direct debit Row Energy £86.00\n09/11/2026 Card payment Juno Books £12.99",
        "[12/03/2026, 14:02] Percy: are you coming?\n[12/03/2026, 14:05] Robin: on my way",
        "This agreement is made between the landlord and the tenant.\nThe tenant shall pay the rent on the first day of each month."
    ])
    func someonesPapersAreLookedAtFirst(_ pasted: String) {
        #expect(EverydayRisk.found(question: pasted, pasted: true).contains(.pasted), "\(pasted)")
    }

    @Test func onlyWordsPastedInTheBoxMayBeEverydayWhenHandedOver() {
        for way in ThreadWay.allCases {
            #expect(EverydayQuestion.mayEnter(handedOver: false, from: way, pastedHere: false))
            #expect(EverydayQuestion.mayEnter(handedOver: true, from: way, pastedHere: false) == (way == .reply))
            #expect(EverydayQuestion.mayEnter(handedOver: true, from: way, pastedHere: true))
        }
    }

    @Test func wordsTypedOrSaidAreNotReadAsAPaste() {
        #expect(!EverydayRisk.found(question: "Hi Robin,\nAre we still on for Saturday?", pasted: false).contains(.pasted))
    }
}

@Suite("Everyday questions: whose words are judged")
struct EverydayOwnWordsTests {
    private actor Handed {
        private(set) var parts: [String] = []
        func take(_ part: String) { parts.append(part) }
    }

    private let divorce = "Henry VIII divorced his wife, Catherine of Aragon."

    @Test func anAnswersWordsDoNotCount() {
        let before = [user("Tell me about Henry VIII"), assistant(divorce)]
        #expect(EverydayRisk.found(question: "When was that?", history: before) == [])
    }

    @Test func thePersonsOwnWordsCount() {
        #expect(EverydayRisk.found(question: "When was that?", history: [user(divorce)]).contains(.dispute))
    }

    @Test func applesCheckIsHandedThePersonsWordsAndNoAnswer() async throws {
        let handed = Handed()
        let words = CloudWords(question: "What can my sister do about her divorce?",
                               history: [user("Tell me about Henry VIII"), assistant("A king of England. Ring 07700 900123.")],
                               questionTyped: true)
        let passed = try await CloudShield(names: nil).cleanEveryday(words, risk: [.dispute], model: { part in
            await handed.take(part)
            return ShieldModelResult(found: [])
        })
        let read = await handed.parts.joined(separator: "\n")
        #expect(read.contains("my sister"))
        #expect(read.contains("Henry VIII"))
        #expect(!read.contains("A king of England"))
        // An answer that doesn't say what was put back into it is cleaned as any words are.
        #expect(passed.words.history.count == 2)
        #expect(!passed.words.history.contains { $0.text.contains("900123") })
    }
}

@Suite("Everyday questions: an AI's own answer goes back as it wrote it")
struct EverydayAnswerBackTests {
    private let shop = "Try Thimble Tools at 22 Beech Road, LS6 2AB, on 0113 496 0000. Ask about dust if anyone has asthma. It costs £12.50."
    private let phone = "07700 900123"

    /// An answer with what Inglenook put back into it.
    private func answer(_ text: String, putBack: [String] = []) -> ConversationTurn {
        ConversationTurn(role: .assistant, text: text, putBack: putBack)
    }

    private func clean(_ question: String, _ history: [ConversationTurn], risk: Set<EverydayRisk.Kind> = [],
                       found: [ShieldFinding] = []) async throws -> CloudShielded {
        try await CloudShieldTests.shield().cleanEveryday(CloudWords(question: question, history: history, questionTyped: true),
                                                          risk: risk, model: CloudShieldTests.pointing(at: found))
    }

    @Test(arguments: [[], [.dispute]] as [Set<EverydayRisk.Kind>])
    func whatOnlyTheAIWroteStays(_ risk: Set<EverydayRisk.Kind>) async throws {
        let passed = try await clean("Are they open late?", [user("Who sells sanders?"), answer(shop)], risk: risk)
        #expect(passed.words.history == [user("Who sells sanders?"), assistant(shop)])
        #expect(passed.words.question == "Are they open late?")
        #expect(passed.removed.isEmpty)
    }

    @Test func aDetailOfThePersonsHasOneLabelInTheQuestionAndTheAnswer() async throws {
        // Given in a later message than the answer it was put back into.
        let passed = try await clean("Can you ring me on \(phone)?", [user("Can you ring people?"), answer("I can't ring \(phone).", putBack: [phone])])
        #expect(passed.words.question == "Can you ring me on [phone number 1]?")
        #expect(passed.words.history.last?.text == "I can't ring [phone number 1].")
        #expect(passed.restoring.unmasking("Is it [phone number 1]?") == "Is it \(phone)?")
        // Taken out of the person's words is enough: the answer needn't say it was put back.
        let unsaid = try await clean("Thanks", [user("Ring \(phone)"), answer("I can't ring \(phone). Try 0113 496 0000.")])
        #expect(unsaid.words.history.map(\.text) == ["Ring [phone number 1]", "I can't ring [phone number 1]. Try 0113 496 0000."])
    }

    @Test func aDetailPutBackIsTakenOutWhenItsMessageIsNotAmongThem() async throws {
        let passed = try await clean("Thanks", [user("And a poster?"), answer("Lost cat. Ring \(phone), or 0113 496 0000.", putBack: [phone])])
        #expect(passed.words.history.last?.text == "Lost cat. Ring [private detail 1], or 0113 496 0000.")
        #expect(passed.restoring.unmasking("[private detail 1]") == phone)
    }

    @Test func aNameApplesModelPointsAtHasOneLabelToo() async throws {
        let passed = try await clean("What next?", [user("My friend Juno is getting divorced"), answer("Juno could see a solicitor.", putBack: ["Juno"])],
                                     risk: [.dispute], found: [ShieldFinding("Juno", .otherName)])
        #expect(passed.words.history.map(\.text) == ["My friend [person 1] is getting divorced", "[person 1] could see a solicitor."])
    }

    @Test func theFamilysNamesAndWordsAreLabels() async throws {
        let named = try await clean("Thanks", [user("A name badge, please"), answer("Percy, of Thimble Tools, 0113 496 0000")])
        #expect(named.words.history.last?.text == "Child B, of Thimble Tools, 0113 496 0000")
        var rules = ShieldRules.standard
        rules.setWord(ShieldWord(text: "Project Heron"))
        let words = CloudWords(question: "Thanks", history: [user("A title, please"), answer("Project Heron: 0113 496 0000")], questionTyped: true)
        let own = try await CloudShieldTests.shield(rules: rules).cleanEveryday(words, risk: [], model: nil)
        #expect(own.words.history.last?.text == "[private detail 1]: 0113 496 0000")
    }

    @Test func anAmountIsNotTheStartOfAnother() async throws {
        let passed = try await clean("And for lunch?", [user("What can I cook for £5?"), answer("For £5, eggs. A chicken is £5.50.")])
        #expect(passed.words.history.map(\.text) == ["What can I cook for [amount 1]?", "For [amount 1], eggs. A chicken is £5.50."])
    }

    @Test func thePersonsOwnMessagesAreCleanedInFull() async throws {
        let passed = try await clean("Thanks", [user("Percy has asthma. Ring 0113 496 0000."), answer("Noted.")])
        #expect(passed.words.history.map(\.text) == ["Child B has [health detail 1]. Ring [phone number 1].", "Noted."])
    }

    @Test func aSecurityCodeIsNeverPassedOn() async throws {
        let passed = try await clean("Thanks", [user("What does a text from a bank look like?"), answer("Your verification code is 482913")])
        #expect(passed.words.history.first == user("What does a text from a bank look like?"))
        #expect(!passed.words.history.map(\.text).joined().contains("482913"))
    }

    /// Outside the everyday lane no turn says what was put back, so every pattern reads an answer.
    @Test func theFamilysLaneCleansAnAnswerInFull() async throws {
        let words = CloudWords(question: "Is Percy free after Alex's meeting?", history: [user("Who sells sanders?"), assistant(shop)])
        let shield = CloudShieldTests.shield()
        let plain = try shield.plainClean(words)
        let read = try await shield.clean(words, model: CloudShieldTests.pointing(at: []))
        for passed in [plain, read] {
            #expect(passed.words.question == "Is Child B free after Adult A's meeting?")
            let told = passed.words.history.last?.text ?? ""
            for gone in ["22 Beech Road", "LS6 2AB", "0113 496 0000", "asthma", "£12.50"] { #expect(!told.contains(gone), "\(gone)") }
            #expect(told.contains("[phone number 1]"))
        }
        #expect(try shield.plainClean(CloudWords(question: "The policy is 1234 5678 9012")).words.question == "The policy is [account number 1]")
    }

    @Test func anAnswerSaysWhatIsPutBackIntoIt() {
        let passed = CloudShielded(words: CloudWords(question: "Thanks"),
                                   labels: ["[phone number 1]": phone, "[postcode 1]": "LS6 2AB", "Child B": "Percy"], removed: [])
        #expect(passed.putBack(in: "Child B can ring [Phone number 1].") == [phone])
        #expect(passed.putBack(in: "Hello.") == [])
        let told = EverydayHistory.told([EverydayHistory.Said(words: "Hi", isEveryday: true, reply: "Ring \(phone).", putBack: [phone])])
        #expect(told.turns.last?.putBack == [phone])
    }
}

@Suite("Text copied from a screenshot")
struct ScreenWordsTests {
    @Test func thePhonesOwnLinesAreDropped() {
        #expect(ScreenWords.tidied("20:56\n" + partsList + "\nAsk Claude") == partsList)
        #expect(ScreenWords.tidied("20:56 5G 87%\n\n" + partsList) == partsList)
    }

    @Test func theirOwnWordsAreLeftAlone() {
        let timetable = "9:00\nMaths\n10:00\nEnglish"
        #expect(ScreenWords.tidied(timetable) == timetable)
        #expect(ScreenWords.tidied(partsList) == partsList)
        #expect(ScreenWords.tidied("Send") == "Send")
        #expect(ScreenWords.tidied("20:56\nSend") == "20:56\nSend")
    }
}

@Suite("The shield: Apple's check in smaller parts")
struct ShieldSmallerPartsTests {
    private struct TooMuch: Error {}

    @Test func aPartItGaveUpOnIsReadAgainInPieces() async throws {
        let long = Array(repeating: "Which graphics card suits a small case and a quiet fan?", count: 30).joined(separator: " ")
        #expect(long.count > CloudShield.smallPartLength)
        #expect(long.count <= CloudShield.partLength)
        let words = CloudWords(question: long, questionTyped: true)
        let passed = try await CloudShield(names: nil).clean(words, model: { part in
            guard part.count <= CloudShield.smallPartLength else { throw TooMuch() }
            return ShieldModelResult(found: [])
        })
        #expect(!passed.words.question.isEmpty)
        // When no piece can be read, nothing goes.
        await #expect(throws: CloudShieldStop.modelFailed) {
            _ = try await CloudShield(names: nil).clean(words, model: { _ in throw TooMuch() })
        }
    }

    @Test func onePieceItCannotReadIsReadByTheSentence() async throws {
        let bad = "The red cagoule is by the door and the wellies are on the step."
        let words = CloudWords(question: bad + " " + String(repeating: "Is there a path by the river? ", count: 8), questionTyped: true)
        #expect(words.question.count <= CloudShield.smallPartLength)
        _ = try await CloudShield(names: nil).clean(words, model: { part in
            guard part.count <= CloudShield.smallestPartLength else { throw TooMuch() }
            return ShieldModelResult(found: [])
        })
        // Still refused by itself, nothing goes.
        await #expect(throws: CloudShieldStop.modelFailed) {
            _ = try await CloudShield(names: nil).clean(words, model: { part in
                guard !part.contains("cagoule") else { throw TooMuch() }
                return ShieldModelResult(found: [])
            })
        }
    }

    @Test func itSaysWhatToDo() {
        let said = CloudShieldStop.modelFailed.localizedDescription
        #expect(said.contains("nothing was sent"))
        #expect(said.contains("shorter messages"))
        #expect(said.contains("What is taken out"))
        // The same words are read the same way, so trying again is no use.
        #expect(!said.contains("once more"))
    }
}
