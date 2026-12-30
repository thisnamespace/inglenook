import Foundation
import InglenookCore

// Meals and groceries, step 11 (docs/plans/meals.md, section 8): asking the brain's web search for
// prices, for "Cheapest of" rules, with Claude, ChatGPT or Gemini. Only item names and shop names go,
// to the provider the user's own key is with, through the network guard, and only when Meals is shown
// to that brain at Everything. Each send is listed in the Sent log. What comes back is read as prices
// by plain code and nothing else in it is acted on.
extension AppModel {
    /// Why prices can't be checked right now, or nil when they can.
    var priceCheckProblem: String? {
        let kind = priceCheckBrain.kind
        return PriceCheck.problem(kind: kind, hasKey: vault.brainKey(for: kind) != nil, policy: vault.policy)
    }

    /// The brain that checks prices: the one chosen for Price checks in Settings, Brain, or the
    /// standard brain. Consent and the network guard follow it too.
    var priceCheckBrain: BrainSettings { brain(for: .priceChecks) }

    /// The brain that would check prices, by the name people know it by, or nil when it can't.
    var priceChecker: String? { PriceCheck.searcher(priceCheckBrain.kind) }

    /// Asks for the prices the list needs and keeps what comes back. Returns what to tell the user.
    @discardableResult
    func checkPrices() async -> String {
        let note = await runPriceCheck()
        priceNote = note
        return note
    }

    /// The weekly check, run when the app is opened on or after its day.
    func checkPricesIfDue() async {
        guard state == .unlocked, !isUITest, priceCheckProblem == nil,
              PriceCheck.isDue(vault.meals.priceChecks), !PriceCheck.wanted(in: vault.meals).isEmpty else { return }
        // Nobody tapped for it, so it never goes past a spending limit. It stays due, and says it waits.
        if let stop = costStop(CostJob(priceCheckBrain, guess: priceCheckGuess, byItself: true)) {
            priceNote = CostWords.waiting(stop, asker: vault.costAsker)
            return
        }
        await checkPrices()
    }

    private var priceCheckGuess: CostEstimate.Guess {
        CostEstimate.prices(searches: PriceCheck.wanted(in: vault.meals).reduce(0) { $0 + $1.shops.count })
    }

    private func runPriceCheck() async -> String {
        guard state == .unlocked else { return "Unlock Inglenook first." }
        guard vault.meals.priceChecks.on else { return "Price checks are off." }
        guard !checkingPrices else { return "Already checking." }
        let now = Date()
        // Names on the list are anyone's words, a shared list's too, and the provider searches the web for
        // them. One with a name, a health word or anything else the shield takes out stays here (rule 8).
        let shield = vault.appShield(now: now)
        let wanted = PriceCheck.wanted(in: vault.meals, at: now)
        let queries = wanted.filter { shield.leavesAlone($0.name) }
        guard wanted.isEmpty || !queries.isEmpty else {
            return "Nothing was sent: what's left to check may hold something private, such as a name or a medicine."
        }
        guard !queries.isEmpty else {
            return "Nothing to check: no item to buy is on a Cheapest rule, or every price is under a week old."
        }
        if isUITest {
            // No network in UI tests: invented prices, the second shop 50p under the first.
            let lines = queries.enumerated().flatMap { index, query in
                query.shops.enumerated().map { place, shop in "PRICE|\(index + 1)|\(shop.rawValue)|\(place == 1 ? 300 : 350)|400 g" }
            }
            return keep(PriceCheck.prices(from: lines.joined(separator: "\n"), queries: queries, at: now), asked: queries, at: now)
        }
        if let problem = priceCheckProblem { return problem }

        let brain = priceCheckBrain
        let kind = brain.kind
        let name = PriceCheck.searcher(kind) ?? kind.name
        checkingPrices = true
        defer { checkingPrices = false }
        do {
            let settings = brain
            try await requireConsent(from: nil, settings: settings)
            try await agreeCost(settings, priceCheckGuess)
            var text = ""
            var paused: [[String: Any]]?
            for _ in 0...PriceCheck.maxContinuations {
                // Built afresh each time from the grant as it is now, so a lowered Meals setting stops the next send.
                let request = try PriceCheck.request(settings: settings, apiKey: vault.brainKey(for: kind),
                                                     policy: vault.policy, queries: queries, paused: paused)
                try checkConsentStillCovers(settings)
                // In the Sent log before it goes, then marked with how it ended, even if Inglenook
                // locked meanwhile. Each web search the provider ran is kept on the line, word for word.
                let line = beginSend(EgressRecord(host: request.url?.host ?? "", purpose: "Price check", sources: [.meals],
                                                  bytesSent: request.httpBody?.count ?? 0))
                let sent: CountedAnswer
                do {
                    sent = try await counted(request, networkGuard: vault.networkGuard(sendingTo: settings), for: .prices)
                } catch {
                    finishSend(line, SendOutcome.of(error))
                    throw error
                }
                let read = Result { try PriceCheck.reply(from: sent.data, kind: kind) }
                finishSend(line, .answered, searches: try? read.get().searches)
                guard state == .unlocked else { return "Locked before the prices came back." }
                let reply = try read.get()
                text = reply.text
                paused = reply.paused
                if paused == nil { break }
            }
            return keep(PriceCheck.prices(from: text, queries: queries, at: now), asked: queries, at: now)
        } catch let stopped as CostNotAgreed {
            return stopped.localizedDescription
        } catch let error as ConsentError {
            return error.errorDescription ?? "Not sent."
        } catch is PriceCheck.Refusal {
            return priceCheckProblem ?? "Nothing was sent."
        } catch let stopped as FamilyKeyStopped {
            return stopped.localizedDescription
        } catch BrainError.provider(let status, _) {
            // The request reached the provider: its line in the Sent log says Refused.
            return status == 401 || status == 403 ? "\(name) refused the key. Check it in Settings, Brain."
                                                  : "\(name) answered with an error (\(status)). No prices were changed."
        } catch is NetworkGuardError {
            return "\(name) is switched off, so nothing was sent."
        } catch {
            return "The price check didn't finish. No prices were changed."
        }
    }

    private func keep(_ prices: [PriceSeen], asked queries: [PriceQuery], at now: Date) -> String {
        setMeals { $0.record(prices: prices, at: now) }
        let items = Set(prices.map(\.itemKey)).count
        guard items > 0 else { return "No prices found for \(queries.count == 1 ? "that item" : "those \(queries.count) items")." }
        return "Found prices for \(items) of \(queries.count) \(queries.count == 1 ? "item" : "items")."
    }
}
