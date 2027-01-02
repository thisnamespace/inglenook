import Foundation
import InglenookCore

/// Looking for a better deal, from Where you could save. It is a web search and nothing more: the same switch,
/// brain, shield, caps, guard and Sent log as in Ask. It takes only words the person has seen, and is never
/// handed a bill, so what they pay can't go with them.
extension AppModel {
    enum DealLook {
        /// What was sent, word for word, and what came back. In memory only.
        case found(sent: String, results: [WebResult])
        case stopped(String)
    }

    /// The brain that would search, by name, or nil when none can.
    var dealSearcher: String? { WebSearch.searcher(brain(for: .ask).kind) }

    /// It goes on if the person leaves `screen`, and what it found is then on Home, without the bill it was for.
    /// - Parameter screen: nil for a present someone wished for, which stops at a lock as it always has: it is nobody
    ///   else's business, and a row on Home is seen by whoever is looking.
    /// - Returns: nil when it finished away.
    func lookForDeal(_ words: String, for screen: AwayWatch?) async -> DealLook? {
        guard state == .unlocked else { return .stopped("Unlock Inglenook first.") }
        if let problem = DealSearch.problem(words) ?? webSearchProblem { return .stopped(problem) }
        let ask = brain(for: .ask), kind = ask.kind
        let name = WebSearch.searcher(kind) ?? kind.name
        // The person's own words, on the screen with the button that sends them. `DealSearch.problem` has refused an amount.
        let search: CleanSearch
        switch await WebSearchShield.clean(words, people: vault.webSearchPeople(query: words), places: vault.webSearchPlaces, ownWords: true,
                                           placeWords: vault.webSearchPlaceWords, model: isUITest ? nil : ShieldOnDevice.step) {
        case .ready(let ready): search = ready
        case .blocked: return .stopped("Nothing was sent: those words may hold something private. Say only what kind of thing to look for.")
        }
        // Cleaned, and locked or left off while it was.
        guard state == .unlocked else { return .stopped("Inglenook locked before anything was sent.") }
        let now = Date()
        if isUITest {
            // No network in UI tests: two invented deals, the second without a price.
            return .found(sent: search.text, results: [
                WebResult(shop: "Meadow Broadband", what: "Full fibre 150, 24 months", price: "£24.99 a month", url: "https://www.example.com/fibre", seenAt: now),
                WebResult(shop: "Harbour Broadband", what: "Compare packages", price: nil, url: "https://www.example.org/packages", seenAt: now)
            ])
        }
        let guess = CostEstimate.search(upTo: vault.searchLimits.allowance(on: now))
        let job = AwayResult(kind: .deal, name: "A better deal", sources: [.webSearch])
        do {
            try await agreeCost(ask, guess)
            guard let screen else { return .found(sent: search.text, results: try await searchForDeal(search, asking: ask, at: now)) }
            let found = try await keepGoing(job, asking: kind, for: screen, { [weak self] _ -> [WebResult] in
                guard let self, self.state == .unlocked else { throw LockedMeanwhile() }
                self.awayWork.maySpend(job.id, AwaySpending(ask, for: .deals, guess: guess, countsSearches: true))
                return try await self.searchForDeal(search, asking: ask, at: now, goesOn: job.id)
            }, found: { results in
                job.ended(results.isEmpty ? nil : .deal(results, sent: search.text), found: results.count)
            })
            return found.map { .found(sent: search.text, results: $0) }
        } catch is LockedMeanwhile {
            return .stopped("Inglenook locked before the answer came.")
        } catch let stopped as CostNotAgreed {
            return .stopped(stopped.localizedDescription)
        } catch is WebSearch.Refusal {
            return .stopped(webSearchProblem ?? "Nothing was sent.")
        } catch let stopped as FamilyKeyStopped {
            return .stopped(stopped.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return .stopped(status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, AI." : "\(name) answered with an error (\(status)).")
        } catch BrainError.declined {
            return .stopped(BrainRouting.reason(BrainError.declined, brain: ask))
        } catch is NetworkGuardError {
            return .stopped("Web search isn't switched on for \(name), so nothing was sent.")
        } catch {
            return .stopped("The search didn't finish.")
        }
    }

    /// Asks, and carries on a search that paused. After a lock an answer already on its way is read, and nothing more goes.
    private func searchForDeal(_ search: CleanSearch, asking ask: BrainSettings, at now: Date, goesOn away: AwayResult.ID? = nil) async throws -> [WebResult] {
        let kind = ask.kind, name = WebSearch.searcher(kind) ?? kind.name
        var searches = 0
        defer { countSearches(searches) }
        var paused: [[String: Any]]?
        var reply: WebSearch.Reply?
        for _ in 0...PriceCheck.maxContinuations {
            // Built afresh each time from the settings as they are now, so switching web search off stops the next send.
            let request = try WebSearch.request(vault.webSearch, brain: ask, on: vault.webSearchOn, apiKey: vault.brainKey(for: kind), search: search,
                                                searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0), paused: paused)
            let line = EgressRecord(host: request.url?.host ?? name, purpose: WebSearch.purpose, sources: [.webSearch],
                                    bytesSent: request.httpBody?.count ?? 0, sentText: search.text, removed: search.removed)
            let networkGuard = vault.webSearchGuard(searchingWith: kind)
            let sent = try await logged(line) { try await counted(request, networkGuard: networkGuard, for: .deals) }
            let read = try WebSearch.reply(from: sent.data, kind: kind)
            searches += read.searches
            guard state == .unlocked || awayWork.carries(away) else { throw LockedMeanwhile() }
            paused = read.paused
            reply = reply.map { $0.carriedOn(by: read) } ?? read
            if paused == nil || state != .unlocked { break }
        }
        return reply.map { WebSearch.results(from: $0, seenAt: now) } ?? []
    }
}
