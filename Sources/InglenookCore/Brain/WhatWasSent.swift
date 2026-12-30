import Foundation

/// What the badge under an answer opens: which model answered, what went to it, who has it now, and
/// what they keep (Michael, 30 Dec 2026). It was small print under every answer, which nobody read and
/// everybody scrolled past. The badge stays on each answer and still names the brain and where the
/// question went; the rest is one tap away, for each answer and not only the last. The first send to a
/// brain still waits for the consent sheet, which says all of this before anything goes (`ConsentBook`).
public struct WhatWasSent: Sendable, Equatable {
    /// Plain sentences, in order.
    public var lines: [String]
    /// The words of a web search, exactly as they went.
    public var searched: String?
    /// True when a send was made and is in the Sent log, so the screen may link to it.
    public var listedInSentLog: Bool
    /// What it cost on the user's own key, in words (`CostWords.answer`). Nil when nothing was charged to one.
    public var cost: String?

    public init(lines: [String], searched: String? = nil, listedInSentLog: Bool = false, cost: String? = nil) {
        self.lines = lines
        self.searched = searched
        self.listedInSentLog = listedInSentLog
        self.cost = cost
    }

    /// Inglenook's own reading, on this device.
    public static let plainly = WhatWasSent(lines: ["Inglenook answered this itself, on this device. No AI was asked, and none was told."])

    /// An answer from a brain: `AskFooterWords` says what went and where.
    /// - Parameter removed: what the shield swapped for labels first.
    public static func brain(_ words: AskFooterWords.Words, removed: [ShieldDetail] = []) -> WhatWasSent {
        let swapped = ShieldDetail.sentence(removed).map { ["Swapped for labels before it went: \($0)."] } ?? []
        return WhatWasSent(lines: [words.text] + swapped, listedInSentLog: words.listedInSentLog)
    }

    /// A web search with the brain that ran it.
    /// - Parameter isPrivate: it was in a private chat, whose words the Sent log doesn't keep.
    public static func webSearch(_ search: CleanSearch, with kind: BrainKind, isPrivate: Bool = false) -> WhatWasSent {
        let name = WebSearch.searcher(kind) ?? kind.name, company = WebSearch.provider(kind) ?? kind.name
        var lines = ["\(name) searched the web for the words above. Only they went to \(company), and that you are in the UK. "
                        + "Nothing went from your calendar, reminders or the rest of this conversation."]
        if let removed = ShieldDetail.sentence(search.removed) { lines.append("Taken out before it went: \(removed).") }
        if let area = search.area { lines.append("\u{201C}\(area)\u{201D} was put in for \u{201C}near me\u{201D}, as you chose in Settings.") }
        if let keeps = ConsentBook.keepsInBrief(kind) { lines.append(keeps) }
        lines.append(isPrivate ? "The Sent log lists the search without its words, as this is a private chat." : "The Sent log keeps the exact words for 30 days.")
        return WhatWasSent(lines: lines, searched: search.text, listedInSentLog: true)
    }

    /// The weather, from Apple. No brain is asked.
    /// - Parameter named: a place that isn't home was named, so Apple Maps was asked where it is.
    public static func weather(named: Bool) -> WhatWasSent {
        WhatWasSent(lines: ["Apple Weather gave the forecast for an area about a kilometre across. No AI was asked, and nothing about you or your question went."
                                + (named ? " The name of the place went to Apple Maps to be found, with home to about a kilometre if it is saved, so the nearest of that name is the one used." : "")],
                    listedInSentLog: true)
    }

    /// A place Apple Maps was asked for and didn't know.
    public static let placeNotFound = WhatWasSent(lines: ["Apple Maps was asked for the place by its name, and didn't find it. No AI was asked."], listedInSentLog: true)

    /// Whole days out, found by plain code with Apple Maps.
    /// - Parameter weather: Weather is on, so Apple Weather was asked about each place too.
    public static func dayOut(weather: Bool) -> WhatWasSent {
        WhatWasSent(lines: ["Apple Maps was asked for places near your area, how long each journey takes, and car parks and places to eat close by. It got your area to about a kilometre, and the day and time you'd arrive."
                                + (weather ? " Apple Weather was asked for the forecast there, to about a kilometre." : ""),
                            "Apple never got your question, who is going or why. No AI was asked, and none was told."], listedInSentLog: true)
    }

    /// The BBC's headlines. The same request goes for everyone.
    public static let headlines = WhatWasSent(lines: ["The BBC was asked for its list of top stories. The request is the same for everyone, and nothing about you or your question went. No AI was asked, or shown a headline."],
                                              listedInSentLog: true)

    /// Something asked of the family's own home, by plain code (`HomeAbility`).
    public static let home = WhatWasSent(lines: ["Your own home answered this. This phone asked it straight, sealed so that nothing on the way can read it. No AI off this phone was asked, and none was told.",
                                                 "The answer goes when Inglenook locks. It isn't kept with this conversation."], listedInSentLog: true)

    /// How a line, a bus or the trains between two stations are running.
    /// - Parameter sources: TfL line status, National Rail or both.
    public static func running(_ sources: [ConnectorID]) -> WhatWasSent {
        var lines: [String] = []
        if sources.contains(.tflStatus) { lines.append("Transport for London was asked how a line or a bus is running, by its name. Nothing else went.") }
        if sources.contains(.nationalRail) { lines.append("National Rail was asked for the trains between two stations, by their codes, with your own key. Nothing else went.") }
        return WhatWasSent(lines: lines + ["Neither is ever sent home, the event, who is going or why. No AI was asked, and none was told."], listedInSentLog: true)
    }

    /// An email looked for in Gmail by plain code.
    public static let mail = WhatWasSent(lines: ["Inglenook looked in Gmail itself, from this device. Google was sent the words it searched your inbox for. No AI was asked, or shown an email."],
                                         listedInSentLog: true)
}
