import Foundation

// A better deal, looked up (Michael, 29 Dec 2026: "Looking up deals etc would need ai"). The brain chosen for
// Ask searches the web, as web search in Ask does: the same switch, shield, caps and Sent log. It is given a few
// words about the kind of thing, such as "home broadband deals", that the person sees and can change first.
// Never what they pay, who they are with, or a line of a statement. What comes back is set against their
// price here, in plain code, so no brain is told it.

public enum DealSearch {
    /// Words to start from, for a kind of bill with deals to find. From a closed list, so nothing in a bill's
    /// own title can get into them. Empty when Inglenook doesn't know the kind: the person types it.
    public static func words(for item: DueItem) -> String {
        let text = " " + SubscriptionReview.normalised([item.title, item.extras.service ?? "", item.extras.onStatement ?? ""].joined(separator: " ")) + " "
        func has(_ words: [String]) -> Bool { words.contains { text.contains(" \($0) ") } }
        if item.kind == .insurance || has(["insurance", "cover"]) {
            for kind in ["car", "home", "pet", "travel", "life", "phone", "boiler"] where has([kind]) { return "cheaper \(kind) insurance UK, how to compare" }
            return ""
        }
        for (needs, search) in known where has(needs) { return search }
        guard let service = service(in: text) else { return "" }
        return "\(service) UK plans and prices, and cheaper alternatives"
    }

    /// Whether there is anyone else to buy it from. Not a tax, a licence, a fine, school, childcare, rent or water,
    /// which comes from whoever has the pipes: "Look for a better deal" on council tax could only find nothing.
    public static func hasDeals(_ item: DueItem) -> Bool {
        let names = [item.title, item.extras.service ?? "", item.extras.onStatement ?? ""].map { " " + SubscriptionReview.normalised($0) + " " }
        func says(_ words: [String]) -> Bool { names.contains { name in words.contains { name.contains(" \($0) ") } } }
        if item.kind == .insurance || says(["insurance"]) { return true }
        // "Parking fine" and "Thames Water", and not "Fine Wine Club" or "Water cooler".
        let ends = names.contains { name in ["fine", "fines", "water"].contains { name.hasSuffix(" \($0) ") } }
        return !ends && !says(noDeals)
    }

    private static let noDeals = [
        "tax", "taxes", "hmrc", "dvla", "tv licence", "tv license", "tv licensing", "council", "water bill", "water rates", "sewerage",
        "school", "schools", "nursery", "childcare", "childminder", "child maintenance", "student loan", "university",
        "penalty", "penalties", "pcn", "court", "rent", "ground rent", "service charge", "donation", "charity"
    ]

    private static let known: [([String], String)] = [
        (["broadband", "internet", "fibre", "wifi"], "best value home broadband deals UK"),
        (["mobile", "sim", "phone"], "best value SIM only phone plans UK"),
        (["energy", "electric", "electricity", "gas"], "cheapest home energy tariffs UK"),
        (["gym"], "cheaper gym memberships UK"),
        (["breakdown"], "cheaper breakdown cover UK")
    ]

    /// Services by the names everyone knows them by, never the person's own words for theirs.
    private static let services = ["Netflix", "Spotify", "Disney Plus", "Apple Music", "Apple TV", "Amazon Prime", "YouTube Premium", "Now TV", "Paramount Plus",
                                   "iCloud storage", "Google One", "Dropbox", "Xbox Game Pass", "PlayStation Plus", "Audible", "Strava", "Headspace"]

    private static func service(in text: String) -> String? {
        services.first { text.contains(" \(($0.split(separator: " ").count == 1 ? $0 : ($0.hasPrefix("iCloud") ? "iCloud" : $0.replacingOccurrences(of: " Plus", with: ""))).lowercased()) ") }
    }

    /// Why these words can't go yet, or nil. An amount is refused here, before the shield would take it out.
    public static func problem(_ words: String) -> String? {
        let trimmed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Say what kind of thing to look for, such as home broadband." }
        if trimmed.contains("£") { return "Leave out what you pay. Inglenook sets that beside what it finds, on this device." }
        return nil
    }

    // MARK: Setting it against what is paid

    /// A price as a page wrote it, when it plainly says one amount and how often: "£24.99 a month", "£24/mo".
    /// Nil for anything less plain, such as "from £20" with nothing after it, or two prices at once.
    public static func price(in text: String) -> Price? {
        let lower = text.lowercased()
        guard lower.count(where: { $0 == "£" }) == 1, let at = lower.firstIndex(of: "£") else { return nil }
        let after = lower[lower.index(after: at)...]
        let number = after.prefix { $0.isNumber || $0 == "." || $0 == "," }.filter { $0 != "," }
        guard let pounds = Double(number.last == "." ? String(number.dropLast()) : String(number)), pounds > 0, pounds < 100_000 else { return nil }
        let words = after.map { $0.isLetter ? $0 : " " }.split(separator: " ").map { String($0) }
        func says(_ any: Set<String>) -> Bool { !any.isDisjoint(with: words) }
        let monthly = says(["month", "monthly", "mo", "mth", "pm", "pcm"]), yearly = says(["year", "yearly", "yr", "annum", "annual", "annually", "pa"])
        let weekly = says(["week", "weekly", "wk"])
        guard [monthly, yearly, weekly].count(where: { $0 }) == 1 else { return nil }
        return Price(pence: Int((pounds * 100).rounded()), period: monthly ? .monthly : yearly ? .yearly : .weekly)
    }

    /// Less than this a year isn't called cheaper.
    static let worthSaying = 1_200

    /// "About £120 a year less than you pay." Nil when either price isn't known.
    public static func against(_ found: String?, paying: Price?) -> String? {
        guard let found = found.flatMap(price), let paying else { return nil }
        let less = paying.yearlyPence - found.yearlyPence
        if less >= worthSaying { return "About £\(Int((Double(less) / 100).rounded())) a year less than you pay." }
        return less <= -worthSaying ? "Dearer than what you pay." : "About what you pay."
    }

    public static let caution = "A new customer's price often goes up when it ends, and yours may have a fee for leaving early. Check both on the page before you change anything."
}
