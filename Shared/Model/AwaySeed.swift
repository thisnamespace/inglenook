#if DEBUG
import Foundation
import InglenookCore

/// What finished or stopped while the person was away, for looking at its card on Home (rule 7: all invented):
/// - "-InglenookSeedAway done": shop prices and a school letter, both finished.
/// - "-InglenookSeedAway part": a collection's prices, stopped with two of three found.
/// - "-InglenookSeedAway stopped": a question and a price check, with nothing found and Carry on.
enum AwaySeed {
    private static let asked: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookSeedAway") else { return nil }
        return flag + 1 < arguments.count ? arguments[flag + 1] : "done"
    }()
    static let isOn = asked != nil

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        // What each came from is on, or it would go at once.
        for id in [ConnectorID.meals, .capture, .webSearch, .productPictures] where vault.policy.grant(for: id) == .off {
            vault.policy.set(Grant(access: .read), for: id)
        }
        let earlier = now.addingTimeInterval(-20 * 60)
        switch asked ?? "done" {
        case "part":
            let names = ["Treehouse", "Honey Bakery", "The Moon Boat"]
            let collection = ItemCollection(name: "Thimble Row", owner: "Ella", items: names.map { CollectionItem(name: $0) })
            vault.collections.collections.append(collection)
            var review = CollectionReview(pricesFor: collection)
            for (place, item) in collection.items.prefix(2).enumerated() {
                review.setPrice(ShopPrice(pence: 1_250 + place * 400, site: "thimblerow.example", seen: now), for: item.id)
            }
            let kept = KeptCollectionJob(collectionID: collection.id, name: collection.name, review: review, pictures: [:], choices: [:], wasLooking: true)
            vault.away.put(AwayResult(kind: .collection, name: collection.name, startedAt: earlier, total: 3, found: 2, sources: [.webSearch, .productPictures],
                                      stop: .ended, finding: .collection(kept), again: .collection(collection.id, job: "checkPrices", only: nil)))
        case "stopped":
            vault.away.put(AwayResult(kind: .question, name: "What could we cook for eight on Saturday?", startedAt: earlier, stop: .closed,
                                      again: .question("What could we cook for eight on Saturday?")))
            vault.away.put(AwayResult(kind: .prices, name: "Shop prices", startedAt: earlier, sources: [.meals], stop: .ended, again: .prices))
        default:
            let items = [("milk", "Milk"), ("oats", "Oats")]
            let queries = items.map { PriceQuery(itemKey: $0.0, name: $0.1, shops: [.tesco, .asda]) }
            let prices = items.enumerated().flatMap { place, item in
                [PriceSeen(itemKey: item.0, shop: .tesco, pence: 145 + place * 60, seenAt: earlier),
                 PriceSeen(itemKey: item.0, shop: .asda, pence: 139 + place * 60, seenAt: earlier)]
            }
            vault.away.put(AwayResult(kind: .prices, name: "Shop prices", startedAt: earlier, total: 2, found: 2, sources: [.meals],
                                      finding: .prices(prices, asked: queries), again: .prices))
            let calendar = Calendar.current, day = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 6, to: now) ?? now)
            let drafts = [
                CaptureDraft(kind: .event, title: "Sports day", start: day.addingTimeInterval(9.5 * 3_600), end: day.addingTimeInterval(12 * 3_600), isAllDay: false,
                             person: nil, line: "Sports day is at 9.30am."),
                CaptureDraft(kind: .reminder, title: "Return the trip form", start: day, end: day, isAllDay: true, person: nil, line: "Please return the trip form.")
            ]
            vault.away.put(AwayResult(kind: .letter, name: "Something you gave Capture", startedAt: earlier, total: 2, found: 2, sources: [.capture],
                                      finding: .letter(KeptCapture(drafts: drafts)), again: .screen))
        }
        return vault
    }
}
#endif
