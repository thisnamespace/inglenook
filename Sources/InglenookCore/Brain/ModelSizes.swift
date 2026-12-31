import Foundation

// "Choose the model for me" (Michael, 30 Dec 2026). Which of one company's models is small, middle and large, what the
// person put in their place, and the few counts it keeps. Off until someone switches it on, for each company by itself.
// It only ever changes the model's name in a request: the company, the host, what it may see, what the shield takes out
// and what was agreed to are the brain's own, and never the model's.

/// The three models each company offers, small to large. Their prices are in `ModelPrices`, and a test holds the two together.
///
/// Checked on 30 December 2026. Claude's are Anthropic's current names. ChatGPT's are from
/// https://developers.openai.com/api/docs/models and Gemini's from https://ai.google.dev/gemini-api/docs/models, each in a
/// copy some weeks old, so Check key is what says whether a key can use one (`Vault.sizedModel`).
public enum ModelSizes {
    public static func standard(_ size: ModelSize, _ kind: BrainKind) -> String? {
        table[kind]?[size]
    }

    /// Which of the company's three a model is, or nil when it is none of them.
    public static func size(of model: String, _ kind: BrainKind) -> ModelSize? {
        ModelSize.allCases.first { standard($0, kind) == model }
    }

    static let table: [BrainKind: [ModelSize: String]] = [
        .claude: [.small: "claude-haiku-5-5", .middle: "claude-sonnet-5-6", .large: "claude-opus-5-6"],
        .openAI: [.small: "gpt-6-luna", .middle: "gpt-6.2-sol", .large: "gpt-6.3-astra"],
        .gemini: [.small: "gemini-3.5-flash-lite", .middle: "gemini-3.8-flash", .large: "gemini-4-argon"]
    ]
}

/// How often a size was used for one kind of job, and how often a stronger one was asked for after it. Never the question.
public struct SizeCount: Codable, Sendable, Equatable {
    public var asked: Int
    public var better: Int

    public init(asked: Int = 0, better: Int = 0) {
        self.asked = max(asked, 0)
        self.better = max(better, 0)
    }
}

/// What choosing has come to on one day, in millionths of a dollar. An estimate: see `ModelSizing.noteCost`.
public struct SizeSaving: Codable, Sendable, Equatable {
    /// Less than the person's own model would have cost, or below nothing when it came to more.
    public var amount: Int
    /// How many answers it is worked out from.
    public var answers: Int

    public init(amount: Int = 0, answers: Int = 0) {
        self.amount = amount
        self.answers = answers
    }

    static func + (left: SizeSaving, right: SizeSaving) -> SizeSaving {
        SizeSaving(amount: left.amount + right.amount, answers: left.answers + right.answers)
    }
}

public struct ModelSizing: Codable, Sendable, Equatable {
    /// How many days of savings are kept.
    static let savingDays = 62
    /// A kind of job is offered a bigger start after this many times of asking for better, once that is a third of them.
    static let enoughBetter = 3

    /// The companies it chooses for, by `BrainKind`.
    public private(set) var on: Set<String>
    /// The person's own model for a size, by "claude/small".
    public private(set) var own: [String: String]
    /// Models a provider said it doesn't offer this key, by "claude/claude-opus-5-6", so they aren't asked for again.
    public private(set) var missing: Set<String>
    /// By "planning/small".
    public private(set) var counts: [String: SizeCount]
    /// The kinds of job the person said should start one size up, and those they said should stay.
    public private(set) var bigger: Set<String>
    public private(set) var left: Set<String>
    /// By brain, then by day.
    private(set) var savings: [String: [String: SizeSaving]]

    public static let off = ModelSizing()

    init() {
        on = []
        own = [:]
        missing = []
        counts = [:]
        bigger = []
        left = []
        savings = [:]
    }

    enum CodingKeys: String, CodingKey { case on, own, missing, counts, bigger, left, savings }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = (try? c.decodeIfPresent(Set<String>.self, forKey: .on)) ?? []
        own = (try? c.decodeIfPresent([String: String].self, forKey: .own)) ?? [:]
        missing = (try? c.decodeIfPresent(Set<String>.self, forKey: .missing)) ?? []
        counts = (try? c.decodeIfPresent([String: SizeCount].self, forKey: .counts)) ?? [:]
        bigger = (try? c.decodeIfPresent(Set<String>.self, forKey: .bigger)) ?? []
        left = (try? c.decodeIfPresent(Set<String>.self, forKey: .left)) ?? []
        savings = (try? c.decodeIfPresent([String: [String: SizeSaving]].self, forKey: .savings)) ?? [:]
    }

    // MARK: On and off

    public func isOn(_ kind: BrainKind) -> Bool { kind.usesYourKey && on.contains(kind.rawValue) }

    public mutating func set(_ isOn: Bool, for kind: BrainKind) {
        guard kind.usesYourKey else { return }
        if isOn { on.insert(kind.rawValue) } else { on.remove(kind.rawValue) }
    }

    // MARK: Which model is which size

    /// The person's own model for a size, or the standard one.
    public func model(_ size: ModelSize, _ kind: BrainKind) -> String? {
        own[Self.key(kind, size.rawValue)] ?? ModelSizes.standard(size, kind)
    }

    /// Puts another model in place of a size, or the standard one back with nil.
    public mutating func setModel(_ model: String?, for size: ModelSize, _ kind: BrainKind) {
        guard kind.usesYourKey else { return }
        let name = model?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        own[Self.key(kind, size.rawValue)] = name.isEmpty || name == ModelSizes.standard(size, kind) ? nil : name
    }

    public func isMissing(_ model: String, _ kind: BrainKind) -> Bool { missing.contains(Self.key(kind, model)) }
    public mutating func noteMissing(_ model: String, _ kind: BrainKind) { missing.insert(Self.key(kind, model)) }
    /// After Check key, which says again what the key can use.
    public mutating func forgetMissing(_ kind: BrainKind) { missing = missing.filter { !$0.hasPrefix(kind.rawValue + "/") } }

    // MARK: What is counted

    /// An answer was given at this size.
    public mutating func noteAsked(_ job: JobKind, _ size: ModelSize) { counts[Self.key(job, size), default: SizeCount()].asked += 1 }

    /// A stronger one was asked for after it.
    public mutating func noteBetter(_ job: JobKind, _ size: ModelSize) { counts[Self.key(job, size), default: SizeCount()].better += 1 }

    /// Every count for one kind of job.
    public func count(_ job: JobKind) -> SizeCount {
        ModelSize.allCases.compactMap { counts[Self.key(job, $0)] }.reduce(SizeCount()) { SizeCount(asked: $0.asked + $1.asked, better: $0.better + $1.better) }
    }

    /// The kinds of job something is kept about, in their own order.
    public var counted: [JobKind] { JobKind.allCases.filter { count($0) != SizeCount() } }

    // MARK: Starting bigger, which the person decides

    public var biggerJobs: Set<JobKind> { Set(bigger.compactMap(JobKind.init(rawValue:))) }

    /// A kind of job that has often needed a second go, to offer a bigger start for. Never done by itself.
    public func offer(learning: LearningMode) -> JobKind? {
        guard learning != .off else { return nil }
        return JobKind.allCases.first { worthOffering($0) }
    }

    /// The same for one kind, for the row under an answer.
    public func offers(_ job: JobKind, learning: LearningMode) -> Bool { learning != .off && worthOffering(job) }

    private func worthOffering(_ job: JobKind) -> Bool {
        guard !bigger.contains(job.rawValue), !left.contains(job.rawValue) else { return false }
        let all = count(job)
        return all.better >= Self.enoughBetter && all.better * 3 >= all.asked
    }

    /// Yes or no to that offer, or a change of mind later.
    public mutating func start(_ job: JobKind, bigger isBigger: Bool) {
        bigger.remove(job.rawValue)
        left.remove(job.rawValue)
        if isBigger { bigger.insert(job.rawValue) } else { left.insert(job.rawValue) }
    }

    // MARK: What it saved

    /// - Parameter instead: what the person's own model would have cost for the same words read and written. Nil for a second
    ///   go with a stronger one, and for a small one's try that came to nothing, which count against the saving in full.
    /// - Parameter spent: what the turn really cost, a small model that handed it up included.
    public mutating func noteCost(_ kind: BrainKind, instead: Int?, spent: Int, on day: CostDay) {
        guard kind.usesYourKey else { return }
        let had = savings[kind.rawValue]?[day.key] ?? SizeSaving()
        savings[kind.rawValue, default: [:]][day.key] = had + SizeSaving(amount: (instead ?? 0) - spent, answers: instead == nil ? 0 : 1)
        let oldest = day.adding(-(Self.savingDays - 1)).key
        savings = savings.mapValues { days in days.filter { $0.key >= oldest } }
    }

    /// From one day to the day before another.
    public func saved(_ kind: BrainKind, from first: CostDay, before next: CostDay) -> SizeSaving {
        (savings[kind.rawValue] ?? [:]).filter { $0.key >= first.key && $0.key < next.key }.values.reduce(SizeSaving(), +)
    }

    // MARK: Clearing, and other devices

    /// Something is kept beyond the choices made in Settings, AI.
    public var hasCounted: Bool { !counts.isEmpty || !savings.isEmpty || !bigger.isEmpty || !left.isEmpty }

    /// Clear, in What Inglenook knows: every count, what they led to, and the savings. The switch and the models stay.
    public mutating func clear() {
        counts = [:]
        savings = [:]
        bigger = []
        left = []
    }

    /// What an encrypted copy carries: the choices, and nothing counted here.
    var forAnotherDevice: ModelSizing {
        var copy = self
        copy.clear()
        copy.missing = []
        return copy
    }

    /// After a copy is put back: the choices made here where there are any, and always this device's own counts.
    func restoring(_ copy: ModelSizing) -> ModelSizing {
        var next = self
        if on.isEmpty { next.on = copy.on }
        next.own.merge(copy.own) { mine, _ in mine }
        return next
    }

    private static func key(_ kind: BrainKind, _ name: String) -> String { "\(kind.rawValue)/\(name)" }
    private static func key(_ job: JobKind, _ size: ModelSize) -> String { "\(job.rawValue)/\(size.rawValue)" }
}

/// One question's brain, with the model chosen for it.
public struct SizedBrain: Sendable, Equatable {
    /// The same brain as the person's own, but for the model's name.
    public var settings: BrainSettings
    /// The one they chose, which answers when a size isn't to be had.
    public var own: BrainSettings
    public var size: ModelSize
    public var job: JobKind
    /// The person asked for this one themselves, with Try a stronger model.
    public var isPicked: Bool

    public init(settings: BrainSettings, own: BrainSettings, size: ModelSize, job: JobKind, isPicked: Bool = false) {
        self.settings = settings
        self.own = own
        self.size = size
        self.job = job
        self.isPicked = isPicked
    }
}

extension Vault {
    /// Whether a model is chosen for this feature: its brain has it on, and the feature has no model of its own. The
    /// conversation's own choice of Claude, ChatGPT or Gemini counts, since that is where it is switched on.
    public func isSized(_ feature: BrainFeature) -> Bool {
        sizing.isOn(brain(for: feature).kind) && (feature == .ask || brainChoice(for: feature) == nil)
    }

    /// The model for a size, when this key can use it. Nil sends the question to the person's own model.
    public func sizedModel(_ size: ModelSize, _ kind: BrainKind) -> String? {
        guard let model = sizing.model(size, kind), mayHave(model, kind) else { return nil }
        return model
    }

    /// False once the provider has said this key can't have a model: it turned the name down, or left it off its list.
    func mayHave(_ model: String, _ kind: BrainKind) -> Bool {
        // What is on the user's own computer is for them to say.
        guard kind.usesYourKey else { return true }
        guard !sizing.isMissing(model, kind) else { return false }
        let listed = offeredModels(for: kind)
        // Nothing listed yet, or a list that was cut short, says nothing about one that isn't on it.
        guard !listed.isEmpty, listed.count < Self.mostOffered else { return true }
        let plain = ModelPrices.plainName(model)
        return listed.contains { [ModelPrices.plainName($0), ModelPrices.withoutDate(ModelPrices.plainName($0))].contains(plain) }
    }

    /// The person's own brain with the model of one size in it: the same company, address and access.
    public func sized(_ size: ModelSize, _ job: JobKind, of own: BrainSettings) -> SizedBrain {
        var settings = own
        if let model = sizedModel(size, own.kind) { settings.model = model }
        return SizedBrain(settings: settings, own: own, size: size, job: job)
    }

    /// Which size a model the person tapped is, or nil when it isn't one of the three or nothing is chosen for this feature.
    public func sized(tapped settings: BrainSettings, _ job: JobKind, for feature: BrainFeature) -> SizedBrain? {
        let own = brain(for: feature)
        guard isSized(feature), settings.kind == own.kind,
              let size = ModelSize.allCases.last(where: { sizedModel($0, own.kind) == settings.model }) else { return nil }
        return SizedBrain(settings: settings, own: own, size: size, job: job, isPicked: true)
    }

    /// The next size up from an answer, when there is one and it is a different model.
    public func stronger(than one: SizedBrain) -> SizedBrain? {
        guard sizing.isOn(one.own.kind) else { return nil }
        var size = one.size
        while let next = size.next {
            if let model = sizedModel(next, one.own.kind), model != one.settings.model {
                var settings = one.own
                settings.model = model
                return SizedBrain(settings: settings, own: one.own, size: next, job: one.job, isPicked: one.isPicked)
            }
            size = next
        }
        return nil
    }
}

/// The largest model is only chosen without being asked for while it has had less than its part of the day.
public enum SizeLimit {
    /// In hundredths of today's share.
    public static let largestPart = 40
    /// What stands in for a share where no limit is set for the month: $1 a day.
    static let shareWithNoLimit = 1_000_000

    /// The size to send, once cost has had its say. `CostGate` still looks at whatever is chosen, and decides first: this
    /// only ever makes a choice smaller, and never one the person asked for by name or by saying "think hard".
    /// - Parameter model: the model for each size, or nil where the key can't use it.
    public static func allowed(_ guess: SizeGuess, _ wanted: ModelSize, kind: BrainKind, guess cost: CostEstimate.Guess, book: CostBook, now: Date,
                               calendar: Calendar, model: (ModelSize) -> String?) -> ModelSize {
        guard !guess.wasAsked else { return wanted }
        var size = wanted
        let standing = book.standing(kind, now: now, calendar: calendar)
        if size == .large, let name = model(.large) {
            let room = (standing.share ?? shareWithNoLimit) * largestPart / 100
            // Whatever it was used for today counts, on every device that shares the key.
            let had = book.byModel(kind, from: standing.today, before: standing.today.adding(1))
                .filter { ModelPrices.plainName($0.of) == ModelPrices.plainName(name) }.reduce(0) { $0 + $1.sum.cost }
            let next = book.price(name, kind: kind, on: standing.today).map { middle(cost.cost($0)) }
            // With no known price it can't be kept to its part.
            if next.map({ had + $0 > room }) ?? true { size = .middle }
        }
        // One that would stop to ask what it may cost gives way to a smaller one that wouldn't.
        if let limit = book.limits(for: kind).questionLimit {
            while let smaller = size.smaller, let price = model(size).flatMap({ book.price($0, kind: kind, on: standing.today) }),
                  middle(cost.cost(price)) > limit { size = smaller }
        }
        return max(size, min(guess.least, wanted))
    }

    static func middle(_ range: ClosedRange<Int>) -> Int { (range.lowerBound + range.upperBound) / 2 }
}
