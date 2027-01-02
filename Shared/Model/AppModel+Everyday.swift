import Foundation
import InglenookCore

// Everyday questions (Michael, 31 Dec 2026): anything that isn't about the family, asked of Claude on the person's own
// or the family's key. It goes through what every question to Claude goes through, in the same order (the consent sheet,
// the shield, a spending limit, the Sent log), but it carries nothing of the family's and can propose nothing: what
// comes back is words (`EverydayRequest`). `EverydayQuestion` says which questions these are.

/// What came of asking the everyday lane.
struct EverydayAnswered {
    var result: AppModel.AskResult
    /// Claude said it needs the family's own things, so the family's lane answers instead.
    var handedBack = false
}

extension AppModel {
    /// Whether this is an everyday question, whichever AI answers it. Claude's own lane is below; another AI's is
    /// `ask(everyday:)`, which holds the same line without the web: nothing of the family's goes, and words come back.
    func isEverydayQuestion(_ asked: String, exchange id: Exchange.ID, from way: ThreadWay, handedOver: Bool, pastedHere: Bool = false) -> Bool {
        // A UI test asks for it, so the flows written for web search stay as they are.
        if isUITest, !ProcessInfo.processInfo.arguments.contains("-InglenookSeedEveryday") { return false }
        // Siri and Shortcuts keep to the family's lane. Words pasted into the box may come here, since nothing can be changed by them.
        // One pasted there and sent again, such as to another AI after a failure, stays in the lane it was in.
        if !EverydayQuestion.mayEnter(handedOver: handedOver, from: way, pastedHere: pastedHere || wasPastedHereBefore(id)) { return false }
        // "Yes" or "skip" to a search that waits, and the words asked for by "What would you like me to look up?".
        if waitingWebTurn(before: id) != nil, WebSearchIntent.answer(asked) != nil { return false }
        let previous = turnBefore(id)
        if previous?.web?.asksWhat == true { return false }
        // "What did you send?" is answered on this device, and never by an AI.
        if WebSearchIntent.read(asked) == .whatWasSent { return false }
        let before = AskedForChange.Before(reply: previous?.result?.reply ?? "", proposed: !(previous?.result?.proposed.isEmpty ?? true))
        return EverydayQuestion.lane(asked, names: vault.everydayNames,
                                     previous: previous.map { $0.everyday == nil ? .family : .everyday }, before: before) == .everyday
    }

    /// Whether these same words were pasted into the conversation's own box earlier and went to the everyday lane. Only
    /// the box leads there, so words from Siri or a Shortcut are never among them.
    private func wasPastedHereBefore(_ id: Exchange.ID) -> Bool {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return false }
        let words = exchanges[index].instruction ?? exchanges[index].question
        return exchanges[..<index].contains { $0.everyday != nil && $0.handedOver && ($0.instruction ?? $0.question) == words }
    }

    /// Claude's everyday lane, which has the web as well: Claude is the AI asked, on a key that can pay for it.
    func hasClaudesEveryday(_ settings: BrainSettings) -> Bool {
        settings.kind == .claude && (vault.brainKey(for: .claude) != nil || vault.asksBeforeFamilyKey(.claude))
    }

    private func turnBefore(_ id: Exchange.ID) -> Exchange? {
        guard let index = exchanges.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
        return exchanges[index - 1]
    }

    /// "What did you send?" straight after an everyday answer.
    func answerWhatEverydaySent(_ asked: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        // Only after an answer Claude's everyday lane gave: one that failed sent nothing, and another AI's went elsewhere.
        guard let before = turnBefore(id), let turn = before.everyday, before.result?.sentTo == EverydayRequest.host,
              WebSearchIntent.read(asked) == .whatWasSent else { return false }
        let words = EverydayWords.sentReadBack(privateChat == nil ? turn.searched : [], attached: before.attached)
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }

    /// What was said before this turn that may go with an everyday question (`EverydayHistory`). The person's own
    /// everyday messages always go, whichever AI answered and whether or not it worked. An answer goes only to the AI
    /// that gave it. Nothing asked or answered in the family's lane is ever among them, so nothing read from the family's
    /// calendar or lists goes with an everyday question.
    /// - Parameter withStopped: false leaves out the messages the shield stopped.
    func everydayTold(before id: Exchange.ID, brain: BrainKind, withStopped: Bool = true) -> EverydayHistory.Told {
        let end = exchanges.firstIndex { $0.id == id } ?? exchanges.count
        // One that waits for a yes, or was told not to go, has never gone, and goes with nothing else either.
        let said = exchanges[..<end].map { turn -> EverydayHistory.Said in
            let words = turn.instruction ?? turn.question
            return EverydayHistory.Said(words: turn.handedOver ? ScreenWords.tidied(words) : words,
                                        isEveryday: turn.everyday != nil && !turn.pasted && !turn.waitsForYes, reply: turn.result?.reply,
                                        putBack: turn.everyday?.putBack,
                                        sameBrain: turn.brain?.kind == brain, wasStopped: turn.stoppedByShield, typed: !turn.handedOver)
        }
        return EverydayHistory.told(said, withStopped: withStopped)
    }

    /// Asks Claude an everyday question, carrying on a search that paused.
    func askEveryday(_ asked: String, using settings: BrainSettings, exchange id: Exchange.ID, told said: EverydayHistory.Told,
                     spoken: Bool, handedOver: Bool, sendMark: SendMark, away: AwayQuestion?, handsUp: Bool,
                     files: [AskAttachment] = [], progress: @escaping (String) -> Void) async throws -> EverydayAnswered {
        try checkReady(settings)
        let mark = openMark
        let chat = privateChat?.id
        // A turn belongs to the conversation it was asked in, as in `ask`.
        func isSameChat() -> Bool { privateChat?.id == chat && isHere(id) }
        try await requireConsent(from: .ask, settings: settings)
        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        // Text copied from a screenshot brings the phone's own clock and buttons with it, which are nobody's words.
        let question = handedOver ? ScreenWords.tidied(asked) : asked
        // A file's words go through the shield with the person's own, so a long talk before them may be left out.
        let fileTurns = AskAttachments.wordTurns(files)
        let room = question.count + fileTurns.reduce(0) { $0 + $1.text.count }
        func going(_ turns: [ConversationTurn]) -> [ConversationTurn] {
            (files.isEmpty ? turns : EverydayRequest.fit(turns, alongside: room)) + fileTurns
        }
        var told = said
        var words = CloudWords(question: question, history: going(told.turns), questionTyped: !handedOver)
        var shielded: CloudShielded?
        // Ordinary questions go at once, and only a high-risk one is looked at by Apple's model and waits for a yes.
        func risks() -> Set<EverydayRisk.Kind> {
            EverydayRisk.found(question: question, history: words.history, names: vault.everydayNames, pasted: handedOver, files: files)
        }
        var risk = risks()
        if let shield = vault.cloudShield(for: settings.kind) {
            // What was said before goes too. When the check can't pass with all of it, the messages it stopped before are
            // left out, and then everything before this question: less goes, never more, and Claude is told so below.
            var tries = [told]
            let passed = everydayTold(before: id, brain: settings.kind, withStopped: false)
            if passed.turns != told.turns { tries.append(passed) }
            if !passed.turns.isEmpty { tries.append(EverydayHistory.Told(leftOut: exchanges.firstIndex(where: { $0.id == id }) ?? 0)) }
            for (index, attempt) in tries.enumerated() {
                // Stopped by the person: no smaller try either.
                try Task.checkCancellation()
                words.history = going(attempt.turns)
                // An ordinary question goes at once. One about someone's health, a dispute, their money and the like is looked
                // at by Apple's on-device model first, as every question about the family is.
                risk = risks()
                if !risk.isEmpty { doing(.checkingWords) }
                do {
                    // Their own question may be checked by Inglenook itself. With someone else's words in it, only the last
                    // try, with the least in it, which is read before it goes.
                    let isOwn = !handedOver && files.isEmpty && vault.isAnAdultsPhone
                    let shield = isOwn || index == tries.count - 1 ? askShield(shield, for: id) : shield
                    shielded = try await shield.cleanEveryday(words, risk: risk, model: shieldStep)
                    told = attempt
                    break
                } catch let stop as CloudShieldStop {
                    // A security code is in the question itself, so leaving out what came before wouldn't help.
                    guard stop != .securityCode, index < tries.count - 1, stillOpen(mark), isSameChat() else { throw stop }
                }
            }
            guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        }
        try Task.checkCancellation()
        let split = AskAttachments.split(shielded?.words.history ?? words.history)
        // A file with a security code in it is dropped by the shield, and then nothing goes.
        guard split.words.count == fileTurns.count else { throw CloudShieldStop.securityCode }
        // An earlier message with a security code in it is dropped by the shield itself, and one there was no room for by `going`.
        if split.history.count < told.turns.count { told.leftOut += 1 }
        // A password or a paste in the question itself is asked about each time, whatever had a yes before it.
        let fresh = EverydayRisk.found(question: question, names: vault.everydayNames, pasted: handedOver)
        let needed = askFiles.approval.needed(risk, question: asked, fresh: fresh, files: files, isChild: picturesAreAChilds)
        if !needed.isEmpty {
            var result = AskResult(reply: "")
            result.check = EverydaySendCheck(kinds: needed, goes: shielded?.words.question ?? words.question,
                                             earlierTurns: split.history, fileWords: split.words,
                                             attached: AskAttachments.count(files), removed: shielded?.removed ?? [],
                                             pictures: files.filter(\.isPicture).count)
            return EverydayAnswered(result: result)
        }
        // Said yes to on the card before, or not asked about there: either way the cleaned words are read first.
        if let shielded {
            try await showStandIn(shielded, from: .ask, to: settings)
            guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        }
        // The last look at what goes with it, whichever way it came here: what a yes covered doesn't count (`PictureRule`).
        if let why = pictureStop(files) { throw PictureStopped(words: why) }
        words = shielded?.words ?? words
        words.history = split.history
        let labels = shielded?.restoring
        doing(.asking(settings.kind.name))
        // Pasted words may be someone else's, so only a pasted link is opened or searched from.
        // Something attached may be someone else's words, so nothing in it can make a search.
        let mayUseWeb = files.isEmpty && (!handedOver || EverydayQuestion.isLink(asked))
        let allowance = mayUseWeb && vault.webSearchOn && vault.webSearch.kind == .claude ? vault.searchLimits.allowance(on: Date()) : 0
        let system = [EverydayRequest.system(web: allowance > 0, spoken: spoken), shielded?.note, told.note,
                      chat == nil ? nil : PrivateChatWords.manner, handsUp ? HandUp.note : nil, files.isEmpty ? nil : AskAttachments.manner]
            .compactMap { $0 }.joined(separator: "\n\n")

        var stream = EverydayStream()
        var spent = CostSum()
        var usage: AnswerUsage?
        var paused: [[String: Any]]?
        var host = EverydayRequest.host
        for _ in 0...EverydayRequest.maxContinuations {
            // Looked at before each request, so switching web search off stops the next one.
            let searches = allowance > 0 && vault.webSearchOn ? max(allowance - stream.searched.count, 1) : 0
            let request = try EverydayRequest.make(model: settings.model, apiKey: vault.brainKey(for: settings.kind), system: system,
                                                   history: words.history, question: words.question, searches: searches, paused: paused,
                                                   files: files, fileWords: split.words)
            try checkConsentStillCovers(settings)
            // With something attached, only while its source is on.
            let networkGuard = files.isEmpty ? vault.networkGuard(sendingTo: settings) : vault.askPicturesGuard
            let counting = costMark(request, for: CostFeature(.ask))
            host = request.url?.host ?? host
            let purpose = files.isEmpty ? BrainFeature.ask.purpose : BrainFeature.ask.purpose + ", " + AskAttachments.count(files)
            let line = EgressRecord(host: host, purpose: purpose, sources: files.isEmpty ? searches > 0 ? [.webSearch] : [] : [.askPictures],
                                    bytesSent: request.httpBody?.count ?? 0, removed: shielded?.removed)
            let searchedBefore = stream.searched.count
            // The words searched for go on this send's line for 30 days, never in a private chat.
            func ran() -> [String]? { chat == nil ? Array(stream.searched.dropFirst(searchedBefore)) : nil }
            func countRun() {
                countSearches(max(stream.usage.reported?.searches ?? 0, stream.searched.count - searchedBefore))
            }
            func read(_ text: String) throws {
                guard let event = try stream.read(text), stillOpen(mark), isSameChat() else { return }
                switch event {
                case .words:
                    guard !EverydayHandBack.mayBeSignal(stream.text) else { return }
                    doing(.asking(settings.kind.name))
                    progress(labels?.unmasking(stream.text) ?? stream.text)
                case .step(.searching(let query)): doing(.searchingFor(labels?.unmasking(query) ?? query))
                case .step(.reading(let site)): doing(.reading(site))
                }
            }
            if let scripted = try scriptedEverydayLines(to: request, question: words.question, networkGuard: networkGuard) {
                sendMark.host = host
                for text in scripted {
                    try read(text)
                    // "Slowly", for the test that stops it.
                    if words.question.localizedCaseInsensitiveContains("slowly") { try await Task.sleep(for: .seconds(2)) }
                }
                var sent = line
                sent.searches = ran()
                recordSend(sent, plainPurpose: purpose)
                countRun()
            } else {
                // The guard refuses before anything goes, so the mark is set only once it has passed.
                if let url = request.url, (try? networkGuard.check(url)) != nil { sendMark.host = url.host }
                let sent = beginSend(line, plainPurpose: purpose)
                do {
                    _ = try await GuardedHTTP.stream(request, networkGuard: networkGuard) { text in
                        // Locked: stop reading, which closes the connection, unless it goes on without you.
                        guard stillOpen(mark) || awayWork.carries(away?.row.id) else { throw LockedMeanwhile() }
                        try read(text)
                    }
                    guard stream.finished else { throw BrainError.unreadableResponse("the answer stopped part-way. Try asking again.") }
                    finishSend(sent, .answered, searches: ran())
                } catch {
                    finishSend(sent, SendOutcome.of(error), searches: ran())
                    // What it had used by then still counts.
                    if let counting, let used = stream.usage.used(after: error, written: stream.text, request: request.httpBody) {
                        count(used, from: counting)
                    }
                    countRun()
                    throw familyKeyError(error, from: counting)
                }
                countRun()
            }
            if let counting {
                let used = stream.usage.used(written: stream.text, request: request.httpBody)
                spent.add(count(used, from: counting))
                usage = used
            }
            paused = stream.paused
            // Open, it carries on only for the conversation it was asked in. Locked, only if it goes on without the person.
            guard paused != nil, stillOpen(mark) ? isSameChat() : awayWork.carries(away?.row.id) else { break }
            stream.carryOn()
        }

        var result = AskResult(reply: "")
        result.removed = shielded?.removed ?? []
        if !handedOver { result.held = heldBack(shielded) }
        result.spent = spent
        result.usage = usage
        result.sentTo = host
        result.sentSources = files.isEmpty ? allowance > 0 ? [.webSearch] : [] : [.askPictures]
        let isSignal = EverydayHandBack.isSignal(stream.text)
        result.needsBigger = handsUp && HandUp.isSignal(stream.text)
        var reply = labels?.unmasking(stream.text) ?? stream.text
        if stream.cutOff { reply += "\n\nThis answer was cut off before the end. Ask for the rest." }
        // Locked while it was being answered: kept in plain words for after Face ID, and nothing else.
        if let away, !stillOpen(mark), !isSignal, !result.needsBigger, !reply.isEmpty {
            fileAway(AwayAnswer(question: asked, reply: BrainReply(reply: AnswerText.plain(reply)), brain: settings, sentTo: host,
                                sources: result.sentSources ?? []), for: away)
        }
        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        if result.needsBigger { return EverydayAnswered(result: result) }
        // The family's lane takes no picture, so with one attached this is said instead.
        if isSignal, !files.isEmpty { reply = AskAttachments.needsFamilyThings }
        if isSignal, files.isEmpty {
            setEveryday(nil, for: id)
            return EverydayAnswered(result: result, handedBack: true)
        }
        guard !reply.isEmpty else { throw BrainError.unreadableResponse("no text in reply") }
        result.reply = reply
        // An answer that used the web is someone else's words, so a change asked for after it waits for a tap.
        // So is one about something attached.
        let usedWeb = !stream.sources.isEmpty || !stream.searched.isEmpty || !files.isEmpty
        result.sawOthers = usedWeb
        // Only the first turn of a conversation clears it: an earlier turn in the family's lane may have seen an email.
        if exchanges.first?.id == id, !handedOver { threadSawOthers = false }
        if usedWeb { threadSawOthers = true }
        setEveryday(EverydayTurn(sources: stream.sources, searched: stream.searched.map { labels?.unmasking($0) ?? $0 },
                                 offersWebSearch: files.isEmpty && !vault.webSearchOn && EverydayQuestion.wantsTheWeb(asked),
                                 putBack: shielded?.putBack(in: stream.text)), for: id)
        return EverydayAnswered(result: result)
    }

    /// In a UI test, an invented reply in Claude's own shape, so the whole path is the real one but for the send.
    /// No request is made. Debug builds only.
    private func scriptedEverydayLines(to request: URLRequest, question: String, networkGuard: NetworkGuard) throws -> [String]? {
        #if DEBUG
        guard isUITest, UITestBrain.mode == .scripted, let url = request.url else { return nil }
        try networkGuard.check(url)
        // "-InglenookEverydayFailsFirst": the first everyday question gets no answer, as when the connection drops.
        if ProcessInfo.processInfo.arguments.contains("-InglenookEverydayFailsFirst"), exchanges.filter({ $0.everyday != nil }).count == 1 {
            throw BrainError.unreadableResponse("the answer stopped part-way. Try asking again.")
        }
        return EverydaySeed.lines(for: question, sent: request.httpBody)
        #else
        return nil
        #endif
    }
}
