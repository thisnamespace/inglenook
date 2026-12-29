import Foundation

/// "How many steps have I done?", "How am I doing this week?" and then "And yesterday?", read by plain
/// code and answered from Apple Health on the device, whatever brain is chosen: no brain is asked and
/// nothing is sent. It takes a question only when it understands every word of it, as `DiaryQuestion` does.
public struct MovementQuestion: Hashable, Sendable {
    public enum About: Hashable, Sendable { case steps, standing, both }
    public enum Span: Hashable, Sendable { case today, yesterday, week }

    public var about: About
    public var span: Span

    public init(about: About, span: Span) {
        self.about = about
        self.span = span
    }

    private static let steps = [
        "how many steps have i done", "how many steps have i taken", "how many steps have i got", "how many steps did i do",
        "how many steps did i take", "how many steps", "what are my steps", "what is my step count", "show me my steps",
        "show my steps", "have i reached my step goal", "have i hit my step goal", "did i reach my step goal", "did i hit my step goal",
        "my steps", "my step count", "how are my steps"
    ]
    private static let standing = [
        "how many stand hours have i got", "how many stand hours have i done", "how many stand hours", "what are my stand hours",
        "show me my stand hours", "show my stand hours", "how much have i stood", "how often have i stood up", "have i stood up enough",
        "my stand hours"
    ]
    private static let both = ["how active have i been", "have i been active", "have i moved enough", "have i been moving enough"]
    /// Could be about anything, so it needs a day with it.
    private static let bothWithADay = ["how am i doing", "how have i done", "how did i do"]
    private static let followOns = ["and what about", "what about", "how about", "and"]

    private static let small: Set<String> = ["so", "far", "the", "over", "in", "for", "on", "please", "now", "up", "my", "today", "yesterday"]
    private static let weeks: Set<String> = ["this week", "the week", "last 7 days", "last seven days", "past week", "past 7 days", "past seven days"]

    public static func read(_ text: String, after before: MovementQuestion? = nil) -> MovementQuestion? {
        guard text.count <= 80, text.filter({ $0 == "?" }).count <= 1 else { return nil }
        let line = words(in: text).joined(separator: " ")
        func rest(after openings: [String]) -> String? {
            openings.filter { line == $0 || line.hasPrefix($0 + " ") }.max { $0.count < $1.count }.map { String(line.dropFirst($0.count)) }
        }
        var about: About
        var left: String
        var needsADay = false
        if let found = rest(after: steps) { (about, left) = (.steps, found) }
        else if let found = rest(after: standing) { (about, left) = (.standing, found) }
        else if let found = rest(after: both) { (about, left) = (.both, found) }
        else if let found = rest(after: bothWithADay) { (about, left) = (.both, found); needsADay = true }
        else if let before, let found = rest(after: followOns) {
            (about, left) = (before.about, found)
            // "And standing?", with or without a day.
            for (word, thing) in [(" stand hours", About.standing), (" standing", .standing), (" steps", .steps)] where (left + " ").contains(word + " ") {
                left = (left + " ").replacingOccurrences(of: word + " ", with: " ")
                about = thing
            }
            needsADay = about == before.about
        } else { return nil }

        left = " " + left.trimmingCharacters(in: .whitespaces) + " "
        var span: Span?
        for week in weeks where left.contains(" " + week + " ") {
            left = left.replacingOccurrences(of: " " + week + " ", with: " ")
            span = .week
        }
        let words = left.split(separator: " ").map(String.init)
        guard words.allSatisfy(small.contains) else { return nil }
        if words.contains("yesterday") {
            guard span == nil, !words.contains("today") else { return nil }
            span = .yesterday
        } else if words.contains("today") {
            guard span == nil else { return nil }
            span = .today
        }
        if needsADay, span == nil { return nil }
        return MovementQuestion(about: about, span: span ?? before?.span ?? .today)
    }

    // MARK: For the on-device brain

    private static let subjects = [
        "my steps", "many steps", "enough steps", "more steps", "step count", "step goal", "steps today", "steps this week", "steps yesterday",
        "stand hours", "stood up", "stood enough", "standing enough", "moving enough", "moved enough", "how active", "active enough",
        "walked enough", "walking enough", "more active"
    ]
    /// Words that ask for something to be done. Such a question is an ordinary one, with no figures in it.
    private static let asksForAChange: Set<String> = [
        "add", "remind", "put", "book", "move", "create", "set", "schedule", "delete", "remove", "change", "cancel", "plan", "remember",
        "make", "text", "message", "email", "write", "save"
    ]
    private static let pointsBack: Set<String> = ["that", "it", "enough", "more", "less", "better", "worse", "average", "usual", "normal", "good", "best"]
    private static let asksOn: Set<String> = ["and", "is", "was", "were", "why", "how", "what", "which", "so", "should", "does", "did", "am", "compared"]

    /// Whether Apple's on-device brain should be shown the figures for this question. When not, it is
    /// given neither the figures nor the earlier turns that hold them (`Conversation.history`).
    /// - Parameter followsHealth: the turn just before was about them, so "Is that good?" is too.
    public static func isAbout(_ text: String, followsHealth: Bool = false) -> Bool {
        let words = words(in: text)
        guard asksForAChange.isDisjoint(with: words) else { return false }
        let line = " " + words.joined(separator: " ") + " "
        if subjects.contains(where: { line.contains(" " + $0 + " ") }) { return true }
        if line.contains(" how am i doing ") { return true }
        guard followsHealth, words.count <= 8, let first = words.first else { return false }
        return asksOn.contains(first) && !pointsBack.isDisjoint(with: words)
    }

    /// Whether the words ask only to be told something. Used for a health plan too (`PlanQuestion`).
    static func asksNoChange(_ text: String) -> Bool { asksForAChange.isDisjoint(with: words(in: text)) }

    private static func words(in text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "what's", with: "what is")
            .replacingOccurrences(of: "i've", with: "i have").replacingOccurrences(of: "'s", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

/// The words for an answer to `MovementQuestion`.
public enum MovementAnswer {
    /// Nil when none of what was asked about is switched on.
    public static func words(_ question: MovementQuestion, figures: MovementFigures, goal: Int?, stepsOn: Bool, standingOn: Bool,
                             now: Date, calendar: Calendar) -> String? {
        var parts: [String] = []
        if stepsOn, question.about != .standing { parts.append(steps(question.span, figures, goal: goal, now: now, calendar: calendar)) }
        if standingOn, question.about != .steps { parts.append(standing(question.span, figures, now: now, calendar: calendar)) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    private static func day(_ span: MovementQuestion.Span, _ figures: MovementFigures, now: Date, calendar: Calendar) -> MovementDay? {
        let date = span == .yesterday ? calendar.date(byAdding: .day, value: -1, to: now) ?? now : now
        return figures.on(date, calendar: calendar)
    }

    private static func nothing(_ words: String, _ span: MovementQuestion.Span) -> String {
        let when = switch span {
        case .today: "yet today"
        case .yesterday: "for yesterday"
        case .week: "for the last 7 days"
        }
        return "\(words) \(when). \(MovementWords.howToCheck)"
    }

    private static func steps(_ span: MovementQuestion.Span, _ figures: MovementFigures, goal: Int?, now: Date, calendar: Calendar) -> String {
        if span == .week {
            let counts = figures.days.compactMap(\.steps)
            guard !counts.isEmpty else { return nothing(MovementWords.noSteps, span) }
            let total = counts.reduce(0, +)
            var line = "\(MovementWords.steps(total)) over the last 7 days"
            if counts.count > 1 { line += ", about \(MovementWords.number(total / counts.count)) a day" }
            let reached = counts.filter { MovementWords.reached($0, goal: goal) }.count
            if let goal, reached > 0 {
                line += ". You reached your goal of \(MovementWords.number(goal)) on \(reached) \(reached == 1 ? "day" : "days")"
            }
            return line + "."
        }
        guard let steps = day(span, figures, now: now, calendar: calendar)?.steps else { return nothing(MovementWords.noSteps, span) }
        var line = MovementWords.steps(steps) + (span == .today ? " so far today." : " yesterday.")
        if let goal {
            line += MovementWords.reached(steps, goal: goal) ? " That's your goal of \(MovementWords.number(goal)) reached."
                : " Your goal is \(MovementWords.number(goal))."
        }
        return line
    }

    private static func standing(_ span: MovementQuestion.Span, _ figures: MovementFigures, now: Date, calendar: Calendar) -> String {
        if span == .week {
            let counts = figures.days.compactMap(\.standHours)
            guard !counts.isEmpty else { return nothing(MovementWords.noStandHours, span) }
            let average = Int((Double(counts.reduce(0, +)) / Double(counts.count)).rounded())
            return "About \(MovementWords.standHours(average)) a day over the last 7 days."
        }
        guard let hours = day(span, figures, now: now, calendar: calendar)?.standHours else { return nothing(MovementWords.noStandHours, span) }
        return MovementWords.standHours(hours) + (span == .today ? " so far today." : " yesterday.")
    }
}

/// What Apple's on-device brain is shown for a question about moving, and how such a turn is kept in.
/// `ContextGate` gives a cloud brain none of it: both sources are capped at Nothing, on the user's own
/// key and in Private Cloud Compute too.
public enum MovementBrief {
    public static let sources: Set<ConnectorID> = [.health, .healthSteps, .healthStanding, .healthActivity, .healthWeight]
    /// The ones read for the page and Ask, each switched on apart from the others and capped at Read.
    public static let read: Set<ConnectorID> = [.healthSteps, .healthStanding, .healthActivity, .healthWeight]

    public static func items(_ figures: MovementFigures, goal: Int?, stepsOn: Bool, standingOn: Bool, now: Date, calendar: Calendar) -> [ContextItem] {
        func list(_ value: (MovementDay) -> Int?) -> String {
            let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            return figures.days.compactMap { day in
                value(day).map { count in
                    let name = calendar.isDate(day.day, inSameDayAs: now) ? "today so far" : names[calendar.component(.weekday, from: day.day) - 1]
                    return "\(name) \(MovementWords.number(count))"
                }
            }.joined(separator: ", ")
        }
        let none = "Nothing to show. It may not be recorded, or Inglenook may not read it. That is not the same as none done."
        var items: [ContextItem] = []
        if stepsOn {
            let goal = goal.map { ". Daily goal \(MovementWords.number($0))" } ?? ""
            items.append(ContextItem(id: "movement-steps", source: .healthSteps, title: "Steps of the person asking, last 7 days",
                                     detail: (figures.hasSteps ? list(\.steps) : none) + goal))
        }
        if standingOn {
            items.append(ContextItem(id: "movement-standing", source: .healthStanding, title: "Hours with some standing, for the person asking, last 7 days",
                                     detail: figures.hasStandHours ? list(\.standHours) : none))
        }
        return items
    }

    /// Added to the on-device brain's instructions for such a question.
    public static let manner = """
        The steps, stand hours, activity and weight trend in the context are the person asking's own, from Apple Health. \
        Use only the figures there, and never guess one that is missing. Be kind: don't tell them off, count streaks, \
        compare them with anyone else or give medical advice. Never say how many calories they have left or should eat, \
        and never suggest eating less than usual, a fast or a crash diet. Answer in words only: propose no action, skill or memory.
        """

    /// Said when such an answer proposed a change all the same.
    public static let noChanges = "An answer with your Health figures in it can't change anything, so they stay out of your calendar and lists. Ask for the change on its own."
}

extension BrainReply {
    /// The words alone. An answer worked out from Health figures proposes nothing, so none is copied into
    /// an event, a reminder, a message, a skill or a fact Inglenook keeps (rule 6).
    public var wordsOnly: BrainReply { BrainReply(reply: reply, mentions: mentions) }

    public var proposesSomething: Bool { !actions.isEmpty || !skills.isEmpty || !memories.isEmpty || unreadActions > 0 }
}
