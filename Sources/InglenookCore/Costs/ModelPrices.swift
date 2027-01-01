import Foundation

// What each provider charges, as plain data (Michael, 30 Dec 2026: limits by cost, not by count). In US
// dollars for a million tokens, as each provider bills it, before any tax. A model that isn't here has no
// known price: Inglenook says so and asks for one, and never treats it as free.
//
// Checked on 30 December 2026 on each provider's own pages:
// - Claude: https://platform.claude.com/docs/en/about-claude/pricing
// - ChatGPT: https://developers.openai.com/api/docs/pricing, and for the older models each one's own page
//   under https://developers.openai.com/api/docs/models/
// - Gemini: https://ai.google.dev/gemini-api/docs/pricing
// To change a price, change it here with `checked`. A price a provider changes on a day gets a second entry
// with `from`.

/// What a million tokens of each kind cost, in dollars.
public struct TokenRates: Sendable, Hashable {
    /// Read afresh.
    public var input: Double
    /// Read again from the provider's cache.
    public var cached: Double
    /// Written to that cache, for a few minutes and for longer.
    public var cacheWrite: Double
    public var longCacheWrite: Double
    /// Written, thinking included: each provider charges the two alike.
    public var output: Double

    init(_ input: Double, cached: Double, write: Double? = nil, longWrite: Double? = nil, output: Double) {
        self.input = input
        self.cached = cached
        cacheWrite = write ?? input
        longCacheWrite = longWrite ?? write ?? input
        self.output = output
    }
}

public struct ModelPrice: Sendable, Hashable {
    /// How the provider charges for searching the web.
    public enum Searching: Sendable, Hashable {
        /// Dollars for each search it ran.
        case each(Double)
        /// Dollars for an answer that searched at all, however many times.
        case anAnswer(Double)
    }

    public var kind: BrainKind
    public var model: String
    /// The first day of this price, as "2027-01-01". Nil for one with no start.
    public var from: String?
    public var rates: TokenRates
    /// Above this many tokens read, the whole request goes by `longRates`.
    public var longOver: Int?
    public var longRates: TokenRates?
    public var searching: Searching
    /// The name moves from model to model, so before an answer says which it was, this is a guess.
    public var isMoving = false
    /// The person typed it in.
    public var isTyped = false

    /// What an answer cost, in millionths of a dollar, rounded up.
    public func cost(of usage: AnswerUsage) -> Int {
        let isLong = longOver.map { usage.tokensIn > $0 } ?? false
        let rates = isLong ? longRates ?? self.rates : self.rates
        // Dollars for a million tokens are millionths of a dollar for one.
        var sum = Double(usage.input) * rates.input + Double(usage.cached) * rates.cached
            + Double(usage.cacheWrite) * rates.cacheWrite + Double(usage.longCacheWrite) * rates.longCacheWrite
            + Double(usage.output) * rates.output
        switch searching {
        case .each(let dollars): sum += Double(usage.searches) * dollars * 1_000_000
        case .anAnswer(let dollars): sum += usage.searches > 0 ? dollars * 1_000_000 : 0
        }
        // A hair under a whole number is that number, not the next one.
        return Int((sum - 0.000_001).rounded(.up))
    }
}

public enum ModelPrices {
    /// The day every price below was last checked.
    public static let checked = "30 December 2026"

    /// The page a provider's prices were read from.
    public static func page(_ kind: BrainKind) -> String? {
        switch kind {
        case .claude: "https://platform.claude.com/docs/en/about-claude/pricing"
        case .openAI: "https://developers.openai.com/api/docs/pricing"
        case .gemini: "https://ai.google.dev/gemini-api/docs/pricing"
        case .onDevice, .privateCloud, .ollama: nil
        }
    }

    /// Where the provider shows what a key has really spent. No provider lets an ordinary key read this:
    /// Anthropic and OpenAI ask for an admin key, which Inglenook never asks for, and Google has it in its console.
    public static func bill(_ kind: BrainKind) -> String? {
        switch kind {
        case .claude: "https://platform.claude.com/cost"
        case .openAI: "https://platform.openai.com/analytics/usage"
        case .gemini: "https://aistudio.google.com/spend"
        case .onDevice, .privateCloud, .ollama: nil
        }
    }

    /// The price of a model on a day, or nil when it isn't known. A date at the end of a name, as in
    /// "claude-sonnet-4-5-20250929", is the same model.
    public static func price(_ model: String, kind: BrainKind, on day: CostDay) -> ModelPrice? {
        let name = plainName(model)
        let today = day.key
        func newest(_ name: String) -> ModelPrice? {
            table.filter { $0.kind == kind && $0.model == name && ($0.from ?? "") <= today }.max { ($0.from ?? "") < ($1.from ?? "") }
        }
        return newest(name) ?? newest(withoutDate(name))
    }

    /// The models of one provider with a price on a day, cheapest first.
    public static func all(_ kind: BrainKind, on day: CostDay) -> [ModelPrice] {
        Set(table.filter { $0.kind == kind && !$0.isMoving }.map(\.model)).compactMap { price($0, kind: kind, on: day) }
            .sorted { ($0.rates.output, $0.model) < ($1.rates.output, $1.model) }
    }

    static func plainName(_ model: String) -> String {
        let name = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name.hasPrefix("models/") ? String(name.dropFirst("models/".count)) : name
    }

    static func withoutDate(_ name: String) -> String {
        guard let date = name.range(of: #"-(\d{8}|\d{4}-\d{2}-\d{2})$"#, options: .regularExpression) else { return name }
        return String(name[..<date.lowerBound])
    }

    // MARK: The prices

    static let table: [ModelPrice] = claude + openAI + gemini

    /// $10 for 1,000 searches.
    private static let claude: [ModelPrice] = {
        func row(_ model: String, _ input: Double, _ write: Double, _ longWrite: Double, _ cached: Double, _ output: Double) -> ModelPrice {
            ModelPrice(kind: .claude, model: model, rates: TokenRates(input, cached: cached, write: write, longWrite: longWrite, output: output),
                       searching: .each(0.01))
        }
        var haiku = row("claude-haiku-5-5", 0.10, 0.125, 0.20, 0.01, 0.50)
        haiku.longOver = 100_000
        haiku.longRates = TokenRates(0.50, cached: 0.05, write: 0.625, longWrite: 1, output: 2.50)
        return [
            row("claude-fable-5-2", 8, 10, 16, 0.20, 40),
            row("claude-mythos-5-2", 8, 10, 16, 0.20, 40),
            row("claude-opus-5-6", 4, 5, 8, 0.20, 20),
            row("claude-sonnet-5-6", 2, 2.50, 4, 0.10, 10),
            haiku,
            row("claude-fable-5-1", 10, 12.50, 20, 0.25, 50),
            row("claude-mythos-5-1", 10, 12.50, 20, 0.25, 50),
            row("claude-fable-5", 10, 12.50, 20, 1, 50),
            row("claude-mythos-5", 10, 12.50, 20, 1, 50),
            row("claude-opus-5-5", 4, 5, 8, 0.20, 20),
            row("claude-opus-5", 5, 6.25, 10, 0.50, 25),
            row("claude-opus-4-8", 5, 6.25, 10, 0.50, 25),
            row("claude-opus-4-7", 5, 6.25, 10, 0.50, 25),
            row("claude-opus-4-6", 5, 6.25, 10, 0.50, 25),
            row("claude-opus-4-5", 5, 6.25, 10, 0.50, 25),
            row("claude-opus-4-1", 15, 18.75, 30, 1.50, 75),
            row("claude-opus-4", 15, 18.75, 30, 1.50, 75),
            row("claude-sonnet-5-5", 2, 2.50, 4, 0.10, 10),
            row("claude-sonnet-5", 2, 2.50, 4, 0.20, 10),
            row("claude-sonnet-4-6", 3, 3.75, 6, 0.30, 15),
            row("claude-sonnet-4-5", 3, 3.75, 6, 0.30, 15),
            row("claude-sonnet-4", 3, 3.75, 6, 0.30, 15),
            row("claude-haiku-4-5", 1, 1.25, 2, 0.10, 5)
        ]
    }()

    /// $10 for 1,000 searches. Over 272,000 tokens read, most charge twice for what is read and half as much
    /// again for what is written.
    private static let openAI: [ModelPrice] = {
        func row(_ model: String, _ input: Double, cached: Double, write: Double? = nil, _ output: Double, long: Bool = true) -> ModelPrice {
            var price = ModelPrice(kind: .openAI, model: model, rates: TokenRates(input, cached: cached, write: write, output: output),
                                   searching: .each(0.01))
            if long {
                price.longOver = 272_000
                price.longRates = TokenRates(input * 2, cached: cached * 2, write: write.map { $0 * 2 }, output: output * 1.5)
            }
            return price
        }
        return [
            row("gpt-6.3-astra", 8, cached: 0.40, write: 10, 40),
            row("gpt-6.2-astra", 8, cached: 0.40, write: 10, 40),
            row("gpt-6-astra", 10, cached: 1, write: 12.50, 50),
            row("gpt-6.2-sol", 2, cached: 0.10, write: 2.50, 10),
            row("gpt-6.1-sol", 2, cached: 0.10, write: 2.50, 10),
            row("gpt-6-sol", 2, cached: 0.20, write: 2.50, 10),
            row("gpt-6.1-terra", 1, cached: 0.05, write: 1.25, 5),
            row("gpt-6-luna", 0.10, cached: 0.01, write: 0.125, 0.50),
            row("chat-latest", 5, cached: 0.50, 30, long: false),
            row("gpt-5.6-sol", 5, cached: 0.50, write: 6.25, 30),
            row("gpt-5.6-terra", 2, cached: 0.20, write: 2.50, 12),
            row("gpt-5.6-luna", 0.20, cached: 0.02, write: 0.25, 1.20),
            row("gpt-5.5", 5, cached: 0.50, 30),
            row("gpt-5.4", 2.50, cached: 0.25, 15),
            row("gpt-5.4-mini", 0.75, cached: 0.075, 4.50, long: false),
            row("gpt-5.2", 1.75, cached: 0.175, 14, long: false),
            row("gpt-5.1", 1.25, cached: 0.125, 10, long: false),
            row("gpt-4.1", 2, cached: 0.50, 8, long: false),
            row("gpt-4.1-mini", 0.40, cached: 0.10, 1.60, long: false),
            row("gpt-4o", 2.50, cached: 1.25, 10, long: false),
            row("gpt-4o-mini", 0.15, cached: 0.075, 0.60, long: false)
        ]
    }()

    /// $14 for 1,000 searches, or $35 for 1,000 answers that searched on the 2.5 models. Google gives some
    /// free each month, across everything the key's project does, so every one is counted and never taken as free.
    private static let gemini: [ModelPrice] = {
        func row(_ model: String, _ input: Double, cached: Double, _ output: Double, from: String? = nil,
                 searching: ModelPrice.Searching = .each(0.014), moving: Bool = false) -> ModelPrice {
            ModelPrice(kind: .gemini, model: model, from: from, rates: TokenRates(input, cached: cached, output: output), searching: searching,
                       isMoving: moving)
        }
        func long(_ price: ModelPrice, _ input: Double, cached: Double, _ output: Double) -> ModelPrice {
            var price = price
            price.longOver = 200_000
            price.longRates = TokenRates(input, cached: cached, output: output)
            return price
        }
        return [
            row("gemini-4-argon", 4, cached: 0.20, 20),
            row("gemini-4-carbon", 4, cached: 0.20, 20),
            row("gemini-4-neon", 3, cached: 0.15, 15),
            row("gemini-4-hydrogen", 1.50, cached: 0.075, 7.50),
            row("gemini-helium", 1.50, cached: 0.075, 7.50),
            // Half price until the end of 2026.
            row("gemini-3.8-flash", 0.75, cached: 0.075, 3.75),
            row("gemini-3.8-flash", 1.50, cached: 0.15, 7.50, from: "2027-01-01"),
            row("gemini-3.6-flash", 0.75, cached: 0.075, 3.75),
            row("gemini-3.6-flash", 1.50, cached: 0.15, 7.50, from: "2027-01-01"),
            row("gemini-3.5-flash-lite", 0.30, cached: 0.03, 2.50),
            long(row("gemini-3.1-pro-preview", 2, cached: 0.20, 12), 4, cached: 0.40, 18),
            // Paints (`StoryPainting`). Words and thinking cost less than a picture does, and all of it is counted as picture.
            row("gemini-nano-banana-2.1", 1.50, cached: 1.50, 30),
            row("gemini-3.1-flash-lite", 0.25, cached: 0.025, 1.50),
            row("gemini-3-flash-preview", 0.50, cached: 0.05, 3),
            long(row("gemini-2.5-pro", 1.25, cached: 0.125, 10, searching: .anAnswer(0.035)), 2.50, cached: 0.25, 15),
            row("gemini-2.5-flash", 0.30, cached: 0.03, 2.50, searching: .anAnswer(0.035)),
            row("gemini-2.5-flash-lite", 0.10, cached: 0.01, 0.40, searching: .anAnswer(0.035)),
            // Google moves these on to its newest, and its pages give no price for them. Each is taken as the newest
            // of its line until an answer says which model wrote it.
            row("gemini-flash-latest", 0.75, cached: 0.075, 3.75, moving: true),
            row("gemini-flash-latest", 1.50, cached: 0.15, 7.50, from: "2027-01-01", moving: true),
            row("gemini-flash-lite-latest", 0.30, cached: 0.03, 2.50, moving: true),
            long(row("gemini-pro-latest", 2, cached: 0.20, 12, moving: true), 4, cached: 0.40, 18)
        ]
    }()
}
