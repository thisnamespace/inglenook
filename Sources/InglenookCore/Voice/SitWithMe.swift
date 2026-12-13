import Foundation

/// How much Inglenook says during a session. The first two levels need no brain (rule 12).
public enum SitLevel: String, Codable, Sendable, CaseIterable, Identifiable {
    /// The countdown only. Nothing is said.
    case quiet
    /// Short spoken lines at the points chosen.
    case prompts
    /// The spoken lines, and the brain to talk to: "I'm stuck" gets the next small step. With no
    /// brain the session still runs as `prompts`, and says the rest needs one.
    case conversation

    public var id: String { rawValue }

    /// The lines at the points chosen are said aloud, and so are the brain's answers.
    public var speaks: Bool { self != .quiet }

    /// The session offers "I'm stuck" and a box to say something to the brain.
    public var talksToBrain: Bool { self == .conversation }
}

/// What the user asked for: one task, a length, and when to speak.
public struct SitPlan: Codable, Sendable, Equatable {
    public var task: String
    public var minutes: Int
    public var level: SitLevel
    public var halfway: Bool
    public var fiveLeft: Bool
    /// "Still on the washing up?" every 10 minutes.
    public var stillOn: Bool

    public init(task: String, minutes: Int = 20, level: SitLevel = .prompts, halfway: Bool = true,
                fiveLeft: Bool = true, stillOn: Bool = false) {
        self.task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        self.minutes = min(max(minutes, SitWithMe.shortest), SitWithMe.longest)
        self.level = level
        self.halfway = halfway
        self.fiveLeft = fiveLeft
        self.stillOn = stillOn
    }
}

/// One line Inglenook says, and how long after the start.
public struct SitPrompt: Sendable, Equatable {
    public var after: TimeInterval
    public var text: String
}

/// A finished session, kept in the vault: the task, the time planned and taken, whether it was
/// done, and a note only if the user gave one. The conversation itself is never kept.
public struct SitSession: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var task: String
    /// Minutes planned.
    public var planned: Int
    public var started: Date
    public var ended: Date
    public var done: Bool
    public var note: String?

    public init(id: String = UUID().uuidString, task: String, planned: Int, started: Date, ended: Date,
                done: Bool, note: String? = nil) {
        self.id = id
        self.task = task
        self.planned = planned
        self.started = started
        self.ended = max(ended, started)
        self.done = done
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.note = trimmed.isEmpty ? nil : String(trimmed.prefix(SitWithMe.longestNote))
    }

    /// Minutes taken, rounded, and at least 1.
    public var took: Int {
        max(1, Int((ended.timeIntervalSince(started) / 60).rounded()))
    }

    /// "Planned 20 minutes, took 14. Done." Plain facts: no praise and no scolding.
    public var summary: String {
        "Planned \(SitWithMe.minutes(planned)), took \(took). " + (done ? "Done." : "Not finished.")
    }
}

/// Sit with me: a timed session in which Inglenook keeps you company while you do one task.
/// It has no personality, and a session always has an end. Plain code, except the brain the
/// conversation level talks to (rule 12).
public enum SitWithMe {
    public static let shortest = 5
    /// A session always has an end.
    public static let longest = 120
    public static let longestNote = 500
    /// The most sessions kept. The oldest go first.
    public static let mostKept = 200

    public static func minutes(_ count: Int) -> String {
        count == 1 ? "1 minute" : "\(count) minutes"
    }

    /// The lines to say and when, in order. None at the quiet level. The first says the task and
    /// the time back; the last, at the end, asks "Done?".
    public static func prompts(for plan: SitPlan) -> [SitPrompt] {
        guard plan.level.speaks else { return [] }
        let total = TimeInterval(plan.minutes * 60)
        let task = plan.task.isEmpty ? "Your task" : plan.task
        var prompts = [SitPrompt(after: 0, text: "\(task), \(minutes(plan.minutes)). Starting now.")]
        var taken: [TimeInterval] = [0, total]

        func free(_ time: TimeInterval) -> Bool {
            // Never two lines within two minutes of each other.
            time > 0 && time < total && !taken.contains { abs($0 - time) < 120 }
        }
        if plan.fiveLeft, free(total - 300) {
            prompts.append(SitPrompt(after: total - 300, text: "5 minutes left."))
            taken.append(total - 300)
        }
        // A session under 10 minutes is too short for a halfway line.
        if plan.halfway, plan.minutes >= 10, free(total / 2) {
            // The time left is said only when it is a whole number of minutes.
            let text = plan.minutes % 2 == 0 ? "Halfway. \(minutes(plan.minutes / 2)) left." : "Halfway."
            prompts.append(SitPrompt(after: total / 2, text: text))
            taken.append(total / 2)
        }
        if plan.stillOn {
            var time: TimeInterval = 600
            while time < total {
                if free(time) {
                    prompts.append(SitPrompt(after: time, text: "Still on \(lowercasedFirst(task))?"))
                    taken.append(time)
                }
                time += 600
            }
        }
        prompts.append(SitPrompt(after: total, text: "Time's up. Done?"))
        return prompts.sorted { $0.after < $1.after }
    }

    /// "12 minutes left", "Less than a minute left", "Time's up".
    public static func leftLabel(started: Date, minutes planned: Int, at now: Date) -> String {
        let left = started.addingTimeInterval(TimeInterval(planned * 60)).timeIntervalSince(now)
        if left <= 0 { return "Time's up" }
        if left < 60 { return "Less than a minute left" }
        return "\(minutes(Int((left / 60).rounded(.up)))) left"
    }

    /// Whole minutes left, rounded up, and never below 0.
    public static func minutesLeft(started: Date, minutes planned: Int, at now: Date) -> Int {
        let left = started.addingTimeInterval(TimeInterval(planned * 60)).timeIntervalSince(now)
        return left <= 0 ? 0 : Int((left / 60).rounded(.up))
    }

    // MARK: Talking to the brain

    /// The longest thing said to the brain in one go during a session.
    public static let longestSaid = 500

    /// "I'm stuck": asks the brain for the next small step on the task. Goes through Ask's path,
    /// so the brain sees only what the user's grants allow, and anything it proposes passes
    /// `ActionValidator`. Says nothing about the person, the add-on or why they want company.
    public static func stuckQuestion(task: String, minutesLeft: Int) -> String {
        framing(task: task, minutesLeft: minutesLeft)
            + "I'm stuck. What is the next small step, one thing I can start on now?"
    }

    /// Something the user says to the brain during a session. Nil when there is nothing to send.
    public static func question(_ said: String, task: String, minutesLeft: Int) -> String? {
        let clean = String(said.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestSaid))
        guard !clean.isEmpty else { return nil }
        return framing(task: task, minutesLeft: minutesLeft) + clean
    }

    /// What the brain is told about the session. The task is the user's own words, quoted and kept
    /// to one line so it can't close its own quotation.
    static func framing(task: String, minutesLeft: Int) -> String {
        let flat = task.split(whereSeparator: \.isNewline).joined(separator: " ")
            .replacingOccurrences(of: "\"", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let named = flat.isEmpty ? "one task" : "\"\(String(flat.prefix(200)))\""
        let left = minutesLeft > 0 ? "\(minutes(minutesLeft)) left" : "no time left"
        return "I'm in a timed session doing \(named), with \(left). "
            + "Answer in one or two short sentences that can be read aloud. "
            + "Don't praise or scold, and don't add tasks I didn't mention.\n\n"
    }

    /// Adds a session, newest first, keeping the most allowed.
    public static func adding(_ session: SitSession, to sessions: [SitSession]) -> [SitSession] {
        Array(([session] + sessions.filter { $0.id != session.id }).prefix(mostKept))
    }

    private static func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        // "Washing up" reads better mid-sentence in lower case; a name such as "Sam's room" would
        // too, so only the first letter changes.
        return first.lowercased() + text.dropFirst()
    }
}
