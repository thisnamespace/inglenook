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

    func lookForDeal(_ words: String) async -> DealLook {
        guard state == .unlocked else { return .stopped("Unlock Inglenook first.") }
        if let problem = DealSearch.problem(words) ?? webSearchProblem { return .stopped(problem) }
        let ask = brain(for: .ask), kind = ask.kind
        let name = WebSearch.searcher(kind) ?? kind.name
        // `ownWords` false: any amount comes out too, whoever typed it.
        let search: CleanSearch
        switch await WebSearchShield.clean(words, people: vault.webSearchPeople(query: words), places: vault.webSearchPlaces, ownWords: false,
                                           placeWords: vault.webSearchPlaceWords, model: isUITest ? nil : ShieldOnDevice.step) {
        case .ready(let ready): search = ready
        case .blocked: return .stopped("Nothing was sent: those words may hold something private. Say only what kind of thing to look for.")
        }
        let now = Date()
        if isUITest {
            // No network in UI tests: two invented deals, the second without a price.
            return .found(sent: search.text, results: [
                WebResult(shop: "Meadow Broadband", what: "Full fibre 150, 24 months", price: "£24.99 a month", url: "https://www.example.com/fibre", seenAt: now),
                WebResult(shop: "Harbour Broadband", what: "Compare packages", price: nil, url: "https://www.example.org/packages", seenAt: now)
            ])
        }
        var searches = 0
        defer { countSearches(searches) }
        do {
            try await agreeCost(ask, CostEstimate.search(upTo: vault.searchLimits.allowance(on: Date())))
            var paused: [[String: Any]]?
            var reply: WebSearch.Reply?
            for _ in 0...PriceCheck.maxContinuations {
                // Built afresh each time from the settings as they are now, so switching web search off stops the next send.
                let request = try WebSearch.request(vault.webSearch, brain: ask, on: vault.webSearchOn, apiKey: vault.brainKey(for: kind), search: search,
                                                    searches: max(vault.searchLimits.allowance(on: Date()) - searches, 0), paused: paused)
                let line = EgressRecord(host: request.url?.host ?? name, purpose: WebSearch.purpose, sources: [.webSearch],
                                        bytesSent: request.httpBody?.count ?? 0, sentText: search.text, removed: search.removed)
                let sent = try await logged(line) {
                    try await counted(request, networkGuard: vault.webSearchGuard(searchingWith: kind), for: .deals)
                }
                guard state == .unlocked else { return .stopped("Inglenook locked before the answer came.") }
                let read = try WebSearch.reply(from: sent.data, kind: kind)
                searches += read.searches
                paused = read.paused
                reply = read
                if paused == nil { break }
            }
            return .found(sent: search.text, results: reply.map { WebSearch.results(from: $0, seenAt: now) } ?? [])
        } catch let stopped as CostNotAgreed {
            return .stopped(stopped.localizedDescription)
        } catch is WebSearch.Refusal {
            return .stopped(webSearchProblem ?? "Nothing was sent.")
        } catch let stopped as FamilyKeyStopped {
            return .stopped(stopped.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return .stopped(status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, Brain." : "\(name) answered with an error (\(status)).")
        } catch is NetworkGuardError {
            return .stopped("Web search isn't switched on for \(name), so nothing was sent.")
        } catch {
            return .stopped("The search didn't finish.")
        }
    }
}
