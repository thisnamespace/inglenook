import Foundation

// How fast to gain, for Bulk (Michael's decision, 30 Dec 2026): each person sets their own weekly rate, a
// percentage of their body weight. The top of it is `HealthPlanSafety.mostGainAWeek`, in plain code as the
// limit on losing is. It is kept with the goal. What it comes to in kilograms is worked out from Apple
// Health each time it is shown, and never kept.

/// A weekly rate of gain, in hundredths of a percent of body weight, so 25 is 0.25%. It can't hold more than
/// the top or less than the bottom, whatever it is given.
public struct GainRate: Codable, Sendable, Hashable {
    public static let range = 10...Int((HealthPlanSafety.mostGainAWeek * 100).rounded())
    public static let step = 5
    /// Where it starts, for the person to change.
    public static let start = GainRate(hundredths: 25)
    /// From here up, the words about faster gain show.
    static let nearTheTop = range.upperBound - 2 * step

    public let hundredths: Int

    public init(hundredths: Int) { self.hundredths = min(max(hundredths, Self.range.lowerBound), Self.range.upperBound) }

    public init(from decoder: Decoder) throws { self.init(hundredths: try decoder.singleValueContainer().decode(Int.self)) }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(hundredths)
    }

    /// "0.25%".
    public var percent: String { Self.decimal(hundredths) + "%" }

    /// "0.25% of your weight a week".
    public var words: String { percent + " of your weight a week" }

    public var isNearTheTop: Bool { hundredths >= Self.nearTheTop }

    /// Said when it is near the top.
    public static let fasterIsFat = "That's near the top. Gaining faster than this mostly adds fat, not muscle."

    /// "Roughly 0.2 kg a week at your weight now". Nil for no weight, or one that can't be right.
    public func kilograms(at weight: Double?) -> String? {
        guard let weight, weight.isFinite, HealthPlanSafety.weightRange.contains(weight) else { return nil }
        let amount = weight * Double(hundredths) / 10_000
        return "Roughly \(Self.decimal(Int((amount * 100).rounded()))) kg a week at your weight now"
    }

    /// 25 as "0.25", 20 as "0.2" and 100 as "1".
    private static func decimal(_ hundredths: Int) -> String {
        let whole = hundredths / 100, rest = hundredths % 100
        if rest == 0 { return "\(whole)" }
        return rest % 10 == 0 ? "\(whole).\(rest / 10)" : "\(whole).\(rest < 10 ? "0" : "")\(rest)"
    }
}

extension PlanFigures {
    /// About what the person weighs now, for the kilograms beside a rate: the last week's average, or the
    /// last weigh-in there is. Nil with none.
    public func roughWeight(now: Date, calendar: Calendar) -> Double? {
        WeightTrend.lately(weights, now: now, calendar: calendar) ?? weights.last(where: { $0.date <= now })?.kilograms
    }
}
