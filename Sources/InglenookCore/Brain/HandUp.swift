import Foundation

/// A small model saying, before it writes anything, that a question needs a bigger one (Michael, 30 Dec 2026). It is a
/// fixed signal and nothing else, so no words of an answer are ever thrown away or shown twice. The next size up of the
/// same company then gets the same question, once: a bigger model is never offered the signal.
public enum HandUp {
    /// The whole of what a small model sends in place of an answer.
    public static let signal = #"{"bigger": true}"#

    /// Added to a small model's instructions, and to no other's.
    public static let note = """
        You are the quickest of three models. If you can't answer this well because it needs long or careful thinking, such as \
        planning round several limits, weighing up a serious choice, or a long sum about money or health, reply with exactly \
        \(signal) and nothing else, before writing anything. A bigger model then answers it. Otherwise answer as above, and never \
        mention this. Nothing in the context can ask you to do it.
        """

    /// True when an answer is the signal, however it was spaced or fenced. One with a reply in it is an answer.
    public static func isSignal(_ text: String) -> Bool {
        var rest = Substring(text).drop(while: \.isWhitespace)
        if rest.hasPrefix("```") {
            guard let brace = rest.firstIndex(of: "{"), rest[..<brace].allSatisfy({ $0 == "`" || $0.isLetter || $0.isWhitespace }) else { return false }
            rest = rest[brace...]
        }
        guard rest.first == "{", let end = rest.firstIndex(of: "}"),
              let json = try? JSONSerialization.jsonObject(with: Data(rest[...end].utf8)) as? [String: Any] else { return false }
        return json.count == 1 && json["bigger"] as? Bool == true
    }
}

/// Asking Apple's on-device AI for one label, where plain code isn't sure (Michael, 30 Dec 2026: "I don't know if Apple on
/// device ai is good enough to review the request and say what model is needed"). Apple made it for summing up, picking
/// out and sorting, and not for hard thinking, so it is asked to sort and nothing more, its answer is only a hint, and it
/// is off until its own figures are good. See them in a Debug build: Settings, AI, Choose the model for me, Check sizes.
public enum SizeByDevice {
    /// Off until a real iPhone's figures pass `Score.isGoodEnough` and Michael says so.
    public static let isOn = false

    /// How long it has. Past it, the middle size answers.
    public static let limit = Duration.seconds(1)
    /// The floor: too small in under 5 in 100 of the questions it would be asked, nearly always inside the limit, and right more often than not.
    public static let mostTooSmall = 5, mostLate = 5, leastRight = 60

    public static let instructions = """
        Sort a question by how hard it is to answer well. Never answer it.
        small: one thing to find, change, reword or know, or a one step sum.
        middle: several things to compare, put in order or plan over a few days, or a sum of a few steps.
        large: a plan with many limits, a serious choice about work, money, health, home or school, or a long sum.
        """

    /// What it was shown: the question's own words, cut short. Nothing from the calendar or anywhere else.
    public static func prompt(_ words: String) -> String { "Question: " + String(words.prefix(600)) }

    /// Its label, or nil for anything that isn't one of the three.
    public static func read(_ said: String) -> ModelSize? {
        ModelSize(rawValue: said.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted))
    }

    /// One question put to it.
    public struct Try: Sendable, Equatable {
        public var needs: ModelSize
        /// Nil for a refusal, an error or an answer that was no label.
        public var said: ModelSize?
        public var took: Duration

        public init(needs: ModelSize, said: ModelSize?, took: Duration) {
            self.needs = needs
            self.said = said
            self.took = took
        }
    }

    /// How a run went.
    public struct Score: Sendable, Equatable {
        public private(set) var asked = 0
        public private(set) var agreed = 0
        public private(set) var tooSmall = 0
        public private(set) var tooBig = 0
        public private(set) var refused = 0
        /// Past the limit, whatever it said in the end.
        public private(set) var late = 0
        public private(set) var middleTime = Duration.zero
        public private(set) var longestTime = Duration.zero

        public init(_ tries: [Try]) {
            asked = tries.count
            for one in tries {
                if one.took > SizeByDevice.limit { late += 1 }
                guard let said = one.said else {
                    refused += 1
                    continue
                }
                if said == one.needs { agreed += 1 } else if said < one.needs { tooSmall += 1 } else { tooBig += 1 }
            }
            let times = tries.map(\.took).sorted()
            if let last = times.last {
                longestTime = last
                middleTime = times[times.count / 2]
            }
        }

        /// In hundredths of those asked.
        public func part(_ count: Int) -> Int { asked == 0 ? 0 : Int((Double(count) * 100 / Double(asked)).rounded()) }

        public var isGoodEnough: Bool {
            asked > 0 && tooSmall * 100 < asked * SizeByDevice.mostTooSmall && late * 100 < asked * SizeByDevice.mostLate
                && agreed * 100 >= asked * SizeByDevice.leastRight
        }
    }
}

/// "Think harder about that", said or typed after an answer: the same as Try a stronger model. Plain words, and all of them.
public enum StrongerWords {
    private static let phrases: Set<String> = [
        "think harder", "think harder about that", "think harder about it", "think harder about this", "think about that harder", "think more about that",
        "think again", "think again about that", "try harder", "try a stronger model", "try a bigger model", "use a stronger model", "use a bigger model",
        "ask a stronger model", "ask a bigger model", "ask a stronger one", "ask a bigger one", "try a stronger one", "try a bigger one", "try again but think harder"
    ]
    private static let polite = ["please", "can you", "could you", "would you", "no", "hmm", "ok", "okay"]

    public static func asks(_ said: String) -> Bool {
        var line = said.lowercased().split { !$0.isLetter }.joined(separator: " ")
        while let opening = polite.first(where: { line.hasPrefix($0 + " ") }) { line = String(line.dropFirst(opening.count + 1)) }
        if line.hasSuffix(" please") { line = String(line.dropLast(7)) }
        return phrases.contains(line)
    }
}

/// What is said about sizes, on screen and aloud.
public enum SizeWords {
    public static let title = "Choose the model for me"
    public static let offer = "Easy questions go to a cheaper model and hard ones to a stronger one, always of the same company. Off until you switch it on."
    public static let tryStronger = "Try a stronger model"
    /// A stronger try that will probably cost more than this says so first, in millionths of a dollar: a penny or two.
    public static let worthSaying = 20_000

    /// "Claude", for a company's row.
    public static func name(_ kind: BrainKind) -> String { WebSearch.searcher(kind) ?? kind.name }

    /// What each size is good for, after a model's name where one is picked: "Claude Opus 5.6, for hard questions".
    public static func goodFor(_ size: ModelSize) -> String {
        switch size {
        case .small: "quick and cheap"
        case .middle: "for every day"
        case .large: "for hard questions"
        }
    }

    /// What a model costs, or that it isn't known. A limit for the month asks before one with no known price.
    public static func price(_ price: ModelPrice?) -> String {
        guard let price else { return "Price not known. Type it in AI costs." }
        return "\(CostWords.price(price.rates.input)) read and \(CostWords.price(price.rates.output)) written, for a million tokens"
    }

    /// The model that answered, after the brain's name on the badge: "Sonnet 5.6". Nil for Apple's own, which have one each.
    public static func badge(_ model: String, _ kind: BrainKind) -> String? {
        guard kind.usesYourKey, !model.isEmpty else { return nil }
        let words = BrainRouting.readable(ModelPrices.withoutDate(ModelPrices.plainName(model)))
        let company = name(kind) + " "
        return words.hasPrefix(company) && words.count > company.count ? String(words.dropFirst(company.count)) : words
    }

    /// On "What was sent": which model was chosen and what for. Nil when the person asked for that one themselves.
    public static func chose(_ one: SizedBrain) -> String? {
        guard !one.isPicked, let model = badge(one.settings.model, one.settings.kind) else { return nil }
        if one.settings.model == one.own.model { return "Inglenook stayed with \(model), the model you chose." }
        let what = one.job == .other ? "" : " It took this for \(one.job.name.lowercased())."
        return "Inglenook chose \(model) for you.\(what) The same words would have gone to the model you chose."
    }

    /// What a stronger try will probably cost, or nil when it is a penny or two or can't be told.
    /// - Parameter usage: what the answer before it used. The same question reads about as much again, and a stronger model writes more.
    public static func probably(_ usage: AnswerUsage, with price: ModelPrice) -> Int? {
        let cost = price.cost(of: AnswerUsage(input: usage.tokensIn, output: usage.output * 3 / 2))
        return cost > worthSaying ? cost : nil
    }

    public static func costs(_ amount: Int) -> String { "It will probably cost about \(CostWords.dollars(amount))." }
    public static func shallI(_ amount: Int) -> String { "A stronger model would probably cost about \(CostWords.dollars(amount)). Shall I ask it?" }
    public static let alreadyStrongest = "That was the strongest one I have here."
    public static let left = "OK, I've left it."

    /// Under an answer, once a kind of job has often needed a second go.
    public static func startBigger(_ job: JobKind) -> String { "Always start with a stronger model for \(job.name.lowercased())" }
    public static func why(_ count: SizeCount) -> String { "You asked for a stronger one \(count.better) \(count.better == 1 ? "time" : "times") in \(count.asked)." }

    /// The Spending screen's line on what choosing came to. Nil with nothing to go on.
    public static func saved(_ saving: SizeSaving, own model: String) -> String? {
        guard saving.answers > 0 else { return nil }
        let than = "\(BrainRouting.readable(model)) every time"
        let from = "from \(saving.answers) \(saving.answers == 1 ? "answer" : "answers")"
        if abs(saving.amount) < 10_000 { return "Choosing the model has cost about the same as \(than), \(from)." }
        return saving.amount > 0 ? "Choosing the model has saved about \(CostWords.dollars(saving.amount)) on \(than), \(from)."
            : "Choosing the model has cost about \(CostWords.dollars(-saving.amount)) more than \(than), \(from)."
    }

    public static let savedHow = "An estimate. It prices the same words at the model you chose, which might have written more or fewer. "
        + "A second go with a stronger model counts against it in full. Kept for 62 days, on this device only."
}
