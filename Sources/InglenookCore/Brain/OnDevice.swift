import Foundation

/// Why Apple's on-device brain can or can't answer right now.
/// The app maps Apple's own availability value onto this, so the wording is tested here.
public enum OnDeviceStatus: String, Sendable, Equatable, CaseIterable {
    case ready
    /// The phone is too old, or iOS is older than 26.
    case deviceNotEligible
    /// The phone could run it, but Apple Intelligence is off in Settings.
    case switchedOff
    /// Apple Intelligence is on and the model is still downloading or loading.
    case notReady
    case unknown

    /// True when waiting or a change in Settings would fix it. The phone itself is fine.
    public var fixableOnThisDevice: Bool {
        self == .switchedOff || self == .notReady
    }

    public var message: String {
        switch self {
        case .ready:
            return "Apple's on-device AI. Free, and nothing leaves the device."
        case .deviceNotEligible:
            return "This device can't run Apple's on-device AI. That needs an iPhone 15 Pro or newer on iOS 26, with Apple Intelligence switched on. Inglenook works without it: add events by hand, or choose another AI in Settings."
        case .switchedOff:
            return "This device can run Apple's on-device AI, but Apple Intelligence is switched off. Turn it on in the Settings app under Apple Intelligence & Siri, then come back. Until then you can add events by hand."
        case .notReady:
            return "Apple's on-device AI isn't ready yet. iOS is still downloading or loading it, which can take a while on Wi-Fi after Apple Intelligence is first switched on. Until then you can add events by hand."
        case .unknown:
            return "Apple's on-device AI isn't available right now. Inglenook works without it: add events by hand, or choose another AI in Settings."
        }
    }
}

/// How much of the family's data fits in one question to one of Apple's models.
/// Used for the on-device model and for Private Cloud Compute, which reports a far larger window.
public enum OnDeviceBudget {
    /// The window Apple documented for the first on-device model, in tokens.
    public static let baselineContextSize = 4096
    /// What Inglenook has always sent to a model with that window.
    public static let baselineItems = 40

    /// Scales the number of events, reminders and facts with the model's window.
    /// On iOS 27 an iPhone 17 Pro reports about 8,192 tokens, so it gets twice as many as a 4,096 phone.
    /// Kept between 20 and 120 so an odd reading can't starve or flood the prompt.
    public static func itemLimit(contextSize: Int?) -> Int {
        guard let contextSize, contextSize > 0 else { return baselineItems }
        let scaled = contextSize * baselineItems / baselineContextSize
        return min(120, max(20, scaled))
    }
}

/// Shares the few items a small window holds fairly between sources, so a busy calendar can't push
/// every reminder, fact and profile out of it. Used for Apple's two models, which take a set number
/// of items (`OnDeviceBudget`).
public enum ContextShare {
    /// The longest an item's notes may run in a small window. Past it they are cut, with an ellipsis.
    public static let detailLimit = 160
    /// The longest a title may run, except a profile that holds an allergy, which is kept whole.
    public static let titleLimit = 120

    /// At most `limit` items, in the order they came in. Kept whatever the limit:
    /// - a note that a source couldn't be read, so no brain calls the week empty;
    /// - an item the question names by id, such as a check-in to suggest a change to;
    /// - every profile that names an allergy: a suggestion that ignores one is worse than none.
    /// The rest are shared out a source at a time, each source's own first, until the limit is reached.
    public static func fit(_ items: [ContextItem], limit: Int, keeping named: Set<String> = []) -> [ContextItem] {
        var chosen = Set<Int>()
        for (index, item) in items.enumerated() where mustKeep(item, named: named) { chosen.insert(index) }
        var queues: [ConnectorID: [Int]] = [:]
        var order: [ConnectorID] = []
        for (index, item) in items.enumerated() where !chosen.contains(index) {
            if queues[item.source] == nil { order.append(item.source) }
            queues[item.source, default: []].append(index)
        }
        var room = limit - chosen.count
        while room > 0, !order.isEmpty {
            for source in order where room > 0 {
                guard var queue = queues[source], !queue.isEmpty else { continue }
                chosen.insert(queue.removeFirst())
                queues[source] = queue
                room -= 1
            }
            order.removeAll { queues[$0]?.isEmpty ?? true }
        }
        return items.enumerated().filter { chosen.contains($0.offset) }.map { trimmed($0.element) }
    }

    static func mustKeep(_ item: ContextItem, named: Set<String>) -> Bool {
        UnreadableSource.isNote(item) || named.contains(item.id) || holdsAllergy(item)
    }

    static func holdsAllergy(_ item: ContextItem) -> Bool {
        item.source == .profiles && item.title.contains(FamilyProfile.Field.allergies.name + ":")
    }

    /// Long notes and titles cut short. A profile with an allergy keeps its whole title.
    static func trimmed(_ item: ContextItem) -> ContextItem {
        var item = item
        // `PastSearch` has cut what was said before already, to fit a small window.
        if let detail = item.detail, item.source != .conversations { item.detail = cut(detail, to: detailLimit) }
        if !holdsAllergy(item) { item.title = cut(item.title, to: titleLimit) }
        return item
    }

    static func cut(_ text: String, to limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}
