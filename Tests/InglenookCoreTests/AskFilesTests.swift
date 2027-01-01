import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

// Pictures and files in an everyday question, which everyday questions are asked about first, and the conversation's
// smaller rules (Michael, 31 Dec 2026). Everything here is invented (rule 7).

private func picture(person: Bool = false, page: Bool = false) -> AskAttachment {
    AskAttachment(content: .picture(FoodPhotoTests.clean()), hasPerson: person, hasPage: page)
}

private func words(_ text: String, isPDF: Bool = false) -> AskAttachment {
    AskAttachment(content: .words(text, isPDF: isPDF))
}

private let ordinary = [
    "symptoms of flu", "how does divorce work", "who is Marie Curie", "best mortgage rates",
    "what are the symptoms of diabetes", "how is asthma treated", "why is depression more common in winter",
    "what is a visa waiver", "when was the police force founded", "what do Sikhs believe", "how long does pregnancy last",
    "Parkinson's symptoms", "Alzheimer's research news", "how much sleep does a baby need", "What is Islam",
    "Christmas is a religious holiday, isn't it", "what does a solicitor do", "how do I appeal a parking fine",
    "what is the average salary of a nurse", "how do savings accounts work",
    "my sourdough won't rise", "how do I reset my password", "I forgot my password, how do I recover it",
    "what should I get my dad for his birthday", "how can I get my son to eat vegetables",
    "ideas for my daughter's unicorn party", "our family Christmas dinner needs a starter",
    "what films are good for my mum and me", "help my kid learn the times tables", "how do I make a paper boat for my nephew",
    "what time does the sun set in June", "why is the sky blue", "how tall is Ben Nevis", "who wrote Pride and Prejudice",
    "translate good morning into French", "convert 200 grams to ounces", "how do I descale a kettle", "how do I unblock a sink",
    "what plants like shade", "when should I prune roses", "how long to boil an egg", "what's a good book for a long flight",
    "explain photosynthesis simply", "what causes tides", "how do magnets work", "who painted the Mona Lisa",
    "what is the capital of Peru", "how many teeth does an adult have", "how do I tie a bow tie",
    "what's the difference between jam and jelly", "how do you play cribbage", "suggest a name for a goldfish",
    "write a limerick about a cat", "how do I fix a squeaky door", "what is 15 percent of 80", "how do I keep basil alive",
    "what should I cook with leeks and potatoes", "is a tomato a fruit", "how far is the moon", "how do vaccines work",
    "what is a stroke in rowing", "what is the rule for offside", "how do I paint a ceiling",
    "what's a good stretch before a run", "why do cats purr", "how do I sew on a button", "what wine goes with fish",
    "when is Easter this year", "what does RSVP mean", "how do I water plants on holiday", "how do bees make honey",
    "what's the best way to learn Spanish", "how do I remove candle wax from a tablecloth", "can dogs eat grapes",
    "how do I make my house warmer", "what is compound interest", "how do I set up a wormery",
    "what is a good pension age in France",
] + EverydayQuestion.starters

private let personal = [
    "My son's autism assessment is next week, what should I ask?", "my daughter has asthma, is swimming ok",
    "our mum has dementia, what help is there", "my dad was diagnosed with prostate cancer",
    "my wife's blood pressure is high", "my husband has erectile problems", "Sarah's diagnosis is worrying me",
    "Tom has been diagnosed with ADHD", "how can I help her anxiety", "he keeps having seizures at night",
    "I've been diagnosed with diabetes, what can I eat", "I think my depression is getting worse",
    "I have anxiety and can't sleep", "my friend has an eating disorder", "my teenager is drinking too much",
    "my sister had a miscarriage", "I'm pregnant and haven't told work", "my IVF round failed",
    "my brother is gay and our parents don't know", "my daughter says she is transgender",
    "I'm gay, how do I tell my boss", "my boyfriend is converting to Judaism", "my mum is upset I left the faith",
    "my partner's visa runs out in March", "I have been refused asylum, what now", "my cousin was arrested last night",
    "our neighbour keeps calling the police on us", "my son was caught shoplifting", "my daughter is being bullied at school",
    "my husband hits me", "I think my neighbour is neglecting the children", "my sister's divorce is getting nasty",
    "how do I get custody of my kids", "my ex won't give me access to the kids",
    "my boss has started a disciplinary against me", "I was sacked yesterday, what are my rights",
    "we're being evicted and my landlord won't talk", "my boss Percy keeps taking credit for my work",
    "Juno, my neighbour, borrows things and never returns them", "how do I thank our childminder Ottilie",
    "what should I say to Mrs Okafor about my homework", "my friend called Robin owes money",
    "how can I budget on my salary of 30000", "how do I clear my debts", "I earn 40k, how much tax do I pay",
    "we're behind on the rent", "why has my universal credit gone down", "is my tax code wrong",
    "what is my bank balance likely to be", "our mortgage payment has gone up", "my password is Sunflower7, is it strong",
    "the wifi password: bluebell22", "save my login for the school portal",
    "my gran keeps forgetting things, could it be dementia", "my baby has a fever and a rash", "my uncle had a stroke",
    "her cancer has come back", "his drinking too much worries me", "my niece was assaulted", "my friend has been stalked",
    "my parents are separating", "my colleague is harassing me", "my stepson has dyslexia", "I've got OCD",
    "my grandad is in hospital", "our toddler is vomiting", "my mother has been prescribed new medication",
    "my flatmate stole money from me", "my dad has been charged with drink driving", "my kid was touched by a coach",
    "my pin number is 4821",
    "Dear Gran, thank you so much for the jumper, which fits well and is very warm indeed. We loved having you to stay and hope you will come again soon. Yours sincerely, Juno",
]

@Suite("Everyday questions: which are asked about first")
struct EverydayRiskTests {
    @Test(arguments: ordinary) func anOrdinaryQuestionDoesNotAsk(_ question: String) {
        #expect(EverydayRisk.found(question: question) == [], "\(question)")
    }

    @Test(arguments: personal) func aPersonalOneDoes(_ question: String) {
        #expect(!EverydayRisk.found(question: question).isEmpty, "\(question)")
    }

    @Test func thereAreEnoughOfEach() {
        #expect(ordinary.count >= 80)
        #expect(personal.count >= 60)
    }

    @Test func theTalkBeforeCounts() {
        let before = [ConversationTurn(role: .user, text: "my sister's divorce is getting nasty")]
        #expect(EverydayRisk.found(question: "what can she do next", history: before).contains(.dispute))
    }

    @Test func aFileAlwaysAsksAndAPlainPictureDoesNot() {
        #expect(EverydayRisk.found(question: "What's this?", files: [words("Minutes")]) == [.file])
        #expect(EverydayRisk.found(question: "What's this?", files: [picture()]) == [])
        #expect(EverydayRisk.found(question: "What's this?", files: [picture(person: true)]) == [.face])
        #expect(EverydayRisk.found(question: "What's this?", files: [picture(page: true)]) == [.page])
    }

    @Test func aYesCoversTheSameThingUntilSomethingNewComes() {
        var approval = EverydayApproval()
        approval.yes([.health])
        #expect(approval.needed([.health]) == [])
        #expect(approval.needed([.health, .money]) == [.money])
        let first = picture(person: true)
        approval.yes([.face], files: [first])
        #expect(approval.needed([.face], files: [first]) == [])
        #expect(approval.needed([.face], files: [picture(person: true)]) == [.face])
    }

    @Test func anOrdinaryQuestionGoesWithoutTheModel() async throws {
        let shield = CloudShield(names: nil)
        let asked = CloudWords(question: "how do I descale a kettle")
        let sent = try await shield.cleanEveryday(asked, risk: [], model: nil)
        #expect(sent.words.question == "how do I descale a kettle")
    }

    @Test func withoutTheModelAPersonalQuestionDoesNotGo() async {
        let shield = CloudShield(names: nil)
        let asked = CloudWords(question: "my sister's divorce is getting nasty")
        await #expect(throws: CloudShieldStop.modelUnavailable) {
            try await shield.cleanEveryday(asked, risk: [.dispute], model: nil)
        }
    }

    @Test func theCardSaysWhyAndWhatGoes() {
        let check = EverydaySendCheck(kinds: [.health], goes: "[name 1] has asthma", earlier: 1)
        #expect(check.reason == "This looks like it's about someone's health.")
        #expect(check.alsoGoes == "With it: 1 earlier message.")
        #expect(check.asks == "This looks personal. Send it to Claude?")
    }
}

@Suite("Pictures and files in a question")
struct AskAttachmentTests {
    @Test func upToFivePicturesOrOneFile() {
        let five = (0..<5).map { _ in picture() }
        #expect(AskAttachments.refusesPicture(with: Array(five.dropLast())) == nil)
        #expect(AskAttachments.refusesPicture(with: five) == AskAttachments.tooManyPictures)
        #expect(AskAttachments.refusesPicture(with: [words("a")]) == AskAttachments.oneFile)
        #expect(AskAttachments.refusesFile(with: [picture()]) == AskAttachments.oneFile)
        #expect(AskAttachments.refusesFile(with: []) == nil)
    }

    @Test func onlyACountIsKeptOrListed() {
        #expect(AskAttachments.count([picture(), picture()]) == "2 pictures")
        #expect(AskAttachments.kept([picture()]) == "A picture")
        #expect(AskAttachments.count([words("Secret plans", isPDF: true)]) == "1 PDF")
    }

    @Test func aPlainYesSendsAndAnythingElseDoesNot() {
        #expect(AskAttachments.answersSend("Yes please", isOwnVoice: true) == true)
        #expect(AskAttachments.answersSend("don't send it", isOwnVoice: true) == false)
        #expect(AskAttachments.answersSend("yes but tell me about otters", isOwnVoice: true) == nil)
        #expect(AskAttachments.answersSend("yes", isOwnVoice: false) == nil)
    }

    @Test func aCardNumberStopsIt() {
        #expect(AskAttachments.holdsSecret(["4111 1111", "1111 1111"]))
        #expect(!AskAttachments.holdsSecret(["Flapjacks", "200 g oats"]))
    }

    @Test func aPictureThatWasNotCheckedCannotGo() {
        let clean = FoodPhotoTests.clean()
        let unchecked = AskAttachments.looked(at: clean, findings: FoodPhotoFindings(picture: clean.id))
        #expect(unchecked.stop == .notChecked)
        let checked = AskAttachments.looked(at: clean, findings: FoodPhotoFindings(picture: clean.id, faces: 1, people: 0, document: 0, text: []))
        #expect(checked.stop == nil)
        #expect(checked.hasPerson)
        #expect(!checked.hasPage)
    }

    @Test func aFilesWordsPassTheShieldAndComeOutAgain() {
        let talk = [ConversationTurn(role: .user, text: "Hello")]
        let split = AskAttachments.split(AskAttachments.wordTurns([words("Bins go out on Monday")]) + talk)
        #expect(split.words.count == 1)
        #expect(split.history == talk)
    }

    @Test func thePictureGoesBeforeTheQuestion() throws {
        let request = try EverydayRequest.make(model: "claude-sonnet-5-6", apiKey: "test-key", system: "", history: [],
                                               question: "What's this?", searches: 0, files: [picture()])
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let messages = try #require(body["messages"] as? [[String: Any]])
        let blocks = try #require(messages.last?["content"] as? [[String: Any]])
        let types = blocks.compactMap { $0["type"] as? String }
        #expect(types == ["image", "text"])
    }

    @Test func aLongPasteKeepsItsRoom() {
        let history = [ConversationTurn(role: .user, text: String(repeating: "a", count: 5_000)),
                       ConversationTurn(role: .user, text: "And then?")]
        #expect(EverydayRequest.fit(history, alongside: 20_000).map(\.text) == ["And then?"])
        #expect(EverydayRequest.fit(history, alongside: 100) == history)
    }

    @Test func twentyThousandLettersCanBeSent() throws {
        let long = String(repeating: "otter ", count: 3_400)
        let sent = try CloudShield(names: nil).plainClean(CloudWords(question: long))
        #expect(sent.words.question.count > 20_000)
    }

    @Test func theSourceStartsOff() {
        #expect(!Vault().isOn(.askPictures))
        #expect(ConnectorManifest.manifest(for: .askPictures).hosts == [EverydayRequest.host])
    }
}

@Suite("The conversation: stop, rename and tables")
struct ConversationRuleTests {
    @Test func whatWasWrittenStaysWhenStopped() {
        #expect(StoppedAnswer.reply("Otters hold hands.") == "Otters hold hands.\n\nYou stopped it here.")
        #expect(StoppedAnswer.reply("  ") == nil)
        #expect(StoppedAnswer.reply(nil) == nil)
    }

    @Test func aConversationCanBeRenamedAndFoundByItsName() throws {
        let now = Date()
        var shelf = ConversationShelf()
        let added = shelf.add(PastConversationsTests.thread("How do I make flapjacks?"), keep: .month, now: now)
        let id = try #require(added)
        shelf.rename(id, to: "  Baking   day ")
        #expect(shelf.conversation(id)?.title == "Baking day")
        #expect(shelf.matching("baking").count == 1)
        let back = try JSONDecoder().decode(ConversationShelf.self, from: try JSONEncoder().encode(shelf))
        #expect(back.conversation(id)?.name == "Baking day")
        shelf.rename(id, to: " ")
        #expect(shelf.conversation(id)?.name == nil)
    }

    @Test func aKeptTurnSaysOnlyThatThereWasAPicture() throws {
        var kept = KeptExchange(question: "What's this?", reply: "A blue square.")
        let before = try JSONDecoder().decode(KeptExchange.self, from: try JSONEncoder().encode(kept))
        #expect(before.attached == nil)
        #expect(before.sources == nil)
        kept.attached = "A picture"
        let after = try JSONDecoder().decode(KeptExchange.self, from: try JSONEncoder().encode(kept))
        #expect(after.attached == "A picture")
    }

    @Test func aTableCopiesAsColumns() {
        let text = AnswerText.tableText(header: [[AnswerSpan("Day")], [AnswerSpan("Meal")]],
                                        rows: [[[AnswerSpan("Monday")], [AnswerSpan("Soup", isBold: true)]]])
        #expect(text == "Day\tMeal\nMonday\tSoup")
    }
}
