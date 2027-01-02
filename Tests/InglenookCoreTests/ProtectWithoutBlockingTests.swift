import Foundation
import Testing
@testable import InglenookCore

/// Rule 13: what the person typed goes with the private details taken out, and a question isn't refused for having one.
/// Every name, number and place is invented.
@Suite("Protect without blocking")
struct ProtectWithoutBlockingTests {
    private func typed(_ question: String, history: [ConversationTurn] = [], rules: ShieldRules = .standard) throws -> CloudShielded {
        try CloudShieldTests.shield(rules: rules).plainClean(CloudWords(question: question, history: history, questionTyped: true))
    }

    // MARK: What goes as it was typed

    @Test(arguments: [
        "We owe £212,000 on the mortgage at 4.6% and have £18,000 saved. Overpay or put it in a pension?",
        "I earn £52,000 and my partner earns £31,500. How much can we put into pensions?",
        "Our fix ends on 1 March 2028. When should we start looking?",
        "I started paying in on 14 March 2019. What is it worth at 5% a year?",
        "Can I give a 7 year old Calpol and ibuprofen together?",
        "I'm pregnant and have asthma. Can I take antihistamines?",
        "How long is chickenpox catching?",
        "How do I reset my password on a laptop?",
        "What is a one-time code and why does my bank send one?",
        "Is a password of 12 characters long enough?",
        "How does two-factor sign-in work?",
        "What's a good PIN to avoid?"
    ])
    func aPersonsOwnWordsGoAsWritten(_ question: String) throws {
        let clean = try typed(question)
        #expect(clean.words.question == question)
        #expect(clean.removed.isEmpty)
    }

    @Test func aTalkAboutMoneyKeepsItsFigures() throws {
        let said = [ConversationTurn(role: .user, text: "We owe £212,000 at 4.6%.", typed: true),
                    ConversationTurn(role: .assistant, text: "On £212,000, a year's interest is about £9,750."),
                    ConversationTurn(role: .user, text: "We could pay £300 a month more.", typed: true)]
        let clean = try typed("Is that better than a pension?", history: said)
        #expect(clean.words.history[0].text == said[0].text && clean.words.history[2].text == said[2].text)
        // An answer may say back what the person typed. Any other amount in it could be a source's, so it is a label.
        #expect(clean.words.history[1].text == "On £212,000, a year's interest is about [amount 1].")
    }

    @Test func wordsNobodyTypedHereKeepTheOldRule() throws {
        let shield = CloudShieldTests.shield()
        let pasted = CloudWords(question: "Pay £40 for the asthma clinic", history: [ConversationTurn(role: .user, text: "It was £20")])
        let clean = try shield.plainClean(pasted)
        #expect(clean.words.question == "Pay [amount 1] for the [health detail 1] clinic" && clean.words.history[0].text == "It was [amount 2]")
        // Nor a source's, beside a question that was typed.
        let item = ContextItem(id: "1", source: .reminders, title: "Pay £40 for the asthma clinic")
        let both = try shield.plainClean(CloudWords(question: "Is £40 a lot?", items: [item], questionTyped: true))
        #expect(both.words.question == "Is £40 a lot?" && !both.words.items[0].title.contains("£40") && !both.words.items[0].title.contains("asthma"))
    }

    @Test func aFamilysOwnChoiceForHealthWordsStands() throws {
        var rules = ShieldRules.standard
        rules.set(.label, for: .health)
        #expect(try typed("Can I run with asthma?", rules: rules).words.question == "Can I run with [health detail 1]?")
    }

    // MARK: What is taken out, and the rest goes

    @Test(arguments: [
        ("My password is sunshine22, is that strong?", "My password is (taken out), is that strong?", "sunshine22"),
        ("The wifi password is Marmalade. Is it too easy to guess?", "The wifi password is (taken out). Is it too easy to guess?", "Marmalade"),
        ("Is \u{201C}hunter-Two\u{201D} ok? My password for the shop is \u{201C}biscuits\u{201D} now", "", "biscuits"),
        ("PIN: 0417 doesn't work in the cash machine, why?", "PIN: (taken out) doesn't work in the cash machine, why?", "0417"),
        ("I got a text saying your verification code is 482913. Is it a scam?", "", "482913"),
        ("Is this safe to open? https://bank.example/reset-password?token=abc123", "", "abc123")
    ])
    func aSecretIsTakenOutAndTheRestGoes(_ question: String, _ goes: String, _ secret: String) throws {
        let clean = try typed(question)
        #expect(!clean.words.question.contains(secret))
        if !goes.isEmpty { #expect(clean.words.question == goes) }
        #expect(clean.removed.contains(.secret))
        // It is never put back, here or in the answer.
        #expect(!clean.labels.values.contains { $0.contains(secret) })
    }

    @Test func aBirthIsStillTakenOut() throws {
        for question in ["She was born on 14 March 2019, what year at school is she in?", "DOB 14/03/2019, when is the next jab?",
                         "His birthday is 14 March 2019, how old will he be in 2030?"] {
            let clean = try typed(question)
            #expect(!clean.words.question.contains("2019"), "\(question)")
            #expect(clean.removed.contains(.birthDate))
        }
    }

    @Test func aNumberThatMattersIsTakenOut() throws {
        let clean = try typed("I owe £900 on card 4929 1234 5678 9012, sort code 20-11-22. NI number AB 12 34 56 C. Ring 07700 900123 or a@b.example. Ideas?")
        for secret in ["4929", "9012", "20-11-22", "12 34 56", "07700", "a@b.example"] { #expect(!clean.words.question.contains(secret), "\(secret)") }
        #expect(clean.words.question.contains("£900") && clean.words.question.contains("Ideas?"))
    }

    @Test func aSchoolOrAClubNeverGoesEvenWhereNamesDo() throws {
        let shield = CloudShieldTests.shield(namesGo: true)
        let clean = try shield.plainClean(CloudWords(question: "What should Percy take to Hillside Primary School?", questionTyped: true))
        #expect(clean.words.question == "What should Percy take to [school 1]?")
    }

    // MARK: When a check still finds something, that part is left out

    @Test func sentencesAreCutWithNothingLost() {
        let text = "It cost £3.50. Is that fair? I think so\nDo you"
        #expect(CloudShield.sentences(of: text).joined() == text)
        #expect(CloudShield.sentences(of: text).first == "It cost £3.50.")
    }

    // MARK: Who reads the words first

    @Test func aPersonsOwnWordsDontWaitForATapWhenAppleCantFinish() async throws {
        let shield = CloudShieldTests.shield().withStandIn
        let own = try await shield.clean(CloudWords(question: "How do I settle a row with my sister?", questionTyped: true), model: nil)
        #expect(own.usedStandIn && !own.needsReading)
        let item = ContextItem(id: "1", source: .calendar, title: "Dentist")
        let withCalendar = try await shield.clean(CloudWords(question: "What's on?", items: [item], questionTyped: true), model: nil)
        #expect(withCalendar.needsReading)
        let pasted = try await shield.clean(CloudWords(question: "Dear all, the trip is off"), model: nil)
        #expect(pasted.needsReading)
        let quoted = [ConversationTurn(role: .user, text: "What's on?", typed: true), ConversationTurn(role: .assistant, text: "The dentist.")]
        #expect(try await shield.clean(CloudWords(question: "And then?", history: quoted, questionTyped: true), model: nil).needsReading)
    }

    @Test func anAdultIsAskedOnlyAboutAFaceAPageAFileOrALetter() {
        let all = Set(EverydayRisk.Kind.allCases)
        #expect(EverydayApproval().needed(all, fresh: all, isChild: false) == [.face, .page, .file, .pasted])
        // A child's device keeps its own limits.
        #expect(EverydayApproval().needed(all, fresh: all, isChild: true) == all)
        #expect(EverydayApproval().needed([.health]) == [.health])
    }

    // MARK: One detail, with a tap

    @Test func aDetailTakenOutMayGoOnceAndNothingElseDoes() throws {
        let question = "Write a note to Percy at 14 Larch Grove, or ring 07700 900123. Card 4929 1234 5678 9012."
        let shield = CloudShieldTests.shield(), words = CloudWords(question: question, questionTyped: true)
        let clean = try shield.plainClean(words)
        #expect(Set(clean.held.map(\.kind)) == [.name, .address, .phone])
        for detail in clean.held {
            var open = shield
            open.letting = detail
            let again = try open.plainClean(words)
            #expect(again.words.question.contains(detail.text))
            #expect(!again.held.contains(detail) && again.held.count == clean.held.count - 1)
            #expect(!again.words.question.contains("4929"))
            for other in clean.held where other != detail { #expect(!again.words.question.contains(other.text)) }
        }
        // Nothing is remembered.
        #expect(try shield.plainClean(words).words.question == clean.words.question)
    }

    @Test func aDetailLetGoStaysLabelledInTheCalendar() throws {
        var shield = CloudShieldTests.shield()
        shield.letting = HeldDetail(.name, "Percy")
        let item = ContextItem(id: "1", source: .calendar, title: "Percy swimming")
        let clean = try shield.plainClean(CloudWords(question: "A poem for Percy", items: [item], questionTyped: true))
        #expect(clean.words.question == "A poem for Percy" && !clean.words.items[0].title.contains("Percy"))
    }

    @Test(arguments: [ShieldDetail.secret, .accountNumber, .birthDate, .health, .amount])
    func someThingsNeverGo(_ kind: ShieldDetail) { #expect(HeldDetail(kind, "x") == nil) }
}
