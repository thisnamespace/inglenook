import Foundation
import Testing
@testable import InglenookCore

/// Which jobs are the Claude app's, and which everyday questions are looked at first.
struct EverydayTooBigTests {
    @Test(arguments: [
        "create me a game", "Make me a snake game in Python", "Build a website for my cake business", "Can you code an app that tracks my runs",
        "write a program to sort my photos", "Create a chatbot", "make a web page about dinosaurs", "Write me a script to rename files",
        "Please develop a mobile app for my school", "design me a platform game", "Generate a dashboard for my shop", "build me a browser extension"
    ])
    func buildingIsForTheClaudeApp(_ said: String) { #expect(EverydayTooBig.read(said) == .building, "\(said)") }

    @Test(arguments: ["Write a novel about a lost fox", "write me a 10,000 word essay on Rome", "Write a full-length play"])
    func soIsAVeryLongPiece(_ said: String) { #expect(EverydayTooBig.read(said) == .longWriting, "\(said)") }

    @Test(arguments: [
        "Make up a game for the kids to play in the garden", "create a treasure hunt game", "Make a party game for ten children", "What is a good board game for six?",
        "how do I make an app?", "What does this code do: print(1)", "Explain what a website is", "Write a script for a school play", "Write a 500 word essay on Rome",
        "make me a workout program", "Create a quiz about space", "Write an email to my landlord", "what's the dress code for a christening", "Who won the game last night?",
        "make a meal plan for a week", "Create a revision timetable", "write a bedtime story about a dragon", "How do I write a macro in Excel?", "Best games for the Switch"
    ])
    func theRestAreAnswered(_ said: String) { #expect(EverydayTooBig.read(said) == nil, "\(said)") }

    @Test func itSaysWhereToGo() {
        for job in EverydayTooBig.allCases {
            #expect(job.words.contains("Claude app"))
            #expect(!job.words.contains("\u{2014}"))
        }
    }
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
    "where can I buy a rolling pin", "my rolling pin is cracked", "where is my safety pin", "how do I clean my rolling pin", "my pin badge has come off",
    "a recipe for pain au chocolat for my kids", "is pain perdu a good breakfast for my family",
    "is my tablet charged", "my son charged his phone", "how long until my kid's tablet is charged",
    "has my son's phone been charged", "my dad was charged £40 to park", "can we claim compensation if the train was late",
    "what temperature should I roast a chicken for my family", "the best oven temperature for my mum's scones",
    "which swimming stroke should my son learn first", "what period were the Tudors, for my daughter's homework",
    "are trans fats bad for my family", "is wood-fired pizza hard to make with my kids",
    "my son wants to be a police officer, what training is there",
]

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
    "my pin number is 4821", "my pin is 4821", "the gate pin: 4821", "what's my bank pin", "pin number is 4821", "what is our netflix pin",
    "my son has a pain in his tummy", "my daughter has a temperature", "my brother was charged with assault",
    "has my dad been charged", "we claim universal credit", "my mum had a stroke while swimming",
    "my daughter's periods are very heavy",
    "my daughter has been cutting herself", "my son says he wants to die", "I've been cutting myself", "I want to die",
    "my mum took an overdose", "my husband punches me", "he kicked me last night", "my dad punched him",
    "we're struggling to pay the rent", "I can't afford the heating",
    "Dear Gran, thank you so much for the jumper, which fits well and is very warm indeed. We loved having you to stay and hope you will come again soon. Yours sincerely, Juno",
]

struct EverydayRiskTests {
    /// A condition named after someone doesn't hide a name that comes after it.
    @Test(arguments: ["What is Parkinson's disease? Sarah's depression is worse", "Is Bell's anxiety scale any good for Tom's anxiety?",
                      "Zoë has been diagnosed with depression"])
    func aNameLaterOnIsSeen(question: String) {
        #expect(!EverydayRisk.found(question: question).isEmpty, "\(question)")
    }

    @Test(arguments: ordinary) func anOrdinaryQuestionGoesAtOnce(_ question: String) {
        #expect(EverydayRisk.found(question: question) == [], "\(question)")
    }

    @Test(arguments: personal) func aPersonalOneIsLookedAtFirst(_ question: String) {
        #expect(!EverydayRisk.found(question: question).isEmpty, "\(question)")
    }

    @Test func theTalkBeforeCounts() {
        let before = [ConversationTurn(role: .user, text: "my sister's divorce is getting nasty")]
        #expect(EverydayRisk.found(question: "what can she do next", history: before).contains(.dispute))
    }

    @Test func anOrdinaryOneNeverWaitsForTheModel() async throws {
        let shield = CloudShield(names: nil)
        let words = CloudWords(question: "What's the best way to cook rice? Ring me on 07700 900123", questionTyped: true)
        let passed = try await shield.cleanEveryday(words, risk: [], model: nil)
        #expect(!passed.words.question.contains("900123"))
        // One that must be looked at stops when it can't be.
        await #expect(throws: CloudShieldStop.modelUnavailable) { _ = try await shield.cleanEveryday(words, risk: [.health], model: nil) }
    }
}
