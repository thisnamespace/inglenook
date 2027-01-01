import Foundation
import InglenookCore

/// "Make a PDF of this" (Michael's decision, 1 Jan 2027). Read by plain code and made on this device. Claude writes the
/// conversation up only when all of it is everyday talk it has already seen (`ConversationDocument`). The document is in
/// memory until it is saved or Inglenook locks, and nothing of it is kept.
extension AppModel {
    /// False for anything that isn't asking for a document, which goes on as usual.
    func answerDocument(_ asked: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        guard let request = DocumentRequest.read(asked), let index = exchanges.firstIndex(where: { $0.id == id }) else { return false }
        // The turn that asks isn't part of what is asked for, and nor is any before it that only made one.
        let answered = exchanges[..<index].compactMap { documentTurn(of: $0) }
        let turns = request.scope == .conversation ? answered : Array(answered.suffix(1))
        let gathered = ConversationDocument.gathered(turns: turns)
        // A question after it stays in the lane the conversation was in.
        let followsEveryday = index > 0 && exchanges[index - 1].everyday != nil
        func say(_ words: String, _ document: DocumentTurn?) {
            answer(id, reply: words, web: nil, plainly: true)
            if followsEveryday { setEveryday(EverydayTurn(), for: id) }
            editExchange(id) { $0.document = document }
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
        }
        guard !gathered.isEmpty else {
            say(gathered.leftOutHealth ? ConversationDocument.healthLeftOut : ConversationDocument.nothingYet, nil)
            return true
        }
        // The family's own amounts stay behind the money lock. An everyday answer holds none of theirs.
        let holdsAmounts = turns.contains { !$0.isEverydayClaude && ConversationDocument.saysAmounts($0.question + " " + $0.reply) }
        guard !(holdsAmounts && moneyIsLocked) else {
            say(ConversationDocument.moneyLocked, nil)
            return true
        }
        let mark = SendMark()
        if request.scope == .conversation, await writeUp(turns, as: request.kind, title: gathered.title, exchange: id, spoken: spoken, sendMark: mark) {
            return true
        }
        // Locked or started afresh while Claude was asked.
        guard state == .unlocked, isHere(id) else { return true }
        let document: AnswerDocument
        if request.scope == .conversation {
            document = AnswerDocument(title: gathered.title, text: gathered.text)
        } else {
            let draft = AnswerDocument.draft(answer: turns[0].reply, question: ConversationTitle.of(turns[0].question))
            document = AnswerDocument(title: draft.title, text: draft.text)
        }
        say(ConversationDocument.madeHere(request.kind, scope: request.scope, sent: mark.host != nil, leftOutHealth: gathered.leftOutHealth),
            DocumentTurn(document: document, kind: AnswerFileKind(request.kind), holdsAmounts: holdsAmounts))
        return true
    }

    /// One answered turn, or nil for one with no answer to put down.
    private func documentTurn(of exchange: Exchange) -> ConversationDocument.Turn? {
        // One that made a document has only Inglenook's word that it did, also when put back after a lock.
        guard let result = exchange.result, exchange.cost == nil, !exchange.waitsForYes, exchange.web?.waits != true,
              exchange.document == nil, DocumentRequest.read(exchange.question) == nil else { return nil }
        var reply = result.reply
        var sources = exchange.everyday?.sources ?? []
        if let found = exchange.web {
            if let short = found.answer {
                if !reply.contains(short.text) { reply += "\n\n" + short.text }
                if let page = AnswerSource(url: short.url, title: nil) { sources.append(page) }
            }
            sources += found.results.compactMap { AnswerSource(url: $0.url, title: $0.shop) }
        }
        guard !reply.isEmpty else { return nil }
        return ConversationDocument.Turn(
            question: exchange.question, reply: reply, sources: sources,
            isEverydayClaude: exchange.everyday != nil && !exchange.pasted && exchange.brain?.kind == .claude && result.sentTo == EverydayRequest.host,
            sawHealth: result.sawHealth, isWaiting: result.proposed.contains { id in pending.contains { $0.id == id } },
            hasFile: exchange.attached != nil)
    }

    /// Claude's write-up, as one everyday question with the same history, shield, consent, Sent log and counting as any
    /// other. False when it may not be asked, or nothing whole came back: it is then put together here. Never a second
    /// question and never another company.
    private func writeUp(_ turns: [ConversationDocument.Turn], as kind: DocumentRequest.Kind, title: String, exchange id: Exchange.ID,
                         spoken: Bool, sendMark: SendMark) async -> Bool {
        let settings = brain(for: .ask)
        let told = everydayTold(before: id, brain: settings.kind)
        guard ConversationDocument.mayBeWrittenUp(turns, claudeNow: settings.kind == .claude && hasClaudesEveryday(settings),
                                                  history: told.turns.count, leftOut: told.leftOut + told.answersLeftOut > 0) else { return false }
        let guess = CostEstimate.question(characters: ConversationDocument.instruction.count + told.turns.reduce(0) { $0 + $1.text.count })
        // At a spending limit it isn't asked about: the one made here costs nothing.
        guard costStop(CostJob(settings, guess: guess, conversation: conversationCost.cost, conversationAgreed: costs.conversationAgreed)) == nil else { return false }
        setEveryday(EverydayTurn(), for: id)
        do {
            let answered = try await askEveryday(ConversationDocument.instruction, using: settings, exchange: id, told: told, spoken: false,
                                                 handedOver: false, sendMark: sendMark, away: nil, handsUp: false, progress: { _ in })
            var result = answered.result
            guard state == .unlocked, isHere(id), !answered.handedBack, result.check == nil, !result.reply.isEmpty,
                  !result.reply.contains("This answer was cut off") else { return false }
            let draft = AnswerDocument.draft(answer: result.reply, question: title)
            let words = ConversationDocument.wroteUp(kind)
            result.reply = words
            editExchange(id) {
                $0.result = result
                $0.everyday?.offersWebSearch = false
                $0.document = DocumentTurn(document: AnswerDocument(title: draft.title, text: draft.text), kind: AnswerFileKind(kind), holdsAmounts: false)
            }
            touchThread()
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
            return true
        } catch {
            return false
        }
    }
}

/// A document made in a turn, as the card under it has it. In memory only.
struct DocumentTurn {
    var document: AnswerDocument
    var kind: AnswerFileKind
    /// The family's money is in it, so it is out of reach while money is locked.
    var holdsAmounts: Bool
}
