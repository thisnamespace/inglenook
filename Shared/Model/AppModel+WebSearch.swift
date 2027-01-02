import Foundation
import InglenookCore

// Web search in Ask and hands-free (Michael's decisions of 25 and 26 Dec 2026). Apple's on-device
// model decides whether a question needs the web, seeing only the question and the last cleaned
// search; set phrases are the quick route and the fallback. The search goes through the shield
// (plain code, then the on-device model, then plain code again) and only what passes is sent, to
// the brain chosen for Ask on the user's own key, through `GuardedHTTP` and a guard that allows
// that one host. Each send is in the Sent log with its exact text. What comes back is read as
// results by plain code and nothing else, so a web page can never propose a change (rule 4).

/// A turn web search answered, or one waiting for "yes" or "skip". In memory only: the words
/// asked are the family's, and the results are someone else's.
struct WebTurn {
    enum Stage {
        /// "Shall I search the web?"
        case shallI
        /// The shield stopped it: "Skip it, or search anyway?" Search anyway sends `fallback`.
        case blocked(fallback: CleanSearch)
        /// The shield stopped it, and there is nothing it could send. The words can be changed.
        case heldBack
        /// "What would you like me to look up?" The next words said are the search.
        case whatFor
        /// Ask's brain can't search: "Search with ChatGPT instead?"
        case otherBrain(BrainKind)
        /// Results, from what was sent.
        case found([WebResult])
        /// Answered, skipped or refused: nothing to tap.
        case settled
    }

    /// What was asked for, before the shield.
    var query: String
    var stage: Stage
    /// The user typed or said the search in Ask, so a price in it stays (Michael's answer 96, 27 Dec
    /// 2026). False for words from Siri or a Shortcut, which lose every amount.
    var ownWords = false
    /// What was sent, after the shield, and the brain that searched. Nil when nothing was.
    var sent: CleanSearch?
    var searcher: BrainKind?
    /// A short answer with the page it came from, when a page answered the search.
    var answer: WebAnswer?
    /// The words that held it back as names, for "Sampleton is a place".
    var held: [HeldWord] = []
    /// The search with a school's name in it. Only an adult's tap sends it, this once (rule 8).
    var withSchool: CleanSearch?

    /// True while the turn waits for a tap or a spoken answer.
    var waits: Bool {
        switch stage {
        case .shallI, .blocked, .otherBrain: true
        case .found, .settled, .heldBack, .whatFor: false
        }
    }

    /// True for one held back, whose words can be changed and sent again.
    var isHeldBack: Bool { if case .heldBack = stage { true } else { false } }
    /// True while the shield is holding it back, whether or not there is something it could send.
    var isBlocked: Bool { if case .blocked = stage { true } else { isHeldBack } }
    /// True after "What would you like me to look up?"
    var asksWhat: Bool { if case .whatFor = stage { true } else { false } }

    var results: [WebResult] {
        if case .found(let results) = stage { results } else { [] }
    }
}

extension AppModel {
    /// Why a search can't run now with Ask's brain, or nil when it can.
    var webSearchProblem: String? {
        let kind = brain(for: .ask).kind
        return WebSearch.problem(vault.searchLimits, brain: kind, on: vault.webSearchOn, hasKey: vault.brainKey(for: kind) != nil)
    }

    /// Answers a turn from the web when it is for the web, or answers "Shall I search the web?".
    /// Returns false when Ask's brain should answer it as before.
    func answerFromWeb(_ text: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) async -> Bool {
        // "Yes", "skip it" or "search anyway", said or typed to the turn before.
        if let waiting = waitingWebTurn(before: id), let said = WebSearchIntent.answer(text) {
            settle(waiting.id)
            await reply(to: waiting.turn, saying: said, in: id, spoken: spoken)
            return true
        }
        let before = exchanges.firstIndex { $0.id == id }.flatMap { $0 > 0 ? exchanges[$0 - 1] : nil }
        let decided: WebSearchIntent
        if vault.webSearchOn, before?.web?.asksWhat == true, let wanted = WebSearchIntent.answersWhat(text) {
            decided = .search(wanted)
        } else if vault.webSearchOn {
            decided = await WebSearchIntent.decide(text, lastSearch: lastCleanSearch?.text, justSearched: before?.web != nil,
                                                   model: isUITest ? nil : ShieldOnDevice.need)
        } else {
            // Off: only "What did you send?" and a question for the web in so many words are taken.
            if case .whatWasSent = WebSearchIntent.read(text) {
                decided = .whatWasSent
            } else if WebSearchIntent.asksForTheWeb(text) {
                tell(webSearchProblem ?? "Web search is off.", to: id, web: nil, spoken: spoken)
                return true
            } else {
                return false
            }
        }
        switch decided {
        case .none:
            return false
        case .unclear:
            // "Look it up", after an answer from the brain: the question it answered, as Search the web under
            // it does. Otherwise the brain has the conversation, and knows what "it" is. With nothing before
            // it, nobody does, so ask, and never search for the words as they stand.
            if let before, before.web == nil, before.result != nil, !before.pasted, !before.plainly {
                guard WebSearchIntent.asksForTheWeb(text) else { return false }
                if handedOver {
                    tell(WebSearchIntent.askFirst, to: id, web: WebTurn(query: before.question, stage: .shallI), spoken: spoken)
                } else {
                    await search(before.question, in: id, spoken: spoken, ownWords: before.feature == .ask && !before.handedOver)
                }
            } else {
                tell(WebSearchIntent.askWhat, to: id, web: WebTurn(query: text, stage: .whatFor, ownWords: !handedOver), spoken: spoken)
            }
        case .sameAgain:
            guard let last = lastCleanSearch else { return false }
            let query = SearchArea.withoutArea(last)
            tell(WebSearchIntent.askAgain(for: query), to: id, web: WebTurn(query: query, stage: .shallI, ownWords: !handedOver), spoken: spoken)
        case .whatWasSent:
            // In a private chat, only what it sent itself.
            let words = privateChat == nil ? WebSearch.sentReadBack(vault.lastWebSearch())
                : privateChat?.lastSearch.map { WebSearch.sentReadBack($0) } ?? PrivateChatWords.nothingSearched
            tell(words, to: id, web: nil, spoken: spoken)
        case .maybe(let query):
            tell(WebSearchIntent.askFirst, to: id, web: WebTurn(query: query, stage: .shallI, ownWords: !handedOver), spoken: spoken)
        case .search(let query):
            // Words from Siri or a Shortcut could be anyone's, so they search only after a yes, and
            // never with an amount of money in them.
            if handedOver {
                tell(WebSearchIntent.askFirst, to: id, web: WebTurn(query: query, stage: .shallI), spoken: spoken)
            } else {
                await search(query, in: id, spoken: spoken, ownWords: true)
            }
        case .followUp(let words):
            guard let last = lastCleanSearch else { return false }
            // The last search has passed the shield already, so only the new words decide.
            await search(WebSearchIntent.followUpQuery(words, lastSearch: SearchArea.withoutArea(last)), in: id, spoken: spoken,
                         ownWords: !handedOver)
        }
        return true
    }

    /// A tap on a turn's button: the same as saying yes or no to it.
    func answerWebTurn(_ id: Exchange.ID, _ answer: WebSearchIntent.Answer) async {
        guard let turn = exchanges.first(where: { $0.id == id })?.web, turn.waits else { return }
        settle(id)
        let words = switch (turn.stage, answer) {
        case (.blocked, .yes): "Search anyway"
        case (.otherBrain(let kind), .yes): "Search with \(WebSearch.searcher(kind) ?? kind.name)"
        case (_, .yes): "Yes, search the web"
        case (_, .no): "Skip it"
        }
        let exchange = Exchange(question: words, brain: brain(for: .ask))
        appendExchange(exchange)
        await reply(to: turn, saying: answer, in: exchange.id, spoken: false)
    }

    /// "Sampleton is a place": the user's own correction, remembered, and then the search as it was asked is
    /// checked again from the start. Nothing is sent that the shield doesn't pass (rule 8).
    func markPlace(_ word: HeldWord, for id: Exchange.ID) async {
        guard state == .unlocked, let turn = exchanges.first(where: { $0.id == id })?.web, turn.isBlocked,
              turn.held.contains(word), vault.placeRefusal(word.text) == nil else { return }
        update { $0.markPlace(word.text) }
        settle(id)
        let exchange = Exchange(question: "\(word.text) is a place", brain: brain(for: .ask))
        appendExchange(exchange)
        await search(turn.query, in: exchange.id, spoken: false, ownWords: turn.ownWords)
    }

    /// The tap that searches with a school's name in it, this once. Said, a yes sends the search without it.
    func searchNamingSchool(_ id: Exchange.ID) async {
        guard state == .unlocked, vault.isAnAdultsPhone, let turn = exchanges.first(where: { $0.id == id })?.web, turn.isBlocked,
              let search = turn.withSchool else { return }
        settle(id)
        let exchange = Exchange(question: "Search with the school's name", brain: brain(for: .ask))
        appendExchange(exchange)
        await self.search(turn.query, in: exchange.id, spoken: false, cleaned: search, ownWords: turn.ownWords)
    }

    /// Apple's on-device model for the shield's second step. None in a UI test, unless its seed stands in for it.
    private var webShieldStep: (@Sendable (String) async throws -> ShieldModelResult)? {
        #if DEBUG
        if isUITest { return Self.seededWebShieldStep }
        #endif
        return ShieldOnDevice.step
    }

    /// The Search the web button under an answer from the brain: the same question, through the
    /// shield, as if it had said "search the web for".
    func searchWeb(for exchange: Exchange) async {
        let turn = Exchange(question: "Search the web for this", brain: brain(for: .ask))
        appendExchange(turn)
        await search(exchange.question, in: turn.id, spoken: false,
                     ownWords: exchange.feature == .ask && !exchange.handedOver && !exchange.pasted)
    }

    private func reply(to waiting: WebTurn, saying answer: WebSearchIntent.Answer, in id: Exchange.ID, spoken: Bool) async {
        guard answer == .yes else {
            tell("OK, I've left it. Nothing was sent.", to: id, web: WebTurn(query: waiting.query, stage: .settled), spoken: spoken)
            return
        }
        switch waiting.stage {
        case .shallI:
            await search(waiting.query, in: id, spoken: spoken, ownWords: waiting.ownWords)
        case .blocked(let fallback):
            // Only what plain code cleaned and checked (`ShieldBlock.fallback`).
            await search(waiting.query, in: id, spoken: spoken, cleaned: fallback, ownWords: waiting.ownWords)
        case .otherBrain(let kind):
            await search(waiting.query, in: id, spoken: spoken, with: kind, ownWords: waiting.ownWords)
        case .found, .settled, .heldBack, .whatFor:
            break
        }
    }

    /// Cleans the search and sends what passes. `cleaned` is a search plain code cleaned, sent
    /// after "search anyway"; `kind` is a brain offered when Ask's can't search. `ownWords` is true
    /// when the user typed or said the search in Ask, so a price in it stays.
    func search(_ query: String, in id: Exchange.ID, spoken: Bool, cleaned: CleanSearch? = nil,
                        with offered: BrainKind? = nil, ownWords: Bool = false) async {
        let ask = brain(for: .ask)
        let kind = offered ?? ask.kind
        let settings = vault.searchLimits
        let hasKey = vault.brainKey(for: kind) != nil
        // In a private chat the Sent log lists the search without its words, and no word of it is remembered as a place.
        let isPrivate = privateChat != nil
        if let problem = WebSearch.problem(settings, brain: kind, on: vault.webSearchOn, hasKey: hasKey) {
            // Ask's brain can't search: offer one that can, never switched without asking.
            if offered == nil, !WebSearch.supports(kind),
               let other = WebSearch.alternative(to: kind, settings: settings, keys: keyedBrains), other == settings.kind {
                tell(problem + " " + WebSearch.offer(other), to: id, web: WebTurn(query: query, stage: .otherBrain(other), ownWords: ownWords),
                     spoken: spoken)
            } else {
                tell(problem, to: id, web: WebTurn(query: query, stage: .settled), spoken: spoken)
            }
            return
        }

        // A spending limit, looked at before the words are even checked: nothing goes either way.
        let searcher = kind == ask.kind ? ask : BrainSettings(kind: kind)
        if holdsForCost(searcher, guess: CostEstimate.search(upTo: settings.allowance(on: Date())), turn: id,
                        waiting: .search(query, cleaned: cleaned, brain: offered, ownWords: ownWords), spoken: spoken) { return }

        var search: CleanSearch
        if let cleaned {
            search = cleaned
        } else {
            doing(.checkingWords)
            let outcome = await WebSearchShield.clean(query, people: vault.webSearchPeople(query: query),
                                                      places: vault.webSearchPlaces, ownWords: ownWords,
                                                      placeWords: vault.webSearchPlaceWords, isAdult: vault.isAnAdultsPhone, model: webShieldStep)
            switch outcome {
            case .ready(let ready):
                search = ready
            case .blocked(let block):
                let stage: WebTurn.Stage = block.fallback.map { .blocked(fallback: $0) } ?? .heldBack
                let held = isPrivate ? [] : vault.heldWords(block)
                tell([block.spoken, PlaceWords.offer(held)].compactMap { $0 }.joined(separator: " "), to: id,
                     web: WebTurn(query: query, stage: stage, ownWords: ownWords, held: held, withSchool: block.withSchool), spoken: spoken)
                return
            }
        }

        // Only after the shield has passed it, and only the town or start of the postcode chosen.
        let mark = openMark
        do {
            search = try await withArea(search, asked: query)
        } catch {
            guard stillOpen(mark) else { return }
            tell("\(error.localizedDescription) Nothing was sent to \(WebSearch.searcher(kind) ?? kind.name). Name a town in your question instead.",
                 to: id, web: WebTurn(query: query, stage: .settled), spoken: spoken)
            return
        }
        // Locked, or the conversation was ended meanwhile: nothing goes.
        guard stillOpen(mark), exchanges.contains(where: { $0.id == id }) else { return }

        let brainSettings = searcher
        let name = WebSearch.searcher(kind) ?? kind.name
        let now = Date()
        doing(.searching(name))
        if isUITest {
            // No network in UI tests: two invented shops, the second without a price.
            let results = [
                WebResult(shop: "Argos", what: "Kids' wellies, size 12", price: "£12.00",
                          url: "https://www.argos.co.uk/product/0000001", seenAt: now),
                WebResult(shop: "John Lewis", what: "Kids' wellies", price: nil,
                          url: "https://www.johnlewis.com/kids-wellies/p0000002", seenAt: now)
            ]
            let mark = CostMark(kind: kind, model: brainSettings.model, what: .webSearch, key: nil, request: nil)
            finish(search, with: kind, results: results, answer: nil, searches: 1, host: WebSearch.host(kind) ?? name,
                   bytes: search.text.utf8.count, in: id, query: query, spoken: spoken,
                   spent: count(AnswerUsage(input: 12_000, output: 600, searches: 1, model: brainSettings.model), from: mark))
            return
        }
        var host = WebSearch.host(kind) ?? name
        var searches = 0
        var spent = CostSum()
        // Set once a request has started, which may have arrived even if it then failed.
        var started = false
        // The question goes on if the person leaves. A price check's or a job's own searches are theirs.
        let asked = exchanges.first { $0.id == id }?.question ?? query
        let away = await beginAway(question: asked, sources: [.webSearch])
        defer { endAway(away, wasSent: started) }
        guard stillOpen(mark) else { return }
        awayWork.maySpend(away?.row.id, AwaySpending(brainSettings, for: .webSearch, guess: CostEstimate.search(upTo: vault.searchLimits.allowance(on: now)), countsSearches: true))
        do {
            var paused: [[String: Any]]?
            var reply: WebSearch.Reply?
            for _ in 0...PriceCheck.maxContinuations {
                // Built afresh each time from the settings as they are now, so switching web search
                // off stops the next send.
                let request = try WebSearch.request(vault.webSearch, brain: brainSettings, on: vault.webSearchOn,
                                                    apiKey: vault.brainKey(for: kind), search: search,
                                                    searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0),
                                                    paused: paused)
                host = request.url?.host ?? host
                // In the Sent log before it goes, then marked with how it ended, as every other send is: one
                // that times out, or ends after a lock, is listed too (rule 1).
                let line = EgressRecord(host: host, purpose: WebSearch.purpose, sources: [.webSearch],
                                        bytesSent: request.httpBody?.count ?? 0, sentText: search.text, removed: search.removed)
                started = true
                if isPrivate { privateChat?.lastSearch = line }
                let sent = try await logged(isPrivate ? line.withoutSearchWords : line) {
                    try await counted(request, networkGuard: vault.webSearchGuard(searchingWith: kind), for: .webSearch)
                }
                spent.add(sent.cost)
                guard stillOpen(mark) else {
                    if let away, let read = try? WebSearch.reply(from: sent.data, kind: kind), read.paused == nil {
                        countSearches(searches + read.searches)
                        fileAway(webAnswer(asked, read, to: search, from: brainSettings, host: host, at: now), for: away)
                    }
                    return
                }
                let read = try WebSearch.reply(from: sent.data, kind: kind)
                searches += read.searches
                paused = read.paused
                reply = reply.map { $0.carriedOn(by: read) } ?? read
                if paused == nil { break }
            }
            let results = reply.map { WebSearch.results(from: $0, seenAt: now) } ?? []
            let answer = reply.flatMap { WebSearch.answer(from: $0, seenAt: now) }
            finish(search, with: kind, results: results, answer: answer, searches: searches, host: host, bytes: nil, in: id,
                   query: query, spoken: spoken, spent: spent)
        } catch let refusal as WebSearch.Refusal {
            countSearches(searches)
            tell(refusal == .noSearchesLeft ? (webSearchProblem ?? "That's today's web searches used.")
                    : (webSearchProblem ?? "Nothing was sent."),
                to: id, web: WebTurn(query: query, stage: .settled), spoken: spoken)
        } catch let stopped as FamilyKeyStopped {
            countSearches(searches)
            tell(stopped.localizedDescription, to: id, web: WebTurn(query: query, stage: .settled, sent: search, searcher: kind), spoken: spoken, sentTo: host)
        } catch BrainError.provider(let status, _) {
            countSearches(searches)
            let words = status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, AI."
                                                       : "\(name) couldn't search just now (error \(status)). Try again in a minute."
            tell(words, to: id, web: WebTurn(query: query, stage: .settled, sent: search, searcher: kind), spoken: spoken, sentTo: host)
        } catch BrainError.declined {
            countSearches(searches)
            tell(BrainRouting.reason(BrainError.declined, brain: brain(for: .ask)), to: id,
                 web: WebTurn(query: query, stage: .settled, sent: search, searcher: kind), spoken: spoken, sentTo: host)
        } catch is NetworkGuardError {
            tell("Web search isn't switched on for \(name), so nothing was sent.", to: id,
                web: WebTurn(query: query, stage: .settled), spoken: spoken)
        } catch {
            countSearches(searches)
            tell("The search didn't finish. Try again in a minute.", to: id,
                 web: WebTurn(query: query, stage: .settled, sent: started ? search : nil, searcher: started ? kind : nil), spoken: spoken,
                 sentTo: started ? host : nil)
        }
    }

    /// What came back after a lock, as it would have been said here: the pages' own words, so nothing in it is acted on.
    private func webAnswer(_ asked: String, _ read: WebSearch.Reply, to search: CleanSearch, from brain: BrainSettings, host: String, at now: Date) -> AwayAnswer {
        let results = WebSearch.results(from: read, seenAt: now), answer = WebSearch.answer(from: read, seenAt: now)
        return AwayAnswer(question: asked, reply: BrainReply(reply: WebSearch.reply(results, answer: answer, search: search.text)), brain: brain, sentTo: host,
                          sources: [.webSearch], results: results, found: answer, searched: search.text)
    }

    private func finish(_ search: CleanSearch, with kind: BrainKind, results: [WebResult], answer: WebAnswer?, searches: Int, host: String,
                        bytes: Int?, in id: Exchange.ID, query: String, spoken: Bool, spent: CostSum) {
        if let bytes {
            // The UI-test stand-in logs the line a real search would, in its throwaway vault.
            let line = EgressRecord(host: host, purpose: WebSearch.purpose, sources: [.webSearch], bytesSent: bytes,
                                    sentText: search.text, removed: search.removed)
            let isPrivate = privateChat != nil
            if isPrivate { privateChat?.lastSearch = line }
            update { $0.record(isPrivate ? line.withoutSearchWords : line) }
        }
        countSearches(searches)
        // The next conversation never builds on the last one's search.
        guard exchanges.contains(where: { $0.id == id }) else { return }
        lastCleanSearch = search
        tell(WebSearch.reply(results, answer: answer, search: search.text), to: id,
             web: WebTurn(query: query, stage: .found(results), sent: search, searcher: kind, answer: answer), spoken: spoken, sentTo: host,
             spent: spent, aloud: WebSearch.reply(results, answer: answer, search: search.text, aloud: true))
    }

    func countSearches(_ searches: Int) {
        guard searches > 0 else { return }
        guard state == .unlocked else {
            // Against today's, now for a job that goes on and in the vault once this is open.
            collectionJob.given?.webSearch.count(searches, on: Date())
            awayWork.seal(.searched(searches, at: Date()))
            return
        }
        update { $0.webSearch.count(searches, on: Date()) }
    }

    /// The brains with a key saved, for "Search with ChatGPT instead?".
    private var keyedBrains: [BrainKind] {
        BrainKind.allCases.filter { $0.usesYourKey && vault.brainKey(for: $0) != nil }
    }

    /// Shows the words on the turn and reads them out when you spoke, or asked for answers aloud.
    /// - Parameter aloud: what is read out when it isn't what is shown.
    private func tell(_ words: String, to id: Exchange.ID, web: WebTurn?, spoken: Bool, sentTo: String? = nil, spent: CostSum = CostSum(),
                      aloud: String? = nil) {
        // Nothing went, so these are Inglenook's own words and no brain is named under them.
        answer(id, reply: words, web: web, sentTo: sentTo, plainly: sentTo == nil, spent: spent)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(aloud ?? words, voice: vault.voice) }
    }

    // MARK: Switching it on

    /// Settings, Connections, Web search: switched on for Ask's brain, having read its screen.
    func agreeToWebSearch() {
        let kind = brain(for: .ask).kind
        guard WebSearch.supports(kind) else { return }
        // The counts stand in until there is an amount for the month, and are whatever they were.
        update { $0.agreeToWebSearch(kind, perQuestion: $0.webSearch.perQuestion, perDay: $0.webSearch.perDay) }
    }

    func switchOffWebSearch() {
        update { $0.switchOffWebSearch() }
    }
}
