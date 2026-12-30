import Foundation

// What a web search says back (Michael, 30 Dec 2026). It used to read out the names of the sites it found,
// one after another, with the same site three times and "The links are on screen" to someone looking at
// them. Now several pages of one site are one result, and the reply says what was found.

extension WebSearch {
    // MARK: One result for each site

    /// Sites that hold other people's, so two pages there are two sites.
    private static let hosting: Set<String> = ["wordpress", "blogspot", "wixsite", "weebly", "github", "facebook", "instagram", "youtube", "etsy", "ebay",
                                               "gumtree", "medium", "substack", "tumblr", "google"]
    /// The ends of an address that come after a site's own name.
    private static let endings: Set<String> = ["co", "com", "org", "gov", "ac", "net", "nhs", "ltd", "plc", "sch", "uk", "eu", "ie", "de", "fr", "us",
                                               "info", "shop", "store", "io", "app", "tv", "me"]

    /// "thimblerow" for www.thimblerow.com, shop.thimblerow.co.uk and thimblerow.co.uk, which are one maker.
    static func siteName(_ url: String) -> String {
        guard let host = URL(string: url)?.host.map(bareHost) else { return url }
        var parts = host.split(separator: ".").map(String.init)
        // The first is never an ending: "nhs.uk" is the NHS.
        while parts.count > 1, let last = parts.last, endings.contains(last) { parts.removeLast() }
        guard let name = parts.last else { return host }
        return hosting.contains(name) ? pageKey(url) : name
    }

    /// Several pages of one site as one result, the first and best of them. Two things a shop has a price for
    /// are two results, since they are not the same thing.
    static func oneEach(_ results: [WebResult]) -> [WebResult] {
        var kept: [WebResult] = []
        for result in results {
            let site = siteName(result.url)
            guard let index = kept.firstIndex(where: { siteName($0.url) == site }) else {
                kept.append(result)
                continue
            }
            guard result.price != nil else { continue }
            // A page with a price says more than one without.
            if kept[index].price == nil { kept[index] = result } else { kept.append(result) }
        }
        return kept
    }

    // MARK: The reply

    /// An answer that is about the question and not the web: "Your question didn't name a place. Tell me
    /// your town". It helps nobody, so the pages are shown without it.
    static func talksBack(_ answer: String) -> Bool {
        answer.range(of: #"(?i)\b(?:your (?:question|search|query)|(?:didn't|did not|doesn't|does not) (?:name|say|specify|mention) (?:a|the|which|what) (?:place|town|city|area|location)|tell me (?:your|which|what|where)|let me know|(?:could|can) you (?:tell|clarify|confirm))\b"#,
                     options: .regularExpression) != nil
    }

    /// The reply: the short answer and where it came from, the prices, or the sites that may help.
    /// - Parameters:
    ///   - search: what was sent, to say when nothing came back.
    ///   - aloud: it will be spoken, so it says that the links are on the screen. Someone reading can see them.
    public static func reply(_ results: [WebResult], answer: WebAnswer?, search: String, aloud: Bool = false) -> String {
        var parts: [String] = []
        if let answer {
            let ends = answer.text.last.map { ".?!".contains($0) } ?? false
            parts = [answer.text + (ends ? "" : "."), "That's from \(answer.site)."]
        }
        if let prices = Self.prices(results) { parts.append(prices) }
        if parts.isEmpty { parts.append(Self.sites(results) ?? nothing(search)) }
        if aloud, !links(results, answer: answer).isEmpty { parts.append("The links are on the screen.") }
        return parts.joined(separator: " ")
    }

    /// "The best price I saw..." is not for Inglenook to say: the pages may be for different things.
    private static func prices(_ results: [WebResult]) -> String? {
        let seen = results.compactMap { result in result.price.map { "\($0) at \(result.shop)" } }.prefix(spokenCount)
        guard let last = seen.last else { return nil }
        return seen.count == 1 ? "I saw a price of \(last)." : "I saw prices of \(seen.dropLast().joined(separator: ", ")) and \(last)."
    }

    /// The sites by name. What a page says about itself is someone else's words, so it is shown, not read out.
    private static func sites(_ results: [WebResult]) -> String? {
        var names: [String] = []
        for result in results where !names.contains(result.shop) { names.append(result.shop) }
        guard let first = names.first else { return nil }
        if names.count == 1 { return "I didn't find a short answer, but \(first) looks like the place to look." }
        let shown = names.prefix(spokenCount)
        let list = names.count > shown.count ? shown.joined(separator: ", ") + " and \(names.count - shown.count) more"
            : shown.dropLast().joined(separator: ", ") + " and " + (shown.last ?? "")
        return "I didn't find a short answer, but these may help: \(list)."
    }

    private static func nothing(_ search: String) -> String {
        "I looked for \u{201C}\(search)\u{201D} and found nothing useful. Try other words, or name a shop or a town."
    }

    // MARK: Under the results

    /// What is worth saying about a page's age: nothing, unless it shows a price. A page over a year old says
    /// so in words, and never as "3325 days ago".
    public static func ageNote(_ result: WebResult, calendar: Calendar = .current) -> String? {
        guard result.price != nil, let age = result.pageAge?.trimmingCharacters(in: .whitespaces), !age.isEmpty,
              let days = Self.days(age, before: result.seenAt, calendar: calendar) else { return nil }
        if days >= 365 { return "This is an old page, so check the price." }
        return days < 7 ? nil : "The page was last updated \(days < 60 ? "\(days / 7) \(days / 7 == 1 ? "week" : "weeks")" : "\(days / 30) months") ago."
    }

    /// Days since "3325 days ago", "2 weeks ago" or "April 30, 2025", as the search engines write it.
    static func days(_ age: String, before seen: Date, calendar: Calendar) -> Int? {
        if let parts = CollectionReading.groups(#"(?i)^(\d{1,5}|an?)\s+(minute|hour|day|week|month|year)s?\s+ago$"#, age) {
            let count = Int(parts[0]) ?? 1
            switch parts[1].lowercased() {
            case "day": return count
            case "week": return count * 7
            case "month": return count * 30
            case "year": return count * 365
            default: return 0
            }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        for format in ["MMMM d, yyyy", "MMM d, yyyy", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: age) { return max(calendar.dateComponents([.day], from: date, to: seen).day ?? 0, 0) }
        }
        return nil
    }
}
