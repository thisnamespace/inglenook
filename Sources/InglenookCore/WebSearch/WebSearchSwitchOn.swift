import Foundation

// The switch-on screen for web search, and what the vault needs to run one (Michael's decisions of
// 25 and 26 Dec 2026). The screen names the company each search goes to, says what is sent and what
// is taken out, and gives the rule for health words. Agreeing names that brain: a different brain for
// Ask has to be agreed to again.

extension WebSearch {
    /// What the switch-on screen says, in order, naming the company.
    public static func switchOnFacts(_ kind: BrainKind) -> [String] {
        let name = searcher(kind) ?? kind.name
        let company = provider(kind) ?? name
        return [
            "Each search goes to \(company), on your own \(name) key, and \(company) searches the web for it. Only the search goes: nothing from your calendar, reminders, conversation or anything else Inglenook keeps.",
            "Before it goes, Inglenook's own checks and Apple's on-device model take out names, addresses, postcodes, phone numbers, email addresses, dates of birth and account numbers. A named school, club, hospital or workplace becomes a general one: \u{201C}Headingley swimming club\u{201D} is sent as \u{201C}a swimming club\u{201D}.",
            "A search for something near you says nothing about where you are unless you choose your town or the start of your postcode, such as \u{201C}LS6\u{201D}. Never your address, your full postcode or your exact location. A town you name in the question is sent as you said it, even when it is yours.",
            "Someone in the family becomes their age and, when it matters to the search, what they like, such as \u{201C}a 9-year-old who likes swimming\u{201D}. That is only when Profiles lets a cloud brain see ages and interests. Never their allergies, access needs, school or notes.",
            "A health word stays only when it describes a place or a product, such as \u{201C}autism friendly cinema\u{201D}, \u{201C}coeliac friendly cake\u{201D} or \u{201C}wheelchair accessible\u{201D}, or names a medicine you are shopping for, such as \u{201C}any offers on Calpol\u{201D}. Then the search leaves out the age, the likes and who it is for. A health word about a person, such as \u{201C}my son has autism\u{201D}, a condition, a medicine or a symptom, is taken out.",
            "Names and contact details removed is not the same as anonymous: \(company) knows the search came with your key.",
            "If a check can't finish, nothing is sent, and Inglenook asks: skip it, or search anyway with names and contact details removed?",
            "Inglenook doesn't show you each search before it goes. The Sent log keeps exactly what was sent, and what was taken out, for 30 days. Ask \u{201C}What did you send?\u{201D} to hear it.",
            "What comes back is shown as results: the shop or site, a price only if the page gave one, the link and when it was seen. Inglenook never buys anything, and a change built from a web page waits for your tap."
        ]
    }

    /// The question on the screen's button.
    public static func switchOnTitle(_ kind: BrainKind) -> String {
        "Search with \(searcher(kind) ?? kind.name)"
    }

    /// Why the screen asks again: the brain for Questions isn't the one web search was agreed to for.
    public static func askAgainReason(_ settings: WebSearchSettings, ask: BrainKind) -> String? {
        guard settings.agreedAt != nil, settings.kind != ask, supports(ask) else { return nil }
        let before = searcher(settings.kind) ?? settings.kind.name, after = searcher(ask) ?? ask.name
        return "Web search was switched on for \(before). Questions now go to \(after), so searches would go to \(provider(ask) ?? after) instead. Read what is sent, then switch it on again for \(after)."
    }
}

extension Vault {
    /// The parts of home the shield takes out of every search: the street, the house and the postcode.
    /// The town stays when the question names it, since a search about a town is no use without it
    /// (Michael, 27 Dec 2026). A question that names none still says nothing of where home is, unless
    /// `SearchArea` may.
    public var webSearchPlaces: [String] {
        SearchShield.privateParts(area: profiles.homeArea, address: travel.home?.name)
    }

    /// The family as the shield replaces them in this search. Every name is replaced whatever
    /// Profiles allows; how much each becomes follows what Profiles shows a brain on your own key.
    public func webSearchPeople(query: String, now: Date = Date(), calendar: Calendar = .current) -> [ShieldPerson] {
        let level = ProfileBrief.level(policy: policy, leavesDevice: true, yourKey: true)
        // Someone who visits is only ever "someone", by either name.
        let visiting = visitors.people.flatMap { [$0.name] + (Visitor.shortName(of: $0.name).map { [$0] } ?? []) }
        return ShieldPeople.make(book: profiles, otherNames: visiting, level: level, query: query, now: now, calendar: calendar)
    }

    /// Switches web search on for `kind`, having shown its screen.
    public mutating func agreeToWebSearch(_ kind: BrainKind, perQuestion: Int, perDay: Int, at now: Date = Date()) {
        guard WebSearch.supports(kind) else { return }
        webSearch.kind = kind
        webSearch.perQuestion = min(max(perQuestion, 1), 10)
        webSearch.perDay = min(max(perDay, 1), 200)
        webSearch.agreedAt = now
        policy.set(Grant(access: .read), for: .webSearch)
    }

    /// Switches web search off. It has to be agreed to again to come back on.
    public mutating func switchOffWebSearch() {
        webSearch.agreedAt = nil
        policy.set(.off, for: .webSearch)
    }
}
