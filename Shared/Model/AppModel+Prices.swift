import Foundation
import InglenookCore

// Meals and groceries, step 11 (docs/plans/meals.md, section 8): asking the brain's web search for
// prices, for "Cheapest of" rules. Only item names and shop names go, to the provider the user's
// own key is with, through the network guard, and each check is listed in the Sent log. What comes
// back is read as prices by plain code and nothing else in it is acted on.
extension AppModel {
    /// Why prices can't be checked right now, or nil when they can.
    var priceCheckProblem: String? {
        guard PriceCheck.supports(brain(for: .priceChecks).kind) else {
            return "Checking prices needs Claude on your own key, chosen in Settings, Brain. Other brains can't search the web from Inglenook yet."
        }
        guard vault.brainKey(for: brain(for: .priceChecks).kind) != nil else { return "Add your Claude key in Settings, Brain." }
        return nil
    }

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
        await checkPrices()
    }

    private func runPriceCheck() async -> String {
        guard state == .unlocked else { return "Unlock Inglenook first." }
        guard vault.meals.priceChecks.on else { return "Price checks are off." }
        guard !checkingPrices else { return "Already checking." }
        let now = Date()
        let queries = PriceCheck.wanted(in: vault.meals, at: now)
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

        checkingPrices = true
        defer { checkingPrices = false }
        do {
            let settings = brain(for: .priceChecks)
            try await requireConsent(from: nil, settings: settings)
            var text = ""
            var paused: [[String: Any]]?
            for _ in 0...PriceCheck.maxContinuations {
                let request = try PriceCheck.request(settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                                     queries: queries, paused: paused)
                try checkConsentStillCovers(settings)
                let sent = try await GuardedHTTP.send(request, networkGuard: vault.networkGuard(sendingTo: settings))
                guard state == .unlocked else { return "Locked before the prices came back." }
                update { $0.record(EgressRecord(host: sent.host, purpose: "Price check", sources: [.meals], bytesSent: sent.bytesSent)) }
                let reply = try PriceCheck.reply(from: sent.data)
                text = reply.text
                paused = reply.paused
                if paused == nil { break }
            }
            return keep(PriceCheck.prices(from: text, queries: queries, at: now), asked: queries, at: now)
        } catch let error as ConsentError {
            return error.errorDescription ?? "Not sent."
        } catch BrainError.provider(let status, _) {
            return status == 401 || status == 403 ? "Claude refused the key. Check it in Settings, Brain."
                                                  : "Claude answered with an error (\(status)). No prices were changed."
        } catch is NetworkGuardError {
            return "Claude is switched off, so nothing was sent."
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
