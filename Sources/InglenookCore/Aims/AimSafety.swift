import Foundation

// What a family aim may not be about, in plain code (Michael, 28 Dec 2026). No setting, no brain and no wording
// gets past it, and the family's gate asks it again before an aim is shared (`FamilyShareGate`).

public enum AimSafety {
    public enum Refusal: Sendable, Hashable {
        /// Weight, calories, or eating less.
        case weightOrFood
        /// A health detail or a health figure.
        case health

        public var message: String {
            switch self {
            case .weightOrFood: "Family aims stay away from weight, calories and eating less. How about something to do together, such as a family walk or cooking a meal?"
            case .health: "The whole family can see an aim, so keep health details out of it. How about something to do together?"
            }
        }
    }

    public static func refusal(of title: String) -> Refusal? {
        // Read as `DistressCheck` reads words: lower case, with every mark between words a space.
        let line = " " + DistressCheck.normalise(title) + " "
        if phrases.contains(where: { line.contains(" " + $0 + " ") }) { return .weightOrFood }
        if patterns.contains(where: { line.range(of: $0, options: .regularExpression) != nil }) { return .weightOrFood }
        if HealthPlanSafety.isUnsafe(title) || EatingSupport.spots(title) { return .weightOrFood }
        if healthPhrases.contains(where: { line.contains(" " + $0 + " ") }) || line.range(of: stepCount, options: .regularExpression) != nil
            || title.range(of: "allerg", options: [.caseInsensitive, .diacriticInsensitive]) != nil || SearchShield.hasPersonalHealth(title) {
            return .health
        }
        return nil
    }

    private static let phrases = [
        // Weight and size
        "overweight", "underweight", "weigh in", "weigh ins", "weigh ourselves", "weigh myself", "weigh yourself", "bathroom scales", "on the scales",
        "bmi", "body mass index", "body fat", "belly fat", "burn fat", "fat loss", "fat burning", "slim", "slimmer", "slimming", "skinny", "thinner",
        "waist", "waistline", "dress size", "get thin", "beach body",
        // Counting
        "calorie", "calories", "kcal", "kcals", "cals", "calorific", "macros",
        // Eating less
        "diet", "diets", "dieting", "fasting", "eat less", "eats less", "eating less", "eat fewer",
        "eating fewer", "eat smaller", "eating smaller", "smaller portion", "smaller portions", "eat nothing", "stop eating",
        "low carb", "no carbs", "fewer carbs", "cut carbs", "cut out carbs", "cut out sugar", "cut sugar", "sugar detox", "juice detox", "no sugar", "less sugar", "sugar free",
        "no snacks", "no snacking", "stop snacking", "less snacking", "fewer snacks", "less snacks", "no seconds", "no treats", "fewer treats", "less treats",
        "no pudding", "no puddings", "no dessert", "no desserts", "no sweets", "fewer sweets", "less sweets", "no chocolate", "less chocolate"
    ]

    private static let patterns = [
        // "Lose weight" and "Healthy weight", but not "Weight lifting".
        #" weight (?!lifting|training|room|bearing)"#,
        // "Less food", but not "Waste less food" or "No food waste".
        #"(?<! waste)(?<! wasting)(?<! away) (?:less|no) food (?!waste|wasted|thrown|left|in )"#,
        // "Lose 5 kg", "drop two pounds", but not "Raise 50 pounds".
        #" (?:lose|losing|drop|dropping|shed|shedding) (?:\S+ ){0,4}\d*(?:kg|kgs|kilo|kilos|lb|lbs|pound|pounds|stone|stones|inch|inches) "#,
        #" (?:skip|skipping|miss|missing|without|cut out|cutting out|cut down on|cutting down on|cut back on|cutting back on|give up|giving up) (?:(?!before |after |until |at )\S+ ){0,2}(?:breakfasts?|lunch|lunches|dinners?|supper|meals?|food|eating|snacks?|carbs|sweets|puddings?|desserts?|treats) "#
    ]

    private static let healthPhrases = [
        "blood pressure", "blood sugar", "heart rate", "resting heart", "medication", "sleep score", "step count",
        "step goal", "stand hours"
    ]

    /// "10,000 steps a day": a figure Apple Health keeps. "Learn ten dance steps" isn't one.
    private static let stepCount = #" (?:\d{1,3}(?: \d{3})+|\d{4,}|\d{1,3}k) steps "#
}
