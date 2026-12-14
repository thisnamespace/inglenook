import Foundation

/// What a subscription is for. Two in one group are worth a second look.
public enum SubscriptionGroup: String, Codable, Sendable, CaseIterable, Identifiable {
    case music
    case video
    case storage
    case news
    case fitness
    case games
    case other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .music: "music"
        case .video: "TV and film"
        case .storage: "storage"
        case .news: "news"
        case .fitness: "fitness"
        case .games: "games"
        case .other: "other"
        }
    }

    /// A first guess from the service's name, for well-known services only. Anything else is
    /// `other`, which is never counted as an overlap. Plain code: no brain, no look-up.
    public static func guess(for service: String) -> SubscriptionGroup {
        let name = SubscriptionReview.normalised(service)
        let known: [(SubscriptionGroup, [String])] = [
            (.music, ["spotify", "apple music", "youtube music", "tidal", "deezer", "amazon music"]),
            (.video, ["netflix", "disney", "prime video", "apple tv", "now tv", "paramount", "discovery", "britbox", "itvx", "youtube premium"]),
            (.storage, ["icloud", "google one", "dropbox", "onedrive"]),
            (.news, ["times", "guardian", "telegraph", "economist", "financial times", "apple news"]),
            (.fitness, ["strava", "peloton", "fitness", "headspace", "calm"]),
            (.games, ["xbox", "playstation", "nintendo", "apple arcade"])
        ]
        return known.first { $0.1.contains { name.contains($0) } }?.0 ?? .other
    }
}

/// Something about the family's subscriptions worth looking at. Plain code finds these from what the
/// person has entered. They are prompts to look, never advice to cancel: Inglenook doesn't know what
/// a bundle or a family plan costs today.
public struct SubscriptionFinding: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case paidTwice, sameGroup }
    public let kind: Kind
    public let text: String
    /// The reminders it is about.
    public let itemIDs: [String]
    public var id: String { kind.rawValue + ":" + itemIDs.joined(separator: ",") }
}

public enum SubscriptionReview {
    /// The subscriptions among these items: those with a price, trials left out until they start.
    static func subscriptions(_ items: [DueItem]) -> [DueItem] {
        items.filter { $0.kind == .subscription }
    }

    /// "7 subscriptions, £63 a month, £756 a year". Yearly ones are spread across the year, and
    /// one with no price entered is counted and said to be missing.
    public static func total(_ items: [DueItem]) -> String? {
        let all = subscriptions(items)
        guard !all.isEmpty else { return nil }
        let priced = all.compactMap(\.extras.price)
        let yearly = priced.reduce(0) { $0 + $1.yearlyPence }
        var text = "\(all.count) \(all.count == 1 ? "subscription" : "subscriptions")"
        if !priced.isEmpty {
            text += ", about \(Price.pounds((yearly + 6) / 12)) a month, \(Price.pounds(yearly)) a year"
        }
        let missing = all.count - priced.count
        if missing > 0 { text += ". \(missing) \(missing == 1 ? "has" : "have") no price yet" }
        return text + "."
    }

    /// What one monthly subscription adds up to: "£9.99 a month is £119.88 a year".
    public static func overAYear(_ price: Price) -> String? {
        guard price.period != .yearly else { return nil }
        return "\(price.text) is \(Price.pounds(price.yearlyPence)) a year"
    }

    /// Where subscriptions might be brought together: the same service paid for more than once,
    /// and more than one in the same group.
    public static func findings(_ items: [DueItem]) -> [SubscriptionFinding] {
        let all = subscriptions(items).filter { !($0.extras.service ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        var found: [SubscriptionFinding] = []

        let byService = Dictionary(grouping: all) { normalised($0.extras.service ?? "") }
        var twice = Set<String>()
        for name in byService.keys.sorted() {
            guard let same = byService[name], same.count > 1 else { continue }
            let service = same[0].extras.service ?? name
            twice.formUnion(same.map(\.id))
            found.append(SubscriptionFinding(
                kind: .paidTwice,
                text: "\(service) is paid for \(same.count) times. A family or shared plan may cover everyone: check what \(service) charges for one.",
                itemIDs: same.map(\.id).sorted()))
        }

        let byGroup = Dictionary(grouping: all) { $0.extras.group ?? SubscriptionGroup.guess(for: $0.extras.service ?? "") }
        for group in SubscriptionGroup.allCases where group != .other {
            // The same service twice is already said above, so it takes two different services.
            let services = Set((byGroup[group] ?? []).map { normalised($0.extras.service ?? "") })
            guard let same = byGroup[group], services.count > 1 else { continue }
            let names = same.compactMap(\.extras.service).reduce(into: [String]()) { list, name in
                if !list.contains(where: { normalised($0) == normalised(name) }) { list.append(name) }
            }.sorted()
            found.append(SubscriptionFinding(
                kind: .sameGroup,
                text: "\(services.count) \(group.label) subscriptions: \(names.joined(separator: ", ")). Worth checking whether you use them all.",
                itemIDs: same.map(\.id).sorted()))
        }
        return found
    }

    /// The question to put to a brain about bringing subscriptions together. It carries each
    /// service's name, price and period, and nothing else: no reminder title, so no one's name, and
    /// no dates. Empty when there is nothing to ask about.
    public static func question(_ items: [DueItem]) -> String? {
        let lines = subscriptions(items).compactMap { item -> String? in
            guard let service = item.extras.service?.trimmingCharacters(in: .whitespaces), !service.isEmpty else { return nil }
            return "- \(service)" + (item.extras.price.map { ": \($0.text)" } ?? "")
        }.sorted()
        guard lines.count > 1 else { return nil }
        return "These are a UK family's subscriptions. Which could be brought together into a bundle or a family plan, or swapped for a cheaper plan that does the same? Give today's UK prices and where each comes from, and say so when you aren't sure.\n" + lines.joined(separator: "\n")
    }

    /// A service's name for comparing: lower case, no punctuation, single spaces.
    static func normalised(_ service: String) -> String {
        service.lowercased()
            .map { $0.isLetter || $0.isNumber ? $0 : " " }
            .split(separator: " ", omittingEmptySubsequences: true)
            .map { String($0) }
            .joined(separator: " ")
    }
}
