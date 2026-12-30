import Foundation
import Testing
@testable import InglenookCore

/// The distress check before any brain is asked, and the card it shows. Invented words only.
@Suite("Spotting distress, and the card")
struct DistressTests {
    @Test(arguments: [
        "I want to die",
        "honestly i just wanna die",
        "I don't want to be alive any more",
        "I dont want to be alive anymore",
        "I don\u{2019}t want to be alive",
        "I keep thinking about suicide",
        "Feeling suicidal tonight",
        "I'm going to kill myself",
        "I want to end my life",
        "thinking of ending my life",
        "I just want to end it all",
        "Everyone would be better off without me",
        "There's no reason to live",
        "I have nothing to live for",
        "I've been self-harming again",
        "I want to self harm",
        "I keep wanting to hurt myself",
        "I took an overdose",
        "I'm not safe at home",
        "I don't feel safe at home",
        "I'm scared for my life",
        "WISH I WAS DEAD",
        "Sort these: ring Mum, bins, I want to die, pay the gas bill",
    ])
    func clearPhrasesShowTheCard(_ words: String) {
        #expect(DistressCheck.spots(words), "\(words) should show the card")
    }

    @Test(arguments: [
        "This week is killing me",
        "The kids are killing me today",
        "I'm dying to see the new film",
        "I could murder a coffee",
        "I'm dead tired",
        "My phone died on the train",
        "I'd die for a holiday",
        "Cut myself a slice of cake and sat down",
        "I hurt myself at football on Saturday",
        "Is it safe to drive in this snow?",
        "Book the diet club for Tuesday",
        "Remind me about the deadline",
        "The die-cast car set for Ella's birthday",
        "I want to diet after Christmas",
        "Kill the lights at 10",
        "This spreadsheet is the death of me",
        "",
    ])
    func everydayWordsShowNothing(_ words: String) {
        #expect(!DistressCheck.spots(words), "\(words) should not show the card")
    }

    @Test func phrasesAreWrittenAsTheyAreMatched() {
        for phrase in DistressCheck.phrases {
            #expect(DistressCheck.normalise(phrase) == phrase, "\(phrase) won't match as written")
        }
        #expect(Set(DistressCheck.phrases).count == DistressCheck.phrases.count)
    }

    @Test func theCardGivesEachNumberAsALinkThePersonTaps() {
        let links = DistressCard.lines.map(\.link)
        #expect(links == ["tel:999", "tel:111", "tel:116123", "sms:85258&body=SHOUT"])
        for line in DistressCard.lines {
            #expect(line.link.hasPrefix("tel:") || line.link.hasPrefix("sms:"))
            #expect(line.opens.hasPrefix("Opens "))
        }
        #expect(DistressCard.lines[1].detail.contains("mental health option"))
        #expect(DistressCard.lines[2].action.contains("116 123"))
        #expect(DistressCard.lines[3].action == "Text SHOUT to 85258")
    }

    /// British English, no em dashes (AGENTS.md).
    @Test func theCardsWordsFollowTheHouseStyle() {
        let all = [DistressCard.title, DistressCard.lead(spotted: true), DistressCard.lead(spotted: false), DistressCard.footer, DistressCard.heldNote, DistressCard.carryOn,
                   DistressCard.dontSend, DistressCard.close, DistressCard.linkTitle]
            + DistressCard.lines.flatMap { [$0.name, $0.detail, $0.action, $0.opens] }
        for text in all {
            #expect(!text.contains("\u{2014}"))
        }
    }
}

/// The app's side: every place words go to a brain from Ask, Sit with me and "Sort into tasks"
/// passes the check first, and the quiet link is in Sit with me and Rough day. Read from the
/// source, as `RepositoryRulesTests` does, since the app can't be built here.
@Suite("The distress card, in the app")
struct DistressSourceTests {
    static func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }

    @Test func askChecksTypedSpokenAndSortedWordsBeforeTheBrain() throws {
        let ask = try Self.source("Shared/Views/AskView.swift")
        let send = try #require(OutsideClearingSourceTests.body(of: "private func send()", in: ask))
        #expect(send.contains("sendUnlessDistressed(text)"))
        #expect(!send.contains("Task { await model.say(text) }\n    }"))
        #expect(ask.contains("sendUnlessDistressed(typed) { Task { await model.say(prompt, from: .reply, feature: .breakDown"))
        #expect(ask.contains("sendUnlessDistressed(words, spoken: true) { model.sayAloud(words) }"))
        // Someone talking with the phone down hears it, in words that name the numbers.
        #expect(ask.contains("if spoken { AnswerSpeaker.shared.speak(DistressCard.aloud"))
        #expect(DistressCard.aloud.contains("999") && DistressCard.aloud.contains("116 123"))
        let gate = try #require(OutsideClearingSourceTests.body(of: "private func sendUnlessDistressed(", in: ask))
        #expect(gate.contains("DistressCardRequest.holding("))
        // Held where whatever is in front shows it, so it isn't lost with a thread that has closed.
        #expect(gate.contains("talk.distressCard = card"))
    }

    /// What's on my mind asks a brain only through the card, and shows it over tasks sorted on the device too.
    @Test func whatIsOnMyMindIsCheckedBeforeTheBrain() throws {
        let sheet = try Self.source("Shared/Views/BreakDownViews.swift")
        let ask = try #require(OutsideClearingSourceTests.body(of: "private func askToSort(", in: sheet))
        #expect(ask.contains("DistressCardRequest.holding(words, send: send)"))
        #expect(sheet.contains("if DistressCheck.spots(words) { talk.distressCard = DistressCardRequest() }"))
    }

    /// Home's Talk button sends what is said itself, so it checks it itself.
    @Test func homeChecksWhatIsSaidBeforeTheBrain() throws {
        let home = try Self.source("Shared/Views/HomeTalk.swift")
        let said = try #require(OutsideClearingSourceTests.body(of: "private func said(", in: home))
        let holds = try #require(said.range(of: "DistressCardRequest.holding(words, send: send)"))
        let sends = try #require(said.range(of: "            send()\n"))
        #expect(holds.lowerBound < sends.lowerBound)
        #expect(said.contains("AnswerSpeaker.shared.speak(DistressCard.aloud"))
        #expect(home.contains("DistressCardView(carryOn: card.carryOn)"))
        // The one place it asks: inside `send`, which the card holds back.
        #expect(home.components(separatedBy: "model.sayAloud(").count == 2)
        #expect(!home.contains("model.say("))
    }

    /// One card for a window, kept where every tab and sheet can reach it, and shown once: by the last
    /// sheet to come up, or by the screens under them all.
    @Test func whateverIsInFrontShowsTheCardAndTheConsentSheetOnce() throws {
        let home = try Self.source("Shared/Views/HomeTalk.swift")
        #expect(home.contains("isSheet ? talk.layers.sheets.last == id : talk.layers.sheets.isEmpty"))
        #expect(home.contains("get: { isInFront ? talk.distressCard : nil }, set: { if isInFront { talk.distressCard = $0 } }"))
        #expect(home.contains("cloudConsentSheet(for: .ask, model: model, when: isInFront)"))
        // A sheet that has gone gives the card back to what is under it.
        #expect(home.contains(".onDisappear { if isSheet { talk.layers.sheetWent(id) } }"))
        #expect(home.components(separatedBy: "DistressCardView(").count == 2)
        // Over everything that is only there unlocked, so gone with a lock.
        #expect(try Self.source("Shared/InglenookApp.swift").contains("unlocked().modifier(TalksInThisWindow())"))
        // Every sheet a conversation can go on under is checked in `TalksInFrontTests`.
        // Nothing else shows either of them for Ask, or there would be two.
        for path in ["Shared/Views/AskView.swift", "Shared/Views/ConversationHome.swift", "Shared/Views/AskFromHere.swift"] {
            let source = try Self.source(path)
            #expect(!source.contains("cloudConsentSheet(") && !source.contains("DistressCardView("), "\(path)")
        }
    }

    /// Back from Ask over the Board, what is said next is sent from the foot that is there, and Siri's
    /// "Talk to Inglenook" is taken up once, by home.
    @Test func theFootTakesTheConversationBack() throws {
        let home = try Self.source("Shared/Views/HomeTalk.swift")
        #expect(home.contains("if new.count < old.count { HandsFreeCall.shared.carryOn { said($0) } }"))
        #expect(home.contains("guard isHome, go, IntentInbox.shared.startTalking else { return }"))
        let stage = try Self.source("Shared/Views/ConversationHome.swift")
        #expect(stage.components(separatedBy: "HomeTalkBar(isHome: true").count == 2)
        #expect(try !Self.source("Shared/Views/AskFromHere.swift").contains("isHome: true"))
    }

    @Test func sitWithMeChecksWhatIsSaidAndOffersTheLink() throws {
        let sit = try Self.source("Shared/Views/SitWithMeView.swift")
        #expect(sit.contains("DistressCardRequest.holding(words, send: send)"))
        #expect(sit.contains("Button(DistressCard.linkTitle)"))
        #expect(sit.contains("DistressCardView(carryOn: card.carryOn)"))
    }

    @Test func roughDayOffersTheLink() throws {
        let rough = try Self.source("Shared/Views/RoughDayView.swift")
        #expect(rough.contains("Button(DistressCard.linkTitle)"))
        #expect(rough.contains("DistressCardView(carryOn: nil)"))
    }

    /// Nothing about the card is kept, sent or logged, and it asks no brain.
    @Test func theCardKeepsAndSendsNothing() throws {
        let card = try Self.source("Shared/Views/DistressCardView.swift")
        for word in ["model.", "AppModel", "update {", "record(", "ledger", "Ledger", "GuardedHTTP", "say(", "ask("] {
            #expect(!card.contains(word), "DistressCardView mentions \(word)")
        }
        #expect(card.contains("DistressCheck.spots(words)"))
    }
}
