import Foundation

/// What is said about spending, on screen and aloud. Short and calm, in the dollars the provider bills in. A
/// child is never told of money.
public enum CostWords {
    /// "$3.20", "$100", or "under 1 cent". In whole cents, rounded to the nearest.
    public static func dollars(_ amount: Int) -> String {
        if amount <= 0 { return "$0" }
        if amount < 10_000 { return "under 1 cent" }
        let cents = (amount + 5_000) / 10_000
        return cents % 100 == 0 ? "$\(grouped(cents / 100))" : "$\(grouped(cents / 100)).\(cents % 100 < 10 ? "0" : "")\(cents % 100)"
    }

    /// "$0.40 to $1.20", or one figure when they round to the same.
    public static func dollars(from least: Int, to most: Int) -> String {
        let low = dollars(least), high = dollars(most)
        return low == high ? "about \(high)" : "\(low) to \(high)"
    }

    /// A price for a million tokens, which may be less than a cent: "$0.125".
    public static func price(_ dollars: Double) -> String {
        let whole = Int((dollars * 1_000).rounded())
        if whole % 10 == 0 { return Self.dollars(whole * 1_000) }
        let after = String(whole % 1_000)
        return "$\(whole / 1_000)." + String(repeating: "0", count: 3 - after.count) + after
    }

    private static func grouped(_ number: Int) -> String {
        var digits = String(number), out = ""
        while digits.count > 3 {
            out = "," + digits.suffix(3) + out
            digits.removeLast(3)
        }
        return digits + out
    }

    /// The sum of something, saying what isn't in it.
    public static func sum(_ sum: CostSum) -> String {
        if sum.uses > 0, sum.unpriced == sum.uses { return "Cost not known" }
        return (sum.estimates > 0 ? "About " : "") + dollars(sum.cost) + (sum.unpriced > 0 ? ", and \(sum.unpriced) not known" : "")
    }

    // MARK: The forecast

    public static func forecast(_ forecast: CostForecast, amount: Int) -> String {
        switch forecast {
        case .notYet: "Not enough days yet to say how long the month's \(dollars(amount)) will last."
        case .runsOut(let day): "At this rate, the month's \(dollars(amount)) runs out on \(day.words)."
        case .lasts: "At this rate, you'd still finish the month under \(dollars(amount))."
        }
    }

    // MARK: At a limit

    /// The question, as the first thing on the card.
    public static func title(_ stop: CostStop, asker: CostAsker = .owner) -> String {
        if asker == .child {
            if case .conversation = stop { return "This has been a long chat. Shall we start a new one?" }
            return "That's all the AI questions for now."
        }
        return switch stop {
        case .month(let amount, _): "The month's \(dollars(amount)) is used."
        case .familyMonth(let amount, _, _, _): "The family key's \(dollars(amount)) for the month is used."
        case .today(let share, _, _): "You've used today's \(dollars(share)). Carry on?"
        case .conversation(let used): "This conversation has used \(dollars(used))."
        case .costly(let least, let most): "This will probably cost \(dollars(from: least, to: most)). Go ahead?"
        case .noPrice(let model): "Inglenook doesn't know what \(model) costs."
        }
    }

    /// What it means.
    public static func detail(_ stop: CostStop, asker: CostAsker = .owner) -> String {
        if asker == .child {
            if case .conversation = stop { return "Your question is safe. A new chat works better than a very long one." }
            return "Your question is safe. Ask a grown-up, or try again tomorrow."
        }
        return switch stop {
        case .month(_, let next): "It starts again on \(next.words)."
        case .familyMonth(_, let next, let isMine, let hasOwn): "It starts again on \(next.words)." + (hasOwn ? " Your own key can answer until then, and what it costs is yours."
            : isMine ? "" : " A key of your own can answer until then. Add one in Settings, Brain.")
        case .today(_, let amount, let coming): forecast(coming, amount: amount)
        case .conversation: "A new one costs less, because the whole conversation is sent each time."
        case .costly: "That is more than you usually let one thing cost. It is a guess, from how much there is to read and look up."
        case .noPrice: "Without a price it can't be counted towards your limit. The provider's page has it."
        }
    }

    /// One short sentence, for a spoken conversation.
    public static func spoken(_ stop: CostStop, asker: CostAsker = .owner) -> String {
        if asker == .child { return title(stop, asker: asker) + (stop.isConversation ? "" : " Ask a grown-up, or try again tomorrow.") }
        return switch stop {
        case .month(let amount, _): "You've used the month's \(dollars(amount)). Shall I ask just this one?"
        case .familyMonth(let amount, _, let isMine, let hasOwn): "The family key's \(dollars(amount)) for the month is used." + (hasOwn ? " Say use my own key, or not now."
            : isMine ? " Shall I ask just this one?" : "")
        case .today(let share, _, _): "You've used today's \(dollars(share)). Shall I carry on?"
        case .conversation(let used): "This conversation has used \(dollars(used)). Shall I carry on, or start a new one?"
        case .costly(let least, let most): "This will probably cost \(dollars(from: least, to: most)). Shall I go ahead?"
        case .noPrice: "I don't know what this AI costs, so I can't count it. Shall I carry on?"
        }
    }

    public static func label(_ choice: CostChoice, for stop: CostStop) -> String {
        switch choice {
        case .once: stop.isCostly ? "Go ahead" : "Ask this one"
        case .forToday: "Carry on for today"
        case .raise: "Raise it"
        case .givePrice: "Type its price"
        case .newConversation: "Start a new one"
        case .thisConversation: "Carry on"
        case .onDevice: "Use the AI on this device instead"
        case .askOwner: "Ask whose key it is"
        case .ownKey: "Use my own key"
        case .notNow: "Not now"
        }
    }

    /// Once whatever stopped it has gone, such as after the month's amount was raised.
    public static let sorted = "That's sorted. Nothing has gone yet."
    /// After Not now.
    public static let notSent = "Nothing was sent."

    /// Said where something that runs by itself would have, inside Inglenook and with no amount.
    public static func waiting(_ stop: CostStop, asker: CostAsker = .owner) -> String {
        if asker == .child { return "Waiting. A grown-up can run it." }
        return switch stop {
        case .month(_, let next): "Waiting: the month's amount for AI is used. It starts again on \(next.words)."
        case .familyMonth(_, let next, _, _): "Waiting: the family key's amount for the month is used. It starts again on \(next.words)."
        case .today: "Waiting: today's share for AI is used, or this would go past it. It tries again tomorrow."
        case .costly: "Waiting: this would probably cost more than you let one question. Run it yourself, or change the limit in Settings, Brain, Spending."
        case .noPrice(let model): "Waiting: Inglenook doesn't know what \(model) costs. Type its price in Settings, Brain, Spending."
        case .conversation: "Waiting for you."
        }
    }

    /// The quiet line once most of today's share is used.
    public static func mostUsed(_ standing: CostStanding) -> String? {
        guard let share = standing.share, share > 0 else { return nil }
        return "You've used \(dollars(standing.spentToday.cost)) of today's \(dollars(share))."
    }

    // MARK: One answer

    /// On "What was sent": what one answer cost, and what that is worked out from.
    public static func answer(_ cost: CostSum) -> String? {
        guard cost.uses > 0 else { return nil }
        if cost.unpriced == cost.uses { return "What this cost isn't known: Inglenook has no price for that model. Type it in Settings, Brain, Spending." }
        let amount = dollars(cost.cost)
        let part = cost.unpriced > 0 ? " Part of it has no known price and isn't in that." : ""
        return (cost.estimates > 0 ? "This cost about \(amount). Part of that is Inglenook's guess." : "This cost \(amount), from what the answer said it used.") + part
    }

    // MARK: What the figures are

    /// Under the figures, always: whose sum it is and which page is the bill.
    public static func whoseSum(_ kind: BrainKind) -> String {
        let company = PriceCheck.provider(kind) ?? kind.name
        let free = kind == .gemini ? " Google gives some searches free each month. Every one is counted here, so this may be a little high." : ""
        return "This is Inglenook's own sum, from what this key's answers said they used and \(company)'s prices on \(ModelPrices.checked), before tax. "
            + "\(company)'s own page is the bill. Anything else that uses the key isn't in it." + free
    }

    /// Which devices are in the figures.
    public static func devices(_ counted: [CostBook.Counted]) -> [String] {
        func name(_ one: CostBook.Counted) -> String { one.name.isEmpty ? (one.isThisOne ? "This device" : "Another device") : one.name }
        let inIt = counted.filter(\.isCounted).map { one in one.isThisOne && !one.name.isEmpty ? "\(one.name) (this one)" : name(one) }
        var lines = [inIt.count < 2 ? "Counted on this device only." : "Counted: \(inIt.joined(separator: ", "))."]
        for other in counted where !other.isCounted { lines.append("\(name(other)) uses another key, so it isn't counted.") }
        return lines
    }

    // MARK: A cheaper model

    /// One line when another model of the same provider would clearly cost less for something. It is only said:
    /// nothing is switched. Nil unless the feature has cost at least $1 this month and the other is under half the price.
    /// - Parameter offered: the models the provider listed for this key.
    public static func cheaper(_ kind: BrainKind, book: CostBook, offered: [String], now: Date, calendar: Calendar) -> String? {
        let standing = book.standing(kind, now: now, calendar: calendar)
        let known = Set(offered.map { ModelPrices.withoutDate(ModelPrices.plainName($0)) })
        for part in book.byFeature(kind, from: standing.month.first, before: standing.month.next) where part.sum.cost >= 1_000_000 && part.of.brainFeature != nil {
            // The model it was mostly spent on, and one that costs under half as much to read and to write.
            guard let model = book.mainModel(kind, for: part.of, from: standing.month.first, before: standing.month.next),
                  let main = book.price(model, kind: kind, on: standing.today) else { continue }
            let better = ModelPrices.all(kind, on: standing.today).filter {
                known.contains($0.model) && $0.rates.input * 2 < main.rates.input && $0.rates.output * 2 < main.rates.output
            }
            // The best of those, which costs the most of them.
            guard let other = better.last else { continue }
            return "\(part.of.name): \(dollars(part.sum.cost)) this month with \(BrainRouting.readable(model)). \(BrainRouting.readable(other.model)) costs less than half as much, and may do. You can choose it in Settings, Brain, For each feature."
        }
        return nil
    }
}

extension CostStop {
    var isConversation: Bool { if case .conversation = self { true } else { false } }
    var isCostly: Bool { if case .costly = self { true } else { false } }
}

extension CostBook {
    /// The model most of a feature's cost went on.
    func mainModel(_ kind: BrainKind, for what: CostFeature, from first: CostDay, before next: CostDay) -> String? {
        var costs: [String: Int] = [:]
        each(kind, from: first, before: next) { _, model, feature, sum in
            if feature == what, !model.isEmpty { costs[model, default: 0] += sum.cost }
        }
        return costs.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }
}
