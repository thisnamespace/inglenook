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
    /// Whether this question goes to the everyday lane.
    func goesEveryday(_ asked: String, settings: BrainSettings, exchange id: Exchange.ID, from way: ThreadWay, handedOver: Bool) -> Bool {
        guard settings.kind == .claude, vault.brainKey(for: .claude) != nil || vault.asksBeforeFamilyKey(.claude) else { return false }
        // A UI test asks for it, so the flows written for web search stay as they are.
        if isUITest, !ProcessInfo.processInfo.arguments.contains("-InglenookSeedEveryday") { return false }
        // Siri and Shortcuts keep to the family's lane. Words pasted into the box may come here, since nothing can be changed by them.
        if handedOver, way != .reply { return false }
        // "Yes" or "skip" to a search that waits, and the words asked for by "What would you like me to look up?".
        if waitingWebTurn(before: id) != nil, WebSearchIntent.answer(asked) != nil { return false }
        let previous = turnBefore(id)
        if previous?.web?.asksWhat == true { return false }
        if previous?.everyday == nil, WebSearchIntent.read(asked) == .whatWasSent { return false }
        let before = AskedForChange.Before(reply: previous?.result?.reply ?? "", proposed: !(previous?.result?.proposed.isEmpty ?? true))
        return EverydayQuestion.lane(asked, names: vault.everydayNames,
                                     previous: previous.map { $0.everyday == nil ? .family : .everyday }, before: before) == .everyday
    }

    private func turnBefore(_ id: Exchange.ID) -> Exchange? {
        guard let index = exchanges.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
        return exchanges[index - 1]
    }

    /// "What did you send?" straight after an everyday answer.
    func answerWhatEverydaySent(_ asked: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard let turn = turnBefore(id)?.everyday, WebSearchIntent.read(asked) == .whatWasSent else { return false }
        let words = EverydayWords.sentReadBack(privateChat == nil ? turn.searched : [])
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }

    /// The everyday turns before this one, as plain words. No answer from the family's lane is ever among them, so
    /// nothing read from the family's calendar or lists goes with an everyday question.
    func everydayHistory(before id: Exchange.ID, brain: BrainKind) -> [ConversationTurn] {
        let end = exchanges.firstIndex { $0.id == id } ?? exchanges.count
        return exchanges[..<end].filter { $0.everyday != nil && $0.brain?.kind == brain }.flatMap { turn -> [ConversationTurn] in
            guard let reply = turn.result?.reply, !reply.isEmpty else { return [] }
            return [ConversationTurn(role: .user, text: turn.instruction ?? turn.question), ConversationTurn(role: .assistant, text: reply)]
        }
    }

    /// Asks Claude an everyday question, carrying on a search that paused.
    func askEveryday(_ asked: String, using settings: BrainSettings, exchange id: Exchange.ID, history: [ConversationTurn],
                     spoken: Bool, handedOver: Bool, sendMark: SendMark, away: AwayQuestion?, handsUp: Bool,
                     progress: @escaping (String) -> Void) async throws -> EverydayAnswered {
        try checkReady(settings)
        let mark = openMark
        let chat = privateChat?.id
        try await requireConsent(from: .ask, settings: settings)
        guard stillOpen(mark), privateChat?.id == chat else { throw LockedMeanwhile() }
        var words = CloudWords(question: asked, history: history, questionTyped: !handedOver)
        var shielded: CloudShielded?
        if let shield = vault.cloudShield(for: settings.kind) {
            // An ordinary question goes at once. One about someone's health, a dispute, their money and the like is looked at
            // by Apple's on-device model first, as every question about the family is.
            let risk = EverydayRisk.found(question: asked, history: history, names: vault.everydayNames, pasted: handedOver)
            if !risk.isEmpty { doing(.checkingWords) }
            shielded = try await shield.cleanEveryday(words, risk: risk, model: shieldStep)
            guard stillOpen(mark), privateChat?.id == chat else { throw LockedMeanwhile() }
        }
        words = shielded?.words ?? words
        let labels = shielded?.restoring
        doing(.asking(settings.kind.name))
        // Pasted words may be someone else's, so only a pasted link is opened or searched from.
        let mayUseWeb = !handedOver || EverydayQuestion.isLink(asked)
        let allowance = mayUseWeb && vault.webSearchOn && vault.webSearch.kind == .claude ? vault.searchLimits.allowance(on: Date()) : 0
        let system = [EverydayRequest.system(web: allowance > 0, spoken: spoken), shielded?.note,
                      chat == nil ? nil : PrivateChatWords.manner, handsUp ? HandUp.note : nil]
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
                                                   history: words.history, question: words.question, searches: searches, paused: paused)
            try checkConsentStillCovers(settings)
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let counting = costMark(request, for: CostFeature(.ask))
            host = request.url?.host ?? host
            let line = EgressRecord(host: host, purpose: BrainFeature.ask.purpose, sources: searches > 0 ? [.webSearch] : [],
                                    bytesSent: request.httpBody?.count ?? 0, removed: shielded?.removed)
            let searchedBefore = stream.searched.count
            // The words searched for go on this send's line for 30 days, never in a private chat.
            func ran() -> [String]? { chat == nil ? Array(stream.searched.dropFirst(searchedBefore)) : nil }
            func countRun() {
                countSearches(max(stream.usage.reported?.searches ?? 0, stream.searched.count - searchedBefore))
            }
            func read(_ text: String) throws {
                guard let event = try stream.read(text), stillOpen(mark) else { return }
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
                for text in scripted { try read(text) }
                var sent = line
                sent.searches = ran()
                recordSend(sent, plainPurpose: BrainFeature.ask.purpose)
                countRun()
            } else {
                // The guard refuses before anything goes, so the mark is set only once it has passed.
                if let url = request.url, (try? networkGuard.check(url)) != nil { sendMark.host = url.host }
                let sent = beginSend(line, plainPurpose: BrainFeature.ask.purpose)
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
            guard paused != nil, stillOpen(mark) || awayWork.carries(away?.row.id) else { break }
            stream.carryOn()
        }

        var result = AskResult(reply: "")
        result.removed = shielded?.removed ?? []
        result.spent = spent
        result.usage = usage
        result.sentTo = host
        result.sentSources = allowance > 0 ? [.webSearch] : []
        let isSignal = EverydayHandBack.isSignal(stream.text)
        result.needsBigger = handsUp && HandUp.isSignal(stream.text)
        var reply = labels?.unmasking(stream.text) ?? stream.text
        if stream.cutOff { reply += "\n\nThis answer was cut off before the end. Ask for the rest." }
        // Locked while it was being answered: kept in plain words for after Face ID, and nothing else.
        if let away, !stillOpen(mark), !isSignal, !result.needsBigger, !reply.isEmpty {
            fileAway(AwayAnswer(question: asked, reply: BrainReply(reply: AnswerText.plain(reply)), brain: settings, sentTo: host,
                                sources: result.sentSources ?? []), for: away)
        }
        guard stillOpen(mark), privateChat?.id == chat else { throw LockedMeanwhile() }
        if result.needsBigger { return EverydayAnswered(result: result) }
        if isSignal {
            setEveryday(nil, for: id)
            return EverydayAnswered(result: result, handedBack: true)
        }
        guard !reply.isEmpty else { throw BrainError.unreadableResponse("no text in reply") }
        result.reply = reply
        // An answer that used the web is someone else's words, so a change asked for after it waits for a tap.
        let usedWeb = !stream.sources.isEmpty || !stream.searched.isEmpty
        result.sawOthers = usedWeb
        if history.isEmpty && !handedOver { threadSawOthers = false }
        if usedWeb { threadSawOthers = true }
        setEveryday(EverydayTurn(sources: stream.sources, searched: stream.searched.map { labels?.unmasking($0) ?? $0 },
                                 offersWebSearch: !vault.webSearchOn && EverydayQuestion.wantsTheWeb(asked)), for: id)
        return EverydayAnswered(result: result)
    }

    /// In a UI test, an invented reply in Claude's own shape, so the whole path is the real one but for the send.
    /// No request is made. Debug builds only.
    private func scriptedEverydayLines(to request: URLRequest, question: String, networkGuard: NetworkGuard) throws -> [String]? {
        #if DEBUG
        guard isUITest, UITestBrain.mode == .scripted, let url = request.url else { return nil }
        try networkGuard.check(url)
        return EverydaySeed.lines(for: question)
        #else
        return nil
        #endif
    }
}
