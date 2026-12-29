import Foundation

/// A spoken clip for a check-in's voice steps, played as the notification's sound. It is made on
/// the device and sits outside the vault, because iOS plays it while Inglenook is locked (rule 10,
/// decision 2 in docs/plans/extra-support.md). What it says follows the briefing level.
public struct CheckInClip: Sendable, Equatable, Identifiable {
    public var checkInID: String
    public var step: CheckInStep
    /// The sound file's name: a hash of the check-in's random id, the step and the words, so a
    /// change of wording makes a new file and the name says nothing.
    public var file: String
    /// What is spoken.
    public var text: String

    public var id: String { file }
}

extension CheckInPlanner {
    /// iOS plays a notification sound of up to 30 seconds. A clip that would run longer isn't kept.
    public static let longestClip: TimeInterval = 29

    public static func clipFits(seconds: TimeInterval) -> Bool {
        seconds > 0 && seconds <= longestClip
    }

    /// Every sound file Inglenook makes starts with this, so clips no longer wanted can be found.
    public static let clipPrefix = "checkin-clip-"

    /// What a voice step says. At Counts only: the first name and "check-in", never the question.
    /// At Titles, times and names: the name and the question. Nil with the briefing off, and for
    /// the banner step, which plays the ordinary sound, and the alarm, which rings iOS's own. The
    /// longer step says it twice.
    public static func clipText(_ checkIn: CheckIn, step: CheckInStep, level: BriefingLevel, title: String? = nil) -> String? {
        guard step == .voice || step == .voiceTwice else { return nil }
        let name = checkIn.person.map(BriefingBuilder.short).flatMap { $0.split(separator: " ").first.map(String.init) }
        let once: String
        switch level {
        case .off:
            return nil
        case .summary:
            once = name.map { "\($0), check-in." } ?? "Check-in."
        case .details:
            var plain = checkIn
            plain.routine = nil
            let question = wording(plain, step: step, level: .details, title: title).body
            once = name.map { "\($0), \(question)" } ?? question
        }
        return step == .voice ? once : "\(once) \(once)"
    }

    /// The clips wanted now: one for each voice step a check-in has switched on. A check-in that
    /// was deleted, or no longer has a voice step, is not in the list, so its files are removed.
    public static func clips(checkIns: [CheckIn], level: BriefingLevel, titles: [String: String] = [:]) -> [CheckInClip] {
        var clips: [CheckInClip] = []
        for checkIn in checkIns {
            var title: String?
            if case .reminder(let id) = checkIn.subject { title = titles[id] }
            for step in checkIn.steps {
                guard let text = clipText(checkIn, step: step, level: level, title: title) else { continue }
                let name = clipPrefix + NudgeBuilder.key(checkIn.id, step.rawValue, text) + ".caf"
                clips.append(CheckInClip(checkInID: checkIn.id, step: step, file: name, text: text))
            }
        }
        return clips
    }
}
