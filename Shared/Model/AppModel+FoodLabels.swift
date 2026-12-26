import Foundation
import InglenookCore

// Meals and groceries, step 9 (docs/plans/meals.md, section 6): looking a barcode up at Open Food
// Facts. Only the barcode goes, through the network guard, and only with Food labels switched on.
// Each lookup is in the Sent log, and each label is kept so a product is asked for once.
extension AppModel {
    var foodLabelsOn: Bool { vault.policy.grant(for: .foodLabels).access > .off }

    /// Looks up a barcode the user scanned or typed. Returns the label, if one was found or was
    /// already kept, and what to tell them.
    /// - Parameter standsFor: the ingredient or shopping item the product is, when looked up from one.
    func lookUpLabel(_ text: String, standsFor: String = "") async -> (label: FoodLabel?, note: String) {
        guard state == .unlocked else { return (nil, "Unlock Inglenook first.") }
        guard let barcode = Barcode.clean(text) else {
            return (nil, "That isn't a product barcode. Type the 8, 12 or 13 digits under the bars.")
        }
        if var kept = vault.meals.label(barcode: barcode) {
            if !standsFor.isEmpty { kept.standsFor = standsFor }
            keep(kept)
            return (kept, "Already looked up, so nothing was sent.")
        }
        guard foodLabelsOn else { return (nil, "Food labels is off. Switch it on above to look a barcode up.") }

        var found: FoodLabel?
        if isUITest {
            // No network in UI tests: an invented product.
            found = FoodLabel(barcode: barcode, name: "Baked beans in tomato sauce", brand: "Beanco", quantity: "415 g",
                              figures: LabelFigures(kcal: 81, protein: 4.7, fat: 0.2, carbohydrate: 12.5, sugars: 4.3, fibre: 3.7,
                                                    saturates: 0.1, salt: 0.6),
                              allergens: [.soya], traces: [.milk], seenAt: Date())
        } else {
            guard let request = FoodLabels.request(for: barcode) else { return (nil, "That barcode couldn't be looked up.") }
            // In the Sent log before it goes, then marked with how it ended, even if Inglenook locked
            // meanwhile. "No such product" (404) is an answer, not a refusal.
            let line = beginSend(EgressRecord(host: request.url?.host ?? FoodLabels.host, purpose: "Barcode lookup",
                                              sources: [.foodLabels], bytesSent: barcode.utf8.count))
            do {
                let sent: GuardedHTTP.Result
                do {
                    sent = try await GuardedHTTP.send(request, networkGuard: vault.networkGuard)
                    finishSend(line, .answered)
                } catch {
                    var notFound = false
                    if case .provider(404, _)? = error as? BrainError { notFound = true }
                    finishSend(line, notFound ? .answered : SendOutcome.of(error))
                    throw error
                }
                guard state == .unlocked else { return (nil, "Locked before the answer came back.") }
                found = try FoodLabels.label(from: sent.data, barcode: barcode)
            } catch BrainError.provider(let status, _) where status == 404 {
                found = nil
            } catch BrainError.provider(let status, _) {
                return (nil, status == 429 ? "Open Food Facts asks for a pause between lookups. Try again in a minute."
                                           : "Open Food Facts answered with an error (\(status)).")
            } catch is NetworkGuardError {
                return (nil, "Food labels is off, so nothing was sent.")
            } catch is FoodLabels.Problem {
                return (nil, "Open Food Facts sent something Inglenook couldn't read.")
            } catch {
                return (nil, "The lookup didn't finish. Check the connection and try again.")
            }
        }
        guard var label = found else { return (nil, "Open Food Facts doesn't know that product.") }
        label.standsFor = standsFor
        keep(label)
        return (label, "Found \(label.title).")
    }

    /// Keeps a label. One that stands for an item on the shopping list gives that item its brand,
    /// where it has none, so the rule for name brands can apply.
    func keep(_ label: FoodLabel) {
        setMeals { book in
            book.keep(label)
            let key = GroceryBuilder.key(for: label.standsFor)
            guard !key.isEmpty, !label.brand.isEmpty else { return }
            for item in book.list.items where item.key == key && !item.ticked && (item.brand ?? "").isEmpty {
                book.list.setBrand(label.brand, for: item.id)
            }
        }
    }
}
