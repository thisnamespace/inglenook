import Foundation
@testable import InglenookCore
import Testing

/// "Yes", said or typed, as good as a tap for what Inglenook offers (Michael, 30 Dec 2026). Everything said is invented.
@Suite("A yes in words") struct SpokenOfferTests {
    static let boiler = SpokenOffer.Choice(id: "a", name: "Why is the boiler pressure low? boiler")
    static let paint = SpokenOffer.Choice(id: "b", name: "Paint for the hall paint")
    static let one = SpokenOffer(.goBack, choices: [boiler])
    static let two = SpokenOffer(.goBack, choices: [boiler, paint])

    static func read(_ said: String, _ offer: SpokenOffer = one) -> OfferAnswer? { OfferAnswer.read(said, to: offer, isOwnWords: true) }

    // MARK: The phrases

    @Test(arguments: ["yes", "Yes please.", "yeah", "go on", "Go on then", "go back to it", "Yes, go back to it", "carry on with that one", "OK", "sure, go ahead",
                      "Oh yes please", "Yes thanks", "that\u{2019}s the one", "the boiler one", "the first one", "go back to the boiler one"])
    func theseAccept(said: String) { #expect(Self.read(said) == .yes(["a"]), "\(said)") }

    @Test(arguments: ["no", "No thanks", "leave it", "stay here", "no, leave it", "not now", "Never mind", "don\u{2019}t"])
    func theseDecline(said: String) { #expect(Self.read(said) == .no, "\(said)") }

    /// Anything more than an answer is a new question.
    @Test(arguments: ["yes but add milk to the list", "What's on tomorrow?", "no, make it 6pm", "is the boiler on?", "boiler", "go back to school shopping list",
                      "yes or no?", "carry the shopping in", "the third one", "", "no yes"])
    func theseAreNewQuestions(said: String) { #expect(Self.read(said) == nil, "\(said)") }

    @Test func withTwoItSaysWhichOrAsks() {
        #expect(Self.read("yes", Self.two) == .which(["a", "b"]))
        #expect(Self.read("go back to it", Self.two) == .which(["a", "b"]))
        #expect(Self.read("the first one", Self.two) == .yes(["a"]))
        #expect(Self.read("second", Self.two) == .yes(["b"]))
        #expect(Self.read("the last one", Self.two) == .yes(["b"]))
        #expect(Self.read("the one about the paint", Self.two) == .yes(["b"]))
        #expect(Self.read("Boilers", Self.two) == .yes(["a"]))
        #expect(Self.read("the garden one", Self.two) == nil)
        #expect(Self.read("no", Self.two) == .no)
    }

    @Test func eachKindHasItsOwnWords() {
        let calendars = SpokenOffer(.hideCalendar, choices: [.init(id: "g", name: "Family (Google)"), .init(id: "s", name: "School")])
        #expect(Self.read("yes", calendars) == .yes(["g", "s"]))
        #expect(Self.read("hide the google one", calendars) == .yes(["g"]))
        #expect(Self.read("both of them", calendars) == .yes(["g", "s"]))
        #expect(Self.read("keep both", calendars) == .no)
        #expect(Self.read("yes, carry on", SpokenOffer(.overLimit)) == .yes([]))
        #expect(Self.read("use the phone's AI", SpokenOffer(.phonesAI)) == .yes([]))
        #expect(Self.read("split it", SpokenOffer(.splitConversation, takesPlainYes: false)) == .yes([]))
        #expect(Self.read("hide it", SpokenOffer(.splitConversation)) == nil)
    }

    /// With a question of its own in the answer above, a plain yes is for that.
    @Test func aPlainYesIsNotTakenWhereItCouldBeForSomethingElse() {
        var offer = Self.one
        offer.takesPlainYes = false
        #expect(Self.read("yes", offer) == nil && Self.read("no", offer) == nil && Self.read("yes please", offer) == nil)
        #expect(Self.read("go back to it", offer) == .yes(["a"]))
    }

    // MARK: Whose words

    /// Words out of an email, a capture, a pasted text, Siri or a brain answer nothing, whatever the offer.
    @Test func onlyThePersonsOwnWordsCount() {
        for kind in OfferKind.allCases {
            for said in ["yes", "no", "go back to it", "confirm"] {
                #expect(OfferAnswer.read(said, to: SpokenOffer(kind), isOwnWords: false) == nil, "\(kind), \(said)")
            }
        }
    }

    // MARK: What a word is never enough for

    static func action(_ tool: String, others: Bool = false, mail: Bool = false) -> ProposedAction {
        var action = ProposedAction(tool: tool, arguments: [:], fromMail: mail)
        action.fromOthers = others
        return action
    }

    static func needsTap(_ kind: OfferKind) -> Bool {
        ["yes", "yes please", "go ahead", "do it", "confirm it"].allSatisfy { said in Self.read(said, SpokenOffer(kind)) == .needsTap }
            && kind.tapWords.contains("needs your tap") && Self.read("no", SpokenOffer(kind)) == nil
    }

    @Test func aDeleteNeedsATap() {
        for tool in ["calendar.delete", "calendar.deleteMany", "calendar.deleteCalendars", "reminders.deleteMany", "reminders.deleteLists", "photos.delete"] {
            #expect(OfferKind.of(Self.action(tool)) == .deletes, "\(tool)")
        }
        #expect(Self.needsTap(.deletes))
    }

    @Test func anythingThatLeavesTheDeviceNeedsATap() {
        for tool in ["messages.draft", "mail.draft", "calendar.invite", "shortcuts.run"] { #expect(OfferKind.of(Self.action(tool)) == .leavesDevice, "\(tool)") }
        #expect(Self.needsTap(.leavesDevice))
    }

    @Test func wordsSomeoneElseWroteNeedATap() {
        #expect(OfferKind.of(Self.action("calendar.create", others: true)) == .othersWords)
        #expect(OfferKind.of(Self.action("reminders.create", mail: true)) == .othersWords)
        for proposer in [Proposer.capture, .pastedAnswer, .family, .macApp] {
            #expect(OfferKind.of(Self.action("calendar.create"), from: proposer) == .othersWords, "\(proposer)")
        }
        #expect(Self.needsTap(.othersWords))
    }

    @Test func whatChangesLaterByItselfNeedsATap() {
        #expect(OfferKind.of(Self.action(HomeTools.automate)) == .changesLater)
        #expect(OfferKind.of(Self.action(CheckInChange.tool)) == .changesLater)
        #expect(Self.needsTap(.changesLater))
    }

    @Test func moneyNeedsATap() {
        #expect(OfferKind.of(Self.action(BuildTools.bill)) == .money)
        #expect(Self.needsTap(.money))
    }

    @Test func aLockAtHomeNeedsATap() {
        #expect(OfferKind.of(Self.action(HomeTools.secure)) == .homeLock)
        #expect(Self.needsTap(.homeLock))
    }

    /// No action a brain may propose is confirmed by a word by what it is: only once it has been said back (`SpokenYesTests`).
    @Test func noCardIsConfirmedByAWord() {
        for tool in ToolDescriptor.all { #expect(!OfferKind.of(Self.action(tool.id)).takesWords, "\(tool.id)") }
        #expect(Self.needsTap(.change))
        #expect(OfferKind.allCases.filter(\.takesWords) == [.goBack, .hideCalendar, .splitConversation, .phonesAI, .overLimit, .planDinner, .shopForDinner, .addQuestion, .addBook, .addToHome, .keepFromPrivate, .addAsked, .changeAsked, .deleteAsked, .sendAsked])
    }

    // MARK: Asked out loud

    @Test func theQuestionNamesWhatItWasAbout() {
        let calendar = ThreadStartTests.calendar, now = ThreadStartTests.at(11, 9)
        func words(_ found: [GoBackWords.Conversation]) -> String? { GoBackWords.question(found, now: now, calendar: calendar) }
        let boiler = GoBackWords.Conversation(about: "boiler", title: "Why is the boiler pressure low?", lastUsed: ThreadStartTests.at(9, 20))
        let paint = GoBackWords.Conversation(about: "paint", title: "Paint for the hall", lastUsed: ThreadStartTests.at(10, 20))
        #expect(words([boiler]) == "Do you mean the one about the boiler on Tuesday? I can go back to it.")
        #expect(words([boiler, paint]) == "Do you mean the one about the boiler on Tuesday or the one about the paint yesterday? I can go back to either.")
        // Two about the same thing are told apart by their titles.
        let second = GoBackWords.Conversation(about: "boiler", title: "Boiler service", lastUsed: ThreadStartTests.at(1, 9))
        let both = words([boiler, second]) ?? ""
        #expect(both.contains("the one about \u{201C}Boiler service\u{201D} on 1 March") && !both.contains("the one about the boiler"))
        #expect(words([]) == nil)
    }

    @Test func aMatchSaysTheWordItWasFoundBy() {
        let found = PickUpThreadTests.shelf.pickUps("Is the boiler\u{2019}s pressure still low?", names: [])
        #expect(found.map(\.id) == [PickUpThreadTests.id("boiler")])
        #expect(["boiler", "pressure"].contains(found.first?.about ?? ""))
    }

    @Test func aNewConversationIsAskedForInSoManyWords() {
        for said in ["Start a new conversation", "New conversation please", "Let\u{2019}s start a new conversation"] { #expect(NewConversationWords.asks(said), "\(said)") }
        for said in ["Start a new shopping list", "What's new?", "Start a new conversation about paint"] { #expect(!NewConversationWords.asks(said), "\(said)") }
    }

    // MARK: The app keeps to it

    @Test func theAppReadsAnAnswerFirstAndOnlyFromThePerson() throws {
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: model))
        let answer = try #require(say.range(of: "await answerOffer(asked"))
        let start = try #require(say.range(of: "startThread(from: way"))
        #expect(answer.lowerBound < start.lowerBound)
        let offers = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Offers.swift")
        let read = try #require(OutsideClearingSourceTests.body(of: "    func answerOffer(", in: offers))
        #expect(read.contains("guard !handedOver") && read.contains("live.after == exchanges.last?.id"))
        // A word never reaches what a tap on Confirm does.
        #expect(!offers.contains("confirm(") && !offers.contains("perform("))
    }
}
