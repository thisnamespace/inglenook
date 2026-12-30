import Foundation

/// What a payment was for, to add up a month. Plain code guesses it from the payee's words; the
/// person can change one for the sitting, and the change isn't kept.
public enum MoneyCategory: String, Sendable, Hashable, CaseIterable, Identifiable, Codable {
    case groceries
    case eatingOut
    case household
    case subscriptions
    case transport
    case shopping
    case technology
    case health
    case children
    case leisure
    case holidays
    case cash
    case fees
    case transfers
    case moneyIn
    case other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .groceries: "Food shopping"
        case .eatingOut: "Eating out"
        case .household: "Home and bills"
        case .subscriptions: "Subscriptions"
        case .transport: "Getting about"
        case .shopping: "Shopping"
        case .technology: "Tech"
        case .health: "Health"
        case .children: "Children"
        case .leisure: "Days out and hobbies"
        case .holidays: "Holidays and travel"
        case .cash: "Cash"
        case .fees: "Fees and interest"
        case .transfers: "Between your accounts"
        case .moneyIn: "Money in"
        case .other: "Other"
        }
    }

    /// Counted as spending in a month's total.
    public var isSpending: Bool { ![.transfers, .moneyIn].contains(self) }
}

/// Guesses from the payee's words. Generic words, a few household names any UK statement carries, then the
/// well-known places (`KnownPlaces`); never anything learned from the family.
public enum PayeeRules {
    /// Goes up when the same payee may be guessed differently, so months kept before are added up again (`MoneyStore.addUpWithNewRules`).
    /// 2: a refund is sorted with the place it came from.
    static let version = 2

    static let words: [(MoneyCategory, [String])] = [
        (.groceries, ["corner shop", "supermarket", "grocer", "greengrocer", "butcher", "baker", "bakery", "farm shop", "market", "food hall",
                      "tesco", "sainsbury", "asda", "morrisons", "waitrose", "aldi", "lidl", "co op", "coop", "iceland", "ocado"]),
        // Before eating out, whose "inn" and "bar" are in some of their names.
        (.holidays, ["hotel", "hotels", "premier inn", "travelodge", "holiday inn", "airbnb", "booking com", "airlines", "airways", "airport", "easyjet",
                     "ryanair", "jet2", "ferry", "ferries", "eurostar", "campsite", "camping", "caravan", "holiday", "holidays"]),
        (.technology, ["currys", "electronics", "computer", "computers", "computing", "laptops", "camera", "cameras", "software", "hosting", "domains",
                       "ebuyer", "overclockers", "scan computers", "phone shop", "apple store"]),
        (.eatingOut, ["cafe", "coffee", "restaurant", "pizza", "pub", "inn", "bistro", "kitchen", "takeaway", "chippy",
                      "fish and chips", "burger", "deli", "tea room", "bar"]),
        (.household, ["energy", "electric", "gas", "water", "council", "insurance", "mobile", "broadband", "telecom",
                      "rent", "mortgage", "letting", "tv licence", "hardware", "diy", "garden centre"]),
        (.transport, ["fuel", "petrol", "garage", "rail", "railway", "trains", "bus", "coach", "taxi", "parking", "car park",
                      "tfl", "toll", "charging", "ev charge"]),
        (.health, ["pharmacy", "chemist", "dentist", "dental", "doctor", "surgery", "optician", "physio", "clinic"]),
        (.children, ["school", "nursery", "childcare", "swimschool", "swim school", "toy", "toys", "scouts", "guides"]),
        (.leisure, ["cinema", "theatre", "museum", "zoo", "leisure", "gym", "pool", "bowling", "tickets", "bookshop", "books"]),
        (.shopping, ["shop", "store", "stores", "boutique", "clothing", "fashion", "online", "marketplace", "department"])
    ]

    /// The category for a payment, from its kind and then its payee's words. A subscription
    /// service Inglenook knows by name counts as a subscription.
    public static func guess(_ payment: Payment) -> MoneyCategory {
        switch payment.kind {
        case .transfer: return .transfers
        case .cash: return .cash
        case .fee: return .fees
        case .moneyIn: return .moneyIn
        default: break
        }
        return guess(payee: payment.payee)
    }

    /// From the payee's words alone.
    public static func guess(payee: String) -> MoneyCategory {
        if SubscriptionGroup.guess(for: payee) != .other { return .subscriptions }
        let plain = " " + SubscriptionReview.normalised(payee) + " "
        for (category, list) in words where list.contains(where: { plain.contains(" \($0) ") }) {
            return category
        }
        return KnownPlaces.find(payee)?.category ?? .other
    }
}
